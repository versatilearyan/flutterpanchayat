/// Parivar (family), run by the server (/api/v1/parivar), as in lib/api/parivar.ts. The server checks every rule and
/// price; the app only shows what it answers.
library;

import 'dart:convert';
import 'dart:math';

import 'package:panchayat/core/network/api_client.dart';

const _base = '/api/v1/parivar';

int _n(dynamic v) => numOf(v)?.toInt() ?? 0;
List<dynamic> _arr(dynamic v) => v is List ? v : const [];

String newKey() {
  final r = Random.secure();
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join()}';
}

Future<dynamic> _get(String path) => Api.instance.call('$_base$path', auth: true, forbiddenIsAccess: true);
Future<dynamic> _post(String path, {Object? body, bool keyed = false}) =>
    Api.instance.call('$_base$path', method: 'POST', auth: true, forbiddenIsAccess: true, body: body, headers: keyed ? {'Idempotency-Key': newKey()} : null);
Future<dynamic> _put(String path, Object body) => Api.instance.call('$_base$path', method: 'PUT', auth: true, forbiddenIsAccess: true, body: body);

const roleLabel = {'LEADER': 'Mukhiya', 'DEPUTY': 'Up-Mukhiya', 'ADMIN': 'Sahayak', 'MEMBER': 'Sadasya'};

class PvMember {
  final String userId, name, role, joinedAt;
  final String? avatarUrl;
  final int publicId, contribution, goldWeekly, goldTotal, activityWeekly, activityTotal;
  const PvMember(this.userId, this.name, this.avatarUrl, this.publicId, this.role, this.contribution, this.joinedAt, this.goldWeekly, this.goldTotal, this.activityWeekly,
      this.activityTotal);

  static PvMember read(dynamic v) {
    final o = obj(v) ?? const {};
    return PvMember('${o['userId'] ?? ''}', str(o['name']) ?? 'Member', mediaSrc(o['avatarUrl']), _n(o['publicId']), str(o['role']) ?? 'MEMBER', _n(o['contribution']),
        str(o['joinedAt']) ?? '', _n(o['goldDonationWeekly']), _n(o['goldDonationTotal']), _n(o['activityDonationWeekly']), _n(o['activityDonationTotal']));
  }
}

class PvFeed {
  final String id, kind, text, at;
  final int exp, coins;
  final String? who, whoAvatar, other;
  const PvFeed(this.id, this.kind, this.exp, this.coins, this.text, this.who, this.whoAvatar, this.other, this.at);

  static PvFeed read(dynamic v) {
    final o = obj(v) ?? const {};
    return PvFeed('${o['id']}', str(o['kind']) ?? '', _n(o['exp']), _n(o['coins']), str(o['text']) ?? '', str(o['who']), mediaSrc(o['whoAvatar']), str(o['other']), str(o['at']) ?? '');
  }
}

class PvLevelUp {
  final int level, expNeeded, fundNeeded, fundUsed;
  final bool spendAll, expOk, fundOk, ready;
  const PvLevelUp(this.level, this.expNeeded, this.fundNeeded, this.spendAll, this.fundUsed, this.expOk, this.fundOk, this.ready);
}

class ParivarProfile {
  final String id, name, sign, emblem, color, joinMode, createdAt;
  final String? logoUrl, frame, intro, announcement, myRole, myApplication;
  final int code, level, exp, weekExp, capacity, funds, memberCount, pendingApplications;
  final int? nextLevelExp, weekRank, totalRank;
  final List<PvMember> members;
  final List<String> myPerms;
  final Map<String, int> identityPrices;
  final PvLevelUp? levelUp;
  final List<PvFeed> activity;

  const ParivarProfile({
    required this.id,
    required this.code,
    required this.name,
    required this.sign,
    required this.emblem,
    required this.color,
    this.logoUrl,
    this.frame,
    this.intro,
    required this.level,
    required this.exp,
    required this.weekExp,
    required this.joinMode,
    required this.capacity,
    this.myApplication,
    this.announcement,
    this.nextLevelExp,
    required this.funds,
    required this.createdAt,
    required this.memberCount,
    required this.members,
    this.myRole,
    required this.myPerms,
    required this.identityPrices,
    this.levelUp,
    required this.pendingApplications,
    this.weekRank,
    this.totalRank,
    required this.activity,
  });

