// A line-for-line port of the web village (components/games/gaddar/village3d.ts); its names and style are kept on purpose.
// ignore_for_file: curly_braces_in_flow_control_structures, constant_identifier_names, non_constant_identifier_names, slash_for_doc_comments, prefer_function_declarations_over_variables, prefer_const_declarations
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:panchayat/features/games/gaddar/canvas2d.dart';
import 'package:panchayat/features/games/gaddar/gaddar_api.dart';
import 'package:panchayat/features/games/gaddar/js_math.dart';
import 'dart:math' as math;

/**
 * The village in 3D (an oblique "3/4" view, drawn on a 2D canvas so phones stay smooth).
 *
 * - drawGround: everything flat (grass, sand, floors, roads, crop rows, the chaupal, vents and the soft shadows of
 *   everything tall). Drawn once into one big picture.
 * - buildSprites: everything tall (buildings, trees, the well, pillars, walls, furniture), each drawn once into its own
 *   small picture. Every frame these are only copied, sorted with the people by how far down the map they stand, so
 *   people walk behind a haveli and in front of it.
 *
 * Collision is untouched: the server's wall rectangles are the footprint on the ground; height only goes up the screen.
 * Light comes from the top left: the tops are brightest, the fronts a little darker, the right sides darkest, and
 * shadows fall to the bottom right.
 */

/// How far right a point moves per unit of height (gives the side faces).
const K = 0.14;

/* ---------------- small helpers ---------------- */

/// The web's mulberry32: the same seed gives the same village on every phone.
double Function() rng(int seed) {
  var a = seed & 0xFFFFFFFF;
  return () {
    a = (a + 0x6d2b79f5) & 0xFFFFFFFF;
    var t = a;
    t = jsImul(t ^ (t >>> 15), t | 1) & 0xFFFFFFFF;
    t = (t ^ (t + jsImul(t ^ (t >>> 7), t | 61))) & 0xFFFFFFFF;
    return ((t ^ (t >>> 14)) & 0xFFFFFFFF) / 4294967296;
  };
}

int seedOf(String s) {
  var h = 2166136261;
  for (final c in s.runes) {
    h = jsImul(h ^ c, 16777619);
  }
  return h & 0xFFFFFFFF;
}

final _hexCache = <String, List<int>>{};
List<int> hex(String c) => _hexCache.putIfAbsent(c, () {
      final m = RegExp(r'^#?([0-9a-f]{6})$', caseSensitive: false).firstMatch(c.trim());
      if (m == null) return const [128, 128, 128];
      final n = int.parse(m[1]!, radix: 16);
      return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
    });

/// amt > 0 lightens toward white, < 0 darkens toward black.
String shade(String c, num amt, [num alpha = 1]) {
  final [r, g, b] = hex(c);
  int f(int v) => jsRound(amt >= 0 ? v + (255 - v) * amt : v * (1 + amt));
  return 'rgba(${f(r)},${f(g)},${f(b)},$alpha)';
}

void poly(Ctx2D ctx, List<List<num>> pts, Object fill, [String? stroke, num lw = 1.5]) {
  ctx.beginPath();
  ctx.moveTo(pts[0][0], pts[0][1]);
  for (var i = 1; i < pts.length; i++) {
    ctx.lineTo(pts[i][0], pts[i][1]);
  }
  ctx.closePath();
  ctx.fillStyle = fill;
  ctx.fill();
  if (stroke != null) {
    ctx.strokeStyle = stroke;
    ctx.lineWidth = lw;
    ctx.stroke();
  }
}

/// A solid block standing on the footprint (x, y, w, h), H tall. Returns where its top face is.
({num tx, num ty}) box(Ctx2D ctx, num x, num y, num w, num h, num H, Object top, Object front, Object side, [String edge = 'rgba(20,12,8,0.45)']) {
  final s = K * H;
  // right side
  poly(ctx, [[x + w, y + h], [x + w, y], [x + w + s, y - H], [x + w + s, y + h - H]], side, edge, 1.2);
  // front
  poly(ctx, [[x, y + h], [x + w, y + h], [x + w + s, y + h - H], [x + s, y + h - H]], front, edge, 1.2);
  // top
  poly(ctx, [[x + s, y - H], [x + w + s, y - H], [x + w + s, y + h - H], [x + s, y + h - H]], top, edge, 1.2);
  return (tx: x + s, ty: y - H);
}

/// A point on the front face: u across (0..1), v up (0..1).
List<num> onFront(num x, num y, num w, num h, num H, num u, num v) => [x + w * u + K * H * v, y + h - H * v];

CanvasGradient frontGrad(Ctx2D ctx, num x, num y, num h, num H, String c) {
  final g = ctx.createLinearGradient(0, y + h - H, 0, y + h);
  g.addColorStop(0, shade(c, 0.06));
  g.addColorStop(1, shade(c, -0.22));
  return g;
}

/* ---------------- ground ---------------- */

bool isGreen(String c) {
  final [r, g, b] = hex(c);
  return g > r && g > b;
}

/** The flat village: drawn once. */
dynamic drawGround(Ctx2D ctx, GaddarMap m) {
  final R = rng(seedOf(m.id));
  ctx.fillStyle = m.ground;
  ctx.fillRect(0, 0, m.w, m.h);
  // Large soft patches so the ground isn't one flat colour
  for (var i = 0; i < 40; i++) {
    final x = R() * m.w, y = R() * m.h, r = 80 + R() * 220;
    final g = ctx.createRadialGradient(x, y, 0, x, y, r);
    g.addColorStop(0, R() < 0.5 ? shade(m.ground, 0.12, 0.5) : shade(m.ground, -0.18, 0.5));
    g.addColorStop(1, shade(m.ground, 0, 0));
    ctx.fillStyle = g;
    ctx.fillRect(x - r, y - r, r * 2, r * 2);
  }
  // Fine grain: grass blades on green ground, grains of sand otherwise
  final green = isGreen(m.ground);
  final n = jsRound((m.w * m.h) / (green ? 260 : 420));
  for (var i = 0; i < n; i++) {
    final x = R() * m.w, y = R() * m.h;
    if (green) {
      ctx.strokeStyle = R() < 0.55 ? shade(m.ground, 0.22 + R() * 0.15, 0.55) : shade(m.ground, -0.3, 0.5);
      ctx.lineWidth = 1.2;
      ctx.beginPath();
      ctx.moveTo(x, y);
      ctx.lineTo(x + (R() - 0.5) * 4, y - 3 - R() * 5);
      ctx.stroke();
    } else {
      ctx.fillStyle = R() < 0.5 ? shade(m.ground, 0.25, 0.5) : shade(m.ground, -0.25, 0.45);
      ctx.fillRect(x, y, 1.6, 1.6);
    }
  }
  if (green) {
    // little wild flowers
    final cols = ["#f6e05e", "#ffffff", "#f08ab8", "#b794f4"];
    for (var i = 0; i < m.w * m.h / 9000; i++) {
      final x = R() * m.w, y = R() * m.h, c = cols[jsFloor(R() * cols.length)];
      ctx.fillStyle = c;
      for (var p = 0; p < 4; p++) {
        ctx.beginPath();
        ctx.arc(x + jsCos(p * 1.57) * 1.8, y + jsSin(p * 1.57) * 1.8, 1.5, 0, math.pi * 2);
        ctx.fill();
      }
      ctx.fillStyle = "#e5a02a";
      ctx.beginPath();
      ctx.arc(x, y, 1, 0, math.pi * 2);
      ctx.fill();
    }
  }

  // Floors, roads, crop rows, the chaupal, painted names
  final floors = m.decor.where((d) => d.t == "rect" && d.w >= 400 && d.h >= 300).toList();
  for (var i = 0; i < floors.length; i++) {
    final d = floors[i];
    floor(ctx, d.x, d.y, d.w, d.h, d.c, i, R);
  }
  for (final d in m.decor) {
    if (d.t == "rect" && !(d.w >= 400 && d.h >= 300)) {
      if (jsMin(d.w, d.h) <= 20) furrow(ctx, d.x, d.y, d.w, d.h, d.c, R);
      else road(ctx, d.x, d.y, d.w, d.h, d.c, R);
    }
  }
  for (final d in m.decor) if (d.t == "circle") plaza(ctx, d.x, d.y, d.w, d.c, R);
  for (final d in m.decor) {
    if (d.t == "text" && d.text != null) {
      final text = d.text!;
      ctx.font = "800 26px sans-serif";
      ctx.textAlign = "center";
      ctx.fillStyle = "rgba(255,255,255,0.18)";
      ctx.fillText(text, d.x + 1.5, d.y + 1.5);
      ctx.fillStyle = d.c;
      ctx.fillText(text, d.x, d.y);
    }
  }

  // Vents: metal grates set into the ground
  for (final v in m.vents) grate(ctx, v.x, v.y);

  // Shadows of everything tall, falling to the bottom right
  for (final w in m.walls) castShadow(ctx, w);

  // The edge of the map fades a little darker
  final e = ctx.createLinearGradient(0, 0, 0, m.h);
  e.addColorStop(0, "rgba(0,0,0,0.25)");
  e.addColorStop(0.08, "rgba(0,0,0,0)");
  e.addColorStop(0.92, "rgba(0,0,0,0)");
  e.addColorStop(1, "rgba(0,0,0,0.25)");
  ctx.fillStyle = e;
  ctx.fillRect(0, 0, m.w, m.h);
}

