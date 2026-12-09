/// CP (Couple Partner), run by the server (the web's lib/api/cp.ts and lib/app/cp-badges.ts). Same endpoints.
library;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/parivar/data/parivar_api.dart' show newKey;
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart' show VoiceRoom, readVoiceRoom;

final _api = Api.instance;

int _n(dynamic v) => (numOf(v) ?? 0).toInt();
DateTime _t(dynamic v) => DateTime.tryParse(str(v) ?? '') ?? DateTime.now();

class CpRingInfo {
  final String id, name, rarity;
  final int price, sortOrder;
  final String? imageUrl;
  final bool onSale;
  const CpRingInfo(this.id, this.name, this.price, this.rarity, this.imageUrl, this.sortOrder, this.onSale);
}

typedef CpPerson = ({String userId, String name, String? avatarUrl});

CpPerson _person(dynamic v) {
  final o = obj(v) ?? const {};
  return (userId: str(o['userId']) ?? '', name: str(o['name']) ?? 'Someone', avatarUrl: mediaSrc(o['avatarUrl']));
}

class CpFull {
  final String id, a, b, ring;
  final List<String> rings;
  final DateTime since;
  final int love, charm, level, giftCount, giftCoins, blessings;
  final int? nextLevelLove;
  final Map<String, String> unlocks;
  final String? message, wallpaperUrl;
  final ({String by, DateTime at})? endRequest;
  final Map<String, CpPerson> people;
  const CpFull({
    required this.id,
    required this.a,
    required this.b,
    required this.ring,
    required this.rings,
    required this.since,
    required this.love,
    required this.charm,
    required this.level,
    required this.nextLevelLove,
    required this.unlocks,
    required this.giftCount,
    required this.giftCoins,
    required this.message,
    required this.blessings,
    required this.wallpaperUrl,
    required this.endRequest,
    required this.people,
  });

  static CpFull? read(dynamic v) {
    final o = obj(v);
    final id = str(o?['id']);
    if (o == null || id == null) return null;
    final er = obj(o['endRequest']);
    return CpFull(
      id: id,
      a: str(o['a']) ?? '',
      b: str(o['b']) ?? '',
      ring: str(o['ring']) ?? '',
      rings: [for (final r in listOf(o['rings'])) '$r'],
      since: _t(o['since']),
      love: _n(o['love']),
      charm: _n(o['charm'] ?? o['love']),
      level: _n(o['level']) == 0 ? 1 : _n(o['level']),
      nextLevelLove: o['nextLevelLove'] == null ? null : _n(o['nextLevelLove']),
      unlocks: {for (final e in (obj(o['unlocks']) ?? const {}).entries) e.key: '${e.value}'},
      giftCount: _n(o['giftCount']),
      giftCoins: _n(o['giftCoins']),
      message: str(o['message']),
      blessings: _n(o['blessings']),
      wallpaperUrl: mediaSrc(o['wallpaperUrl']),
      endRequest: er == null ? null : (by: str(er['by']) ?? '', at: _t(er['at'])),
      people: {for (final e in (obj(o['people']) ?? const {}).entries) e.key: _person(e.value)},
    );
  }
}

class CpProposal {
  final String id, fromUserId, toUserId, ringId, status;
  final String? message;
  final DateTime createdAt;
  final CpPerson from, to;
  const CpProposal(this.id, this.fromUserId, this.toUserId, this.ringId, this.message, this.createdAt, this.status, this.from, this.to);
  static CpProposal? read(dynamic v) {
    final o = obj(v);
    final id = str(o?['id']);
    if (o == null || id == null) return null;
    return CpProposal(id, str(o['fromUserId']) ?? '', str(o['toUserId']) ?? '', str(o['ringId']) ?? '', str(o['message']), _t(o['createdAt']), str(o['status']) ?? 'PENDING',
        _person(o['from']), _person(o['to']));
  }
}

