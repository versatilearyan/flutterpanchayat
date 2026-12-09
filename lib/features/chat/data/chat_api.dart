/// Private chat (/api/v1/chat), the same calls and the same defensive reading as the web app's lib/api/chat.ts.
library;

import 'dart:typed_data';

import 'package:panchayat/features/profile/data/remarks.dart';
import 'package:panchayat/core/network/api_client.dart';

const chatPageSize = 30;
const chatImageMaxBytes = 5 * 1024 * 1024;
const chatTextMax = 1000;

class ChatMessage {
  final String id;
  final String conversationId;
  final String? senderId;

  /// TEXT, IMAGE, SYSTEM, VIEW_ONCE … upper-case, as the server sends it.
  final String type;
  final String? text;
  final String? imageUrl;
  final String? createdAt;

  /// ms since epoch, or null when unknown.
  final int? at;
  final bool? read;
  final String? title;
  final String? actionLabel;
  final String? actionUrl;
  final bool official;

  /// View Once photos: SENT, OPENED or EXPIRED.
  final String? viewOnce;

  const ChatMessage({
    required this.id,
    required this.conversationId,
    this.senderId,
    required this.type,
    this.text,
    this.imageUrl,
    this.createdAt,
    this.at,
    this.read,
    this.title,
    this.actionLabel,
    this.actionUrl,
    this.official = false,
    this.viewOnce,
  });
}

String? _first(Map d, List<String> keys) {
  for (final k in keys) {
    final v = str(d[k]);
    if (v != null) return v;
  }
  return null;
}

int? _ms(String? iso) => iso == null ? null : DateTime.tryParse(iso)?.millisecondsSinceEpoch;

ChatMessage? readMessage(dynamic raw, [String? fallbackConversationId]) {
  final d = obj(raw);
  if (d == null) return null;
  final id = _first(d, ['id', 'messageId']);
  final conversationId = _first(d, ['conversationId']) ?? fallbackConversationId;
  if (id == null || conversationId == null) return null;
  final sender = obj(d['sender']);
  final createdAt = _first(d, ['createdAt', 'sentAt', 'timestamp']);
  final imageUrl = _first(d, ['imageUrl']);
  final type = (_first(d, ['messageType', 'type']) ?? (imageUrl != null ? 'IMAGE' : 'TEXT')).toUpperCase();
  final read = d['read'] is bool
      ? d['read'] as bool
      : d['isRead'] is bool
          ? d['isRead'] as bool
          : d.containsKey('readAt')
              ? d['readAt'] != null
              : null;
  final vo = d['viewOnce'];
  return ChatMessage(
    id: id,
    conversationId: conversationId,
    senderId: _first(d, ['senderId', 'senderUserId', 'fromUserId', 'userId']) ?? (sender != null ? str(sender['id']) : null),
    type: type,
    text: _first(d, ['message', 'content', 'text', 'body']),
    imageUrl: imageUrl,
    createdAt: createdAt,
    at: _ms(createdAt),
    read: read,
    title: str(d['title']),
    actionLabel: str(d['actionLabel']),
    actionUrl: str(d['actionUrl']),
    official: d['official'] == true || type == 'SYSTEM',
    viewOnce: vo == 'SENT' || vo == 'OPENED' || vo == 'EXPIRED' ? vo as String : null,
  );
}

/// Oldest first; ties (or unknown times) by numeric id.
int byTime(ChatMessage a, ChatMessage b) {
  final ta = a.at ?? 1 << 62, tb = b.at ?? 1 << 62;
  if (ta != tb) return ta.compareTo(tb);
  final na = int.tryParse(a.id), nb = int.tryParse(b.id);
  return na != null && nb != null ? na.compareTo(nb) : a.id.compareTo(b.id);
}

/// Merge by id (newer copies win), oldest first.
List<ChatMessage> mergeMessages(List<ChatMessage> list, List<ChatMessage> add) {
  final map = {for (final m in list) m.id: m};
  for (final m in add) {
    map[m.id] = m;
  }
  return map.values.toList()..sort(byTime);
}

class RoomRef {
  final String roomId;
  final String name;
  final String? game;
  const RoomRef(this.roomId, this.name, this.game);

  static RoomRef? read(dynamic raw) {
    final r = obj(raw);
    final id = r == null ? null : str(r['roomId']);
    return r == null || id == null ? null : RoomRef(id, str(r['name']) ?? 'a room', str(r['game']));
  }
}

class ChatConversation {
  final String id;
  final String? otherUserId;

  /// Their own name (a group: its name).
  final String? ownName;

