/// Jackaroo at a room's table (components/games/jackaroo/JackarooScreen.tsx): lobby (sit, start), then the round
/// board with everyone's marbles moving live, your cards, the turn timer, and the result.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/games/data/games_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/shared/invites/invites.dart' show openChatInviteSheet;

const _colors = [Color(0xFFFF5C7A), Color(0xFF4FB3FF), Color(0xFFFFD166), Color(0xFF5EE6A5)];
const _deep = [Color(0xFFB3203F), Color(0xFF1F6FC0), Color(0xFFC79A1F), Color(0xFF1F9A63)];
const _size = 400.0, _c = _size / 2, _r = 168.0;

Offset _cellXY(int abs, int mySeat) {
  final a = (90 + (abs - mySeat * jStride) * (360 / jCells)) * math.pi / 180;
  return Offset(_c + _r * math.cos(a), _c + _r * math.sin(a));
}

Offset _homeXY(int seat, int h, int mySeat) {
  final a = (90 + (seat * jStride - .5 - mySeat * jStride) * (360 / jCells)) * math.pi / 180;
  final r = _r - 26 * (h + 1);
  return Offset(_c + r * math.cos(a), _c + r * math.sin(a));
}

Offset _baseXY(int seat, int k, int mySeat) {
  final a = (90 + (seat * jStride + 7 - mySeat * jStride) * (360 / jCells)) * math.pi / 180;
  return Offset(_c + 112 * math.cos(a) + (k.isOdd ? 11 : -11), _c + 112 * math.sin(a) + (k < 2 ? -11 : 11));
}

Offset _marbleXY(JPlayer p, int k, int mySeat) {
  final pos = p.marbles[k];
  if (pos < 0) return _baseXY(p.seat, k, mySeat);
  if (pos >= jHome) return _homeXY(p.seat, pos - jHome, mySeat);
  return _cellXY(pos, mySeat);
}

bool _isRed(String card) => card.endsWith('H') || card.endsWith('D');
String _rank(String card) => card.isEmpty ? '' : card.substring(0, card.length - 1);
String _suit(String card) => const {'S': '♠', 'H': '♥', 'D': '♦', 'C': '♣'}[card.isEmpty ? '' : card.substring(card.length - 1)] ?? '';

class _BoardPainter extends CustomPainter {
  final int mySeat;
  final Set<int> taken;
  final String? lastCard;
  _BoardPainter(this.mySeat, this.taken, this.lastCard);

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / _size;
    canvas.scale(k);
    const mid = Offset(_c, _c);
    canvas.drawCircle(
        mid, _r + 22, Paint()..shader = const RadialGradient(center: Alignment(0, -.1), radius: .6, colors: [Color(0xFF4A1E34), Color(0xFF24131F)]).createShader(Rect.fromCircle(center: mid, radius: _r + 22)));
    canvas.drawCircle(mid, _r + 22, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0x55FFD98A));
    canvas.drawCircle(mid, _r - 116, Paint()..color = const Color(0xFF0F0D22));
    canvas.drawCircle(mid, _r - 116, Paint()..style = PaintingStyle.stroke..color = const Color(0x33FFD98A));
    final tp = TextPainter(
      text: TextSpan(
          text: lastCard != null ? '${_rank(lastCard!)}${_suit(lastCard!)}' : '♠♥',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xCCFFD98A))),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, mid - Offset(tp.width / 2, tp.height / 2));
    for (var i = 0; i < jCells; i++) {
      final o = _cellXY(i, mySeat);
      final start = i % jStride == 0 ? i ~/ jStride : -1;
      if (start >= 0) {
        canvas.drawCircle(o, 8.5, Paint()..color = _colors[start].withValues(alpha: .85));
        canvas.drawCircle(o, 8.5, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.white.withValues(alpha: .85));
      } else {
        canvas.drawCircle(o, 5.5, Paint()..color = const Color(0x22FFFFFF));
      }
    }
    for (var s = 0; s < 4; s++) {
      final a = taken.contains(s) ? 1.0 : .35;
      for (var h = 0; h < 4; h++) {
        canvas.drawCircle(_homeXY(s, h, mySeat), 7, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = _colors[s].withValues(alpha: a));
      }
      for (var m = 0; m < 4; m++) {
        final o = _baseXY(s, m, mySeat);
        canvas.drawCircle(o, 8, Paint()..color = _colors[s].withValues(alpha: .13 * a));
        canvas.drawCircle(o, 8, Paint()..style = PaintingStyle.stroke..color = _colors[s].withValues(alpha: .53 * a));
      }
    }
  }

  @override
  bool shouldRepaint(_BoardPainter o) => o.mySeat != mySeat || o.lastCard != lastCard || o.taken.length != taken.length || !o.taken.containsAll(taken);
}

