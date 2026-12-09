/// Gaon ka Gaddaar, native (the web's components/games/gaddar/GaddarScreen.tsx, line for line in behaviour):
/// the entrance (open a game, join with a code, open games), the lobby (map, rules, look, chat), the village
/// (sideways), sabotage and vents, the little kaam games, Sarpanch ki baithak (turns to speak, then the vote) and the
/// result. With a voice room's id the game is played in that room; with a table id it is a game of its own.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/games/gaddar/gaddar_api.dart';
import 'package:panchayat/features/games/gaddar/gaddar_extras.dart';
import 'package:panchayat/features/games/gaddar/gaddar_field.dart';
import 'package:panchayat/features/games/gaddar/gaddar_sound.dart';
import 'package:panchayat/features/games/gaddar/gaddar_tasks.dart';
import 'package:panchayat/features/games/gaddar/gaddar_ui.dart';
import 'package:panchayat/features/games/gaddar/gaddar_voice.dart';
import 'package:panchayat/features/games/gaddar/looks.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/shared/invites/invites.dart' show openChatInviteSheet;

const _minLoadingMs = 2200;
const _hints = [
  'Gaddaar ko pehchano, par bina saboot ke vote mat do.',
  'Kaam ke circle me khade hokar Kaam button daba ke rakho.',
  'Gaddaar surang (vent) me chhup sakta hai. Jaali ke paas dhyan rakho.',
  'Andhera ho to bijli ke box par jao. Kuan sukha me do pump ek saath.',
  'Baithak me har ek ko 30 second milte hain bolne ke liye, mic ke saath. Baaki sab sunte hain.',
];
const _mapIcon = {'random': '🎲', 'gaon': '🌾', 'mela': '🎡', 'haveli': '🏰'};

String _err(Object e, [String f = "That didn't work."]) => e is ApiError && e.message.isNotEmpty ? e.message : f;
int _ms() => DateTime.now().millisecondsSinceEpoch;

/// With a voice room's id the game is played in that room; with a table id it is a game of its own (no room);
/// with neither it is the entrance: open a game, find an open one, or join with a code.
class GaddarScreen extends StatelessWidget {
  final String? roomId, table;
  const GaddarScreen({super.key, this.roomId, this.table});

  @override
  Widget build(BuildContext context) => DarkZone(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final key = roomId ?? (table != null ? tableKey(table!) : null);
    return Scaffold(
      backgroundColor: const Color(0xFF141018),
      resizeToAvoidBottomInset: true,
      body: key == null ? const _Home() : _Game(roomKey: key),
    );
  }
}

/* ---------------- header ---------------- */

class _Header extends StatelessWidget {
  final String title;
  final VoidCallback onBack;
  final Widget? right;
  const _Header({required this.title, required this.onBack, this.right});
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(12, MediaQuery.paddingOf(context).top + 8, 12, 8),
        child: Row(children: [
          RoundBtn(LucideIcons.chevronLeft, onBack, label: 'Back'),
          const SizedBox(width: 8),
          Text(title, style: display(18, weight: FontWeight.w800, color: P.cream)),
          const Spacer(),
          ?right,
        ]),
      );
}

class _GuideBtn extends StatelessWidget {
  final VoidCallback onTap;
  const _GuideBtn(this.onTap);
  @override
  Widget build(BuildContext context) => Squish(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: kGold),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(LucideIcons.bookOpen, size: 16, color: Color(0xFF14100C)),
            if (MediaQuery.sizeOf(context).width > 360) ...[
              const SizedBox(width: 6),
              Text('Kaise khelte hain', style: body(12.5, weight: FontWeight.w800, color: const Color(0xFF14100C))),
            ],
          ]),
        ),
      );
}

/// Shows the guide over everything (its own route, so Back closes it).
Future<void> _openGuide(BuildContext context) => Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: true,
        pageBuilder: (ctx, _, _) => GaddarGuide(onClose: () => Navigator.of(ctx).maybePop()),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    );

/* ---------------- the entrance ---------------- */

class _Home extends StatefulWidget {
  const _Home();
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> with SingleTickerProviderStateMixin {
  final _code = TextEditingController();
  String? _busy;
  List<GaddarOpenTable>? _open;
  Timer? _timer;
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();

  @override
  void initState() {
    super.initState();
    GaddarSound.load();
    _code.addListener(() => setState(() {}));
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _float.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final l = await GaddarTables.list();
      if (mounted) setState(() => _open = l);
    } catch (_) {
      if (mounted) setState(() => _open = const []);
    }
  }

  Future<void> _run(String what, Future<GaddarBundle> Function() f) async {
    if (_busy != null) return;
    setState(() => _busy = what);
    try {
      final b = await f();
      final id = b.state.table?.id;
      if (id != null && mounted) {
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => GaddarScreen(table: id)));
      }
    } catch (e) {
      if (mounted) showToast(context, _err(e));
      _refresh();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Widget _hero() => AnimatedBuilder(
        animation: _float,
        builder: (_, _) {
          final s = _float.value * 12;
          return Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7C4DFF), Color(0xFFC2417A), Color(0xFFFF8A3D)]),
              border: Border.all(color: Colors.white.withValues(alpha: .3)),
              boxShadow: const [BoxShadow(color: Color(0xB37C4DFF), blurRadius: 40, offset: Offset(0, 18), spreadRadius: -14)],
            ),
            child: Stack(clipBehavior: Clip.none, children: [
              for (final (k, e) in const ['✨', '⭐', '✨'].indexed)
                Positioned.fill(
                  child: Align(
                    alignment: Alignment(-1 + 2 * (.14 + k * .36), k == 1 ? -.76 : .16),
                    child: Builder(builder: (_) {
                      final d = 2.4 + k * .5;
                      final w = math.sin((s % d) / d * 2 * math.pi);
                      return Transform.translate(offset: Offset(0, -4 - 4 * w), child: Opacity(opacity: .75 + .25 * w, child: Text(e, style: const TextStyle(fontSize: 16))));
                    }),
                  ),
                ),
              Column(children: [
                Transform.translate(
                  offset: Offset(0, -3.5 + -3.5 * math.sin((s % 3.2) / 3.2 * 2 * math.pi)),
                  child: Transform.rotate(
                    angle: 3 * math.pi / 180 * math.sin((s % 3.2) / 3.2 * 2 * math.pi - math.pi / 2),
                    child: Container(
                      width: 80,
                      height: 80,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        color: Colors.white.withValues(alpha: .2),
                        border: Border.all(color: Colors.white.withValues(alpha: .4)),
                        boxShadow: const [BoxShadow(color: Color(0x40000000), offset: Offset(0, 12), spreadRadius: -4)],
                      ),
                      child: const Text('🛖', style: TextStyle(fontSize: 46)),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('GAON KA GADDAAR',
                    textAlign: TextAlign.center,
                    style: display((MediaQuery.sizeOf(context).width * .07).clamp(22, 30), weight: FontWeight.w900, color: Colors.white, height: 1, letterSpacing: -.5)
                        .copyWith(shadows: const [Shadow(color: Color(0x8C50145A), offset: Offset(0, 3))])),
                const SizedBox(height: 8),
                Text('Gaon me ek gaddaar chhupa hai. Kaam poora karo, gaddaar ko pehchano, aur Sarpanch ki baithak me use bahar nikalo.',
                    textAlign: TextAlign.center, style: body((MediaQuery.sizeOf(context).width * .036).clamp(12.5, 14), weight: FontWeight.w700, color: Colors.white.withValues(alpha: .95), height: 1.35)),
                const SizedBox(height: 12),
                Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                  for (final t in const ['Bina voice room', 'Baithak me voice', '4 se 10 players'])
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .25), border: Border.all(color: Colors.white.withValues(alpha: .25))),
                      child: Text(t, style: body(11, weight: FontWeight.w800, color: Colors.white)),
                    ),
                ]),
              ]),
            ]),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final busy = _busy != null;
    return DecoratedBox(
      decoration: kBg,
      child: ListView(padding: EdgeInsets.only(bottom: 40 + MediaQuery.paddingOf(context).bottom), children: [
        _Header(title: 'Gaon ka Gaddaar', onBack: () => Navigator.of(context).maybePop(), right: _GuideBtn(() => _openGuide(context))),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOut,
          builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: child)),
          child: _hero(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Opacity(
              opacity: busy ? .6 : 1,
              child: Squish(
                onTap: busy ? null : () => _run('create', GaddarTables.create),
                scale: .97,
                child: AnimatedBuilder(
                  animation: _float,
                  builder: (_, child) => Opacity(opacity: .85 + .15 * math.cos((_float.value * 12 % 2.6) / 2.6 * 2 * math.pi), child: child),
                  child: Container(
                    height: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: const LinearGradient(colors: [Color(0xFFFF3D8B), Color(0xFFFFB347)]),
                      boxShadow: const [BoxShadow(color: Color(0xFFA3204F), offset: Offset(0, 6)), BoxShadow(color: Color(0xB3FF3D8B), blurRadius: 28, offset: Offset(0, 14), spreadRadius: -8)],
                    ),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      _busy == 'create' ? const Spinner(size: 20, color: Colors.white) : const Icon(LucideIcons.plus, size: 20, color: Colors.white),
                      const SizedBox(width: 8),
                      Text('NAYA GAME KHOLO', style: body(17, weight: FontWeight.w900, color: Colors.white, letterSpacing: .6)),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text('Aapko ek code milega. Dost us code se judenge, ya game ko sabke liye khula rakho.', textAlign: TextAlign.center, style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7))),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: P.surface.withValues(alpha: .8), border: Border.all(color: P.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(LucideIcons.hash, size: 16, color: kGold),
                  const SizedBox(width: 6),
                  Text('Code se judo', style: body(14, weight: FontWeight.w800, color: P.cream)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Colors.black.withValues(alpha: .3), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                      child: TextField(
                        controller: _code,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          TextInputFormatter.withFunction((o, n) {
                            final t = n.text.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
                            final v = t.length > 6 ? t.substring(0, 6) : t;
                            return TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
                          }),
                        ],
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 18, letterSpacing: 5.4, color: Color(0xFFF7EBDD)),
                        cursorColor: kGold,
                        decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: 'jaise K7Q2MX', hintStyle: body(16, color: P.muted.withValues(alpha: .6))),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Opacity(
                    opacity: busy || _code.text.length < 4 ? .5 : 1,
                    child: GestureDetector(
                      onTap: busy || _code.text.length < 4 ? null : () => _run('join', () => GaddarTables.join(_code.text)),
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0xFF7B5CFF)),
                        child: _busy == 'join' ? const Spinner(size: 16, color: Colors.white) : Text('Judo', style: body(14, weight: FontWeight.w800, color: Colors.white)),
                      ),
                    ),
                  ),
                ]),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Icon(LucideIcons.users, size: 18, color: P.cream),
              const SizedBox(width: 8),
              Text('Khule games', style: display(18, weight: FontWeight.w900, color: P.cream)),
            ]),
            const SizedBox(height: 8),
            if (_open == null) _emptyLine('Dhoondh rahe hain…'),
            if (_open?.isEmpty == true) _emptyLine('Abhi koi khula game nahi hai. Pehle aap kholo!'),
            for (final t in _open ?? const <GaddarOpenTable>[])
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .25), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                child: Row(children: [
                  Container(width: 40, height: 40, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: kGold.withValues(alpha: .15)), child: const Text('🛖', style: TextStyle(fontSize: 20))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${t.host} ka game', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w800, color: P.cream)),
                      Text('${t.players}/${t.max} players · ${t.map == 'random' ? 'Random map' : t.map}', style: body(11.5, color: P.cream.withValues(alpha: .6))),
                    ]),
                  ),
                  Opacity(
                    opacity: busy ? .5 : 1,
                    child: GestureDetector(
                      onTap: busy ? null : () => _run(t.id, () => GaddarApi.join(tableKey(t.id))),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: kGold),
                        child: _busy == t.id ? const Spinner(size: 16, color: Color(0xFF14100C)) : Text('Judo', style: body(13, weight: FontWeight.w800, color: const Color(0xFF14100C))),
                      ),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _emptyLine(String s) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .2)),
        child: Text(s, textAlign: TextAlign.center, style: body(13, color: P.muted)),
      );
}

