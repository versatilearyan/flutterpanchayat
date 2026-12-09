/// Art for Spy in the Village, all drawn here (no outside pictures), as the web's SpyArt.tsx: the evening chaupal
/// backdrop (five themes, with its twinkling stars, rain, fireworks and fog), the mascot Jasoos Chacha, the hanging
/// wooden sign, and the tomato / marigold that players throw.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

Color _c(String hex, [double o = 1]) => Color(int.parse('FF${hex.substring(1)}', radix: 16)).withValues(alpha: o);

class _Pal {
  final List<String> sky, tree, ground;
  final String far, near, hut, roof, trunk, window, glow;
  final List<String>? orb;
  final List<double> orbAt;
  const _Pal(this.sky, this.far, this.near, this.hut, this.roof, this.tree, this.trunk, this.ground, this.window, this.glow, this.orb, this.orbAt);
}

const _pal = {
  'CHAUPAL': _Pal(['#0d2a6b', '#1d4aa8', '#3b6fd0', '#1a3f8f'], '#244f9e', '#1c4590', '#163a7c', '#0f2d66', ['#12306c', '#0f2a62', '#143573'], '#0c2557', ['#173a7a', '#0c2152'], '#ffcc66',
      '#ffd77a', ['#fffbe8', '#f3d98f'], [318, 120, 24]),
  'SUNSET': _Pal(['#3a1d5c', '#a23e6b', '#ff8a4c', '#ffc56b'], '#7a3157', '#5c2448', '#4a1c3c', '#3a1430', ['#3d1736', '#34122e', '#47193d'], '#2c0f27', ['#4f1d40', '#2a0d24'], '#ffd27a',
      '#ffb35c', ['#fff3c4', '#ffb347'], [200, 455, 58]),
  'MONSOON': _Pal(['#1e2a36', '#34475a', '#4d6476', '#2a3b4b'], '#2f4a52', '#25403f', '#22383c', '#182a2e', ['#1f3d33', '#1a362d', '#24463a'], '#152a24', ['#2a4a40', '#13251f'], '#ffd98a',
      '#ffe1a0', null, [0, 0, 0]),
  'FESTIVAL': _Pal(['#12062e', '#2a0f5c', '#4a1a7a', '#1d0b45'], '#341466', '#2a0f55', '#25104d', '#1a0a3a', ['#22104a', '#1d0d42', '#271255'], '#150834', ['#2d1260', '#160830'], '#ffcf6b',
      '#ffcf6b', ['#fff7e0', '#ffe08a'], [60, 95, 14]),
  'WINTER': _Pal(['#5d7590', '#8aa3b8', '#b9cad6', '#93a9bb'], '#7d93a6', '#6a8296', '#546c80', '#43596b', ['#4d6476', '#44596b', '#567083'], '#3a4d5d', ['#8ea3b3', '#5b7183'], '#ffc46b',
      '#ffcf8a', ['#ffffff', '#e9eef2'], [300, 130, 22]),
};

/// The evening chaupal behind every Spy room. [theme]: an Advanced Room's background (default the night chaupal).
/// [animate]: false draws one still frame (the small background swatches).
class ChaupalBackdrop extends StatefulWidget {
  final String theme;
  final double dim;
  final bool animate;
  const ChaupalBackdrop({super.key, this.theme = 'CHAUPAL', this.dim = 0, this.animate = true});
  @override
  State<ChaupalBackdrop> createState() => _ChaupalBackdropState();
}

class _ChaupalBackdropState extends State<ChaupalBackdrop> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((d) => _t.value = d.inMicroseconds / 1e6);
  final _t = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    if (widget.animate) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: Stack(fit: StackFit.expand, children: [
            CustomPaint(painter: _BackdropPainter(_pal.containsKey(widget.theme) ? widget.theme : 'CHAUPAL', _t)),
            if (widget.dim > 0) ColoredBox(color: const Color(0xFF06102A).withValues(alpha: widget.dim)),
          ]),
        ),
      );
}

