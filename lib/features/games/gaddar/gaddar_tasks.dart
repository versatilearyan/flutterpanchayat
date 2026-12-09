/// The little games for some kaam (the web's TaskGame.tsx). The server only checks that you were next to the kaam and
/// took long enough, so these run on the phone:
///  - seq: light the diyas in order, 1 to 5 (a wrong one starts you over)
///  - wires: join each coloured wire on the left to the same colour on the right
///  - fuse: the lights panel, flip every switch ON
///  - swipe: drag the card across, not too fast and not too slow
///  - align: slide the marker into the glowing band, twice
///  - shield: tap every tile that lit up red
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/features/games/gaddar/gaddar_ui.dart';

const _wireColors = [Color(0xFFE5484D), Color(0xFF3E8EF7), Color(0xFFF5C542), Color(0xFF2EA44F)];

final _rnd = math.Random();
List<T> _shuffle<T>(List<T> a) => [...a]..shuffle(_rnd);

Widget _hint(String s) => Padding(padding: const EdgeInsets.only(top: 4), child: Text(s, style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8))));

/// A kaam game over the village. [kind]: seq | wires | swipe | align | shield | fuse.
class TaskGame extends StatelessWidget {
  final String kind, name;
  final VoidCallback onDone, onCancel;
  const TaskGame({super.key, required this.kind, required this.name, required this.onDone, required this.onCancel});

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) onCancel();
        },
        child: Container(
          color: Colors.black.withValues(alpha: .7),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 430),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A3220), Color(0xFF241812)]),
                border: Border.all(color: kGold.withValues(alpha: .35)),
              ),
              child: Stack(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  Padding(padding: const EdgeInsets.only(right: 36), child: Text(name.toUpperCase(), style: display(18, weight: FontWeight.w900, color: kGold, letterSpacing: -.3))),
                  switch (kind) {
                    'seq' => _Sequence(onDone),
                    'wires' => _Wires(onDone),
                    'fuse' => _Fuses(onDone),
                    'swipe' => _Swipe(onDone),
                    'align' => _Align(onDone),
                    'shield' => _Shield(onDone),
                    _ => const SizedBox.shrink(),
                  },
                ]),
                Positioned(right: 0, top: 0, child: RoundBtn(LucideIcons.x, onCancel, size: 32, label: 'Close', bg: Colors.black.withValues(alpha: .4))),
              ]),
            ),
          ),
        ),
      );
}

/// Calls [f] after [ms] unless the widget is gone.
mixin _Later<T extends StatefulWidget> on State<T> {
  final List<Timer> _timers = [];
  void later(int ms, VoidCallback f) => _timers.add(Timer(Duration(milliseconds: ms), () {
        if (mounted) f();
      }));
  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }
}

/* ---------------- diyas 1 to 5 ---------------- */

class _Sequence extends StatefulWidget {
  final VoidCallback onDone;
  const _Sequence(this.onDone);
  @override
  State<_Sequence> createState() => _SequenceState();
}

class _SequenceState extends State<_Sequence> with _Later {
  static const n = 5;
  final order = _shuffle([for (var i = 1; i <= n; i++) i]);
  int next = 1;
  bool wrong = false, done = false;

