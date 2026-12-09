/// A small copy of the browser's CanvasRenderingContext2D on top of Flutter's own [Canvas], so the Gaddaar village
/// (the web's components/games/gaddar/village3d.ts and GaddarField.tsx) is drawn by the same code, line for line,
/// natively. Only what those files use is here.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show Matrix4;

/* ---------------- colours ---------------- */

final Map<String, Color> _colorCache = {};

/// A CSS colour: #rgb, #rrggbb, #rrggbbaa, rgb(), rgba() or a few names. Unknown → grey.
Color cssColor(String s) {
  final hit = _colorCache[s];
  if (hit != null) return hit;
  final c = _parse(s.trim().toLowerCase());
  if (_colorCache.length > 4000) _colorCache.clear();
  return _colorCache[s] = c;
}

Color _parse(String s) {
  if (s.startsWith('#')) {
    var h = s.substring(1);
    if (h.length == 3 || h.length == 4) h = h.split('').map((c) => '$c$c').join();
    final v = int.tryParse(h, radix: 16);
    if (v == null) return const Color(0xFF808080);
    if (h.length == 6) return Color(0xFF000000 | v);
    if (h.length == 8) return Color(((v & 0xFF) << 24) | (v >> 8));
    return const Color(0xFF808080);
  }
  final m = RegExp(r'^rgba?\(([^)]*)\)$').firstMatch(s);
  if (m != null) {
    final p = m[1]!.split(RegExp(r'[,\s/]+')).where((x) => x.isNotEmpty).toList();
    double n(int i, [double d = 0]) => i < p.length ? (double.tryParse(p[i].replaceAll('%', '')) ?? d) : d;
    final a = p.length > 3 ? (p[3].endsWith('%') ? n(3) / 100 : n(3, 1)) : 1.0;
    return Color.fromARGB((a.clamp(0, 1) * 255).round(), n(0).round().clamp(0, 255), n(1).round().clamp(0, 255), n(2).round().clamp(0, 255));
  }
  return switch (s) {
    'white' => const Color(0xFFFFFFFF),
    'black' => const Color(0xFF000000),
    'transparent' => const Color(0x00000000),
    'red' => const Color(0xFFFF0000),
    _ => const Color(0xFF808080),
  };
}

/* ---------------- gradients ---------------- */

class CanvasGradient {
  final bool radial;
  final double x0, y0, r0, x1, y1, r1;
  final List<double> _stops = [];
  final List<Color> _colors = [];
  CanvasGradient._linear(this.x0, this.y0, this.x1, this.y1)
      : radial = false,
        r0 = 0,
        r1 = 0;
  CanvasGradient._radial(this.x0, this.y0, this.r0, this.x1, this.y1, this.r1) : radial = true;

  void addColorStop(num offset, String color) {
    _stops.add(offset.toDouble().clamp(0, 1));
    _colors.add(cssColor(color));
  }

  ui.Shader _shader(Matrix4 m) {
    final colors = _colors.isEmpty ? const [Color(0x00000000), Color(0x00000000)] : (_colors.length == 1 ? [_colors[0], _colors[0]] : _colors);
    final stops = _stops.isEmpty ? const [0.0, 1.0] : (_stops.length == 1 ? [0.0, 1.0] : _stops);
    final storage = m.storage;
    if (!radial) return ui.Gradient.linear(Offset(x0, y0), Offset(x1, y1), colors, stops, TileMode.clamp, storage);
    // Canvas radial gradients go from circle 0 to circle 1. Flutter: centre/radius plus an optional focal circle.
    if (r1 <= 0) return ui.Gradient.radial(Offset(x1, y1), .001, colors, stops, TileMode.clamp, storage);
    if (r0 <= 0 && x0 == x1 && y0 == y1) return ui.Gradient.radial(Offset(x1, y1), r1, colors, stops, TileMode.clamp, storage);
    if (x0 == x1 && y0 == y1) {
      // Same centre, inner radius r0: squeeze the stops into [r0/r1, 1]
      final k = (r0 / r1).clamp(0.0, 1.0);
      return ui.Gradient.radial(Offset(x1, y1), r1, colors, [for (final s in stops) k + s * (1 - k)], TileMode.clamp, storage);
    }
    return ui.Gradient.radial(Offset(x1, y1), r1, colors, stops, TileMode.clamp, storage, Offset(x0, y0), r0);
  }
}

/* ---------------- the context ---------------- */