class _BackdropPainter extends CustomPainter {
  final String theme;
  final ValueNotifier<double> time;
  _BackdropPainter(this.theme, this.time) : super(repaint: time);

  /// A value that swings a..b..a over [dur] seconds, as SVG's values="a;b;a".
  static double _swing(double t, double dur, double a, double b, [double delay = 0]) {
    final p = (((t - delay) % dur) + dur) % dur / dur;
    return p < .5 ? a + (b - a) * (p * 2) : b + (a - b) * ((p - .5) * 2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final c = _pal[theme]!;
    final night = theme == 'CHAUPAL' || theme == 'FESTIVAL';
    // viewBox 0 0 400 800, xMidYMid slice
    final k = math.max(size.width / 400, size.height / 800);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate((size.width - 400 * k) / 2, (size.height - 800 * k) / 2);
    canvas.scale(k);
    final p = Paint()..isAntiAlias = true;

    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 400, 800),
      p..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [for (final s in c.sky) _c(s)], stops: const [0, .45, .75, 1])
          .createShader(const Rect.fromLTWH(0, 0, 400, 800)),
    );
    p.shader = null;

    Paint glow(Offset at, double r, double o) => Paint()
      ..shader = RadialGradient(colors: [_c(c.glow, .85 * o), _c(c.glow, 0)]).createShader(Rect.fromCircle(center: at, radius: r));

    if (night) {
      const stars = [[30, 60], [90, 30], [150, 80], [220, 40], [280, 70], [350, 30], [370, 110], [60, 140], [190, 130], [320, 160], [120, 190], [250, 200]];
      for (var i = 0; i < stars.length; i++) {
        final o = _swing(t, 2.5 + (i % 5) * .7, .3, 1);
        canvas.drawCircle(Offset(stars[i][0].toDouble(), stars[i][1].toDouble()), i % 3 == 0 ? 1.6 : 1, Paint()..color = Colors.white.withValues(alpha: o));
      }
    }

    final orb = c.orb;
    if (orb != null) {
      final at = Offset(c.orbAt[0], c.orbAt[1]);
      final r = c.orbAt[2];
      canvas.drawCircle(at, r * 1.9, glow(at, r * 1.9, theme == 'SUNSET' ? .7 : .35));
      canvas.drawCircle(
        at,
        r,
        Paint()
          ..shader = RadialGradient(center: const Alignment(-.2, -.2), radius: .6, colors: [_c(orb[0]), _c(orb[1])]).createShader(Rect.fromCircle(center: at, radius: r))
          ..color = Colors.white.withValues(alpha: theme == 'WINTER' ? .7 : 1),
      );
      if (theme == 'CHAUPAL') {
        canvas.drawCircle(const Offset(309, 112), 4, Paint()..color = _c('#e9cf86', .6));
        canvas.drawCircle(const Offset(326, 128), 3, Paint()..color = _c('#e9cf86', .5));
      }
    }

    if (theme == 'SUNSET') {
      const birds = [[90, 180, 1.0], [120, 160, .8], [150, 190, .9], [300, 230, .7]];
      for (var i = 0; i < birds.length; i++) {
        final dx = _swing(t, 5.0 + i, 0, 14), dy = _swing(t, 5.0 + i, 0, -4);
        final x = birds[i][0].toDouble() + dx, y = birds[i][1].toDouble() + dy, w = birds[i][2].toDouble();
        final path = Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(x + 6, y - 6, x + 12, y)
          ..quadraticBezierTo(x + 18, y - 6, x + 24, y);
        canvas.drawPath(path, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * w
          ..strokeCap = StrokeCap.round
          ..color = _c('#3a1430'));
      }
    }

    if (theme == 'MONSOON') {
      const clouds = [[60, 110, 90], [200, 80, 120], [340, 120, 95], [130, 170, 80], [290, 190, 85]];
      for (var i = 0; i < clouds.length; i++) {
        final dx = _swing(t, 9.0 + i * 2, 0, i.isOdd ? 10 : -10);
        final r = clouds[i][2].toDouble();
        canvas.drawOval(Rect.fromCenter(center: Offset(clouds[i][0] + dx, clouds[i][1].toDouble()), width: r * 2, height: r * .76), Paint()..color = _c(i.isOdd ? '#3c4f61' : '#4a5f72', .95));
      }
      // lightning: values 0;0;0;0.35;0;0.2;0... over 7 s (12 steps)
      final step = ((t % 7) / 7 * 11).floor();
      final flash = step == 3 ? .35 : (step == 5 ? .2 : 0.0);
      if (flash > 0) canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 800), Paint()..color = _c('#e8f2ff', flash));
    }

    if (theme == 'FESTIVAL') {
      const fw = [[110, 150, 0xFFFFCF3F, 0.0], [290, 110, 0xFFFF5FA2, 1.2], [210, 230, 0xFF5FE0FF, 2.3]];
      for (final f in fw) {
        final p0 = ((t - f[3]) % 3.4 + 3.4) % 3.4 / 3.4;
        final o = p0 < .15 ? p0 / .15 : (p0 < .55 ? 1 - (p0 - .15) / .4 : 0.0);
        if (o <= 0) continue;
        for (var j = 0; j < 12; j++) {
          final a = j / 12 * math.pi * 2;
          final grow = p0 < .3 ? p0 / .3 : 1.0;
          final ex = p0 < .3 ? 34 * grow : 34 + 6 * (p0 - .3) / .7;
          final ey = p0 < .3 ? 34 * grow : 34 + 12 * (p0 - .3) / .7;
          canvas.drawLine(
            Offset(f[0].toDouble(), f[1].toDouble()),
            Offset(f[0] + math.cos(a) * ex, f[1] + math.sin(a) * ey),
            Paint()
              ..color = Color(f[2].toInt()).withValues(alpha: o)
              ..strokeWidth = 2.4
              ..strokeCap = StrokeCap.round,
          );
        }
      }
    }

    // far hills
    canvas.drawPath(
      Path()
        ..moveTo(0, 470)
        ..quadraticBezierTo(60, 410, 120, 450)
        ..quadraticBezierTo(180, 490, 240, 430)
        ..quadraticBezierTo(300, 370, 400, 445)
        ..lineTo(400, 800)
        ..lineTo(0, 800)
        ..close(),
      Paint()..color = _c(c.far, .8),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 520)
        ..quadraticBezierTo(80, 470, 160, 505)
        ..quadraticBezierTo(240, 540, 320, 490)
        ..quadraticBezierTo(400, 440, 400, 500)
        ..lineTo(400, 800)
        ..lineTo(0, 800)
        ..close(),
      Paint()..color = _c(c.near),
    );

    // hut on the right
    canvas.save();
    canvas.translate(300, 470);
    canvas.drawRect(const Rect.fromLTWH(0, 40, 80, 50), Paint()..color = _c(c.hut));
    canvas.drawPath(Path()..addPolygon(const [Offset(-10, 44), Offset(40, 6), Offset(90, 44)], true), Paint()..color = _c(c.roof));
    if (theme == 'WINTER') {
      canvas.drawPath(Path()..addPolygon(const [Offset(-10, 44), Offset(40, 6), Offset(90, 44), Offset(80, 44), Offset(40, 14), Offset(0, 44)], true), Paint()..color = _c('#eef4f8', .9));
    }
    canvas.drawRect(const Rect.fromLTWH(30, 58, 20, 32), Paint()..color = _c(c.window, _swing(t, 3, .7, .95)));
    canvas.restore();

    // banyan tree on the left
    canvas.save();
    canvas.translate(-30, 300);
    canvas.drawPath(
      Path()
        ..moveTo(90, 300)
        ..cubicTo(88, 230, 80, 190, 96, 150)
        ..lineTo(120, 150)
        ..cubicTo(128, 200, 122, 240, 126, 300)
        ..close(),
      Paint()..color = _c(c.trunk),
    );
    canvas.drawOval(Rect.fromCenter(center: const Offset(110, 120), width: 280, height: 160), Paint()..color = _c(c.tree[0]));
    canvas.drawOval(Rect.fromCenter(center: const Offset(60, 140), width: 160, height: 110), Paint()..color = _c(c.tree[1]));
    canvas.drawOval(Rect.fromCenter(center: const Offset(170, 135), width: 180, height: 110), Paint()..color = _c(c.tree[2]));
    const roots = [40, 70, 150, 185, 210];
    for (var i = 0; i < roots.length; i++) {
      final x = roots[i].toDouble();
      canvas.drawPath(
        Path()
          ..moveTo(x, 160)
          ..quadraticBezierTo(x + 4, 210 + i * 8, x - 2, 250 + i * 6.0),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = _c(c.trunk),
      );
    }
    canvas.restore();

    if (theme == 'FESTIVAL') {
      canvas.drawPath(
        Path()
          ..moveTo(20, 420)
          ..quadraticBezierTo(160, 470, 330, 476),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = _c('#3a1f12'),
      );
      const cols = [0xFFFFCF3F, 0xFFFF5FA2, 0xFF5FE0FF, 0xFF7DFF8A];
      for (var j = 0; j < 14; j++) {
        final x = 26 + j * 22.5;
        final y = 420 + math.sin(j / 13 * math.pi) * 38 + j * 2.6;
        canvas.drawCircle(Offset(x, y), 3.4, Paint()..color = Color(cols[j % 4]).withValues(alpha: _swing(t, 1.2 + (j % 3) * .4, .4, 1)));
      }
    }

    // ground
    canvas.drawPath(
      Path()
        ..moveTo(0, 600)
        ..quadraticBezierTo(200, 570, 400, 600)
        ..lineTo(400, 800)
        ..lineTo(0, 800)
        ..close(),
      Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_c(c.ground[0]), _c(c.ground[1])]).createShader(const Rect.fromLTWH(0, 570, 400, 230)),
    );

    // lanterns
    final lamps = theme == 'FESTIVAL' ? const [[70, 470], [255, 520], [150, 610], [340, 640], [40, 660]] : const [[70, 470], [255, 520]];
    for (var i = 0; i < lamps.length; i++) {
      final at = Offset(lamps[i][0].toDouble(), lamps[i][1].toDouble());
      final r = _swing(t, 2.2 + i, 30, 36);
      canvas.drawCircle(at, r, glow(at, r, theme == 'SUNSET' || theme == 'WINTER' ? .35 : .55));
      canvas.drawLine(at + const Offset(0, -26), at + const Offset(0, -12), Paint()
        ..color = _c(c.trunk)
        ..strokeWidth = 2);
      final box = RRect.fromRectAndRadius(Rect.fromLTWH(at.dx - 7, at.dy - 12, 14, 18), const Radius.circular(3));
      canvas.drawRRect(box, Paint()..color = _c('#ffcf6b'));
      canvas.drawRRect(box, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = _c('#7a4a14'));
    }

    // a charpai in front of the hut
    final cp = Paint()..color = _c(c.roof, .8);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(250, 600, 90, 12), const Radius.circular(2)), cp);
    canvas.drawRect(const Rect.fromLTWH(254, 612, 5, 16), cp);
    canvas.drawRect(const Rect.fromLTWH(331, 612, 5, 16), cp);

    if (theme == 'WINTER') {
      const fire = Offset(225, 625);
      canvas.drawCircle(fire, _swing(t, 1.6, 26, 32), Paint()..color = _c('#ffb347', .35));
      final top = _swing(t, .8, -18, -22);
      canvas.drawPath(
        Path()
          ..moveTo(fire.dx - 8, fire.dy + 6)
          ..quadraticBezierTo(fire.dx + (top + 18) * -.5, fire.dy + top, fire.dx + 8, fire.dy + 6)
          ..close(),
        Paint()..color = _c('#ff8a1f'),
      );
      canvas.drawPath(
        Path()
          ..moveTo(fire.dx - 4, fire.dy + 6)
          ..quadraticBezierTo(fire.dx, fire.dy - 8, fire.dx + 4, fire.dy + 6)
          ..close(),
        Paint()..color = _c('#ffe08a'),
      );
      const fogs = [380.0, 520.0, 660.0];
      for (var i = 0; i < fogs.length; i++) {
        final dx = _swing(t, 16.0 + i * 5, 0, i.isOdd ? -120 : 120);
        final r = Rect.fromLTWH(-200 + dx, fogs[i], 600, 70);
        canvas.drawRect(
          r,
          Paint()
            ..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: .55 * .75), Colors.white.withValues(alpha: 0)]).createShader(r),
        );
      }
    }

    if (theme == 'MONSOON') {
      final rain = Paint()
        ..color = _c('#c9dcf0', .55)
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round;
      for (var j = 0; j < 46; j++) {
        final x = (j * 37 % 420).toDouble();
        final y0 = (j * 53 % 800).toDouble();
        final dur = .9 + (j % 5) * .12;
        final ph = (((t + (j % 9) * .1) % dur) / dur);
        final dx = -60 * ph, dy = -800 + 1600 * ph;
        canvas.drawLine(Offset(x + dx, y0 + dy), Offset(x - 6 + dx, y0 + 18 + dy), rain);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.theme != theme;
}

/* ---------------- SVG pieces ---------------- */

/// Red-and-white checks inside [clip] (flutter_svg has no `<pattern>`).
String _checks(String clipId, double x0, double y0, double x1, double y1) {
  final b = StringBuffer('<rect x="$x0" y="$y0" width="${x1 - x0}" height="${y1 - y0}" fill="#d8352a" clip-path="url(#$clipId)"/><g clip-path="url(#$clipId)" fill="#f4efe2">');
  for (var y = (y0 / 10).floor() * 10.0; y < y1; y += 10) {
    for (var x = (x0 / 10).floor() * 10.0; x < x1; x += 10) {
      b.write('<rect x="$x" y="$y" width="5" height="5"/><rect x="${x + 5}" y="${y + 5}" width="5" height="5"/>');
    }
  }
  b.write('</g>');
  return b.toString();
}

String _chacha(String pose) {
  final peek = pose == 'peek';
  final scarf = peek ? 'M62 128 Q100 150 138 128 L134 144 Q100 160 66 144Z' : 'M62 138 Q100 160 138 138 L134 154 Q100 170 66 154Z';
  final b = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" viewBox="${peek ? '0 0 200 150' : '0 0 200 220'}">'
      '<defs><linearGradient id="coat" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8a5a2b"/><stop offset="1" stop-color="#5b3816"/></linearGradient>'
      '<linearGradient id="cap" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4a3a2c"/><stop offset="1" stop-color="#2a1f16"/></linearGradient>'
      '<clipPath id="scarf"><path d="$scarf"/></clipPath><clipPath id="tail"><path d="M124 150 L136 186 L120 184Z"/></clipPath></defs>');
  if (!peek) {
    b.write('<path d="M48 220 C46 170 60 140 100 136 C140 140 154 170 152 220Z" fill="url(#coat)" stroke="#3b2410" stroke-width="3"/>'
        '<path d="M100 140 L92 220 M100 140 L108 220" stroke="#3b2410" stroke-width="2" opacity="0.5" fill="none"/>'
        '<circle cx="100" cy="176" r="3" fill="#e8c26a"/><circle cx="100" cy="196" r="3" fill="#e8c26a"/>');
  }
  b.write(peek ? _checks('scarf', 60, 126, 140, 162) : _checks('scarf', 60, 136, 140, 172));
  b.write('<path d="$scarf" fill="none" stroke="#8e1d16" stroke-width="2"/>');
  if (!peek) {
    b.write(_checks('tail', 118, 148, 138, 188));
    b.write('<path d="M124 150 L136 186 L120 184Z" fill="none" stroke="#8e1d16" stroke-width="2"/>');
  }
  b.write('<g${peek ? ' transform="translate(0 -10)"' : ''}>'
      '<ellipse cx="100" cy="92" rx="44" ry="46" fill="#e7a46a" stroke="#8a4f22" stroke-width="3"/>'
      '<ellipse cx="57" cy="96" rx="7" ry="10" fill="#e7a46a" stroke="#8a4f22" stroke-width="3"/>'
      '<ellipse cx="143" cy="96" rx="7" ry="10" fill="#e7a46a" stroke="#8a4f22" stroke-width="3"/>'
      '<path d="M54 76 C56 40 144 36 148 74 C130 66 72 66 54 76Z" fill="url(#cap)" stroke="#1a120c" stroke-width="3"/>'
      '<path d="M60 74 C80 64 150 66 160 80 C140 84 90 82 60 78Z" fill="#3a2d22" stroke="#1a120c" stroke-width="3"/>'
      '<circle cx="101" cy="44" r="4" fill="#1a120c"/>'
      '<circle cx="82" cy="94" r="13" fill="#141a2e" stroke="#1a120c" stroke-width="3"/>'
      '<circle cx="118" cy="94" r="13" fill="#141a2e" stroke="#1a120c" stroke-width="3"/>'
      '<path d="M95 93 L105 93" stroke="#1a120c" stroke-width="3"/>'
      '<path d="M75 88 L80 86" stroke="#fff" stroke-width="2.5" stroke-linecap="round" opacity="0.8"/>'
      '<path d="M111 88 L116 86" stroke="#fff" stroke-width="2.5" stroke-linecap="round" opacity="0.8"/>'
      '<path d="M100 100 Q106 110 100 114" stroke="#8a4f22" stroke-width="3" fill="none" stroke-linecap="round"/>'
      '<path d="M100 118 C90 112 72 114 64 124 C74 122 80 128 90 126 C96 125 99 122 100 120 C101 122 104 125 110 126 C120 128 126 122 136 124 C128 114 110 112 100 118Z" fill="#1d140e"/>'
      '<path d="M90 132 Q100 137 110 132" stroke="#7a3b1a" stroke-width="3" fill="none" stroke-linecap="round"/></g>');
  if (pose == 'magnifier' || peek) {
    b.write('<g${peek ? ' transform="translate(18 -40)"' : ''}>'
        '<line x1="150" y1="178" x2="168" y2="200" stroke="#5b3816" stroke-width="8" stroke-linecap="round"/>'
        '<circle cx="140" cy="166" r="18" fill="#bfe6ff" fill-opacity="0.55" stroke="#c9952e" stroke-width="6"/>'
        '<path d="M132 158 Q138 154 144 156" stroke="#fff" stroke-width="3" fill="none" stroke-linecap="round"/>'
        '<circle cx="160" cy="190" r="9" fill="#e7a46a" stroke="#8a4f22" stroke-width="3"/></g>');
  }
  if (pose == 'question') {
    b.write('<g><g transform="rotate(-6 100 180)"><rect x="70" y="150" width="60" height="62" rx="6" fill="#fffdf4" stroke="#3b2410" stroke-width="3"/>'
        '<path d="M88 172 C88 160 112 158 112 172 C112 182 100 182 100 192" stroke="#1d4aa8" stroke-width="8" fill="none" stroke-linecap="round"/>'
        '<circle cx="100" cy="203" r="4.5" fill="#1d4aa8"/></g>'
        '<circle cx="70" cy="190" r="9" fill="#e7a46a" stroke="#8a4f22" stroke-width="3"/>'
        '<circle cx="130" cy="184" r="9" fill="#e7a46a" stroke="#8a4f22" stroke-width="3"/></g>');
  }
  if (pose == 'wave') {
    b.write('<path d="M150 170 Q172 150 168 124" stroke="#7a4c22" stroke-width="16" stroke-linecap="round" fill="none"/>'
        '<circle cx="168" cy="118" r="10" fill="#e7a46a" stroke="#8a4f22" stroke-width="3"/>');
  }
  b.write('</svg>');
  return b.toString();
}