dynamic floor(Ctx2D ctx, num x, num y, num w, num h, String c, num i, double Function() R) {
  ctx.save();
  ctx.beginPath();
  ctx.rect(x, y, w, h);
  ctx.clip();
  ctx.fillStyle = c;
  ctx.fillRect(x, y, w, h);
  if (i % 3 == 1) {
    // wooden planks
    for (var py = y; py < y + h; py += 22) {
      ctx.fillStyle = shade(c, (R() - 0.5) * 0.16);
      ctx.fillRect(x, py, w, 22);
      ctx.fillStyle = "rgba(0,0,0,0.18)";
      ctx.fillRect(x, py + 21, w, 1.4);
      for (num px = x + R() * 120; px < x + w; px += 90 + R() * 80) ctx.fillRect(px, py, 1.4, 22);
    }
  } else {
    // stone tiles
    final t = i % 3 == 0 ? 40 : 56;
    for (var ty = y; ty < y + h; ty += t)
      for (var tx = x; tx < x + w; tx += t) {
        ctx.fillStyle = shade(c, (R() - 0.5) * 0.14 + (((tx - x) / t + (ty - y) / t) % 2 == 0 ? 0.04 : -0.04));
        ctx.fillRect(tx + 1, ty + 1, t - 2, t - 2);
      }
  }
  // dark at the walls, light in the middle of the room (ambient light)
  final g = ctx.createRadialGradient(x + w / 2, y + h / 2, jsMin(w, h) * 0.2, x + w / 2, y + h / 2, jsMax(w, h) * 0.7);
  g.addColorStop(0, "rgba(255,240,200,0.10)");
  g.addColorStop(1, "rgba(0,0,0,0.30)");
  ctx.fillStyle = g;
  ctx.fillRect(x, y, w, h);
  ctx.restore();
}

dynamic road(Ctx2D ctx, num x, num y, num w, num h, String c, double Function() R) {
  final along = w >= h;
  ctx.save();
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, 10);
  ctx.clip();
  ctx.fillStyle = c;
  ctx.fillRect(x, y, w, h);
  // worn darker edges, a lighter middle
  final g = along ? ctx.createLinearGradient(0, y, 0, y + h) : ctx.createLinearGradient(x, 0, x + w, 0);
  g.addColorStop(0, shade(c, -0.25));
  g.addColorStop(0.18, shade(c, 0));
  g.addColorStop(0.5, shade(c, 0.08));
  g.addColorStop(0.82, shade(c, 0));
  g.addColorStop(1, shade(c, -0.25));
  ctx.fillStyle = g;
  ctx.fillRect(x, y, w, h);
  // cart ruts
  ctx.strokeStyle = shade(c, -0.18, 0.7);
  ctx.lineWidth = 3;
  for (final f in [0.32, 0.68]) {
    ctx.beginPath();
    if (along) {
      ctx.moveTo(x, y + h * f);
      for (var px = x; px <= x + w; px += 40) ctx.lineTo(px, y + h * f + jsSin(px * 0.01) * 2);
    } else {
      ctx.moveTo(x + w * f, y);
      for (var py = y; py <= y + h; py += 40) ctx.lineTo(x + w * f + jsSin(py * 0.01) * 2, py);
    }
    ctx.stroke();
  }
  // pebbles
  for (var i = 0; i < (w * h) / 500; i++) {
    final px = x + R() * w, py = y + R() * h, r = 1 + R() * 2.4;
    ctx.fillStyle = "rgba(0,0,0,0.25)";
    ctx.beginPath();
    ctx.ellipse(px + 0.8, py + 0.8, r, r * 0.75, 0, 0, math.pi * 2);
    ctx.fill();
    ctx.fillStyle = shade(c, 0.15 + R() * 0.2);
    ctx.beginPath();
    ctx.ellipse(px, py, r, r * 0.75, 0, 0, math.pi * 2);
    ctx.fill();
  }
  ctx.restore();
}

dynamic furrow(Ctx2D ctx, num x, num y, num w, num h, String c, double Function() R) {
  final g = ctx.createLinearGradient(0, y, 0, y + h);
  g.addColorStop(0, shade(c, 0.12));
  g.addColorStop(1, shade(c, -0.3));
  ctx.fillStyle = g;
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, h / 2);
  ctx.fill();
  // young crops along the row
  for (num px = x + 6; px < x + w - 4; px += 9 + R() * 4) {
    final py = y + h * 0.35;
    ctx.fillStyle = "#2f7a2a";
    ctx.beginPath();
    ctx.ellipse(px - 2, py, 3, 1.6, -0.6, 0, math.pi * 2);
    ctx.ellipse(px + 2, py, 3, 1.6, 0.6, 0, math.pi * 2);
    ctx.fill();
    ctx.fillStyle = "#5fb34a";
    ctx.beginPath();
    ctx.ellipse(px, py - 2.5, 1.6, 3, 0, 0, math.pi * 2);
    ctx.fill();
  }
}

dynamic plaza(Ctx2D ctx, num cx, num cy, num r, String c, double Function() R) {
  ctx.save();
  // raised rim
  ctx.fillStyle = "rgba(0,0,0,0.28)";
  ctx.beginPath();
  ctx.arc(cx + 4, cy + 6, r + 8, 0, math.pi * 2);
  ctx.fill();
  ctx.fillStyle = shade(c, -0.25);
  ctx.beginPath();
  ctx.arc(cx, cy, r + 8, 0, math.pi * 2);
  ctx.fill();
  ctx.beginPath();
  ctx.arc(cx, cy, r, 0, math.pi * 2);
  ctx.clip();
  ctx.fillStyle = c;
  ctx.fillRect(cx - r, cy - r, r * 2, r * 2);
  // rings of stone slabs
  for (var ring = 0; ring * 34 < r; ring++) {
    final r0 = ring * 34, r1 = r0 + 34;
    final count = jsMax(1, jsRound((math.pi * 2 * (r0 + 17)) / 46));
    for (var i = 0; i < count; i++) {
      final a0 = (i / count) * math.pi * 2 + ring * 0.3, a1 = ((i + 1) / count) * math.pi * 2 + ring * 0.3;
      ctx.beginPath();
      ctx.arc(cx, cy, r1 - 1.5, a0 + 0.02, a1 - 0.02);
      ctx.arc(cx, cy, jsMax(0, r0 + 1.5), a1 - 0.02, a0 + 0.02, true);
      ctx.closePath();
      ctx.fillStyle = shade(c, (R() - 0.5) * 0.18);
      ctx.fill();
    }
  }
  // a rangoli in the middle
  final cols = ["#e8482c", "#f2b632", "#2a9d8f", "#ffffff"];
  for (var k = 0; k < 4; k++) {
    final rr = 40 - k * 9;
    ctx.fillStyle = cols[k];
    ctx.beginPath();
    for (var i = 0; i < 16; i++) {
      final a = (i / 16) * math.pi * 2;
      final rad = i % 2 != 0 ? rr * 0.72 : rr;
      if (i == 0) ctx.moveTo(cx + jsCos(a) * rad, cy + jsSin(a) * rad);
      else ctx.lineTo(cx + jsCos(a) * rad, cy + jsSin(a) * rad);
    }
    ctx.closePath();
    ctx.fill();
  }
  final sun = ctx.createRadialGradient(cx - r * 0.3, cy - r * 0.3, 0, cx, cy, r);
  sun.addColorStop(0, "rgba(255,245,210,0.18)");
  sun.addColorStop(1, "rgba(0,0,0,0.18)");
  ctx.fillStyle = sun;
  ctx.fillRect(cx - r, cy - r, r * 2, r * 2);
  ctx.restore();
}

dynamic grate(Ctx2D ctx, num x, num y) {
  ctx.fillStyle = "rgba(0,0,0,0.35)";
  ctx.beginPath();
  ctx.roundRect(x - 25, y - 16, 52, 34, 7);
  ctx.fill();
  final g = ctx.createLinearGradient(x - 24, y - 15, x + 24, y + 15);
  g.addColorStop(0, "#8c8f98");
  g.addColorStop(1, "#3d3f46");
  ctx.fillStyle = g;
  ctx.beginPath();
  ctx.roundRect(x - 24, y - 15, 48, 30, 6);
  ctx.fill();
  ctx.fillStyle = "#121318";
  ctx.beginPath();
  ctx.roundRect(x - 19, y - 10, 38, 20, 4);
  ctx.fill();
  for (var i = -15; i <= 15; i += 6) {
    ctx.fillStyle = "#5b5e67";
    ctx.fillRect(x + i - 1.5, y - 10, 3, 20);
    ctx.fillStyle = "rgba(255,255,255,0.25)";
    ctx.fillRect(x + i - 1.5, y - 10, 1, 20);
  }
  for (final [bx, by] in [[-20, -11], [20, -11], [-20, 11], [20, 11]]) {
    ctx.fillStyle = "#b9bcc4";
    ctx.beginPath();
    ctx.arc(x + bx, y + by, 1.8, 0, math.pi * 2);
    ctx.fill();
  }
}

