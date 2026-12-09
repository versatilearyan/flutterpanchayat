/// Couple Room (components/rooms/CoupleRoom.tsx, lib/app/couple-room.ts): a private room for a CP couple. It is a
/// normal voice room marked settings.cpRoom = true (or 💞 at the start of its name). Inside it looks different:
/// - one of five animated romantic scenes as the background (settings.background "cp-…", either partner picks),
/// - just two big seats side by side, with the couple's CP level badge between them,
/// - a YouTube screen to watch videos or listen to music together,
/// - the couple's CP level and days together,
/// - and the gift panel opens on the CP gifts tab.
///
/// Every moving part of a scene is drawn by one painter from one clock (no widget per petal), so it stays light.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/cp/data/cp_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/voice_rooms/state/room_media.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_links.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/watch_together.dart';
import 'package:panchayat/shared/widgets/kit.dart';

const coupleMark = '💞';

/// A Couple Room, from its settings (or the 💞 in its name).
bool isCoupleRoom(VoiceRoom room) => room.settings['cpRoom'] == true || room.name.startsWith(coupleMark);

/// "Aryan & Siddhi" from a Couple Room's name ("💞 Aryan & Siddhi"); any other room's name as it is.
String shownRoomName(VoiceRoom room) => isCoupleRoom(room) ? coupleNames(room) : room.name;
String coupleNames(VoiceRoom room) => room.name.replaceFirst(coupleMark, '').trim();

/// Is this [userId]'s Couple Room: either partner's, whoever of the two made it?
bool isCoupleRoomOf(VoiceRoom room, String? userId) =>
    userId != null && isCoupleRoom(room) && ('${room.settings['cpA'] ?? ''}' == userId || '${room.settings['cpB'] ?? ''}' == userId);

/// May this person go in? Anyone may enter a normal room; a Couple Room only its two partners. (One made before the
/// partners were saved: the server decides.)
bool mayEnterCoupleRoom(VoiceRoom room, String myId) {
  if (!isCoupleRoom(room)) return true;
  final a = '${room.settings['cpA'] ?? ''}', b = '${room.settings['cpB'] ?? ''}';
  return a.isEmpty || b.isEmpty || myId == a || myId == b;
}

/// "💞 Couple Room" on a room's card (the web's CoupleRoomTag): everyone sees the room, only the couple can go in.
class CoupleRoomTag extends StatelessWidget {
  const CoupleRoomTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: const LinearGradient(colors: [Color(0xFFFFF1C9), Color(0xFFE7BC72), Color(0xFF9A6A26)]),
          boxShadow: const [BoxShadow(color: Color(0x73FF5C8A), blurRadius: 6, offset: Offset(0, 1))],
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), gradient: const LinearGradient(colors: [Color(0xFF8A1F45), Color(0xFF3A0F24)])),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.favorite, size: 10, color: Color(0xFFFF5C8A)),
            const SizedBox(width: 4),
            Text('Couple Room', style: body(10, weight: FontWeight.w800, color: const Color(0xFFFFE1EC), height: 1)),
            const SizedBox(width: 4),
            const Icon(LucideIcons.lock, size: 10, color: Color(0xFFF6D899)),
          ]),
        ),
      );
}

const coupleScenes = [
  (id: 'cp-moonlit', label: 'Moonlit Lake', hint: 'A full moon over still water, fireflies'),
  (id: 'cp-roses', label: 'Rose Garden', hint: 'Falling rose petals and soft lights'),
  (id: 'cp-stars', label: 'Starry Night', hint: 'Shooting stars and a pink aurora'),
  (id: 'cp-sakura', label: 'Sakura Dusk', hint: 'Cherry blossoms drifting at sunset'),
  (id: 'cp-candle', label: 'Candlelight', hint: 'Warm candles and floating hearts'),
];

String coupleSceneOf(VoiceRoom room) {
  final bg = room.settings['background'];
  return coupleScenes.any((x) => x.id == bg) ? bg as String : 'cp-moonlit';
}

