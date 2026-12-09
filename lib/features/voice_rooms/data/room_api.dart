/// Inside a voice room: live seat state, participants, room chat and gifts. The same calls and topics as the web app
/// (lib/api/room-state.ts, voice-rooms.ts, voice-room-chat.ts, gifts.ts, rewards.ts getGiftCatalog).
library;

import 'dart:async';

import 'dart:math';

import 'package:panchayat/features/profile/data/remarks.dart';
import 'package:panchayat/core/storage/snapshot.dart';
import 'package:panchayat/core/config/config.dart' show siteUrl;
import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';

List _arr(dynamic v) => v is List ? v : const [];
String? _id(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : (v is num && v.isFinite ? '${v is int ? v : v.toInt()}' : null);
List<int> _ints(dynamic v) => [for (final x in _arr(v)) if (x is int && x >= 0) x];
List<String> _ids(dynamic v) => [for (final x in _arr(v)) ?_id(x)];
String _room(String id) => '/api/v1/voice-rooms/${Uri.encodeComponent(id)}';
Object _uid(String id) => int.tryParse(id) ?? id;

/* ---------------- Seats ---------------- */

class RoomEvent {
  final String type;
  final String? actorId, targetId;
  final int? seat;
  final bool? on;
  const RoomEvent(this.type, this.actorId, this.targetId, this.seat, this.on);
}

class RoomState {
  final String roomId;
  final int version;
  final String ownerId;
  final List<String> admins, coOwners, mutedUsers;
  final List<String?> seats;
  final List<int> closedSeats, mutedSeats;
  final bool micOrder, open;
  final List<({String userId, int seat})> queue;
  final List<({String userId, int seat, String byUserId, int expiresAt})> invites;
  final RoomEvent? event;
  const RoomState({
    required this.roomId,
    required this.version,
    required this.ownerId,
    required this.admins,
    required this.coOwners,
    required this.mutedUsers,
    required this.seats,
    required this.closedSeats,
    required this.mutedSeats,
    required this.micOrder,
    required this.open,
    required this.queue,
    required this.invites,
    this.event,
  });

  int seatOf(String userId) => seats.indexOf(userId);
  bool isStaff(String userId) => userId == ownerId || admins.contains(userId) || coOwners.contains(userId);
}

/// A state message, or `true` when the server closed the room for good, or null when it's neither.
Object? readRoomState(dynamic raw) {
  final d = obj(raw);
  if (d == null) return null;
  final roomId = _id(d['roomId']);
  if (roomId == null) return null;
  if (d['closed'] == true) return true;
  if (d['seats'] is! List || d['version'] is! num) return null;
  final ev = obj(d['event']);
  return RoomState(
    roomId: roomId,
    version: (d['version'] as num).toInt(),
    ownerId: _id(d['ownerId']) ?? '',
    admins: _ids(d['admins']),
    coOwners: _ids(d['coOwners']),
    mutedUsers: _ids(d['mutedUsers']),
    seats: [for (final s in d['seats'] as List) _id(s)],
    closedSeats: _ints(d['closedSeats']),
    mutedSeats: _ints(d['mutedSeats']),
    micOrder: d['micOrder'] == true,
    open: d['open'] == true,
    queue: [
      for (final q in _arr(d['queue']))
        if (obj(q) case final o? when _id(o['userId']) != null) (userId: _id(o['userId'])!, seat: o['seat'] is int ? o['seat'] as int : -1),
    ],
    invites: [
      for (final q in _arr(d['invites']))
        if (obj(q) case final o? when _id(o['userId']) != null && _id(o['byUserId']) != null && o['seat'] is int && o['expiresAt'] is num)
          (userId: _id(o['userId'])!, seat: o['seat'] as int, byUserId: _id(o['byUserId'])!, expiresAt: (o['expiresAt'] as num).toInt()),
    ],
    event: ev != null && ev['type'] is String ? RoomEvent(ev['type'] as String, _id(ev['actorId']), _id(ev['targetId']), ev['seat'] is int ? ev['seat'] as int : null, ev['on'] is bool ? ev['on'] as bool : null) : null,
  );
}

String roomStateTopic(String roomId) => '/topic/voice-rooms/${Uri.encodeComponent(roomId)}/state';
String roomInfoTopic(String roomId) => '/topic/voice-rooms/${Uri.encodeComponent(roomId)}/info';

Future<RoomState> _call(String roomId, String path, {String method = 'POST', Object? body}) async {
  final s = readRoomState(await Api.instance.call('${_room(roomId)}$path', method: method, auth: true, forbiddenIsAccess: true, body: body));
  if (s is! RoomState) throw ApiError("The room sent a reply the app couldn't read.", 200, ApiErrorCode.http);
  return s;
}

class RoomStateApi {
  static Future<RoomState> get(String r) => _call(r, '/state', method: 'GET');
  static Future<RoomState> takeSeat(String r, int seat) => _call(r, '/seats/$seat/take');
  static Future<RoomState> leaveSeat(String r) => _call(r, '/seats/leave');
  static Future<RoomState> joinMicQueue(String r) => _call(r, '/mic-queue/join');
  static Future<RoomState> cancelMicRequest(String r) => _call(r, '/mic-queue/cancel');
  static Future<RoomState> approveMicRequest(String r, String u) => _call(r, '/mic-queue/${Uri.encodeComponent(u)}/approve');
  static Future<RoomState> declineMicRequest(String r, String u) => _call(r, '/mic-queue/${Uri.encodeComponent(u)}/decline');
  static Future<RoomState> setSeatClosed(String r, int seat, bool on) => _call(r, '/seats/$seat/closed', method: 'PUT', body: {'on': on});
  static Future<RoomState> setSeatMuted(String r, int seat, bool on) => _call(r, '/seats/$seat/muted', method: 'PUT', body: {'on': on});
  static Future<RoomState> setUserMuted(String r, String u, bool on) => _call(r, '/members/${Uri.encodeComponent(u)}/muted', method: 'PUT', body: {'on': on});
  static Future<RoomState> acceptSeatInvite(String r) => _call(r, '/seats/invite/accept');
  static Future<RoomState> declineSeatInvite(String r) => _call(r, '/seats/invite/decline');
  static Future<RoomState> removeFromMic(String r, String u) => _call(r, '/seats/remove', body: {'userId': _uid(u)});
  static Future<RoomState> kick(String r, String u) => _call(r, '/kick', body: {'userId': _uid(u)});
  static Future<RoomState> setMicOrder(String r, bool on) => _call(r, '/mic-order', method: 'PUT', body: {'on': on});
  static Future<RoomState> inviteToSeat(String r, String u, [int? seat]) => _call(r, '/seats/invite', body: {'userId': _uid(u), 'seat': ?seat});
  static Future<RoomState> setAdmin(String r, String u, bool on) => _call(r, '/admins/${Uri.encodeComponent(u)}', method: 'PUT', body: {'on': on});
  static Future<RoomState> setCoOwner(String r, String u, bool on) => _call(r, '/co-owners/${Uri.encodeComponent(u)}', method: 'PUT', body: {'on': on});
  static Future<RoomState> ban(String r, String u) => _call(r, '/bans', body: {'userId': _uid(u)});
}

/* ---------------- Participants ---------------- */

class RoomPerson {
  final String userId;
  final String? avatarUrl, role, frameUrl;

  /// Their own name.
  final String? ownName;

  /// What's shown: the private name you gave them ("Change name"; only you see it), else their own.
  String? get name => Remarks.of(userId) ?? ownName;

  /// Their own name when [name] is the one you gave them, else null.
  String? get realName => Remarks.of(userId) != null ? ownName : null;

  /// Their VIP entry banner (an SVGA), played once when they join the room.
  final String? entryUrl;
  final int? vipLevel, level;

  /// The font they picked for their name (lib/app/fonts.ts nameFace), from their public profile.
  final String? nameFont;

  /// Everything they wear: frame, chat bubble, entry banner, badge (with how each is fitted).
  final VipFx fx;
  const RoomPerson({required this.userId, String? name, this.avatarUrl, this.role, this.frameUrl, this.entryUrl, this.vipLevel, this.level, this.nameFont, this.fx = VipFx.none}) : ownName = name;

  static RoomPerson? read(dynamic raw) {
    final r = obj(raw);
    if (r == null) return null;
    final u = obj(r['user']) ?? const {};
    dynamic pick(List<String> keys) => firstOf(r, keys) ?? firstOf(u, keys);
    final userId = _id(firstOf(r, const ['userId', 'user_id', 'participantId']) ?? u['id'] ?? r['id']);
    if (userId == null) return null;
    final status = str(pick(const ['status', 'participantStatus']))?.toUpperCase();
    if (status != null && const ['LEFT', 'REMOVED', 'KICKED', 'INACTIVE', 'DISCONNECTED'].contains(status)) return null;
    final avatar = str(pick(const ['avatarUrl', 'avatar', 'profileImageUrl', 'photoUrl', 'imageUrl']));
    final vip = numOf(r['vipLevel'])?.toInt();
    final fx = VipFx.fromParticipant(r);
    return RoomPerson(
      userId: userId,
      name: str(pick(const ['displayName', 'fullName', 'name', 'username', 'userName', 'nickname'])),
      avatarUrl: avatar != null && avatar.startsWith('https://') ? avatar : null,
      role: str(pick(const ['role', 'participantRole']))?.toUpperCase(),
      frameUrl: fx.frame?.url,
      entryUrl: fx.entry?.url,
      fx: fx,
      vipLevel: vip != null && vip >= 1 ? vip : null,
      level: r['level'] is num ? (r['level'] as num).toInt() : null,
    );
  }
}

Future<List<RoomPerson>> getParticipants(String roomId) async {
  final raw = await Api.instance.call('${_room(roomId)}/participants', auth: true, forbiddenIsAccess: true);
  return [for (final p in _arr(raw)) ?RoomPerson.read(p)];
}

Future<void> closeRoom(String roomId) => Api.instance.call('${_room(roomId)}/close', method: 'POST', auth: true, forbiddenIsAccess: true);

Future<void> leaveRoom(String roomId) => Api.instance.call('${_room(roomId)}/leave', method: 'POST', auth: true, forbiddenIsAccess: true);

String roomErrorText(Object e, String action) {
  if (e is ApiError) {
    if (e.status == 404) return "This room doesn't exist any more.";
    if (e.status == 423) return 'This room needs the right password.';
    if (e.status == 402) return 'Couple Room ke liye CP Room Pass chahiye. CP page se lo.';
    if (e.status == 403 && e.message.isEmpty) return "You don't have access to this room.";
    return e.message;
  }
  return 'Something went wrong. Try again.';
}

/* ---------------- Room chat ---------------- */

class RoomChatLine {
  final String key;
  final String? id, senderId, senderName, imageUrl;
  final String text;
  final bool official;
  final int at;

  /// text, join (someone came in), system, or gift (with [gift]).
  final String kind;
  final GiftEvent? gift;
  const RoomChatLine({required this.key, this.id, this.senderId, this.senderName, required this.text, this.imageUrl, this.official = false, required this.at, this.kind = 'text', this.gift});

  static RoomChatLine? read(dynamic raw) {
    final d = obj(raw);
    if (d == null) return null;
    final text = [d['message'], d['content'], d['text']].whereType<String>().firstOrNull;
    final image = d['imageUrl'] is String && (d['imageUrl'] as String).isNotEmpty ? d['imageUrl'] as String : null;
    if ((text == null || text.trim().isEmpty) && image == null) return null;
    final sender = obj(d['sender']) ?? obj(d['user']);
    final id = _id(firstOf(d, const ['id', 'messageId']));
    final senderId = _id(firstOf(d, const ['senderId', 'senderUserId', 'userId', 'authorId'])) ?? (sender == null ? null : _id(sender['id']));
    final created = str(firstOf(d, const ['createdAt', 'sentAt', 'timestamp']));
    return RoomChatLine(
      key: id != null ? 'id:$id' : 'x:$senderId|$created|${text ?? image}',
      id: id,
      senderId: senderId,
      senderName: str(firstOf(d, const ['senderName', 'senderFullName', 'userName', 'fullName', 'displayName'])) ??
          (sender == null ? null : str(firstOf(sender, const ['fullName', 'name', 'displayName']))),
      text: text ?? '',
      imageUrl: image,
      official: d['senderOfficial'] == true,
      at: (created == null ? null : DateTime.tryParse(created)?.millisecondsSinceEpoch) ?? DateTime.now().millisecondsSinceEpoch,
    );
  }
}

String roomChatTopic(String roomId) => '/topic/voice-rooms/${Uri.encodeComponent(roomId)}/chat';
String roomChatSend(String roomId) => '/app/voice-rooms/${Uri.encodeComponent(roomId)}/chat';

Future<List<RoomChatLine>> getRoomChatHistory(String roomId, {int limit = 50}) async {
  final l = [for (final m in _arr(await Api.instance.call('/api/voice-rooms/${Uri.encodeComponent(roomId)}/chat?limit=$limit', auth: true, forbiddenIsAccess: true))) ?RoomChatLine.read(m)];
  l.sort((a, b) => a.at.compareTo(b.at));
  return l;
}

Future<RoomChatLine?> sendRoomChatHttp(String roomId, String message) async =>
    RoomChatLine.read(await Api.instance.call('/api/voice-rooms/${Uri.encodeComponent(roomId)}/chat', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'message': message}));

