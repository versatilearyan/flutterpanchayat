/// The website's background per screen (components/ui/PanchayatBackground.tsx): a deep base with two or three soft
/// lights. Home also gets twinkling stars and the faint village on the horizon.
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum BackdropVariant { home, rooms, chat, discover, profile }

const _base = Color(0xFF07050C);

/// One soft light: an ellipse [w]×[h] (fractions of the screen) centred at ([x], [y]), fading out by [stop].
class _Light {
  final double x, y, w, h, stop;
  final Color color;
  const _Light(this.x, this.y, this.w, this.h, this.color, [this.stop = .7]);
}

const _looks = <BackdropVariant, (List<_Light>, List<Color>, List<double>)>{
  BackdropVariant.home: (
    [_Light(.88, 0, .70, .38, Color(0x42FFAA50)), _Light(0, .08, .80, .40, Color(0x6B7A3078), .72)],
    [Color(0xFF1C0E24), Color(0xFF120A1A), _base],
    [0, .45, 1],
  ),
  BackdropVariant.rooms: (
    [_Light(.5, 1.08, .90, .46, Color(0x576A3CFF)), _Light(0, 0, .70, .30, Color(0x8026367A))],
    [Color(0xFF0C0B1C), Color(0xFF0A0814), _base],
    [0, .55, 1],
  ),
  BackdropVariant.chat: (
    [_Light(1, 0, .70, .22, Color(0x297C4DFF), .72)],
    [Color(0xFF120D1B), Color(0xFF0C0911), _base],
    [0, .4, 1],
  ),
  BackdropVariant.discover: (
    [_Light(.12, 0, .80, .36, Color(0x707C4DFF)), _Light(1, .14, .70, .34, Color(0x4DFF3D8B))],
    [Color(0xFF170C26), Color(0xFF0E0816), _base],
    [0, .55, 1],
  ),
  BackdropVariant.profile: (
    [_Light(.5, 0, .70, .34, Color(0x33E7BC72), .72), _Light(0, .70, .60, .30, Color(0x576E1C40), .72)],
    [Color(0xFF1B0E1C), Color(0xFF110A14), _base],
    [0, .5, 1],
  ),
};

class Backdrop extends StatelessWidget {
  final BackdropVariant variant;
  const Backdrop({super.key, this.variant = BackdropVariant.home});

  @override
  Widget build(BuildContext context) {
    final (lights, colors, stops) = _looks[variant]!;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      return Stack(fit: StackFit.expand, children: [
        DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors, stops: stops))),
        for (final l in lights)
          Positioned(
            left: l.x * w - l.w * w,
            top: l.y * h - l.h * h,
            width: l.w * w * 2,
            height: l.h * h * 2,
            child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(colors: [l.color, l.color.withValues(alpha: 0)], stops: [0, l.stop]))),
          ),
        if (variant == BackdropVariant.home) ...[
          for (final (i, (x, y)) in const [(10.0, 6.0), (26.0, 12.0), (44.0, 5.0), (62.0, 14.0), (78.0, 8.0), (90.0, 18.0)].indexed)
            Positioned(left: x / 100 * w, top: y / 100 * h, child: _Star(delay: i * 600)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Opacity(opacity: .6, child: SvgPicture.asset('assets/art/home-village.svg', width: w, height: w * 110 / 420, fit: BoxFit.cover, alignment: Alignment.bottomCenter)),
          ),
        ],
      ]);
    });
  }
}

/// .tb-star: a 3px dot that twinkles every 3.4 s.
class _Star extends StatefulWidget {
  final int delay;
  const _Star({required this.delay});

  @override
  State<_Star> createState() => _StarState();
}

class _StarState extends State<_Star> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _c.repeat();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = Curves.easeInOut.transform(_c.value < .5 ? _c.value * 2 : (1 - _c.value) * 2);
          return Opacity(
            opacity: .15 + .8 * t,
            child: Transform.scale(
              scale: .7 + .8 * t,
              child: Container(width: 3, height: 3, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFFF3D0))),
            ),
          );
        },
      );
}