  bool can(String perm) => myPerms.contains(perm);
  PvMember? get leader => members.where((m) => m.role == 'LEADER').firstOrNull;

  static ParivarProfile read(dynamic v) {
    final o = obj(v) ?? const {};
    final lu = obj(o['levelUp']);
    final ip = obj(o['identityPrices']) ?? const {};
    int? opt(dynamic x) => numOf(x)?.toInt();
    return ParivarProfile(
      id: '${o['id'] ?? ''}',
      code: _n(o['code']),
      name: str(o['name']) ?? 'Parivar',
      sign: str(o['sign']) ?? '',
      emblem: str(o['emblem']) ?? '🪔',
      color: str(o['color']) ?? '#e7bc72',
      logoUrl: mediaSrc(o['logoUrl']),
      frame: str(o['frame']),
      intro: str(o['intro']),
      level: _n(o['level']),
      exp: _n(o['exp']),
      weekExp: _n(o['weekExp']),
      joinMode: str(o['joinMode']) ?? 'OPEN',
      capacity: _n(o['capacity']),
      myApplication: str(o['myApplication']),
      announcement: str(o['announcement']),
      nextLevelExp: opt(o['nextLevelExp']),
      funds: _n(o['funds']),
      createdAt: str(o['createdAt']) ?? '',
      memberCount: _n(o['memberCount'] ?? o['members']),
      members: _arr(o['members']).map(PvMember.read).toList(),
      myRole: str(o['myRole']),
      myPerms: [for (final x in _arr(o['myPerms'])) '$x'],
      identityPrices: {'name': _n(ip['name']), 'sign': _n(ip['sign']), 'logo': _n(ip['logo'])},
      levelUp: lu == null
          ? null
          : PvLevelUp(_n(lu['level']), _n(lu['expNeeded']), _n(lu['fundNeeded']), lu['spendAll'] == true, _n(lu['fundUsed']), lu['expOk'] == true, lu['fundOk'] == true,
              lu['ready'] == true),
      pendingApplications: _n(o['pendingApplications']),
      weekRank: opt(o['weekRank']),
      totalRank: opt(o['totalRank']),
      activity: _arr(o['activity']).map(PvFeed.read).toList(),
    );
  }
}

class PvConfig {
  final bool enabled, creationOpen, consumeCharm, canCreate;
  final int? requiredCoins;
  final int requiredCharm, myCoins, myCharm, minDonation;
  final String? myParivarId;
  final List<String> problems;
  const PvConfig(this.enabled, this.creationOpen, this.requiredCoins, this.requiredCharm, this.consumeCharm, this.myCoins, this.myCharm, this.myParivarId, this.minDonation,
      this.canCreate, this.problems);
}

class PvApplication {
  final String id, userId, name, at;
  final String? avatarUrl;
  final int publicId;
  const PvApplication(this.id, this.userId, this.name, this.avatarUrl, this.publicId, this.at);
}

class PvTask {
  final String id, title, period, metric, rewardKind;
  final int target, progress, rewardAmount;
  final bool claimed, claimable;
  const PvTask(this.id, this.title, this.period, this.metric, this.target, this.progress, this.rewardKind, this.rewardAmount, this.claimed, this.claimable);
}

class PvTasks {
  final List<PvTask> tasks;
  final int todayExp, weekExp, checkinExp;
  final bool checkedIn;
  final String dayResetsAt, weekResetsAt;
  const PvTasks(this.tasks, this.todayExp, this.weekExp, this.checkedIn, this.checkinExp, this.dayResetsAt, this.weekResetsAt);
}

class PvNews {
  final String id, kind, title, body, at;
  final bool pinned, unread;
  final String? author;
  const PvNews(this.id, this.kind, this.title, this.body, this.pinned, this.author, this.at, this.unread);
}

class PvWorldNews {
  final String id, kind, text, at;
  final String? logoUrl;
  const PvWorldNews(this.id, this.kind, this.text, this.at, this.logoUrl);
}