/// Couple Room: either partner changes the scene; the other sees it at once.
Future<VoiceRoom> setCoupleScene(String scene) async {
  final r = readVoiceRoom(await Api.instance.call('/api/v1/cp/me/room/scene', method: 'PATCH', auth: true, body: {'scene': scene}));
  if (r == null) throw ApiError("The Couple Room answer couldn't be read.", 200, ApiErrorCode.http);
  return r;
}

/* ------------------------------------------------------------------ animated scenes */

/// The same small spread as the web, so the scene looks the same for both partners.
double _rnd(int i, [double k = 1]) => ((sin(i * 12.9898 * k + 78.233) * 43758.5453) % 1 + 1) % 1;

/// Piecewise-linear keyframes (framer-motion's evenly spaced values, or given times).
double _keys(double p, List<double> v, [List<double>? times]) {
  final t = times ?? [for (var i = 0; i < v.length; i++) i / (v.length - 1)];
  if (p <= t.first) return v.first;
  for (var i = 1; i < v.length; i++) {
    if (p <= t[i]) {
      final f = (p - t[i - 1]) / (t[i] - t[i - 1]);
      return v[i - 1] + (v[i] - v[i - 1]) * f;
    }
  }
  return v.last;
}

/// A to-and-fro wave 0 → 1 → 0 over [period] seconds (an eased loop).
double _wave(double t, double period, [double delay = 0]) => .5 - .5 * cos(2 * pi * ((t + delay) / period));

Path _heart(Offset c, double s) {
  final x = c.dx - s / 2, y = c.dy - s / 2;
  return Path()
    ..moveTo(x + s * .5, y + s * .92)
    ..cubicTo(x + s * .1, y + s * .62, x - s * .02, y + s * .38, x + s * .1, y + s * .2)
    ..cubicTo(x + s * .22, y + s * .02, x + s * .45, y + s * .05, x + s * .5, y + s * .25)
    ..cubicTo(x + s * .55, y + s * .05, x + s * .78, y + s * .02, x + s * .9, y + s * .2)
    ..cubicTo(x + s * 1.02, y + s * .38, x + s * .9, y + s * .62, x + s * .5, y + s * .92)
    ..close();
}

/// One of the five scenes, filling its parent. [mini] draws fewer moving parts (for the picker).
class CoupleBackdrop extends StatefulWidget {
  final String scene;
  final bool mini;
  const CoupleBackdrop({super.key, required this.scene, this.mini = false});

  @override
  State<CoupleBackdrop> createState() => _CoupleBackdropState();
}

class _CoupleBackdropState extends State<CoupleBackdrop> with SingleTickerProviderStateMixin {
  // One long clock; the painter works out every part's own loop from the seconds
  late final _c = AnimationController(vsync: this, duration: const Duration(minutes: 10))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: ClipRect(
            child: CustomPaint(
              size: Size.infinite,
              painter: _ScenePainter(scene: widget.scene, mini: widget.mini, clock: _c),
            ),
          ),
        ),
      );
}

class _ScenePainter extends CustomPainter {
  final String scene;
  final bool mini;
  final AnimationController clock;
  _ScenePainter({required this.scene, required this.mini, required this.clock}) : super(repaint: clock);