/** How tall each kind of thing stands (wall height, and extra roof on top). */
({num H, num roof}) heightOf(GaddarWall w) {
  num cap(num v) => jsMax(30, jsMin(v, w.y + 40));
  switch (w.kind) {
    case "haveli": return (H: cap(96), roof: 0);
    case "mandir": return (H: cap(70), roof: 0);
    case "mandi": return (H: cap(62), roof: 36);
    case "ghar": return (H: cap(78), roof: 0);
    case "tent": return (H: cap(44), roof: 70);
    case "halwai": return (H: cap(66), roof: 34);
    case "circus": return (H: cap(52), roof: 80);
    case "chai": return (H: cap(52), roof: 34);
    case "tree": return (H: 70, roof: 0);
    case "kuan": return (H: 20, roof: 0);
    case "fountain": return (H: 18, roof: 0);
    case "wheel": return (H: 230, roof: 0);
    case "pillar": return (H: 72, roof: 0);
    case "stall": return (H: 30, roof: 40);
    case "wall": return (H: 64, roof: 0);
    case "bed": return (H: 16, roof: 0);
    case "table": return (H: 22, roof: 0);
    case "sofa": return (H: 24, roof: 0);
    case "hay": return (H: 34, roof: 0);
    case "altar": return (H: 30, roof: 0);
    default:
      return (H: 26, roof: 0);
  }
}

dynamic castShadow(Ctx2D ctx, GaddarWall w) {
  final (:H, :roof) = heightOf(w);
  final tall = jsMin(160, H + roof);
  final dx = tall * 0.55, dy = tall * 0.22;
  ctx.save();
  ctx.fillStyle = "rgba(10,14,8,0.22)";
  if (w.kind == "tree" || w.kind == "kuan" || w.kind == "fountain") {
    final cx = w.x + w.w / 2, cy = w.y + w.h / 2;
    final r = w.kind == "tree" ? w.w * 0.95 : w.w / 2 + 8;
    final sx = cx + (w.kind == "tree" ? 22 : dx * 0.35), sy = cy + (w.kind == "tree" ? 4 : dy * 0.5);
    ctx.translate(sx, sy);
    ctx.scale(1, 0.55);
    final g = ctx.createRadialGradient(0, 0, r * 0.2, 0, 0, r);
    g.addColorStop(0, "rgba(10,20,8,0.38)");
    g.addColorStop(0.7, "rgba(10,20,8,0.2)");
    g.addColorStop(1, "rgba(10,20,8,0)");
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(0, 0, r, 0, math.pi * 2);
    ctx.fill();
  } else if (w.kind == "pillar") {
    ctx.translate(w.x + w.w / 2 + 26, w.y + w.h / 2 + 8);
    ctx.rotate(0.35);
    final g = ctx.createLinearGradient(0, 0, 50, 0);
    g.addColorStop(0, "rgba(10,14,8,0.32)");
    g.addColorStop(1, "rgba(10,14,8,0)");
    ctx.fillStyle = g;
    ctx.fillRect(-14, -9, 64, 18);
  } else if (w.kind == "wheel") {
    ctx.beginPath();
    ctx.ellipse(w.x + w.w / 2 + 70, w.y + w.h * 0.8, 120, 26, -0.1, 0, math.pi * 2);
    ctx.fill();
  } else {
    final List<List<num>> p = [[w.x, w.y + w.h], [w.x + w.w, w.y + w.h], [w.x + w.w + dx, w.y + w.h + dy], [w.x + w.w + dx, w.y + dy], [w.x + w.w, w.y]];
    for (var i = 0; i < 3; i++) {
      final o = i * 3;
      ctx.beginPath();
      ctx.moveTo(p[0][0] + o, p[0][1] + o * 0.3);
      for (final q in p.skip(1)) ctx.lineTo(q[0] + o, q[1] + o * 0.3);
      ctx.lineTo(w.x + o, w.y + w.h);
      ctx.closePath();
      ctx.fill();
    }
  }
  ctx.restore();
  // contact shadow right at the base of blocks
  ctx.fillStyle = "rgba(0,0,0,0.25)";
  if (!const ["tree", "wheel", "pillar", "kuan", "fountain"].contains(w.kind)) ctx.fillRect(w.x - 2, w.y + w.h - 2, w.w + 4, 5);
}

/* ---------------- tall things ---------------- */

class Sprite {
  final ui.Image img;

  /// where the picture goes in the world
  final num x, y, w, h;

  /// people with their feet above this line are behind it
  final num baseY;

  /// a coarse map of where the picture is solid (1 cell = MASK world units), for "is it covering me?"
  final Uint8List mask;
  final int mw, mh;
  const Sprite({required this.img, required this.x, required this.y, required this.w, required this.h, required this.baseY, required this.mask, required this.mw, required this.mh});
}

const MASK = 6;

/// Is the picture solid at this world point?
bool covers(Sprite sp, num x, num y) {
  final i = jsFloor((x - sp.x) / MASK), j = jsFloor((y - sp.y) / MASK);
  if (i < 0 || j < 0 || i >= sp.mw || j >= sp.mh) return false;
  return sp.mask[j * sp.mw + i] == 1;
}

/// Every tall thing on the map, drawn once into its own picture. scale: pixels per world unit.
Future<List<Sprite>> buildSprites(GaddarMap m, num scale) async {
  final out = <Sprite>[];
  for (var i = 0; i < m.walls.length; i++) {
    final w = m.walls[i];
    final (:H, :roof) = heightOf(w);
    final tall = H + roof + (w.kind == "mandir" ? 150 : w.kind == "tree" ? 50 : w.kind == "ghar" ? 70 : w.kind == "haveli" ? 40 : 20);
    const pad = 24;
    final left = w.x - pad - (w.kind == "tree" ? 30 : w.kind == "wheel" ? 30 : 0);
    final right = w.x + w.w + K * tall + pad + (w.kind == "tree" ? 30 : w.kind == "wheel" ? 30 : 0);
    final top = w.y - tall - pad;
    final bottom = w.y + w.h + pad;
    void draw(Ctx2D c, num k) {
      c.scale(k, k);
      c.translate(-left, -top);
      c.lineJoin = "round";
      drawTall(c, w, H, roof, rng(seedOf(m.id) + i * 977));
    }

    final img = await offscreen(jsMax(1, jsCeil((right - left) * scale)).toInt(), jsMax(1, jsCeil((bottom - top) * scale)).toInt(), (c) => draw(c, scale));
    // where it is solid, at a coarse grid
    final mw = jsMax(1, jsCeil((right - left) / MASK)).toInt(), mh = jsMax(1, jsCeil((bottom - top) / MASK)).toInt();
    final mask = Uint8List(mw * mh);
    final small = await offscreen(mw, mh, (c) => draw(c, 1 / MASK));
    final alpha = await alphaOf(small);
    small.dispose();
    if (alpha != null) {
      for (var k = 0; k < mw * mh; k++) {
        mask[k] = alpha[k] > 90 ? 1 : 0;
      }
    }
    out.add(Sprite(img: img, x: left, y: top, w: right - left, h: bottom - top, baseY: w.kind == "tree" ? w.y + w.h * 0.75 : w.y + w.h, mask: mask, mw: mw, mh: mh));
  }
  return out;
}

class Build {
  final String wall, roof, trim;
  const Build(this.wall, this.roof, this.trim);
}

const BUILD = <String, Build>{
  'haveli': Build('#d08356', '#e6b98a', '#7a2f22'),
  'mandir': Build('#f3e6cc', '#f0d9a8', '#d0661c'),
  'mandi': Build('#e0b765', '#9c4a2c', '#6e3a14'),
  'ghar': Build('#efe6d2', '#d9ceb6', '#2f5f9e'),
  'tent': Build('#f1d48a', '#d23a2e', '#f6e2a0'),
  'halwai': Build('#f6dca6', '#a6512a', '#e07b28'),
  'circus': Build('#f2e9df', '#d6332f', '#f6d36a'),
  'chai': Build('#9a6b4b', '#d2ad5a', '#5a3a24'),
};

dynamic drawTall(Ctx2D c, GaddarWall w, num H, num roof, double Function() R) {
  final b = BUILD[w.kind];
  if (b != null) return building(c, w, H, roof, b, R);
  final x = w.x, y = w.y, ww = w.w, h = w.h;
  switch (w.kind) {
    case "tree": return tree(c, x + ww / 2, y + h * 0.75, ww, R);
    case "kuan": return well(c, x, y, ww, h, H);
    case "fountain": return fountain(c, x, y, ww, h, H);
    case "wheel": return wheel(c, x, y, ww, h, w.label);
    case "pillar": return pillar(c, x, y, ww, h, H);
    case "stall": return stall(c, x, y, ww, h, H, R);
    case "wall": return wall(c, x, y, ww, h, H, R);
    default: return furniture(c, w.kind, x, y, ww, h, H, R);
  }
}

