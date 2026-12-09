/// Being inside a voice room (components/rooms/useRoomSession.ts, useLiveVoice.ts, useRoomState.ts, useRoomChat.ts):
/// the LiveKit call, the server's seats, who is here, the room chat and gifts. The server owns the seats and who may
/// talk (through LiveKit permissions); this only shows its state and asks it for changes.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:panchayat/shared/widgets/net_image.dart';
import 'package:panchayat/shared/widgets/svga_store.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import 'package:panchayat/core/native/voice_service.dart';
import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/network/voice_metrics.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart';
import 'package:panchayat/features/profile/data/users_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/market/data/wallet_api.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/features/voice_rooms/state/room_music_player.dart';
import 'package:panchayat/features/voice_rooms/state/recent_rooms.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show AppLifecycleListener;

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
  RoomSession(this.room, this.myId, {UserProfile? me}) : state = _firstLook(room) {
    // People met in an earlier room look right at once; your own look and entry come from your profile, without waiting
    people.addAll(_known);
    _looks.addAll(_knownLooks);
    if (me != null && myId.isNotEmpty) {
      final fx = me.fx ?? VipFx.none;
      people[myId] = RoomPerson(userId: myId, name: me.fullName, avatarUrl: me.avatarUrl, frameUrl: fx.frame?.url, entryUrl: fx.entry?.url, vipLevel: me.vipActive == true ? me.vipLevel : null, level: me.level, nameFont: me.nameFont, fx: fx);
      _looks[myId] = me;
      if (fx.entry case final e?) {
        entryQueue.add((myId, e.url, _entrySeq++));
        _ownEntry = true;
      }
    }
    // The chat opens as the web's does (useRoomSession): a welcome, what's live here, and "You joined the room"
    final now = DateTime.now().millisecondsSinceEpoch;
    _addChat(RoomChatLine(key: 'hello:1', text: 'Welcome to ${room.name}! Be kind, keep it respectful, and have fun.', kind: 'system', at: now), notify: false);
    _addChat(RoomChatLine(key: 'hello:2', text: 'Voice, chat, seats, gifts, YouTube and music in this room are live for everyone. Gifts use your real coins.', kind: 'system', at: now), notify: false);
    _addChat(RoomChatLine(key: 'hello:me', senderId: myId, text: '', kind: 'join', at: now), notify: false);
  }

  /// What the room looks like before its live state arrives (the web's local seats): the owner on seat 0 and the
  /// rest empty, so the room opens at once with its seats drawn instead of a spinner. Version -1, so the first
  /// real state always replaces it.
  static RoomState _firstLook(VoiceRoom r) {
    final extra = (r.newbie || r.official) && r.extraSeats;
    final n = (r.roomType == VoiceRoomType.watch ? 12 : 10) + (extra ? 6 : 0);
    return RoomState(
      roomId: r.id,
      version: -1,
      ownerId: r.ownerId ?? '',
      admins: const [],
      coOwners: const [],
      mutedUsers: const [],
      seats: [for (var i = 0; i < n; i++) i == 0 ? r.ownerId : null],
      closedSeats: const [],
      mutedSeats: const [],
      micOrder: false,
      open: true,
      queue: const [],
      invites: const [],
    );
  }

  /// True once the room's live state has arrived (seat actions wait for it).
  bool get loaded => (state?.version ?? -1) >= 0;

  VoiceStatus voice = VoiceStatus.joining;
  String? error;

  /// Set when the room ended for you: closed, kicked or banned. The screen leaves with this message.
  String? ended;

  RoomState? state;

  /// The room screen's toast (mic requests and other notices from the room's state).
  void Function(String text)? onToast;
  final Map<String, RoomPerson> people = {};

  /// Who is in the room right now (from the participant list).
  final Set<String> online = {};

  /// Who is really here: the room's list, less anyone who isn't connected to the room's voice any more (someone whose
  /// app closed stays on the list for a minute or two).
  Set<String> get present {
    final r = _lk;
    if (r == null || voice != VoiceStatus.connected) return online;
    final here = {for (final p in r.remoteParticipants.values) _who(p.identity), myId};
    return online.where(here.contains).toSet();
  }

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

  /// Your own entry already played (from your profile, the moment the room opened).
  bool _ownEntry = false;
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
      if (_ownEntry) {
        // already playing
      } else if (present[myId]?.entryUrl != null) {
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
      // What we know about them (their profile may have brought the entry banner the room's list didn't)
      final url = p?.entryUrl ?? (p == null ? null : people[e.key]?.entryUrl);
      if (url != null && url.isNotEmpty) {
        _waiting.remove(e.key);
        entryQueue.add((e.key, url, _entrySeq++));
      } else if (p == null || e.value < now) {
        _waiting.remove(e.key);
      }
    }
  }

  /// Plays the entry banners of newcomers whose banner just became known (their profile loaded).
  void _playWaiting() {
    if (_waiting.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    var added = false;
    for (final e in [..._waiting.entries]) {
      final url = people[e.key]?.entryUrl;
      if (url != null && url.isNotEmpty && (online.contains(e.key) || e.key == myId)) {
        _waiting.remove(e.key);
        entryQueue.add((e.key, url, _entrySeq++));
        added = true;
      } else if (e.value < now) {
        _waiting.remove(e.key);
      }
    }
    if (added) _notify();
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

  /// Someone in the room, with their VIP level, name font and VIP badge from their public profile once it's in: the
  /// participant list doesn't send a name font, and its VIP level isn't the real one (the web reads profiles too).
  RoomPerson? person(String id) {
    final p = people[id];
    final pr = _looks[id];
    if (p == null || pr == null) return p;
    return RoomPerson(
      userId: p.userId,
      name: p.ownName,
      avatarUrl: p.avatarUrl,
      role: p.role,
      frameUrl: p.frameUrl,
      entryUrl: p.entryUrl,
      vipLevel: pr.vipLevel,
      level: p.level,
      nameFont: pr.nameFont,
      fx: _fitted(p.fx, pr.fx),
    );
  }

  /// The room's list says VIP 1 for every VIP, so its files come fitted as VIP 1's (frames the wrong size, bubble text
  /// off). The same file on their profile has their real level's fit: that one is used.
  static VipFx _fitted(VipFx f, VipFx? pr) {
    if (pr == null) return f;
    FxPiece? pick(FxPiece? a, FxPiece? b) => a != null && b != null && a.url == b.url ? b : a;
    final badge = f.badge == null || f.badge!.url == pr.badge?.url ? pr.badge : f.badge;
    return VipFx(frame: pick(f.frame, pr.frame), bubble: pick(f.bubble, pr.bubble), entry: pick(f.entry, pr.entry), badge: badge, page: f.page ?? pr.page, entrySlot: f.entrySlot);
  }

  /// Everyone met in rooms since the app opened (names, photos, looks), so the next room shows them at once.
  static final Map<String, RoomPerson> _known = {};
  static final Map<String, UserProfile> _knownLooks = {};

  static void _remember(String id, {RoomPerson? p, UserProfile? look}) {
    if (_known.length > 600) _known.clear();
    if (_knownLooks.length > 600) _knownLooks.clear();
    if (p != null) _known[id] = p;
    if (look != null) _knownLooks[id] = look;
  }

  /// Public profiles of the people in the room (asked once each while you're in it).
  final Map<String, UserProfile> _looks = {};
  final Set<String> _looksAsked = {};

  Future<void> _loadLooks(Iterable<String> ids) async {
    final want = [for (final id in ids) if (_looksAsked.add(id)) id];
    for (var i = 0; i < want.length; i += 4) {
      await Future.wait([
        for (final id in want.skip(i).take(4))
          () async {
            try {
              _remember(id, look: _looks[id] = await getPublicProfile(id));
            } catch (_) {
              _looksAsked.remove(id);
            }
          }(),
      ]);
      if (_disposed) return;
      notifyListeners();
    }
  }
  String nameOf(String id) => id == myId ? 'You' : (people[id]?.name ?? 'Someone');

  void _notify() {
    if (_disposed) return;
    _syncBackgroundService();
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
    }..removeWhere(
        (id) =>
            id == myId ||
            _asked.contains(id) ||
            // Known already: name and photo, and their look (bubble, frame) from the room's list or their profile.
            // Someone in the earlier chat who has left isn't in the list, so their profile brings their bubble.
            (people[id]?.name != null && people[id]?.avatarUrl != null && (online.contains(id) || !(people[id]?.fx.isEmpty ?? true))),
      );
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
      _remember(id, look: _looks[id] = p);
      _looksAsked.add(id);
      final old = people[id];
      people[id] = RoomPerson(
        userId: id,
        name: p.fullName ?? old?.ownName,
        avatarUrl: p.avatarUrl ?? old?.avatarUrl,
        role: old?.role,
        frameUrl: old?.frameUrl,
        // Their profile's entry banner when the room's list didn't bring one
        entryUrl: old?.entryUrl ?? p.fx?.entry?.url,
        vipLevel: (p.vipLevel ?? 0) > 0 ? p.vipLevel : old?.vipLevel,
        level: p.level ?? old?.level,
        // Their profile's effects (bubble, frame, badge) when the participant list didn't bring any
        fx: (old?.fx == null || old!.fx.isEmpty) ? (p.fx ?? VipFx.none) : old.fx,
      );
      // A newcomer waiting for their entry banner gets it now, not at the next refresh of the room's list
      _playWaiting();
    } catch (_) {}
  }

  /* ---------------- start and leave ---------------- */

  String? _password;

  Future<void> start({String? password}) async {
    _password = password;
    current.value = this;
    // Every room you open counts as a recent one, wherever you opened it from (Home, a chat invite, a link…)
    RecentRooms.instance.add(room.id);
    final rt = Realtime.instance;
    _subs
      ..add(rt.subscribe(roomStateTopic(room.id), _onState))
      ..add(rt.subscribe(roomGiftsTopic(room.id), _onGift))
      ..add(rt.subscribe('/topic/voice-rooms/${Uri.encodeComponent(room.id)}/emote', _onEmote))
      ..add(rt.subscribe('/topic/voice-rooms/${Uri.encodeComponent(room.id)}/music', _onSongOnAir))
      ..add(rt.subscribe(roomInfoTopic(room.id), _onInfo));
    _rtOn = rt.status.value == StompStatus.connected;
    rt.status.addListener(_onLink);
    _life = AppLifecycleListener(onResume: _onResume);
    _backstop = Timer.periodic(const Duration(seconds: 60), (_) => _loadPeople());
    silent.value = false;
    _tellMixer();
    unawaited(_loadSide());
    if (RegExp(r'^\d+$').hasMatch(room.id)) {
      Api.instance.call('/api/voice-rooms/${Uri.encodeComponent(room.id)}/music/now-playing', auth: true).then(_onSongOnAir, onError: (_) {});
    }
    await _connect();
  }

  Timer? _backstop;
  AppLifecycleListener? _life;
  bool _rtOn = false;

  /// The live connection came back: whatever happened meanwhile was missed, so the room is read again.
  void _onLink() {
    final on = Realtime.instance.status.value == StompStatus.connected;
    if (on == _rtOn || _disposed) return;
    _rtOn = on;
    if (!on) {
      _missed = true;
    } else if (_missed) {
      _missed = false;
      unawaited(_refetch());
    }
  }

  bool _missed = false;

  /// The app is in front again: anything still waiting to reconnect does so now.
  void _onResume() {
    if (_disposed || ended != null) return;
    Realtime.instance.nudge();
    if (_retry?.isActive ?? false) {
      _retry!.cancel();
      unawaited(_connect());
    }
    VoiceServiceBridge.instance.again();
    _syncBackgroundService();
    _peopleSoon();
  }

  Future<void> _refetch() async {
    final before = state;
    try {
      final s = await RoomStateApi.get(room.id);
      // A newer change came in while asking: that one stands
      if (!_disposed) _applyState(s, refetched: identical(before, state));
    } catch (_) {}
    unawaited(_loadPeople());
  }

  /* ---- keeping your seat ---- */

  /// The seat you held when the server let you go by itself (a long network drop, or a server restart).
  ({int seat, DateTime at, bool mic})? _lost;
  bool _comingBack = false;

  /// Back into the room and onto the seat you lost, if it's still empty.
  Future<void> _comeBack() async {
    if (_comingBack || _disposed || ended != null || voice != VoiceStatus.connected) return;
    _comingBack = true;
    try {
      await joinRoom(room.id, password: _password);
      if (_disposed) return;
      final l = _lost, s = state;
      _lost = null;
      if (l == null || s == null || onSeat || DateTime.now().difference(l.at) > const Duration(minutes: 5)) return;
      if (l.seat >= s.seats.length || (s.seats[l.seat] ?? '').isNotEmpty || s.closedSeats.contains(l.seat) || (s.micOrder && !isStaff)) return;
      final r = await _do(() => RoomStateApi.takeSeat(room.id, l.seat));
      if (r == null && !_disposed) {
        _wantMic = l.mic;
        _syncMic();
      }
    } catch (_) {
    } finally {
      _comingBack = false;
      _peopleSoon();
    }
  }

  Future<void> _loadSide() async {
    unawaited(_loadPeople());
    try {
      final s = await RoomStateApi.get(room.id);
      _applyState(s);
    } catch (_) {}
    // Room chat starts clean: only what's said after you join (owner, 2026-12-07: no earlier chat, like the web).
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
      if (_disposed) return;
      // The server took you off the room's list while you're still here: in again
      if (online.contains(myId) && voice == VoiceStatus.connected && list.every((p) => p.userId != myId)) unawaited(_comeBack());
      online
        ..clear()
        ..addAll(list.map((p) => p.userId));
      for (final p in list) {
        final old = people[p.userId];
        // Keep what we already knew (their profile's frame / bubble / badge) when this entry doesn't bring it
        people[p.userId] = old == null || !p.fx.isEmpty || old.fx.isEmpty
            ? p
            : RoomPerson(
                userId: p.userId,
                name: p.ownName ?? old.ownName,
                avatarUrl: p.avatarUrl ?? old.avatarUrl,
                role: p.role,
                frameUrl: old.frameUrl,
                entryUrl: p.entryUrl ?? old.entryUrl,
                vipLevel: p.vipLevel ?? old.vipLevel,
                level: p.level ?? old.level,
                fx: old.fx,
              );
        _remember(p.userId, p: people[p.userId]);
      }
      _entries(list);
      _notify();
      _warmLooks(list);
      unawaited(_loadLooks(list.map((p) => p.userId)));
    } catch (_) {}
  }

  /// Everyone's photo and frame start downloading the moment the list arrives (seats first), so the room is complete
  /// when you look, not one picture at a time.
  void _warmLooks(List<RoomPerson> list) {
    final st = state;
    final seated = {for (final u in st?.seats ?? const <String?>[]) ?u};
    final ordered = [...list.where((p) => seated.contains(p.userId)), ...list.where((p) => !seated.contains(p.userId))];
    for (final p in ordered.take(40)) {
      final a = p.avatarUrl;
      if (a != null && a.isNotEmpty) NetImageCache.bytes(a).then((_) {}, onError: (_) {});
      for (final f in [p.fx.frame?.url, p.fx.bubble?.url, p.fx.entry?.url, p.fx.badge?.url]) {
        if (f != null && VipFx.isSvga(f)) unawaited(SvgaStore.instance.prefetch(f).catchError((_) {}));
      }
    }
  }

  void _peopleSoon() {
    if (_disposed || (_peopleTimer?.isActive ?? false)) return;
    // A little spread, so a full room doesn't ask all at the same instant
    _peopleTimer = Timer(Duration(milliseconds: 150 + math.Random().nextInt(300)), _loadPeople);
  }

  /// For the voice timings (reportVoiceMetric): when the room was opened, and when the voice dropped.
  final _opened = Stopwatch()..start();
  Stopwatch? _away;

  /// Each connection has a number: whatever an older one still says or does is ignored.
  int _gen = 0;
  final _connectedFor = Stopwatch();
  int _doubles = 0;

  static Future<void> _close(lk.Room? r, lk.EventsListener<lk.RoomEvent>? ev) async {
    try {
      await ev?.dispose();
    } catch (_) {}
    try {
      await r?.disconnect();
    } catch (_) {}
    try {
      await r?.dispose();
    } catch (_) {}
  }

  Future<void> _connect() async {
    if (_disposed || ended != null) return;
    _retry?.cancel();
    final gen = ++_gen;
    bool old() => _disposed || gen != _gen;
    final again = _attempt > 0;
    voice = again ? VoiceStatus.reconnecting : VoiceStatus.joining;
    error = null;
    _notify();
    lk.Room? made;
    lk.EventsListener<lk.RoomEvent>? madeEv;
    try {
      final join = await joinRoom(room.id, password: _password);
      if (old()) return;
      // In the room now: its chat and people come at once, without waiting for the voice
      _listenChat();
      unawaited(_loadPeople());
      if (!again) voice = VoiceStatus.connecting;
      _notify();
      final started = Stopwatch()..start();
      final r = made = lk.Room(roomOptions: const lk.RoomOptions(adaptiveStream: false, dynacast: false, defaultAudioCaptureOptions: lk.AudioCaptureOptions(echoCancellation: true, noiseSuppression: true, autoGainControl: true)));
      final ev = madeEv = r.createListener();
      void on<E extends lk.RoomEvent>(void Function(E e) f) => ev.on<E>((e) {
            if (!old()) f(e);
          });
      on<lk.ActiveSpeakersChangedEvent>((e) {
        speaking
          ..clear()
          ..addAll(e.speakers.map((p) => p is lk.LocalParticipant ? myId : _who(p.identity)));
        _notify();
      });
      on<lk.ParticipantConnectedEvent>((_) => _peopleSoon());
      on<lk.TrackSubscribedEvent>((_) => _music());
      on<lk.TrackPublishedEvent>((_) => _music());
      on<lk.TrackUnpublishedEvent>((_) => _songMayEnd());
      on<lk.ParticipantDisconnectedEvent>((_) {
        _songMayEnd();
        _peopleSoon();
        _notify();
      });
      on<lk.ParticipantPermissionsUpdatedEvent>((_) => _syncMic());
      on<lk.LocalTrackPublishedEvent>((_) => _syncMic());
      on<lk.LocalTrackUnpublishedEvent>((_) => _syncMic());
      on<lk.TrackMutedEvent>((_) {
        _syncMic();
        _songMayEnd();
      });
      on<lk.TrackUnmutedEvent>((_) {
        _applySpeaker();
        _syncMic();
      });
      on<lk.RoomReconnectingEvent>((_) {
        _away ??= Stopwatch()..start();
        voice = VoiceStatus.reconnecting;
        _notify();
      });
      on<lk.RoomReconnectedEvent>((_) {
        if (_away case final a?) reportVoiceMetric('reconnect', ms: a.elapsedMilliseconds);
        _away = null;
        voice = VoiceStatus.connected;
        _music();
        _syncMic();
        unawaited(_refetch());
      });
      on<lk.RoomDisconnectedEvent>((e) {
        if (e.reason == lk.DisconnectReason.clientInitiated) return;
        _away ??= Stopwatch()..start();
        // Right after connecting it is your own earlier connection being cleared, not another phone
        if (e.reason == lk.DisconnectReason.duplicateIdentity && !(_connectedFor.elapsed < const Duration(seconds: 20) && _doubles++ < 2)) {
          ended = 'You joined this room somewhere else, so this phone left it.';
          _cleanupLk();
          _notify();
          return;
        }
        // The server only does this for a kick or a ban
        if (e.reason == lk.DisconnectReason.participantRemoved) {
          ended ??= 'You are no longer in this room.';
          _cleanupLk();
          _notify();
          return;
        }
        _scheduleRetry();
      });
      await r.connect(join.serverUrl, join.token, connectOptions: const lk.ConnectOptions(autoSubscribe: true)).timeout(const Duration(seconds: 40));
      if (old()) return unawaited(_close(r, ev));
      _lk = r;
      _ev = ev;
      _connectedFor
        ..reset()
        ..start();
      reportVoiceMetric('voice_connect', ms: started.elapsedMilliseconds);
      if (!again) reportVoiceMetric('room_join', ms: _opened.elapsedMilliseconds);
      if (_away case final a?) reportVoiceMetric('reconnect', ms: a.elapsedMilliseconds);
      _away = null;
      _attempt = 0;
      voice = VoiceStatus.connected;
      _music();
      _syncMic();
      if (again) {
        await _refetch();
        if (!old() && _lost != null) unawaited(_comeBack());
      } else {
        _peopleSoon();
      }
    } catch (e) {
      unawaited(_close(made, madeEv));
      if (old()) return;
      final final_ = e is ApiError && (e.status == 403 || e.status == 404 || e.status == 423 || e.status == 402);
      reportVoiceMetric('connect_failed',
          reason: final_
              ? 'not_allowed'
              : e is ApiError
                  ? (e.status >= 500 ? 'server' : 'network')
                  : e is TimeoutException || '$e'.toLowerCase().contains('timeout')
                      ? 'timeout'
                      : 'network');
      error = roomErrorText(e, 'join');
      if (final_) {
        _cleanupLk();
        voice = VoiceStatus.error;
        if (!again || e.status == 404) ended = error;
        _notify();
        return;
      }
      _scheduleRetry();
    }
  }

  /// The voice dropped: it keeps trying until it's back (or you leave), however long the network is gone.
  void _scheduleRetry() {
    _cleanupLk();
    if (_disposed || ended != null) return;
    if (_attempt == 6) reportVoiceMetric('reconnect_gave_up', reason: 'dropped');
    voice = VoiceStatus.reconnecting;
    _notify();
    const waits = [1, 1, 2, 3, 5, 8, 10];
    final wait = waits[math.min(_attempt++, waits.length - 1)];
    _retry?.cancel();
    _retry = Timer(Duration(milliseconds: wait * 1000 + math.Random().nextInt(500)), _connect);
  }

  /// Retry after voice gave up.
  void retryVoice() {
    _attempt = 1;
    _cleanupLk();
    _connect();
  }

  void _cleanupLk() {
    final r = _lk, ev = _ev;
    _gen++;
    _lk = null;
    _ev = null;
    micOn = false;
    canPublish = false;
    speaking.clear();
    if (r != null) unawaited(_close(r, ev));
  }

  /// "Leave room" in the background notification: an open room screen closes itself (it watches [ended]), then the
  /// seat and the room are left on the server as with Exit.
  Future<void> leaveFromNotification() async {
    if (_disposed) return;
    final id = room.id;
    final seat = onSeat;
    ended ??= 'You left the room.';
    _notify();
    dispose();
    if (seat) {
      try {
        await RoomStateApi.leaveSeat(id);
      } catch (_) {}
    }
    try {
      await leaveRoom(id);
    } catch (_) {}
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
    _backstop?.cancel();
    _life?.dispose();
    Realtime.instance.status.removeListener(_onLink);
    _player?.dispose();
    _player = null;
    _cleanupLk();
    if (current.value == this) {
      speakerOn = true;
      silent.value = false;
      _tellMixer();
      current.value = null;
      VoiceServiceBridge.instance.stop();
    }
    // The room screen is usually still sliding away (its widgets rebuild and re-attach listeners during the exit
    // animation). Everything live is already stopped above, so the listeners are released a moment later instead of
    // now, which would throw "used after being disposed" mid-animation.
    Future.delayed(const Duration(seconds: 2), () => super.dispose());
  }

  /* ---------------- live messages ---------------- */

  void _onState(dynamic body) {
    final s = readRoomState(body);
    if (s == true) {
      ended = 'This room was closed.';
      _notify();
      return;
    }
    if (s is RoomState) _applyState(s, live: true);
  }

  /// [live]: a message as it happens (not an answer to a request, which may carry an old event). [refetched]: read again
  /// after a drop, so it stands even when its number is lower (the server counts from 0 after a restart).
  void _applyState(RoomState s, {bool live = false, bool refetched = false}) {
    if (_disposed || s.roomId != room.id) return;
    final old = state;
    if (old != null && s.version < old.version && !refetched) return;
    state = s;
    final ev = s.event;
    final hadSeat = old != null && old.version >= 0 ? old.seatOf(myId) : -1;
    if (s.seatOf(myId) >= 0) {
      _lost = null;
    } else if (hadSeat >= 0) {
      // Let go by the server itself (network gone too long, or it restarted): back onto the seat. Not when you stood up
      // or were taken off it.
      final dropped = refetched || (live && ev?.type == 'LEFT' && ev?.targetId == myId);
      _lost = dropped && !_standing ? (seat: hadSeat, at: DateTime.now(), mic: _wantMic || micOn) : null;
      if (_lost != null) Timer(const Duration(milliseconds: 300), _comeBack);
    } else if (live && ev?.type == 'LEFT' && ev?.targetId == myId) {
      Timer(const Duration(milliseconds: 300), _comeBack);
    }
    if (live && ev != null && ev.targetId == myId && (ev.type == 'KICKED' || ev.type == 'BANNED')) {
      ended = ev.type == 'BANNED' ? 'You were banned from this room.' : 'You were removed from this room.';
    }
    final joined = ev?.type == 'JOINED' ? (ev!.targetId ?? ev.actorId) : null;
    if (live && joined != null && joined != myId && !online.contains(joined) && old != null && old.version >= 0) {
      _addChat(RoomChatLine(key: 'join:$joined:${s.version}', senderId: joined, text: '', kind: 'join', at: DateTime.now().millisecondsSinceEpoch), notify: false);
    }
    if (ev != null && ev.type == 'MIC_REQUESTED' && old != null && old.version >= 0) {
      // Everyone sees who asked (chat line + the Waiting bar); the owner and admins also get a toast (web 6e4dc80)
      final who = ev.targetId ?? ev.actorId;
      if (who == myId) {
        onToast?.call('Mic request bhej di. Owner ya admin approve karenge.');
      } else if (who != null) {
        if (s.isStaff(myId)) onToast?.call('🎤 ${nameOf(who)} mic pe aana chahte hain · Waiting me dekho');
        _addChat(RoomChatLine(key: 'micreq:$who:${s.version}', senderId: null, text: '🎤 ${nameOf(who)} asked to come on the mic', kind: 'system', at: DateTime.now().millisecondsSinceEpoch), notify: false);
      }
    }
    if (ev != null && old != null && old.version >= 0) _eventLine(ev, s.version);
    if (live && ev != null && const ['LEFT', 'KICKED', 'BANNED'].contains(ev.type)) {
      if (ev.targetId != myId) online.remove(ev.targetId);
      _peopleSoon();
    }
    if (ev != null && (ev.type == 'JOINED' || ev.type == 'SEAT_TAKEN' || ev.type == 'MIC_REQUESTED')) {
      final who = ev.targetId ?? ev.actorId;
      if (who != null && !online.contains(who)) _peopleSoon();
    }
    if (s.seats.any((u) => u != null && !people.containsKey(u))) _peopleSoon();
    if (!onSeat || mutedByStaff) {
      if (_musicHold) _player?.stopAll();
      _wantMic = false;
      if (micOn) unawaited(_setMic(false));
    }
    _player?.recheck();
    _notify();
  }

  /// A person's name in room system lines: yours is your name (the web's nameOf), others' as known in the room.
  String _nameIn(String? id) => id == null ? 'Someone' : (people[id]?.name ?? (id == myId ? 'You' : 'Someone'));

  /// What the room's change events say in the chat, for everyone (the web's onRoomEvent, useRoomSession.ts).
  void _eventLine(RoomEvent e, int version) {
    final a = _nameIn(e.actorId), t = _nameIn(e.targetId);
    final seatNo = (e.seat ?? -1) + 1;
    final toMe = e.targetId == myId;
    String? line;
    switch (e.type) {
      case 'NEWBIE_WELCOME':
        line = '🎉 Welcome to Panchayat, $t! Say hi and make some friends. ❤️';
      case 'MIC_APPROVED':
        line = "$a approved $t's mic request · seat No.$seatNo";
        if (toMe) onToast?.call("Approved! You're on seat $seatNo. Tap the mic to unmute.");
      case 'MIC_DECLINED':
        if (toMe) onToast?.call('Your mic request was declined');
      case 'MIC_ORDER':
        line = e.on == true ? '$a turned on mic order: ask the owner or an admin to take a seat' : '$a turned off mic order: anyone can take an empty seat';
      case 'SEAT_CLOSED' || 'SEAT_OPENED':
        line = '$a ${e.type == 'SEAT_CLOSED' ? 'closed' : 'opened'} seat No.$seatNo';
      case 'SEAT_MUTED' || 'SEAT_UNMUTED':
        line = '$a ${e.type == 'SEAT_MUTED' ? 'muted' : 'unmuted'} seat No.$seatNo${e.targetId != null ? ' ($t)' : ''}';
        if (toMe && e.type == 'SEAT_MUTED') onToast?.call('The owner or an admin muted your seat');
      case 'USER_MUTED' || 'USER_UNMUTED':
        line = '$a ${e.type == 'USER_MUTED' ? 'muted' : 'unmuted'} $t';
        if (toMe) onToast?.call(e.type == 'USER_MUTED' ? 'The owner or an admin muted you. Only they can unmute you.' : 'The owner or an admin unmuted you');
      case 'SEAT_INVITED':
        line = '$a invited $t ${e.on == true ? 'to move to' : 'to'} seat No.$seatNo';
      case 'SEAT_INVITE_ACCEPTED':
        line = '$a accepted the invite and ${e.on == true ? 'moved to' : 'took'} seat No.$seatNo';
        if (e.actorId == myId) {
          onToast?.call("You're on seat $seatNo. Tap the mic to unmute.");
        } else if (toMe) {
          onToast?.call('$a accepted your seat invite');
        }
      case 'SEAT_INVITE_DECLINED':
        line = '$a refused the invite to seat No.$seatNo';
        if (toMe) onToast?.call('$a refused your seat invite');
      case 'SEAT_INVITE_CANCELLED':
        if (toMe) onToast?.call('The seat invite was taken back');
      case 'REMOVED_FROM_MIC':
        line = '$a removed $t from the mic';
        if (toMe) onToast?.call("You were taken off the mic. You're still in the room, listening.");
      case 'ADMIN_ADDED' || 'ADMIN_REMOVED':
        line = e.type == 'ADMIN_ADDED' ? 'Owner made $t an admin' : 'Owner removed $t as admin';
        if (toMe) onToast?.call(e.type == 'ADMIN_ADDED' ? "You're now an admin of this room" : "You're no longer an admin of this room");
      case 'KICKED' || 'BANNED':
        line = '$a ${e.type == 'BANNED' ? 'banned' : 'kicked'} $t out of the room';
    }
    if (line != null) _addChat(RoomChatLine(key: 'ev:${e.type}:$version', text: line, kind: 'system', at: DateTime.now().millisecondsSinceEpoch), notify: false);
  }

  static const _hq = 'This room applies high quality mode. The tone quality will be improved and more traffic will be consumed.';

  /// The settings switches' chat lines, on and off (the web's SETTING_MESSAGES).
  static const Map<String, (String, String)> _settingLines = {
    'highQuality': (_hq, 'Owner turned off high quality mode'),
    'banText': ('Owner turned off text chatting for members', 'Owner turned text chatting back on'),
    'noImages': ('Owner turned off images in chat', 'Owner allowed images in chat'),
    'banRedPacket': ('Owner turned off red packets', 'Owner allowed red packets'),
    'banGiftAnimation': ('Gift animations are off in this room. Gifts still give coins and charm.', 'Gift animations are back on'),
    'event': ('Owner started a room event 🎉', 'Owner ended the room event'),
  };

  static const Map<String, String> _changeLines = {
    'name': 'Owner changed the title',
    'description': 'Owner changed the topic',
    'category': 'Owner changed the tag',
    'cover': 'Owner changed the cover',
    'coverImage': 'Owner changed the cover',
    'announcement': 'Owner updated the announcement',
    'password': 'Owner locked the room with a password',
    'passwordRemoved': 'Owner removed the room password',
    'background': 'Owner changed the background',
    'partnerSeat': 'Owner changed the partner seats',
  };

  /// A room info message (/topic/voice-rooms/{id}/info): the new room, and for SETTINGS_CHANGED a line per change,
  /// "Owner" replaced by who made it (the web's roomInfoTopic listener).
  void _onInfo(dynamic body) {
    final d = obj(body);
    final r = readVoiceRoom(d?['room']);
    if (r == null || r.id != room.id) return;
    room = r;
    final ev = obj(d?['event']);
    if (ev != null && ev['type'] == 'SETTINGS_CHANGED') {
      final actor = ev['actorId'] == null ? null : '${ev['actorId']}';
      final who = actor == null ? 'Owner' : _nameIn(actor);
      final at = DateTime.now().millisecondsSinceEpoch;
      for (final k in [for (final x in listOf(ev['changed'])) if (x is String) x]) {
        final pair = _settingLines[k];
        final text = pair != null ? (r.settings[k] == true ? pair.$1 : pair.$2) : _changeLines[k];
        if (text != null) _addChat(RoomChatLine(key: 'set:$k:$at', text: text.replaceFirst(RegExp(r'^Owner '), '$who '), kind: 'system', at: at), notify: false);
      }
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

  VoidCallback? _chatOff;

  /// The room's chat, listened to once your join has gone through, as the web does (useServerRoomChat waits for
  /// "ready"): the server only lets members read a room's chat, so listening before the join got nothing at all.
  /// After a reconnect it listens again, as a member once more.
  void _listenChat() {
    if (_disposed) return;
    _chatOff?.call();
    _subs.remove(_chatOff);
    final off = Realtime.instance.subscribe(roomChatTopic(room.id), _onChat);
    _chatOff = off;
    _subs.add(off);
  }

  void _onChat(dynamic body) {
    final d = obj(body);
    if (d?['type'] == 'DELETED' && d?['messageId'] != null) {
      _dropChat('${d!['messageId']}');
      return;
    }
    final m = RoomChatLine.read(body);
    if (m != null) _addChat(m);
  }

  /// An unsent message leaves the chat (its key stays known, so it can't come back).
  void _dropChat(String messageId) {
    if (_disposed) return;
    _chatKeys.add('id:$messageId');
    chat.removeWhere((m) => m.id == messageId);
    _notify();
  }

  /// Unsend your own message for everyone. Returns an error to show, or null.
  Future<String?> unsendChat(RoomChatLine m) async {
    final id = m.id;
    if (id == null) return "This message can't be unsent.";
    try {
      await unsendRoomChat(room.id, id);
      _dropChat(id);
      return null;
    } catch (e) {
      return e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't unsend. Try again.";
    }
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

  /// The speaker is off: everything the room plays is silent (voices, songs, gift sounds, the room's video).
  static final ValueNotifier<bool> silent = ValueNotifier(false);

  void toggleSpeaker() {
    speakerOn = !speakerOn;
    silent.value = !speakerOn;
    _tellMixer();
    _applySpeaker();
    _notify();
  }

  /// Your own song is played here by the phone's mixer, not through the call's speaker.
  void _tellMixer() => _musicCh.invokeMethod('speaker', {'on': speakerOn}).catchError((_) => null);

  void _applySpeaker() {
    final r = _lk;
    if (r == null) return;
    for (final p in r.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        final song = (pub.name).startsWith(_musicPrefix);
        pub.track?.mediaStreamTrack.enabled = speakerOn && !ducked && !(song && musicOff);
      }
    }
  }

  /* ---------------- one voice at a time (the web's lib/app/voice-duck.ts) ---------------- */

  static int _duckHolders = 0;

  /// True while another call (a game's own voice channel) is on: the room is silent and your room mic is off.
  bool get ducked => _duckHolders > 0;

  /// Starts a call that should silence the voice room; call the returned function when it ends. The room's sound comes
  /// back after; the mic stays off until you turn it on.
  static VoidCallback duckRoomVoice() {
    _duckHolders++;
    final s = current.value;
    if (_duckHolders == 1 && s != null) {
      s._applySpeaker();
      if (s._musicHold) s._player?.stopAll();
      if (s.micOn) {
        s._wantMic = false;
        unawaited(s._setMic(false));
      }
      s._notify();
    }
    var done = false;
    return () {
      if (done) return;
      done = true;
      _duckHolders = math.max(0, _duckHolders - 1);
      final s = current.value;
      if (_duckHolders == 0 && s != null && !s._disposed) {
        s._applySpeaker();
        s._notify();
      }
    };
  }

  /* ---------------- music (RoomMusic.tsx / useLiveVoice.ts) ---------------- */

  /// Songs go into the call as their own audio track named "music:(title)".
  static const _musicPrefix = 'music:';

  /// The song playing in the room right now, and who is playing it.
  ({String title, String userId})? nowPlaying;

  /// The title the player broadcasts on /topic/voice-rooms/{id}/music (web and app players both send it). A song
  /// played from the app goes out inside the player's mic audio, so this is how listeners see its name.
  String? songOnAir;

  /// Whether the room's song is playing now (paused keeps its title, like the web's pill; only the disc stops).
  bool songOnAirPlaying = false;

  /// The player on this phone, if the owner / an admin has opened it (null otherwise).
  RoomMusicPlayer? get activePlayer => _player;

  /// Could someone else really be sending a song now? A song goes out as a "music:" track (website) or inside the mic
  /// of the owner or an admin on a seat (app). With neither, the room's "now playing" is a left-over of someone gone.
  ///
  /// A song from the app is only believed while its "playing" message is recent (a song is rarely over 8 minutes; the
  /// message comes again on every play / pause / next): an old one left behind by someone whose phone closed must
  /// never block the room's music (owner, 2026-12-09).
  bool get songAlive {
    final r = _lk;
    if (r == null || voice != VoiceStatus.connected) return false;
    final fresh = _songOnAirAt != null && DateTime.now().difference(_songOnAirAt!) < const Duration(minutes: 8);
    for (final p in r.remoteParticipants.values) {
      final pubs = p.audioTrackPublications;
      if (pubs.any((x) => x.name.startsWith(_musicPrefix))) return true;
      final id = _who(p.identity);
      if (fresh && (state?.isStaff(id) ?? false) && (state?.seatOf(id) ?? -1) >= 0 && pubs.any((x) => !x.muted)) return true;
    }
    return false;
  }

  /// When the room's "now playing" last said a song is playing.
  DateTime? _songOnAirAt;

  /// The song to show: the one on air, unless it's a left-over.
  String? get airTitle => songOnAir != null && songOnAirPlaying && !songAlive ? null : songOnAir;

  void _songMayEnd() {
    _music();
    _player?.recheck();
  }

  void _onSongOnAir(dynamic d) {
    final t = d is Map && d['title'] is String && (d['title'] as String).isNotEmpty ? d['title'] as String : null;
    final on = t != null && d is Map && d['playing'] == true;
    if (on) _songOnAirAt = DateTime.now();
    if (t == songOnAir && on == songOnAirPlaying) return;
    songOnAir = t;
    songOnAirPlaying = on;
    _notify();
  }

  /// "Music off": other people's songs are silent on this phone (voices still play).
  bool musicOff = false;
  final _songsHeard = <String, String>{};

  void setMusicOff(bool v) {
    musicOff = v;
    _applySpeaker();
    _notify();
  }

  /* ---- playing songs (owner and admins): the phone mixes the song into what it sends (MusicMixer.kt) ---- */

  RoomMusicPlayer? _player;
  static const _musicCh = MethodChannel('panchayat/music');

  /// The room's song player, for the owner and admins (made the first time they open the songs).
  RoomMusicPlayer? get musicPlayer {
    if (!isStaff || _disposed) return _player;
    return _player ??= RoomMusicPlayer(roomId: room.id, holdMic: _holdMicForMusic, releaseMic: _releaseMicForMusic, songPossible: () => songAlive, toast: (t) => photoNote?.call(t));
  }

  /// A song is going out: the mic stays on for it. [_voiceWhileMusic] is whether your own voice goes out too.
  bool _musicHold = false;
  bool _voiceWhileMusic = false;

  Future<String?> _holdMicForMusic() async {
    if (!onSeat) return 'Take a seat to play songs for the room.';
    if (mutedByStaff) return 'The owner or an admin muted you.';
    if (ducked) return 'Songs can play when the game call ends.';
    // Just sat down, or the voice is just coming back: a moment for the room to let you send
    for (var i = 0; i < 25 && !_disposed && (_lk == null || voice != VoiceStatus.connected || !(_lk?.localParticipant?.permissions.canPublish ?? false)); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final lp = _lk?.localParticipant;
    if (_disposed || lp == null || voice != VoiceStatus.connected) return 'Voice is still connecting. Try again in a moment.';
    if (!lp.permissions.canPublish) return 'Waiting for the room to let you talk…';
    canPublish = true;
    if (!_musicHold) {
      _voiceWhileMusic = micOn;
      _musicHold = true;
    }
    try {
      await _musicCh.invokeMethod('voice', {'on': _voiceWhileMusic});
      if (!lp.isMicrophoneEnabled()) await lp.setMicrophoneEnabled(true);
    } catch (_) {
      _musicHold = false;
      return "The microphone couldn't start. Allow it in Settings › Panchayat.";
    }
    micOn = _voiceWhileMusic;
    _notify();
    return null;
  }

  void _releaseMicForMusic() {
    if (!_musicHold) return;
    _musicHold = false;
    _musicCh.invokeMethod('voice', {'on': true}).catchError((_) => null);
    _wantMic = _voiceWhileMusic;
    if (!_voiceWhileMusic) {
      unawaited(_setMic(false));
    } else {
      _notify();
    }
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

  /* ---------------- background voice (Android foreground service) ---------------- */

  /// While voice is up, the service keeps the room alive in the background; its notification shows the mic state.
  void _syncBackgroundService() {
    if (current.value != this) return;
    final up = _lk != null && (voice == VoiceStatus.connected || voice == VoiceStatus.reconnecting);
    final bridge = VoiceServiceBridge.instance;
    if (!up) {
      if (voice == VoiceStatus.error || ended != null) bridge.stop();
      return;
    }
    bridge.onToggleMic = () {
      current.value?.toggleMic();
    };
    bridge.onLeave = () {
      current.value?.leaveFromNotification();
    };
    bridge.show(room: room.name, muted: !micOn);
  }

  /* ---------------- mic ---------------- */

  bool _micBusy = false;

  void _syncMic() {
    final lp = _lk?.localParticipant;
    canPublish = lp?.permissions.canPublish ?? false;
    micOn = _musicHold ? _voiceWhileMusic : (lp?.isMicrophoneEnabled() ?? false);
    if (_musicHold) {
      if (!onSeat || mutedByStaff || ducked) {
        _player?.stopAll();
      } else if (lp != null && canPublish && !lp.isMicrophoneEnabled() && !_micBusy) {
        // The song goes out through the mic: back on after a reconnect
        _micBusy = true;
        unawaited(lp.setMicrophoneEnabled(true).then((_) {}, onError: (_) {}).whenComplete(() => _micBusy = false));
      }
    }
    if (_wantMic && canPublish && !micOn && !mutedByStaff) unawaited(_setMic(true));
    _notify();
  }

  Future<void> _setMic(bool on) async {
    final lp = _lk?.localParticipant;
    if (lp == null) return;
    final started = Stopwatch()..start();
    try {
      await lp.setMicrophoneEnabled(on);
      if (on) reportVoiceMetric('mic_publish', ms: started.elapsedMilliseconds);
    } catch (e) {
      if (on) {
        error = "The microphone couldn't start. Allow it in Settings › Panchayat.";
        reportVoiceMetric('connect_failed', reason: '$e'.toLowerCase().contains('permission') ? 'mic_denied' : 'mic_other');
      }
    }
    micOn = _musicHold ? _voiceWhileMusic : lp.isMicrophoneEnabled();
    _notify();
  }

  /// The mic button. Returns a reason when it can't.
  Future<String?> toggleMic() async {
    if (!onSeat) return 'Take a seat to talk.';
    if (mutedByStaff && !micOn) return 'The owner or an admin muted you.';
    // A song is holding the mic: the button only turns your own voice on or off
    if (_musicHold) {
      _voiceWhileMusic = !_voiceWhileMusic;
      _wantMic = _voiceWhileMusic;
      micOn = _voiceWhileMusic;
      await _musicCh.invokeMethod('voice', {'on': _voiceWhileMusic}).catchError((_) => null);
      _syncBackgroundService();
      _notify();
      return null;
    }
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
    // Mic order asks first, unless you're staff or already on a seat (then you just move)
    if (s.micOrder && !isStaff && !onSeat) return _do(() => RoomStateApi.joinMicQueue(room.id));
    _wantMic = true;
    final r = await _do(() => RoomStateApi.takeSeat(room.id, seat));
    if (r != null) _wantMic = false;
    _syncMic();
    return r;
  }

  /// Takes the first free seat (not the host's) so you can talk (games do this on your turn). False when none is free.
  bool sitToTalk() {
    if (onSeat) return true;
    final s = state;
    if (s == null) return false;
    for (var i = 1; i < s.seats.length; i++) {
      if ((s.seats[i] ?? '').isEmpty && !s.closedSeats.contains(i)) {
        unawaited(takeSeat(i));
        return true;
      }
    }
    return false;
  }

  /// You pressed "leave seat" (so it isn't a seat lost to a bad network).
  bool _standing = false;

  Future<String?> leaveSeat() async {
    _standing = true;
    _lost = null;
    _wantMic = false;
    if (micOn) unawaited(_setMic(false));
    try {
      return await _do(() => RoomStateApi.leaveSeat(room.id));
    } finally {
      _standing = false;
    }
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
  Future<String?> inviteToSeat(String userId, [int? seat]) => _do(() => RoomStateApi.inviteToSeat(room.id, userId, seat));
  Future<String?> setAdmin(String userId, bool on) => _do(() => RoomStateApi.setAdmin(room.id, userId, on));
  Future<String?> setCoOwner(String userId, bool on) => _do(() => RoomStateApi.setCoOwner(room.id, userId, on));
  Future<String?> ban(String userId) => _do(() => RoomStateApi.ban(room.id, userId));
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

  /// A photo is on its way up (the photo button shows a spinner).
  bool sendingPhoto = false;

  /// Owner turned photos off ("No Images"); the owner can still send them.
  bool get photosAllowed => room.settings['noImages'] != true || isOwner;

  /// Sends a JPG / PNG to the room chat (POST /api/voice-rooms/{id}/chat/image, like the web). Returns an error to
  /// show, "pending" while the photo check runs (it reaches the room once it passes), or null when it's in.
  Future<String?> sendPhoto(Uint8List bytes, String name) async {
    if (room.settings['banText'] == true && !isStaff) return 'The owner turned off text chatting in this room';
    if (!RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(name)) return 'Send a JPG or PNG photo.';
    if (bytes.length > 8 * 1024 * 1024) return 'Photos can be up to 8 MB.';
    sendingPhoto = true;
    _notify();
    try {
      final res = await Api.instance.call('/api/voice-rooms/${Uri.encodeComponent(room.id)}/chat/image',
          method: 'POST', auth: true, forbiddenIsAccess: true, timeout: const Duration(minutes: 2), files: [UploadFile('file', bytes, name)]);
      final mod = obj(obj(res)?['moderation']);
      if (mod != null) {
        final status = '${mod['status'] ?? ''}';
        if (status == 'REJECTED') return _photoRejected;
        if (status == 'APPROVED') return null;
        // Being checked: the verdict comes on /user/queue/notify; the approved photo arrives on the room's chat
        final mediaId = '${mod['mediaId'] ?? ''}';
        VoidCallback? stop;
        final timer = Timer(const Duration(minutes: 15), () => stop?.call());
        stop = Realtime.instance.subscribe('/user/queue/notify', (body) {
          final b = obj(body);
          final type = str(b?['type']) ?? '';
          if (!type.startsWith('MEDIA_') || '${b?['mediaId']}' != mediaId || type == 'MEDIA_MANUAL_REVIEW') return;
          if (type == 'MEDIA_REJECTED') photoNote?.call(_photoRejected);
          if (type == 'MEDIA_FAILED') photoNote?.call('Photo nahi bheji ja saki. Try again.');
          timer.cancel();
          stop?.call();
        });
        return 'pending';
      }
      final m = RoomChatLine.read(res);
      if (m != null) _addChat(m);
      return null;
    } catch (e) {
      return e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't send the photo.";
    } finally {
      sendingPhoto = false;
      _notify();
    }
  }

  static const _photoRejected = 'Community rules ki wajah se yeh photo nahi bheji gayi.';

  /// Shows a late note about a photo (rejected after its check). Set by the room screen.
  void Function(String)? photoNote;

  Future<String?> sendGift(Gift g, String toUserId, int count, {bool combo = true, bool fromBag = false, String? message}) async {
    try {
      final ev = await sendRoomGift(room.id, g.id, toUserId, count, fromBag: fromBag, message: message);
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