final _chachaSvg = <String, String>{};

/// Jasoos Chacha, the game's detective. [pose]: magnifier (looking), question (a card with "?"), wave, peek (head and hands only).
class JasoosChacha extends StatelessWidget {
  final String pose;
  final double size;
  const JasoosChacha({super.key, this.pose = 'magnifier', this.size = 120});
  @override
  Widget build(BuildContext context) {
    final peek = pose == 'peek';
    return SvgPicture.string(_chachaSvg.putIfAbsent(pose, () => _chacha(pose)), width: size, height: peek ? size * 150 / 200 : size * 220 / 200);
  }
}

const _logoSvg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 320 170">'
    '<defs><linearGradient id="wood" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#b9773a"/><stop offset="0.5" stop-color="#9a5f2a"/><stop offset="1" stop-color="#7a4619"/></linearGradient></defs>'
    '<line x1="70" y1="0" x2="80" y2="34" stroke="#3b2410" stroke-width="4"/>'
    '<line x1="250" y1="0" x2="240" y2="34" stroke="#3b2410" stroke-width="4"/>'
    '<rect x="20" y="30" width="280" height="130" rx="18" fill="#3b2410"/>'
    '<rect x="26" y="34" width="268" height="120" rx="14" fill="url(#wood)"/>'
    '<path d="M34 60 Q160 54 286 60" stroke="#6b3d14" stroke-width="2" opacity="0.45" fill="none"/>'
    '<path d="M34 92 Q160 86 286 92" stroke="#6b3d14" stroke-width="2" opacity="0.45" fill="none"/>'
    '<path d="M34 124 Q160 118 286 124" stroke="#6b3d14" stroke-width="2" opacity="0.45" fill="none"/>'
    '<circle cx="80" cy="40" r="5" fill="#d9b27a" stroke="#3b2410" stroke-width="2"/>'
    '<circle cx="240" cy="40" r="5" fill="#d9b27a" stroke="#3b2410" stroke-width="2"/></svg>';

