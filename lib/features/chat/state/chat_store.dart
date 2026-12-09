/// Your chats: the inbox, open threads, live messages, typing and who's online (the web app's lib/app/chat-store.tsx).
library;

import 'dart:async';
import 'package:flutter/foundation.dart';

import 'package:panchayat/features/chat/data/chat_api.dart';
import 'package:panchayat/features/profile/data/users_api.dart';
import 'package:panchayat/core/realtime/stomp.dart';

class Thread {
  List<ChatMessage> messages;
  int page;
  bool last;
  bool loading;
  String? error;
  Thread({this.messages = const [], this.page = 0, this.last = false, this.loading = false, this.error});
}

/// A message on its way: shown greyed until the server has it.
class Outgoing {
  final String tempId;
  final String conversationId;
  final bool image;
  final String? text;
  final Uint8List? bytes;
  final bool viewOnce;

  /// sending, checking (photo moderation) or failed.
  String status;
  String? error;
  String? mediaId;
  Outgoing({required this.tempId, required this.conversationId, required this.image, this.text, this.bytes, this.viewOnce = false, this.status = 'sending'});
}

class ChatStore extends ChangeNotifier {
  ChatStore(this.myId) {
    current = this;
  }

  /// The signed-in user's store, for screens opened above the shell (rooms, games) that have no [ChatScope].
  static ChatStore? current;

  /// Your user id (to tell your messages apart).
  String? myId;

  List<ChatConversation>? inbox;
  bool inboxLoading = false;
  String? inboxError;
  final Map<String, Thread> threads = {};
  final List<Outgoing> outgoing = [];
  final Map<String, Presence> presence = {};

  /// conversationId → userId → name, while they type.
  final Map<String, Map<String, ({String name, int until})>> _typing = {};
  int unread = 0;

  /// Profile pictures fetched for people the chat list sends without one (userId → url, or null when they have none).
  final Map<String, String?> avatars = {};
  final Set<String> _open = {};
  final Map<String, int> _typingSent = {};
  final List<VoidCallback> _unsubs = [];
  Timer? _typingSweep;
  bool _started = false;
  int _tmp = 0;