/// Unsend your own room chat message: it disappears for everyone in the room.
Future<void> unsendRoomChat(String roomId, String messageId) async {
  await Api.instance.call('/api/voice-rooms/${Uri.encodeComponent(roomId)}/chat/${Uri.encodeComponent(messageId)}', method: 'DELETE', auth: true, forbiddenIsAccess: true);
}

/* ---------------- Gifts ---------------- */

class Gift {
  final String id, name, category;
  final int price, sortOrder;
  final String? imageUrl, animationUrl, animationFormat, soundUrl;
  final int? vipLevel, charm, luckyMax, frameDays;
  final String? perk;

  /// The admin's "Server notification" switch: a big gift gets a message box and an app-wide banner.
  final bool announce;
  final bool offSale;

  /// The gift sheet tabs it shows in: its server category, plus the bundled gifts' own tabs (web setServerGifts).
  final List<String> tabs;
  const Gift({required this.id, required this.name, required this.category, required this.price, required this.sortOrder, this.imageUrl, this.vipLevel, this.offSale = false, this.animationUrl, this.animationFormat, this.soundUrl, this.charm, this.luckyMax, this.frameDays, this.perk, this.announce = false, List<String>? tabs})
      : tabs = tabs ?? const [];

  bool inTab(String t) => category == t || tabs.contains(t);

