/// Ludo at a room's table (components/games/ludo/LudoScreen.tsx and LudoBoard.tsx): the table lobby (stake, sit,
/// start, invite), the board turned so your colour is bottom left with tokens that hop square by square, the server
/// dice, table chat, emotes and the room's voice.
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
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast, confirmDialog;
import 'package:panchayat/shared/invites/invites.dart' show openChatInviteSheet;

/* ---------------- board geometry (15 × 15 grid) ---------------- */

typedef Pt = (double, double);

final List<(int, int)> ludoLoop = () {
  final p = <(int, int)>[];
  for (var c = 0; c <= 5; c++) {
    p.add((c, 6));
  }
  for (var r = 5; r >= 0; r--) {
    p.add((6, r));
  }
  p.addAll(const [(7, 0), (8, 0)]);
  for (var r = 1; r <= 5; r++) {
    p.add((8, r));
  }
  for (var c = 9; c <= 14; c++) {
    p.add((c, 6));
  }
  p.addAll(const [(14, 7), (14, 8)]);
  for (var c = 13; c >= 9; c--) {
    p.add((c, 8));
  }
  for (var r = 9; r <= 14; r++) {
    p.add((8, r));
  }
  p.addAll(const [(7, 14), (6, 14)]);
  for (var r = 13; r >= 9; r--) {
    p.add((6, r));
  }
  for (var c = 5; c >= 0; c--) {
    p.add((c, 8));
  }
  p.add((0, 7));
  return p;
}();

const ludoStartCells = [1, 14, 27, 40];
const ludoSafe = {1, 14, 27, 40, 9, 22, 35, 48};
const ludoLanes = [
  [(1, 7), (2, 7), (3, 7), (4, 7), (5, 7)],
  [(7, 1), (7, 2), (7, 3), (7, 4), (7, 5)],
  [(13, 7), (12, 7), (11, 7), (10, 7), (9, 7)],
  [(7, 13), (7, 12), (7, 11), (7, 10), (7, 9)],
];
const _finishAt = <Pt>[(6.35, 7), (7, 6.35), (7.65, 7), (7, 7.65)];
const _yard = [(0, 0), (9, 0), (9, 9), (0, 9)];
const _yardSpots = <Pt>[(1.9, 1.9), (4.1, 1.9), (1.9, 4.1), (4.1, 4.1)];

Pt ludoCellOf(int seat, int pos, int token) {
  if (pos < 0) {
    final (yc, yr) = _yard[seat];
    final (sx, sy) = _yardSpots[token];
    return (yc + sx, yr + sy);
  }
  if (pos >= 56) {
    final (fx, fy) = _finishAt[seat];
    return (fx + .5, fy + .5);
  }
  if (pos >= 51) {
    final (c, r) = ludoLanes[seat][pos - 51];
    return (c + .5, r + .5);
  }
  final (c, r) = ludoLoop[(ludoStartCells[seat] + pos) % 52];
  return (c + .5, r + .5);
}

List<Pt> _pathOf(int seat, int token, int from, int to) {
  if (from < 0) return [ludoCellOf(seat, 0, token)];
  return [for (var p = from + 1; p <= to; p++) ludoCellOf(seat, p, token)];
}

typedef SeatColor = ({String name, Color main, Color dark, Color light, Color glow});

const ludoColors = <SeatColor>[
  (name: 'Red', main: Color(0xFFFF4D6D), dark: Color(0xFFB3123A), light: Color(0xFFFFD1DA), glow: Color(0xA6FF4D6D)),
  (name: 'Green', main: Color(0xFF2EE59D), dark: Color(0xFF0B8F5C), light: Color(0xFFC9FFE8), glow: Color(0x992EE59D)),
  (name: 'Yellow', main: Color(0xFFFFD23F), dark: Color(0xFFC48A00), light: Color(0xFFFFF3C4), glow: Color(0x99FFD23F)),
  (name: 'Blue', main: Color(0xFF4CC9F0), dark: Color(0xFF1565C0), light: Color(0xFFD2F3FF), glow: Color(0x994CC9F0)),
];

/// Quarter turns (clockwise) that put `seat` at the bottom left (seat 3's corner).
int ludoTurnsFor(int seat) => (3 - seat + 4) % 4;

/// A grid point turned around the centre by the board's quarter turns.
Pt _turn(Pt p, int q) {
  var (x, y) = p;
  for (var i = 0; i < q; i++) {
    (x, y) = (15 - y, x);
  }
  return (x, y);
}

/// "you" from a table update (the topic doesn't carry it).
LudoYou? ludoRecompute(LudoGame g, String myId) {
  final p = g.players.where((x) => x.userId == myId).firstOrNull;
  if (p == null) return null;
  final myTurn = g.status == 'PLAYING' && g.turnUserId == myId;
  final movable = <int>[];
  if (myTurn && g.phase == 'MOVE') {
    for (var t = 0; t < p.tokens.length; t++) {
      final pos = p.tokens[t];
      if (pos == 56) continue;
      if (pos == -1) {
        if (g.dice == 6) movable.add(t);
      } else if (pos + g.dice <= 56) {
        movable.add(t);
      }
    }
  }
  return (seat: p.seat, myTurn: myTurn, canRoll: myTurn && g.phase == 'ROLL', movable: movable);
}

/* ---------------- the board ---------------- */