class PvChatMsg {
  final int id;
  final String? userId, name, avatarUrl;
  final String kind, text, at;
  const PvChatMsg(this.id, this.userId, this.kind, this.text, this.name, this.avatarUrl, this.at);
}

class PvChatPrefs {
  final bool muted, foldGifts, giftSound;
  final String background;
  const PvChatPrefs({this.muted = false, this.foldGifts = false, this.giftSound = true, this.background = 'default'});
  static PvChatPrefs read(dynamic v) {
    final o = obj(v) ?? const {};
    return PvChatPrefs(muted: o['muted'] == true, foldGifts: o['foldGifts'] == true, giftSound: o['giftSound'] != false, background: str(o['background']) ?? 'default');
  }

  PvChatPrefs copy({bool? muted, bool? foldGifts, bool? giftSound, String? background}) =>
      PvChatPrefs(muted: muted ?? this.muted, foldGifts: foldGifts ?? this.foldGifts, giftSound: giftSound ?? this.giftSound, background: background ?? this.background);
  Map<String, dynamic> json() => {'muted': muted, 'foldGifts': foldGifts, 'giftSound': giftSound, 'background': background};
}

class PvTreasureTier {
  final String id, code, name;
  final bool enabled, earnedThisWeek;
  final int target;
  const PvTreasureTier(this.id, this.code, this.name, this.enabled, this.target, this.earnedThisWeek);
}

class PvTreasureChest {
  final String id, tier, name, status;
  final int secondsLeft;
  final bool ready;
  const PvTreasureChest(this.id, this.tier, this.name, this.status, this.secondsLeft, this.ready);
}

class PvTreasure {
  final int weekActivity;
  final List<PvTreasureTier> tiers;
  final List<PvTreasureChest> chests;
  const PvTreasure(this.weekActivity, this.tiers, this.chests);
}

class PvKavachType {
  final String id, name;
  final String? imageUrl;
  final int strength, durationMinutes, priceFunds, cooldownMinutes, dailyLimit, minLevel, owned, usedToday, cooldownLeftSeconds;
  final bool locked;
  const PvKavachType(this.id, this.name, this.imageUrl, this.strength, this.durationMinutes, this.priceFunds, this.cooldownMinutes, this.dailyLimit, this.minLevel, this.locked,
      this.owned, this.usedToday, this.cooldownLeftSeconds);
}

class PvKavach {
  final ({String name, int strength, String expiresAt})? active;
  final List<PvKavachType> types;
  final bool canManage;
  final int funds;
  const PvKavach(this.active, this.types, this.canManage, this.funds);
}

class PvInventoryRow {
  final String kind, ref;
  final int qty;
  final String? name;
  const PvInventoryRow(this.kind, this.ref, this.qty, this.name);
}

class PvChestSent {
  final String id, name, status;
  const PvChestSent(this.id, this.name, this.status);
}

/* ---------------- calls ---------------- */

Future<PvConfig> parivarConfig() async {
  final o = obj(await _get('/config')) ?? const {};
  return PvConfig(o['enabled'] != false, o['creationOpen'] == true, numOf(o['requiredCoins'])?.toInt(), _n(o['requiredCharm']), o['consumeCharm'] == true, _n(o['myCoins']),
      _n(o['myCharm']), str(o['myParivarId']), _n(o['minDonation']), o['canCreate'] == true, [for (final x in _arr(o['problems'])) '$x']);
}

Future<ParivarProfile> parivarProfile(String id) async => ParivarProfile.read(await _get('/$id'));
Future<ParivarProfile?> parivarJoin(String id) async {
  final r = await _post('/$id/join');
  return r == null ? null : ParivarProfile.read(r);
}

Future<void> parivarWithdraw(String id) => _post('/$id/withdraw');
Future<void> parivarLeave() => _post('/leave');
Future<List<PvApplication>> parivarApplications(String id) async => [
      for (final x in _arr(await _get('/$id/applications')))
        if (obj(x) case final o?) PvApplication('${o['id']}', '${o['userId']}', str(o['name']) ?? 'Someone', mediaSrc(o['avatarUrl']), _n(o['publicId']), str(o['at']) ?? ''),
    ];