  int _n(num x) => max(2, (x * (mini ? .4 : 1)).round());

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * 600; // seconds
    final w = size.width, h = size.height;
    final all = Offset.zero & size;
    switch (scene) {
      case 'cp-roses':
        canvas.drawRect(all, Paint()..shader = RadialGradient(center: const Alignment(0, -1), radius: 1.2, colors: const [Color(0xFF7A0F2E), Color(0xFF3A0718), Color(0xFF14040A)], stops: const [0, .55, 1]).createShader(all));
        for (var i = 0; i < _n(10); i++) {
          final d = 30 + _rnd(i, 28) * 50;
          final p = _wave(t, 4 + _rnd(i, 29) * 3, _rnd(i, 30) * 3);
          _glow(canvas, Offset(_rnd(i, 26) * w + d / 2, _rnd(i, 27) * h * .9 + d / 2), d / 2 * (.9 + .2 * p), const Color(0x59FF7896), .2 + .5 * p);
        }
        _falling(canvas, size, t, _n(18), rose: true);
        _hearts(canvas, size, t, _n(6), const Color(0xFFFF6B8F));
      case 'cp-stars':
        canvas.drawRect(all, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF06061A), Color(0xFF140A33), Color(0xFF2A0E3D)]).createShader(all));
        // The aurora: a soft pink-violet band drifting side to side
        final a = _wave(t, 10);
        final band = Rect.fromLTWH(-w * .2 + w * (-.06 + .12 * a), h * .18, w * 1.4, 160);
        // Soft edges from three widening bands (no per-frame blur)
        for (final (k, alpha) in const [(1.0, .35), (.7, .45), (.4, .6)]) {
          final r = Rect.fromCenter(center: band.center, width: band.width * (.6 + .4 * k), height: band.height * k);
          canvas.drawOval(
            r,
            Paint()
              ..shader = const LinearGradient(colors: [Color(0x00FF69B4), Color(0x59FF69B4), Color(0x59A078FF), Color(0x00A078FF)]).createShader(r)
              ..color = Color.fromRGBO(255, 255, 255, alpha * (.6 + .4 * a)),
          );
        }
        _twinkles(canvas, size, t, _n(60));
        for (var i = 0; i < _n(3); i++) {
          // 1.4 s streak, then a pause of 4 + 2.5·i s
          final cycle = 1.4 + 4 + i * 2.5;
          final local = (t - i * 1.7) % cycle;
          if (local < 0 || local > 1.4) continue;
          final p = Curves.easeIn.transform(local / 1.4);
          final o = _keys(local / 1.4, const [0, 1, 0]);
          canvas.save();
          canvas.translate(w - 700 * p, h * (.08 + i * .12) + 300 * p);
          canvas.rotate(-25 * pi / 180);
          final r = const Rect.fromLTWH(0, -1, 112, 2);
          canvas.drawRRect(
            RRect.fromRectAndRadius(r, const Radius.circular(1)),
            Paint()..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: o)]).createShader(r),
          );
          canvas.restore();
        }
        _hearts(canvas, size, t, _n(5), const Color(0xFFC9A0FF));
      case 'cp-sakura':
        canvas.drawRect(all, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A1A4A), Color(0xFFA2486F), Color(0xFFF39A8E), Color(0xFF3B1530)], stops: [0, .45, .75, 1]).createShader(all));
        final sun = Offset(w / 2, h * .44 + 72);
        canvas.drawCircle(
          sun,
          72,
          Paint()
            ..shader = RadialGradient(colors: [const Color(0xFFFFE6C4), const Color(0xFFFFB38A), const Color(0xFFFFB38A).withValues(alpha: 0)], stops: const [0, .6, .72])
                .createShader(Rect.fromCircle(center: sun, radius: 72))
            ..color = Colors.white.withValues(alpha: .8 + .2 * _wave(t, 5)),
        );
        // A branch in the corner
        canvas.save();
        canvas.translate(-16, 0);
        canvas.scale(224 / 220, 192 / 180);
        final branch = Paint()
          ..color = const Color(0xCC3A1424)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(Path()..moveTo(0, 20)..cubicTo(60, 30, 90, 50, 130, 90)..cubicTo(170, 130, 190, 140, 220, 150), branch..strokeWidth = 7);
        canvas.drawPath(Path()..moveTo(70, 40)..cubicTo(90, 20, 110, 15, 130, 18), branch..strokeWidth = 4);
        for (var i = 0; i < 16; i++) {
          canvas.drawCircle(Offset(20 + _rnd(i, 31) * 190, 15 + _rnd(i, 32) * 130), 6 + _rnd(i, 33) * 6, Paint()..color = (_rnd(i, 34) > .5 ? const Color(0xFFFFC3D6) : const Color(0xFFFF9EC2)).withValues(alpha: .72));
        }
        canvas.restore();
        _falling(canvas, size, t, _n(22), rose: false);
      case 'cp-candle':
        canvas.drawRect(all, Paint()..shader = RadialGradient(center: const Alignment(0, 1), radius: 1.2, colors: const [Color(0xFF5A2A0A), Color(0xFF2A1208), Color(0xFF0C0504)], stops: const [0, .5, 1]).createShader(all));
        for (var i = 0; i < _n(14); i++) {
          final d = 16 + _rnd(i, 37) * 40;
          _glow(canvas, Offset(_rnd(i, 35) * w + d / 2, _rnd(i, 36) * h * .7 + d / 2), d / 2, const Color(0x73FFBE64), .15 + .45 * _wave(t, 3 + _rnd(i, 38) * 3, _rnd(i, 39) * 3));
        }
        for (final (i, x) in const [12.0, 78.0].indexed) {
          final cx = w * x / 100 + 14;
          final base = h * .94;
          // The wax
          final wax = Rect.fromLTWH(cx - 14, base - 64, 28, 64);
          canvas.drawRRect(RRect.fromRectAndRadius(wax, const Radius.circular(2)), Paint()..shader = const LinearGradient(colors: [Color(0xFFF3E6C8), Color(0xFFFFFAF0), Color(0xFFE6D3A8)]).createShader(wax));
          // The flame, flickering from its foot
          final p = (t % (1.2 + i * .2)) / (1.2 + i * .2);
          final sy = _keys(p, const [1, 1.18, .92, 1.1, 1]), sx = _keys(p, const [1, .9, 1.05, .95, 1]), rot = _keys(p, const [-2, 2, -1, 1, -2]);
          final foot = Offset(cx, base - 64);
          canvas.drawCircle(foot.translate(0, -14), 34, Paint()..shader = RadialGradient(colors: const [Color(0x73FFAA3C), Color(0x00FFAA3C)]).createShader(Rect.fromCircle(center: foot.translate(0, -14), radius: 34)));
          canvas.save();
          canvas.translate(foot.dx, foot.dy);
          canvas.rotate(rot * pi / 180);
          canvas.scale(sx, sy);
          final flame = const Rect.fromLTWH(-8, -28, 16, 28);
          canvas.drawOval(flame, Paint()..shader = const RadialGradient(center: Alignment(0, .4), colors: [Color(0xFFFFF6C8), Color(0xFFFFB54A), Color(0xFFFF6A1A)], stops: [0, .55, 1]).createShader(flame));
          canvas.restore();
        }
        _hearts(canvas, size, t, _n(8), const Color(0xFFFFB070));
      default: // cp-moonlit
        canvas.drawRect(all, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0B1030), Color(0xFF1D1850), Color(0xFF3A2160), Color(0xFF120C26)], stops: [0, .42, .6, 1]).createShader(all));
        _twinkles(canvas, size, t, _n(36));
        final moon = Offset(w * .74, h * .07 + 40);
        final r = 40 * (1 + .03 * _wave(t, 6));
        canvas.drawCircle(moon, r * 4, Paint()..shader = RadialGradient(colors: const [Color(0x2EB4A0FF), Color(0x00B4A0FF)]).createShader(Rect.fromCircle(center: moon, radius: r * 4)));
        canvas.drawCircle(moon, r * 2, Paint()..shader = RadialGradient(colors: const [Color(0x59FFECB4), Color(0x00FFECB4)]).createShader(Rect.fromCircle(center: moon, radius: r * 2)));
        canvas.drawCircle(moon, r, Paint()..shader = const RadialGradient(center: Alignment(-.2, -.2), colors: [Color(0xFFFFFDF0), Color(0xFFFFE9B8), Color(0xFFE9C98A)], stops: [0, .55, 1]).createShader(Rect.fromCircle(center: moon, radius: r)));
        // The lake, with the moon's reflection shimmering
        final lake = Rect.fromLTWH(0, h * .52, w, h * .48);
        canvas.drawRect(lake, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x001A1846), Color(0xFF1A1846), Color(0xFF0A0A22)], stops: [0, .14, 1]).createShader(lake));
        for (var i = 0; i < _n(7); i++) {
          final p = (t % (3 + i * .4)) / (3 + i * .4);
          final lw = (70 - i * 6) * _keys(p, const [1, 1.35, .85, 1]);
          final o = _keys(p, [.5 - i * .05, .2, .5 - i * .05]).clamp(0.0, 1.0);
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * .74, h * (1 - (40 - i * 4.5) / 100)), width: lw, height: 3), const Radius.circular(2)), Paint()..color = const Color(0xFFFFF1C9).withValues(alpha: o));
        }
        _fireflies(canvas, size, t, _n(16));
    }
    // Keeps the chat readable at the bottom
    if (!mini) {
      final shade = Rect.fromLTWH(0, h * .55, w, h * .45);
      canvas.drawRect(shade, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x8C000000)]).createShader(shade));
    }
  }

  void _glow(Canvas canvas, Offset c, double r, Color color, double opacity) {
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)], stops: const [0, .7]).createShader(Rect.fromCircle(center: c, radius: r))
        ..color = Colors.white.withValues(alpha: opacity.clamp(0.0, 1.0)),
    );
  }

  void _twinkles(Canvas canvas, Size s, double t, int n) {
    final p = Paint()..color = Colors.white;
    for (var i = 0; i < n; i++) {
      final o = .2 + .8 * _wave(t, 2 + _rnd(i, 17) * 3, _rnd(i, 18) * 3);
      final d = 1.5 + _rnd(i, 16) * 2;
      canvas.drawCircle(Offset(_rnd(i, 14) * s.width, _rnd(i, 15) * s.height * .6), d / 2, p..color = Colors.white.withValues(alpha: o));
    }
  }

  void _fireflies(Canvas canvas, Size s, double t, int n) {
    const color = Color(0xFFFFF3A8);
    for (var i = 0; i < n; i++) {
      final dur = 5 + _rnd(i, 6) * 4;
      final p = ((t + dur - _rnd(i, 7) * 5) % dur) / dur;
      final o = _keys(p, const [0, 1, .3, 1, 0]);
      final dx = _keys(p, [0, 14 - _rnd(i, 3) * 28, -10 + _rnd(i, 4) * 20]);
      final dy = _keys(p, [0, -18 - _rnd(i, 5) * 20, -6]);
      final c = Offset(_rnd(i) * s.width + dx, s.height * (.35 + _rnd(i, 2) * .55) + dy);
      canvas.drawCircle(c, 6, Paint()..shader = RadialGradient(colors: [color.withValues(alpha: .6 * o), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: 6)));
      canvas.drawCircle(c, 2, Paint()..color = color.withValues(alpha: o));
    }
  }

  void _falling(Canvas canvas, Size s, double t, int n, {required bool rose}) {
    for (var i = 0; i < n; i++) {
      final dur = 9 + _rnd(i, 12) * 6;
      final p = ((t / dur) + _rnd(i, 13)) % 1;
      final sx = 30 - _rnd(i, 9) * 60, ex = 20 - _rnd(i, 10) * 40, rot = (_rnd(i, 11) > .5 ? 2 : -2) * pi;
      final y = s.height * _keys(p, const [-.06, .5, 1.08]);
      final x = _rnd(i, 8) * s.width + _keys(p, [0, sx, ex]);
      final o = _keys(p, const [0, 1, 1, 0], const [0, .06, .94, 1]);
      final pw = rose ? 13.0 : 10.0, ph = rose ? 16.0 : 10.0;
      canvas.save();
      canvas.translate(x + pw / 2, y + ph / 2);
      canvas.rotate(rot * p);
      final r = Rect.fromCenter(center: Offset.zero, width: pw, height: ph);
      // A petal: two rounded corners, two sharp ones
      final petal = RRect.fromRectAndCorners(r, topLeft: Radius.elliptical(pw * .8, ph * .8), bottomRight: Radius.elliptical(pw * .8, ph * .8), topRight: Radius.circular(rose ? 0 : pw * .1), bottomLeft: Radius.circular(rose ? 0 : pw * .1));
      canvas.drawRRect(
        petal,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: rose ? const [Color(0xFFFF5C7C), Color(0xFFB0123F)] : const [Color(0xFFFFE3EE), Color(0xFFFF9EC2)]).createShader(r)
          ..color = Colors.white.withValues(alpha: o),
      );
      canvas.restore();
    }
  }

  void _hearts(Canvas canvas, Size s, double t, int n, Color color) {
    for (var i = 0; i < n; i++) {
      final dur = 8 + _rnd(i, 23) * 5;
      final p = ((t / dur) + _rnd(i, 24)) % 1;
      final e = Curves.easeOut.transform(p);
      final y = s.height + 30 - _keys(e, const [0, .55, .85], const [0, .6, 1]) * s.height;
      final x = s.width * (.08 + _rnd(i, 19) * .84) + _keys(e, [0, 20 - _rnd(i, 21) * 40, 0], const [0, .6, 1]);
      final sc = _keys(e, const [.6, 1, .8], const [0, .6, 1]);
      final o = _keys(e, const [0, .85, .85, 0], const [0, .12, .6, 1]);
      final d = (14 + _rnd(i, 25) * 12) * sc;
      final path = _heart(Offset(x, y), d);
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: o));
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.scene != scene || old.mini != mini;
}