class _BoardPainter extends CustomPainter {
  final Set<int> seats;
  final int q;
  _BoardPainter(this.seats, this.q);

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 15;
    final bg = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(.9 * u));
    canvas.drawRRect(
        bg, Paint()..shader = const RadialGradient(center: Alignment(0, -.1), radius: .75, colors: [Color(0xFF3A1A4A), Color(0xFF140C1F)]).createShader(Offset.zero & size));
    canvas.drawRRect(bg, Paint()..style = PaintingStyle.stroke..strokeWidth = .08 * u..color = const Color(0x73E7BC72));

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(q * math.pi / 2);
    canvas.translate(-size.width / 2, -size.height / 2);

    // Yards
    for (var s = 0; s < 4; s++) {
      final (c, r) = _yard[s];
      final a = seats.contains(s) ? 1.0 : .35;
      final c1 = ludoColors[s];
      final outer = Rect.fromLTWH((c + .15) * u, (r + .15) * u, 5.7 * u, 5.7 * u);
      canvas.drawRRect(
          RRect.fromRectAndRadius(outer, Radius.circular(.8 * u)),
          Paint()
            ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c1.main.withValues(alpha: a), c1.dark.withValues(alpha: a)])
                .createShader(outer));
      final inner = RRect.fromRectAndRadius(Rect.fromLTWH((c + .85) * u, (r + .85) * u, 4.3 * u, 4.3 * u), Radius.circular(.6 * u));
      canvas.drawRRect(inner, Paint()..color = const Color(0x8C0F0818));
      canvas.drawRRect(inner, Paint()..style = PaintingStyle.stroke..strokeWidth = .05 * u..color = Colors.white.withValues(alpha: .18 * a));
      for (final (sx, sy) in _yardSpots) {
        final o = Offset((c + sx) * u, (r + sy) * u);
        canvas.drawCircle(o, .55 * u, Paint()..color = Colors.white.withValues(alpha: .08));
        canvas.drawCircle(o, .55 * u, Paint()..style = PaintingStyle.stroke..strokeWidth = .07 * u..color = c1.main.withValues(alpha: a));
      }
    }

    void cell(int c, int r, Color fill, Color stroke) {
      final rr = RRect.fromRectAndRadius(Rect.fromLTWH((c + .06) * u, (r + .06) * u, .88 * u, .88 * u), Radius.circular(.18 * u));
      canvas.drawRRect(rr, Paint()..color = fill);
      canvas.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = .03 * u..color = stroke);
    }

    for (var i = 0; i < ludoLoop.length; i++) {
      final (c, r) = ludoLoop[i];
      final so = ludoStartCells.indexOf(i);
      cell(c, r, so >= 0 ? ludoColors[so].main : Colors.white.withValues(alpha: .07), Colors.white.withValues(alpha: .08));
      if (ludoSafe.contains(i) && so < 0) {
        final path = Path();
        for (var k = 0; k < 10; k++) {
          final rad = (k.isEven ? .32 : .14) * u;
          final ang = math.pi / 5 * k - math.pi / 2;
          final o = Offset((c + .5) * u + rad * math.cos(ang), (r + .5) * u + rad * math.sin(ang));
          k == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
        }
        canvas.drawPath(path..close(), Paint()..color = P.gold.withValues(alpha: .9));
      }
    }
    for (var s = 0; s < 4; s++) {
      for (final (c, r) in ludoLanes[s]) {
        cell(c, r, ludoColors[s].main, Colors.white.withValues(alpha: .25));
      }
    }
    // Centre
    void tri(List<Pt> pts, Color c) {
      final path = Path()..moveTo(pts[0].$1 * u, pts[0].$2 * u);
      for (final p in pts.skip(1)) {
        path.lineTo(p.$1 * u, p.$2 * u);
      }
      canvas.drawPath(path..close(), Paint()..color = c);
    }

    tri(const [(6, 6), (7.5, 7.5), (6, 9)], ludoColors[0].main);
    tri(const [(6, 6), (7.5, 7.5), (9, 6)], ludoColors[1].main);
    tri(const [(9, 6), (7.5, 7.5), (9, 9)], ludoColors[2].main);
    tri(const [(6, 9), (7.5, 7.5), (9, 9)], ludoColors[3].main);
    canvas.restore();
    final mid = Offset(7.5 * u, 7.5 * u);
    canvas.drawCircle(mid, .55 * u, Paint()..color = const Color(0xFF140C1F));
    canvas.drawCircle(mid, .55 * u, Paint()..style = PaintingStyle.stroke..strokeWidth = .06 * u..color = P.gold);
    final tp = TextPainter(text: TextSpan(text: '🏠', style: TextStyle(fontSize: .6 * u)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, mid - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_BoardPainter old) => old.q != q || old.seats.length != seats.length || !old.seats.containsAll(seats);
}

class LudoBoard extends StatefulWidget {
  final LudoGame g;
  final int mySeat;
  final List<int> highlight;
  final ValueChanged<int> onToken;
  const LudoBoard({super.key, required this.g, required this.mySeat, required this.highlight, required this.onToken});
  @override
  State<LudoBoard> createState() => _LudoBoardState();
}

class _LudoBoardState extends State<LudoBoard> with TickerProviderStateMixin {
  final _prev = <String, int>{};
  String? _hopKey;
  List<Pt> _hop = const [];
  late final _hopCtl = AnimationController(vsync: this);
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void initState() {
    super.initState();
    _remember(widget.g);
  }