Future<void> parivarDecide(String id, String appId, bool accept) => _post('/$id/applications/$appId/${accept ? 'accept' : 'reject'}');
Future<void> parivarRemoveMember(String id, String userId) => _post('/$id/members/$userId/remove');
Future<void> parivarBan(String id, String userId) => _post('/$id/members/$userId/ban', body: {});
Future<void> parivarSetRole(String id, String userId, String role) => _put('/$id/members/$userId/role', {'role': role});
Future<void> parivarLevelUp(String id) => _post('/$id/level-up');
Future<void> parivarUpdate(String id, Map<String, dynamic> body) => _put('/$id', body);
Future<void> parivarChangeIdentity(String id, Map<String, dynamic> body) => _put('/$id/identity', body);
Future<void> parivarDonate(String id, int amount) => _post('/$id/donate', body: {'amount': amount}, keyed: true);
Future<String> parivarUploadLogo(List<int> bytes) async {
  final r = obj(await Api.instance.call('$_base/logo',
      method: 'POST', auth: true, forbiddenIsAccess: true, timeout: const Duration(seconds: 60), files: [UploadFile('file', bytes, 'logo.jpg')]));
  return str(r?['path']) ?? '';
}

Future<ParivarProfile> parivarCreate(Map<String, dynamic> body, String idem) async =>
    ParivarProfile.read(await Api.instance.call(_base, method: 'POST', auth: true, forbiddenIsAccess: true, body: body, headers: {'Idempotency-Key': idem}));

/// The same gift to every other member of your Parivar.
Future<({int sent, int charm, int earned})> parivarGiftAll(String giftId, int count) async {
  final o = obj(await _post('/gift-all', body: {'giftId': giftId, 'count': count, 'requestId': newKey()})) ?? const {};
  return (sent: _n(o['sent']), charm: _n(o['charm']), earned: _n(o['earned']));
}

/// A gift to one member (POST /users/{id}/gifts, context PARIVAR).
Future<({int charm, int earned})> sendDirectGift(String toUserId, String giftId, int count, {String context = 'PARIVAR'}) async {
  final o = obj(await Api.instance.call('/api/v1/users/${Uri.encodeComponent(toUserId)}/gifts',
          method: 'POST', auth: true, forbiddenIsAccess: true, body: {'giftId': giftId, 'count': count, 'requestId': newKey(), 'context': context})) ??
      const {};
  return (charm: _n(o['charm']), earned: _n(o['earned']));
}

Future<int> parivarUnread(String id) async => _n(obj(await _get('/$id/news/unread'))?['unread']);

Future<PvTasks> parivarTasks(String id) async {
  final o = obj(await _get('/$id/tasks')) ?? const {};
  return PvTasks(
    [
      for (final x in _arr(o['tasks']))
        if (obj(x) case final t?)
          PvTask('${t['id']}', str(t['title']) ?? '', str(t['period']) ?? 'DAILY', str(t['metric']) ?? '', _n(t['target']), _n(t['progress']), str(t['rewardKind']) ?? 'EXP',
              _n(t['rewardAmount']), t['claimed'] == true, t['claimable'] == true),
    ],
    _n(o['todayExp']),
    _n(o['weekExp']),
    o['checkedIn'] == true,
    _n(o['checkinExp']),
    str(o['dayResetsAt']) ?? '',
    str(o['weekResetsAt']) ?? '',
  );
}

Future<void> parivarClaimTask(String id, String taskId) => _post('/$id/tasks/$taskId/claim');
Future<void> parivarCheckin(String id) => _post('/$id/checkin');

Future<List<PvNews>> parivarNews(String id) async => [
      for (final x in _arr(await _get('/$id/news')))
        if (obj(x) case final o?)
          PvNews('${o['id']}', str(o['kind']) ?? 'NOTICE', str(o['title']) ?? '', str(o['body']) ?? '', o['pinned'] == true, str(o['author']), str(o['at']) ?? '', o['unread'] == true),
    ];