/// Outlined, gradient-filled sign text ("SPY", "IN THE VILLAGE").
class _SignText extends StatelessWidget {
  final String text;
  final double size, stroke, spacing;
  final Gradient? fill;
  final Color color;
  const _SignText(this.text, {required this.size, required this.stroke, this.spacing = 0, this.fill, this.color = Colors.white});
  @override
  Widget build(BuildContext context) {
    TextStyle s() => GoogleFonts.baloo2(fontSize: size, fontWeight: FontWeight.w800, letterSpacing: spacing, height: 1);
    final inner = Text(text, style: s().copyWith(color: fill == null ? color : Colors.white));
    return Stack(children: [
      Text(text,
          style: s().copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = stroke
                ..strokeJoin = StrokeJoin.round
                ..color = const Color(0xFF5A2A06))),
      if (fill != null) ShaderMask(blendMode: BlendMode.srcIn, shaderCallback: (r) => fill!.createShader(r), child: inner) else inner,
    ]);
  }
}

/// "Spy in the Village" on a wooden board hanging by two ropes.
class SpyLogo extends StatelessWidget {
  final double width;
  const SpyLogo({super.key, this.width = 300});
  @override
  Widget build(BuildContext context) {
    final k = width / 320;
    return SizedBox(
      width: width,
      height: 170 * k,
      child: Stack(children: [
        Positioned.fill(child: SvgPicture.string(_logoSvg)),
        Positioned(
          left: 0,
          right: 0,
          top: 52 * k,
          child: Center(
            child: _SignText('SPY',
                size: 70 * k,
                stroke: 5 * k,
                spacing: 4 * k,
                fill: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFD24A), Color(0xFFFF7A1A)])),
          ),
        ),
        Positioned(left: 0, right: 0, top: 124 * k, child: Center(child: _SignText('IN THE VILLAGE', size: 20 * k, stroke: 4 * k, spacing: 2 * k, color: const Color(0xFFFFF4D6)))),
      ]),
    );
  }
}