  /// 10,000 coins and up (the web's tier when a gift isn't bundled): a sparkle on its tile and a gold Send button.
  bool get legendary => price >= 10000;
}

List<Gift>? _catalog;
bool _catalogFresh = false;

/// The gifts the website ships its own art for (bharatxaryan lib/app/data.ts GIFTS): when the server has no picture or
/// animation for one, the website's bundled icon and MP4 (or SVGA) are used, as the web does.
/// id: (icon, animation, sound, tabs)
const Map<String, (String, String, String?, List<String>)> _bundledGifts = {
  'cupid-heart': ('/gifts/cupid-heart-icon.png?v=2', '/gifts/cupid-heart.mp4', null, ['Popular', 'Cute', 'Romantic', 'Legendary']),
  'sunset-romance': ('/gifts/sunset-romance-icon.png?v=2', '/gifts/sunset-romance.mp4', null, ['Popular', 'Romantic', 'Legendary']),
  'dragon': ('/gifts/dragon-icon.png?v=2', '/gifts/dragon.mp4', null, ['Popular', 'Royal', 'Legendary']),
  'princess-flower': ('/gifts/princess-flower-icon.png?v=2', '/gifts/princess-flower.mp4', null, ['Popular', 'Romantic', 'Legendary']),
  'love-fireworks': ('/gifts/love-fireworks-icon.png', '/gifts/love-fireworks.mp4', null, ['Popular', 'Romantic', 'Celebration', 'Legendary']),
  'god-of-wealth': ('/gifts/god-of-wealth-icon.png?v=2', '/gifts/god-of-wealth.mp4', null, ['Popular', 'Celebration', 'Royal', 'Legendary']),
  'city-fireworks': ('/gifts/city-fireworks-icon.png', '/gifts/city-fireworks.mp4', null, ['Popular', 'Celebration', 'Legendary']),
  'neon-racer': ('/gifts/neon-racer-icon.png', '/gifts/neon-racer.mp4?v=2', null, ['Popular', 'Royal', 'Legendary']),
  'star-prince': ('/gifts/star-prince-icon.png', '/gifts/star-prince.mp4?v=2', null, ['Popular', 'Royal', 'Legendary']),
  'savanna-king': ('/gifts/savanna-king-icon.png', '/gifts/savanna-king.mp4?v=2', null, ['Popular', 'Royal', 'Legendary']),
  'crystal-palace': ('/gifts/crystal-palace-icon.png', '/gifts/crystal-palace.mp4', null, ['Popular', 'Royal', 'Legendary']),
  'storm-guardian': ('/gifts/storm-guardian/icon.png', '/gifts/storm-guardian/gift.svga?v=3', '/gifts/storm-guardian/gift.mp3', ['Popular', 'Legendary']),
};

