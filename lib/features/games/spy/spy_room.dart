/// A Spy in the Village room (the web's SpyRoomView.tsx): chairs down both sides of the evening chaupal, the hanging
/// board with the room name, category and my word, a lantern timer, Jasoos Chacha's running commentary, and the
/// popups for each step (category vote, word reveal, who is out, the spy's last guess, the result). Free tomatoes and
/// marigolds fly to a player's face. Voice: everyone listens; the server opens only the speaker's mic while describing.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/games/gaddar/gaddar_sound.dart';
import 'package:panchayat/features/games/spy/spy_api.dart';
import 'package:panchayat/features/games/spy/spy_art.dart';
import 'package:panchayat/features/games/spy/spy_details.dart';
import 'package:panchayat/features/games/spy/spy_parts.dart';
import 'package:panchayat/features/games/spy/spy_voice.dart';
import 'package:panchayat/features/social/data/social_api.dart' show addFriend;
import 'package:panchayat/features/voice_rooms/ui/widgets/emotes.dart';
import 'package:panchayat/shared/invites/invites.dart' show openChatInviteSheet;
import 'package:panchayat/shared/widgets/person_sheet.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

const _gold = Color(0xFFFFD34D);
const _red = Color(0xFFF2483A);
const _green = Color(0xFF2FBF68);

class _Flight {
  final int key;
  final String kind;
  final int from, to;
  const _Flight(this.key, this.kind, this.from, this.to);
}

/// Tells open pages (details, people) that the room changed.
class RoomChanges extends ChangeNotifier {
  void ping() => notifyListeners();
}

class SpyRoomView extends StatefulWidget {
  final SpyRoom initial;
  final VoidCallback onLeft;
  const SpyRoomView({super.key, required this.initial, required this.onLeft});
  @override
  State<SpyRoomView> createState() => _SpyRoomViewState();
}

class _SpyRoomViewState extends State<SpyRoomView> with AlwaysDark {
  late SpyRoom _room = widget.initial;
  late double _offset = widget.initial.serverTime - _nowMs();
  late List<SpyLine> _chat = widget.initial.chat;
  final Map<int, (int, String, String?)> _bursts = {};
  final List<_Flight> _flights = [];
  final Map<int, (int, String)> _hits = {};
  final Map<String, int> _likes = {};
  bool _speakerOn = true, _micWanted = false, _hideResult = false, _annOpen = true, _gone = false;
  final _text = TextEditingController();
  final _stage = GlobalKey();
  final Map<int, GlobalKey> _seatKeys = {};
  final Set<String> _seenFx = {};
  final _voice = SpyVoice();
  final _changes = RoomChanges();
  VoidCallback? _off;
  Timer? _ping, _hb, _clock;
  StompStatus _lastStatus = Realtime.instance.status.value;
  late String _lastPhase = widget.initial.phase;
  late int _lastSpeaker = widget.initial.speakerSeat;
  String? _lastAnnouncement, _lastMicError;
  int? _shownSecs;
  int _seq = 0;

  String get _id => widget.initial.id;
  static double _nowMs() => DateTime.now().millisecondsSinceEpoch.toDouble();