typedef CpBlessing = ({String id, CpPerson by, DateTime createdAt, int love});
typedef CpCharmEntry = ({String id, String senderId, String receiverId, String giftName, int count, int coins, int charm, DateTime? at});

Future<dynamic> _call(String path, {String method = 'GET', Object? body, Map<String, String>? headers}) =>
    _api.call(path, method: method, auth: true, forbiddenIsAccess: true, body: body, headers: headers);

Map<String, int> _bag(dynamic v) => {for (final e in (obj(v) ?? const {}).entries) e.key: _n(e.value)};

List<CpRingInfo>? _ringCache;
DateTime _ringAt = DateTime(2000);

Future<List<CpRingInfo>> cpRings() async {
  if (_ringCache != null && DateTime.now().difference(_ringAt).inMinutes < 5) return _ringCache!;
  final l = [
    for (final r in listOf(await _call('/api/v1/cp/rings')))
      if (obj(r) case final o? when str(o['id']) != null)
        CpRingInfo(str(o['id'])!, str(o['name']) ?? str(o['id'])!, _n(o['price']), str(o['rarity']) ?? '', mediaSrc(o['imageUrl']), _n(o['sortOrder']), o['onSale'] != false),
  ];
  _ringAt = DateTime.now();
  return _ringCache = l;
}

Future<Map<String, int>> cpBag() async => _bag(await _call('/api/v1/cp/me/rings'));

/// Buys a ring with coins into your ring bag (POST /cp/rings/{id}/buy); returns the bag after.
Future<Map<String, int>> cpBuyRing(String ringId) async =>
    _bag((obj(await _call('/api/v1/cp/rings/${Uri.encodeComponent(ringId)}/buy', method: 'POST', headers: {'Idempotency-Key': newKey()})) ?? const {})['bag']);

/// Whether a proposal can be sent: neither of you is in a CP (FriendButton.tsx useCanPropose).
Future<bool> cpCanPropose(String userId) async {
  try {
    final r = await Future.wait([cpMine(), cpOf(userId)]);
    return r[0] == null && r[1] == null;
  } catch (_) {
    return false;
  }
}
Future<CpFull?> cpMine() async => CpFull.read(await _call('/api/v1/cp/me'));
Future<CpFull?> cpOf(String userId) async => CpFull.read(await _call('/api/v1/users/${Uri.encodeComponent(userId)}/cp'));

Future<({CpProposal? sent, List<CpProposal> received})> cpProposals() async {
  final d = obj(await _call('/api/v1/cp/me/proposals')) ?? const {};
  return (sent: CpProposal.read(d['sent']), received: [for (final p in listOf(d['received'])) ?CpProposal.read(p)]);
}

Future<void> cpAccept(String id) => _call('/api/v1/cp/proposals/${Uri.encodeComponent(id)}/accept', method: 'POST');
Future<void> cpDecline(String id) => _call('/api/v1/cp/proposals/${Uri.encodeComponent(id)}/decline', method: 'POST');
Future<void> cpCancel(String id) => _call('/api/v1/cp/proposals/${Uri.encodeComponent(id)}/cancel', method: 'POST');

Future<CpFull?> cpAddRing(String ringId, bool fromBag) async =>
    CpFull.read(await _call('/api/v1/cp/me/rings', method: 'POST', body: {'ringId': ringId, 'source': fromBag ? 'BAG' : 'BUY'}, headers: fromBag ? null : {'Idempotency-Key': newKey()}));

Future<CpFull?> cpSetWallpaper(List<int> bytes) async => CpFull.read(await _api.call('/api/v1/cp/me/wallpaper',
    method: 'PUT', auth: true, forbiddenIsAccess: true, timeout: const Duration(seconds: 60), files: [UploadFile('file', bytes, 'wallpaper.jpg')]));
Future<void> cpRemoveWallpaper() => _call('/api/v1/cp/me/wallpaper', method: 'DELETE');