/* ------------------------------------------------------------------ the two seats */

/// The couple's stage: two big seats (owner and partner), their CP badge between them, and their CP level and days.
class CoupleStage extends StatefulWidget {
  final double scale;
  final Widget Function(int index, double size) seat;
  final bool showInvite;
  final VoidCallback onInvite;

  /// Who sits on the two seats, and you.
  final String? x, y;
  final String me;

  /// The CP badge was tapped: the Love Home of this person.
  final void Function(String personId) onHeart;
  const CoupleStage({
    super.key,
    this.scale = 1,
    required this.seat,
    required this.x,
    required this.y,
    required this.me,
    required this.showInvite,
    required this.onInvite,
    required this.onHeart,
  });

  @override
  State<CoupleStage> createState() => _CoupleStageState();
}

class _CoupleStageState extends State<CoupleStage> {
  CpFull? _couple;

  @override
  void initState() {
    super.initState();
    cpMine().then((c) {
      if (mounted) setState(() => _couple = c);
    }, onError: (_) {});
  }

  /// The same CP badge an ordinary room shows between partners. Here it always shows: the couple's level once known.
  Widget _heart(double size) {
    final x = widget.x, y = widget.y;
    final social = RoomSocial.instance;
    if (x != null) social.need(x, widget.me);
    return ListenableBuilder(
      listenable: social,
      builder: (context, _) {
        final lv = x != null && y != null ? social.cpLevelBetween(x, y) : null;
        final someone = x ?? y;
        return CpLink(gap: (70 * widget.scale).roundToDouble(), size: size, level: max(1, lv ?? _couple?.level ?? 1), onOpen: someone == null ? null : () => widget.onHeart(someone));
      },
    );
  }