dynamic windows(Ctx2D c, num x, num y, num w, num h, num H, num rows, String trim, [bool arch = true]) {
  final cols = jsMax(2, jsRound(w / 70));
  for (var r = 0; r < rows; r++) {
    for (var i = 0; i < cols; i++) {
      final u = (i + 0.5) / cols;
      if (r == 0 && jsAbs(u - 0.5) < 0.5 / cols + 0.01) continue; // the door goes here
      final v = 0.25 + (r * 0.5) / jsMax(1, rows);
      final [px, py] = onFront(x, y, w, h, H, u, v);
      final ww = 18, wh = 24;
      c.fillStyle = trim;
      c.beginPath();
      if (arch) {
        c.moveTo(px - ww / 2 - 3, py);
        c.lineTo(px - ww / 2 - 3, py - wh + ww / 2);
        c.arc(px, py - wh + ww / 2, ww / 2 + 3, math.pi, 0);
        c.lineTo(px + ww / 2 + 3, py);
      } else c.rect(px - ww / 2 - 3, py - wh - 3, ww + 6, wh + 6);
      c.closePath();
      c.fill();
      final g = c.createLinearGradient(px, py - wh, px, py);
      g.addColorStop(0, "#ffe7a3");
      g.addColorStop(1, "#e88a2c");
      c.fillStyle = g;
      c.beginPath();
      if (arch) {
        c.moveTo(px - ww / 2, py - 2);
        c.lineTo(px - ww / 2, py - wh + ww / 2);
        c.arc(px, py - wh + ww / 2, ww / 2, math.pi, 0);
        c.lineTo(px + ww / 2, py - 2);
      } else c.rect(px - ww / 2, py - wh, ww, wh - 2);
      c.closePath();
      c.fill();
      c.fillStyle = "rgba(60,30,10,0.55)";
      c.fillRect(px - 0.8, py - wh, 1.6, wh - 2);
      c.fillRect(px - ww / 2, py - wh * 0.45, ww, 1.6);
      // sill
      c.fillStyle = shade(trim, 0.3);
      c.fillRect(px - ww / 2 - 4, py - 1, ww + 8, 3);
    }
  }
}

dynamic door(Ctx2D c, num x, num y, num w, num h, num H, String trim) {
  final [px, py] = onFront(x, y, w, h, H, 0.5, 0);
  final dw = 34, dh = jsMin(52, H * 0.62);
  c.fillStyle = trim;
  c.beginPath();
  c.moveTo(px - dw / 2 - 4, py);
  c.lineTo(px - dw / 2 - 4, py - dh + dw / 2);
  c.arc(px, py - dh + dw / 2, dw / 2 + 4, math.pi, 0);
  c.lineTo(px + dw / 2 + 4, py);
  c.closePath();
  c.fill();
  final g = c.createLinearGradient(px - dw / 2, 0, px + dw / 2, 0);
  g.addColorStop(0, "#6b3a1c");
  g.addColorStop(1, "#3e200e");
  c.fillStyle = g;
  c.beginPath();
  c.moveTo(px - dw / 2, py);
  c.lineTo(px - dw / 2, py - dh + dw / 2);
  c.arc(px, py - dh + dw / 2, dw / 2, math.pi, 0);
  c.lineTo(px + dw / 2, py);
  c.closePath();
  c.fill();
  c.strokeStyle = "rgba(255,210,120,0.35)";
  c.lineWidth = 1;
  c.beginPath();
  c.moveTo(px, py);
  c.lineTo(px, py - dh + 4);
  c.stroke();
  c.fillStyle = "#e7c25a";
  c.beginPath();
  c.arc(px - 5, py - dh * 0.45, 1.8, 0, math.pi * 2);
  c.arc(px + 5, py - dh * 0.45, 1.8, 0, math.pi * 2);
  c.fill();
  // steps
  c.fillStyle = "#b8a88a";
  c.fillRect(px - dw / 2 - 8, py - 2, dw + 16, 5);
  c.fillStyle = "#9b8c70";
  c.fillRect(px - dw / 2 - 12, py + 3, dw + 24, 4);
}

dynamic sign(Ctx2D c, String? label, num px, num py, String trim) {
  if (label == null) return;
  c.font = "800 15px sans-serif";
  c.textAlign = "center";
  final tw = c.measureText(label).width + 22;
  c.fillStyle = "rgba(0,0,0,0.35)";
  c.beginPath();
  c.roundRect(px - tw / 2 + 2, py - 12, tw, 24, 5);
  c.fill();
  final g = c.createLinearGradient(0, py - 14, 0, py + 10);
  g.addColorStop(0, shade(trim, 0.15));
  g.addColorStop(1, shade(trim, -0.25));
  c.fillStyle = g;
  c.beginPath();
  c.roundRect(px - tw / 2, py - 14, tw, 24, 5);
  c.fill();
  c.strokeStyle = "#f3d27a";
  c.lineWidth = 1.5;
  c.stroke();
  c.fillStyle = "#fff6dc";
  c.fillText(label, px, py + 3);
}

dynamic building(Ctx2D c, GaddarWall w, num H, num roof, Build b, double Function() R) {
  final x = w.x, y = w.y, ww = w.w, h = w.h;
  final k = w.kind;
  // a low plinth
  box(c, x - 6, y - 4, ww + 12, h + 8, 8, shade("#b5a487", 0.1), frontGrad(c, x, y + 4, h, 8, "#a8977a"), shade("#a8977a", -0.3));
  final fg = frontGrad(c, x, y, h, H, b.wall);
  final cloth = k == "tent" || k == "circus";
  final (:tx, :ty) = box(c, x, y, ww, h, H, cloth ? shade(b.wall, -0.1) : shade(b.roof, 0), fg, shade(b.wall, -0.35));
  // plaster texture on the front
  c.save();
  c.beginPath();
  c.moveTo(x, y + h);
  c.lineTo(x + ww, y + h);
  c.lineTo(x + ww + K * H, y + h - H);
  c.lineTo(x + K * H, y + h - H);
  c.closePath();
  c.clip();
  for (var i = 0; i < ww * H / 60; i++) {
    c.fillStyle = R() < 0.5 ? "rgba(255,255,255,0.06)" : "rgba(0,0,0,0.06)";
    c.fillRect(x + R() * (ww + K * H), y + h - R() * H, 2 + R() * 6, 1.5);
  }
  if (cloth) {
    // painted canvas stripes
    for (num u = 0; u < 1; u += 0.1) {
      final [ax, ay] = onFront(x, y, ww, h, H, u, 0);
      final [bx, by] = onFront(x, y, ww, h, H, u + 0.05, 0);
      c.fillStyle = shade(b.roof, 0, 0.75);
      c.beginPath();
      c.moveTo(ax, ay);
      c.lineTo(bx, by);
      c.lineTo(bx + K * H, by - H);
      c.lineTo(ax + K * H, ay - H);
      c.closePath();
      c.fill();
    }
  }
  if (k == "chai") {
    // wooden planks / cloth folds
    c.strokeStyle = "rgba(0,0,0,0.18)";
    c.lineWidth = 1.5;
    for (num u = 0.06; u < 1; u += 0.08) {
      final [ax, ay] = onFront(x, y, ww, h, H, u, 0);
      final [bx, by] = onFront(x, y, ww, h, H, u, 1);
      c.beginPath();
      c.moveTo(ax, ay);
      c.lineTo(bx, by);
      c.stroke();
    }
  }
  // a band of trim along the top of the front
  c.restore();
  final [t0x, t0y] = onFront(x, y, ww, h, H, 0, 1);
  final [t1x, t1y] = onFront(x, y, ww, h, H, 1, 1);
  poly(c, [[t0x, t0y], [t1x, t1y], [t1x - K * 10, t1y + 10], [t0x - K * 10, t0y + 10]], b.trim);

  if (k != "tent" && k != "circus") {
    windows(c, x, y, ww, h, H, H > 70 ? 2 : 1, b.trim, k != "ghar" && k != "chai");
    door(c, x, y, ww, h, H, b.trim);
  }

  // roofs
  if (k == "haveli" || k == "ghar" || k == "mandir") {
    // flat roof with a parapet
    final top = c.createLinearGradient(tx, ty, tx + ww, ty + h);
    top.addColorStop(0, shade(b.roof, 0.12));
    top.addColorStop(1, shade(b.roof, -0.12));
    poly(c, [[tx, ty], [tx + ww, ty], [tx + ww, ty + h], [tx, ty + h]], top, "rgba(20,12,8,0.4)");
    // terrace tiles
    c.fillStyle = "rgba(0,0,0,0.07)";
    for (var gx = tx + 18; gx < tx + ww - 6; gx += 18) c.fillRect(gx, ty + 6, 1, h - 12);
    for (var gy = ty + 18; gy < ty + h - 6; gy += 18) c.fillRect(tx + 6, gy, ww - 12, 1);
    c.strokeStyle = shade(b.trim, 0.05);
    c.lineWidth = 6;
    c.strokeRect(tx + 3, ty + 3, ww - 6, h - 6);
    c.strokeStyle = "rgba(255,255,255,0.25)";
    c.lineWidth = 1.5;
    c.strokeRect(tx + 1, ty + 1, ww - 2, h - 2);
    if (k == "haveli") {
      // little chhatri domes at the corners and over the gate
      for (final [u, v] in [[0.1, 0.18], [0.9, 0.18], [0.1, 0.82], [0.9, 0.82], [0.5, 0.82]]) chhatri(c, tx + ww * u, ty + h * v, u == 0.5 ? 22 : 16, b.trim);
    } else if (k == "ghar") {
      flag(c, tx + ww * 0.82, ty + h * 0.5, 64);
      // water tank
      box(c, tx + ww * 0.18, ty + h * 0.3, 40, 30, 26, "#4a5560", "#36404a", "#2a323a");
    } else {
      shikhara(c, tx + ww / 2, ty + h * 0.62, jsMin(ww * 0.42, 110), 150, b.trim);
      for (final u in [0.15, 0.85]) shikhara(c, tx + ww * u, ty + h * 0.7, 34, 46, b.trim);
    }
  } else if (k == "tent") {
    tentRoof(c, tx, ty, ww, h, roof, b.roof, "#f7e7b4");
  } else if (k == "circus") {
    dome(c, tx, ty, ww, h, roof, b.roof, "#fbf3e6", b.trim);
  } else {
    gable(c, tx, ty, ww, h, roof, b.roof, k == "chai" ? "thatch" : "tile", R);
    if (k == "halwai") awning(c, x, y, ww, h, H, "#e07b28", "#fff3dc");
    if (k == "mandi") awning(c, x, y, ww, h, H, "#2f8a4a", "#f3e7c2");
  }

  // the name board, low on the front so it reads at a glance
  final [sx, sy] = onFront(x, y, ww, h, H, 0.5, 0.86);
  sign(c, w.label, sx, sy, b.trim);
  // diyas by the door
  for (final u in [0.38, 0.62]) {
    final [px, py] = onFront(x, y, ww, h, H, u, 0);
    final g = c.createRadialGradient(px, py - 4, 0, px, py - 4, 14);
    g.addColorStop(0, "rgba(255,200,90,0.75)");
    g.addColorStop(1, "rgba(255,160,40,0)");
    c.fillStyle = g;
    c.fillRect(px - 14, py - 18, 28, 28);
    c.fillStyle = "#b5541c";
    c.beginPath();
    c.ellipse(px, py - 1, 4, 2, 0, 0, math.pi * 2);
    c.fill();
    c.fillStyle = "#ffd36b";
    c.beginPath();
    c.ellipse(px, py - 5, 1.6, 3, 0, 0, math.pi * 2);
    c.fill();
  }
}