Future<void> parivarMarkRead(String id) => _post('/$id/news/read');
Future<void> parivarPostNews(String id, Map<String, dynamic> body) => _post('/$id/news', body: body);
Future<void> parivarPinNews(String id, String newsId, bool on) => _put('/$id/news/$newsId/pin', {'on': on});
Future<void> parivarDeleteNews(String id, String newsId) => Api.instance.call('$_base/$id/news/$newsId', method: 'DELETE', auth: true, forbiddenIsAccess: true);
Future<List<PvFeed>> parivarActivity(String id) async => _arr(await _get('/$id/activity')).map(PvFeed.read).toList();
Future<List<PvWorldNews>> parivarWorldNews() async => [
      for (final x in _arr(await _get('/world-news?limit=50')))
        if (obj(x) case final o?) PvWorldNews('${o['id']}', str(o['kind']) ?? '', str(o['text']) ?? '', str(o['at']) ?? '', mediaSrc(o['logoUrl'])),
    ];

Future<({List<PvChatMsg> messages, PvChatPrefs prefs, String? me})> parivarChat(String id, int after) async {
  final o = obj(await _get('/$id/chat?after=$after')) ?? const {};
  return (
    messages: [
      for (final x in _arr(o['messages']))
        if (obj(x) case final m?)
          PvChatMsg(_n(m['id']), m['userId'] == null ? null : '${m['userId']}', str(m['kind']) ?? 'TEXT', '${m['text'] ?? ''}', str(m['name']), mediaSrc(m['avatarUrl']), str(m['at']) ?? ''),
    ],
    prefs: PvChatPrefs.read(o['prefs']),
    me: o['me'] == null ? null : '${o['me']}',
  );
}

Future<void> parivarSend(String id, String text) => _post('/$id/chat', body: {'text': text});
Future<PvChatPrefs> parivarSetPrefs(String id, Map<String, dynamic> body) async => PvChatPrefs.read(await _put('/$id/chat/prefs', body));

Future<PvTreasure> parivarTreasure(String id) async {
  final o = obj(await _get('/$id/treasure')) ?? const {};
  return PvTreasure(
    _n(o['weekActivity']),
    [
      for (final x in _arr(o['tiers']))
        if (obj(x) case final t?) PvTreasureTier('${t['id']}', str(t['code']) ?? 'NORMAL', str(t['name']) ?? 'Chest', t['enabled'] != false, _n(t['target']), t['earnedThisWeek'] == true),
    ],
    [
      for (final x in _arr(o['chests']))
        if (obj(x) case final c?) PvTreasureChest('${c['id']}', str(c['tier']) ?? 'NORMAL', str(c['name']) ?? 'Chest', str(c['status']) ?? 'AVAILABLE', _n(c['secondsLeft']), c['ready'] == true),
    ],
  );
}

Future<PvKavach> parivarKavach(String id) async {
  final o = obj(await _get('/$id/kavach')) ?? const {};
  final a = obj(o['active']);
  return PvKavach(
    a == null ? null : (name: str(a['name']) ?? 'Kavach', strength: _n(a['strength']), expiresAt: str(a['expiresAt']) ?? ''),
    [
      for (final x in _arr(o['types']))
        if (obj(x) case final t?)
          PvKavachType('${t['id']}', str(t['name']) ?? 'Kavach', mediaSrc(t['imageUrl']), _n(t['strength']), _n(t['durationMinutes']), _n(t['priceFunds']), _n(t['cooldownMinutes']),
              _n(t['dailyLimit']), _n(t['minLevel']), t['locked'] == true, _n(t['owned']), _n(t['usedToday']), _n(t['cooldownLeftSeconds'])),
    ],
    o['canManage'] == true,
    _n(o['funds']),
  );
}

Future<List<PvInventoryRow>> parivarInventory(String id) async => [
      for (final x in _arr(await _get('/$id/inventory')))
        if (obj(x) case final o?) PvInventoryRow(str(o['kind']) ?? '', '${o['ref']}', _n(o['qty']), str(o['name'])),
    ];

Future<List<PvChestSent>> parivarChestsSent(String id) async {
  final o = obj(await _get('/$id/chests')) ?? const {};
  return [
    for (final x in _arr(o['sent']))
      if (obj(x) case final c?) PvChestSent('${c['id']}', str(c['name']) ?? 'Chest', str(c['status']) ?? ''),
  ];
}