class _State {
  Object fillStyle = '#000';
  Object strokeStyle = '#000';
  double lineWidth = 1, globalAlpha = 1;
  String font = '10px sans-serif', textAlign = 'start', lineJoin = 'miter', lineCap = 'butt';
  Matrix4 m = Matrix4.identity();
  _State copy() => _State()
    ..fillStyle = fillStyle
    ..strokeStyle = strokeStyle
    ..lineWidth = lineWidth
    ..globalAlpha = globalAlpha
    ..font = font
    ..textAlign = textAlign
    ..lineJoin = lineJoin
    ..lineCap = lineCap
    ..m = m.clone();
}

/// One text measurement: `measureText(t).width`.
class TextMetrics {
  final double width;
  const TextMetrics(this.width);
}

class Ctx2D {
  final Canvas canvas;
  _State _s = _State();
  final List<_State> _stack = [];
  Path _path = Path();

  /// Where the current sub-path started and the pen is (for arcs joining with a line, like the browser).
  Offset? _pen;

  Ctx2D(this.canvas);

  // Styles
  Object get fillStyle => _s.fillStyle;
  set fillStyle(Object v) => _s.fillStyle = v;
  Object get strokeStyle => _s.strokeStyle;
  set strokeStyle(Object v) => _s.strokeStyle = v;
  num get lineWidth => _s.lineWidth;
  set lineWidth(num v) => _s.lineWidth = v.toDouble();
  num get globalAlpha => _s.globalAlpha;
  set globalAlpha(num v) => _s.globalAlpha = v.toDouble().clamp(0, 1);
  String get font => _s.font;
  set font(String v) => _s.font = v;
  String get textAlign => _s.textAlign;
  set textAlign(String v) => _s.textAlign = v;
  set lineJoin(String v) => _s.lineJoin = v;
  set lineCap(String v) => _s.lineCap = v;
  set textBaseline(String v) {}

  // State
  void save() {
    _stack.add(_s.copy());
    canvas.save();
  }

  void restore() {
    if (_stack.isEmpty) return;
    _s = _stack.removeLast();
    canvas.restore();
  }

  void translate(num x, num y) {
    canvas.translate(x.toDouble(), y.toDouble());
    _s.m.translateByDouble(x.toDouble(), y.toDouble(), 0, 1);
  }

  void scale(num x, num y) {
    canvas.scale(x.toDouble(), y.toDouble());
    _s.m.scaleByDouble(x.toDouble(), y.toDouble(), 1, 1);
  }

  void rotate(num a) {
    canvas.rotate(a.toDouble());
    _s.m.rotateZ(a.toDouble());
  }

  /// Only the transform a/d/e/f form these files use (scale + translate, no skew).
  void setTransform(num a, num b, num c, num d, num e, num f) {
    // Undo the current transform, then apply the new one
    final inv = Matrix4.tryInvert(_s.m);
    if (inv != null) canvas.transform(inv.storage);
    final m = Matrix4.identity()
      ..setEntry(0, 0, a.toDouble())
      ..setEntry(1, 0, b.toDouble())
      ..setEntry(0, 1, c.toDouble())
      ..setEntry(1, 1, d.toDouble())
      ..setEntry(0, 3, e.toDouble())
      ..setEntry(1, 3, f.toDouble());
    canvas.transform(m.storage);
    _s.m = m;
  }

  // Paths
  void beginPath() {
    _path = Path();
    _pen = null;
  }

  void moveTo(num x, num y) {
    _path.moveTo(x.toDouble(), y.toDouble());
    _pen = Offset(x.toDouble(), y.toDouble());
  }

  void lineTo(num x, num y) {
    if (_pen == null) return moveTo(x, y);
    _path.lineTo(x.toDouble(), y.toDouble());
    _pen = Offset(x.toDouble(), y.toDouble());
  }

  void quadraticCurveTo(num cx, num cy, num x, num y) {
    if (_pen == null) moveTo(cx, cy);
    _path.quadraticBezierTo(cx.toDouble(), cy.toDouble(), x.toDouble(), y.toDouble());
    _pen = Offset(x.toDouble(), y.toDouble());
  }

  void bezierCurveTo(num c1x, num c1y, num c2x, num c2y, num x, num y) {
    if (_pen == null) moveTo(c1x, c1y);
    _path.cubicTo(c1x.toDouble(), c1y.toDouble(), c2x.toDouble(), c2y.toDouble(), x.toDouble(), y.toDouble());
    _pen = Offset(x.toDouble(), y.toDouble());
  }

  void closePath() {
    _path.close();
  }