/* ---------------- the game ---------------- */

typedef _TaskOpen = ({int id, String kind, String name, int at});

class _Game extends StatefulWidget {
  final String roomKey;
  const _Game({required this.roomKey});
  @override
  State<_Game> createState() => _GameState();
}

class _GameState extends State<_Game> {
  String get roomId => widget.roomKey;
  late final String myId = SessionScope.read(context).profile?.id ?? '';

  GaddarMap? map;
  GaddarState? state;
  GaddarMe? me;
  List<GaddarChat> chat = [];
  bool busy = false;
  String error = '';
  Near near = const Near();
  int splashUntil = 0;
  bool layerReady = false, snapOk = false, photosOk = false;
  int loadStart = 0;
  _TaskOpen? taskGame;
  (String, double, double)? sb;
  final input = FieldInput();
  int offset = 0, meAt = 0;
  String lastPhase = '';
  int now = _ms();
  Look look = DEFAULT_LOOK;
  bool lookSent = false;
  String _photoKey = '';
  int _photoGen = 0;

  final TableVoice tableVoice = TableVoice();
  RoomSession? _room;

  final List<VoidCallback> _unsubs = [];
  Timer? _clock, _lobbyPoll, _snapPoll, _snapGrace;
  StompStatus _lastStatus = StompStatus.idle;
  bool _landscape = false;

  // sounds: what we last heard about
  String? _sndPhase;
  int _sndDone = -1;
  String _sndSab = '';
  bool _sndAlive = true, _sndVent = false;
  int _sndChat = 0, _sndPlayers = -1;