  void tap(int k) {
    if (done) return;
    if (k == next) {
      if (k == n) {
        done = true;
        setState(() => next = n + 1);
        later(350, widget.onDone);
      } else {
        setState(() => next = k + 1);
      }
    } else {
      setState(() {
        next = 1;
        wrong = true;
      });
      later(400, () => setState(() => wrong = false));
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hint('Diya 1 se $n tak ek ke baad ek jalao. Galat daba to dobara shuru.'),
        const SizedBox(height: 12),
        AnimatedOpacity(
          opacity: wrong ? .6 : 1,
          duration: const Duration(milliseconds: 150),
          child: Row(children: [
            for (final (i, k) in order.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Diya $k',
                  child: GestureDetector(
                    onTap: () => tap(k),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: k < next ? const Color(0xFFFFD24A) : (wrong ? const Color(0xFF7A2A2A) : Colors.black.withValues(alpha: .35)),
                        border: Border.all(width: 2, color: k < next ? const Color(0xFFFFF0A8) : (wrong ? const Color(0xFFFF8A80) : Colors.white.withValues(alpha: .2))),
                      ),
                      child: Text(k < next ? '🪔' : '$k', style: body(20, weight: FontWeight.w800, color: k < next ? const Color(0xFF5A3A08) : (wrong ? Colors.white : P.cream))),
                    ),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ]);
}

/* ---------------- wires ---------------- */

class _Wires extends StatefulWidget {
  final VoidCallback onDone;
  const _Wires(this.onDone);
  @override
  State<_Wires> createState() => _WiresState();
}

class _WiresState extends State<_Wires> with _Later {
  final left = _shuffle(_wireColors.sublist(0, 3));
  final right = _shuffle(_wireColors.sublist(0, 3));
  int? from;
  final Map<int, int> joined = {}; // left index -> right index
  bool bad = false, done = false;

  void tapLeft(int i) {
    if (joined.containsKey(i)) return;
    setState(() => from = i);
  }

  void tapRight(int j) {
    final f = from;
    if (f == null || joined.containsValue(j)) return;
    if (left[f] == right[j]) {
      setState(() {
        joined[f] = j;
        from = null;
      });
      if (joined.length == left.length && !done) {
        done = true;
        later(350, widget.onDone);
      }
    } else {
      setState(() {
        from = null;
        bad = true;
      });
      later(400, () => setState(() => bad = false));
    }
  }

  static double _y(int i) => 28.0 + i * 52;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hint('Baayen taraf ka rang chuno, phir daayen taraf wahi rang chuno.'),
        const SizedBox(height: 12),
        AnimatedOpacity(
          opacity: bad ? .6 : 1,
          duration: const Duration(milliseconds: 150),
          child: SizedBox(
            height: 170,
            child: LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth;
              Widget dot(Color c, double x, double y, bool on, VoidCallback onTap, String label) => Positioned(
                    left: x - 20,
                    top: y - 20,
                    child: Semantics(
                      button: true,
                      label: label,
                      child: GestureDetector(
                        onTap: onTap,
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: c, border: Border.all(width: 4, color: on ? Colors.white : Colors.black.withValues(alpha: .3))),
                        ),
                      ),
                    ),
                  );
              return Stack(children: [
                Positioned.fill(child: CustomPaint(painter: _WirePainter(left, joined, _y))),
                for (final (i, c) in left.indexed) dot(c, w * .14, _y(i), from == i, () => tapLeft(i), 'Taar ${i + 1} baayen'),
                for (final (j, c) in right.indexed) dot(c, w * .86, _y(j), false, () => tapRight(j), 'Taar ${j + 1} daayen'),
              ]);
            }),
          ),
        ),
      ]);
}

class _WirePainter extends CustomPainter {
  final List<Color> left;
  final Map<int, int> joined;
  final double Function(int) y;
  _WirePainter(this.left, Map<int, int> j, this.y) : joined = Map.of(j);