  void start() {
    if (_started) return;
    _started = true;
    final rt = Realtime.instance;
    _unsubs.add(rt.subscribe('/user/queue/chat', _onLiveMessage));
    _unsubs.add(rt.subscribe('/topic/presence', (b) {
      final o = b is Map ? b : null;
      final id = o?['userId'];
      if (id is! String) return;
      presence[id] = Presence(o!['online'] == true, o['lastSeenAt'] is String ? o['lastSeenAt'] as String : presence[id]?.lastSeenAt);
      notifyListeners();
    }));
    _unsubs.add(rt.subscribe('/user/queue/chat.typing', (b) {
      final o = b is Map ? b : null;
      final conv = '${o?['conversationId'] ?? ''}', uid = '${o?['userId'] ?? ''}';
      if (conv.isEmpty || uid.isEmpty) return;
      final here = _typing.putIfAbsent(conv, () => {});
      if (o!['typing'] == false) {
        here.remove(uid);
      } else {
        here[uid] = (name: o['name'] is String && (o['name'] as String).isNotEmpty ? o['name'] as String : 'Someone', until: DateTime.now().millisecondsSinceEpoch + 6000);
      }
      notifyListeners();
    }));
    _unsubs.add(rt.subscribe('/user/queue/chat.events', (b) {
      final o = b is Map ? b : null;
      if (o != null && o['type'] == 'MESSAGE_DELETED' && o['conversationId'] != null && o['messageId'] != null) {
        dropMessage('${o['conversationId']}', '${o['messageId']}');
        return;
      }
      loadInbox(force: true);
    }));
    _unsubs.add(rt.subscribe('/user/queue/notify', (b) {
      final o = b is Map ? b : null;
      if (o == null || o['purpose'] != 'CHAT_IMAGE' || o['mediaId'] is! String) return;
      final i = outgoing.indexWhere((x) => x.mediaId == o['mediaId']);
      if (i < 0) return;
      if ('${o['type']}'.contains('REJECT')) {
        outgoing[i]
          ..status = 'failed'
          ..error = 'Yeh photo community rules ke khilaaf lagti hai, isliye nahi bheji gayi.';
      } else {
        outgoing.removeAt(i); // approved: it arrives as a normal message
      }
      notifyListeners();
    }));
    _typingSweep = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now().millisecondsSinceEpoch;
      var changed = false;
      for (final here in _typing.values) {
        final before = here.length;
        here.removeWhere((_, v) => v.until <= now);
        if (here.length != before) changed = true;
      }
      if (changed) notifyListeners();
    });
    refreshUnread();
  }

  @override
  void dispose() {
    if (current == this) current = null;
    for (final u in _unsubs) {
      u();
    }
    _typingSweep?.cancel();
    super.dispose();
  }

  /// Names typing in a conversation.
  List<String> typingIn(String conversationId) => (_typing[conversationId] ?? const {}).values.map((v) => v.name).toList();

  Future<void> refreshUnread() async {
    try {
      unread = (await getUnreadCount()).$1;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadInbox({bool force = false}) async {
    if (inboxLoading || (!force && inbox != null)) return;
    inboxLoading = true;
    notifyListeners();
    try {
      final list = await getConversations(myId);
      inbox = list;
      inboxError = null;
      watchPresence([for (final c in list) ?c.otherUserId]);
      _fetchAvatars([for (final c in list) if (!c.group && c.otherAvatarUrl == null) ?c.otherUserId]);
    } catch (e) {
      inboxError = chatErrorText(e, 'load');
    } finally {
      inboxLoading = false;
      notifyListeners();
    }
  }

  String? avatarOf(String? userId) => userId == null ? null : avatars[userId];

  /// Their public profile picture, a few at a time (like the web app's usePublicProfile in each row).
  Future<void> _fetchAvatars(List<String> ids) async {
    final todo = ids.where((id) => !avatars.containsKey(id)).toSet().toList();
    for (final id in todo) {
      avatars[id] = null;
    }
    for (var i = 0; i < todo.length; i += 4) {
      await Future.wait(todo.skip(i).take(4).map((id) async {
        try {
          avatars[id] = (await getPublicProfile(id)).avatarUrl;
        } catch (_) {}
      }));
      notifyListeners();
    }
  }

  ChatConversation? conversation(String id) => inbox?.where((c) => c.id == id).firstOrNull;

  Future<void> watchPresence(List<String> ids) async {
    try {
      presence.addAll(await getPresence(ids));
      notifyListeners();
    } catch (_) {}
  }

  /// The conversation with this person (made if there is none yet).
  Future<String> conversationWith(String userId) async {
    final known = inbox?.where((c) => !c.group && c.otherUserId == userId).firstOrNull;
    if (known != null) return known.id;
    final c = await createConversation(userId, myId);
    loadInbox(force: true);
    return c.id;
  }

  /// A thread opened on screen: loads the newest page and marks it read.
  void openThread(String id) {
    _open.add(id);
    final t = threads[id];
    if (t == null || t.messages.isEmpty) _loadPage(id, 0);
    _markRead(id);
  }

  void closeThread(String id) => _open.remove(id);

  Future<void> loadOlder(String id) async {
    final t = threads[id];
    if (t == null || t.last || t.loading) return;
    await _loadPage(id, t.page + 1);
  }

  Future<void> _loadPage(String id, int page) async {
    final t = threads.putIfAbsent(id, () => Thread());
    t.loading = true;
    t.error = null;
    notifyListeners();
    try {
      final p = await getMessages(id, page: page);
      t.messages = mergeMessages(t.messages, p.messages);
      t.page = p.page;
      t.last = p.last;
    } catch (e) {
      t.error = chatErrorText(e, 'load');
    } finally {
      t.loading = false;
      notifyListeners();
    }
  }

  Future<void> retryThread(String id) => _loadPage(id, 0);

  /// Quietly catches up on what came while the app was away or offline (LiveRefresh): the unread count, the chat list
  /// and the newest messages of the chats open now, merged in place (no spinner, the list doesn't jump).
  Future<void> catchUp() async {
    await refreshUnread();
    if (inbox != null && !inboxLoading) {
      try {
        final list = await getConversations(myId);
        inbox = list;
        inboxError = null;
        notifyListeners();
      } catch (_) {}
    }
    for (final id in [..._open]) {
      final t = threads[id];
      if (t == null || t.loading) continue;
      try {
        final p = await getMessages(id, page: 0);
        t.messages = mergeMessages(t.messages, p.messages);
        t.error = null;
        notifyListeners();
        unawaited(_markRead(id));
      } catch (_) {}
    }
  }

  Future<void> _markRead(String id) async {
    final i = inbox?.indexWhere((c) => c.id == id) ?? -1;
    if (i >= 0 && (inbox![i].unreadCount ?? 0) > 0) {
      inbox![i] = inbox![i].copyWith(unreadCount: 0);
      notifyListeners();
    }
    try {
      await markConversationRead(id);
    } catch (_) {}
    refreshUnread();
  }

  /// Puts a message in its thread and the inbox preview. Returns whether the conversation was known.
  bool _take(ChatMessage m) {
    final t = threads[m.conversationId];
    if (t != null) t.messages = mergeMessages(t.messages, [m]);
    final i = inbox?.indexWhere((c) => c.id == m.conversationId) ?? -1;
    if (i >= 0) {
      final c = inbox![i];
      final mine = m.senderId != null && m.senderId == myId;
      final updated = c.copyWith(
        lastMessage: previewOf(m),
        lastMessageType: m.type,
        lastAt: m.createdAt,
        lastSenderId: m.senderId,
        unreadCount: mine || _open.contains(c.id) ? c.unreadCount : (c.unreadCount ?? 0) + 1,
      );
      inbox!
        ..removeAt(i)
        ..insert(0, updated);
    }
    notifyListeners();
    return i >= 0;
  }

  void _onLiveMessage(dynamic body) {
    final m = readMessage(body);
    if (m == null) return;
    if (m.senderId != null) _typing[m.conversationId]?.remove(m.senderId);
    final known = _take(m);
    if (!known) loadInbox(force: true);
    if (m.senderId != myId) {
      if (_open.contains(m.conversationId)) {
        _markRead(m.conversationId);
      } else {
        refreshUnread();
      }
    }
  }

  void dropMessage(String conversationId, String messageId) {
    final t = threads[conversationId];
    if (t != null) t.messages = t.messages.where((m) => m.id != messageId).toList();
    notifyListeners();
    loadInbox(force: true);
  }

  void clearedLocally([String? conversationId]) {
    if (conversationId == null) {
      for (final t in threads.values) {
        t.messages = [];
      }
    } else {
      threads[conversationId]?.messages = [];
    }
    loadInbox(force: true);
    refreshUnread();
  }

  /// Sends text. Returns true once the server has it (the text box clears only then).
  Future<bool> sendText(String conversationId, String text) async {
    final o = Outgoing(tempId: 't${_tmp++}', conversationId: conversationId, image: false, text: text);
    outgoing.add(o);
    setTyping(conversationId, false);
    notifyListeners();
    try {
      final m = await sendTextMessage(conversationId, text);
      outgoing.remove(o);
      if (m != null) _take(m);
      notifyListeners();
      return true;
    } catch (e) {
      o
        ..status = 'failed'
        ..error = chatErrorText(e, 'send');
      notifyListeners();
      return false;
    }
  }

  Future<void> sendImage(String conversationId, Uint8List bytes, String filename, {bool viewOnce = false}) async {
    final o = Outgoing(tempId: 't${_tmp++}', conversationId: conversationId, image: true, bytes: bytes, viewOnce: viewOnce);
    outgoing.add(o);
    notifyListeners();
    await _uploadImage(o, filename);
  }

  Future<void> _uploadImage(Outgoing o, String filename) async {
    try {
      final r = await sendImageMessage(o.conversationId, o.bytes!, filename, myId: myId, viewOnce: o.viewOnce);
      if (r is PendingPhoto) {
        o
          ..status = 'checking'
          ..mediaId = r.mediaId;
      } else if (r is ChatMessage) {
        rememberChatPhoto(o.conversationId, r.id, o.bytes!);
        outgoing.remove(o);
        _take(r);
      } else {
        outgoing.remove(o);
      }
    } catch (e) {
      o
        ..status = 'failed'
        ..error = chatErrorText(e, 'image');
    }
    notifyListeners();
  }

  void retry(Outgoing o) {
    if (o.image) {
      o.status = 'sending';
      notifyListeners();
      _uploadImage(o, 'photo.jpg');
    } else {
      outgoing.remove(o);
      sendText(o.conversationId, o.text ?? '');
    }
  }

  void discard(Outgoing o) {
    outgoing.remove(o);
    notifyListeners();
  }

  /// "typing…" for the other people (sent at most every 2 s).
  void setTyping(String conversationId, bool on) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _typingSent[conversationId] ?? 0;
    if (on && now - last < 2000) return;
    if (!on && last == 0) return;
    _typingSent[conversationId] = on ? now : 0;
    try {
      Realtime.instance.publish('/app/chat.typing', {'conversationId': RegExp(r'^\d+$').hasMatch(conversationId) ? int.parse(conversationId) : conversationId, 'typing': on});
    } catch (_) {
      /* not connected: typing is only a nicety */
    }
  }

  /// Accept or delete a message request.
  Future<void> answerRequest(String conversationId, bool accept) async {
    if (accept) {
      await acceptChatRequest(conversationId);
    } else {
      await declineChatRequest(conversationId);
    }
    await loadInbox(force: true);
  }

  Future<void> setMuted(String conversationId, bool on) async {
    await setChatMuted(conversationId, on);
    final i = inbox?.indexWhere((c) => c.id == conversationId) ?? -1;
    if (i >= 0) inbox![i] = inbox![i].copyWith(muted: on);
    notifyListeners();
  }
}