  void _remember(LudoGame g) {
    for (final p in g.players) {
      for (var t = 0; t < p.tokens.length; t++) {
        _prev['${p.seat}-$t'] = p.tokens[t];
      }
    }
  }

  @override
  void didUpdateWidget(LudoBoard old) {
    super.didUpdateWidget(old);
    if (old.g.version == widget.g.version && old.g.id == widget.g.id) return;
    final lm = widget.g.lastMove;
    String? key;
    List<Pt> hop = const [];
    for (final p in widget.g.players) {
      for (var t = 0; t < p.tokens.length; t++) {
        final k = '${p.seat}-$t';
        final before = _prev[k];
        final pos = p.tokens[t];
        if (before != null && before != pos && lm != null && lm.seat == p.seat && lm.token == t && pos >= 0) {
          key = k;
          hop = [ludoCellOf(p.seat, before, t), ..._pathOf(p.seat, t, before, pos)];
        }
      }
    }
    _remember(widget.g);
    if (key != null && hop.length > 1) {
      _hopKey = key;
      _hop = hop;
      _hopCtl.duration = Duration(milliseconds: 110 * (hop.length - 1));
      _hopCtl.forward(from: 0).whenComplete(() {
        if (mounted) setState(() => _hopKey = null);
      });
    }
  }

  @override
  void dispose() {
    _hopCtl.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Pt _along(double t) {
    final n = _hop.length - 1;
    final f = (t * n).clamp(0.0, n.toDouble());
    final i = f.floor().clamp(0, n - 1);
    final k = f - i;
    final a = _hop[i], b = _hop[i + 1];
    return (a.$1 + (b.$1 - a.$1) * k, a.$2 + (b.$2 - a.$2) * k);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final q = ludoTurnsFor(widget.mySeat);
    final seats = {for (final p in g.players) p.seat};
    // Tokens sharing a square spread out a little
    final groups = <String, List<String>>{};
    final list = <({String key, int seat, int t, int pos, Pt at})>[];
    for (final p in g.players) {
      if (p.left) continue;
      for (var t = 0; t < p.tokens.length; t++) {
        final at = ludoCellOf(p.seat, p.tokens[t], t);
        final k = '${at.$1.toStringAsFixed(2)}:${at.$2.toStringAsFixed(2)}';
        (groups[k] ??= []).add('${p.seat}-$t');
        list.add((key: '${p.seat}-$t', seat: p.seat, t: t, pos: p.tokens[t], at: at));
      }
    }
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (context, box) {
        final u = box.maxWidth / 15;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(.9 * u), boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 40, offset: Offset(0, 18))]),
              child: CustomPaint(painter: _BoardPainter(seats, q)),
            ),
          ),
          for (final tk in list)
            Builder(builder: (_) {
              final grp = groups['${tk.at.$1.toStringAsFixed(2)}:${tk.at.$2.toStringAsFixed(2)}'] ?? const [];
              final i = grp.indexOf(tk.key);
              final shared = grp.length > 1 && tk.pos >= 0;
              final off = shared ? .18 : 0.0;
              final ang = 2 * math.pi * i / math.max(grp.length, 1);
              final base = (tk.at.$1 + off * math.cos(ang), tk.at.$2 + off * math.sin(ang));
              final can = tk.seat == widget.mySeat && widget.highlight.contains(tk.t);
              final hopping = _hopKey == tk.key;
              final token = _Token(seat: tk.seat, u: u, scale: shared ? .78 : 1, glow: can, pulse: _pulse);
              final tap = GestureDetector(behavior: HitTestBehavior.opaque, onTap: can ? () => widget.onToken(tk.t) : null, child: token);
              if (hopping) {
                return AnimatedBuilder(
                  animation: _hopCtl,
                  builder: (_, child) {
                    final (x, y) = _turn(_along(_hopCtl.value), q);
                    final lift = math.sin((_hopCtl.value * (_hop.length - 1)) % 1 * math.pi) * .25;
                    return Positioned(left: (x - .7) * u, top: (y - .7 - lift) * u, width: 1.4 * u, height: 1.4 * u, child: child!);
                  },
                  child: tap,
                );
              }
              final (x, y) = _turn(base, q);
              return AnimatedPositioned(
                key: ValueKey(tk.key),
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutBack,
                left: (x - .7) * u,
                top: (y - .7) * u,
                width: 1.4 * u,
                height: 1.4 * u,
                child: tap,
              );
            }),
        ]);
      }),
    );
  }
}

class _Token extends StatelessWidget {
  final int seat;
  final double u, scale;
  final bool glow;
  final Animation<double> pulse;
  const _Token({required this.seat, required this.u, required this.scale, required this.glow, required this.pulse});
  @override
  Widget build(BuildContext context) {
    final c = ludoColors[seat];
    final r = .36 * u * scale;
    return Stack(alignment: Alignment.center, children: [
      if (glow)
        AnimatedBuilder(
          animation: pulse,
          builder: (_, _) {
            final k = math.sin(pulse.value * math.pi);
            final rr = (.45 + .17 * k) * u;
            return Container(
              width: rr * 2,
              height: rr * 2,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 1 - .6 * k), width: .07 * u)),
            );
          },
        ),
      Transform.translate(
        offset: Offset(0, .3 * u * scale),
        child: Container(width: .66 * u * scale, height: .2 * u * scale, decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(99))),
      ),
      Container(
        width: r * 2,
        height: r * 2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(center: const Alignment(-.3, -.4), radius: .7, colors: [c.light, c.main, c.dark], stops: const [0, .45, 1]),
          border: Border.all(color: Colors.white, width: .06 * u),
        ),
        alignment: Alignment.center,
        child: Container(width: .32 * u * scale, height: .32 * u * scale, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .85))),
      ),
    ]);
  }
}