  Widget _chip(Widget child, {Gradient? gradient}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: gradient == null ? Colors.black.withValues(alpha: .35) : null,
          gradient: gradient,
          border: gradient == null ? Border.all(color: Colors.white.withValues(alpha: .15)) : null,
          boxShadow: gradient == null ? null : const [BoxShadow(color: Color(0xCCFF5C8A), blurRadius: 16, offset: Offset(0, 6), spreadRadius: -6)],
        ),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final size = (96 * widget.scale).roundToDouble();
    final c = _couple;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .35), border: Border.all(color: const Color(0x66FF8FB0))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.favorite, size: 14, color: Color(0xFFFF5C8A)),
            const SizedBox(width: 6),
            Text('Couple Room', style: body(11.5, weight: FontWeight.w800, color: const Color(0xFFFFD1DF))),
            if (c != null) Text(' · Lv${c.level} · ${cpDaysOf(c.since)} days', style: body(11.5, weight: FontWeight.w800, color: P.cream.withValues(alpha: .8))),
          ]),
        ),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          widget.seat(0, size),
          _heart(size),
          widget.seat(1, size),
        ]),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 6, children: [
          if (widget.showInvite)
            GestureDetector(
              onTap: widget.onInvite,
              child: _chip(
                gradient: const LinearGradient(colors: [Color(0xFFFF5C8A), Color(0xFFFF8A5C)]),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(LucideIcons.userPlus, size: 14, color: Colors.white),
                  const SizedBox(width: 6),
                  Text('Invite your partner', style: body(12, weight: FontWeight.w700, color: Colors.white)),
                ]),
              ),
            ),
        ]),
      ]),
    );
  }
}