  void rect(num x, num y, num w, num h) {
    _path.addRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()));
    _pen = Offset(x.toDouble(), y.toDouble());
  }

  /// [r]: one radius, or a list [all], [tl/br, tr/bl], [tl, tr/bl, br] or [tl, tr, br, bl], like the browser.
  void roundRect(num x, num y, num w, num h, [Object r = 0]) {
    final lim = math.min(w.abs(), h.abs()) / 2;
    double c(num v) => math.max(0.0, math.min(v.toDouble(), lim));
    final l = r is List ? [for (final v in r) c(v as num)] : [c(r as num)];
    final (tl, tr, br, bl) = switch (l.length) {
      1 => (l[0], l[0], l[0], l[0]),
      2 => (l[0], l[1], l[0], l[1]),
      3 => (l[0], l[1], l[2], l[1]),
      _ => (l[0], l[1], l[2], l[3]),
    };
    _path.addRRect(RRect.fromRectAndCorners(Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()),
        topLeft: Radius.circular(tl), topRight: Radius.circular(tr), bottomRight: Radius.circular(br), bottomLeft: Radius.circular(bl)));
    _pen = Offset(x.toDouble(), y.toDouble());
  }

  void arc(num x, num y, num r, num a0, num a1, [bool ccw = false]) => ellipse(x, y, r, r, 0, a0, a1, ccw);

  void ellipse(num x, num y, num rx, num ry, num rot, num a0, num a1, [bool ccw = false]) {
    final cx = x.toDouble(), cy = y.toDouble(), rX = rx.toDouble().abs(), rY = ry.toDouble().abs();
    var start = a0.toDouble(), end = a1.toDouble();
    const tau = math.pi * 2;
    double sweep;
    if (!ccw) {
      sweep = end - start;
      if (sweep >= tau) {
        sweep = tau;
      } else {
        while (sweep < 0) {
          sweep += tau;
        }
      }
    } else {
      sweep = end - start;
      if (sweep <= -tau) {
        sweep = -tau;
      } else {
        while (sweep > 0) {
          sweep -= tau;
        }
      }
    }
    Offset at(double a) {
      final px = math.cos(a) * rX, py = math.sin(a) * rY;
      final r = rot.toDouble();
      return Offset(cx + px * math.cos(r) - py * math.sin(r), cy + px * math.sin(r) + py * math.cos(r));
    }

    final p0 = at(start);
    if (_pen == null) {
      _path.moveTo(p0.dx, p0.dy);
    } else {
      _path.lineTo(p0.dx, p0.dy);
    }
    if (sweep.abs() >= tau - 1e-9) {
      // A full ellipse: two halves (one arcTo can't draw 360°)
      _arcSeg(cx, cy, rX, rY, rot.toDouble(), start, sweep / 2);
      _arcSeg(cx, cy, rX, rY, rot.toDouble(), start + sweep / 2, sweep / 2);
    } else if (sweep != 0) {
      _arcSeg(cx, cy, rX, rY, rot.toDouble(), start, sweep);
    }
    _pen = at(start + sweep);
  }

  void _arcSeg(double cx, double cy, double rx, double ry, double rot, double start, double sweep) {
    if (rot == 0) {
      _path.arcTo(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2), start, sweep, false);
      return;
    }
    final seg = Path()..arcTo(Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2), start, sweep, true);
    final m = Matrix4.identity()
      ..translateByDouble(cx, cy, 0, 1)
      ..rotateZ(rot);
    _path.extendWithPath(seg, Offset.zero, matrix4: m.storage);
  }

  // Drawing
  Paint _paint(Object style, PaintingStyle ps) {
    final p = Paint()
      ..style = ps
      ..isAntiAlias = true;
    if (style is CanvasGradient) {
      p.shader = style._shader(Matrix4.identity());
      if (_s.globalAlpha < 1) p.color = Color.fromRGBO(0, 0, 0, _s.globalAlpha);
    } else {
      final c = cssColor(style.toString());
      p.color = _s.globalAlpha < 1 ? c.withValues(alpha: c.a * _s.globalAlpha) : c;
    }
    if (ps == PaintingStyle.stroke) {
      p
        ..strokeWidth = _s.lineWidth
        ..strokeJoin = switch (_s.lineJoin) { 'round' => StrokeJoin.round, 'bevel' => StrokeJoin.bevel, _ => StrokeJoin.miter }
        ..strokeCap = switch (_s.lineCap) { 'round' => StrokeCap.round, 'square' => StrokeCap.square, _ => StrokeCap.butt };
    }
    return p;
  }

  void fill([Path? path]) => canvas.drawPath(path ?? _path, _paint(_s.fillStyle, PaintingStyle.fill));
  void stroke([Path? path]) => canvas.drawPath(path ?? _path, _paint(_s.strokeStyle, PaintingStyle.stroke));
  void clip() => canvas.clipPath(_path);

  void fillRect(num x, num y, num w, num h) => canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()), _paint(_s.fillStyle, PaintingStyle.fill));
  void strokeRect(num x, num y, num w, num h) => canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()), _paint(_s.strokeStyle, PaintingStyle.stroke));
  void clearRect(num x, num y, num w, num h) => canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()), Paint()..blendMode = BlendMode.clear);

  CanvasGradient createLinearGradient(num x0, num y0, num x1, num y1) => CanvasGradient._linear(x0.toDouble(), y0.toDouble(), x1.toDouble(), y1.toDouble());
  CanvasGradient createRadialGradient(num x0, num y0, num r0, num x1, num y1, num r1) =>
      CanvasGradient._radial(x0.toDouble(), y0.toDouble(), r0.toDouble(), x1.toDouble(), y1.toDouble(), r1.toDouble());

  // Text
  TextStyle _textStyle(Color? color, {Paint? foreground}) {
    // "800 26px sans-serif", "bold 12px system-ui"
    final f = _s.font;
    final size = double.tryParse(RegExp(r'([\d.]+)px').firstMatch(f)?[1] ?? '') ?? 10;
    var weight = FontWeight.w400;
    final w = RegExp(r'\b([1-9]00)\b').firstMatch(f)?[1];
    if (w != null) {
      weight = FontWeight.values[(int.parse(w) ~/ 100 - 1).clamp(0, 8)];
    } else if (f.contains('bold')) {
      weight = FontWeight.w700;
    }
    return TextStyle(fontSize: size, fontWeight: weight, color: color, foreground: foreground, height: 1);
  }

  TextPainter _tp(String t, TextStyle st) => TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.ltr, maxLines: 1)..layout();

  Offset _textAt(TextPainter tp, num x, num y) {
    final dx = switch (_s.textAlign) { 'center' => -tp.width / 2, 'right' || 'end' => -tp.width, _ => 0.0 };
    // Alphabetic baseline at y, like the canvas default
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    return Offset(x.toDouble() + dx, y.toDouble() - base);
  }

  void fillText(String t, num x, num y) {
    final style = _s.fillStyle;
    final c = style is CanvasGradient ? const Color(0xFFFFFFFF) : cssColor(style.toString());
    final tp = _tp(t, _textStyle(_s.globalAlpha < 1 ? c.withValues(alpha: c.a * _s.globalAlpha) : c));
    tp.paint(canvas, _textAt(tp, x, y));
  }

  void strokeText(String t, num x, num y) {
    final tp = _tp(t, _textStyle(null, foreground: _paint(_s.strokeStyle, PaintingStyle.stroke)));
    tp.paint(canvas, _textAt(tp, x, y));
  }

  TextMetrics measureText(String t) => TextMetrics(_tp(t, _textStyle(const Color(0xFF000000))).width);

  // Pictures
  void drawImage(ui.Image img, num x, num y, [num? w, num? h]) {
    final dst = Rect.fromLTWH(x.toDouble(), y.toDouble(), (w ?? img.width).toDouble(), (h ?? img.height).toDouble());
    final p = Paint()..filterQuality = FilterQuality.medium;
    if (_s.globalAlpha < 1) p.color = Color.fromRGBO(0, 0, 0, _s.globalAlpha);
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, p);
  }
}