  @override
  void initState() {
    super.initState();
    _voice.addListener(_onVoice);
    _off = Realtime.instance.subscribe(spyTopic(_id), _onLive);
    Realtime.instance.status.addListener(_onStatus);
    // Heartbeat (the server drops someone not seen for 45 s) and a ticking clock
    _hb = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
    _clock = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_timerSecs() != _shownSecs && mounted) setState(() {});
    });
    _lastAnnouncement = widget.initial.advanced?.announcement;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final f in widget.initial.fx) {
        _playFx(f);
      }
    });
    _syncVoice();
  }

  @override
  void dispose() {
    _off?.call();
    Realtime.instance.status.removeListener(_onStatus);
    _ping?.cancel();
    _hb?.cancel();
    _clock?.cancel();
    _voice.removeListener(_onVoice);
    _voice.dispose();
    _changes.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _changes.ping();
  }

  void _onVoice() {
    if (!mounted) return;
    final err = _voice.micError;
    if (err != null && err != _lastMicError) showToast(context, err);
    _lastMicError = err;
    setState(() {});
  }

  void _onStatus() {
    final s = Realtime.instance.status.value;
    if (s == StompStatus.connected && _lastStatus != StompStatus.connected && _lastStatus != StompStatus.idle && _lastStatus != StompStatus.connecting) {
      unawaited(_refresh());
    }
    _lastStatus = s;
  }

  void _onLive(dynamic raw) {
    final ev = SpyEvent.read(raw);
    if (ev == null || !mounted) return;
    switch (ev.k) {
      case 'ping':
        _ping ??= Timer(const Duration(milliseconds: 120), () {
          _ping = null;
          unawaited(_refresh());
        });
      case 'chat':
        setState(() => _chat = [..._tail(_chat), SpyLine('chat', ev.text, name: ev.name, from: ev.from, seat: ev.seat, t: ev.t)]);
      case 'emote':
        _playFx(ev);
      case 'throw':
        if (ev.text.isNotEmpty) {
          setState(() => _chat = [..._tail(_chat), SpyLine('throw', ev.text, t: ev.t)]);
        } else {
          _playFx(ev);
        }
      case 'like':
        setState(() => _likes[ev.to] = (_likes[ev.to] ?? 0) + 1);
    }
  }

  List<SpyLine> _tail(List<SpyLine> c) => c.length > 59 ? c.sublist(c.length - 59) : c;

  /// Emotes and throws: each plays once, whether it came live, as the answer to my own tap, or in the room view.
  void _playFx(SpyEvent? ev) {
    if (ev == null || !mounted || (ev.k != 'emote' && ev.k != 'throw')) return;
    final id = ev.id;
    if (id != null) {
      if (!_seenFx.add(id)) return;
      if (_seenFx.length > 200) {
        final keep = _seenFx.toList().sublist(_seenFx.length - 100);
        _seenFx
          ..clear()
          ..addAll(keep);
      }
    }
    final key = ++_seq;
    if (ev.k == 'emote') {
      final seat = ev.seat;
      setState(() => _bursts[seat] = (key, ev.e, ev.result));
      Timer(Duration(milliseconds: isSticker(ev.e) ? 3700 : (isGameEmote(ev.e) ? 3200 : 2600)), () {
        if (mounted && _bursts[seat]?.$1 == key) setState(() => _bursts.remove(seat));
      });
    } else if (ev.kind != null && ev.toSeat != null) {
      setState(() => _flights.add(_Flight(key, ev.kind!, ev.fromSeat, ev.toSeat!)));
    }
  }

  void _apply(SpyRoom r) {
    if (!mounted) return;
    _offset = r.serverTime - _nowMs();
    setState(() {
      if (r.version >= _room.version || r.phase != _room.phase) _room = r;
      _chat = r.chat;
    });
    for (final f in r.fx) {
      _playFx(f);
    }
    _afterChange();
  }

  Future<void> _refresh() async {
    if (_gone) return;
    try {
      _apply(await SpyApi.view(_id));
    } catch (e) {
      if (e is ApiError && (e.status == 404 || e.status == 410) && !_gone) {
        _gone = true;
        if (mounted) showToast(context, spyErr(e));
        widget.onLeft();
      }
    }
  }

  Future<bool> _act(String action, [Map<String, dynamic>? body]) async {
    try {
      final r = await SpyApi.act(_id, action, body);
      if (SpyRoom.isRoom(r)) _apply(SpyRoom.read(r));
      return true;
    } catch (e) {
      if (mounted) showToast(context, spyErr(e));
      return false;
    }
  }

  Future<void> _leave() async {
    _gone = true;
    try {
      await SpyApi.act(_id, 'leave');
    } catch (_) {}
    widget.onLeft();
  }

  /// Sounds on phase changes, the voice, and the announcement opening again when it changes.
  void _afterChange() {
    final r = _room;
    final mySeat = r.me.seat;
    if (_lastPhase != r.phase) {
      _lastPhase = r.phase;
      _hideResult = false;
      switch (r.phase) {
        case 'REVEAL':
          sfx(Sfx.reveal);
        case 'VOTE':
          sfx(Sfx.voteOpen);
        case 'OUT':
          sfx(Sfx.voteLock);
        case 'RESULT':
          final mine = mySeat >= 0 && mySeat < r.seats.length ? r.seats[mySeat] : null;
          final res = r.result;
          final won = res != null && mine?.role != null ? (res.winner == 'SPIES') == (mine!.role == 'SPY') : null;
          sfx(won == false ? Sfx.lose : Sfx.win);
      }
    }
    if (_lastSpeaker != r.speakerSeat) {
      _lastSpeaker = r.speakerSeat;
      if (r.speakerSeat >= 0) sfx(r.speakerSeat == mySeat ? Sfx.myTurn : Sfx.turn);
    }
    final ann = r.advanced?.announcement;
    if (ann != _lastAnnouncement) {
      _lastAnnouncement = ann;
      _annOpen = true;
    }
    _syncVoice();
  }

  bool get _iSpeak => _room.phase == 'DESCRIBE' && _room.speakerSeat == _room.me.seat && _room.me.seat >= 0;

  /// Voice: lobby/result = my mic button; describing = on for my turn; last guess = on for the spy.
  void _syncVoice() {
    final r = _room;
    final auto = _iSpeak || (r.phase == 'GUESS' && r.me.canGuess);
    final free = r.phase == 'LOBBY' || r.phase == 'RESULT';
    final want = (free ? _micWanted && r.me.seat >= 0 : auto) && r.me.canSpeak;
    _voice.update(_id, wantMic: want, speakerOn: _speakerOn);
  }

  int? _timerSecs() {
    final r = _room;
    final now = _nowMs() + _offset;
    int secs(double t) => math.max(0, ((t - now) / 1000).ceil());
    if (r.phase == 'LOBBY') return r.startAt > 0 ? secs(r.startAt) : (r.readyBy > 0 ? secs(r.readyBy) : null);
    return secs(r.endsAt);
  }

  Offset _pointOf(int seat) {
    final stage = _stage.currentContext?.findRenderObject() as RenderBox?;
    if (stage == null || !stage.hasSize) return Offset.zero;
    final el = seat >= 0 ? _seatKeys[seat]?.currentContext?.findRenderObject() as RenderBox? : null;
    if (el == null || !el.attached || !el.hasSize) return Offset(stage.size.width / 2, stage.size.height - 120);
    return stage.globalToLocal(el.localToGlobal(el.size.center(Offset.zero)));
  }

  void _landed(_Flight f) {
    if (!mounted) return;
    final key = ++_seq;
    setState(() {
      _flights.removeWhere((x) => x.key == f.key);
      _hits[f.to] = (key, f.kind);
    });
    Timer(const Duration(milliseconds: 1800), () {
      if (mounted && _hits[f.to]?.$1 == key) setState(() => _hits.remove(f.to));
    });
  }

  Future<void> _throwAt(int seat, String kind) async {
    final target = seat >= 0 && seat < _room.seats.length ? _room.seats[seat].id : null;
    if (target == null) return;
    try {
      final ev = await SpyApi.act(_id, 'throw', {'target': target, 'kind': kind});
      _playFx(SpyEvent.read(ev));
    } catch (e) {
      if (mounted) showToast(context, spyErr(e));
    }
  }

  Future<void> _sendChat() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    setState(() {});
    await _act('chat', {'text': t});
  }

  Future<void> _confirmExit() async {
    final r = _room;
    final playing = r.phase != 'LOBBY' && r.me.seat >= 0 && r.me.alive;
    final go = await showPopCard<bool>(
      context,
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Leave the room?', textAlign: TextAlign.center, style: spyFont(18, color: kInk)),
        const SizedBox(height: 4),
        Text(playing ? 'The game is on. If you leave now you are out.' : 'You can come back with the Room ID.',
            textAlign: TextAlign.center, style: spyBody(13.5, weight: FontWeight.w400, color: kSoft)),
        const SizedBox(height: 16),
        popButtons(no: 'Stay', onNo: () => Navigator.pop(ctx, false), yes: 'Leave', yesColor: _red, onYes: () => Navigator.pop(ctx, true)),
      ]),
    );
    if (go == true) await _leave();
  }

  Future<void> _openSeat(SpySeat s) async {
    final r = _room;
    if (!s.filled) {
      if (r.phase == 'LOBBY') await _act('sit', {'seat': s.index});
      return;
    }
    final mine = s.id == r.me.id;
    final admins = r.advanced?.active == true ? r.advanced!.admins : const <String>[];
    final targetAdmin = admins.contains(s.id);
    final targetOwner = s.id == r.owner;
    final canKick = r.me.manage && !mine && !targetOwner && (r.me.owner || !targetAdmin);
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF101C3D),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _SheetBody(
        title: 'No.${s.index + 1} ${s.name ?? ''}',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            SpyFace(name: s.name, avatarUrl: s.avatarUrl, size: 60),
            const SizedBox(width: 12),
            _darkBtn('View profile', () => Navigator.pop(ctx, 'profile')),
          ]),
          if (!mine) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _throwBtn(const Tomato(size: 30), 'Tomato', const Color(0xFF3A1512), const Color(0x66E8312A), () => Navigator.pop(ctx, 'TOMATO'))),
              const SizedBox(width: 12),
              Expanded(child: _throwBtn(const Marigold(size: 30), 'Flower', const Color(0xFF3A2A08), const Color(0x66FFB21E), () => Navigator.pop(ctx, 'FLOWER'))),
            ]),
          ],
          if (mine && r.phase == 'LOBBY') ...[const SizedBox(height: 12), _wideBtn('Leave this chair', Colors.white.withValues(alpha: .1), Colors.white, () => Navigator.pop(ctx, 'stand'))],
          if (!mine && r.me.owner && r.advanced?.active == true) ...[
            const SizedBox(height: 12),
            _wideBtn(targetAdmin ? 'Remove admin' : 'Make room admin', kBlue.withValues(alpha: .2), const Color(0xFF9CC8FF), () => Navigator.pop(ctx, 'admin'), icon: LucideIcons.shieldCheck),
          ],
          if (canKick && (r.phase == 'LOBBY' || r.phase == 'RESULT')) ...[
            const SizedBox(height: 12),
            _wideBtn('Remove from room', _red.withValues(alpha: .2), const Color(0xFFFF8A7E), () => Navigator.pop(ctx, 'kick')),
          ],
          const SizedBox(height: 12),
          Text('Tomatoes and flowers are free. One every 3 seconds.',
              textAlign: TextAlign.center, style: spyBody(11.5, weight: FontWeight.w400, color: Colors.white.withValues(alpha: .5))),
        ]),
      ),
    );
    if (!mounted || pick == null) return;
    final uid = s.id!;
    switch (pick) {
      case 'profile':
        await showPersonSheet(context, userId: uid, name: s.name, avatarUrl: s.avatarUrl);
      case 'TOMATO' || 'FLOWER':
        await _throwAt(s.index, pick);
      case 'stand':
        await _act('stand');
      case 'admin':
        await _act('admin', {'user': uid, 'on': !targetAdmin});
      case 'kick':
        await _act('kick', {'user': uid});
    }
  }

  Future<void> _openEmotes() async {
    final seated = _room.me.seat >= 0;
    final e = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF101C3D),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .7), child: _EmoteSheet(seated: seated)),
    );
    if (e == null || !mounted) return;
    try {
      final ev = await SpyApi.act(_id, 'emote', {'e': e});
      _playFx(SpyEvent.read(ev));
    } catch (err) {
      if (mounted) showToast(context, spyErr(err));
    }
  }

  Future<void> _openDetails() => pushSpyPage<void>(
        context,
        SpyDetailsPage(room: () => _room, changes: _changes, act: _act, onRoom: _apply, onExit: _confirmExit, onPeople: _openPeople),
      );

  Future<void> _openPeople() => pushSpyPage<void>(context, _PeoplePage(room: () => _room, changes: _changes, onKick: (uid) => _act('kick', {'user': uid})));

  /* ---------------- build ---------------- */

  @override
  Widget build(BuildContext context) {
    final r = _room;
    final me = r.me;
    final mySeat = me.seat;
    final timer = _timerSecs();
    _shownSecs = timer;
    final speaker = r.speakerSeat;
    final seats = r.seats;
    final half = (r.size / 2).ceil();
    final adv = r.advanced;
    final advOn = adv?.active == true;
    final seated = seats.where((s) => s.filled).length;
    final l2 = r.phase == 'LOBBY' ? 'Room ID: ${r.code}' : (r.category != null ? 'Category: ${r.category}' : 'Category: ...');
    final l3 = r.phase == 'LOBBY'
        ? modeName(r.mode)
        : r.noWord
            ? 'My word: (none) 🤫'
            : r.myWord != null
                ? 'My word: ${r.myWord}'
                : (mySeat < 0 ? 'Watching' : 'My word:');
    final center = switch (r.phase) {
      'LOBBY' => r.startAt > 0 ? 'Starting in $timer...' : (seated < r.size ? 'Waiting for players $seated/${r.size}' : 'Room is full. Get ready!'),
      'DESCRIBE' => speaker >= 0 ? (speaker == mySeat ? 'Your turn! Describe your word' : "It's No.${speaker + 1}'s turn to describe") : '',
      'VOTE' => me.alive ? (me.voted != null ? 'Vote sent. Waiting for others...' : 'Who is the spy? Vote now!') : 'Players are voting...',
      _ => '',
    };
    final photo = advOn && adv!.background == 'PHOTO' && (adv.photoUrl ?? '').isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (r.phase == 'RESULT' && !_hideResult && r.result != null) {
          setState(() => _hideResult = true);
          return;
        }
        unawaited(_confirmExit());
      },
      child: Stack(key: _stage, fit: StackFit.expand, children: [
        if (photo) ...[
          netImage(cacheWidth: 1080, adv.photoUrl!, fit: BoxFit.cover),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x8C06102A), Color(0x4006102A), Color(0xB306102A)]),
            ),
          ),
        ] else
          ChaupalBackdrop(dim: .15, theme: advOn ? adv!.background : 'CHAUPAL'),
        SafeArea(
          bottom: false,
          child: Column(children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 74,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _RoundBtn(label: 'Room details', onTap: _openDetails, child: const Icon(LucideIcons.menu, size: 24, color: Colors.white)),
                    if (timer != null && timer > 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFCF6B).withValues(alpha: .2),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: const Color(0xFFFFCF6B).withValues(alpha: .4)),
                        ),
                        child: Text('🏮 ${timer}s', style: spyBody(15, weight: FontWeight.w800, color: const Color(0xFFFFE29A))),
                      ),
                    ],
                  ]),
                ),
                Expanded(child: _Board(title: r.title, l2: l2, l3: l3, highlight: r.myWord != null || r.noWord, advanced: advOn)),
                SizedBox(
                  width: 96,
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    _RoundBtn(label: 'Rules', onTap: () => pushSpyPage<void>(context, const RulesPage()), child: const Icon(LucideIcons.circleHelp, size: 20, color: Colors.white)),
                    const SizedBox(width: 8),
                    _RoundBtn(label: 'People', onTap: _openPeople, badge: r.visitors, child: const Icon(LucideIcons.users, size: 20, color: Colors.white)),
                  ]),
                ),
              ]),
            ),
            // Pinned announcement (Advanced Room)
            if (advOn && (adv!.announcement ?? '').isNotEmpty)
              GestureDetector(
                onTap: () => setState(() => _annOpen = !_annOpen),
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(colors: [const Color(0xFFFF9A1F).withValues(alpha: .9), const Color(0xFFFF5A4A).withValues(alpha: .9)]),
                    border: Border.all(color: Colors.white.withValues(alpha: .25)),
                  ),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(padding: EdgeInsets.only(top: 2), child: Icon(LucideIcons.megaphone, size: 16, color: Colors.white)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(adv.announcement!,
                          maxLines: _annOpen ? null : 1, overflow: _annOpen ? null : TextOverflow.ellipsis, style: spyBody(12.5, color: Colors.white, height: 1.35)),
                    ),
                    AnimatedRotation(turns: _annOpen ? .5 : 0, duration: const Duration(milliseconds: 200), child: const Icon(LucideIcons.chevronDown, size: 16, color: Colors.white)),
                  ]),
                ),
              ),
            // Chairs and the middle of the square
            SizedBox(
              // The space left after the keyboard, so typing in the chat never pushes the bottom bar off screen
              height: math.min((MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom) * (MediaQuery.viewInsetsOf(context).bottom > 0 ? .34 : .5), 440.0),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(
                    left: 96,
                    right: 96,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: center.isEmpty
                            ? const SizedBox.shrink()
                            : Text(center,
                                key: ValueKey(center),
                                textAlign: TextAlign.center,
                                style: spyFont(17, height: 1.15, shadows: const [Shadow(color: Color(0x99000000), blurRadius: 4, offset: Offset(0, 2))])),
                      ),
                      const SizedBox(height: 12),
                      ..._centerButtons(r),
                    ]),
                  ),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    for (final (side, col) in [(0, seats.take(half).toList()), (1, seats.skip(half).toList())])
                      SizedBox(
                        width: 86,
                        child: Column(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                          for (final s in col)
                            _SeatView(
                              key: ValueKey('seat${s.index}'),
                              faceKey: _seatKeys.putIfAbsent(s.index, GlobalKey.new),
                              s: s,
                              room: r,
                              left: side == 0,
                              talking: s.filled && _voice.talking.contains(s.id),
                              isAdmin: advOn && s.filled && adv!.admins.contains(s.id),
                              burst: _bursts[s.index],
                              hit: _hits[s.index],
                              likes: s.likes + (s.filled ? (_likes[s.id] ?? 0) : 0),
                              onTap: () => _openSeat(s),
                              onVote: () => _act('vote', {'target': s.id}),
                            ),
                        ]),
                      ),
                  ]),
                ]),
              ),
            ),
            // Jasoos Chacha's commentary and the chat
            Expanded(child: _ChatLog(lines: _chat, myId: me.id)),
            // Bottom bar
            Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, math.max(MediaQuery.paddingOf(context).bottom, 10)),
              child: Row(children: [
                _RoundBtn(
                  label: _speakerOn ? 'Sound on' : 'Sound off',
                  onTap: () {
                    setState(() => _speakerOn = !_speakerOn);
                    _syncVoice();
                  },
                  child: Icon(_speakerOn ? LucideIcons.volume2 : LucideIcons.volumeX, size: 20, color: Colors.white),
                ),
                if (mySeat >= 0) ...[
                  const SizedBox(width: 8),
                  _RoundBtn(
                    label: _voice.micOn ? 'Mic on' : 'Mic off',
                    active: _voice.micOn,
                    onTap: () {
                      final free = r.phase == 'LOBBY' || r.phase == 'RESULT';
                      if (!me.canSpeak && free) showToast(context, 'Take a chair to talk.');
                      if (free) {
                        setState(() => _micWanted = !_micWanted);
                        _syncVoice();
                      } else {
                        showToast(context, _iSpeak ? 'Your mic is on for your turn.' : "You can talk when it's your turn.");
                      }
                    },
                    child: Icon(_voice.micOn ? LucideIcons.mic : LucideIcons.micOff, size: 20, color: Colors.white),
                  ),
                ],
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.only(left: 16, right: 4),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _text,
                          maxLength: 120,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _sendChat(),
                          textInputAction: TextInputAction.send,
                          style: spyBody(14, weight: FontWeight.w400, color: Colors.white),
                          cursorColor: _gold,
                          decoration: InputDecoration(
                            counterText: '',
                            border: InputBorder.none,
                            isDense: true,
                            hintText: 'Say something...',
                            hintStyle: spyBody(14, weight: FontWeight.w400, color: Colors.white.withValues(alpha: .5)),
                          ),
                        ),
                      ),
                      if (_text.text.trim().isNotEmpty)
                        Press(
                          onTap: _sendChat,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFF9A1F)),
                            child: const Icon(LucideIcons.send, size: 16, color: Colors.white),
                          ),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(width: 8),
                _RoundBtn(label: 'Emoji', onTap: _openEmotes, child: const Icon(LucideIcons.smile, size: 20, color: Colors.white)),
              ]),
            ),
          ]),
        ),
        // Flying throws
        IgnorePointer(
          child: Stack(children: [
            for (final f in _flights) _FlightView(key: ValueKey(f.key), flight: f, from: _pointOf(f.from), to: _pointOf(f.to), onDone: () => _landed(f)),
          ]),
        ),
        // Step popups
        _CategoryPop(room: r, secs: timer ?? 0, onPick: (key) => _act('category', {'key': key})),
        _RevealPop(room: r),
        _OutPop(room: r),
        _GuessPop(room: r, secs: timer ?? 0, onGuess: (w) => _act('guess', {'word': w})),
        if (r.phase == 'RESULT' && !_hideResult && r.result != null)
          _ResultPop(
            room: r,
            likes: _likes,
            onClose: () => setState(() => _hideResult = true),
            onRate: (nice) => _act('rate', {'nice': nice}),
            onLike: (uid) => _act('like', {'target': uid}),
            onFollow: (uid) async {
              try {
                await addFriend(uid);
                if (context.mounted) showToast(context, 'Followed!');
              } catch (e) {
                if (context.mounted) showToast(context, spyErr(e));
              }
            },
          ),
      ]),
    );
  }

  List<Widget> _centerButtons(SpyRoom r) {
    final me = r.me;
    final mySeat = me.seat;
    final seats = r.seats;
    final filled = seats.where((s) => s.filled).toList();
    Widget big(String tone, String text, VoidCallback onTap, {double size = 18}) => FractionallySizedBox(
          widthFactor: .78,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Glossy(tone: tone, height: 48, onTap: onTap, child: Text(text, style: spyFont(size))),
            ),
          ),
        );
    return [
      if (r.phase == 'LOBBY')
        if (mySeat >= 0) ...[
          big('sky', 'Invite', () => openChatInviteSheet(context, title: 'Invite friends', kind: 'GAME', code: r.code, table: 'SPY')),
          const SizedBox(height: 12),
          big(me.ready ? 'gold' : 'green', me.ready ? 'Cancel' : 'Ready', () => _act('ready', {'ready': !me.ready})),
          if (me.manage && filled.length >= 4 && filled.every((s) => s.ready) && seats.any((s) => !s.filled)) ...[
            const SizedBox(height: 12),
            Press(
              onTap: () => _act('start'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .25))),
                child: Text('▶ Start now with ${filled.length}', style: spyBody(12.5, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ],
        ] else if (seats.any((s) => !s.filled))
          big('green', 'Take a seat', () => _act('sit'))
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99)),
            child: Text('You are watching. A seat frees up after the game.', textAlign: TextAlign.center, style: spyBody(12, color: Colors.white)),
          ),
      if (_iSpeak) big('orange', "✓ I'm done", () => _act('done'), size: 17),
      if (r.phase == 'DESCRIBE' && r.speakerSeat >= 0 && r.speakerSeat != mySeat)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _ThrowButton(kind: 'TOMATO', onTap: () => _throwAt(r.speakerSeat, 'TOMATO')),
          const SizedBox(width: 24),
          _ThrowButton(kind: 'FLOWER', onTap: () => _throwAt(r.speakerSeat, 'FLOWER')),
        ]),
    ];
  }

  Widget _darkBtn(String text, VoidCallback onTap) => Press(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
          child: Text(text, style: spyBody(14, weight: FontWeight.w700, color: Colors.white)),
        ),
      );

  Widget _throwBtn(Widget pic, String label, Color bg, Color ring, VoidCallback onTap) => Press(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16), border: Border.all(color: ring)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [pic, const SizedBox(width: 8), Text(label, style: spyBody(15, weight: FontWeight.w700, color: Colors.white))]),
        ),
      );

  Widget _wideBtn(String text, Color bg, Color fg, VoidCallback onTap, {IconData? icon}) => Press(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
            Text(text, style: spyBody(15, weight: FontWeight.w700, color: fg)),
          ]),
        ),
      );
}