/* ---------------- chat cards ---------------- */

Map<String, dynamic>? _card(String text, String prefix) {
  if (!text.startsWith('$prefix{')) return null;
  try {
    return obj(jsonDecode(text.substring(prefix.length)));
  } catch (_) {
    return null;
  }
}

/// 🎁{g,c,f,t,n,s,e,h}
({String giftId, int count, String from, String to, int people, bool everyone, bool self, int earned, int charm})? parseGiftCard(String text) {
  final o = _card(text, '🎁');
  if (o == null || o['g'] is! String) return null;
  return (
    giftId: o['g'] as String,
    count: _n(o['c']) == 0 ? 1 : _n(o['c']),
    from: '${o['f'] ?? 'Someone'}',
    to: '${o['t'] ?? ''}',
    people: _n(o['n']) == 0 ? 1 : _n(o['n']),
    everyone: o['t'] == null || o['t'] == '',
    self: o['s'] == true,
    earned: _n(o['e']),
    charm: _n(o['h']),
  );
}

({String name, String slot, String? mediaUrl, String? mediaFormat, String? expiresAt, String from, int plus})? parseRewardCard(String text) {
  final o = _card(text, '🎖');
  if (o == null || o['n'] is! String) return null;
  return (
    name: o['n'] as String,
    slot: '${o['s'] ?? ''}',
    mediaUrl: mediaSrc(o['u']),
    mediaFormat: str(o['m']),
    expiresAt: str(o['x']),
    from: '${o['f'] ?? 'Someone'}',
    plus: _n(o['p']),
  );
}

({String userId, String name, String? avatarUrl})? parseWelcomeCard(String text) {
  final o = _card(text, '👋');
  if (o == null || o['u'] is! String || o['n'] is! String) return null;
  return (userId: o['u'] as String, name: o['n'] as String, avatarUrl: mediaSrc(o['a']));
}

({String name, int amount, int fundsAfter})? parseDonationCard(String text) {
  final o = _card(text, '💰');
  if (o == null || o['n'] is! String || o['a'] is! num) return null;
  return (name: o['n'] as String, amount: _n(o['a']), fundsAfter: _n(o['f']));
}

/// ::redpacket::id|from|total|pieces|message — a red packet in the family chat.
({String id, String from, int total, int pieces, String message})? parseRedPacket(String text) {
  if (!text.startsWith('::redpacket::')) return null;
  final p = text.substring(13).split('|');
  if (p.isEmpty || p[0].isEmpty) return null;
  String at(int i) => i < p.length ? p[i] : '';
  return (id: p[0], from: at(1).isEmpty ? 'Mukhiya' : at(1), total: int.tryParse(at(2)) ?? 0, pieces: int.tryParse(at(3)) ?? 0, message: at(4));
}

/* ---------------- feature sheets: the answers are read where they are drawn ---------------- */

typedef Js = Map<String, dynamic>;
Js _o(dynamic v) => obj(v) ?? <String, dynamic>{};
List<Js> _l(dynamic v) => [for (final x in _arr(v)) if (obj(x) case final o?) o];
Future<dynamic> _keyed(String path, {Object? body}) => _post(path, body: body, keyed: true);