  /// What's shown: the private name you gave them ("Change name"; only you see it), else their own.
  String? get otherName => (!group ? Remarks.of(otherUserId) : null) ?? ownName;
  final String? otherAvatarUrl;
  final String? lastMessage;
  final String? lastMessageType;
  final String? lastAt;
  final int? unreadCount;
  final bool group;
  final int? memberCount;
  final String? myRole;
  final bool muted;
  final bool blockedByMe;
  final bool blockedMe;
  final bool otherOnline;
  final String? otherPublicId;
  final String? lastSenderId;

  /// PENDING: a message request waiting for your answer.
  final bool pendingRequest;

  /// PENDING / DECLINED: your request to them.
  final String theirRequestState;
  final bool systemConversation;
  final String? systemKind;
  final bool pinned;
  final bool official;
  final RoomRef? otherRoom;

  const ChatConversation({
    required this.id,
    this.otherUserId,
    String? otherName,
    this.otherAvatarUrl,
    this.lastMessage,
    this.lastMessageType,
    this.lastAt,
    this.unreadCount,
    this.group = false,
    this.memberCount,
    this.myRole,
    this.muted = false,
    this.blockedByMe = false,
    this.blockedMe = false,
    this.otherOnline = false,
    this.otherPublicId,
    this.lastSenderId,
    this.pendingRequest = false,
    this.theirRequestState = 'ACCEPTED',
    this.systemConversation = false,
    this.systemKind,
    this.pinned = false,
    this.official = false,
    this.otherRoom,
  }) : ownName = otherName;

  ChatConversation copyWith({int? unreadCount, String? lastMessage, String? lastMessageType, String? lastAt, String? lastSenderId, bool? muted, bool? pendingRequest, bool? blockedByMe}) =>
      ChatConversation(
        id: id,
        otherUserId: otherUserId,
        otherName: ownName,
        otherAvatarUrl: otherAvatarUrl,
        lastMessage: lastMessage ?? this.lastMessage,
        lastMessageType: lastMessageType ?? this.lastMessageType,
        lastAt: lastAt ?? this.lastAt,
        unreadCount: unreadCount ?? this.unreadCount,
        group: group,
        memberCount: memberCount,
        myRole: myRole,
        muted: muted ?? this.muted,
        blockedByMe: blockedByMe ?? this.blockedByMe,
        blockedMe: blockedMe,
        otherOnline: otherOnline,
        otherPublicId: otherPublicId,
        lastSenderId: lastSenderId ?? this.lastSenderId,
        pendingRequest: pendingRequest ?? this.pendingRequest,
        theirRequestState: theirRequestState,
        systemConversation: systemConversation,
        systemKind: systemKind,
        pinned: pinned,
        official: official,
        otherRoom: otherRoom,
      );
}

const _idPairs = [
  ['user1Id', 'user2Id'],
  ['userAId', 'userBId'],
  ['participantOneId', 'participantTwoId'],
  ['firstUserId', 'secondUserId'],
  ['senderId', 'recipientId'],
];

/// A short preview line for a message.
String previewOf(ChatMessage m) => switch (m.type) {
      'IMAGE' => '📷 Photo',
      'VIEW_ONCE' => '👁 View once photo',
      'SYSTEM' when m.title != null => '${m.title}: ${m.text ?? ''}',
      _ => m.text ?? '',
    };