/// The couple's screen: a YouTube video to watch together, or "Music" to keep it playing as a small bar and just
/// listen. Whoever may control the room picks, plays and pauses for both (the room's YouTube mode; the couple keeps this
/// room's look and seats). Anyone else's pick plays on their own phone only.
class CoupleScreen extends StatefulWidget {
  final RoomSession session;
  final RoomMediaController media;
  final void Function(String) toast;
  const CoupleScreen({super.key, required this.session, required this.media, required this.toast});

  @override
  State<CoupleScreen> createState() => CoupleScreenState();
}

class CoupleScreenState extends State<CoupleScreen> {
  /// What you picked, shown at once: until the room's shared copy arrives, or for good when only you can see it.
  ({String id, String title})? _mine;
  bool _localOnly = false;
  bool _music = false;

  @override
  void initState() {
    super.initState();
    m.addListener(_arrived);
  }

  @override
  void dispose() {
    m.removeListener(_arrived);
    super.dispose();
  }

  /// The room's shared copy is here: it takes over from yours.
  void _arrived() {
    if (_mine != null && !_localOnly && m.video?.id == _mine!.id) _mine = null;
  }

  /// The player keeps running when it moves between the big and the small place.
  final _player = GlobalKey();

  RoomMediaController get m => widget.media;
  bool get _staff => widget.session.isStaff;