/// A 3D-looking dice with pips; shakes while rolling.
class LudoDice extends StatefulWidget {
  final int value;
  final bool rolling;
  final Color color;
  final double size;
  final VoidCallback? onTap;
  const LudoDice({super.key, required this.value, required this.rolling, required this.color, this.size = 64, this.onTap});
  @override
  State<LudoDice> createState() => _LudoDiceState();
}

class _LudoDiceState extends State<LudoDice> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  Timer? _faces;
  int _face = 1;
  bool _down = false;

  @override
  void initState() {
    super.initState();
    _face = widget.value == 0 ? 1 : widget.value;
    _sync();
  }

  @override
  void didUpdateWidget(LudoDice old) {
    super.didUpdateWidget(old);
    if (old.rolling != widget.rolling || old.value != widget.value) _sync();
  }

  void _sync() {
    _faces?.cancel();
    if (widget.rolling) {
      _spin.repeat();
      final r = math.Random();
      _faces = Timer.periodic(const Duration(milliseconds: 70), (_) => setState(() => _face = 1 + r.nextInt(6)));
    } else {
      _spin.stop();
      _spin.value = 0;
      setState(() => _face = widget.value == 0 ? 1 : widget.value);
    }
  }

  @override
  void dispose() {
    _faces?.cancel();
    _spin.dispose();
    super.dispose();
  }

  static const _pips = {
    1: [(50.0, 50.0)],
    2: [(28.0, 28.0), (72.0, 72.0)],
    3: [(28.0, 28.0), (50.0, 50.0), (72.0, 72.0)],
    4: [(28.0, 28.0), (72.0, 28.0), (28.0, 72.0), (72.0, 72.0)],
    5: [(28.0, 28.0), (72.0, 28.0), (50.0, 50.0), (28.0, 72.0), (72.0, 72.0)],
    6: [(28.0, 26.0), (72.0, 26.0), (28.0, 50.0), (72.0, 50.0), (28.0, 74.0), (72.0, 74.0)],
  };

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return GestureDetector(
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? .88 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedBuilder(
          animation: _spin,
          builder: (_, child) => Transform.rotate(
            angle: _spin.value * 2 * math.pi,
            child: Transform.scale(scale: widget.rolling ? 1 + .1 * math.sin(_spin.value * 4 * math.pi).abs() : 1, child: child),
          ),
          child: SizedBox(
            width: s,
            height: s,
            child: Stack(children: [
              Positioned(
                left: .06 * s,
                top: .10 * s,
                width: .88 * s,
                height: .86 * s,
                child: Container(decoration: BoxDecoration(color: const Color(0xFFB9B0CC), borderRadius: BorderRadius.circular(.2 * s))),
              ),
              Positioned(
                left: .06 * s,
                top: .04 * s,
                width: .88 * s,
                height: .86 * s,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white, Color(0xFFE9E3F5)]),
                    borderRadius: BorderRadius.circular(.2 * s),
                    boxShadow: [BoxShadow(color: widget.color, blurRadius: 14, offset: const Offset(0, 8))],
                  ),
                ),
              ),
              for (final (x, y) in _pips[_face] ?? _pips[1]!)
                Positioned(
                  left: (x / 100) * s - (_face == 1 ? .11 : .085) * s,
                  top: ((y - 3) / 100) * s - (_face == 1 ? .11 : .085) * s,
                  child: Container(
                    width: (_face == 1 ? .22 : .17) * s,
                    height: (_face == 1 ? .22 : .17) * s,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: _face == 1 ? const Color(0xFFFF3B5C) : const Color(0xFF2A1838)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/* ---------------- the table ---------------- */

const _bg = BoxDecoration(
  gradient: RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [Color(0xFF4A1626), Color(0xFF2A1430), Color(0xFF141018)], stops: [0, .45, 1]),
);

class LudoScreen extends StatefulWidget {
  final String roomId;
  const LudoScreen({super.key, required this.roomId});
  @override
  State<LudoScreen> createState() => _LudoScreenState();
}

class _LudoScreenState extends State<LudoScreen> with AlwaysDark {
  LudoGame? _g;
  bool _loaded = false, _busy = false, _rolling = false, _emotes = false;
  int _stake = 0;
  final _chat = <LudoChat>[];
  final _bursts = <LudoChat>[];
  final _seen = <String>{};
  final _draft = TextEditingController();
  int _offset = 0;
  int? _lastRolls;
  bool _wasMyTurn = false;
  Timer? _clock;
  void Function()? _unRoom, _unTable, _unChat;
  String? _subscribedId;
  late final String _myId = SessionScope.read(context).profile?.id ?? '';

  @override
  void initState() {
    super.initState();
    _load();
    _unRoom = Realtime.instance.subscribe(gameTopic(widget.roomId), (body) {
      final x = LudoGame.read(body);
      if (x != null) _apply(x);
    });
    _clock = Timer.periodic(const Duration(milliseconds: 500), (_) => mounted && _g?.status == 'PLAYING' ? setState(() {}) : null);
    RoomSession.current.addListener(_voice);
  }

  @override
  void dispose() {
    _clock?.cancel();
    _unRoom?.call();
    _unTable?.call();
    _unChat?.call();
    _draft.dispose();
    RoomSession.current.removeListener(_voice);
    RoomSession.current.value?.removeListener(_voice);
    super.dispose();
  }

  RoomSession? _voiceSession;
  void _voice() {
    final s = RoomSession.current.value;
    if (s != _voiceSession) {
      _voiceSession?.removeListener(_voice);
      _voiceSession = s;
      s?.addListener(_voice);
    }
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final x = await ludoCurrent(widget.roomId);
      if (!mounted) return;
      _set(x);
    } catch (e) {
      if (!mounted) return;
      showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't load the table.");
      _set(null);
    }
    _voice();
  }

  void _set(LudoGame? x) {
    setState(() {
      _loaded = true;
      if (x != null) _offset = x.serverTime - DateTime.now().millisecondsSinceEpoch;
      _g = x;
    });
    _afterChange();
  }

  void _apply(LudoGame x) {
    if (!mounted) return;
    final cur = _g;
    if (cur != null && cur.id == x.id && x.version < cur.version) return;
    final next = cur != null && cur.id == x.id && x.you == null ? x.withYou(ludoRecompute(x, _myId)) : x;
    _set(next);
  }

  void _afterChange() {
    final g = _g;
    if (g == null) return;
    // Table + chat topics for this game
    if (_subscribedId != g.id) {
      _unTable?.call();
      _unChat?.call();
      _subscribedId = g.id;
      _unTable = Realtime.instance.subscribe(ludoTopic(g.id), (body) {
        final x = LudoGame.read(body);
        if (x != null) _apply(x);
      });
      _unChat = Realtime.instance.subscribe(ludoChatTopic(g.id), (body) => _showChat(readLudoChat(body)));
    }
    // Dice roll animation whenever a new roll happens
    if (_lastRolls != null && g.rolls > _lastRolls!) {
      setState(() => _rolling = true);
      Future.delayed(const Duration(milliseconds: 650), () => mounted ? setState(() => _rolling = false) : null);
    }
    _lastRolls = g.rolls;
    // Your turn: a buzz
    final mine = g.you?.myTurn == true;
    if (mine && !_wasMyTurn) HapticFeedback.heavyImpact();
    _wasMyTurn = mine;
    if (g.status == 'FINISHED' && g.winner == _myId && g.pot > 0) SessionScope.read(context).refreshCoins();
  }

  void _showChat(LudoChat? m) {
    if (m == null || !mounted || _seen.contains(m.id)) return;
    _seen.add(m.id);
    setState(() {
      _chat.add(m);
      if (_chat.length > 30) _chat.removeAt(0);
      if (m.emote != null) _bursts.add(m);
    });
    if (m.emote != null) {
      Future.delayed(const Duration(milliseconds: 2200), () => mounted ? setState(() => _bursts.remove(m)) : null);
    }
  }

  Future<void> _act(Future<LudoGame?> Function() fn) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final x = await fn();
      if (x != null && mounted) _set(x);
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "That didn't work.");
      unawaited(_load());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send({String? text, String? emote}) async {
    final g = _g;
    if (g == null) return;
    try {
      _showChat(await ludoSendChat(g.id, text: text, emote: emote));
      _draft.clear();
      setState(() => _emotes = false);
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't send.");
    }
  }

  void _invite() {
    final code = _g?.code;
    if (code == null) return;
    openChatInviteSheet(context, title: 'Invite to Ludo', kind: 'GAME', roomId: widget.roomId, gameId: _g?.id, code: code);
  }

  Future<void> _leave() async {
    final g = _g;
    if (g == null) return;
    if (g.status == 'PLAYING' && !await confirmDialog(context, 'Leave the game?', g.pot > 0 ? 'You lose your stake.' : 'The game goes on without you.', 'Leave')) return;
    await _act(() async {
      final x = await ludoLeave(g.id);
      final s = RoomSession.current.value;
      if (s != null && s.room.id == widget.roomId) unawaited(s.leave());
      if (mounted) Navigator.of(context).maybePop();
      return x;
    });
  }

  Future<void> _talk() async {
    final s = RoomSession.current.value;
    if (s == null || s.room.id != widget.roomId) return showToast(context, "Voice works when you're in the table's room.");
    if (!s.onSeat) {
      final free = s.state?.seats.indexOf(null) ?? -1;
      if (free < 0) return showToast(context, 'No free seat in the room to talk from.');
      final r = await s.takeSeat(free);
      if (r != null && mounted) showToast(context, r);
      return;
    }
    final r = await s.toggleMic();
    if (r != null && mounted) showToast(context, r);
  }

  void _help() {
    final g = _g;
    openSheet<void>(context,
        title: 'How to play Ludo',
        builder: (_) => Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final t in [
                  '🎲 Tap the dice on your turn. You need a 6 to bring a token out.',
                  '➡️ Tap a glowing token to move it by the dice.',
                  "✂️ Land on someone's token to send it home. Stars and coloured start squares are safe.",
                  '🔁 A 6, a cut or bringing a token home gives you another roll. Three 6s in a row lose the turn.',
                  '🏠 Get all 4 tokens home first to win${(g?.stake ?? 0) > 0 ? ' the pot' : ''}. You need the exact number to finish.',
                  '⏱ ${g?.turnSeconds ?? 20}s per step. If time runs out the game plays for you.',
                ])
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: body(13.5, color: P.cream.withValues(alpha: .85), height: 1.5))),
              ]),
            ));
  }

  Widget _round(IconData icon, VoidCallback onTap, {String? label}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .35)),
          child: Icon(icon, size: 20, color: P.cream, semanticLabel: label),
        ),
      );

  Widget _header() {
    final g = _g;
    final me = g?.players.any((p) => p.userId == _myId) == true;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, MediaQuery.paddingOf(context).top + 8, 12, 0),
      child: Row(children: [
        GestureDetector(
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .35)),
            child: Icon(LucideIcons.chevronLeft, color: P.cream, size: 24),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ShaderMask(
            shaderCallback: (r) => LinearGradient(colors: [Color(0xFFFFF1C9), P.gold, Color(0xFFFFB37A)]).createShader(r),
            child: Text('Ludo', style: display(22, weight: FontWeight.w800, color: Colors.white)),
          ),
        ),
        if (g != null && g.code != null && (g.status == 'WAITING' || g.status == 'PLAYING')) ...[
          GestureDetector(
            onTap: _invite,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF7B5CFF), Color(0xFFFF7FA8)]), borderRadius: BorderRadius.circular(99)),
              alignment: Alignment.center,
              child: Text.rich(TextSpan(children: [
                TextSpan(text: g.code, style: const TextStyle(fontFamily: 'Courier', letterSpacing: 1.5)),
                const TextSpan(text: ' · Invite'),
              ]), style: body(12, weight: FontWeight.w800, color: Colors.white)),
            ),
          ),
          const SizedBox(width: 6),
        ],
        _round(LucideIcons.circleQuestionMark, _help, label: 'How to play'),
        if (me) ...[const SizedBox(width: 6), _round(LucideIcons.logOut, _leave, label: 'Leave the table')],
      ]),
    );
  }

  Widget _grad(String text, VoidCallback? onTap, {double h = 44, double radius = 12}) => GestureDetector(
        onTap: _busy ? null : onTap,
        child: Opacity(
          opacity: _busy || onTap == null ? .5 : 1,
          child: Container(
            height: h,
            alignment: Alignment.center,
            decoration: BoxDecoration(gradient: LinearGradient(colors: [P.coral, P.gold]), borderRadius: BorderRadius.circular(radius)),
            child: Text(text, style: body(14, weight: FontWeight.w800, color: Colors.white)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final g = _g;
    if (!_loaded) {
      return Scaffold(body: Container(decoration: _bg, child: Column(children: [_header(), const SizedBox(height: 128), const Spinner()])));
    }
    if (g == null || g.status == 'CANCELLED' || (g.status == 'FINISHED' && !g.players.any((p) => p.userId == _myId))) {
      return Scaffold(body: Container(decoration: _bg, child: ListView(padding: EdgeInsets.zero, children: [_header(), _openCard()])));
    }
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: _bg,
        child: Stack(children: [
          Column(children: [
            _header(),
            _status(g),
            const SizedBox(height: 8),
            Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: _boardWithPlayers(g)))),
            const SizedBox(height: 8),
            _actions(g),
            const Spacer(),
            _chatFeed(),
            _composer(),
          ]),
          if (g.status == 'FINISHED') _winner(g),
        ]),
      ),
    );
  }

  Widget _openCard() => Container(
        margin: const EdgeInsets.fromLTRB(16, 24, 16, 40),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(24), border: Border.all(color: P.gold.withValues(alpha: .2))),
        child: Column(children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (final c in ludoColors)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: 20,
                height: 20,
                decoration: BoxDecoration(shape: BoxShape.circle, color: c.main, boxShadow: [BoxShadow(color: c.glow, blurRadius: 12)]),
              ),
          ]),
          const SizedBox(height: 12),
          Text('Open a Ludo table', style: display(20, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('2 to 4 players. Everyone puts in the stake when the game starts; the winner takes the whole pot.', textAlign: TextAlign.center, style: body(12.5, color: P.cream.withValues(alpha: .7))),
          const SizedBox(height: 16),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            for (final v in ludoStakes)
              GestureDetector(
                onTap: () => setState(() => _stake = v),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: _stake == v ? P.gold : Colors.white.withValues(alpha: .05),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: _stake == v ? P.gold : Colors.white10),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (v > 0) ...[const CoinIcon(size: 14), const SizedBox(width: 4)],
                    Text(v == 0 ? 'Free' : inr(v), style: body(13, weight: FontWeight.w700, color: _stake == v ? P.ink : P.cream)),
                  ]),
                ),
              ),
          ]),
          const SizedBox(height: 20),
          _grad('Open table', () => _act(() => ludoOpen(widget.roomId, _stake)), h: 48, radius: 16),
        ]),
      );

  Widget _status(LudoGame g) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Row(children: [
          Expanded(child: Text(g.last, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, color: P.cream.withValues(alpha: .75)))),
          if (g.pot > 0 || g.stake > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .3))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const CoinIcon(size: 14),
                const SizedBox(width: 4),
                Text('${inr(g.pot > 0 ? g.pot : g.stake * g.players.length)} pot', style: body(12, weight: FontWeight.w700, color: P.gold)),
              ]),
            ),
        ]),
      );

  int get _left {
    final e = _g?.turnEndsAt;
    if (e == null) return 0;
    return math.max(0, ((e - (DateTime.now().millisecondsSinceEpoch + _offset)) / 1000).ceil());
  }

  Widget _boardWithPlayers(LudoGame g) {
    final mySeat = g.you?.seat ?? 3;
    final q = ludoTurnsFor(mySeat);
    final speaking = RoomSession.current.value?.speaking ?? const <String>{};
    return Stack(children: [
      LudoBoard(
        g: g,
        mySeat: mySeat,
        highlight: g.you?.movable ?? const [],
        onToken: (t) {
          if (g.you?.myTurn == true) _act(() => ludoMove(g.id, t));
        },
      ),
      for (final p in g.players)
        Builder(builder: (_) {
          final c = ludoColors[p.seat];
          final turn = g.turnUserId == p.userId && g.status == 'PLAYING';
          // Screen corner: seats 0..3 unturned are tl, tr, br, bl
          final corner = (p.seat + q) % 4;
          final burst = _bursts.where((b) => b.userId == p.userId).lastOrNull;
          return Positioned.fill(
            child: IgnorePointer(
              child: Align(
                alignment: const [Alignment.topLeft, Alignment.topRight, Alignment.bottomRight, Alignment.bottomLeft][corner],
                child: FractionallySizedBox(
                  widthFactor: .34,
                  heightFactor: .34,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                      if (turn)
                        SizedBox(
                          width: 52,
                          height: 52,
                          child: CircularProgressIndicator(
                            value: g.turnSeconds == 0 ? 0 : _left / g.turnSeconds,
                            strokeWidth: 3,
                            color: c.main,
                            backgroundColor: Colors.white.withValues(alpha: .15),
                            strokeCap: StrokeCap.round,
                          ),
                        ),
                      Opacity(
                        opacity: p.left ? .3 : 1,
                        child: Container(
                          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.main, width: 3)),
                          child: p.avatarUrl != null
                              ? Avatar(url: p.avatarUrl, size: 40)
                              : Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: c.main),
                                  child: Text(p.name.isEmpty ? '?' : p.name.substring(0, 1).toUpperCase(), style: display(17, weight: FontWeight.w700, color: Colors.white)),
                                ),
                        ),
                      ),
                      if (speaking.contains(p.userId))
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(width: 12, height: 12, decoration: BoxDecoration(shape: BoxShape.circle, color: P.speak, border: Border.all(color: P.ink, width: 2))),
                        ),
                      if (burst != null)
                        Positioned(
                          top: -30,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(burst.id),
                            tween: Tween(begin: .01, end: 1),
                            duration: const Duration(milliseconds: 400),
                            curve: Curves.easeOutBack,
                            builder: (_, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.scale(scale: v * 1.6, child: child)),
                            child: Text(burst.emote ?? '', style: const TextStyle(fontSize: 22)),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(99)),
                      child: Text(p.userId == _myId ? 'You' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, weight: FontWeight.w700, color: Colors.white)),
                    ),
                    if (p.home > 0) Text('🏠 ${p.home}/4', style: body(10, weight: FontWeight.w700, color: c.main)),
                  ]),
                ),
              ),
            ),
          );
        }),
    ]);
  }

  Widget _actions(LudoGame g) {
    final me = g.players.any((p) => p.userId == _myId);
    final opener = g.createdBy == _myId;
    final seats = {for (final p in g.players) p.seat};
    if (g.status == 'WAITING') {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .2))),
          child: Column(children: [
            Text('${g.players.length}/4 at the table${g.stake > 0 ? ' · stake ${inr(g.stake)} coins each' : ' · free game'}',
                textAlign: TextAlign.center, style: body(13, weight: FontWeight.w600)),
            if (g.stake == 0 && g.players.length == 1)
              Padding(padding: const EdgeInsets.only(top: 4), child: Text('Players dhoondh rahe hain…', style: body(11.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .6)))),
            const SizedBox(height: 8),
            Row(children: [
              if (!me)
                Expanded(child: _grad('Sit down${g.stake > 0 ? ' (${g.stake} coins)' : ''}', g.players.length >= 4 ? null : () => _act(() => ludoSit(g.id))))
              else if (opener)
                Expanded(child: _grad(g.players.length < 2 ? 'Waiting for players…' : 'Start game', g.players.length < 2 ? null : () => _act(() => ludoStart(g.id))))
              else
                Expanded(child: Text('Waiting for the host to start…', style: body(12.5, color: P.cream.withValues(alpha: .7)))),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _invite,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Icon(LucideIcons.users, size: 16, color: P.cream),
                    const SizedBox(width: 4),
                    Text('Invite', style: body(13, weight: FontWeight.w700)),
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var s = 0; s < 4; s++)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: ludoColors[s].main.withValues(alpha: seats.contains(s) ? 1 : .25)),
                ),
            ]),
          ]),
        ),
      );
    }
    if (g.status != 'PLAYING') return const SizedBox.shrink();
    final tp = g.players.where((p) => p.userId == g.turnUserId).firstOrNull;
    final canRoll = g.you?.canRoll == true;
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      LudoDice(
        value: g.dice,
        rolling: _rolling,
        color: tp != null ? ludoColors[tp.seat].glow : Colors.black38,
        size: canRoll ? 74 : 60,
        onTap: canRoll && !_busy ? () => _act(() => ludoRoll(g.id)) : null,
      ),
      const SizedBox(width: 16),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 120),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(
            g.you?.myTurn == true ? (canRoll ? 'Tap the dice!' : 'Pick a token') : "${tp?.name ?? '…'}'s turn",
            style: body(14, weight: FontWeight.w800, color: tp != null ? ludoColors[tp.seat].main : P.cream),
          ),
          Text('${_left}s left', style: body(11.5, color: P.cream.withValues(alpha: .6))),
        ]),
      ),
    ]);
  }

  Widget _chatFeed() {
    final last = _chat.length > 3 ? _chat.sublist(_chat.length - 3) : _chat;
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final m in last)
            Container(
              key: ValueKey(m.id),
              margin: const EdgeInsets.only(bottom: 4),
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .85),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(99)),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: m.userId == _myId ? 'You' : m.name, style: TextStyle(fontWeight: FontWeight.w800, color: m.seat != null ? ludoColors[m.seat!.clamp(0, 3)].main : P.gold)),
                  TextSpan(text: ' ${m.text ?? m.emote ?? ''}'),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: body(12),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _composer() {
    final s = RoomSession.current.value;
    final inRoom = s != null && s.room.id == widget.roomId;
    final live = inRoom && s.onSeat && s.micOn;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), border: Border(top: BorderSide(color: P.gold.withValues(alpha: .15)))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: !_emotes
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GridView.count(
                    crossAxisCount: 6,
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: 1.3,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final e in ludoEmotes)
                        GestureDetector(
                          onTap: () => _send(emote: e),
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(12)),
                            child: Text(e, style: const TextStyle(fontSize: 22)),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        Row(children: [
          GestureDetector(
            onTap: _talk,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: live ? P.speak : Colors.white.withValues(alpha: .1)),
              child: Icon(live ? LucideIcons.mic : LucideIcons.micOff, size: 20, color: live ? P.ink : P.cream),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _draft,
              maxLength: 120,
              onChanged: (_) => setState(() {}),
              onSubmitted: (v) => v.trim().isEmpty ? null : _send(text: v.trim()),
              style: body(13.5),
              decoration: InputDecoration(
                counterText: '',
                isDense: true,
                hintText: 'Say something…',
                hintStyle: body(13.5, color: P.cream.withValues(alpha: .4)),
                filled: true,
                fillColor: Colors.white.withValues(alpha: .05),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: const BorderSide(color: Colors.white10)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: const BorderSide(color: Colors.white10)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide(color: P.gold.withValues(alpha: .5))),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => setState(() => _emotes = !_emotes),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: _emotes ? P.gold : Colors.white.withValues(alpha: .1)),
              child: Icon(LucideIcons.smile, size: 20, color: _emotes ? P.ink : P.cream),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _draft.text.trim().isEmpty ? null : () => _send(text: _draft.text.trim()),
            child: Opacity(
              opacity: _draft.text.trim().isEmpty ? .4 : 1,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.coral, P.gold])),
                child: const Icon(LucideIcons.send, size: 16, color: Colors.white),
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _winner(LudoGame g) {
    final w = g.players.where((p) => p.userId == g.winner).firstOrNull;
    final mine = g.winner == _myId;
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: .6),
        alignment: Alignment.center,
        child: Stack(alignment: Alignment.center, children: [
          const Positioned.fill(child: IgnorePointer(child: _Confetti())),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: .7, end: 1),
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A1626), Color(0xFF1C1824)]),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: P.gold.withValues(alpha: .5)),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.crown, size: 48, color: P.gold, shadows: [Shadow(color: Color(0xCCE7BC72), blurRadius: 12)]),
                const SizedBox(height: 8),
                Text(mine ? 'You won! 🎉' : w != null ? '${w.name} won!' : 'Game over', style: display(24, weight: FontWeight.w800)),
                if (g.pot > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const CoinIcon(size: 16),
                      const SizedBox(width: 4),
                      Text('${inr(g.pot)} coins ${mine ? 'added to your balance' : 'to the winner'}', style: body(15, weight: FontWeight.w700, color: P.gold)),
                    ]),
                  ),
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                        child: Text('Back', style: body(14, weight: FontWeight.w700)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: _grad('Play again', () => _act(() => ludoOpen(widget.roomId, g.stake)))),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Confetti extends StatefulWidget {
  const _Confetti();
  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  final _bits = () {
    final r = math.Random();
    return [for (var i = 0; i < 40; i++) (x: r.nextDouble(), d: 1.6 + r.nextDouble() * 1.4, c: ludoColors[i % 4].main, rot: r.nextDouble() * 2 * math.pi, delay: r.nextDouble())];
  }();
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
            for (final b in _bits)
              Builder(builder: (_) {
                final t = ((_c.value * 3 + b.delay) / b.d) % 1;
                return Positioned(
                  left: b.x * box.maxWidth,
                  top: -20 + t * (box.maxHeight + 40),
                  child: Transform.rotate(angle: b.rot + t * 2 * math.pi, child: Container(width: 6, height: 12, decoration: BoxDecoration(color: b.c, borderRadius: BorderRadius.circular(2)))),
                );
              }),
          ]),
        ),
      );
}