Future<void> cpBless(String coupleId) => _call('/api/v1/cp/${Uri.encodeComponent(coupleId)}/blessings', method: 'POST', headers: {'Idempotency-Key': newKey()});

Future<List<CpBlessing>> cpBlessings(String coupleId) async {
  final d = obj(await _call('/api/v1/cp/${Uri.encodeComponent(coupleId)}/blessings?limit=20')) ?? const {};
  return [
    for (final x in listOf(d['items']))
      if (obj(x) case final o? when str(o['id']) != null) (id: str(o['id'])!, by: _person(o['by']), createdAt: _t(o['createdAt']), love: _n(o['love'])),
  ];
}

Future<void> cpSetMainRing(String ringId) => _call('/api/v1/cp/me/main-ring', method: 'POST', body: {'ringId': ringId});

Future<List<CpCharmEntry>> cpCharmHistory(String filter) async => [
      for (final x in listOf(await _call('/api/v1/cp/me/charm-history?filter=$filter&limit=50')))
        if (obj(x) case final o? when str(o['id']) != null)
          (
            id: str(o['id'])!,
            senderId: str(o['senderId']) ?? '',
            receiverId: str(o['receiverId']) ?? '',
            giftName: str(o['giftName']) ?? 'Gift',
            count: _n(o['count']) == 0 ? 1 : _n(o['count']),
            coins: _n(o['coins']),
            charm: _n(o['charm']),
            at: DateTime.tryParse(str(o['at']) ?? '')?.toLocal(),
          ),
    ];

Future<void> cpEndRequest() => _call('/api/v1/cp/me/end-request', method: 'POST');
Future<void> cpCancelEnd() => _call('/api/v1/cp/me/end-request/cancel', method: 'POST');
Future<void> cpDeclineEnd() => _call('/api/v1/cp/me/end-request/decline', method: 'POST');
Future<void> cpAcceptEnd() => _call('/api/v1/cp/me/end-request/accept', method: 'POST');

Future<({bool enabled, int price})> cpForceEndInfo() async {
  final o = obj(await _call('/api/v1/cp/me/force-end'));
  return (enabled: o?['enabled'] == true, price: _n(o?['price']));
}

Future<void> cpForceEnd() => _call('/api/v1/cp/me/force-end', method: 'POST');

/// The couple's private room: the server makes it the first time and gives both partners the same one after that.
Future<VoiceRoom> openCoupleRoomApi() async {
  final r = readVoiceRoom(await _api.call('/api/v1/cp/me/room', method: 'POST', auth: true));
  if (r == null) throw ApiError("The Couple Room answer couldn't be read.", 200, ApiErrorCode.http);
  return r;
}

const cpQueue = '/user/queue/cp';
const cpMilestones = [7, 30, 52, 100, 200, 365, 520, 1000];
int cpDaysOf(DateTime since) {
  final d = DateTime.now().difference(since).inMilliseconds ~/ 86400000 + 1;
  return d < 1 ? 1 : d;
}

({int day, int left})? cpNextMilestone(int days) {
  for (final m in cpMilestones) {
    if (m > days) return (day: m, left: m - days);
  }
  return null;
}

/* ---------------- badges ---------------- */

typedef CpBadge = ({int level, String name, int need});

const cpBadges = <CpBadge>[
  (level: 1, name: 'New Couple', need: 0),
  (level: 2, name: 'Sweet Pair', need: 5000),
  (level: 3, name: 'Loving Duo', need: 15000),
  (level: 4, name: 'Heart Partner', need: 35000),
  (level: 5, name: 'Romantic Couple', need: 75000),
  (level: 6, name: 'True Partner', need: 150000),
  (level: 7, name: 'Soulmate', need: 250000),
  (level: 8, name: 'Destined Couple', need: 400000),
  (level: 9, name: 'Eternal Partner', need: 600000),
  (level: 10, name: 'Legendary Couple', need: 1000000),
];

CpBadge cpBadgeOf(int level) => cpBadges[level.clamp(1, cpBadges.length) - 1];