const _tomato = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
    '<circle cx="50" cy="56" r="36" fill="#e8312a" stroke="#8e1712" stroke-width="4"/>'
    '<ellipse cx="38" cy="44" rx="9" ry="6" fill="#ff8a78" opacity="0.8"/>'
    '<path d="M50 22 L40 14 M50 22 L60 13 M50 22 L50 10 M50 22 L36 24 M50 22 L64 24" stroke="#2f8f2f" stroke-width="6" stroke-linecap="round"/></svg>';
const _splat = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
    '<path d="M50 18 C62 30 80 14 82 34 C98 40 86 56 92 66 C84 80 70 72 62 88 C50 80 40 94 32 80 C14 82 20 64 10 56 C16 44 6 30 22 28 C26 12 42 24 50 18Z" fill="#e8312a"/>'
    '<circle cx="50" cy="52" r="16" fill="#ff5a3d"/>'
    '<circle cx="18" cy="14" r="3" fill="#e8312a"/><circle cx="86" cy="20" r="4" fill="#e8312a"/><circle cx="8" cy="84" r="5" fill="#e8312a"/>'
    '<circle cx="90" cy="88" r="3" fill="#e8312a"/><circle cx="54" cy="6" r="4" fill="#e8312a"/>'
    '<circle cx="44" cy="46" r="3" fill="#ffd2c4"/><circle cx="58" cy="58" r="2.5" fill="#ffd2c4"/></svg>';