  @override
  void initState() {
    super.initState();
    GaddarSound.load();
    savedLook().then((l) {
      if (mounted) setState(() => look = l);
    });
    GaddarApi.get(roomId).then((b) {
      if (mounted) _apply(b);
    }).catchError((Object e) {
      if (mounted) setState(() => error = _err(e, "Couldn't open the game."));
    });
    _unsubs.add(Realtime.instance.subscribe(gaddarTopic(roomId), _onTopic));
    _unsubs.add(Realtime.instance.subscribe(gaddarMeQueue, _onMe));
    // Back after a dropped connection: take the whole game again (phase, votes, your role)
    _lastStatus = Realtime.instance.status.value;
    Realtime.instance.status.addListener(_onStatus);
    _clock = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      setState(() => now = _ms());
      _afterChange();
    });
    tableVoice.addListener(_onVoice);
    _room = RoomSession.current.value;
    _room?.addListener(_syncRoomMic);
    guideSeen().then((seen) {
      if (!seen && mounted) _showGuide();
    });
  }

  @override
  void dispose() {
    Realtime.instance.status.removeListener(_onStatus);
    for (final u in _unsubs) {
      u();
    }
    _clock?.cancel();
    _lobbyPoll?.cancel();
    _snapPoll?.cancel();
    _snapGrace?.cancel();
    tableVoice.removeListener(_onVoice);
    tableVoice.dispose();
    _room?.removeListener(_syncRoomMic);
    // The room mic goes back off when you leave the game during your turn
    final r = _room;
    if (r != null && !isTable(roomId) && _myTurnToSpeak && r.onSeat && r.micOn) r.toggleMic();
    if (_landscape) _portrait();
    GaddarSound.release();
    super.dispose();
  }

  void _showGuide() {
    _openGuide(context).then((_) => markGuideSeen());
  }

  void _onVoice() {
    if (mounted) setState(() {});
  }

  void _onStatus() {
    final s = Realtime.instance.status.value;
    if (s == StompStatus.connected && _lastStatus != StompStatus.connected && _lastStatus != StompStatus.idle && _lastStatus != StompStatus.connecting) {
      GaddarApi.get(roomId).then((b) {
        if (mounted) _apply(b);
      }).catchError((_) {});
    }
    _lastStatus = s;
  }

  void _apply(GaddarBundle b) {
    setState(() {
      // A new picture only for another map: the same map keeps its drawn village
      if (b.map != null && (map == null || map!.id != b.map!.id)) map = b.map;
      state = b.state;
      offset = (b.state.serverTime - _ms()).round();
      if (b.me != null) {
        meAt = _ms();
        me = b.me;
      }
      if (b.snap != null) input.snap = b.snap;
      if (b.chat.isNotEmpty) chat = b.chat;
    });
    _afterChange();
  }

  void _onTopic(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final k = raw['k'];
    if (k == 'state') {
      final s = GaddarState.read(raw);
      offset = (s.serverTime - _ms()).round();
      final cur = state;
      if (cur != null && s.version < cur.version) return;
      setState(() => state = s);
      _afterChange();
    } else if (k == 'snap') {
      final sn = GaddarSnap.read(raw);
      if (sn != null) input.snap = sn;
    } else if (k == 'chat') {
      final c = GaddarChat.read(raw);
      if (c != null) {
        setState(() => chat = [...(chat.length > 59 ? chat.sublist(chat.length - 59) : chat), c]);
        _afterChange();
      }
    }
  }

  void _onMe(dynamic raw) {
    if (!mounted || raw is! Map || raw['g'] != 'gaddar') return;
    if (raw['k'] == 'evt') {
      final x = raw['x'], y = raw['y'];
      final inV = raw['in'] == true;
      input.effects.add(FieldEffect(x is num ? x.toDouble() : 0, y is num ? y.toDouble() : 0, _ms(), inV));
      final name = raw['name'] is String ? raw['name'] as String : 'Koi';
      showToast(context, inV ? '👀 $name surang me ghusa!' : '👀 $name surang se nikla!');
      return;
    }
    setState(() {
      meAt = _ms();
      me = GaddarMe.read(raw);
    });
    _afterChange();
  }

  bool get _inGame => const ['PLAY', 'MEETING', 'ENDED'].contains(state?.phase);
  bool get _iAmIn => state?.players.any((p) => p.id == myId) ?? false;
  bool get _myTurnToSpeak {
    final s = state, m = s?.meeting;
    return s?.phase == 'MEETING' && m?.stage == 'TALK' && m?.result == null && m?.speaker == myId && (me?.alive ?? true);
  }

  /// Everything that follows from a change: polls, loading, the role card, voice, sounds, the look.
  void _afterChange() {
    final s = state;
    if (s == null) return;
    final inGame = _inGame;

    // In the lobby the phone asks for the game every few seconds: a table forgets a phone that has gone quiet
    final wantPoll = s.phase != 'PLAY' && s.phase != 'MEETING';
    if (wantPoll && _lobbyPoll == null) {
      _lobbyPoll = Timer.periodic(const Duration(seconds: 8), (_) {
        GaddarApi.get(roomId).then((b) {
          if (mounted) _apply(b);
        }).catchError((_) {});
      });
    } else if (!wantPoll) {
      _lobbyPoll?.cancel();
      _lobbyPoll = null;
    }

    // A game on another map: get its picture
    final mapId = s.mapId;
    if (mapId != null && map?.id != mapId && !_fetchingMap.contains(mapId)) {
      _fetchingMap.add(mapId);
      GaddarApi.map(roomId, mapId).then((m) {
        _fetchingMap.remove(mapId);
        if (mounted && m != null && state?.mapId == m.id) setState(() => map = m);
      }).catchError((_) {
        _fetchingMap.remove(mapId);
      });
    }

    // Loading: the map, the connection, the first position from the server and the village drawn, and a short moment
    if (inGame && loadStart == 0) loadStart = _ms();
    if (!inGame && (loadStart != 0 || layerReady || snapOk)) {
      loadStart = 0;
      layerReady = false;
      snapOk = false;
    }
    if (inGame && _snapPoll == null) {
      _snapPoll = Timer.periodic(const Duration(milliseconds: 150), (_) {
        if (!mounted) return;
        final n = input.snap;
        final nsb = n?.sb;
        if ((n != null && !snapOk) || nsb != sb) {
          setState(() {
            if (n != null) snapOk = true;
            sb = nsb;
          });
          _afterChange();
        }
      });
    } else if (!inGame && _snapPoll != null) {
      _snapPoll?.cancel();
      _snapPoll = null;
    }
    // Between rounds (a baithak or the end) there may be no snapshots: don't wait for one forever
    if (inGame && !snapOk && s.phase != 'PLAY') {
      _snapGrace ??= Timer(const Duration(milliseconds: 1500), () {
        _snapGrace = null;
        if (mounted && _inGame) setState(() => snapOk = true);
      });
    } else {
      _snapGrace?.cancel();
      _snapGrace = null;
    }
    // Everyone's picture is loaded before the round shows (at most 4 s)
    final pk = s.players.map((p) => p.avatarUrl ?? '').join('|');
    if (!inGame) {
      photosOk = false;
      _photoKey = '';
    } else if (pk != _photoKey) {
      _photoKey = pk;
      final gen = ++_photoGen;
      preloadPhotos(pk.split('|')).then((_) {
        if (mounted && gen == _photoGen) setState(() => photosOk = true);
      });
    }

    // The role card when a round begins
    if (s.phase != lastPhase) {
      if (s.phase == 'PLAY' && lastPhase != 'PLAY' && lastPhase != 'MEETING') {
        splashUntil = _ms() + _minLoadingMs + 3500;
        layerReady = false;
      }
      if (s.phase == 'MEETING') taskGame = null;
      lastPhase = s.phase;
    }

    // Sideways while the village is on screen, upright in the lobby
    if (inGame != _landscape) {
      _landscape = inGame;
      if (inGame) {
        SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        _portrait();
      }
    }

    // After joining, make the game match the look this phone remembers
    GaddarPlayer? mine;
    for (final p in s.players) {
      if (p.id == myId) mine = p;
    }
    if (mine != null && s.phase == 'LOBBY' && !lookSent) {
      lookSent = true;
      savedLook().then((l) {
        if (l.hat != mine!.hat || l.suit != mine.suit || l.acc != mine.acc) {
          GaddarApi.look(roomId, hat: l.hat, suit: l.suit, acc: l.acc).then((b) {
            if (mounted) _apply(b);
          }).catchError((_) {});
        }
      });
    }

    // Voice: a table has its own channel while the game runs; in a voice room your room mic opens on your turn
    tableVoice.update(isTable(roomId) && (s.phase == 'PLAY' || s.phase == 'MEETING') ? roomId : null, _myTurnToSpeak);
    _syncRoomMic();

    _sounds(s);
  }

  final Set<String> _fetchingMap = {};

  void _portrait() {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  bool _wasMyTurn = false;
  void _syncRoomMic() {
    final r = _room;
    if (r == null || isTable(roomId)) return;
    final turn = _myTurnToSpeak;
    if (turn) {
      if (!r.onSeat) {
        if (!_wasMyTurn) r.sitToTalk();
      } else if (!r.micOn && r.canPublish) {
        r.toggleMic();
      }
    } else if (_wasMyTurn && r.onSeat && r.micOn) {
      r.toggleMic();
    }
    _wasMyTurn = turn;
  }

  void _sounds(GaddarState s) {
    final was = _sndPhase;
    _sndPhase = s.phase;
    if (was != null && was != s.phase) {
      if (s.phase == 'PLAY' && was != 'MEETING') {
        sfx(Sfx.enter);
      } else if (s.phase == 'MEETING') {
        sfx(s.meeting?.why == 'emergency' ? Sfx.emergency : Sfx.report);
      } else if (s.phase == 'ENDED') {
        GaddarPlayer? mine;
        for (final p in s.players) {
          if (p.id == myId) mine = p;
        }
        final won = s.winner == 'GAONWALE' ? mine?.role == 'GAONWALA' : mine?.role == 'GADDAR';
        sfx(won ? Sfx.win : Sfx.lose);
      }
    }
    final done = me?.tasks.where((t) => t.p >= 1).length ?? 0;
    final total = me?.tasks.length ?? 0;
    if (_sndDone >= 0 && done > _sndDone) sfx(total > 0 && done >= total ? Sfx.taskAll : Sfx.task);
    _sndDone = done;
    final sabKey = sb?.$1 ?? '';
    if (sabKey.isNotEmpty && _sndSab.isEmpty) sfx(Sfx.alarm);
    if (sabKey.isEmpty && _sndSab.isNotEmpty) sfx(Sfx.fixed);
    _sndSab = sabKey;
    final alive = me?.alive != false;
    if (_sndAlive && !alive) sfx(Sfx.kill);
    _sndAlive = alive;
    final vent = me?.vent != null;
    if (_sndVent != vent) sfx(Sfx.vent);
    _sndVent = vent;
    if (_sndChat > 0 && chat.length > _sndChat && chat.last.from != myId) sfx(Sfx.chat);
    _sndChat = chat.length;
    final n = s.players.length;
    if (_sndPlayers >= 0 && n > _sndPlayers && s.phase == 'LOBBY') sfx(Sfx.join);
    _sndPlayers = n;
  }

  Future<void> _run(Future<GaddarBundle> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      _apply(await f());
    } catch (e) {
      if (mounted) showToast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _publish(String dest, Object body) {
    try {
      Realtime.instance.publish(dest, body);
    } catch (e) {
      if (mounted) showToast(context, e is StateError ? e.message : "That didn't work.");
    }
  }

  void act(String a) => _publish(gaddarActDest(roomId), {'a': a});
  void _say(String text) => _publish(gaddarChatDest(roomId), {'text': text});

  void _pickLook(Look l) {
    setState(() => look = l);
    saveLook(l);
    if (_iAmIn) {
      GaddarApi.look(roomId, hat: l.hat, suit: l.suit, acc: l.acc).then((b) {
        if (mounted) _apply(b);
      }).catchError((_) {});
    }
  }

  void _pop() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final s = state;
    if (error.isNotEmpty) {
      return DecoratedBox(
        decoration: kBg,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Header(title: 'Gaon ka Gaddaar', onBack: _pop),
          Container(
            margin: const EdgeInsets.fromLTRB(24, 64, 24, 0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: P.coral.withValues(alpha: .1)),
            child: Text(error, textAlign: TextAlign.center, style: body(13, color: P.coral)),
          ),
        ]),
      );
    }
    if (s == null) {
      return DecoratedBox(
        decoration: kBg,
        child: Column(children: [
          _Header(title: 'Gaon ka Gaddaar', onBack: _pop),
          const SizedBox(height: 96),
          const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 2, color: kGold)),
        ]),
      );
    }
    return _inGame ? _village(s) : _lobby(s);
  }

  /* ---------------- lobby ---------------- */

  Widget _lobby(GaddarState s) {
    final isHost = s.host == myId;
    final players = s.players;
    final enough = players.length >= s.min;
    final st = s.settings;
    final iAmIn = _iAmIn;
    GaddarPlayer? myServer;
    for (final p in players) {
      if (p.id == myId) myServer = p;
    }
    void set({String? map, int? gaddars, int? killCd, bool? isPublic}) => _run(() => GaddarApi.settings(roomId, map: map, gaddars: gaddars, killCd: killCd, isPublic: isPublic));
    final maps = [const GaddarMapInfo('random', 'Random', 'Har baar koi ek map'), ...s.maps];
    final table = s.table;
    return DecoratedBox(
      decoration: kBg,
      child: ListView(padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom), children: [
        _Header(
          title: 'Gaon ka Gaddaar',
          onBack: _pop,
          right: Row(mainAxisSize: MainAxisSize.min, children: [const SoundToggle(), const SizedBox(width: 6), _GuideBtn(_showGuide)]),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A3A18), Color(0xFF2A1D16)]),
            border: Border.all(color: kGold.withValues(alpha: .3)),
          ),
          child: Column(children: [
            const Text('🛖', style: TextStyle(fontSize: 44, height: 1)),
            const SizedBox(height: 8),
            Text('Gaon ka Gaddaar', style: display(22, weight: FontWeight.w800, color: kGold)),
            const SizedBox(height: 4),
            Text('Gaon me ek gaddaar chhupa hai. Kaam poora karo, gaddaar ko pehchano, aur Sarpanch ki baithak me use bahar nikalo.', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .8))),
            const SizedBox(height: 8),
            Text('🎙️ Baithak me 30 second sabki baari · 📱 Landscape · 4 se 10 players', textAlign: TextAlign.center, style: body(11.5, color: P.cream.withValues(alpha: .6))),
          ]),
        ),
        if (table != null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .3), border: Border.all(color: kGold.withValues(alpha: .25))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('GAME CODE', style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .6), letterSpacing: 1.5)),
              const SizedBox(height: 4),
              Row(children: [
                Text(table.code, style: const TextStyle(fontFamily: 'monospace', fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 8.4, color: kGold)),
                const Spacer(),
                RoundBtn(LucideIcons.copy, () {
                  Clipboard.setData(ClipboardData(text: table.code));
                  showToast(context, 'Code ${table.code} copy ho gaya');
                }, label: 'Copy the code', bg: Colors.white.withValues(alpha: .1)),
                const SizedBox(width: 8),
                RoundBtn(LucideIcons.share2, () => openChatInviteSheet(context, title: 'Dost ko bulao', kind: 'GAME', code: table.code, table: 'GADDAR'),
                    label: 'Invite friends in chat', bg: kGold, fg: const Color(0xFF14100C)),
              ]),
              const SizedBox(height: 10),
              if (isHost)
                Segment(label: 'Kaun jud sakta', options: const [(1, 'Sab'), (0, 'Sirf code se')], value: table.public ? 1 : 0, disabled: busy, onPick: (v) => set(isPublic: v == 1))
              else
                Text(table.public ? 'Ye game sabke liye khula hai.' : 'Sirf code se jud sakte hain.', style: body(11.5, color: P.cream.withValues(alpha: .55))),
            ]),
          ),
        Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 0), child: Text('Map', style: display(16, weight: FontWeight.w700, color: P.cream))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: LayoutBuilder(builder: (context, box) {
            final w = (box.maxWidth - 8) / 2;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in maps)
                SizedBox(
                  width: w,
                  child: Opacity(
                    opacity: isHost ? 1 : .9,
                    child: GestureDetector(
                      onTap: !isHost || busy ? null : () => set(map: m.id),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        constraints: const BoxConstraints(minHeight: 104),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: st.map == m.id ? kGold.withValues(alpha: .15) : Colors.black.withValues(alpha: .25),
                          border: Border.all(width: st.map == m.id ? 2 : 1, color: st.map == m.id ? kGold : Colors.white.withValues(alpha: .1)),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_mapIcon[m.id] ?? '🗺️', style: const TextStyle(fontSize: 22)),
                          Text(m.name, style: display(14, weight: FontWeight.w800, color: P.cream)),
                          Text(m.blurb, style: body(11, color: P.cream.withValues(alpha: .65), height: 1.3)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]);
          }),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 0), child: Text('Rules', style: display(16, weight: FontWeight.w700, color: P.cream))),
        Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .25), border: Border.all(color: Colors.white.withValues(alpha: .1))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Segment(label: 'Gaddaar kitne', options: const [(0, 'Auto'), (1, '1'), (2, '2')], value: st.gaddars, disabled: !isHost || busy, onPick: (v) => set(gaddars: v)),
            const SizedBox(height: 10),
            Segment(label: 'Hatao cooldown', options: const [(15, '15s'), (25, '25s'), (40, '40s')], value: st.killCd, disabled: !isHost || busy, onPick: (v) => set(killCd: v)),
            if (!isHost) ...[
              const SizedBox(height: 10),
              Text('Sirf host (jisne game khola) ye badal sakta hai.', style: body(11, color: P.cream.withValues(alpha: .5))),
            ],
          ]),
        ),
        if (iAmIn) LookPicker(look: look, colorIdx: myServer?.color ?? 0, onChange: _pickLook),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Row(children: [
            Icon(LucideIcons.users, size: 18, color: P.cream),
            const SizedBox(width: 8),
            Text('Players ${players.length}/${s.max}', style: display(16, weight: FontWeight.w700, color: P.cream)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(children: [
            for (final p in players)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .25), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                child: Row(children: [
                  Face.of(p),
                  const SizedBox(width: 12),
                  Expanded(child: Text(p.id == myId ? '${p.name} (you)' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600, color: P.cream))),
                  if (p.id == s.host) Semantics(label: 'Host', child: const Icon(LucideIcons.crown, size: 16, color: kGold)),
                ]),
              ),
            if (players.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .2)),
                child: Text('Nobody has joined yet.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
              ),
          ]),
        ),
        if (iAmIn) LobbyChat(chat: chat, myId: myId, onSay: _say),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!iAmIn)
              GoldPill('Join the game', onTap: busy ? null : () => _run(() => GaddarApi.join(roomId)))
            else ...[
              if (isHost)
                Opacity(
                  opacity: busy || !enough ? .9 : 1,
                  child: GoldPill(enough ? 'Start the game' : 'Need ${s.min - players.length} more to start', onTap: busy || !enough ? null : () => _run(() => GaddarApi.start(roomId))),
                )
              else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.white.withValues(alpha: .06)),
                  child: Text(enough ? 'Waiting for the host to start…' : 'Waiting for ${s.min - players.length} more players…', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .75))),
                ),
              const SizedBox(height: 8),
              Opacity(
                opacity: busy ? .6 : 1,
                child: GestureDetector(
                  onTap: busy
                      ? null
                      : () {
                          if (s.table != null) {
                            GaddarApi.leave(roomId).catchError((_) => GaddarBundle(null, GaddarState.empty, null, null, const [])).then((_) => _pop());
                          } else {
                            _run(() => GaddarApi.leave(roomId));
                          }
                        },
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.white.withValues(alpha: .1)),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(LucideIcons.logOut, size: 16, color: P.cream),
                      const SizedBox(width: 8),
                      Text('Leave', style: body(14, weight: FontWeight.w600, color: P.cream)),
                    ]),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              s.table != null ? 'Dost Games me Gaddaar kholkar ye code daalein, ya khule games me se judein.' : 'Tell the others in the room to open the menu and join.',
              textAlign: TextAlign.center,
              style: body(11.5, color: P.muted),
            ),
          ]),
        ),
      ]),
    );
  }

  /* ---------------- the village / meeting / result (sideways) ---------------- */

  void _startKaam() {
    final m = me;
    if (m == null || !near.task) return;
    GaddarTask? tk;
    for (final t in m.tasks) {
      if (t.id == near.taskId) tk = t;
    }
    if (tk == null || tk.kind == 'hold') return;
    act('tstart:${tk.id}');
    setState(() => taskGame = (id: tk!.id, kind: tk.kind, name: tk.name, at: _ms()));
  }

  void _finishKaam() {
    final g = taskGame;
    if (g == null) return;
    if (g.kind == 'fuse') {
      act('lightsfix');
      setState(() => taskGame = null);
      return;
    }
    // The server wants a task to take at least about two seconds, so wait out the rest of it
    final wait = math.max(0, 2500 - (_ms() - g.at));
    Timer(Duration(milliseconds: wait), () => act('tdone:${g.id}'));
    setState(() => taskGame = null);
  }

  void _cancelKaam() {
    act('tcancel');
    setState(() => taskGame = null);
  }

  IconData _kaamIcon(String? k) => k == 'seq' ? LucideIcons.flame : k == 'wires' ? LucideIcons.cable : LucideIcons.wrench;

  Widget _village(GaddarState s) {
    final phase = s.phase;
    final players = s.players;
    final byId = {for (final p in players) p.id: p};
    final myPlayer = byId[myId];
    final alive = me != null ? me!.alive : myPlayer?.alive != false;
    final isGaddar = me?.role == 'GADDAR';
    final inVent = me?.vent != null;
    final tasksTotal = me?.tasks.length ?? 0;
    final tasksDone = me?.tasks.where((t) => t.p >= 1).length ?? 0;
    final sinceMe = now - meAt;
    final killLeft = isGaddar ? math.max(0, (((me?.killIn ?? 0) - sinceMe) / 1000).ceil()) : 0;
    final sabLeft = isGaddar && (me?.sabIn ?? 0) >= 0 ? math.max(0, (((me?.sabIn ?? 0) - sinceMe) / 1000).ceil()) : -1;
    final sabOn = sb?.$1 == 'L' ? 'LIGHTS' : sb?.$1 == 'R' ? 'REACTOR' : null;
    final serverNow = now + offset;
    final reactorLeft = sb?.$1 == 'R' ? math.max(0, ((sb!.$2 - serverNow) / 1000).ceil()) : 0;
    final mapReady = map != null && map!.id == s.mapId;
    final elapsed = loadStart != 0 ? now - loadStart : 0;
    final loaded = mapReady && layerReady && snapOk && photosOk && elapsed >= _minLoadingMs;
    final progress = math.min(((mapReady ? 1 : 0) + (snapOk ? 1 : 0) + (layerReady ? 1 : 0) + (photosOk ? 1 : 0)) / 4, elapsed / _minLoadingMs).toDouble();
    final lightsPanel = near.fix && sabOn == 'LIGHTS' && !isGaddar;
    final holdKind = near.fix && sabOn == 'REACTOR' && !isGaddar ? 'fix' : (near.task && near.taskKind == 'hold' ? 'task' : null);
    final pct = (s.taskPct * 100).round();
    final talkingIds = isTable(roomId) ? tableVoice.talking : (_myTurnToSpeak && (_room?.micOn ?? false) ? [myId] : const <String>[]);
    final voiceState = isTable(roomId) ? tableVoice.state : (_room != null ? 'on' : 'off');
    void work(bool on) => input.work = on;

    final buttons = <Widget>[
      if (isGaddar && alive && inVent) ...[
        ActionBtn(label: 'Pichla', tone: Tone.violet, icon: LucideIcons.chevronLeft, enabled: (me?.vent?.links ?? 0) > 1, onPress: () => act('vent:prev')),
        ActionBtn(label: 'Agla', tone: Tone.violet, icon: LucideIcons.chevronRight, enabled: (me?.vent?.links ?? 0) > 1, onPress: () => act('vent:next')),
        ActionBtn(label: 'Bahar', tone: Tone.danger, icon: LucideIcons.arrowUpFromLine, enabled: true, onPress: () => act('vent:exit')),
      ],
      if (isGaddar && alive && !inVent) ...[
        ActionBtn(label: 'Surang', tone: Tone.violet, icon: LucideIcons.arrowDownToLine, enabled: near.vent, pulse: near.vent, onPress: () => act('vent')),
        ActionBtn(label: sabLeft > 0 ? '${sabLeft}s' : 'Andhera', tone: Tone.violet, icon: LucideIcons.lightbulbOff, enabled: sabLeft == 0, onPress: () => act('sab:lights')),
        ActionBtn(label: sabLeft > 0 ? '${sabLeft}s' : 'Kuan', tone: Tone.violet, icon: LucideIcons.droplets, enabled: sabLeft == 0, onPress: () => act('sab:reactor')),
        ActionBtn(
          label: killLeft > 0 && !near.victim ? '${killLeft}s' : 'Hatao',
          tone: Tone.danger,
          icon: LucideIcons.swords,
          enabled: near.victim && killLeft <= 0,
          pulse: near.victim && killLeft <= 0,
          onPress: () => act('kill'),
        ),
      ],
      if (alive && !inVent) ...[
        ActionBtn(label: 'Baithak', tone: Tone.gold, icon: LucideIcons.bellRing, enabled: near.chaupal && (me?.canEmergency ?? false), onPress: () => act('emergency')),
        ActionBtn(label: 'Report', tone: Tone.gold, icon: LucideIcons.megaphone, enabled: near.body, pulse: near.body, onPress: () => act('report')),
      ],
      if (!isGaddar && alive)
        if (lightsPanel)
          ActionBtn(label: 'Panel', tone: Tone.mint, icon: LucideIcons.lightbulbOff, enabled: true, pulse: true, onPress: () => setState(() => taskGame = (id: 0, kind: 'fuse', name: 'Bijli ka panel', at: _ms())))
        else if (holdKind != null || !near.task || near.taskKind == 'hold')
          HoldBtn(label: holdKind == 'fix' ? 'Theek karo' : 'Kaam', icon: LucideIcons.wrench, enabled: holdKind != null, onDown: () => work(true), onUp: () => work(false))
        else
          ActionBtn(label: 'Kaam', tone: Tone.mint, icon: _kaamIcon(near.taskKind), enabled: true, pulse: true, onPress: _startKaam),
      if (!isGaddar && !alive)
        if (near.task && near.taskKind != 'hold')
          ActionBtn(label: 'Kaam', tone: Tone.mint, icon: _kaamIcon(near.taskKind), enabled: true, pulse: true, onPress: _startKaam)
        else
          HoldBtn(label: 'Kaam', icon: LucideIcons.wrench, enabled: holdKind == 'task', onDown: () => work(true), onUp: () => work(false)),
    ];

    return _Stage(
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Color(0xFF1C2A1C)),
        if (mapReady)
          GaddarField(
            roomKey: roomId,
            myId: myId,
            map: map!,
            players: players,
            me: me,
            input: input,
            frozen: taskGame != null,
            onNear: (n) {
              if (mounted) setState(() => near = n);
            },
            onReady: () {
              if (mounted) setState(() => layerReady = true);
            },
          ),

        // Top bar
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: SafeArea(
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(children: [
                  RoundBtn(LucideIcons.chevronLeft, _pop, size: 36, label: 'Back to the room', bg: Colors.white.withValues(alpha: .15)),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: SizedBox(
                      width: 220,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Semantics(
                          label: 'Village work done',
                          child: Container(
                            height: 14,
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .4), border: Border.all(color: Colors.white.withValues(alpha: .25))),
                            alignment: Alignment.centerLeft,
                            child: AnimatedFractionallySizedBox(
                              duration: const Duration(milliseconds: 300),
                              widthFactor: (pct / 100).clamp(0, 1),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  gradient: const LinearGradient(colors: [Color(0xFF7DF9C8), Color(0xFFFFF1B0), Color(0xFFFF9AD5)]),
                                  boxShadow: const [BoxShadow(color: Color(0xCC7DF9C8), blurRadius: 12)],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text('Gaon ka kaam $pct% · ${map?.name ?? ''}', style: body(10.5, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .85)).copyWith(shadows: const [Shadow(color: Color(0x99000000), blurRadius: 3)])),
                      ]),
                    ),
                  ),
                  const Spacer(),
                  GChip('${me?.role == null ? '…' : isGaddar ? '🗡️ Gaddaar' : '🧑‍🌾 Gaonwala'}${!alive ? ' · 👻 bhoot' : ''}', tone: isGaddar ? 'red' : 'green'),
                  const SizedBox(width: 8),
                  const GChip('📵 text only'),
                  const SizedBox(width: 8),
                  SoundToggle(size: 32, bg: Colors.white.withValues(alpha: .15)),
                  const SizedBox(width: 8),
                  RoundBtn(LucideIcons.bookOpen, _showGuide, size: 32, label: 'How to play', bg: Colors.white.withValues(alpha: .15)),
                ]),
              ),
              if (alive && ((!isGaddar && tasksTotal > 0) || (isGaddar && (me?.fake.isNotEmpty ?? false))))
                IgnorePointer(
                  child: Container(
                    margin: const EdgeInsets.only(left: 12, top: 2),
                    width: 176,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .35), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (isGaddar)
                        for (final n in me!.fake) Text('• $n', style: body(10.5, color: Colors.white.withValues(alpha: .9)))
                      else
                        for (final t in me!.tasks)
                          Text(
                            '${t.p >= 1 ? '✓' : '•'} ${t.name}',
                            style: body(10.5, color: t.p >= 1 ? const Color(0xFF7DDC7A) : Colors.white.withValues(alpha: .9)).copyWith(decoration: t.p >= 1 ? TextDecoration.lineThrough : null, decorationColor: const Color(0xFF7DDC7A)),
                          ),
                      Padding(padding: const EdgeInsets.only(top: 2), child: Text(isGaddar ? '(sirf dikhawe ke kaam)' : '$tasksDone/$tasksTotal done', style: body(10, color: Colors.white.withValues(alpha: .6)))),
                    ]),
                  ),
                ),
            ]),
          ),
        ),

        // Sabotage alert
        if (sabOn != null && phase == 'PLAY' && loaded)
          Positioned(
            top: 48,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Pulse(
                  on: true,
                  to: 1.03,
                  period: const Duration(milliseconds: 900),
                  child: Container(
                    width: 420,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: const LinearGradient(colors: [Color(0xF28A0F22), Color(0xF2C1121F)]),
                      border: Border.all(width: 2, color: const Color(0xFFFF8A95)),
                      boxShadow: const [BoxShadow(color: Color(0x99FF3C50), blurRadius: 30)],
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(sabOn == 'LIGHTS' ? '⚡ ANDHERA! Bijli ka box theek karo' : '💧 KUAN SUKHA! ${reactorLeft}s', textAlign: TextAlign.center, style: display(15, weight: FontWeight.w800, color: Colors.white)),
                      Text(
                        sabOn == 'LIGHTS' ? 'Laal circle ke paas jao, Kaam dabao aur saare switch ON karo.' : 'Do log ek saath dono pump par Kaam daba ke rakho.',
                        textAlign: TextAlign.center,
                        style: body(11, color: Colors.white.withValues(alpha: .9)),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 160,
                        height: 6,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .4)),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(widthFactor: (sb?.$3 ?? 0).clamp(0, 1).toDouble(), child: Container(color: const Color(0xFF7DF9C8))),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),

        // Controls
        if (phase == 'PLAY' && loaded) ...[
          if (!inVent)
            Positioned(
              left: 24 + MediaQuery.paddingOf(context).left,
              bottom: 20,
              child: Joystick(onMove: (x, y) {
                input.stickX = x;
                input.stickY = y;
              }),
            ),
          Positioned(
            right: 16 + MediaQuery.paddingOf(context).right,
            bottom: 16,
            left: 180,
            child: Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.end, spacing: 10, runSpacing: 10, children: buttons),
          ),
          if (inVent)
            Positioned(
              bottom: 96,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .55)),
                    child: Text('🕳️ Aap surang me ho. Agla/Pichla se doosri jaali par jao, Bahar se niklo.', style: body(12.5, weight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
              ),
            ),
        ],

        if (taskGame != null && phase == 'PLAY') TaskGame(kind: taskGame!.kind, name: taskGame!.name, onDone: _finishKaam, onCancel: _cancelKaam),

        // Role card
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: phase == 'PLAY' && loaded && splashUntil > now && me?.role != null ? _roleCard(isGaddar, byId) : const SizedBox.shrink(),
        ),

        if (phase == 'MEETING' && loaded)
          _Meeting(
            state: s,
            me: me,
            players: players,
            myId: myId,
            serverNow: serverNow,
            busy: busy,
            chat: chat,
            talking: talkingIds,
            voiceState: voiceState,
            onVote: (t) {
              sfx(Sfx.vote);
              _run(() => GaddarApi.vote(roomId, t));
            },
            onSay: _say,
            onPass: () => act('pass'),
          ),
        if (phase == 'ENDED' && loaded)
          GaddarEnded(state: s, myId: myId, busy: busy, onLobby: () => _run(() => GaddarApi.lobby(roomId)), onExit: _pop, exitLabel: s.table != null ? 'Wapas jao' : 'Room me wapas'),

        // Loading: wait for the map, the connection, the first positions and the village before showing anything
        if (!loaded) GaddarLoading(hints: _hints, progress: progress, steps: [('Gaon ka naksha', mapReady), ('Dusre players se jud rahe hain', snapOk), ('Gaon bana rahe hain', layerReady)]),
      ]),
    );
  }

  Widget _roleCard(bool isGaddar, Map<String, GaddarPlayer> byId) => Container(
        key: const ValueKey('role'),
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -.2),
            radius: 1.1,
            colors: isGaddar ? const [Color(0xEBAA1432), Color(0xF70E0610)] : const [Color(0xEB0E8260), Color(0xF7060C14)],
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.elasticOut,
            builder: (_, v, child) => Transform.rotate(angle: -30 * math.pi / 180 * (1 - v), child: Transform.scale(scale: .3 + .7 * v, child: child)),
            child: Text(isGaddar ? '🗡️' : '🧑‍🌾', style: const TextStyle(fontSize: 56, height: 1)),
          ),
          const SizedBox(height: 8),
          Text(isGaddar ? 'Tum Gaddaar ho' : 'Tum Gaonwale ho', style: display(28, weight: FontWeight.w800, color: isGaddar ? const Color(0xFFFF6B6B) : const Color(0xFF7DDC7A))),
          const SizedBox(height: 6),
          Text(
            isGaddar ? 'Chupke se gaonwalon ko hatao, sabotage karo, surang me chhupo. Kisi ko pata na chale.' : 'Apne kaam poore karo aur gaddaar ko pehchano.',
            textAlign: TextAlign.center,
            style: body(13.5, color: Colors.white.withValues(alpha: .8)),
          ),
          if (isGaddar && (me?.mates.isNotEmpty ?? false)) ...[
            const SizedBox(height: 8),
            Text('Doosra gaddaar: ${me!.mates.map((m) => byId[m]?.name ?? '?').join(', ')}', style: body(13, color: const Color(0xFFFF9A9A))),
          ],
        ]),
      );
}