class JackarooScreen extends StatefulWidget {
  final String roomId;
  const JackarooScreen({super.key, required this.roomId});
  @override
  State<JackarooScreen> createState() => _JackarooScreenState();
}

class _JackarooScreenState extends State<JackarooScreen> with AlwaysDark, SingleTickerProviderStateMixin {
  JGame? _g;
  bool _loaded = false, _busy = false;
  int? _card, _swapFrom;
  int _offset = 0;
  Timer? _clock;
  void Function()? _unTable, _unMine;
  bool _wasMyTurn = false;
  String _turnKey = '';
  late final _pulse = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  late final String _myId = SessionScope.read(context).profile?.id ?? '';

  @override
  void initState() {
    super.initState();
    _load();
    _unTable = Realtime.instance.subscribe(gameTopic(widget.roomId), (body) => _apply(JGame.read(body), keepYou: true));
    _unMine = Realtime.instance.subscribe(myGameQueue, (body) {
      final you = readJYou(body);
      final gid = body is Map ? '${body['gameId'] ?? ''}' : '';
      final cur = _g;
      if (you == null || cur == null || cur.id != gid || !mounted) return;
      setState(() => _g = cur.withYou(you));
      _afterChange();
    });
    _clock = Timer.periodic(const Duration(milliseconds: 250), (_) => mounted && _g?.status == 'PLAYING' ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _clock?.cancel();
    _unTable?.call();
    _unMine?.call();
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final x = await jackarooCurrent(widget.roomId);
      if (!mounted) return;
      setState(() => _loaded = true);
      _apply(x, clearIfNull: true);
    } catch (e) {
      if (!mounted) return;
      showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't load the game.");
      setState(() {
        _loaded = true;
        _g = null;
      });
    }
  }

  void _apply(JGame? g, {bool keepYou = false, bool clearIfNull = false}) {
    if (!mounted) return;
    if (g == null) {
      if (clearIfNull) setState(() => _g = null);
      return;
    }
    final cur = _g;
    if (cur != null && cur.id == g.id && g.version < cur.version) return;
    setState(() {
      _offset = g.serverTime - DateTime.now().millisecondsSinceEpoch;
      _g = keepYou && cur != null && cur.id == g.id ? g.withYou(g.you ?? cur.you) : g;
    });
    _afterChange();
  }

  void _afterChange() {
    final g = _g;
    final mine = g?.you?.myTurn == true;
    if (mine && !_wasMyTurn) HapticFeedback.heavyImpact();
    _wasMyTurn = mine;
    final key = '${g?.id}:${g?.turnUserId}:${g?.version}';
    if (key != _turnKey) {
      _turnKey = key;
      _card = null;
      _swapFrom = null;
    }
  }

  Future<void> _act(Future<JGame?> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _apply(await f(), clearIfNull: true);
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "That didn't work.");
      unawaited(_load());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<JMove> get _legalFor => (_g?.you?.legal ?? const <JMove>[]).where((m) => m.card == _card).toList();

  void _tapMarble(JPlayer p, int k) {
    final g = _g;
    if (g == null || g.you?.myTurn != true || _card == null) return;
    if (p.userId == _myId) {
      final options = _legalFor.where((m) => m.marble == k).toList();
      if (options.isEmpty) return;
      if (options.every((m) => m.action == 'SWAP')) return setState(() => _swapFrom = k);
      if (options.length == 1) {
        _act(() => jackarooPlay(g.id, options.first.index));
        return;
      }
      setState(() => _swapFrom = null);
      return; // several choices (A: 1 or 11): the chips below
    }
    if (_swapFrom != null) {
      final m = _legalFor.where((x) => x.action == 'SWAP' && x.marble == _swapFrom && x.targetSeat == p.seat && x.targetMarble == k).firstOrNull;
      if (m != null) _act(() => jackarooPlay(g.id, m.index));
    }
  }