/* ---------------- pieces ---------------- */

class _SheetBody extends StatelessWidget {
  final String title;
  final Widget child;
  const _SheetBody({required this.title, required this.child});
  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 40, height: 4, margin: const EdgeInsets.only(top: 10), decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)))),
          Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 12), child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyFont(18))),
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), child: child),
        ]),
      );
}

class _RoundBtn extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final bool active;
  final int badge;
  const _RoundBtn({required this.label, required this.onTap, required this.child, this.active = false, this.badge = 0});
  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        button: true,
        child: Press(
          scale: .88,
          onTap: onTap,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? _green : Colors.black.withValues(alpha: .28),
                border: Border.all(color: Colors.white.withValues(alpha: active ? .4 : .15)),
              ),
              child: child,
            ),
            if (badge > 0)
              Positioned(
                right: -4,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0xFFFF7A12), borderRadius: BorderRadius.circular(99)),
                  child: Text('$badge', style: spyBody(10, weight: FontWeight.w900, color: Colors.white)),
                ),
              ),
          ]),
        ),
      );
}

/// The hanging board: room name, then Room ID / category and mode / my word.
class _Board extends StatelessWidget {
  final String title, l2, l3;
  final bool highlight, advanced;
  const _Board({required this.title, required this.l2, required this.l3, required this.highlight, required this.advanced});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1200),
        builder: (context, v, c) {
          const keys = [-3.0, 1.5, -.6, 0.0];
          final x = v * 3;
          final i = x.floor().clamp(0, 2);
          final deg = keys[i] + (keys[i + 1] - keys[i]) * (x - i);
          return Transform.rotate(angle: deg * math.pi / 180, alignment: Alignment.topCenter, child: c);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFF3B2410),
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 18, offset: Offset(0, 8))],
              ),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFC07F40), Color(0xFFA0632C), Color(0xFF7D4819)]),
                ),
                child: Column(children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (advanced) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(LucideIcons.crown, size: 16, color: _gold)),
                    Flexible(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: spyFont(16, color: advanced ? _gold : const Color(0xFFFFF4D6), height: 1.2, shadows: const [Shadow(color: Color(0xFF5A2A06), offset: Offset(0, 1))])),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFF5A3412).withValues(alpha: .55), borderRadius: BorderRadius.circular(12)),
                    child: Column(children: [
                      Text(l2, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(12.5, weight: FontWeight.w700, color: const Color(0xFFFFE9BF))),
                      Text(l3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: spyBody(13, weight: FontWeight.w800, color: highlight ? _gold : const Color(0xFFFFE9BF).withValues(alpha: .8))),
                    ]),
                  ),
                ]),
              ),
            ),
            for (final a in const [.18, .82])
              Positioned(
                top: -12,
                left: 0,
                right: 0,
                child: Align(alignment: Alignment(a * 2 - 1, 0), child: Container(width: 2, height: 20, color: const Color(0xFF3B2410))),
              ),
          ]),
        ),
      );
}