/// The game stage is always wider than tall: if the screen is still upright (the turn hasn't happened yet, or the
/// phone refuses), the stage is turned a quarter so it still fits. Touches follow the turn by themselves.
class _Stage extends StatelessWidget {
  final Widget child;
  const _Stage({required this.child});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => box.maxWidth < box.maxHeight ? RotatedBox(quarterTurns: 1, child: child) : child,
      );
}

/* ---------------- Sarpanch ki baithak ---------------- */

class _Meeting extends StatefulWidget {
  final GaddarState state;
  final GaddarMe? me;
  final List<GaddarPlayer> players;
  final String myId;
  final int serverNow;
  final bool busy;
  final List<GaddarChat> chat;
  final List<String> talking;
  final String voiceState;
  final void Function(String? target) onVote;
  final void Function(String text) onSay;
  final VoidCallback onPass;
  const _Meeting({
    required this.state,
    required this.me,
    required this.players,
    required this.myId,
    required this.serverNow,
    required this.busy,
    required this.chat,
    required this.talking,
    required this.voiceState,
    required this.onVote,
    required this.onSay,
    required this.onPass,
  });
  @override
  State<_Meeting> createState() => _MeetingState();
}

class _MeetingState extends State<_Meeting> {
  final _draft = TextEditingController();
  final _log = ScrollController();
  bool typing = false;
  String _lastKey = '';
  int _lastTick = -1;