List<Gift> _readCatalog(dynamic raw) {
  final l = <Gift>[
    for (final x in _arr(raw))
      if (obj(x) case final o? when str(o['id']) != null && numOf(o['price']) != null && o['offSale'] != true)
        _readGift(o),
  ]..sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.price.compareTo(b.price));
  return l;
}

Gift _readGift(Map<String, dynamic> o) {
  final id = str(o['id'])!;
  final local = _bundledGifts[id];
  final category = str(o['category']) ?? 'Popular';
  final up = category.toUpperCase();
  // VIP and CP gifts live only in their own tab; the others keep their bundled tabs too
  final special = up.startsWith('VIP') || up == 'CP' || up.startsWith('CP ');
  final image = mediaSrc(o['imageUrl']);
  var anim = mediaSrc(o['animationUrl']);
  var format = str(o['animationFormat'])?.toUpperCase();
  var sound = mediaSrc(o['soundUrl']);
  if (anim == null && local != null) {
    anim = '$siteUrl${local.$2}';
    format = local.$2.contains('.svga') ? 'SVGA' : 'MP4';
    sound = local.$3 == null ? sound : '$siteUrl${local.$3}';
  }
  return Gift(
          id: id,
          name: str(o['name']) ?? id,
          category: category,
          tabs: special || local == null ? null : local.$4,
          price: numOf(o['price'])!.toInt(),
          sortOrder: numOf(o['sortOrder'])?.toInt() ?? 0,
          imageUrl: image ?? (local == null ? null : '$siteUrl${local.$1}'),
          animationUrl: anim,
          animationFormat: format,
          soundUrl: sound,
          vipLevel: o['vipLevel'] is num && (o['vipLevel'] as num) >= 1 ? (o['vipLevel'] as num).toInt() : null,
          charm: o['charm'] is num ? (o['charm'] as num).toInt() : null,
          luckyMax: o['luckyMax'] is num ? (o['luckyMax'] as num).toInt() : null,
          frameDays: o['frameDays'] is num ? (o['frameDays'] as num).toInt() : null,
          perk: str(o['perk']),
          announce: o['announce'] == true,
        );
}