Future<List<Js>> parivarShop(String id) async => _l(await _get('/$id/shop'));
Future<void> parivarBuy(String id, String itemId, String payWith) => _keyed('/$id/shop/$itemId/buy?payWith=$payWith');
Future<List<Js>> parivarCheerTiers(String id) async => _l(await _get('/$id/cheer'));
Future<void> parivarCheer(String id, String tierId) => _keyed('/$id/cheer/$tierId');
Future<Js> parivarGacha(String id) async => _o(await _get('/$id/gacha'));
Future<Js> parivarBuyTickets(String id, int qty) async => _o(await _post('/$id/gacha/tickets', body: {'qty': qty}));
Future<Js> parivarRoll(String id, String machineId, int times) async => _o(await _keyed('/$id/gacha/$machineId/roll', body: {'times': times}));
Future<Js> parivarChestsInfo(String id) async => _o(await _get('/$id/chests'));
Future<void> parivarSendChest(String id, String typeId) => _keyed('/$id/chests/send/$typeId');
Future<Js> parivarClaimChest(String id, String chestId) async => _o(await _post('/$id/chests/$chestId/claim'));
Future<Js> parivarKavachInfo(String id) async => _o(await _get('/$id/kavach'));
Future<Js> parivarActivateKavach(String id, String typeId) async => _o(await _keyed('/$id/kavach/$typeId/activate'));
Future<Js> parivarChori(String id) async => _o(await _get('/$id/chori'));
Future<Js> parivarSetChoriMembers(String id, bool on) async => _o(await _put('/$id/chori/members', {'on': on}));
Future<Js> parivarAttempt(String id, String targetId) async => _o(await _keyed('/$id/chori/$targetId'));
Future<Js> parivarVoice(String id) async => _o(await _get('/$id/voice'));
Future<Js> parivarStartVoice(String id) async => _o(await _post('/$id/voice'));

/* red packets and bans (ParivarFamilyExtras.tsx) */
Future<Js> parivarRedPackets(String id) async => _o(await _get('/$id/redpackets'));
Future<void> parivarSendRedPacket(String id, Js body, String key) =>
    Api.instance.call('$_base/$id/redpackets', method: 'POST', auth: true, forbiddenIsAccess: true, body: body, headers: {'Idempotency-Key': key});
Future<int> parivarClaimRedPacket(String id, String packetId) async => _n(_o(await _post('/$id/redpackets/$packetId/claim', body: {}))['amount']);
Future<List<Js>> parivarBans(String id) async => _l(await _get('/$id/bans'));
Future<void> parivarUnban(String id, String userId) => _post('/$id/members/$userId/unban', body: {});

/* small readers for the raw answers */
int jn(dynamic v) => _n(v);
String js(dynamic v, [String f = '']) => v == null ? f : '$v';
List<Js> jl(dynamic v) => _l(v);
Js jo(dynamic v) => _o(v);

/* Family Treasure (FamilyTreasure.tsx) */
Future<Js> treasureState(String id) async => _o(await _get('/$id/treasure'));
Future<Js> treasureMine(String id) async => _o(await _get('/$id/treasure/me'));
Future<void> treasureClaim(String id, String chestId) => _post('/$id/treasure/chests/$chestId/claim');
Future<void> treasureOpenNow(String id, String chestId, int expectedCost) => _post('/$id/treasure/chests/$chestId/open-now', body: {'expectedCost': expectedCost});
Future<String> treasureSend(String id, String chestId, String mode, {String? target, List<String>? targets}) async {
  final r = _o(await _post('/$id/treasure/chests/$chestId/send', body: {
    'mode': mode,
    if (target != null) 'targetUserId': int.tryParse(target) ?? target,
    if (targets != null && targets.isNotEmpty) 'targetUserIds': [for (final t in targets) int.tryParse(t) ?? t],
  }));
  return '${r['distributionId'] ?? ''}';
}

Future<Js> treasureOpening(String id, String did) async => _o(await _get('/$id/treasure/openings/$did'));
Future<void> treasureSeen(String id, String did) => _post('/$id/treasure/openings/$did/seen');

/// The Parivar a person belongs to (its id, sign and level frame), looked up at most once a minute; null if none.
typedef ParivarTagInfo = ({String id, String sign, String? frame, String? name});
final Map<String, ({int at, Future<ParivarTagInfo?> value})> _tagCache = {};

Future<ParivarTagInfo?> parivarTag(String userId) {
  final hit = _tagCache[userId];
  final now = DateTime.now().millisecondsSinceEpoch;
  if (hit != null && now - hit.at < 60000) return hit.value;
  final f = _get('/tag/${Uri.encodeComponent(userId)}').then<ParivarTagInfo?>((d) {
    final o = obj(d);
    final id = str(o?['id']);
    return id == null ? null : (id: id, sign: str(o?['sign']) ?? '', frame: str(o?['frame']), name: str(o?['name']));
  }).catchError((_) => hit?.value ?? Future<ParivarTagInfo?>.value(null));
  _tagCache[userId] = (at: now, value: f);
  return f;
}