  GaddarMeeting? get m => widget.state.meeting;
  GaddarResult? get result => m?.result;
  bool get talk => m?.stage == 'TALK' && result == null;
  bool get alive => widget.me?.alive ?? true;
  bool get mySpeak => talk && m?.speaker == widget.myId && alive;
  int get turnLeft => math.max(0, (((m?.turnEndsAt ?? 0) - widget.serverNow) / 1000).ceil());

  @override
  void initState() {
    super.initState();
    _draft.addListener(() => setState(() {}));
    _effects();
  }

  @override
  void didUpdateWidget(_Meeting old) {
    super.didUpdateWidget(old);
    if (old.chat.length != widget.chat.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_log.hasClients) _log.animateTo(_log.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });
    }
    _effects();
  }

  /// Sounds: a bell for every new speaker (brighter when it's you), the vote opening, the result; the last five
  /// seconds of your turn tick. The turn ended: put the keyboard away.
  void _effects() {
    final key = result != null ? 'result' : talk ? 't${m?.turn}' : 'vote';
    if (key != _lastKey) {
      _lastKey = key;
      if (result != null) {
        sfx(Sfx.reveal);
      } else if (talk) {
        sfx(mySpeak ? Sfx.myTurn : Sfx.turn);
      } else {
        sfx(Sfx.voteOpen);
      }
    }
    final tl = turnLeft;
    if (mySpeak && tl > 0 && tl <= 5 && tl != _lastTick) sfx(Sfx.tick);
    _lastTick = tl;
    if (!mySpeak && typing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => typing = false);
      });
    }
  }

  @override
  void dispose() {
    _draft.dispose();
    _log.dispose();
    super.dispose();
  }

  void _say() {
    final t = _draft.text.trim();
    if (t.isEmpty || !mySpeak) return;
    widget.onSay(t);
    _draft.clear();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final byId = {for (final p in w.players) p.id: p};
    final left = math.max(0, ((w.state.endsAt - w.serverNow) / 1000).ceil());
    final iVoted = w.me?.myVote != null || (byId[w.myId]?.voted ?? false);
    final speaker = m?.speaker != null ? byId[m!.speaker] : null;
    final order = [for (final id in m?.turns ?? const <String>[]) ?byId[id]];
    final pad = MediaQuery.paddingOf(context);

    return Stack(children: [
      Container(
        decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -1), radius: 1.2, colors: [Color(0xFF5A3414), Color(0xFF2A1A0C), Color(0xFF120C08)], stops: [0, .55, 1])),
        padding: EdgeInsets.only(left: pad.left, right: pad.right),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('🛕 Sarpanch ki baithak', maxLines: 1, overflow: TextOverflow.ellipsis, style: display(18, weight: FontWeight.w800, color: kGold)),
                  Text(
                    '${m?.why == 'emergency' ? '${m?.byName} ne baithak bulayi' : '${m?.byName ?? 'Kisi'} ko laash mili'}. ${result != null ? 'Faisla ho gaya.' : talk ? 'Har ek ko 30 second milenge bolne ke liye, mic ke saath.' : 'Ab vote do!'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body(11.5, color: P.cream.withValues(alpha: .75)),
                  ),
                ]),
              ),
              if (w.voiceState != 'off')
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: w.voiceState == 'on' ? const Color(0xFF3DDC84).withValues(alpha: .15) : w.voiceState == 'error' ? const Color(0xFFE2404A).withValues(alpha: .2) : Colors.white.withValues(alpha: .1),
                  ),
                  child: Text(
                    w.voiceState == 'on' ? '🔊 Voice on' : w.voiceState == 'error' ? 'Voice nahi juda' : 'Voice jud rahi hai…',
                    style: body(10.5, weight: FontWeight.w700, color: w.voiceState == 'on' ? const Color(0xFF7DFFB0) : w.voiceState == 'error' ? const Color(0xFFFF8A80) : P.cream.withValues(alpha: .7)),
                  ),
                ),
              const SizedBox(width: 8),
              Pulse(
                on: !talk && result == null && left <= 5,
                to: 1.06,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: !talk && result == null && left <= 5 ? const Color(0xFFE2404A) : Colors.black.withValues(alpha: .4)),
                  child: Text('${left}s', style: display(15, weight: FontWeight.w800, color: !talk && result == null && left <= 5 ? Colors.white : P.cream)),
                ),
              ),
            ]),
          ),

          // Who speaks in what order
          if (result == null)
            SizedBox(
              height: 30,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                children: [
                  for (final (i, p) in order.indexed)
                    Builder(builder: (_) {
                      final done = talk ? i < (m?.turn ?? 0) : true;
                      final isNow = talk && p.id == m?.speaker;
                      return Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.fromLTRB(2, 2, 8, 2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          color: isNow ? kGold : done ? Colors.white.withValues(alpha: .05) : Colors.white.withValues(alpha: .1),
                          border: Border.all(color: isNow ? kGold : done ? Colors.white.withValues(alpha: .1) : Colors.white.withValues(alpha: .15)),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Face.of(p, size: 18),
                          const SizedBox(width: 6),
                          Text(p.id == w.myId ? 'You' : p.name,
                              style: body(10.5, weight: FontWeight.w700, color: isNow ? const Color(0xFF14100C) : done ? P.cream.withValues(alpha: .45) : P.cream.withValues(alpha: .8))),
                          if (w.talking.contains(p.id)) const Text(' 🔊', style: TextStyle(fontSize: 10)),
                        ]),
                      );
                    }),
                ],
              ),
            ),

          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + pad.bottom),
              child: LayoutBuilder(builder: (context, box) {
                return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // Who has the floor, and what they said
                  SizedBox(
                    width: box.maxWidth * .46,
                    child: Container(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .3), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                      clipBehavior: Clip.antiAlias,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (talk && speaker != null) _speakerRow(speaker) else _chatTitle(),
                        Expanded(
                          child: w.chat.isEmpty
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Text(talk ? 'Jiski baari hai wo batayega kisne kya dekha.' : 'Kuch nahi kaha gaya.', textAlign: TextAlign.center, style: body(12, color: P.cream.withValues(alpha: .45))),
                                )
                              : ListView.separated(
                                  controller: _log,
                                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                                  itemCount: w.chat.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                                  itemBuilder: (_, i) => TweenAnimationBuilder<double>(
                                    key: ValueKey('${w.chat[i].t}-$i'),
                                    tween: Tween(begin: 0, end: 1),
                                    duration: const Duration(milliseconds: 200),
                                    builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 6 * (1 - v)), child: child)),
                                    child: ChatBubble(c: w.chat[i], mine: w.chat[i].from == w.myId, size: 12.5, maxFactor: .88),
                                  ),
                                ),
                        ),
                        // Only the speaker types; everyone else listens
                        if (mySpeak)
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .1)))),
                            child: Row(children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: () => setState(() => typing = true),
                                  child: Container(
                                    height: 36,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    alignment: Alignment.centerLeft,
                                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.white.withValues(alpha: .1)),
                                    child: Text(_draft.text.isEmpty ? 'Apna faisla aur shak batao…' : _draft.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, color: P.cream.withValues(alpha: .5))),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              _sendBtn(36, _draft.text.trim().isNotEmpty ? _say : null),
                            ]),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .1)))),
                            child: Text(
                              result != null ? 'Baithak khatam' : talk ? (alive ? 'Apni baari ka intezaar karo' : 'Bhoot sirf sun sakte hain') : 'Bolne ka samay khatam. Vote do!',
                              textAlign: TextAlign.center,
                              style: body(11, weight: FontWeight.w600, color: P.cream.withValues(alpha: .5)),
                            ),
                          ),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // The vote
                  Expanded(child: _votePanel(byId, iVoted)),
                ]);
              }),
            ),
          ),
        ]),
      ),
      if (typing && mySpeak)
        _TypeBar(
          controller: _draft,
          left: turnLeft,
          last: w.chat.length > 2 ? w.chat.sublist(w.chat.length - 2) : w.chat,
          onSend: () {
            _say();
            setState(() => typing = false);
          },
          onClose: () {
            if (mounted) setState(() => typing = false);
          },
        ),
    ]);
  }

  Widget _chatTitle() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          Icon(LucideIcons.messageSquareText, size: 14, color: P.cream.withValues(alpha: .6)),
          const SizedBox(width: 6),
          Text('BAAT-CHEET', style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .6), letterSpacing: .5)),
        ]),
      );

  Widget _speakerRow(GaddarPlayer speaker) {
    final talking = widget.talking.contains(speaker.id);
    final turnPct = math.min(1, turnLeft / 30).toDouble();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: mySpeak ? kGold.withValues(alpha: .15) : null, border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: .1)))),
      child: Row(children: [
        SizedBox(
          width: 44,
          height: 44,
          child: Stack(alignment: Alignment.center, children: [
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: turnPct),
                duration: const Duration(seconds: 1),
                builder: (_, v, _) => CustomPaint(painter: _RingPainter(v, turnLeft <= 5 ? const Color(0xFFFF6B6B) : kGold)),
              ),
            ),
            if (talking)
              Positioned.fill(
                child: Pulse(
                  on: true,
                  to: 1.18,
                  period: const Duration(milliseconds: 900),
                  child: Container(margin: const EdgeInsets.all(2), decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(width: 2, color: const Color(0xFF3DDC84)))),
                ),
              ),
            Face.of(speaker, size: 32),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(mySpeak ? '🎙️ Khud ko prove karo!' : '${speaker.name} bol raha hai', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, weight: FontWeight.w800, color: P.cream))),
              if (talking) ...[const SizedBox(width: 6), const _Bars()],
            ]),
            Text(
              mySpeak ? 'Tumhare paas $turnLeft second hain, mic sabko sunai de raha hai' : '${turnLeft}s baaki · suno',
              maxLines: 2,
              style: body(11, weight: FontWeight.w700, color: turnLeft <= 5 ? const Color(0xFFFF8A80) : kGold),
            ),
          ]),
        ),
        if (mySpeak)
          Squish(
            onTap: widget.onPass,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.white.withValues(alpha: .12)),
              child: Text('Pass', style: body(11, weight: FontWeight.w700, color: P.cream)),
            ),
          ),
      ]),
    );
  }

  Widget _votePanel(Map<String, GaddarPlayer> byId, bool iVoted) {
    final w = widget;
    final visible = w.players.where((p) => !p.gone).toList();
    final r = result;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (talk)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Colors.black.withValues(alpha: .3)),
          child: Text('🗳️ Vote sabke bolne ke baad khulega', textAlign: TextAlign.center, style: body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
        ),
      Expanded(
        child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 6, crossAxisSpacing: 6, mainAxisExtent: 46),
          itemCount: visible.length,
          itemBuilder: (_, i) {
            final p = visible[i];
            final votes = (r?.tally[p.id] ?? 0).toInt();
            final picked = w.me?.myVote == p.id;
            final out = r?.ejected == p.id;
            final can = !(w.busy || !alive || iVoted || !p.alive || r != null || talk);
            Color bg = p.alive ? Colors.white.withValues(alpha: .08) : Colors.black.withValues(alpha: .3);
            Color ring = p.alive ? Colors.white.withValues(alpha: .15) : Colors.white.withValues(alpha: .05);
            double rw = 1;
            if (talk && p.id == m?.speaker) {
              ring = kGold.withValues(alpha: .7);
              rw = 2;
            }
            if (picked) {
              bg = kGold.withValues(alpha: .2);
              ring = kGold;
              rw = 2;
            }
            if (out) {
              bg = const Color(0xFFE2404A).withValues(alpha: .3);
              ring = const Color(0xFFFF6B6B);
            }
            return Pulse(
              on: out,
              to: 1.08,
              period: const Duration(milliseconds: 500),
              child: Opacity(
                opacity: p.alive ? 1 : .5,
                child: Squish(
                  onTap: can
                      ? () {
                          sfx(Sfx.voteLock);
                          w.onVote(p.id);
                        }
                      : null,
                  scale: .95,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: bg, border: Border.all(color: ring, width: rw)),
                    child: Row(children: [
                      Face.of(p, size: 30),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text(p.id == w.myId ? '${p.name} (you)' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w700, color: P.cream)),
                          Text(
                            !p.alive ? 'Bhoot 👻' : talk ? (p.id == m?.speaker ? '🎙️ Bol raha hai' : 'Sun raha hai') : p.voted ? '✅ Vote de diya' : '🤔 Soch raha hai…',
                            maxLines: 1,
                            style: body(9.5, color: P.cream.withValues(alpha: .6)),
                          ),
                        ]),
                      ),
                      if (picked && r == null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: kGold),
                          child: Text('TUMHARA', style: body(9.5, weight: FontWeight.w800, color: const Color(0xFF14100C))),
                        ),
                      if (r != null && votes > 0)
                        Semantics(
                          label: '$votes votes',
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            for (var k = 0; k < math.min(votes, 5); k++)
                              TweenAnimationBuilder<double>(
                                tween: Tween(begin: .01, end: 1),
                                duration: Duration(milliseconds: 250 + 150 * k),
                                curve: Interval(150 * k / (250 + 150 * k), 1, curve: Curves.easeOutBack),
                                builder: (_, v, child) => Transform.scale(scale: v, child: child),
                                child: Container(
                                  width: 16,
                                  height: 16,
                                  margin: const EdgeInsets.only(left: 2),
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(shape: BoxShape.circle, color: kGold),
                                  child: Text('✓', style: body(9, weight: FontWeight.w800, color: const Color(0xFF14100C))),
                                ),
                              ),
                          ]),
                        ),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 6),
      if (r == null)
        Opacity(
          opacity: w.busy || !alive || iVoted || talk ? .45 : 1,
          child: GestureDetector(
            onTap: w.busy || !alive || iVoted || talk
                ? null
                : () {
                    sfx(Sfx.voteLock);
                    w.onVote(null);
                  },
            child: Container(
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.white.withValues(alpha: .12)),
              child: Text(
                talk ? 'Pehle sabki baat suno' : iVoted ? (w.me?.myVote == '0' ? 'Tumne skip kiya' : 'Vote ho gaya ✅') : alive ? 'Skip (kisi ko mat nikalo)' : 'Bhoot vote nahi de sakte',
                style: body(12.5, weight: FontWeight.w700, color: P.cream),
              ),
            ),
          ),
        )
      else
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 500),
          curve: Curves.elasticOut,
          builder: (_, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.scale(scale: .8 + .2 * v, child: child)),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Colors.black.withValues(alpha: .5), border: Border.all(color: kGold.withValues(alpha: .3))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (r.ejected != null) ...[
                Text('${r.ejectedName ?? byId[r.ejected]?.name} ko gaon se nikala gaya', textAlign: TextAlign.center, style: display(15, weight: FontWeight.w800, color: P.cream)),
                Text(r.wasGaddar ? 'Wo Gaddaar tha! 🎉' : 'Wo Gaddaar nahi tha 😔', style: body(12.5, weight: FontWeight.w700, color: r.wasGaddar ? const Color(0xFF7DDC7A) : const Color(0xFFFF8A80))),
              ] else
                Text('Koi nahi nikla', style: display(15, weight: FontWeight.w800, color: P.cream)),
              const SizedBox(height: 2),
              Text('Skip: ${(r.tally['skip'] ?? 0).toInt()}', style: body(10.5, color: P.cream.withValues(alpha: .55))),
            ]),
          ),
        ),
    ]);
  }
}