/// The gift list: the copy kept on the phone at once (refreshed quietly once per start), else from the server.
Future<List<Gift>> getGiftCatalog() async {
  if (_catalog != null) return _catalog!;
  final kept = Snapshot.read('gifts');
  if (kept != null) {
    try {
      final l = _readCatalog(kept);
      if (l.isNotEmpty) {
        _catalog = l;
        unawaited(_refreshCatalog());
        return l;
      }
    } catch (_) {}
  }
  return _refreshCatalog();
}

Future<List<Gift>> _refreshCatalog() async {
  if (_catalogFresh && _catalog != null) return _catalog!;
  final raw = await Api.instance.call('/api/v1/gifts');
  final l = _readCatalog(raw);
  _catalogFresh = true;
  Snapshot.write('gifts', raw);
  return _catalog = l;
}

Gift? giftById(String id) => _catalog?.where((g) => g.id == id).firstOrNull;
/// The gift catalog as last loaded (null before the first load).
List<Gift>? giftCatalogCached() => _catalog;

class GiftEvent {
  final String eventId, fromUserId, toUserId, giftId;
  final int count, coins, senderBalance, earned;
  final int? charm;
  const GiftEvent(this.eventId, this.fromUserId, this.toUserId, this.giftId, this.count, this.coins, this.senderBalance, this.earned, this.charm);