final String _marigold = () {
  final b = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">');
  for (var i = 0; i < 12; i++) {
    b.write('<ellipse cx="50" cy="26" rx="10" ry="18" fill="${i.isOdd ? '#ffb21e' : '#ff8c00'}" stroke="#c25e00" stroke-width="2" transform="rotate(${i * 30} 50 50)"/>');
  }
  for (var i = 0; i < 8; i++) {
    b.write('<ellipse cx="50" cy="36" rx="7" ry="12" fill="#ffc83d" transform="rotate(${i * 45 + 20} 50 50)"/>');
  }
  b.write('<circle cx="50" cy="50" r="10" fill="#e07800"/></svg>');
  return b.toString();
}();

class Tomato extends StatelessWidget {
  final double size;
  final bool splat;
  const Tomato({super.key, this.size = 36, this.splat = false});
  @override
  Widget build(BuildContext context) => SvgPicture.string(splat ? _splat : _tomato, width: size, height: size);
}

class Marigold extends StatelessWidget {
  final double size;
  const Marigold({super.key, this.size = 36});
  @override
  Widget build(BuildContext context) => SvgPicture.string(_marigold, width: size, height: size);
}

/// A tiny preview of a background for the picker.
class BackdropSwatch extends StatelessWidget {
  final String theme;
  final String? photoUrl;
  const BackdropSwatch({super.key, required this.theme, this.photoUrl});
  @override
  Widget build(BuildContext context) {
    final u = photoUrl;
    if (theme == 'PHOTO' && u != null && u.isNotEmpty) return netImage(u, fit: BoxFit.cover, cacheWidth: 400);
    return ChaupalBackdrop(theme: theme, animate: false);
  }
}

/// The wide hero card on the games screen: the chaupal, Jasoos Chacha with his magnifier, and the sign.
class SpyHeroArt extends StatelessWidget {
  const SpyHeroArt({super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => ClipRect(
          child: Stack(fit: StackFit.expand, children: [
            const ChaupalBackdrop(),
            const Positioned(right: 12, bottom: -8, child: JasoosChacha(size: 128)),
            Positioned(left: 12, top: 12, child: SpyLogo(width: (c.maxWidth * .52).clamp(0, 230).toDouble())),
          ]),
        ),
      );
}