ChatConversation? readConversation(dynamic raw, [String? myId]) {
  final d = obj(raw);
  if (d == null) return null;
  final id = _first(d, ['id', 'conversationId']);
  if (id == null) return null;
  final nested = obj(d['otherUser']) ?? obj(d['otherParticipant']) ?? obj(d['participant']) ?? obj(d['recipient']) ?? obj(d['peer']);
  var otherUserId = _first(d, ['otherUserId', 'otherParticipantId', 'participantId', 'recipientUserId', 'recipientId', 'peerUserId']) ??
      (nested != null ? str(nested['id']) ?? str(nested['userId']) : null);
  var other = nested;
  if (otherUserId == null && myId != null) {
    final list = d['participants'] is List ? d['participants'] as List : (d['participantIds'] is List ? d['participantIds'] as List : null);
    if (list != null) {
      for (final p in list) {
        final o = obj(p);
        final pid = o != null ? str(o['id']) ?? str(o['userId']) : str(p);
        if (pid != null && pid != myId) {
          otherUserId = pid;
          other = o;
          break;
        }
      }
    }
    for (final pair in _idPairs) {
      if (otherUserId != null) break;
      final x = str(d[pair[0]]), y = str(d[pair[1]]);
      if (x != null && y != null) otherUserId = x == myId ? y : (y == myId ? x : null);
    }
  }
  final lastObj = obj(d['lastMessage']);
  final last = lastObj != null ? readMessage(lastObj, id) : null;
  final unread = d['unreadCount'] is num ? (d['unreadCount'] as num).floor().clamp(0, 1 << 30) : null;
  final group = d['kind'] == 'GROUP';
  final role = d['myRole'];
  return ChatConversation(
    id: id,
    otherUserId: otherUserId,
    otherName: _first(d, ['otherUserName', 'otherName', 'recipientName', 'otherFullName']) ?? (other != null ? _first(other, ['fullName', 'name', 'displayName']) : null),
    otherAvatarUrl: _first(d, ['otherUserAvatarUrl', 'otherAvatarUrl']) ??
        (group ? _first(d, ['otherUserAvatar']) : null) ??
        (other != null ? _first(other, ['avatarUrl', 'profileImageUrl']) : null),
    lastMessage: last != null ? previewOf(last) : _first(d, ['lastMessage', 'lastMessagePreview', 'lastMessageText']),
    lastMessageType: last?.type ?? _first(d, ['lastMessageType'])?.toUpperCase(),
    lastAt: last?.createdAt ?? _first(d, ['lastMessageAt', 'lastMessageTime', 'updatedAt']),
    unreadCount: unread,
    group: group,
    memberCount: d['memberCount'] is num ? (d['memberCount'] as num).toInt() : null,
    myRole: role == 'OWNER' || role == 'ADMIN' || role == 'MEMBER' ? role as String : null,
    muted: d['muted'] == true,
    blockedByMe: d['blockedByMe'] == true,
    blockedMe: d['blockedMe'] == true,
    otherOnline: d['otherOnline'] == true,
    otherPublicId: str(d['otherPublicId']),
    lastSenderId: str(d['lastSenderId']),
    pendingRequest: d['requestState'] == 'PENDING',
    theirRequestState: d['theirRequestState'] == 'PENDING' || d['theirRequestState'] == 'DECLINED' ? d['theirRequestState'] as String : 'ACCEPTED',
    systemConversation: d['systemConversation'] == true,
    systemKind: d['systemKind'] == 'MUNSHI' ? 'MUNSHI' : (d['systemKind'] == 'SARPANCH' ? 'SARPANCH' : null),
    pinned: d['pinned'] == true,
    official: d['official'] == true,
    otherRoom: RoomRef.read(d['otherRoom']),
  );
}

String _conv(String id) => '/api/v1/chat/conversations/${Uri.encodeComponent(id)}';
Object _asId(String id) => RegExp(r'^\d+$').hasMatch(id) ? int.parse(id) : id;

Future<void> acceptChatRequest(String conversationId) =>
    Api.instance.call('${_conv(conversationId)}/accept', method: 'POST', auth: true, forbiddenIsAccess: true);

Future<void> declineChatRequest(String conversationId) =>
    Api.instance.call('${_conv(conversationId)}/decline', method: 'POST', auth: true, forbiddenIsAccess: true);

class ActivePerson {
  final String userId;
  final String name;
  final String? avatarUrl;
  final RoomRef? room;
  const ActivePerson(this.userId, this.name, this.avatarUrl, this.room);
}

/// People you chat with or follow who are online now, with the room they're in.
Future<List<ActivePerson>> getActiveNow() async {
  final raw = await Api.instance.call('/api/v1/friends/active?limit=30', auth: true, forbiddenIsAccess: true);
  return [
    for (final x in (raw is List ? raw : const []))
      if (obj(x) case final o? when str(o['userId']) != null)
        ActivePerson(str(o['userId'])!, str(o['name']) ?? 'Someone', str(o['avatarUrl']), RoomRef.read(o['room'])),
  ];
}

Future<ChatConversation> createConversation(String recipientUserId, [String? myId]) async {
  final r = readConversation(await Api.instance.call('/api/v1/chat/conversations', method: 'POST', auth: true, body: {'recipientUserId': _asId(recipientUserId)}), myId);
  if (r == null) throw ApiError("The server didn't send back a conversation.", 200, ApiErrorCode.http);
  return r;
}

Future<List<ChatConversation>> getConversations([String? myId]) async {
  final body = await Api.instance.call('/api/v1/chat/conversations', auth: true);
  final rows = body is List ? body : (obj(body)?['content'] is List ? obj(body)!['content'] as List : null);
  if (rows == null) throw ApiError("The server sent your chats in a shape the app couldn't read.", 200, ApiErrorCode.http);
  final seen = <String>{};
  return [for (final r in rows) ?readConversation(r, myId)].where((c) => seen.add(c.id)).toList();
}

