/// Being inside a voice room (components/rooms/useRoomSession.ts, useLiveVoice.ts, useRoomState.ts, useRoomChat.ts):
/// the LiveKit call, the server's seats, who is here, the room chat and gifts. The server owns the seats and who may
/// talk (through LiveKit permissions); this only shows its state and asks it for changes.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../api/client.dart';
import '../api/room_api.dart';
import '../api/users_api.dart';
import '../api/voice_rooms_api.dart';
import '../api/wallet_api.dart';
import '../realtime/stomp.dart';

enum VoiceStatus { joining, connecting, connected, reconnecting, error }

class GiftBurst {
  final GiftEvent e;
  final int at;
  GiftBurst(this.e) : at = DateTime.now().millisecondsSinceEpoch;
}

class RoomSession extends ChangeNotifier {
  /// The room you are in, if any (one at a time, like the web app).
  static final ValueNotifier<RoomSession?> current = ValueNotifier(null);

  VoiceRoom room;
  final String myId;
  RoomSession(this.room, this.myId);

  VoiceStatus voice = VoiceStatus.joining;
  String? error;

  /// Set when the room ended for you: closed, kicked or banned. The screen leaves with this message.
  String? ended;

  RoomState? state;
  final Map<String, RoomPerson> people = {};

  /// Who is in the room right now (from the participant list).
  final Set<String> online = {};
  final List<RoomChatLine> chat = [];
  final Set<String> speaking = {};
  bool micOn = false;
  bool canPublish = false;
  int? balance;
  final List<GiftBurst> gifts = [];

  /// Each gift as it arrives, for the full-screen gift animation (components/gifts/GiftOverlay.tsx).
  final StreamController<GiftEvent> giftFx = StreamController<GiftEvent>.broadcast();

  /// The emote showing over each person's seat right now: person → (emote, the server's roll, number).
  final Map<String, (String, String?, int)> emotes = {};
  int _emoteSeq = 0;