  @override
  void paint(Canvas canvas, Size size) {
    // The web draws in a 300x170 box stretched to the width: x 42..258
    final sx = size.width / 300;
    for (final e in joined.entries) {
      canvas.drawLine(
        Offset(42 * sx, y(e.key)),
        Offset(258 * sx, y(e.value)),
        Paint()
          ..color = left[e.key]
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WirePainter old) => old.joined.length != joined.length;
}

/* ---------------- bijli ka panel ---------------- */

class _Fuses extends StatefulWidget {
  final VoidCallback onDone;
  const _Fuses(this.onDone);
  @override
  State<_Fuses> createState() => _FusesState();
}

class _FusesState extends State<_Fuses> with _Later {
  late final List<bool> on = () {
    final a = [for (var i = 0; i < 6; i++) _rnd.nextDouble() < .4];
    if (a.where((x) => !x).length < 3) {
      a[1] = false;
      a[3] = false;
      a[5] = false;
    }
    return a;
  }();
  bool done = false;

  void flip(int i) {
    if (done) return;
    setState(() => on[i] = !on[i]);
    if (on.every((v) => v)) {
      done = true;
      later(500, widget.onDone);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hint('Saare switch upar karo (ON). Bijli wapas aa jayegi.'),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .4), border: Border.all(color: Colors.white.withValues(alpha: .1))),
          child: Row(children: [
            for (var i = 0; i < 6; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Switch ${i + 1} ${on[i] ? 'ON' : 'OFF'}',
                  child: GestureDetector(
                    onTap: () => flip(i),
                    behavior: HitTestBehavior.opaque,
                    child: Column(children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: on[i] ? const Color(0xFF7DFF9A) : const Color(0xFFFF5A5A),
                          boxShadow: [BoxShadow(color: on[i] ? const Color(0xFF7DFF9A) : const Color(0xFFFF5A5A), blurRadius: 10)],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: 36,
                        height: 84,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: const Color(0xFF14101C), border: Border.all(width: 2, color: Colors.white.withValues(alpha: .15))),
                        child: Stack(children: [
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutBack,
                            left: 2,
                            top: on[i] ? 2 : 42,
                            child: Container(
                              width: 28,
                              height: 36,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(99),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: on[i] ? const [Color(0xFFB6FFC4), Color(0xFF2EA44F)] : const [Color(0xFFFFB0B0), Color(0xFFC0392B)],
                                ),
                                boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
                              ),
                            ),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ]);
}

/* ---------------- card swipe ---------------- */

class _Swipe extends StatefulWidget {
  final VoidCallback onDone;
  const _Swipe(this.onDone);
  @override
  State<_Swipe> createState() => _SwipeState();
}

class _SwipeState extends State<_Swipe> with _Later {
  double x = 0;
  String msg = 'Card ko seedha daayen taraf kheencho.';
  int t0 = 0;
  bool drag = false, done = false;
  double _w = 200;

  void up() {
    if (!drag || done) return;
    drag = false;
    final took = DateTime.now().millisecondsSinceEpoch - t0;
    setState(() {
      if (x < _w - 4) {
        msg = 'Poora kheencho.';
        x = 0;
      } else if (took < 450) {
        msg = 'Bahut tez! Thoda dheere.';
        x = 0;
      } else if (took > 1800) {
        msg = 'Bahut dheere! Thoda tez.';
        x = 0;
      } else {
        done = true;
        msg = 'Card manzoor!';
        later(400, widget.onDone);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hint(msg),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, box) {
          _w = box.maxWidth - 80;
          return Container(
            height: 76,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1B1424), Color(0xFF0E0A14)]),
              border: Border.all(color: Colors.white.withValues(alpha: .15)),
            ),
            child: Stack(children: [
              Positioned(left: 12, right: 12, top: 33, child: Container(height: 8, decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .6)))),
              Positioned(
                left: 4 + x,
                top: 8,
                child: GestureDetector(
                  onHorizontalDragStart: (_) {
                    if (done) return;
                    drag = true;
                    t0 = DateTime.now().millisecondsSinceEpoch;
                  },
                  onHorizontalDragUpdate: (d) {
                    if (!drag || done) return;
                    setState(() => x = (x + d.delta.dx).clamp(0, _w));
                  },
                  onHorizontalDragEnd: (_) => up(),
                  onHorizontalDragCancel: up,
                  child: Container(
                    width: 72,
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFD86B), Color(0xFFFF7A3D)]),
                      boxShadow: const [BoxShadow(color: Color(0xFF8A3A12), offset: Offset(0, 6))],
                    ),
                    child: const Text('💳', style: TextStyle(fontSize: 26)),
                  ),
                ),
              ),
            ]),
          );
        }),
      ]);
}

/* ---------------- engine align ---------------- */

class _Align extends StatefulWidget {
  final VoidCallback onDone;
  const _Align(this.onDone);
  @override
  State<_Align> createState() => _AlignState();
}

class _AlignState extends State<_Align> with _Later {
  int round = 0;
  double v = 10;
  final targets = [30 + _rnd.nextDouble() * 40, 30 + _rnd.nextDouble() * 40];
  bool done = false;

  double get target => round < targets.length ? targets[round] : 50;
  bool get hit => (v - target).abs() <= 3.5;