class ChatPage {
  final List<ChatMessage> messages;
  final int page;
  final bool last;
  const ChatPage(this.messages, this.page, this.last);
}

/// One page of history (page 0 = newest), oldest first inside the page.
Future<ChatPage> getMessages(String conversationId, {int page = 0, int size = chatPageSize}) async {
  final s = size.clamp(1, 100);
  final body = obj(await Api.instance.call('${_conv(conversationId)}/messages?page=$page&size=$s', auth: true));
  if (body == null || body['content'] is! List) throw ApiError("The server sent messages in a shape the app couldn't read.", 200, ApiErrorCode.http);
  final content = body['content'] as List;
  final meta = obj(body['page']) ?? body;
  final number = meta['number'] is num ? (meta['number'] as num).toInt() : page;
  final totalPages = meta['totalPages'] is num ? (meta['totalPages'] as num).toInt() : null;
  final last = body['last'] is bool ? body['last'] as bool : (totalPages != null ? number + 1 >= totalPages : content.length < s);
  final messages = [for (final r in content) ?readMessage(r, conversationId)]..sort(byTime);
  return ChatPage(messages, number, last);
}

Future<ChatMessage?> sendTextMessage(String conversationId, String text) async =>
    readMessage(await Api.instance.call('${_conv(conversationId)}/messages', method: 'POST', auth: true, body: {'message': text}), conversationId);

/// A photo being checked before it's sent (AI moderation): it arrives in the chat once approved.
class PendingPhoto {
  final String mediaId;
  final String status;
  const PendingPhoto(this.mediaId, this.status);
}

/// Returns a ChatMessage, a PendingPhoto, or null.
Future<Object?> sendImageMessage(String conversationId, Uint8List bytes, String filename, {String? myId, bool viewOnce = false}) async {
  final body = obj(await Api.instance.call(
    '${_conv(conversationId)}/messages/image${viewOnce ? '?viewOnce=true' : ''}',
    method: 'POST',
    auth: true,
    files: [UploadFile('file', bytes, filename)],
    timeout: const Duration(seconds: 60),
  ));
  final mod = obj(body?['moderation']);
  if (mod != null && mod['mediaId'] is String) {
    if (mod['status'] == 'REJECTED') throw ApiError('Yeh photo community rules ke khilaaf lagti hai, isliye nahi bheji gayi.', 422, ApiErrorCode.http);
    return PendingPhoto(mod['mediaId'] as String, '${mod['status']}');
  }
  return readMessage(body, conversationId);
}

/// Chat photos, downloaded once per app session.
final Map<String, Future<Uint8List>> _photoCache = {};

Future<Uint8List> loadChatPhoto(String conversationId, String messageId) {
  final key = '$conversationId/$messageId';
  final hit = _photoCache[key];
  if (hit != null) return hit;
  Future<Uint8List> fetch() => Api.instance.bytes('${_conv(conversationId)}/messages/${Uri.encodeComponent(messageId)}/image');
  final p = fetch().catchError((Object e) async {
    if (e is ApiError && (e.status == 401 || e.status == 403 || e.status == 404)) throw e;
    await Future<void>.delayed(const Duration(milliseconds: 800));
    return fetch();
  });
  p.catchError((_) {
    _photoCache.remove(key);
    return Uint8List(0);
  });
  _photoCache[key] = p;
  if (_photoCache.length > 150) _photoCache.remove(_photoCache.keys.first);
  return p;
}

/// The photo you just sent: shown from your own bytes, never downloaded.
void rememberChatPhoto(String conversationId, String messageId, Uint8List bytes) => _photoCache['$conversationId/$messageId'] = Future.value(bytes);

/// Opens a View Once photo (the recipient, once).
Future<Uint8List> openViewOnce(String conversationId, String messageId) async {
  try {
    return await Api.instance.bytes('${_conv(conversationId)}/messages/${Uri.encodeComponent(messageId)}/view-once', method: 'POST');
  } on ApiError catch (e) {
    throw ApiError(
      e.status == 410
          ? 'Yeh photo pehle hi khul chuki hai ya expire ho gayi.'
          : e.status == 403
              ? 'Yeh photo sirf jisko bheji gayi woh khol sakta hai.'
              : e.status == 409
                  ? 'Photo khul rahi hai…'
                  : 'Photo abhi nahi khuli. Phir try karo.',
      e.status,
      e.code,
    );
  }
}