  /// Sends an emote through the server so everyone sees it (and the same dice roll). Returns the problem, if any.
  Future<String?> sendEmote(String emote) async {
    try {
      await Api.instance.call('/api/v1/voice-rooms/${Uri.encodeComponent(room.id)}/emotes', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'emote': emote});
      return null;
    } catch (e) {
      return e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't send that.";
    }
  }

  void _onEmote(dynamic body) {
    if (body is! Map || body['emote'] is! String || body['userId'] == null) return;
    final uid = '${body['userId']}';
    final emote = body['emote'] as String;
    final result = body['result'] is String ? body['result'] as String : null;
    final n = ++_emoteSeq;
    emotes[uid] = (emote, result, n);
    _notify();
    final ms = result != null ? 3200 : RegExp(r'^bear-\d{1,2}$').hasMatch(emote) ? 3700 : 2000;
    Timer(Duration(milliseconds: ms), () {
      if (emotes[uid]?.$3 == n) {
        emotes.remove(uid);
        _notify();
      }
    });
    // Game emotes: the roll in the chat too
    if (result != null) {
      final me = uid == myId;
      final label = switch (emote) {
        'dice' => me ? 'You rolled $result 🎲' : 'rolled $result 🎲',
        'rps' => me ? 'You threw $result' : 'threw $result',
        'coin' => me ? 'You flipped $result' : 'flipped $result',
        'lucky' => me ? 'Your lucky number: $result 🍀' : 'got lucky number $result 🍀',
        _ => '',
      };
      if (label.isNotEmpty) {
        Timer(const Duration(seconds: 1), () {
          if (_disposed) return;
          _addChat(RoomChatLine(key: 'emote:$n', senderId: null, text: me ? label : '${nameOf(uid)} $label', kind: 'system', at: DateTime.now().millisecondsSinceEpoch));
        });
      }
    }
  }

  /// The Combo button after you send a gift with coins: tap it to send the same gift again (same person, same
  /// amount). It goes away 5 seconds after the last send (lib/app/store.tsx COMBO_MS).
  final ValueNotifier<({Gift gift, String to, int count, int n, int key})?> combo = ValueNotifier(null);
  int _comboKey = 0;
  Timer? _comboTimer;

  void armCombo(Gift g, String to, int count, int n) {
    combo.value = (gift: g, to: to, count: count, n: n, key: ++_comboKey);
    _comboTimer?.cancel();
    _comboTimer = Timer(const Duration(milliseconds: 5000), clearCombo);
  }

  void clearCombo() {
    _comboTimer?.cancel();
    if (!_disposed) combo.value = null;
  }

  /// Sends the combo's gift again. Returns the problem, if any (the combo then ends).
  Future<String?> sendCombo() async {
    final c = combo.value;
    if (c == null) return null;
    armCombo(c.gift, c.to, c.count, c.n + 1);
    final r = await sendGift(c.gift, c.to, c.count, combo: false);
    if (r != null) clearCombo();
    return r;
  }

  /// VIP entry banners waiting to play, oldest first: (person, SVGA link, number).
  final List<(String, String, int)> entryQueue = [];
  int _entrySeq = 0;
  Set<String>? _seen;
  final Map<String, int> _waiting = {};

  /// The first entry banner finished: play the next.
  void entryDone() {
    if (entryQueue.isNotEmpty) entryQueue.removeAt(0);
    _notify();
  }

  /// Entry banners, each played once per join (components/rooms/useRoomFx.ts useEntryQueue):
  /// yours once your record has loaded, and everyone who joins after you. People already here when you
  /// arrive are not announced. Someone who leaves and comes back is announced again. A newcomer whose
  /// record hasn't loaded its entry animation yet waits up to 15 s for it.
  void _entries(List<RoomPerson> list) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final present = {for (final p in list) p.userId: p};
    void play(String id) {
      final u = present[id]?.entryUrl;
      if (u != null && u.isNotEmpty) entryQueue.add((id, u, _entrySeq++));
    }

    if (_seen == null) {
      _seen = present.keys.toSet();
      if (present[myId]?.entryUrl != null) {
        play(myId);
      } else {
        _waiting[myId] = now + 15000;
      }
    } else {
      for (final id in present.keys) {
        if (_seen!.add(id)) _waiting[id] = now + 15000;
      }
      _seen!.removeWhere((id) => !present.containsKey(id) && id != myId);
    }
    for (final e in [..._waiting.entries]) {
      final p = present[e.key];
      if (p?.entryUrl != null) {
        _waiting.remove(e.key);
        play(e.key);
      } else if (p == null || e.value < now) {
        _waiting.remove(e.key);
      }
    }
  }

  lk.Room? _lk;
  lk.EventsListener<lk.RoomEvent>? _ev;
  final List<VoidCallback> _subs = [];
  final Set<String> _chatKeys = {};
  Timer? _peopleTimer;
  bool _wantMic = false;
  bool _disposed = false;
  int _attempt = 0;
  Timer? _retry;

  static String _who(String identity) => identity.replaceFirst(RegExp(r'^user[-_:]', caseSensitive: false), '');

  bool get isStaff => state?.isStaff(myId) ?? false;
  bool get isOwner => state?.ownerId == myId || room.ownerId == myId;
  int get mySeat => state?.seatOf(myId) ?? -1;
  bool get onSeat => mySeat >= 0;
  bool get mutedByStaff => state?.mutedUsers.contains(myId) == true || (onSeat && state!.mutedSeats.contains(mySeat));
  bool get queued => state?.queue.any((q) => q.userId == myId) ?? false;
  ({String userId, int seat, String byUserId, int expiresAt})? get myInvite => state?.invites.where((i) => i.userId == myId).firstOrNull;

  RoomPerson? person(String id) => people[id];
  String nameOf(String id) => id == myId ? 'You' : (people[id]?.name ?? 'Someone');

  void _notify() {
    if (_disposed) return;
    notifyListeners();
    if (!(_resolveTimer?.isActive ?? false)) _resolveTimer = Timer(const Duration(milliseconds: 300), _resolve);
  }

  /* ---------------- names and photos ---------------- */

  // The participant list only has people connected right now; the host, chat senders and gift senders come as bare
  // ids, so their names and photos come from their public profiles (like the web app's people store).
  final Set<String> _asked = {};
  Timer? _resolveTimer;

  Future<void> _resolve() async {
    final st = state;
    final want = <String>{
      for (final u in st?.seats ?? const <String?>[]) ?u,
      if (st != null && st.ownerId.isNotEmpty) st.ownerId,
      for (final q in st?.queue ?? const []) q.userId,
      for (final i in st?.invites ?? const []) i.byUserId,
      for (final m in chat) ?m.senderId,
      for (final g in gifts) ...[g.e.fromUserId, g.e.toUserId],
    }..removeWhere((id) => id == myId || _asked.contains(id) || (people[id]?.name != null && people[id]?.avatarUrl != null));
    if (want.isEmpty || _disposed) return;
    _asked.addAll(want);
    final ids = want.toList();
    for (var i = 0; i < ids.length; i += 4) {
      await Future.wait([for (final id in ids.skip(i).take(4)) _profile(id)]);
      if (_disposed) return;
      notifyListeners();
    }
  }

  Future<void> _profile(String id) async {
    try {
      final p = await getPublicProfile(id);
      final old = people[id];
      people[id] = RoomPerson(
        userId: id,
        name: p.fullName ?? old?.name,
        avatarUrl: p.avatarUrl ?? old?.avatarUrl,
        role: old?.role,
        frameUrl: old?.frameUrl,
        entryUrl: old?.entryUrl,
        vipLevel: (p.vipLevel ?? 0) > 0 ? p.vipLevel : old?.vipLevel,
        level: p.level ?? old?.level,
      );
    } catch (_) {}
  }

  /* ---------------- start and leave ---------------- */

  String? _password;

  Future<void> start({String? password}) async {
    _password = password;
    current.value = this;
    final rt = Realtime.instance;
    _subs
      ..add(rt.subscribe(roomStateTopic(room.id), _onState))
      ..add(rt.subscribe(roomChatTopic(room.id), _onChat))
      ..add(rt.subscribe(roomGiftsTopic(room.id), _onGift))
      ..add(rt.subscribe('/topic/voice-rooms/${Uri.encodeComponent(room.id)}/emote', _onEmote))
      ..add(rt.subscribe(roomInfoTopic(room.id), (body) {
        final r = readVoiceRoom(obj(body)?['room']);
        if (r != null && r.id == room.id) {
          room = r;
          _notify();
        }
      }));
    unawaited(_loadSide());
    await _connect();
  }

  Future<void> _loadSide() async {
    try {
      final s = await RoomStateApi.get(room.id);
      _applyState(s);
    } catch (_) {}
    unawaited(_loadPeople());
    try {
      for (final m in await getRoomChatHistory(room.id)) {
        _addChat(m, notify: false);
      }
      _notify();
    } catch (_) {}
    try {
      balance = await getMyCoinBalance();
      _notify();
    } catch (_) {}
    try {
      await getGiftCatalog();
    } catch (_) {}
  }

  Future<void> _loadPeople() async {
    try {
      final list = await getParticipants(room.id);
      online
        ..clear()
        ..addAll(list.map((p) => p.userId));
      for (final p in list) {
        people[p.userId] = p;
      }
      _entries(list);
      _notify();
    } catch (_) {}
  }

  void _peopleSoon() {
    _peopleTimer?.cancel();
    _peopleTimer = Timer(const Duration(milliseconds: 600), _loadPeople);
  }

  Future<void> _connect() async {
    voice = _attempt == 0 ? VoiceStatus.joining : VoiceStatus.reconnecting;
    error = null;
    _notify();
    try {
      final join = await joinRoom(room.id, password: _password);
      if (_disposed) return;
      voice = VoiceStatus.connecting;
      _notify();
      final r = lk.Room(roomOptions: const lk.RoomOptions(adaptiveStream: false, dynacast: false, defaultAudioCaptureOptions: lk.AudioCaptureOptions(echoCancellation: true, noiseSuppression: true, autoGainControl: true)));
      final ev = r.createListener();
      ev
        ..on<lk.ActiveSpeakersChangedEvent>((e) {
          speaking
            ..clear()
            ..addAll(e.speakers.map((p) => p is lk.LocalParticipant ? myId : _who(p.identity)));
          _notify();
        })
        ..on<lk.ParticipantConnectedEvent>((_) => _peopleSoon())
        ..on<lk.TrackSubscribedEvent>((_) {
          _applySpeaker();
          _music();
        })
        ..on<lk.TrackPublishedEvent>((_) => _music())
        ..on<lk.TrackUnpublishedEvent>((_) => _music())
        ..on<lk.ParticipantDisconnectedEvent>((_) => _music())
        ..on<lk.ParticipantPermissionsUpdatedEvent>((_) => _syncMic())
        ..on<lk.LocalTrackPublishedEvent>((_) => _syncMic())
        ..on<lk.LocalTrackUnpublishedEvent>((_) => _syncMic())
        ..on<lk.TrackMutedEvent>((_) => _syncMic())
        ..on<lk.TrackUnmutedEvent>((_) => _syncMic())
        ..on<lk.RoomReconnectingEvent>((_) {
          voice = VoiceStatus.reconnecting;
          _notify();
        })
        ..on<lk.RoomReconnectedEvent>((_) {
          voice = VoiceStatus.connected;
          _notify();
        })
        ..on<lk.RoomDisconnectedEvent>((e) {
          if (_disposed) return;
          if (e.reason == lk.DisconnectReason.clientInitiated) return;
          if (e.reason == lk.DisconnectReason.duplicateIdentity) {
            ended = 'You joined this room somewhere else, so this phone left it.';
            _notify();
            return;
          }
          if (e.reason == lk.DisconnectReason.participantRemoved || e.reason == lk.DisconnectReason.roomDeleted) {
            ended ??= 'You are no longer in this room.';
            _notify();
            return;
          }
          _scheduleRetry();
        });
      await r.connect(join.serverUrl, join.token, connectOptions: const lk.ConnectOptions(autoSubscribe: true));
      if (_disposed) {
        await r.disconnect();
        await ev.dispose();
        await r.dispose();
        return;
      }
      _lk = r;
      _ev = ev;
      _attempt = 0;
      _music();
      voice = VoiceStatus.connected;
      _syncMic();
      _peopleSoon();
    } catch (e) {
      if (_disposed) return;
      final final_ = e is ApiError && (e.status == 403 || e.status == 404 || e.status == 423 || e.status == 402);
      error = roomErrorText(e, 'join');
      if (final_) {
        voice = VoiceStatus.error;
        if (_attempt == 0) ended = error;
        _notify();
        return;
      }
      _scheduleRetry();
    }
  }

  void _scheduleRetry() {
    _cleanupLk();
    if (_attempt >= 6) {
      voice = VoiceStatus.error;
      error ??= "Voice couldn't connect. Tap to try again.";
      _notify();
      return;
    }
    voice = VoiceStatus.reconnecting;
    _notify();
    final wait = const [1, 2, 4, 8, 15, 30][_attempt++];
    _retry?.cancel();
    _retry = Timer(Duration(seconds: wait), _connect);
  }

  /// Retry after voice gave up.
  void retryVoice() {
    _attempt = 0;
    _retry?.cancel();
    _cleanupLk();
    _connect();
  }

  void _cleanupLk() {
    final r = _lk, ev = _ev;
    _lk = null;
    _ev = null;
    micOn = false;
    canPublish = false;
    speaking.clear();
    if (r != null) {
      unawaited(() async {
        try {
          await r.disconnect();
        } catch (_) {}
        await ev?.dispose();
        await r.dispose();
      }());
    }
  }

  /// Leave the room for good (Exit).
  Future<void> leave() async {
    if (_disposed) return;
    final id = room.id;
    if (onSeat) {
      try {
        await RoomStateApi.leaveSeat(id);
      } catch (_) {}
    }
    dispose();
    try {
      await leaveRoom(id);
    } catch (_) {}
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    giftFx.close();
    _comboTimer?.cancel();
    for (final u in _subs) {
      u();
    }
    _subs.clear();
    _retry?.cancel();
    _peopleTimer?.cancel();
    _resolveTimer?.cancel();
    _cleanupLk();
    if (current.value == this) current.value = null;
    super.dispose();
  }

  /* ---------------- live messages ---------------- */

  void _onState(dynamic body) {
    final s = readRoomState(body);
    if (s == true) {
      ended = 'This room was closed.';
      _notify();
      return;
    }
    if (s is RoomState) _applyState(s);
  }

  void _applyState(RoomState s) {
    if (s.roomId != room.id) return;
    final old = state;
    if (old != null && s.version < old.version) return;
    state = s;
    final ev = s.event;
    if (ev != null && ev.targetId == myId && (ev.type == 'KICKED' || ev.type == 'BANNED')) {
      ended = ev.type == 'BANNED' ? 'You were banned from this room.' : 'You were removed from this room.';
    }
    if (ev != null && ev.type == 'JOINED' && ev.actorId != null && old != null) {
      _addChat(RoomChatLine(key: 'join:${ev.actorId}:${s.version}', senderId: ev.actorId, text: '', kind: 'join', at: DateTime.now().millisecondsSinceEpoch), notify: false);
    }
    if (ev != null && (ev.type == 'JOINED' || ev.type == 'SEAT_TAKEN' || ev.type == 'MIC_REQUESTED')) {
      if (ev.actorId != null && !people.containsKey(ev.actorId)) _peopleSoon();
    }
    if (s.seats.any((u) => u != null && !people.containsKey(u))) _peopleSoon();
    if (!onSeat || mutedByStaff) {
      _wantMic = false;
      if (micOn) unawaited(_setMic(false));
    }
    _notify();
  }

  void _addChat(RoomChatLine m, {bool notify = true}) {
    if (!_chatKeys.add(m.key)) return;
    chat.add(m);
    if (chat.length > 300) chat.removeRange(0, chat.length - 300);
    if (m.senderId != null && !people.containsKey(m.senderId) && m.senderName != null) {
      people[m.senderId!] = RoomPerson(userId: m.senderId!, name: m.senderName);
    }
    if (notify) _notify();
  }

  /// Owner / admins: save room settings on the server (PATCH /settings, same body as the website). The server tells
  /// everyone in the room; the answer is applied here at once. Returns an error message, or null.
  Future<String?> updateRoom(Map<String, dynamic> patch) async {
    if (!isStaff) return 'Only the owner or an admin can change settings';
    try {
      final r = readVoiceRoom(await Api.instance.call('/api/v1/voice-rooms/${Uri.encodeComponent(room.id)}/settings', method: 'PATCH', auth: true, forbiddenIsAccess: true, body: patch));
      if (r != null && !_disposed) {
        room = r;
        _notify();
      }
      return null;
    } catch (e) {
      return e is ApiError && e.message.isNotEmpty ? e.message : "That didn't work. Try again.";
    }
  }

  /// The room as the server answered (after a cover upload).
  void applyRoom(VoiceRoom r) {
    if (_disposed || r.id != room.id) return;
    room = r;
    _notify();
  }

  /// Settings switches and pickers: only the changed keys are sent.
  Future<String?> updateSettings(Map<String, dynamic> patch) => updateRoom({'settings': patch});

  /// A local system line in the room chat (red packets, tools). [key] keeps it from being added twice.
  void addSystem(String key, String text) {
    if (_disposed) return;
    _addChat(RoomChatLine(key: key, senderId: null, text: text, kind: 'system', at: DateTime.now().millisecondsSinceEpoch));
  }

  /// A local line of any kind in the room chat (a video someone added). Its key keeps it from being added twice.
  void addLine(RoomChatLine m) {
    if (!_disposed) _addChat(m);
  }

  void _onChat(dynamic body) {
    final m = RoomChatLine.read(body);
    if (m != null) _addChat(m);
  }

  void _onGift(dynamic body) {
    final e = GiftEvent.read(body);
    if (e == null || gifts.any((g) => g.e.eventId == e.eventId)) return;
    _burst(e);
    if (gifts.length > 20) gifts.removeAt(0);
    if (e.fromUserId == myId) balance = e.senderBalance;
    _notify();
  }

  /// Shows a gift banner, and takes it away again after 5 seconds.
  void _burst(GiftEvent e) {
    gifts.add(GiftBurst(e));
    // The owner or an admin can turn gift animations off for the room: coins and charm still count
    if (room.settings['banGiftAnimation'] != true && !giftFx.isClosed) giftFx.add(e);
    _addChat(RoomChatLine(key: 'gift:${e.eventId}', senderId: e.fromUserId, text: '', kind: 'gift', gift: e, at: DateTime.now().millisecondsSinceEpoch), notify: false);
    Timer(const Duration(milliseconds: 5100), _notify);
  }

  /* ---------------- speaker ---------------- */

  /// Hearing the room. Off silences everyone else on this phone only.
  bool speakerOn = true;

  void toggleSpeaker() {
    speakerOn = !speakerOn;
    _applySpeaker();
    _notify();
  }

  void _applySpeaker() {
    final r = _lk;
    if (r == null) return;
    for (final p in r.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        final song = (pub.name).startsWith(_musicPrefix);
        pub.track?.mediaStreamTrack.enabled = speakerOn && !(song && musicOff);
      }
    }
  }

  /* ---------------- music (RoomMusic.tsx / useLiveVoice.ts) ---------------- */

  /// Songs go into the call as their own audio track named "music:(title)".
  static const _musicPrefix = 'music:';

  /// The song playing in the room right now, and who is playing it.
  ({String title, String userId})? nowPlaying;

  /// "Music off": other people's songs are silent on this phone (voices still play).
  bool musicOff = false;
  final _songsHeard = <String, String>{};

  void setMusicOff(bool v) {
    musicOff = v;
    _applySpeaker();
    _notify();
  }

  void _music() {
    final r = _lk;
    if (r == null || _disposed) return;
    ({String title, String userId})? now;
    for (final p in r.remoteParticipants.values) {
      final uid = _who(p.identity);
      final t = p.audioTrackPublications.where((x) => x.name.startsWith(_musicPrefix)).firstOrNull;
      final title = t?.name.substring(_musicPrefix.length) ?? '';
      if (title.isNotEmpty) {
        now ??= (title: title, userId: uid);
        if (_songsHeard[uid] != title) addSystem('song:$uid:$title:${DateTime.now().millisecondsSinceEpoch ~/ 60000}', '🎵 ${nameOf(uid)} is playing $title');
      }
      _songsHeard[uid] = title;
    }
    if (now != nowPlaying) {
      nowPlaying = now;
      _notify();
    }
    _applySpeaker();
  }

  /* ---------------- mic ---------------- */

  void _syncMic() {
    final lp = _lk?.localParticipant;
    canPublish = lp?.permissions.canPublish ?? false;
    micOn = lp?.isMicrophoneEnabled() ?? false;
    if (_wantMic && canPublish && !micOn && !mutedByStaff) unawaited(_setMic(true));
    _notify();
  }

  Future<void> _setMic(bool on) async {
    final lp = _lk?.localParticipant;
    if (lp == null) return;
    try {
      await lp.setMicrophoneEnabled(on);
    } catch (_) {
      if (on) error = "The microphone couldn't start. Allow it in Settings › Panchayat.";
    }
    micOn = lp.isMicrophoneEnabled();
    _notify();
  }

  /// The mic button. Returns a reason when it can't.
  Future<String?> toggleMic() async {
    if (!onSeat) return 'Take a seat to talk.';
    if (mutedByStaff && !micOn) return 'The owner or an admin muted you.';
    if (micOn) {
      _wantMic = false;
      await _setMic(false);
      return null;
    }
    if (!canPublish) {
      _wantMic = true;
      return 'Waiting for the room to let you talk…';
    }
    _wantMic = true;
    await _setMic(true);
    return null;
  }

  /* ---------------- seats ---------------- */

  Future<String?> _do(Future<RoomState> Function() f) async {
    try {
      _applyState(await f());
      return null;
    } catch (e) {
      return roomErrorText(e, 'seat');
    }
  }

  Future<String?> takeSeat(int seat) async {
    final s = state;
    if (s == null) return 'The seats are still loading.';
    if (s.micOrder && !isStaff) return _do(() => RoomStateApi.joinMicQueue(room.id));
    _wantMic = true;
    final r = await _do(() => RoomStateApi.takeSeat(room.id, seat));
    if (r != null) _wantMic = false;
    _syncMic();
    return r;
  }

  Future<String?> leaveSeat() {
    _wantMic = false;
    if (micOn) unawaited(_setMic(false));
    return _do(() => RoomStateApi.leaveSeat(room.id));
  }

  Future<String?> cancelQueue() => _do(() => RoomStateApi.cancelMicRequest(room.id));
  Future<String?> answerInvite(bool yes) {
    if (yes) _wantMic = true;
    return _do(() => yes ? RoomStateApi.acceptSeatInvite(room.id) : RoomStateApi.declineSeatInvite(room.id));
  }

  Future<String?> approve(String userId, bool yes) => _do(() => yes ? RoomStateApi.approveMicRequest(room.id, userId) : RoomStateApi.declineMicRequest(room.id, userId));
  Future<String?> setSeatClosed(int seat, bool on) => _do(() => RoomStateApi.setSeatClosed(room.id, seat, on));
  Future<String?> setSeatMuted(int seat, bool on) => _do(() => RoomStateApi.setSeatMuted(room.id, seat, on));
  Future<String?> setUserMuted(String userId, bool on) => _do(() => RoomStateApi.setUserMuted(room.id, userId, on));
  Future<String?> removeFromMic(String userId) => _do(() => RoomStateApi.removeFromMic(room.id, userId));
  Future<String?> kick(String userId) => _do(() => RoomStateApi.kick(room.id, userId));
  Future<String?> setMicOrder(bool on) => _do(() => RoomStateApi.setMicOrder(room.id, on));
  Future<String?> joinQueue() => _do(() => RoomStateApi.joinMicQueue(room.id));

  /// Owner only: closes the room for everyone.
  Future<String?> closeForAll() async {
    try {
      await closeRoom(room.id);
      ended = 'You closed the room.';
      _notify();
      return null;
    } catch (e) {
      return roomErrorText(e, 'close');
    }
  }

  /* ---------------- chat and gifts ---------------- */

  Future<String?> sendChat(String text) async {
    final t = text.trim();
    if (t.isEmpty) return null;
    if (t.length > 300) return 'Keep it under 300 characters.';
    try {
      if (Realtime.instance.status.value == StompStatus.connected) {
        Realtime.instance.publish(roomChatSend(room.id), {'message': t});
      } else {
        final m = await sendRoomChatHttp(room.id, t);
        if (m != null) _addChat(m);
      }
      return null;
    } catch (e) {
      try {
        final m = await sendRoomChatHttp(room.id, t);
        if (m != null) _addChat(m);
        return null;
      } catch (e2) {
        return e2 is ApiError ? e2.message : "Message didn't send.";
      }
    }
  }

  Future<String?> sendGift(Gift g, String toUserId, int count, {bool combo = true}) async {
    try {
      final ev = await sendRoomGift(room.id, g.id, toUserId, count);
      balance = ev.senderBalance;
      if (!gifts.any((x) => x.e.eventId == ev.eventId)) _burst(ev);
      if (combo) armCombo(g, toUserId, count, 1);
      _notify();
      return null;
    } catch (e) {
      return e is ApiError ? e.message : "The gift didn't send.";
    }
  }
}