  static GiftEvent? read(dynamic raw) {
    final d = obj(raw);
    if (d == null) return null;
    final e = _id(d['eventId']), f = _id(d['fromUserId']), t = _id(d['toUserId']), g = str(d['giftId']);
    final c = numOf(d['count']), coins = numOf(d['coins']);
    if (e == null || f == null || t == null || g == null || c == null || c == 0 || coins == null) return null;
    return GiftEvent(e, f, t, g, c.toInt(), coins.toInt(), numOf(d['senderBalance'])?.toInt() ?? 0, numOf(d['earned'])?.toInt() ?? 0, numOf(d['charm'])?.toInt());
  }
}

String roomGiftsTopic(String roomId) => '/topic/voice-rooms/${Uri.encodeComponent(roomId)}/gifts';

String _requestId() {
  final r = Random.secure();
  return '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-${List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join()}';
}

/// Sends a gift with real coins. Throws ApiError with the server's reason (e.g. not enough coins).
/// [fromBag]: a free gift out of your Bag. [message]: shown to everyone in the app with a big gift.
Future<GiftEvent> sendRoomGift(String roomId, String giftId, String toUserId, int count, {bool fromBag = false, String? message}) async {
  final m = message?.trim();
  final ev = GiftEvent.read(await Api.instance.call('${_room(roomId)}/gifts',
      method: 'POST', auth: true, forbiddenIsAccess: true, body: {'giftId': giftId, 'toUserId': _uid(toUserId), 'count': count, 'requestId': _requestId(), 'fromBag': fromBag, if (m != null && m.isNotEmpty) 'message': m}));
  if (ev == null) throw ApiError("The gift was sent, but the server's answer couldn't be read.", 200, ApiErrorCode.http);
  return ev;
}

/* ---------------- Contribution ---------------- */

/// Who gave the most in this room: (rows of userId, coins, rank; my coins; my rank).
Future<(List<({String userId, int coins, int rank})>, int, int?)> getContribution(String roomId, String period) async {
  final d = obj(await Api.instance.call('${_room(roomId)}/contribution?period=$period', auth: true, forbiddenIsAccess: true)) ?? const {};
  final me = obj(d['me']) ?? const {};
  return (
    [
      for (final r in _arr(d['rows']))
        if (obj(r) case final o? when _id(o['userId']) != null && numOf(o['coins']) != null)
          (userId: _id(o['userId'])!, coins: numOf(o['coins'])!.toInt(), rank: numOf(o['rank'])?.toInt() ?? 0),
    ],
    numOf(me['coins'])?.toInt() ?? 0,
    numOf(me['rank'])?.toInt(),
  );
}