extension Ctx2DSource on Ctx2D {
  /// drawImage(img, sx, sy, sw, sh, dx, dy, dw, dh): part of a picture into a box.
  void drawImagePart(ui.Image img, num sx, num sy, num sw, num sh, num dx, num dy, num dw, num dh) {
    final p = Paint()..filterQuality = FilterQuality.medium;
    if (globalAlpha < 1) p.color = Color.fromRGBO(0, 0, 0, globalAlpha.toDouble());
    canvas.drawImageRect(img, Rect.fromLTWH(sx.toDouble(), sy.toDouble(), sw.toDouble(), sh.toDouble()), Rect.fromLTWH(dx.toDouble(), dy.toDouble(), dw.toDouble(), dh.toDouble()), p);
  }
}

/// Draws [paint] into a picture of [w]×[h] pixels (the web's off-screen canvas).
Future<ui.Image> offscreen(int w, int h, void Function(Ctx2D c) paint) {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  paint(Ctx2D(canvas));
  final pic = rec.endRecording();
  return pic.toImage(math.max(1, w), math.max(1, h)).whenComplete(pic.dispose);
}

/// The alpha of every pixel (for the web's getImageData mask).
Future<Uint8List?> alphaOf(ui.Image img) async {
  final d = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (d == null) return null;
  final px = d.buffer.asUint8List();
  final out = Uint8List(img.width * img.height);
  for (var i = 0; i < out.length; i++) {
    out[i] = px[i * 4 + 3];
  }
  return out;
}