dynamic chhatri(Ctx2D c, num cx, num cy, num r, String trim) {
  // four pillars and a dome
  c.fillStyle = "rgba(0,0,0,0.25)";
  c.beginPath();
  c.ellipse(cx + 4, cy + 3, r, r * 0.45, 0, 0, math.pi * 2);
  c.fill();
  c.fillStyle = shade(trim, 0.45);
  for (final dx in [-0.7, 0.7]) c.fillRect(cx + dx * r - 2, cy - r * 0.9, 4, r * 0.9);
  c.fillStyle = shade(trim, 0.2);
  c.fillRect(cx - r, cy - r * 1.05, r * 2, 4);
  final g = c.createRadialGradient(cx - r * 0.35, cy - r * 1.6, 1, cx, cy - r * 1.2, r * 1.1);
  g.addColorStop(0, "#fff1d0");
  g.addColorStop(1, shade(trim, 0.15));
  c.fillStyle = g;
  c.beginPath();
  c.ellipse(cx, cy - r * 1.05, r * 0.95, r * 0.95, 0, math.pi, 0);
  c.fill();
  c.fillStyle = "#e7b53a";
  c.beginPath();
  c.arc(cx, cy - r * 2.05, 2.5, 0, math.pi * 2);
  c.fill();
}

dynamic shikhara(Ctx2D c, num cx, num base, num wd, num ht, String trim) {
  // a curved temple tower with bands, lit from the left
  final top = base - ht;
  void path() {
    c.beginPath();
    c.moveTo(cx - wd / 2, base);
    c.bezierCurveTo(cx - wd / 2, base - ht * 0.55, cx - wd * 0.12, top + ht * 0.08, cx, top);
    c.bezierCurveTo(cx + wd * 0.12, top + ht * 0.08, cx + wd / 2, base - ht * 0.55, cx + wd / 2, base);
    c.closePath();
  }
  final g = c.createLinearGradient(cx - wd / 2, 0, cx + wd / 2, 0);
  g.addColorStop(0, "#fbe3b4");
  g.addColorStop(0.45, shade(trim, 0.35));
  g.addColorStop(1, shade(trim, -0.3));
  path();
  c.fillStyle = g;
  c.fill();
  c.save();
  path();
  c.clip();
  for (var i = 1; i < 9; i++) {
    final yy = base - (ht * i) / 9;
    c.fillStyle = "rgba(90,30,0,0.28)";
    c.fillRect(cx - wd, yy, wd * 2, 2.5);
    c.fillStyle = "rgba(255,255,255,0.22)";
    c.fillRect(cx - wd, yy - 2, wd * 2, 1.2);
  }
  c.fillStyle = "rgba(90,30,0,0.2)";
  c.fillRect(cx - 1, top, 2, ht);
  c.restore();
  path();
  c.strokeStyle = "rgba(80,30,0,0.5)";
  c.lineWidth = 1.5;
  c.stroke();
  // amalaka and kalash
  c.fillStyle = "#e9c46a";
  c.beginPath();
  c.ellipse(cx, top + 2, wd * 0.12 + 3, 4, 0, 0, math.pi * 2);
  c.fill();
  c.fillStyle = "#e6a917";
  c.beginPath();
  c.arc(cx, top - 6, 5, 0, math.pi * 2);
  c.fill();
  if (ht > 80) {
    // saffron flag
    c.strokeStyle = "#5a3a1a";
    c.lineWidth = 1.5;
    c.beginPath();
    c.moveTo(cx, top - 6);
    c.lineTo(cx, top - 40);
    c.stroke();
    c.fillStyle = "#ff8a1f";
    c.beginPath();
    c.moveTo(cx, top - 40);
    c.quadraticCurveTo(cx + 16, top - 36, cx + 28, top - 30);
    c.lineTo(cx, top - 24);
    c.closePath();
    c.fill();
  }
}

dynamic flag(Ctx2D c, num x, num y, num ht) {
  c.strokeStyle = "#c9c9c9";
  c.lineWidth = 2.5;
  c.beginPath();
  c.moveTo(x, y);
  c.lineTo(x, y - ht);
  c.stroke();
  final bands = ["#ff9933", "#ffffff", "#138808"];
  for (var i = 0; i < bands.length; i++) {
    final col = bands[i];
    c.fillStyle = col;
    c.beginPath();
    c.moveTo(x, y - ht + i * 8);
    c.quadraticCurveTo(x + 18, y - ht + i * 8 - 3, x + 36, y - ht + i * 8 + 1);
    c.lineTo(x + 36, y - ht + i * 8 + 9);
    c.quadraticCurveTo(x + 18, y - ht + i * 8 + 5, x, y - ht + i * 8 + 8);
    c.closePath();
    c.fill();
  }
  c.strokeStyle = "#1a3c8f";
  c.lineWidth = 1;
  c.beginPath();
  c.arc(x + 18, y - ht + 11, 2.6, 0, math.pi * 2);
  c.stroke();
}

dynamic gable(Ctx2D c, num tx, num ty, num w, num h, num Hr, String col, String kind, double Function() R) {
  final ov = 10;
  final ry = ty + h * 0.5 - Hr, rs = K * Hr;
  final L = tx - ov, Rr = tx + w + ov;
  // back slope
  poly(c, [[L, ty - ov], [Rr, ty - ov], [Rr + rs, ry], [L + rs, ry]], shade(col, -0.15), "rgba(20,10,5,0.5)");
  // front slope, lit
  final g = c.createLinearGradient(0, ry, 0, ty + h + ov);
  g.addColorStop(0, shade(col, 0.18));
  g.addColorStop(1, shade(col, -0.12));
  poly(c, [[L + rs, ry], [Rr + rs, ry], [Rr, ty + h + ov], [L, ty + h + ov]], g, "rgba(20,10,5,0.5)");
  // gable end on the right, in shade
  poly(c, [[Rr, ty - ov], [Rr, ty + h + ov], [Rr + rs, ry]], shade(col, -0.4), "rgba(20,10,5,0.5)");
  // texture on the front slope
  c.save();
  c.beginPath();
  c.moveTo(L + rs, ry);
  c.lineTo(Rr + rs, ry);
  c.lineTo(Rr, ty + h + ov);
  c.lineTo(L, ty + h + ov);
  c.closePath();
  c.clip();
  if (kind == "tile") {
    for (var i = 1; i < 8; i++) {
      final f = i / 8;
      final yy = ry + (ty + h + ov - ry) * f;
      c.fillStyle = "rgba(60,20,10,0.35)";
      c.fillRect(L - 20, yy, w + 80, 2);
      c.fillStyle = "rgba(255,255,255,0.12)";
      c.fillRect(L - 20, yy - 2, w + 80, 1);
    }
    for (var xx = L; xx < Rr + rs; xx += 12) {
      c.strokeStyle = "rgba(60,20,10,0.2)";
      c.lineWidth = 1;
      c.beginPath();
      c.moveTo(xx + rs, ry);
      c.lineTo(xx, ty + h + ov);
      c.stroke();
    }
  } else {
    for (var i = 0; i < w * 3; i++) {
      final xx = L + R() * (w + 2 * ov + rs), yy = ry + R() * (ty + h + ov - ry);
      c.strokeStyle = R() < 0.5 ? "rgba(255,240,180,0.35)" : "rgba(90,60,20,0.35)";
      c.lineWidth = 1.2;
      c.beginPath();
      c.moveTo(xx, yy);
      c.lineTo(xx - 2, yy + 8);
      c.stroke();
    }
  }
  c.restore();
  // ridge
  c.strokeStyle = shade(col, -0.45);
  c.lineWidth = 4;
  c.beginPath();
  c.moveTo(L + rs, ry);
  c.lineTo(Rr + rs, ry);
  c.stroke();
  c.strokeStyle = "rgba(255,255,255,0.3)";
  c.lineWidth = 1;
  c.beginPath();
  c.moveTo(L + rs, ry - 1.5);
  c.lineTo(Rr + rs, ry - 1.5);
  c.stroke();
}