/// A ring that pulses while someone talks.
class _Pulse extends StatefulWidget {
  final bool on;
  final Widget child;
  const _Pulse({required this.on, required this.child});
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  @override
  void initState() {
    super.initState();
    if (widget.on) _c.repeat();
  }

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    if (widget.on && !_c.isAnimating) _c.repeat();
    if (!widget.on && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final p = widget.on ? math.sin(_c.value * math.pi) : 0.0;
          final ring = widget.on ? 3 + 4 * p : 3.0;
          final col = widget.on ? Color.lerp(_gold, _gold.withValues(alpha: .35), p)! : Colors.white.withValues(alpha: .85);
          return Container(decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: col, spreadRadius: ring)]), child: child);
        },
        child: widget.child,
      );
}

/// Grows from small with a little overshoot.
class _PopIn extends StatelessWidget {
  final Widget child;
  const _PopIn({super.key, required this.child});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: .3, end: 1),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutBack,
        builder: (context, v, c) => Transform.scale(scale: v, child: c),
        child: child,
      );
}

class _SeatView extends StatelessWidget {
  final GlobalKey faceKey;
  final SpySeat s;
  final SpyRoom room;
  final bool left, talking, isAdmin;
  final (int, String, String?)? burst;
  final (int, String)? hit;
  final int likes;
  final VoidCallback onTap, onVote;
  const _SeatView({
    super.key,
    required this.faceKey,
    required this.s,
    required this.room,
    required this.left,
    required this.talking,
    required this.isAdmin,
    required this.burst,
    required this.hit,
    required this.likes,
    required this.onTap,
    required this.onVote,
  });

