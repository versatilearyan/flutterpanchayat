/// Inside a voice room: live seat state, participants, room chat and gifts. The same calls and topics as the web app
/// (lib/api/room-state.ts, voice-rooms.ts, voice-room-chat.ts, gifts.ts, rewards.ts getGiftCatalog).
library;

import 'dart:math';

import 'client.dart';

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
}

/* ---------------- Participants ---------------- */

class RoomPerson {
  final String userId;
  final String? name, avatarUrl, role, frameUrl;

  /// Their VIP entry banner (an SVGA), played once when they join the room.
  final String? entryUrl;
  final int? vipLevel, level;
  const RoomPerson({required this.userId, this.name, this.avatarUrl, this.role, this.frameUrl, this.entryUrl, this.vipLevel, this.level});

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
    final frame = str(r['frameUrl']);
    final entry = str(r['entryAnimationUrl']);
    return RoomPerson(
      userId: userId,
      name: str(pick(const ['displayName', 'fullName', 'name', 'username', 'userName', 'nickname'])),
      avatarUrl: avatar != null && avatar.startsWith('https://') ? avatar : null,
      role: str(pick(const ['role', 'participantRole']))?.toUpperCase(),
      frameUrl: frame != null && frame.startsWith('https://') ? frame : null,
      entryUrl: entry != null && entry.startsWith('https://') ? entry : null,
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

/* ---------------- Gifts ---------------- */

class Gift {
  final String id, name, category;
  final int price, sortOrder;
  final String? imageUrl, animationUrl, animationFormat, soundUrl;
  final int? vipLevel;
  final bool offSale;
  const Gift({required this.id, required this.name, required this.category, required this.price, required this.sortOrder, this.imageUrl, this.vipLevel, this.offSale = false, this.animationUrl, this.animationFormat, this.soundUrl});
}

List<Gift>? _catalog;
Future<List<Gift>> getGiftCatalog() async {
  if (_catalog != null) return _catalog!;
  final l = <Gift>[
    for (final x in _arr(await Api.instance.call('/api/v1/gifts')))
      if (obj(x) case final o? when str(o['id']) != null && numOf(o['price']) != null && o['offSale'] != true)
        Gift(
          id: str(o['id'])!,
          name: str(o['name']) ?? str(o['id'])!,
          category: str(o['category']) ?? 'Popular',
          price: numOf(o['price'])!.toInt(),
          sortOrder: numOf(o['sortOrder'])?.toInt() ?? 0,
          imageUrl: mediaSrc(o['imageUrl']),
          animationUrl: mediaSrc(o['animationUrl']),
          animationFormat: str(o['animationFormat'])?.toUpperCase(),
          soundUrl: mediaSrc(o['soundUrl']),
          vipLevel: o['vipLevel'] is num && (o['vipLevel'] as num) >= 1 ? (o['vipLevel'] as num).toInt() : null,
        ),
  ]..sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.price.compareTo(b.price));
  return _catalog = l;
}

Gift? giftById(String id) => _catalog?.where((g) => g.id == id).firstOrNull;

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
Future<GiftEvent> sendRoomGift(String roomId, String giftId, String toUserId, int count) async {
  final ev = GiftEvent.read(await Api.instance.call('${_room(roomId)}/gifts',
      method: 'POST', auth: true, forbiddenIsAccess: true, body: {'giftId': giftId, 'toUserId': _uid(toUserId), 'count': count, 'requestId': _requestId(), 'fromBag': false}));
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