dynamic awning(Ctx2D c, num x, num y, num w, num h, num H, String a, String b2) {
  final [lx, ly] = onFront(x, y, w, h, H, 0.05, 0.62);
  final [rx, ry] = onFront(x, y, w, h, H, 0.95, 0.62);
  final drop = 18, out = 14;
  final n = 10;
  for (var i = 0; i < n; i++) {
    final f0 = i / n, f1 = (i + 1) / n;
    final ax = lx + (rx - lx) * f0, ay = ly + (ry - ly) * f0;
    final bx = lx + (rx - lx) * f1, by = ly + (ry - ly) * f1;
    poly(c, [[ax, ay], [bx, by], [bx - 3, by + drop + out * 0.2], [ax - 3, ay + drop + out * 0.2]], i % 2 != 0 ? a : b2, "rgba(0,0,0,0.25)", 1);
    c.fillStyle = i % 2 != 0 ? a : b2;
    c.beginPath();
    c.arc((ax + bx) / 2 - 3, (ay + by) / 2 + drop + out * 0.2, (bx - ax) / 2, 0, math.pi);
    c.fill();
  }
}

dynamic tentRoof(Ctx2D c, num tx, num ty, num w, num h, num Hr, String a, String b2) {
  final ax = tx + w / 2 + K * Hr, ay = ty + h / 2 - Hr;
  final ov = 12;
  final List<List<num>> corners = [[tx - ov, ty - ov], [tx + w + ov, ty - ov], [tx + w + ov, ty + h + ov], [tx - ov, ty + h + ov]];
  // back faces first, then right, then front
  final List<List<num>> faces = [[0, 1, -0.25], [3, 0, 0.05], [1, 2, -0.4], [2, 3, 0.15]];
  for (final [i, j, s] in faces) {
    final p = corners[i.toInt()], q = corners[j.toInt()];
    final n = 8;
    for (var k = 0; k < n; k++) {
      final f0 = k / n, f1 = (k + 1) / n;
      poly(c, [[p[0] + (q[0] - p[0]) * f0, p[1] + (q[1] - p[1]) * f0], [p[0] + (q[0] - p[0]) * f1, p[1] + (q[1] - p[1]) * f1], [ax, ay]], shade(k % 2 != 0 ? a : b2, s), "rgba(60,10,10,0.25)", 0.8);
    }
  }
  // scalloped hem along the front
  final [p, q] = [corners[3], corners[2]];
  for (var k = 0; k < 12; k++) {
    final f = (k + 0.5) / 12;
    c.fillStyle = k % 2 != 0 ? a : b2;
    c.beginPath();
    c.arc(p[0] + (q[0] - p[0]) * f, p[1], (q[0] - p[0]) / 24, 0, math.pi);
    c.fill();
  }
  c.fillStyle = "#e9c046";
  c.beginPath();
  c.arc(ax, ay - 3, 4, 0, math.pi * 2);
  c.fill();
  pennant(c, ax, ay - 3, a);
}

dynamic pennant(Ctx2D c, num x, num y, String col) {
  c.strokeStyle = "#5a3a1a";
  c.lineWidth = 1.5;
  c.beginPath();
  c.moveTo(x, y);
  c.lineTo(x, y - 30);
  c.stroke();
  c.fillStyle = col;
  c.beginPath();
  c.moveTo(x, y - 30);
  c.lineTo(x + 20, y - 25);
  c.lineTo(x, y - 20);
  c.closePath();
  c.fill();
}

dynamic dome(Ctx2D c, num tx, num ty, num w, num h, num Hr, String a, String b2, String trim) {
  final cx = tx + w / 2, cy = ty + h / 2;
  final rx = w / 2 + 16, ry = h / 2 + 16;
  c.save();
  // the dome shape: base ellipse plus a raised top
  c.beginPath();
  c.moveTo(cx - rx, cy);
  c.bezierCurveTo(cx - rx, cy - Hr * 1.1, cx - rx * 0.35, cy - ry - Hr, cx + K * Hr * 0.5, cy - ry - Hr);
  c.bezierCurveTo(cx + rx * 0.35 + K * Hr, cy - ry - Hr, cx + rx, cy - Hr * 1.1, cx + rx, cy);
  c.ellipse(cx, cy, rx, ry, 0, 0, math.pi);
  c.closePath();
  c.clip();
  // stripes from the top down
  final n = 14;
  final apx = cx + K * Hr * 0.5, apy = cy - ry - Hr;
  for (var i = 0; i < n; i++) {
    final a0 = math.pi * (i / n), a1 = math.pi * ((i + 1) / n);
    c.beginPath();
    c.moveTo(apx, apy);
    c.lineTo(cx - jsCos(a0) * rx * 1.3, cy + jsSin(a0) * ry * 1.3);
    c.lineTo(cx - jsCos(a1) * rx * 1.3, cy + jsSin(a1) * ry * 1.3);
    c.closePath();
    c.fillStyle = i % 2 != 0 ? a : b2;
    c.fill();
  }
  final g = c.createRadialGradient(cx - rx * 0.4, cy - ry - Hr * 0.6, 4, cx, cy - Hr * 0.3, rx * 1.3);
  g.addColorStop(0, "rgba(255,255,255,0.35)");
  g.addColorStop(0.5, "rgba(0,0,0,0)");
  g.addColorStop(1, "rgba(0,0,0,0.45)");
  c.fillStyle = g;
  c.fillRect(cx - rx - 10, apy - 10, rx * 2 + 40, ry * 2 + Hr + 30);
  c.restore();
  // hem
  c.strokeStyle = trim;
  c.lineWidth = 5;
  c.beginPath();
  c.ellipse(cx, cy, rx, ry, 0, 0, math.pi);
  c.stroke();
  pennant(c, apx, apy, "#2e7dd9");
  c.fillStyle = trim;
  c.beginPath();
  c.arc(apx, apy, 5, 0, math.pi * 2);
  c.fill();
}

dynamic tree(Ctx2D c, num cx, num by, num size, double Function() R) {
  // trunk
  final tg = c.createLinearGradient(cx - 8, 0, cx + 8, 0);
  tg.addColorStop(0, "#8a5a32");
  tg.addColorStop(1, "#4a2d16");
  c.fillStyle = tg;
  c.beginPath();
  c.moveTo(cx - 9, by);
  c.quadraticCurveTo(cx - 5, by - 30, cx - 6, by - 58);
  c.lineTo(cx + 6, by - 58);
  c.quadraticCurveTo(cx + 5, by - 30, cx + 9, by);
  c.closePath();
  c.fill();
  // canopy: dark blobs underneath, lit blobs on top
  final top = by - 80;
  final r = size * 0.62;
  final List<List<num>> blobs = [];
  for (var i = 0; i < 9; i++) {
    final a = (i / 9) * math.pi * 2 + R();
    blobs.add([cx + jsCos(a) * r * 0.62 + K * 20, top + jsSin(a) * r * 0.45, r * (0.5 + R() * 0.2)]);
  }
  blobs.add([cx + K * 30, top - r * 0.25, r * 0.7]);
  for (final [x, y, rr] in blobs) {
    c.fillStyle = "#1f4d21";
    c.beginPath();
    c.arc(x + 3, y + 5, rr, 0, math.pi * 2);
    c.fill();
  }
  for (final [x, y, rr] in blobs) {
    final g = c.createRadialGradient(x - rr * 0.4, y - rr * 0.5, rr * 0.1, x, y, rr);
    g.addColorStop(0, "#7cc95a");
    g.addColorStop(0.55, "#3f8f36");
    g.addColorStop(1, "#245c26");
    c.fillStyle = g;
    c.beginPath();
    c.arc(x, y, rr, 0, math.pi * 2);
    c.fill();
  }
  // leaf flecks
  for (var i = 0; i < 40; i++) {
    final a = R() * math.pi * 2, d = R() * r;
    c.fillStyle = R() < 0.6 ? "rgba(190,240,140,0.55)" : "rgba(20,60,20,0.4)";
    c.beginPath();
    c.ellipse(cx + K * 25 + jsCos(a) * d, top - 6 + jsSin(a) * d * 0.7, 2.6, 1.6, a, 0, math.pi * 2);
    c.fill();
  }
  // a few fruits / flowers
  for (var i = 0; i < 5; i++) {
    final a = R() * math.pi * 2, d = R() * r * 0.8;
    c.fillStyle = "#f2a23a";
    c.beginPath();
    c.arc(cx + K * 25 + jsCos(a) * d, top + jsSin(a) * d * 0.6, 2.6, 0, math.pi * 2);
    c.fill();
  }
}

dynamic cylinder(Ctx2D c, num cx, num cy, num rx, num ry, num H, String side, String topCol) {
  final sx = 0; // round things stand straight up
  final g = c.createLinearGradient(cx - rx, 0, cx + rx + sx, 0);
  g.addColorStop(0, shade(side, 0.2));
  g.addColorStop(0.5, side);
  g.addColorStop(1, shade(side, -0.4));
  c.fillStyle = g;
  c.beginPath();
  c.ellipse(cx, cy, rx, ry, 0, 0, math.pi);
  c.lineTo(cx - rx + sx, cy - H);
  c.ellipse(cx + sx, cy - H, rx, ry, 0, math.pi, 0, false);
  c.lineTo(cx + rx, cy);
  c.closePath();
  c.fill();
  c.strokeStyle = "rgba(20,12,8,0.4)";
  c.lineWidth = 1.2;
  c.stroke();
  c.fillStyle = topCol;
  c.beginPath();
  c.ellipse(cx + sx, cy - H, rx, ry, 0, 0, math.pi * 2);
  c.fill();
  c.stroke();
  return (tx: cx + sx, ty: cy - H);
}