({CpBadge badge, CpBadge? next, int remaining, double progress}) cpProgress(int charm) {
  var idx = 0;
  for (var i = 0; i < cpBadges.length; i++) {
    if (charm >= cpBadges[i].need) idx = i;
  }
  final cur = cpBadges[idx];
  final next = idx + 1 < cpBadges.length ? cpBadges[idx + 1] : null;
  return (
    badge: cur,
    next: next,
    remaining: next == null ? 0 : next.need - charm,
    progress: next == null ? 1.0 : ((charm - cur.need) / (next.need - cur.need)).clamp(0.0, 1.0),
  );
}

/// The built-in rings (public/rings/).
const builtInRings = {
  'phool-kali': 'Phool Kali',
  'moti-seep': 'Moti Seep',
  'laal-bel': 'Laal Bel',
  'titli-rani': 'Titli Rani',
  'gulabi-dil': 'Gulabi Dil',
  'taara-boond': 'Taara Boond',
  'samundar-lehar': 'Samundar Lehar',
  'chand-titli': 'Chand Titli',
};

/* ---------------- CP Room Pass (lib/api/cp-room-sub.ts) ---------------- */

/// The couple's pass (GET /api/v1/cp/me/subscription).
class CpPass {
  final bool hasCp, active;
  final String? partnerId, planName, pairVariant;
  final int? daysLeft;

  /// A payment is being checked; and they had a pass before (its rewards are still listed).
  final bool pending, hadRewards;
  const CpPass({required this.hasCp, required this.active, this.partnerId, this.planName, this.pairVariant, this.daysLeft, this.pending = false, this.hadRewards = false});
}

Future<CpPass> cpMyPass() async {
  final o = obj(await _call('/api/v1/cp/me/subscription')) ?? const {};
  return CpPass(
    hasCp: o['hasCp'] == true,
    active: o['active'] == true,
    partnerId: str(o['partnerId']),
    planName: str(o['planName']),
    pairVariant: str(o['pairVariant']),
    daysLeft: o['daysLeft'] == null ? null : _n(o['daysLeft']),
    pending: str(obj(o['pendingRequest'])?['status']) == 'SUBMITTED',
    hadRewards: o['rewards'] is List && (o['rewards'] as List).isNotEmpty,
  );
}

/// A CP Room Pass plan on sale (GET /api/v1/cp/room-plans), with the rewards this person would get.
class CpRoomPlan {
  final String id, code, name;
  final int days;
  final String? tag;
  final List<CpPlanReward> rewards;
  const CpRoomPlan(this.id, this.code, this.name, this.days, this.tag, this.rewards);
  CpPlanReward? reward(String kind) => rewards.where((r) => r.kind == kind).firstOrNull;
}

class CpPlanReward {
  /// FRAME, CHAT_BUBBLE, ENTRY or HOME_EFFECT.
  final String kind, url;
  final Map<String, dynamic>? fit;
  const CpPlanReward(this.kind, this.url, this.fit);
}

Future<List<CpRoomPlan>> cpRoomPlans() async {
  final raw = await _call('/api/v1/cp/room-plans');
  return [
    if (raw is List)
      for (final x in raw)
        if (obj(x) case final o?)
          if (str(o['id']) case final id?)
            CpRoomPlan(id, str(o['code']) ?? '', str(o['name']) ?? '', _n(o['days']).clamp(1, 3650), (str(o['tag']) ?? '').isEmpty ? null : str(o['tag']), [
              if (o['rewards'] is List)
                for (final r in o['rewards'] as List)
                  if (obj(r) case final m?)
                    if (mediaSrc(m['svgaUrl']) case final url?) CpPlanReward(str(m['kind']) ?? '', url, obj(m['fit'])),
            ]),
  ];
}

/// Bumped on every CP Room Pass event (the web's cpPassChanged): screens showing the pass load it again.
final cpPassVersion = ValueNotifier<int>(0);