  Widget _badge(Widget child, Color bg, {double size = 24}) => Container(
        constraints: BoxConstraints(minWidth: size, minHeight: size),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white, width: 2)),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final filled = s.filled;
    final isOwner = filled && s.id == room.owner;
    final speaking = room.phase == 'DESCRIBE' && room.speakerSeat == s.index;
    final me = room.me;
    final canVote = room.phase == 'VOTE' && me.alive && me.voted == null && filled && s.alive == true && !s.quit && s.index != me.seat;
    final out = filled && room.phase != 'LOBBY' && (s.quit || s.alive == false);
    final stillVoting = room.phase == 'VOTE' && filled && s.alive == true && !s.quit && s.voted == false;
    final iVotedThis = room.phase == 'VOTE' && me.voted != null && me.voted == s.id;
    final on = speaking || talking;
    final h = hit;
    final b = burst;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(
        onTap: onTap,
        child: Semantics(
          button: true,
          label: filled ? 'No.${s.index + 1} ${s.name}' : 'Empty seat ${s.index + 1}',
          child: SizedBox(
            key: faceKey,
            width: 64,
            height: 64,
            child: Stack(clipBehavior: Clip.none, children: [
              if (filled)
                _Pulse(
                  on: on,
                  child: Stack(children: [
                    SpyFace(name: s.name, avatarUrl: s.avatarUrl, size: 64, grey: out),
                    if (out)
                      Container(
                        width: 64,
                        height: 64,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .55)),
                        child: s.quit ? Text('Quit', style: spyBody(11, weight: FontWeight.w900, color: Colors.white)) : const Text('👻', style: TextStyle(fontSize: 26)),
                      ),
                    if (stillVoting)
                      Container(
                        width: 64,
                        height: 64,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .45)),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Text('✋', style: TextStyle(fontSize: 20, height: 1)),
                          Text('Voting', style: spyBody(10, weight: FontWeight.w700, color: Colors.white, height: 1)),
                        ]),
                      ),
                  ]),
                )
              else
                CustomPaint(
                  painter: _DashedCircle(),
                  child: Container(
                    width: 64,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1)),
                    child: Text('+', style: spyBody(26, weight: FontWeight.w300, color: Colors.white.withValues(alpha: .7))),
                  ),
                ),
              if (h != null)
                Positioned.fill(
                  child: OverflowBox(
                    maxWidth: 80,
                    maxHeight: 80,
                    child: _PopIn(key: ValueKey(h.$1), child: h.$2 == 'TOMATO' ? const Tomato(size: 70, splat: true) : const Marigold(size: 58)),
                  ),
                ),
              Positioned(left: -4, top: -4, child: _badge(Text('${s.index + 1}', style: spyBody(12, weight: FontWeight.w900, color: Colors.white)), isOwner ? const Color(0xFFFF9A1F) : kBlue)),
              if (isOwner) const Positioned(top: -14, left: 22, child: Icon(LucideIcons.crown, size: 20, color: _gold, shadows: [Shadow(color: Color(0xFFC98A00), blurRadius: 2)])),
              if (isAdmin) Positioned(left: -4, bottom: -4, child: _badge(const Icon(LucideIcons.shieldCheck, size: 12, color: Colors.white), kBlue, size: 20)),
              if (filled && room.phase == 'LOBBY' && s.ready) Positioned(right: -4, top: -4, child: _badge(Text('✓', style: spyBody(13, weight: FontWeight.w900, color: Colors.white)), _green)),
              if (s.role != null && (out || room.phase == 'RESULT'))
                Positioned(
                  right: -8,
                  top: -4,
                  child: _badge(Text(s.role == 'SPY' ? 'Spy' : 'Villager', style: spyBody(10, weight: FontWeight.w900, color: Colors.white)), s.role == 'SPY' ? _red : _green, size: 18),
                ),
              if ((room.phase == 'OUT' || room.phase == 'GUESS') && s.votes > 0)
                Positioned(right: -4, bottom: -4, child: _badge(Text('${s.votes}', style: spyBody(12, weight: FontWeight.w900, color: Colors.white)), _red)),
              if (on && filled) Positioned(top: 12, left: left ? 64 + 4 : null, right: left ? null : 64 + 4, child: const _MicBubble()),
              if (b != null) Positioned(left: 0, right: 0, top: 0, child: Center(child: EmoteBurst(key: ValueKey(b.$1), emote: b.$2, result: b.$3, size: 64))),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 4),
      SizedBox(
        width: 84,
        child: Text(filled ? (s.name ?? '') : '',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: spyBody(12, weight: FontWeight.w700, color: Colors.white).copyWith(shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 2, offset: Offset(0, 1))])),
      ),
      if (likes > 0 && room.phase == 'RESULT') Text('👍 $likes', style: spyBody(10.5, weight: FontWeight.w700, color: _gold)),
      if (canVote)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Press(
            scale: .9,
            onTap: onVote,
            child: Container(
              width: 74,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFC24A), Color(0xFFFF8A12)]),
                boxShadow: const [BoxShadow(color: Color(0xFF9A4A06), offset: Offset(0, 3))],
              ),
              child: Text('Vote', style: spyBody(13, weight: FontWeight.w800, color: Colors.white)),
            ),
          ),
        ),
      if (iVotedThis)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Transform.rotate(
            angle: -8 * math.pi / 180,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: _red, width: 2)),
              child: Text('SHAK!', style: spyBody(11, weight: FontWeight.w900, color: const Color(0xFFFF8A7E))),
            ),
          ),
        ),
    ]);
  }
}

class _MicBubble extends StatefulWidget {
  const _MicBubble();
  @override
  State<_MicBubble> createState() => _MicBubbleState();
}

class _MicBubbleState extends State<_MicBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) => Transform.scale(scale: 1 + .12 * math.sin(_c.value * math.pi), child: child),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF0B1F4D), border: Border.all(color: _gold, width: 2)),
          child: const Icon(LucideIcons.mic, size: 20, color: _gold),
        ),
      );
}

class _DashedCircle extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: .5);
    final r = size.width / 2 - 1;
    const n = 22;
    for (var i = 0; i < n; i++) {
      canvas.drawArc(Rect.fromCircle(center: size.center(Offset.zero), radius: r), i / n * 2 * math.pi, math.pi / n, false, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ThrowButton extends StatelessWidget {
  final String kind;
  final VoidCallback onTap;
  const _ThrowButton({required this.kind, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        label: kind == 'TOMATO' ? 'Throw a tomato' : 'Give a flower',
        button: true,
        child: Press(
          scale: .8,
          onTap: onTap,
          child: Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .9), boxShadow: const [BoxShadow(color: Color(0x4D000000), offset: Offset(0, 4))]),
            child: kind == 'TOMATO' ? const Tomato(size: 36) : const Marigold(size: 36),
          ),
        ),
      );
}

/// A tomato or marigold flying in an arc from one chair to another (or from the middle when the thrower watches).
class _FlightView extends StatefulWidget {
  final _Flight flight;
  final Offset from, to;
  final VoidCallback onDone;
  const _FlightView({super.key, required this.flight, required this.from, required this.to, required this.onDone});
  @override
  State<_FlightView> createState() => _FlightViewState();
}

class _FlightViewState extends State<_FlightView> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 750))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    })
    ..forward();
  late final Offset _a = widget.from, _b = widget.to;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = Curves.easeIn.transform(_c.value);
          final mid = Offset((_a.dx + _b.dx) / 2, math.min(_a.dy, _b.dy) - 120);
          // a quadratic curve that passes through the top of the arc
          final ctrl = mid * 2 - (_a + _b) / 2;
          final p = _a * ((1 - t) * (1 - t)) + ctrl * (2 * (1 - t) * t) + _b * (t * t);
          final scale = t < .5 ? .6 + .7 * (t / .5) : 1.3 - .3 * ((t - .5) / .5);
          return Positioned(left: p.dx - 20, top: p.dy - 20, child: Transform.rotate(angle: t * 3 * math.pi, child: Transform.scale(scale: scale, child: child)));
        },
        child: widget.flight.kind == 'TOMATO' ? const Tomato(size: 40) : const Marigold(size: 40),
      );
}

class _ChatLog extends StatefulWidget {
  final List<SpyLine> lines;
  final String myId;
  const _ChatLog({required this.lines, required this.myId});
  @override
  State<_ChatLog> createState() => _ChatLogState();
}

class _ChatLogState extends State<_ChatLog> {
  final _sc = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(false));
  }

  @override
  void didUpdateWidget(_ChatLog old) {
    super.didUpdateWidget(old);
    final changed = old.lines.length != widget.lines.length || (widget.lines.isNotEmpty && old.lines.isNotEmpty && old.lines.last.t != widget.lines.last.t);
    if (changed) WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(true));
  }

  void _toEnd(bool smooth) {
    if (!_sc.hasClients) return;
    final end = _sc.position.maxScrollExtent;
    if (smooth) {
      unawaited(_sc.animateTo(end, duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
    } else {
      _sc.jumpTo(end);
    }
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        constraints: const BoxConstraints(minHeight: 72),
        decoration: BoxDecoration(color: const Color(0xFF0A1D4A).withValues(alpha: .7), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withValues(alpha: .1))),
        child: ListView.builder(
          controller: _sc,
          padding: const EdgeInsets.all(12),
          itemCount: widget.lines.length,
          itemBuilder: (context, i) {
            final l = widget.lines[i];
            final base = spyBody(13.5, weight: FontWeight.w400, color: Colors.white, height: 1.35);
            Widget line;
            switch (l.k) {
              case 'bot':
                line = Text.rich(
                  TextSpan(children: [
                    const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsets.only(right: 4), child: JasoosChacha(pose: 'peek', size: 22))),
                    TextSpan(text: '${l.name ?? 'Jasoos Chacha'}: ', style: const TextStyle(fontWeight: FontWeight.w700, color: _gold)),
                    TextSpan(text: l.text),
                  ]),
                  style: base,
                );
              case 'system':
                line = Text('🔔 ${l.text}', style: base.copyWith(color: const Color(0xFF9FC4FF)));
              case 'throw':
                line = Text(l.text, style: base.copyWith(color: const Color(0xFFFFB3A8)));
              default:
                final mine = l.from == widget.myId;
                final seat = l.seat;
                final t = Text.rich(
                  TextSpan(children: [
                    if (seat != null && seat >= 0)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          margin: const EdgeInsets.only(right: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(color: kBlue, borderRadius: BorderRadius.circular(4)),
                          child: Text('${seat + 1}', style: spyBody(11, weight: FontWeight.w900, color: Colors.white)),
                        ),
                      ),
                    TextSpan(text: '${l.name ?? ''}: ', style: TextStyle(fontWeight: FontWeight.w600, color: mine ? const Color(0xFFFFE29A) : const Color(0xFFBCD6FF))),
                    TextSpan(text: l.text),
                  ]),
                  style: base,
                );
                line = mine
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: kBlue.withValues(alpha: .25), borderRadius: BorderRadius.circular(8)),
                          child: t,
                        ),
                      )
                    : t;
            }
            return Padding(padding: const EdgeInsets.only(bottom: 6), child: line);
          },
        ),
      );
}