  void add() => openAddVideo(context, m, onAdd: _pick);

  Future<void> _pick(String id, String title) async {
    if (!_staff) {
      setState(() {
        _mine = (id: id, title: title);
        _localOnly = true;
      });
      widget.toast('Sirf room owner dono ke liye video laga sakta hai. Yeh sirf aapke phone pe chalega.');
      return;
    }
    // Plays here at once; the shared copy takes over as soon as the room has it
    setState(() {
      _mine = (id: id, title: title);
      _localOnly = false;
    });
    // The server keeps the video only in YouTube mode; the update reaches both partners
    final err = (m.mode == 'WATCH' ? null : await m.setMode('WATCH')) ?? await m.setVideo(id, title);
    if (!mounted || err == null) return;
    setState(() => _localOnly = true);
    widget.toast('$err Video sirf aapke phone pe chalega.');
  }

  Future<void> _close() async {
    if (_mine != null && _localOnly) return setState(() => _mine = null);
    if (!_staff) return;
    _mine = null;
    if (m.video != null) await m.removeVideo();
    // Back to an ordinary voice room once the screen is closed
    if (m.mode == 'WATCH') await m.setMode('VOICE');
  }

  Widget _pill(IconData icon, String label, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: P.cream.withValues(alpha: .09), borderRadius: BorderRadius.circular(99)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 12, color: P.cream),
            const SizedBox(width: 4),
            Text(label, style: body(11, weight: FontWeight.w700, color: P.cream)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m,
        builder: (context, _) {
          final shared = m.video;
          final title = _mine?.title ?? shared?.title;
          if (title == null) {
            if (m.mode != 'WATCH' || !_staff) return const SizedBox.shrink();
            // YouTube mode is on but nothing plays yet: the place to add the link
            return Container(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x66FF8FB0))),
              child: Row(spacing: 10, children: [
                const YouTubeMark(width: 24, height: 16),
                Expanded(child: Text('YouTube video saath mein dekho', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w600, color: P.cream))),
                GestureDetector(
                  onTap: add,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(color: const Color(0xFF14B8A6), borderRadius: BorderRadius.circular(99)),
                    child: Text('Add a video', style: body(12, weight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
                GestureDetector(onTap: _close, child: Icon(LucideIcons.x, size: 18, color: P.cream)),
              ]),
            );
          }
          final player = YouTubePlayerView(key: _player, media: m, canControl: _staff, onChooseAnother: add, localId: _mine != null && _mine!.id != shared?.id ? _mine!.id : null);
          final own = _mine != null && _localOnly;
          // While typing the video is the small bar, so the keyboard leaves room for the chat
          final small = _music || View.of(context).viewInsets.bottom > 0;
          return Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x66FF8FB0))),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (small)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 96, height: 54, child: player)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const Icon(LucideIcons.music2, size: 12, color: Color(0xFFFFB3C8)),
                          const SizedBox(width: 4),
                          Text('NOW PLAYING', style: body(10.5, weight: FontWeight.w700, color: const Color(0xFFFFB3C8), letterSpacing: 1.26)),
                        ]),
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w600, color: P.cream)),
                      ]),
                    ),
                  ]),
                )
              else
                AspectRatio(aspectRatio: 16 / 9, child: player),
              Padding(
                padding: small ? const EdgeInsets.fromLTRB(8, 0, 8, 8) : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(spacing: 6, children: [
                  if (!small) const YouTubeMark(width: 20, height: 14),
                  Expanded(child: small ? const SizedBox() : Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w600, color: P.cream))),
                  _pill(_music ? LucideIcons.video : LucideIcons.music2, _music ? 'Video' : 'Music', () => setState(() => _music = !_music)),
                  if (_staff || own) ...[
                    _pill(LucideIcons.refreshCw, 'Change', add),
                    GestureDetector(
                      onTap: _close,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(color: P.cream.withValues(alpha: .09), shape: BoxShape.circle),
                        child: Icon(LucideIcons.x, size: 14, color: P.cream),
                      ),
                    ),
                  ],
                ]),
              ),
              if (own)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                  child: Text('Sirf aapke phone pe chal raha hai', style: body(10.5, color: P.cream.withValues(alpha: .55))),
                ),
            ]),
          );
        },
      );
}