  void _invite() {
    final code = _g?.code;
    if (code == null) return;
    openChatInviteSheet(context, title: 'Invite to Jackaroo', kind: 'GAME', roomId: widget.roomId, gameId: _g?.id, code: code);
  }

  void _help() => openSheet<void>(context,
      title: 'How to play Jackaroo',
      builder: (_) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Get all your marbles round the board and into your home lane. In 4 players, you win with your teammate (sitting opposite).',
                  style: body(13, color: P.cream.withValues(alpha: .85), height: 1.5)),
              const SizedBox(height: 8),
              for (final t in [
                'A bring a marble out, or move 1 or 11 · K bring out or move 13',
                "Q move 12 · J swap one of your marbles with anyone's",
                '4 moves backwards · other cards move that many',
                'Land on a marble to send it back to its base.',
                'No move possible? Burn a card. Each turn lasts ${_g?.turnSeconds ?? 25} seconds.',
              ])
                Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('•  $t', style: body(13, color: P.cream.withValues(alpha: .85), height: 1.5))),
            ]),
          ));

  int get _turnLeft {
    final e = _g?.turnEndsAt;
    if (e == null) return 0;
    return math.max(0, ((e - (DateTime.now().millisecondsSinceEpoch + _offset)) / 1000).ceil());
  }

  Widget _circle(IconData icon, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(width: 40, height: 40, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .3)), child: Icon(icon, size: 20, color: P.cream.withValues(alpha: .8))),
      );

  @override
  Widget build(BuildContext context) {
    final g = _g;
    final top = MediaQuery.paddingOf(context).top;
    final inGame = g?.players.any((p) => p.userId == _myId) == true;
    final header = Padding(
      padding: EdgeInsets.fromLTRB(12, top + 8, 12, 4),
      child: Row(children: [
        _circle(LucideIcons.chevronLeft, () => Navigator.of(context).maybePop()),
        const SizedBox(width: 8),
        Expanded(child: Text('Jackaroo', style: display(19, weight: FontWeight.w800))),
        if (g != null && g.code != null && g.status != 'FINISHED') ...[
          GestureDetector(
            onTap: _invite,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF7B5CFF), Color(0xFFFF7FA8)]), borderRadius: BorderRadius.circular(99)),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: g.code, style: const TextStyle(fontFamily: 'Courier', letterSpacing: 1.5)),
                const TextSpan(text: ' · Invite'),
              ]), style: body(12, weight: FontWeight.w800, color: Colors.white)),
            ),
          ),
          const SizedBox(width: 6),
        ],
        _circle(LucideIcons.circleQuestionMark, _help),
        if (inGame && g != null && g.status != 'FINISHED') ...[
          const SizedBox(width: 6),
          _circle(LucideIcons.logOut, _busy
              ? null
              : () => _act(() async {
                    final x = await jackarooLeave(g.id);
                    final s = RoomSession.current.value;
                    if (s != null && s.room.id == widget.roomId) unawaited(s.leave());
                    if (mounted) Navigator.of(context).maybePop();
                    return x;
                  })),
        ],
      ]),
    );
    const bg = BoxDecoration(
      gradient: RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [Color(0xFF4A1626), Color(0xFF2A1430), Color(0xFF141018)], stops: [0, .45, 1]),
    );
    if (!_loaded) {
      return Scaffold(backgroundColor: const Color(0xFF1A1018), body: Column(children: [header, const SizedBox(height: 128), const Spinner()]));
    }
    return Scaffold(
      body: Container(
        decoration: bg,
        child: Stack(children: [
          Column(children: [
            header,
            if (g == null) Expanded(child: _noTable()) else ...[
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: _board(g)),
                ),
              ),
              if ((g.last ?? '').isNotEmpty)
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Container(
                    key: ValueKey(g.last),
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99)),
                    child: Text(g.last!, textAlign: TextAlign.center, style: body(12, color: P.cream.withValues(alpha: .85))),
                  ),
                ),
              if (g.status == 'WAITING') _lobby(g),
              const Spacer(),
              if (g.status == 'PLAYING' && g.you != null) _hand(g),
              if (g.status == 'PLAYING' && g.you == null)
                Padding(
                  padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom),
                  child: Text("You're watching. Next game, take a seat!", style: body(12.5, color: P.cream.withValues(alpha: .6))),
                ),
            ],
          ]),
          if (g != null && g.status == 'FINISHED') _result(g),
        ]),
      ),
    );
  }

  Widget _noTable() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AnimatedBuilder(
            animation: _pulse,
            builder: (_, child) => Transform.rotate(angle: math.sin(_pulse.value * 2 * math.pi) * .14, child: child),
            child: const Text('🎲', style: TextStyle(fontSize: 64)),
          ),
          const SizedBox(height: 8),
          Text('Play Jackaroo', style: display(20, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('A card and marble race for 2 or 4 players. Teams sit opposite each other.', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .6))),
          const SizedBox(height: 24),
          GestureDetector(
            onTap: _busy ? null : () => _act(() => jackarooOpen(widget.roomId)),
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 28),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF7B5CFF), Color(0xFFFF7FA8)]),
                borderRadius: BorderRadius.circular(99),
                boxShadow: const [BoxShadow(color: Color(0xCC7B5CFF), blurRadius: 30, offset: Offset(0, 10), spreadRadius: -10)],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(LucideIcons.play, size: 20, color: Colors.white),
                const SizedBox(width: 8),
                Text('Open a table', style: body(15, weight: FontWeight.w800, color: Colors.white)),
              ]),
            ),
          ),
        ]),
      );

  Widget _board(JGame g) {
    final mySeat = g.you?.seat ?? 0;
    final myTurn = g.you?.myTurn == true;
    final legal = _legalFor;
    final taken = {for (final p in g.players) p.seat: p};
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (_, box) {
        final k = box.maxWidth / _size;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: CustomPaint(painter: _BoardPainter(mySeat, taken.keys.toSet(), g.lastCard))),
          for (final p in g.players)
            for (var m = 0; m < p.marbles.length; m++)
              Builder(builder: (_) {
                final o = _marbleXY(p, m, mySeat);
                final mine = p.userId == _myId;
                final playable = myTurn && _card != null && mine && legal.any((x) => x.marble == m);
                final target = myTurn && _swapFrom != null && !mine && legal.any((x) => x.action == 'SWAP' && x.marble == _swapFrom && x.targetSeat == p.seat && x.targetMarble == m);
                final chosen = mine && _swapFrom == m;
                return AnimatedPositioned(
                  key: ValueKey('${p.seat}-$m'),
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeOutBack,
                  left: (o.dx - 16) * k,
                  top: (o.dy - 16) * k,
                  width: 32 * k,
                  height: 32 * k,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _tapMarble(p, m),
                    child: Stack(alignment: Alignment.center, children: [
                      if (playable || target || chosen)
                        AnimatedBuilder(
                          animation: _pulse,
                          builder: (_, _) {
                            final v = math.sin(_pulse.value * math.pi);
                            final r = (12 + 4 * v) * k;
                            return Container(
                              width: r * 2,
                              height: r * 2,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: (target ? Colors.white : const Color(0xFFFFD98A)).withValues(alpha: 1 - .6 * v), width: 2.5 * k),
                              ),
                            );
                          },
                        ),
                      Container(
                        width: 18 * k,
                        height: 18 * k,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: _colors[p.seat], border: Border.all(color: _deep[p.seat], width: 2 * k)),
                        child: Align(
                          alignment: const Alignment(-.45, -.45),
                          child: Container(width: 6.4 * k, height: 6.4 * k, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xCCFFFFFF))),
                        ),
                      ),
                    ]),
                  ),
                );
              }),
          // Player chips around the board: 0 bottom, 1 left, 2 top, 3 right
          for (var s = 0; s < 4; s++) _chip(g, s, taken[s], (s - mySeat + 4) % 4),
        ]);
      }),
    );
  }

  Widget _chip(JGame g, int s, JPlayer? p, int rel) {
    final inGame = g.players.any((x) => x.userId == _myId);
    final turn = p != null && p.userId == g.turnUserId && g.status == 'PLAYING';
    Widget? child;
    if (p != null) {
      child = Opacity(
        opacity: p.left ? .4 : 1,
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [_deep[s], _colors[s]]),
            borderRadius: BorderRadius.circular(99),
            border: turn ? Border.all(color: Colors.white, width: 3) : null,
            boxShadow: [if (turn) BoxShadow(color: _colors[s], blurRadius: 18) else const BoxShadow(color: Colors.black45, blurRadius: 8)],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (p.avatarUrl != null)
              Avatar(url: p.avatarUrl, size: 24)
            else
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .3)),
                child: Text(p.name.isEmpty ? '?' : p.name.substring(0, 1), style: body(11, weight: FontWeight.w700, color: Colors.white)),
              ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 70),
              child: Text(p.userId == _myId ? 'You' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w700, color: Colors.white)),
            ),
            if (g.status == 'PLAYING') ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(99)),
                child: Text('🂠${p.cards}', style: body(11, weight: FontWeight.w700, color: Colors.white)),
              ),
            ],
            if (turn) ...[const SizedBox(width: 4), Text('${_turnLeft}s', style: body(11, weight: FontWeight.w700, color: Colors.white))],
          ]),
        ),
      );
    } else if (g.status == 'WAITING') {
      child = GestureDetector(
        onTap: _busy ? null : () => _act(() => jackarooSit(g.id, s)),
        child: CustomPaint(
          painter: _DashedPill(_colors[s]),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(inGame ? 'Move here' : 'Sit here', style: body(11, weight: FontWeight.w700, color: _colors[s])),
          ),
        ),
      );
    }
    if (child == null) return const SizedBox.shrink();
    return Positioned.fill(
      child: Align(
        alignment: const [Alignment.bottomCenter, Alignment.centerLeft, Alignment.topCenter, Alignment.centerRight][rel],
        child: Padding(padding: const EdgeInsets.all(4), child: child),
      ),
    );
  }

  Widget _lobby(JGame g) {
    final inGame = g.players.any((p) => p.userId == _myId);
    final opener = g.createdBy == _myId;
    Widget pill(String text, VoidCallback? onTap, {Gradient? gradient, Color? color, Color fg = Colors.white}) => GestureDetector(
          onTap: _busy ? null : onTap,
          child: Opacity(
            opacity: _busy || onTap == null ? .5 : 1,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(gradient: gradient, color: color, borderRadius: BorderRadius.circular(99)),
              child: Text(text, style: body(14, weight: FontWeight.w800, color: fg)),
            ),
          ),
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white10)),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(LucideIcons.users, size: 16, color: P.cream),
          const SizedBox(width: 6),
          Text('${g.players.length} / 4 seated · needs 2 or 4', style: body(13)),
        ]),
        const SizedBox(height: 12),
        if (!inGame)
          pill('Take a seat', g.players.length >= 4 ? null : () => _act(() => jackarooSit(g.id)), gradient: const LinearGradient(colors: [Color(0xFF7B5CFF), Color(0xFFFF7FA8)]))
        else if (opener)
          Row(children: [
            Expanded(child: pill('Close table', () => _act(() => jackarooCancel(g.id)), color: Colors.white.withValues(alpha: .1), fg: P.cream)),
            const SizedBox(width: 8),
            Expanded(child: pill('Start', g.players.length == 2 || g.players.length == 4 ? () => _act(() => jackarooStart(g.id)) : null, color: P.gold, fg: P.ink)),
          ])
        else
          Text('Waiting for the host to start…', style: body(12, color: P.cream.withValues(alpha: .6))),
      ]),
    );
  }

  Widget _hand(JGame g) {
    final you = g.you!;
    final myTurn = you.myTurn;
    final tp = g.players.where((p) => p.userId == g.turnUserId).firstOrNull;
    final legal = _legalFor;
    final hint = myTurn
        ? (you.mustBurn
            ? 'No move possible: tap a card to burn it'
            : _card == null
                ? 'Your turn: pick a card'
                : _swapFrom != null
                    ? 'Now tap the marble to swap with'
                    : 'Tap a glowing marble')
        : "${tp?.name ?? '…'}'s turn";
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(text: hint),
            if (myTurn) TextSpan(text: '  ${_turnLeft}s', style: TextStyle(color: P.gold)),
          ]),
          style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8)),
        ),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < you.hand.length; i++)
            Builder(builder: (_) {
              final c = you.hand[i];
              final usable = myTurn && (you.mustBurn || you.legal.any((m) => m.card == i));
              final sel = _card == i;
              final ink = _isRed(c) ? const Color(0xFFD6203D) : const Color(0xFF24131F);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: GestureDetector(
                  onTap: !myTurn || _busy
                      ? null
                      : () {
                          if (you.mustBurn) {
                            _act(() => jackarooBurn(g.id, i));
                            return;
                          }
                          setState(() {
                            _swapFrom = null;
                            _card = sel ? null : i;
                          });
                        },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    transform: Matrix4.translationValues(0, sel ? -14 : 0, 0)..rotateZ((i - 1.5) * 4 * math.pi / 180),
                    transformAlignment: Alignment.bottomCenter,
                    width: 64,
                    height: 92,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Color(0xFFF1ECFF)]),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: sel ? P.gold : usable ? Colors.white.withValues(alpha: .6) : Colors.transparent, width: 2),
                      boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 12, offset: Offset(0, 6))],
                    ),
                    child: Opacity(
                      opacity: sel || usable ? 1 : .6,
                      child: Stack(children: [
                        Text('${_rank(c)}\n${_suit(c)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1, color: ink)),
                        Align(alignment: const Alignment(0, .7), child: Text(_suit(c), style: TextStyle(fontSize: 26, height: 1, color: ink))),
                        if (you.mustBurn && myTurn) const Positioned(right: 0, top: 0, child: Icon(LucideIcons.flame, size: 14, color: Color(0xFFFF7A3D))),
                      ]),
                    ),
                  ),
                ),
              );
            }),
        ]),
        // Choices when a card and marble allow more than one move (Ace 1 or 11, swaps)
        if (myTurn && _card != null && legal.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
              for (final m in legal.where((m) => m.action != 'SWAP' || _swapFrom == null || m.marble == _swapFrom).take(8))
                GestureDetector(
                  onTap: _busy ? null : () => _act(() => jackarooPlay(g.id, m.index)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: _colors[you.seat.clamp(0, 3)])),
                      const SizedBox(width: 4),
                      Text('${m.marble + 1}: ${m.label}', style: body(11, weight: FontWeight.w700)),
                    ]),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }

  Widget _result(JGame g) {
    final won = g.winners.contains(_myId);
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: .6),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        alignment: Alignment.center,
        child: Stack(alignment: Alignment.center, children: [
          if (won) const Positioned.fill(child: IgnorePointer(child: _EmojiRain())),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: .8, end: 1),
            duration: const Duration(milliseconds: 400),
            curve: Curves.elasticOut,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 320),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A1E34), Color(0xFF24131F)]),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: P.gold.withValues(alpha: .5)),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.crown, size: 48, color: P.gold),
                const SizedBox(height: 8),
                Text(won ? 'You won!' : 'Game over', style: display(22, weight: FontWeight.w800)),
                if ((g.last ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(g.last!, textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .7)))),
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                        child: Text('Back to room', style: body(13.5, weight: FontWeight.w700)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GestureDetector(
                      onTap: _busy ? null : () => _act(() => jackarooOpen(widget.roomId)),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                        child: Text('New table', style: body(14, weight: FontWeight.w800, color: P.ink)),
                      ),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _DashedPill extends CustomPainter {
  final Color color;
  _DashedPill(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2)));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), p);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedPill o) => o.color != color;
}

class _EmojiRain extends StatefulWidget {
  const _EmojiRain();
  @override
  State<_EmojiRain> createState() => _EmojiRainState();
}

class _EmojiRainState extends State<_EmojiRain> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4000))..forward();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) => AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Stack(children: [
            for (var i = 0; i < 24; i++)
              Builder(builder: (_) {
                final delay = (i % 8) * .1 / 4;
                final dur = (2.4 + (i % 5) * .3) / 4;
                final t = ((_c.value - delay) / dur).clamp(0.0, 1.0);
                return Positioned(
                  left: ((i * 41) % 100) / 100 * box.maxWidth,
                  top: -40 + t * t * (box.maxHeight + 80),
                  child: Transform.rotate(angle: t * 2 * math.pi, child: Text(const ['🎉', '✨', '🏆', '🎊'][i % 4], style: const TextStyle(fontSize: 18))),
                );
              }),
          ]),
        ),
      );
}