Future<void> markConversationRead(String conversationId) => Api.instance.call('${_conv(conversationId)}/read', method: 'POST', auth: true);

/// (unread messages, unread chats or null).
Future<(int, int?)> getUnreadCount() async {
  final d = obj(await Api.instance.call('/api/v1/chat/unread-count', auth: true));
  final n = numOf(d?['unreadCount']);
  if (n == null) throw ApiError("The server sent the unread count in a shape the app couldn't read.", 200, ApiErrorCode.http);
  final chats = numOf(d?['unreadChats']);
  return (n.floor().clamp(0, 1 << 30), chats?.floor().clamp(0, 1 << 30));
}

/// A short message for a chat error.
String chatErrorText(Object e, String action) {
  if (e is ApiError) {
    if (const [ApiErrorCode.network, ApiErrorCode.timeout, ApiErrorCode.unauthorized, ApiErrorCode.config, ApiErrorCode.ngrokInterstitial].contains(e.code)) return e.message;
    if (e.status == 413) return 'That image is too big. Pick one under 5 MB.';
    if (e.status == 403 && e.message.isNotEmpty && !RegExp('session', caseSensitive: false).hasMatch(e.message)) return e.message;
    if (e.status == 403) return action == 'open' ? "You can't message this person." : "You're not part of this chat.";
    if (e.status == 404) return action == 'open' ? "This person couldn't be found." : "This chat doesn't exist any more.";
    if (e.status == 429) return "You're sending too fast. Wait a moment.";
    if (e.status >= 500) return action == 'load' ? "Couldn't load messages. The server had a problem." : 'The server had a problem. Try again.';
    if (e.message.isNotEmpty) return e.message;
  }
  return action == 'send' || action == 'image' ? "Couldn't send. Try again." : "Couldn't load. Try again.";
}

Future<void> setChatMuted(String conversationId, bool on) => Api.instance.call('${_conv(conversationId)}/mute', method: 'PUT', auth: true, forbiddenIsAccess: true, body: {'on': on});
Future<void> unsendMessage(String conversationId, String messageId) =>
    Api.instance.call('${_conv(conversationId)}/messages/${Uri.encodeComponent(messageId)}', method: 'DELETE', auth: true, forbiddenIsAccess: true);
Future<void> hideMessage(String conversationId, String messageId) =>
    Api.instance.call('${_conv(conversationId)}/messages/${Uri.encodeComponent(messageId)}/hide', method: 'POST', auth: true, forbiddenIsAccess: true);
Future<void> clearChat(String conversationId) => Api.instance.call('${_conv(conversationId)}/clear', method: 'POST', auth: true, forbiddenIsAccess: true);
Future<void> clearAllChats() => Api.instance.call('/api/v1/chat/conversations/clear-all', method: 'POST', auth: true, forbiddenIsAccess: true);
Future<void> setUserBlocked(String userId, bool on) =>
    Api.instance.call('/api/v1/chat/blocks/${Uri.encodeComponent(userId)}', method: on ? 'PUT' : 'DELETE', auth: true, forbiddenIsAccess: true);

class Presence {
  final bool online;
  final String? lastSeenAt;
  const Presence(this.online, this.lastSeenAt);
}

Future<Map<String, Presence>> getPresence(List<String> userIds) async {
  final list = userIds.where((x) => RegExp(r'^\d+$').hasMatch(x)).take(200).toList();
  if (list.isEmpty) return {};
  final d = obj(await Api.instance.call('/api/v1/presence?ids=${list.join(',')}', auth: true, forbiddenIsAccess: true)) ?? const {};
  return {
    for (final e in d.entries)
      if (obj(e.value) case final o?) e.key: Presence(o['online'] == true, str(o['lastSeenAt'])),
  };
}

/// "online", "last seen 5m ago", or "".
String presenceText(Presence? p) {
  if (p == null) return '';
  if (p.online) return 'online';
  final at = _ms(p.lastSeenAt);
  if (at == null) return '';
  final m = ((DateTime.now().millisecondsSinceEpoch - at) / 60000).round().clamp(0, 1 << 30);
  if (m < 1) return 'last seen just now';
  if (m < 60) return 'last seen ${m}m ago';
  final h = (m / 60).round();
  if (h < 24) return 'last seen ${h}h ago';
  final d = DateTime.fromMillisecondsSinceEpoch(at);
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return 'last seen ${d.day} ${months[d.month - 1]}';
}