dynamic well(Ctx2D c, num x, num y, num w, num h, num H) {
  final cx = x + w / 2, cy = y + h / 2 + h * 0.15, rx = w / 2, ry = h * 0.36;
  final (:tx, :ty) = cylinder(c, cx, cy, rx, ry, H, "#9a9ca3", "#b7b9bf");
  // stones
  c.strokeStyle = "rgba(40,40,45,0.35)";
  c.lineWidth = 1;
  for (var i = 0; i < 3; i++) {
    c.beginPath();
    c.ellipse(cx + K * H * (i / 3), cy - H * (i / 3), rx, ry, 0, 0.1, math.pi - 0.1);
    c.stroke();
  }
  final wg = c.createRadialGradient(tx - 6, ty - 3, 2, tx, ty, rx - 8);
  wg.addColorStop(0, "#5fb0ea");
  wg.addColorStop(1, "#123a66");
  c.fillStyle = wg;
  c.beginPath();
  c.ellipse(tx, ty, rx - 9, ry - 7, 0, 0, math.pi * 2);
  c.fill();
  c.fillStyle = "rgba(255,255,255,0.5)";
  c.beginPath();
  c.ellipse(tx - 8, ty - 3, 6, 1.6, 0, 0, math.pi * 2);
  c.fill();
  // wooden frame and pulley
  c.fillStyle = "#6b4423";
  c.fillRect(tx - rx + 2, ty - 58, 6, 58);
  c.fillRect(tx + rx - 8, ty - 58, 6, 58);
  c.fillStyle = "#8a5a32";
  c.fillRect(tx - rx, ty - 62, w, 7);
  c.fillStyle = "#3a2616";
  c.beginPath();
  c.arc(tx, ty - 58, 7, 0, math.pi * 2);
  c.fill();
  c.strokeStyle = "#d8c48a";
  c.lineWidth = 1.4;
  c.beginPath();
  c.moveTo(tx, ty - 52);
  c.lineTo(tx, ty - 22);
  c.stroke();
  c.fillStyle = "#b86b2a";
  c.beginPath();
  c.roundRect(tx - 6, ty - 24, 12, 10, 3);
  c.fill();
}

dynamic fountain(Ctx2D c, num x, num y, num w, num h, num H) {
  final cx = x + w / 2, cy = y + h / 2 + h * 0.15;
  final (:tx, :ty) = cylinder(c, cx, cy, w / 2, h * 0.36, H, "#cfd3d8", "#e4e7eb");
  final wg = c.createRadialGradient(tx - 6, ty - 3, 2, tx, ty, w / 2);
  wg.addColorStop(0, "#9fdcff");
  wg.addColorStop(1, "#2a7fc0");
  c.fillStyle = wg;
  c.beginPath();
  c.ellipse(tx, ty, w / 2 - 7, h * 0.36 - 6, 0, 0, math.pi * 2);
  c.fill();
  final t2 = cylinder(c, tx, ty + 2, 10, 5, 26, "#d8dbe0", "#eef0f2");
  c.fillStyle = "rgba(200,240,255,0.8)";
  for (var i = 0; i < 6; i++) {
    final a = (i / 6) * math.pi * 2;
    c.beginPath();
    c.ellipse(t2.tx + jsCos(a) * 12, t2.ty + 8 + jsSin(a) * 4, 2, 6, 0, 0, math.pi * 2);
    c.fill();
  }
  c.fillStyle = "rgba(255,255,255,0.9)";
  c.beginPath();
  c.ellipse(t2.tx, t2.ty - 8, 3, 9, 0, 0, math.pi * 2);
  c.fill();
}

dynamic wheel(Ctx2D c, num x, num y, num w, num h, [String? label]) {
  final cx = x + w / 2, base = y + h * 0.8;
  final R0 = w * 0.6, hubY = base - R0 - 30;
  // platform
  box(c, x + 10, y + h * 0.55, w - 20, h * 0.35, 10, "#c9a36a", "#a9814c", "#7a5a32");
  // A-frame legs
  c.strokeStyle = "#6e4318";
  c.lineWidth = 7;
  c.lineCap = "round";
  for (final [dx] in [[-0.45], [0.45]]) {
    c.beginPath();
    c.moveTo(cx + dx * w, base);
    c.lineTo(cx, hubY);
    c.stroke();
  }
  // rim, spokes, cabins
  c.lineWidth = 6;
  c.strokeStyle = "#e0a93a";
  c.beginPath();
  c.arc(cx, hubY, R0, 0, math.pi * 2);
  c.stroke();
  c.lineWidth = 2;
  c.strokeStyle = "#f6d68a";
  c.beginPath();
  c.arc(cx, hubY, R0 - 10, 0, math.pi * 2);
  c.stroke();
  c.lineWidth = 2.5;
  c.strokeStyle = "#b9822c";
  final cols = ["#d94a4a", "#2e7dd9", "#3dbb5c", "#f2b632", "#a855f7", "#ff7ab8"];
  for (var i = 0; i < 12; i++) {
    final a = (i / 12) * math.pi * 2;
    c.beginPath();
    c.moveTo(cx, hubY);
    c.lineTo(cx + jsCos(a) * R0, hubY + jsSin(a) * R0);
    c.stroke();
  }
  for (var i = 0; i < 12; i++) {
    final a = (i / 12) * math.pi * 2;
    final px = cx + jsCos(a) * R0, py = hubY + jsSin(a) * R0;
    c.strokeStyle = "#6e4318";
    c.lineWidth = 1.5;
    c.beginPath();
    c.moveTo(px, py);
    c.lineTo(px, py + 8);
    c.stroke();
    final g = c.createLinearGradient(px - 9, 0, px + 9, 0);
    g.addColorStop(0, shade(cols[i % cols.length], 0.25));
    g.addColorStop(1, shade(cols[i % cols.length], -0.3));
    c.fillStyle = g;
    c.beginPath();
    c.roundRect(px - 9, py + 8, 18, 14, [3, 3, 7, 7]);
    c.fill();
    c.fillStyle = "rgba(255,255,255,0.6)";
    c.fillRect(px - 6, py + 11, 12, 3);
    // light bulbs on the rim
    c.fillStyle = "#fff3b0";
    c.beginPath();
    c.arc(cx + jsCos(a + 0.26) * R0, hubY + jsSin(a + 0.26) * R0, 2.2, 0, math.pi * 2);
    c.fill();
  }
  c.fillStyle = "#f2b632";
  c.beginPath();
  c.arc(cx, hubY, 12, 0, math.pi * 2);
  c.fill();
  c.fillStyle = "#7a4a12";
  c.beginPath();
  c.arc(cx, hubY, 5, 0, math.pi * 2);
  c.fill();
  sign(c, label, cx, base + 2, "#8a4b12");
}

dynamic pillar(Ctx2D c, num x, num y, num w, num h, num H) {
  final cx = x + w / 2, cy = y + h / 2 + 2;
  cylinder(c, cx, cy, w / 2 + 4, h * 0.25 + 2, 8, "#c9b894", "#ddd0b0");
  final t = cylinder(c, cx + K * 8, cy - 8, w / 2 - 2, h * 0.2, H - 16, "#efe4ca", "#f6eedb");
  // flutes
  c.strokeStyle = "rgba(120,100,60,0.3)";
  c.lineWidth = 1;
  for (var i = -1; i <= 1; i++) {
    c.beginPath();
    c.moveTo(cx + K * 8 + i * (w / 5), cy - 8);
    c.lineTo(t.tx + i * (w / 5), t.ty);
    c.stroke();
  }
  box(c, t.tx - w / 2 - 4, t.ty - 4, w + 8, 10, 8, "#f6eedb", "#d9caa6", "#b6a37c");
}

dynamic stall(Ctx2D c, num x, num y, num w, num h, num H, double Function() R) {
  // counter
  box(c, x, y + h * 0.35, w, h * 0.65, H, "#c98a4a", frontGrad(c, x, y + h * 0.35, h * 0.65, H, "#a8602f"), "#74401c");
  // goods on the counter
  final cols = ["#f25c54", "#f7b267", "#9bc53d", "#ffd166", "#ef476f"];
  for (var i = 0; i < 6; i++) {
    c.fillStyle = cols[jsFloor(R() * cols.length)];
    c.beginPath();
    c.arc(x + K * H + 10 + (i * (w - 20)) / 5, y + h * 0.35 - H + 10 + R() * 8, 5, 0, math.pi * 2);
    c.fill();
  }
  // poles and a striped canopy
  final Ht = H + 38;
  c.fillStyle = "#5a3a1a";
  for (final u in [0.02, 0.98]) c.fillRect(x + w * u - 2 + K * 0, y + h - Ht, 4, Ht);
  final n = 8;
  for (var i = 0; i < n; i++) {
    final x0 = x - 6 + ((w + 12) * i) / n, x1 = x - 6 + ((w + 12) * (i + 1)) / n;
    poly(c, [[x0 + K * (Ht + 14), y - Ht + 4], [x1 + K * (Ht + 14), y - Ht + 4], [x1 + K * Ht, y + h - Ht + 10], [x0 + K * Ht, y + h - Ht + 10]], i % 2 != 0 ? "#d94a4a" : "#f7e7c6", "rgba(0,0,0,0.25)", 0.8);
    c.fillStyle = i % 2 != 0 ? "#d94a4a" : "#f7e7c6";
    c.beginPath();
    c.arc((x0 + x1) / 2 + K * Ht, y + h - Ht + 10, (x1 - x0) / 2, 0, math.pi);
    c.fill();
  }
}