/* ---------------- popups for each step ---------------- */

class _CategoryPop extends StatefulWidget {
  final SpyRoom room;
  final int secs;
  final ValueChanged<String> onPick;
  const _CategoryPop({required this.room, required this.secs, required this.onPick});
  @override
  State<_CategoryPop> createState() => _CategoryPopState();
}

class _CategoryPopState extends State<_CategoryPop> {
  String? _pick;
  bool _was = false;
  String? _lastVote;

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final open = room.phase == 'CATEGORY';
    // as the web: the pick follows my saved vote when the popup opens or the vote changes
    if (open && (!_was || room.me.catVote != _lastVote)) _pick = room.me.catVote;
    _lastVote = room.me.catVote;
    _was = open;
    final fixed = room.fixedCategory;
    final canVote = room.me.alive && room.me.seat >= 0 && fixed == null;
    final cats = [...room.categories, const SpyCategory('RANDOM', 'Random', '🎲')];
    final voted = room.me.catVote != null && _pick == room.me.catVote;
    return PopCard(
      open: open,
      wide: true,
      child: fixed != null
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Categories of this round', style: spyBody(16, color: kSoft)),
                const SizedBox(height: 12),
                FractionallySizedBox(
                  widthFactor: .8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(color: const Color(0xFFE6F1FF), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFF9CC8FF), width: 2)),
                    child: Text(
                      fixed == 'RANDOM' ? 'Random' : (cats.where((c) => c.key == fixed).map((c) => c.name).firstOrNull ?? 'Random'),
                      textAlign: TextAlign.center,
                      style: spyFont(24, weight: FontWeight.w900, color: const Color(0xFF1D4AA8)),
                    ),
                  ),
                ),
              ]),
            )
          : Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(child: Text('Select a category', style: spyFont(18, color: kInk))),
                Text('${widget.secs}s', style: spyBody(16, weight: FontWeight.w800, color: const Color(0xFFFF7A12))),
              ]),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .46),
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 8,
                  childAspectRatio: 3.2,
                  padding: const EdgeInsets.only(top: 8),
                  children: [
                    for (final c in cats)
                      GestureDetector(
                        onTap: canVote ? () => setState(() => _pick = c.key) : null,
                        child: Stack(clipBehavior: Clip.none, children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(color: _pick == c.key ? kBlue : const Color(0xFFF1F4F9), borderRadius: BorderRadius.circular(99)),
                            child: Text('${c.icon} ${c.name}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(13.5, color: _pick == c.key ? Colors.white : const Color(0xFF3A4660))),
                          ),
                          Positioned(
                            top: -8,
                            right: 4,
                            child: Row(children: [
                              for (final v in room.seats.where((s) => s.catVote == c.key).take(4))
                                Align(
                                  widthFactor: .6,
                                  child: Container(
                                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                                    child: SpyFace(name: v.name, avatarUrl: v.avatarUrl, size: 20),
                                  ),
                                ),
                            ]),
                          ),
                        ]),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (canVote)
                FractionallySizedBox(
                  widthFactor: .6,
                  child: Press(
                    onTap: _pick == null || voted ? null : () => widget.onPick(_pick!),
                    child: Container(
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _pick == null || voted ? const Color(0xFFC5CBD6) : kBlue, borderRadius: BorderRadius.circular(99)),
                      child: Text(voted ? 'Voted ✓' : 'Confirm', style: spyBody(17, weight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
                )
              else
                Text('Players are choosing...', textAlign: TextAlign.center, style: spyBody(13, weight: FontWeight.w400, color: const Color(0xFF6A7690))),
            ]),
    );
  }
}

class _RevealPop extends StatefulWidget {
  final SpyRoom room;
  const _RevealPop({required this.room});
  @override
  State<_RevealPop> createState() => _RevealPopState();
}

class _RevealPopState extends State<_RevealPop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  Timer? _t;
  bool _open = false;

  void _sync() {
    final r = widget.room;
    final open = r.phase == 'REVEAL' && r.me.seat >= 0 && r.me.alive;
    if (open == _open) return;
    _open = open;
    _t?.cancel();
    _c.value = 0;
    if (open) {
      _t = Timer(const Duration(milliseconds: 650), () {
        if (mounted) unawaited(_c.animateTo(1, curve: Curves.elasticOut));
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_RevealPop old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.room;
    return PopCard(
      open: _open,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(r.category != null ? 'Category: ${r.category}' : 'Your word', textAlign: TextAlign.center, style: spyBody(16, color: kSoft)),
        const SizedBox(height: 12),
        FractionallySizedBox(
          widthFactor: .86,
          child: SizedBox(
            height: 120,
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final a = _c.value * math.pi;
                final back = a > math.pi / 2;
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 1 / 700)
                    ..rotateY(a),
                  child: back ? Transform(alignment: Alignment.center, transform: Matrix4.rotationY(math.pi), child: _wordFace(r)) : _envelope(),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(r.noWord ? "Guess the villagers' word from their clues." : 'Keep it secret! Describe it without saying it.',
            textAlign: TextAlign.center, style: spyBody(12.5, weight: FontWeight.w400, color: const Color(0xFF6A7690))),
      ]),
    );
  }

  Widget _envelope() => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE9C98A), Color(0xFFC99A4E)]),
          border: Border.all(color: const Color(0xFF8A5A2B), width: 2),
        ),
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(child: CustomPaint(painter: _Flap())),
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFC9271C), border: Border.all(color: const Color(0xFF7A120B), width: 2)),
            child: Text('?', style: spyBody(18, weight: FontWeight.w900, color: const Color(0xFFFFD9A8))),
          ),
        ]),
      );

  Widget _wordFace(SpyRoom r) => Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(color: const Color(0xFFE6F1FF), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF9CC8FF), width: 2)),
        child: r.noWord
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('You are the SPY!', textAlign: TextAlign.center, style: spyFont(24, weight: FontWeight.w900, color: const Color(0xFFC9271C))),
                  Text('You have no word. Listen carefully and blend in.', textAlign: TextAlign.center, style: spyBody(13, color: kSoft)),
                ]),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(r.myWord ?? '', style: spyFont(34, weight: FontWeight.w900, color: const Color(0xFF1D4AA8)))),
              ),
      );
}