Widget _sendBtn(double size, VoidCallback? onTap) => Opacity(
      opacity: onTap == null ? .4 : 1,
      child: Semantics(
        button: true,
        label: 'Send',
        child: GestureDetector(
          onTap: onTap,
          child: Container(width: size, height: size, decoration: const BoxDecoration(shape: BoxShape.circle, color: kGold), child: const Icon(LucideIcons.send, size: 16, color: Color(0xFF14100C))),
        ),
      ),
    );

class _RingPainter extends CustomPainter {
  final double pct;
  final Color color;
  _RingPainter(this.pct, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    canvas.drawArc(r, 0, 2 * math.pi, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white.withValues(alpha: .12));
    canvas.drawArc(r, -math.pi / 2, 2 * math.pi * pct, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = color);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.pct != pct || old.color != color;
}

/// Little bouncing bars while someone talks.
class _Bars extends StatefulWidget {
  const _Bars();
  @override
  State<_Bars> createState() => _BarsState();
}

class _BarsState extends State<_Bars> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 12,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            for (var k = 0; k < 4; k++)
              Builder(builder: (_) {
                const hs = [3.0, 12.0, 5.0, 10.0, 3.0];
                final t = ((_c.value - k * .15) % 1) * 4;
                final i = t.floor().clamp(0, 3);
                final h = hs[i] + (hs[i + 1] - hs[i]) * (t - i);
                return Container(width: 3, height: h, margin: const EdgeInsets.only(right: 2), decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: const Color(0xFF3DDC84)));
              }),
          ]),
        ),
      );
}