dynamic wall(Ctx2D c, num x, num y, num w, num h, num H, double Function() R) {
  final col = "#c9a878";
  box(c, x, y, w, h, H, "#8a6a4a", frontGrad(c, x, y, h, H, col), shade(col, -0.4));
  // bricks on the front face
  c.save();
  c.beginPath();
  c.moveTo(x, y + h);
  c.lineTo(x + w, y + h);
  c.lineTo(x + w + K * H, y + h - H);
  c.lineTo(x + K * H, y + h - H);
  c.closePath();
  c.clip();
  for (var row = 0; row < H / 10; row++) {
    final yy = y + h - row * 10;
    c.fillStyle = "rgba(60,35,15,0.28)";
    c.fillRect(x - 20, yy - 1, w + K * H + 40, 1.4);
    for (var xx = x - 30 + (row % 2) * 12 + K * row * 10; xx < x + w + K * H; xx += 24) c.fillRect(xx, yy - 10, 1.4, 10);
    if (R() < 0.3) {
      c.fillStyle = "rgba(255,255,255,0.06)";
      c.fillRect(x + R() * w, yy - 9, 20, 8);
    }
  }
  c.restore();
  // a carved cap along the top
  final s = K * H;
  c.strokeStyle = "rgba(255,230,190,0.35)";
  c.lineWidth = 2;
  c.strokeRect(x + s + 1, y - H + 1, w - 2, h - 2);
}

dynamic furniture(Ctx2D c, String kind, num x, num y, num w, num h, num H, double Function() R) {
  switch (kind) {
    case "table": {
      final t = box(c, x, y, w, h, H, "#a06a3c", frontGrad(c, x, y, h, H, "#7a4f2a"), "#5a371c");
      c.fillStyle = "rgba(255,255,255,0.12)";
      for (var i = 1; i < 4; i++) c.fillRect(t.tx, t.ty + (h * i) / 4, w, 1);
      // a brass lota and a plate
      c.fillStyle = "#e0b04a";
      c.beginPath();
      c.arc(t.tx + w * 0.3, t.ty + h * 0.45, 7, 0, math.pi * 2);
      c.fill();
      c.fillStyle = "#d7dde3";
      c.beginPath();
      c.ellipse(t.tx + w * 0.65, t.ty + h * 0.5, 12, 7, 0, 0, math.pi * 2);
      c.fill();
      break;
    }
    case "chulha": {
      final t = box(c, x, y, w, h, H, "#8a5a3c", frontGrad(c, x, y, h, H, "#6e4129"), "#4e2c19");
      final g = c.createRadialGradient(t.tx + w / 2, t.ty + h / 2, 2, t.tx + w / 2, t.ty + h / 2, w / 2.5);
      g.addColorStop(0, "#fff1a8");
      g.addColorStop(0.4, "#ff8a1f");
      g.addColorStop(1, "rgba(120,20,0,0.9)");
      c.fillStyle = g;
      c.beginPath();
      c.arc(t.tx + w / 2, t.ty + h / 2, w / 3, 0, math.pi * 2);
      c.fill();
      c.fillStyle = "#3a3a40";
      c.beginPath();
      c.ellipse(t.tx + w / 2, t.ty + h / 2 - 6, w / 3.2, h / 5, 0, 0, math.pi * 2);
      c.fill();
      break;
    }
    case "box": {
      final t = box(c, x, y, w, h, H, "#c8a070", frontGrad(c, x, y, h, H, "#a57d52"), "#7a5a38");
      c.strokeStyle = "rgba(70,45,20,0.6)";
      c.lineWidth = 2;
      c.strokeRect(t.tx + 3, t.ty + 3, w - 6, h - 6);
      c.beginPath();
      c.moveTo(t.tx + 3, t.ty + 3);
      c.lineTo(t.tx + w - 3, t.ty + h - 3);
      c.stroke();
      break;
    }
    case "bed": {
      // a charpai: a wooden frame with woven rope
      final t = box(c, x, y, w, h, H, "#e2c88f", frontGrad(c, x, y, h, H, "#7a4f2a"), "#5a371c");
      c.strokeStyle = "rgba(150,110,50,0.6)";
      c.lineWidth = 1;
      for (var i = 4; i < w; i += 7) {
        c.beginPath();
        c.moveTo(t.tx + i, t.ty + 3);
        c.lineTo(t.tx + i - 3, t.ty + h - 3);
        c.stroke();
      }
      c.strokeStyle = "#7a4f2a";
      c.lineWidth = 5;
      c.strokeRect(t.tx, t.ty, w, h);
      c.fillStyle = "#f4f0ff";
      c.beginPath();
      c.roundRect(t.tx + 8, t.ty + 10, 30, h - 20, 8);
      c.fill();
      c.fillStyle = "#9b3d5a";
      c.beginPath();
      c.roundRect(t.tx + 44, t.ty + 6, w - 52, h - 12, 6);
      c.fill();
      break;
    }
    case "sofa": {
      box(c, x, y, w, h, H, "#6c5aa0", frontGrad(c, x, y, h, H, "#4c3e7a"), "#352a58");
      final back = box(c, x, y, w, 16, H + 22, "#7c6ab0", frontGrad(c, x, y, 16, H + 22, "#5a4a8a"), "#3a2e60");
      for (var i = 0; i < 3; i++) {
        c.fillStyle = "#8c7ac0";
        c.beginPath();
        c.roundRect(back.tx + 6 + (i * (w - 12)) / 3, back.ty + 22 + 4, (w - 12) / 3 - 4, h - 26, 6);
        c.fill();
      }
      c.fillStyle = "#e7b53a";
      c.beginPath();
      c.arc(back.tx + w * 0.2, back.ty + 30, 6, 0, math.pi * 2);
      c.arc(back.tx + w * 0.8, back.ty + 30, 6, 0, math.pi * 2);
      c.fill();
      break;
    }
    case "chest": {
      final t = box(c, x, y, w, h, H, "#9a6326", frontGrad(c, x, y, h, H, "#7a4a18"), "#5a3410");
      c.fillStyle = "#e7b53a";
      for (final u in [0.2, 0.8]) {
        final [px, py] = onFront(x, y, w, h, H, u, 0);
        c.beginPath();
        c.moveTo(px, py);
        c.lineTo(px + K * H, py - H);
        c.lineTo(px + K * H + 5, py - H);
        c.lineTo(px + 5, py);
        c.closePath();
        c.fill();
      }
      c.fillRect(t.tx + w * 0.2, t.ty, 5, h);
      c.fillRect(t.tx + w * 0.8, t.ty, 5, h);
      final [lx, ly] = onFront(x, y, w, h, H, 0.5, 0.55);
      c.fillStyle = "#f6d36a";
      c.beginPath();
      c.roundRect(lx - 6, ly - 6, 12, 12, 2);
      c.fill();
      c.fillStyle = "#3a2410";
      c.fillRect(lx - 1, ly - 2, 2, 5);
      break;
    }
    case "altar": {
      final t = box(c, x, y, w, h, H, "#f0c25a", frontGrad(c, x, y, h, H, "#c8902a"), "#8a5a12");
      c.fillStyle = "#c0392b";
      c.fillRect(t.tx + 6, t.ty + 6, w - 12, h - 12);
      for (var i = 0; i < 5; i++) {
        final px = t.tx + 14 + (i * (w - 28)) / 4, py = t.ty + h / 2;
        final g = c.createRadialGradient(px, py - 5, 0, px, py - 5, 12);
        g.addColorStop(0, "rgba(255,210,100,0.9)");
        g.addColorStop(1, "rgba(255,160,40,0)");
        c.fillStyle = g;
        c.fillRect(px - 12, py - 17, 24, 24);
        c.fillStyle = "#ffe27a";
        c.beginPath();
        c.ellipse(px, py - 4, 1.8, 3.5, 0, 0, math.pi * 2);
        c.fill();
      }
      break;
    }
    case "hay": {
      final t = box(c, x, y, w, h, H, "#e6cf6a", frontGrad(c, x, y, h, H, "#cdb24a"), "#9a842e");
      for (var i = 0; i < w * 1.5; i++) {
        c.strokeStyle = R() < 0.5 ? "rgba(255,245,180,0.6)" : "rgba(140,110,30,0.5)";
        c.lineWidth = 1;
        final px = t.tx + R() * w, py = t.ty + R() * h;
        c.beginPath();
        c.moveTo(px, py);
        c.lineTo(px + (R() - 0.5) * 8, py + 4);
        c.stroke();
      }
      c.strokeStyle = "#8a5a2a";
      c.lineWidth = 2;
      for (final u in [0.3, 0.7]) {
        final [px, py] = onFront(x, y, w, h, H, u, 0);
        c.beginPath();
        c.moveTo(px, py);
        c.lineTo(px + K * H, py - H);
        c.lineTo(px + K * H, py - H - h);
        c.stroke();
      }
      break;
    }
    default:
      box(c, x, y, w, h, H, "#9a9a9a", frontGrad(c, x, y, h, H, "#777"), "#555");
  }
}