/// The Couple Room mark: a gold-rimmed maroon medallion with a lock (or heart) and a small glowing heart.
class CoupleIcon extends StatelessWidget {
  final bool lock;
  final double size;
  const CoupleIcon({super.key, this.lock = true, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final g = (size * .46).roundToDouble();
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF1C9), Color(0xFFE7BC72), Color(0xFF9A6A26)], stops: [0, .45, 1]),
            boxShadow: const [BoxShadow(color: Color(0xB3FF5C8A), blurRadius: 16, offset: Offset(0, 6), spreadRadius: -6)],
          ),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const RadialGradient(center: Alignment(0, -.4), radius: .9, colors: [Color(0xFF8A1F45), Color(0xFF3A0F24), Color(0xFF1A0816)], stops: [0, .65, 1]),
            ),
            child: lock
                ? Icon(LucideIcons.lock, size: g, color: const Color(0xFFF6D899))
                : Icon(Icons.favorite, size: g, color: const Color(0xFFFF5C8A), shadows: const [Shadow(color: Color(0xFFFF5C8A), blurRadius: 6)]),
          ),
        ),
        if (lock)
          Positioned(
            right: -4,
            bottom: -4,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF1A0816), border: Border.all(color: const Color(0xB3E7BC72))),
              child: Icon(Icons.favorite, size: size * .22, color: const Color(0xFFFF5C8A)),
            ),
          ),
      ]),
    );
  }
}

/// Either partner picks the couple's scene (saved on the server, so both see it). [onRoom] gets the updated room.
Future<void> openCoupleSceneSheet(BuildContext context, {required String current, required void Function(VoiceRoom) onRoom, required void Function(String) toast}) =>
    openSheet<void>(
      context,
      title: 'Change background',
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: (MediaQuery.sizeOf(sheet).width - 52) / 2 / 128,
          children: [
            for (final sc in coupleScenes)
              GestureDetector(
                onTap: () {
                  Navigator.pop(sheet);
                  setCoupleScene(sc.id).then(onRoom, onError: (_) => toast('Scene change nahi hua. Dobara try karo.'));
                },
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: current == sc.id ? const Color(0xFFFF8FB0) : Colors.white.withValues(alpha: .1), width: 2),
                  ),
                  child: Stack(children: [
                    Positioned.fill(child: CoupleBackdrop(scene: sc.id, mini: true)),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xCC000000), Color(0x00000000)])),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(sc.label, style: body(13, weight: FontWeight.w800, color: Colors.white)),
                          Text(sc.hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, color: Colors.white.withValues(alpha: .7))),
                        ]),
                      ),
                    ),
                    if (current == sc.id)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xFFFF5C8A), borderRadius: BorderRadius.circular(99)),
                          child: Text('ON', style: body(10, weight: FontWeight.w900, color: Colors.white)),
                        ),
                      ),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