/// The baithak's typing bar: pinned to the top of the screen (above the keyboard), always upright.
class _TypeBar extends StatelessWidget {
  final TextEditingController controller;
  final int left;
  final List<GaddarChat> last;
  final VoidCallback onSend, onClose;
  const _TypeBar({required this.controller, required this.left, required this.last, required this.onSend, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: Material(
        color: const Color(0xF71A120C),
        elevation: 12,
        child: Container(
          padding: EdgeInsets.fromLTRB(12 + pad.left, math.max(8, pad.top), 12 + pad.right, 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: kGold.withValues(alpha: .3)))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            for (final c in last)
              Text.rich(
                TextSpan(children: [TextSpan(text: '${c.name}: ', style: TextStyle(color: gColor(c.color), fontWeight: FontWeight.w700)), TextSpan(text: c.text)]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: body(12, color: P.cream.withValues(alpha: .7)),
              ),
            if (last.isNotEmpty) const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.white.withValues(alpha: .1)),
                  child: Focus(
                    onFocusChange: (f) {
                      if (!f) Timer(const Duration(milliseconds: 150), onClose);
                    },
                    child: TextField(
                      controller: controller,
                      autofocus: true,
                      maxLength: 140,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => onSend(),
                      style: body(16, color: P.cream),
                      cursorColor: kGold,
                      decoration: InputDecoration(isCollapsed: true, counterText: '', border: InputBorder.none, hintText: 'Apna faisla aur shak batao…', hintStyle: body(16, color: P.cream.withValues(alpha: .4))),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('${left}s', style: TextStyle(fontFamily: 'monospace', fontSize: 12, fontWeight: FontWeight.w700, color: left <= 5 ? const Color(0xFFFF8A80) : kGold)),
              const SizedBox(width: 8),
              ListenableBuilder(listenable: controller, builder: (_, _) => _sendBtn(44, controller.text.trim().isNotEmpty ? onSend : null)),
            ]),
          ]),
        ),
      ),
    );
  }
}