class _Flap extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndCorners(Rect.fromLTWH(0, 0, size.width, size.height / 2), topLeft: const Radius.circular(14), topRight: const Radius.circular(14));
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawPath(Path()..addPolygon([Offset.zero, Offset(size.width, 0), Offset(size.width / 2, size.height / 2)], true), Paint()..color = const Color(0xFFD9B06A));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _OutPop extends StatelessWidget {
  final SpyRoom room;
  const _OutPop({required this.room});
  @override
  Widget build(BuildContext context) {
    final open = room.phase == 'OUT';
    final o = room.outSeat;
    final s = o != null && o >= 0 && o < room.seats.length ? room.seats[o] : null;
    final spy = s?.role == 'SPY';
    return PopCard(
      open: open,
      peek: false,
      child: s != null
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Voted out with ${s.votes} votes', textAlign: TextAlign.center, style: spyBody(15, color: kSoft)),
              const SizedBox(height: 12),
              SizedBox(
                width: 150,
                height: 104,
                child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                  Container(
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFFCFE3FF), width: 4)),
                    child: SpyFace(name: s.name, avatarUrl: s.avatarUrl, size: 96),
                  ),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1100),
                    builder: (context, v, child) {
                      final t = ((v - .45) / .55).clamp(0.0, 1.0);
                      final e = Curves.elasticOut.transform(t);
                      return Opacity(opacity: t, child: Transform.rotate(angle: (-30 + 16 * e) * math.pi / 180, child: Transform.scale(scale: 3 - 2 * e, child: child)));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .85),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: spy ? const Color(0xFFE0261A) : _green, width: 4),
                      ),
                      child: Text(spy ? 'CAUGHT!' : 'VILLAGER',
                          style: spyBody(22, weight: FontWeight.w900, color: spy ? const Color(0xFFE0261A) : const Color(0xFF1C9A4F)).copyWith(letterSpacing: 1.5)),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              Text('No.${s.index + 1} ${s.name ?? ''}', textAlign: TextAlign.center, style: spyFont(20, color: kInk)),
              const SizedBox(height: 4),
              Text(spy ? 'was a SPY! 🕵️' : 'was an innocent villager 😢', style: spyBody(14, weight: FontWeight.w700, color: spy ? const Color(0xFFC9271C) : const Color(0xFF16713B))),
            ])
          : Column(mainAxisSize: MainAxisSize.min, children: [
              const JasoosChacha(pose: 'question', size: 100),
              const SizedBox(height: 8),
              Text('Nobody is out!', style: spyFont(20, color: kInk)),
              Text('The votes were tied. Next round!', style: spyBody(13.5, weight: FontWeight.w400, color: kSoft)),
            ]),
    );
  }
}

class _GuessPop extends StatefulWidget {
  final SpyRoom room;
  final int secs;
  final Future<bool> Function(String) onGuess;
  const _GuessPop({required this.room, required this.secs, required this.onGuess});
  @override
  State<_GuessPop> createState() => _GuessPopState();
}

class _GuessPopState extends State<_GuessPop> {
  final _word = TextEditingController();
  bool _busy = false;
  bool _was = false;

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final w = _word.text.trim();
    if (w.isEmpty || _busy) return;
    setState(() => _busy = true);
    await widget.onGuess(w);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.room;
    final open = r.phase == 'GUESS';
    if (open && !_was) _word.clear();
    _was = open;
    final g = r.guessBy;
    final s = g != null && g >= 0 && g < r.seats.length ? r.seats[g] : null;
    final can = !_busy && _word.text.trim().isNotEmpty;
    return PopCard(
      open: open,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text("Spy's last chance", style: spyFont(18, color: kInk))),
          Text('${widget.secs}s', style: spyBody(16, weight: FontWeight.w800, color: const Color(0xFFFF7A12))),
        ]),
        if (r.me.canGuess) ...[
          const SizedBox(height: 4),
          Text("Guess the villagers' word. Right = you win!", style: spyBody(13.5, weight: FontWeight.w400, color: kSoft)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _word,
                autofocus: true,
                maxLength: 40,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _go(),
                style: spyBody(17, weight: FontWeight.w700),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'Type the word',
                  filled: true,
                  fillColor: const Color(0xFFF1F4F9),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: kBlue, width: 2)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Opacity(
              opacity: can ? 1 : .5,
              child: Press(
                onTap: can ? _go : null,
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: const Color(0xFFFF8A12), borderRadius: BorderRadius.circular(12)),
                  child: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                      : Text('Guess', style: spyBody(15, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ),
          ]),
        ] else ...[
          const SizedBox(height: 12),
          Row(children: [
            if (s != null) ...[SpyFace(name: s.name, avatarUrl: s.avatarUrl, size: 52), const SizedBox(width: 12)],
            Expanded(child: Text('${s != null ? '${s.name} is guessing your word...' : 'The spy is guessing...'} 🤞', style: spyBody(14, color: kSoft))),
          ]),
        ],
      ]),
    );
  }
}

class _ResultPop extends StatelessWidget {
  final SpyRoom room;
  final Map<String, int> likes;
  final VoidCallback onClose;
  final ValueChanged<bool> onRate;
  final ValueChanged<String> onLike, onFollow;
  const _ResultPop({required this.room, required this.likes, required this.onClose, required this.onRate, required this.onLike, required this.onFollow});

  @override
  Widget build(BuildContext context) {
    final res = room.result!;
    final spiesWon = res.winner == 'SPIES';
    final players = room.seats.where((s) => s.filled).toList();
    final spies = players.where((s) => s.role == 'SPY').toList();
    final villagers = players.where((s) => s.role != 'SPY').toList();
    final groups = spiesWon ? [('Spy', spies, const Color(0xFFE0261A)), ('Villager', villagers, kBlue)] : [('Villager', villagers, kBlue), ('Spy', spies, const Color(0xFFE0261A))];
    return ColoredBox(
      color: const Color(0x8C04102E),
      child: Stack(children: [
        const Positioned.fill(child: _Confetti()),
        Center(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: .5, end: 1),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutBack,
              builder: (context, v, child) => Transform.translate(offset: Offset(0, 120 * (1 - v)), child: Transform.scale(scale: v, child: child)),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 360, maxHeight: MediaQuery.sizeOf(context).height * .78 + 40),
                child: Stack(clipBehavior: Clip.none, children: [
                  Container(
                    margin: const EdgeInsets.only(top: 36),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 30)]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 40, 16, 12),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          IntrinsicHeight(
                            child: Row(children: [
                              Expanded(
                                child: Column(children: [
                                  Text('Villager Word', style: spyBody(13, weight: FontWeight.w700, color: const Color(0xFFE0261A))),
                                  Text(res.villagerWord, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyFont(20, weight: FontWeight.w900, color: kInk)),
                                ]),
                              ),
                              const VerticalDivider(width: 1, color: kLine),
                              Expanded(
                                child: Column(children: [
                                  Text('Spy Word', style: spyBody(13, weight: FontWeight.w700, color: kBlue)),
                                  Text(res.spyWord ?? '--', maxLines: 1, overflow: TextOverflow.ellipsis, style: spyFont(20, weight: FontWeight.w900, color: kInk)),
                                ]),
                              ),
                            ]),
                          ),
                          if (res.guess != null)
                            Container(
                              margin: const EdgeInsets.only(top: 8),
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: res.guessRight == true ? const Color(0xFFE3F8EA) : const Color(0xFFFFE7E5)),
                              child: Text('Spy guessed "${res.guess}" ${res.guessRight == true ? '✓ correct!' : '✗ wrong'}',
                                  textAlign: TextAlign.center,
                                  style: spyBody(13, weight: FontWeight.w700, color: res.guessRight == true ? const Color(0xFF16713B) : const Color(0xFFB3261E))),
                            ),
                          for (final (title, list, tone) in groups)
                            Container(
                              margin: const EdgeInsets.only(top: 12),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(color: const Color(0xFFF4F6FA), borderRadius: BorderRadius.circular(16)),
                              child: Column(children: [
                                Text(title, style: spyFont(18, weight: FontWeight.w900, color: tone)),
                                const SizedBox(height: 8),
                                LayoutBuilder(
                                  builder: (context, c) => Wrap(runSpacing: 12, children: [
                                    for (final s in list) SizedBox(width: c.maxWidth / 3, child: _player(s, res)),
                                  ]),
                                ),
                              ]),
                            ),
                          if (room.me.seat >= 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: room.me.rated
                                  ? Text('Thanks for rating these words!', style: spyBody(14, color: kMuted))
                                  : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                      _rate(LucideIcons.thumbsUp, 'Nice One', const Color(0xFFE3F8EA), const Color(0xFF16713B), () => onRate(true)),
                                      const SizedBox(width: 16),
                                      _rate(LucideIcons.thumbsDown, 'Bad One', const Color(0xFFFFE7E5), const Color(0xFFB3261E), () => onRate(false)),
                                    ]),
                            ),
                        ]),
                      ),
                    ),
                  ),
                  // ribbon with a crown
                  Positioned(
                    top: -30,
                    left: -14,
                    right: -14,
                    child: Column(children: [
                      const Icon(LucideIcons.crown, size: 36, color: _gold),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF6B5E), Color(0xFFD02B1E)]),
                          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 10, offset: Offset(0, 4))],
                        ),
                        child: Text(spiesWon ? 'Spies Won' : 'Villagers Won',
                            textAlign: TextAlign.center, style: spyFont(22, weight: FontWeight.w900, shadows: const [Shadow(color: Color(0x4D000000), offset: Offset(0, 2))])),
                      ),
                    ]),
                  ),
                  Positioned(
                    right: -4,
                    top: -76,
                    child: Semantics(
                      label: 'Close',
                      button: true,
                      child: Press(
                        onTap: onClose,
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .4), border: Border.all(color: Colors.white.withValues(alpha: .7), width: 2)),
                          child: const Icon(LucideIcons.x, size: 20, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _player(SpySeat s, SpyResult res) {
    final n = s.likes + (likes[s.id] ?? 0);
    return Column(children: [
      SizedBox(
        width: 54,
        height: 54,
        child: Stack(clipBehavior: Clip.none, children: [
          SpyFace(name: s.name, avatarUrl: s.avatarUrl, size: 54),
          Positioned(
            left: -4,
            bottom: -4,
            child: Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: kBlue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
              child: Text('${s.index + 1}', style: spyBody(10, weight: FontWeight.w900, color: Colors.white)),
            ),
          ),
          if (s.id != room.me.id)
            Positioned(
              right: -4,
              bottom: -4,
              child: GestureDetector(
                onTap: () => onFollow(s.id!),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(color: _red, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                  child: const Icon(LucideIcons.userPlus, size: 14, color: Colors.white),
                ),
              ),
            ),
          if (s.alive == false && !s.quit)
            Center(
              child: Transform.rotate(
                angle: -12 * math.pi / 180,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .85), borderRadius: BorderRadius.circular(4), border: Border.all(color: const Color(0xFFE0261A), width: 2)),
                  child: Text('OUT', style: spyBody(10, weight: FontWeight.w900, color: const Color(0xFFE0261A))),
                ),
              ),
            ),
          if (s.quit)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(4)),
                child: Text('Quit', style: spyBody(10, weight: FontWeight.w900, color: Colors.white)),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 4),
      Text(s.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(12.5)),
      if (s.id != room.me.id)
        GestureDetector(
          onTap: () => onLike(s.id!),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(LucideIcons.thumbsUp, size: 16, color: kMuted),
            const SizedBox(width: 4),
            Text(n > 0 ? '$n' : '', style: spyBody(12, weight: FontWeight.w400, color: kMuted)),
          ]),
        )
      else
        Text('+${res.exp} EXP', style: spyBody(11, weight: FontWeight.w700, color: const Color(0xFFC98A00))),
    ]);
  }

  Widget _rate(IconData icon, String text, Color bg, Color fg, VoidCallback onTap) => Press(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 16, color: fg), const SizedBox(width: 6), Text(text, style: spyBody(14, color: fg))]),
        ),
      );
}