  void lock() {
    if (!hit || done) return;
    if (round == 0) {
      setState(() {
        round = 1;
        v = 10;
      });
    } else {
      done = true;
      later(350, widget.onDone);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hint('Slider ko chamakte hisse par laao, phir LOCK dabao. (${round + 1}/2)'),
        const SizedBox(height: 20),
        LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          void at(double dx) => setState(() => v = ((dx / w * 100).clamp(0, 100) * 2).round() / 2);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => at(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => at(d.localPosition.dx),
            child: Semantics(
              slider: true,
              label: 'Engine slider',
              value: '${v.round()}',
              child: Container(
                height: 40,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .45), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                child: Stack(children: [
                  Positioned(
                    left: w * (target - 4) / 100,
                    width: w * .08,
                    top: 4,
                    bottom: 4,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        color: const Color(0xFF7DFF9A).withValues(alpha: .4),
                        boxShadow: const [BoxShadow(color: Color(0xFF7DFF9A), blurRadius: 14)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: (w * v / 100 - 16).clamp(0, w - 32),
                    top: 3,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hit ? const Color(0xFF7DFF9A) : const Color(0xFFFFD24A),
                        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          );
        }),
        const SizedBox(height: 16),
        Opacity(
          opacity: hit ? 1 : .4,
          child: GestureDetector(
            onTap: hit ? lock : null,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(colors: [Color(0xFF2EA44F), Color(0xFF7DFF9A)]),
                boxShadow: hit ? const [BoxShadow(color: Color(0xFF16672F), offset: Offset(0, 5))] : null,
              ),
              child: Text('LOCK', style: body(15, weight: FontWeight.w900, color: const Color(0xFF08260F), letterSpacing: .5)),
            ),
          ),
        ),
      ]);
}

/* ---------------- shield ---------------- */

class _Shield extends StatefulWidget {
  final VoidCallback onDone;
  const _Shield(this.onDone);
  @override
  State<_Shield> createState() => _ShieldState();
}

class _ShieldState extends State<_Shield> with _Later, SingleTickerProviderStateMixin {
  final lit = _shuffle([0, 1, 2, 3, 4, 5, 6, 7, 8]).sublist(0, 4).toSet();
  final fixed = <int>[];
  int? bad;
  bool done = false;
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000))..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void tap(int i) {
    if (done) return;
    if (!lit.contains(i)) {
      setState(() => bad = i);
      later(300, () => setState(() => bad = null));
      return;
    }
    if (fixed.contains(i)) return;
    setState(() => fixed.add(i));
    if (fixed.length == lit.length) {
      done = true;
      later(400, widget.onDone);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hint('Laal tiles ko dabao aur dhaal (shield) theek karo.'),
        const SizedBox(height: 12),
        Center(
          child: SizedBox(
            width: 240,
            child: GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 74 / 64,
              children: [
                for (var i = 0; i < 9; i++)
                  Semantics(
                    button: true,
                    label: 'Tile ${i + 1}',
                    child: Squish(
                      onTap: () => tap(i),
                      scale: .92,
                      child: AnimatedBuilder(
                        animation: _pulse,
                        builder: (_, _) {
                          final isLit = lit.contains(i) && !fixed.contains(i);
                          final ok = fixed.contains(i);
                          return Opacity(
                            opacity: isLit ? .75 + .25 * math.cos(_pulse.value * 2 * math.pi) : 1,
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: !isLit && !ok ? (bad == i ? const Color(0xFF5A2A2A) : const Color(0xFF1B2A3A)) : null,
                                gradient: isLit
                                    ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF8A8A), Color(0xFFD63031)])
                                    : ok
                                        ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF9DFFB0), Color(0xFF2EA44F)])
                                        : null,
                                border: Border.all(
                                  width: 2,
                                  color: isLit ? const Color(0xFFFFD0D0) : (ok ? const Color(0xFFD6FFE0) : Colors.white.withValues(alpha: bad == i ? .2 : .1)),
                                ),
                                boxShadow: isLit ? const [BoxShadow(color: Color(0xFFFF5A5A), blurRadius: 16)] : null,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ]);
}