class _Confetti extends StatefulWidget {
  const _Confetti();
  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4700))..forward();
  static const _colors = [Color(0xFFFFD34D), Color(0xFFFF6B5E), Color(0xFF4AA3FF), Color(0xFF5BE08A), Color(0xFFFF9A1F)];
  final _rnd = math.Random();
  late final _bits = List.generate(26, (i) => (x: _rnd.nextDouble(), d: 1.8 + _rnd.nextDouble() * 1.6, r: _rnd.nextDouble() * 360, delay: i * .05, c: _colors[i % 5]));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(animation: _c, builder: (context, _) => CustomPaint(painter: _ConfettiPainter(_bits, _c.value * 4.7))),
      );
}

class _ConfettiPainter extends CustomPainter {
  final List<({double x, double d, double r, double delay, Color c})> bits;
  final double t;
  _ConfettiPainter(this.bits, this.t);
  @override
  void paint(Canvas canvas, Size size) {
    for (final b in bits) {
      final p = ((t - b.delay) / b.d).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final y = -20 + (size.height * 1.05 + 20) * Curves.easeIn.transform(p);
      canvas.save();
      canvas.translate(b.x * size.width, y);
      canvas.rotate((b.r + 360 * p) * math.pi / 180);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -6, 8, 12), const Radius.circular(2)), Paint()..color = b.c);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}

/* ---------------- emotes and people ---------------- */

class _EmoteSheet extends StatelessWidget {
  final bool seated;
  const _EmoteSheet({required this.seated});

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(t.toUpperCase(), style: spyBody(11, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .5)).copyWith(letterSpacing: 1.5)),
      );

  @override
  Widget build(BuildContext context) {
    Widget tap(String id, Widget child) => Opacity(opacity: seated ? 1 : .4, child: Press(scale: .8, onTap: seated ? () => Navigator.pop(context, id) : null, child: child));
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 40, height: 4, margin: const EdgeInsets.only(top: 10), decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)))),
          Padding(padding: const EdgeInsets.only(top: 14), child: Text('Emoji', style: spyFont(18))),
          if (!seated)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
              child: Text('Take a chair to show emotes above your picture.', style: spyBody(12.5, weight: FontWeight.w400, color: Colors.white)),
            ),
          _label('Emotes'),
          GridView.count(
            crossAxisCount: 8,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (final e in animatedEmotes)
                tap(
                  e,
                  Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(12)),
                    child: Text(e, style: const TextStyle(fontSize: 22)),
                  ),
                ),
            ],
          ),
          _label('Panda stickers'),
          GridView.count(
            crossAxisCount: 5,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .8,
            children: [
              for (final (id, label) in stickerEmotes)
                tap(
                  id,
                  Column(children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(16)),
                        child: Image.asset('assets/art/emotes/$id.webp', fit: BoxFit.contain, cacheWidth: 160),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(9.5, color: Colors.white.withValues(alpha: .7))),
                  ]),
                ),
            ],
          ),
          _label('Games'),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .95,
            children: [
              for (final (id, label, icon) in gameEmotes)
                tap(
                  id,
                  Container(
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(16)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(icon, style: const TextStyle(fontSize: 24)),
                      const SizedBox(height: 4),
                      Text(label, textAlign: TextAlign.center, maxLines: 2, style: spyBody(10.5, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .8), height: 1.1)),
                    ]),
                  ),
                ),
            ],
          ),
        ]),
      ),
    );
  }
}

class _PeoplePage extends StatefulWidget {
  final SpyRoom Function() room;
  final Listenable changes;
  final Future<bool> Function(String uid) onKick;
  const _PeoplePage({required this.room, required this.changes, required this.onKick});
  @override
  State<_PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<_PeoplePage> {
  List<SpyPerson> _people = const [];
  int _version = -1;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final r = widget.room();
    if (r.version != _version) {
      _version = r.version;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    try {
      final p = await SpyApi.people(widget.room().id);
      if (mounted) setState(() => _people = p);
    } catch (_) {}
  }

  int _seatOf(String uid) => widget.room().seats.indexWhere((s) => s.filled && s.id == uid);

  Widget _tag(String t, Color bg, Color fg) => Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
        child: Text(t, style: spyBody(12, weight: FontWeight.w700, color: fg)),
      );

  @override
  Widget build(BuildContext context) {
    final r = widget.room();
    return SpyPage(
      title: 'In this room (${_people.isEmpty ? r.people : _people.length})',
      child: ListView(children: [
        Container(
          color: Colors.white,
          child: Column(children: [
            for (var i = 0; i < _people.length; i++) ...[
              if (i > 0) const Divider(height: 1, thickness: 1, color: kLine),
              _row(r, _people[i]),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _row(SpyRoom r, SpyPerson p) {
    final seat = p.seat >= 0 ? p.seat : _seatOf(p.id);
    final canKick = r.me.manage && p.id != r.me.id && !p.owner && (r.me.owner || !p.admin) && (r.phase == 'LOBBY' || p.seat < 0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(children: [
        SpyFace(name: p.name, avatarUrl: p.avatarUrl, size: 46),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(15, weight: FontWeight.w700)),
            Row(children: [
              if (p.owner) _tag('Owner', const Color(0xFFFFF1E0), const Color(0xFFC25A06)),
              if (p.admin) _tag('Admin', const Color(0xFFE6F1FF), const Color(0xFF1D4AA8)),
              if (p.guest) _tag('Guest', const Color(0xFFE3F8EA), const Color(0xFF16713B)),
              Text(seat >= 0 ? 'Seat ${seat + 1}' : 'Visitor', style: spyBody(12, weight: FontWeight.w400, color: kMuted)),
            ]),
          ]),
        ),
        if (canKick)
          Press(
            onTap: () async {
              await widget.onKick(p.id);
              await _load();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: const Color(0xFFFFE7E5), borderRadius: BorderRadius.circular(99)),
              child: Text('Remove', style: spyBody(12.5, weight: FontWeight.w700, color: const Color(0xFFB3261E))),
            ),
          ),
      ]),
    );
  }
}
