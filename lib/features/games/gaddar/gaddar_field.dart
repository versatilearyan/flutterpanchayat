// The village, drawn natively: a port of the web's components/games/gaddar/GaddarField.tsx (same drawing, same
// numbers). The server owns the game; this draws what it says and walks your own villager at once (the same speed and
// walls as the server), so the controls feel instant. Other people are smoothed toward the latest server position.
// The still village (ground) is drawn once into one picture and every building / tree once into its own picture; each
// frame only copies them, sorted with the people, so it stays smooth on phones.
// ignore_for_file: non_constant_identifier_names
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:panchayat/core/config/config.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/games/gaddar/canvas2d.dart';
import 'package:panchayat/features/games/gaddar/gaddar_api.dart';
import 'package:panchayat/features/games/gaddar/js_math.dart';
import 'package:panchayat/features/games/gaddar/looks.dart';
import 'package:panchayat/features/games/gaddar/village3d.dart';

/// A puff of smoke where a gaddaar went into or came out of a vent.
class FieldEffect {
  final double x, y;
  final int at;
  final bool inVent;
  const FieldEffect(this.x, this.y, this.at, this.inVent);
}

/// What is near you, to light the buttons.
class Near {
  final bool task, body, chaupal, victim, vent, fix;
  final int taskId;
  final String? taskKind;
  const Near({this.task = false, this.taskId = 0, this.taskKind, this.body = false, this.chaupal = false, this.victim = false, this.vent = false, this.fix = false});
  bool same(Near o) => task == o.task && taskId == o.taskId && body == o.body && chaupal == o.chaupal && victim == o.victim && vent == o.vent && fix == o.fix;
}

/// What the screen and the field share without rebuilding: the joystick, the "work" button, the latest snapshot
/// and the vent puffs.
class FieldInput {
  double stickX = 0, stickY = 0;
  bool work = false;
  GaddarSnap? snap;
  final List<FieldEffect> effects = [];
}

const VIEW_W = 760.0;
const LAYER = 1.5; // the still village is drawn once at this scale and then only copied
const KILL_RANGE = 85.0, REPORT_RANGE = 110.0, EMERGENCY_RANGE = 100.0, TASK_RANGE = 70.0, FIX_RANGE = 75.0, VENT_RANGE = 60.0;

/* ---------------- profile pictures, loaded once ---------------- */

final Map<String, ui.Image?> _photos = {};
final Set<String> _loading = {};

ui.Image? photoOf(String? url) {
  if (url == null || url.isEmpty) return null;
  if (_photos.containsKey(url)) return _photos[url];
  if (_loading.add(url)) {
    final stream = NetworkImage(mediaFetchUrl(url)).resolve(ImageConfiguration.empty);
    late final ImageStreamListener l;
    l = ImageStreamListener((info, _) {
      _photos[url] = info.image;
      stream.removeListener(l);
    }, onError: (_, _) {
      _photos[url] = null;
      stream.removeListener(l);
    });
    stream.addListener(l);
  }
  return null;
}

/// Loads everyone's picture before the round starts (done when all are in or failed, or after [maxMs]).
Future<void> preloadPhotos(Iterable<String?> urls, [int maxMs = 4000]) async {
  final list = {for (final u in urls) if (u != null && u.isNotEmpty) u};
  for (final u in list) {
    photoOf(u);
  }
  final end = DateTime.now().add(Duration(milliseconds: maxMs));
  while (DateTime.now().isBefore(end) && !list.every(_photos.containsKey)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

bool blocked(GaddarMap map, num x, num y) {
  final r = map.radius;
  if (x < r || y < r || x > map.w - r || y > map.h - r) return true;
  for (final w in map.walls) {
    final cx = jsMax(w.x, jsMin(x, w.x + w.w));
    final cy = jsMax(w.y, jsMin(y, w.y + w.h));
    if (jsHypot(x - cx, y - cy) < r) return true;
  }
  return false;
}

class _Pos {
  double x, y, tx, ty;
  bool alive, moving;
  double face = 1;
  _Pos(this.x, this.y, this.alive, this.moving)
      : tx = x,
        ty = y;
}

class GaddarField extends StatefulWidget {
  final String roomKey, myId;
  final GaddarMap map;
  final List<GaddarPlayer> players;
  final GaddarMe? me;
  final FieldInput input;

  /// While a little kaam game is open the villager stands still.
  final bool frozen;
  final void Function(Near) onNear;

  /// Called once the village has been drawn (the loading screen waits for it).
  final VoidCallback onReady;
  const GaddarField({super.key, required this.roomKey, required this.myId, required this.map, required this.players, required this.me, required this.input, required this.frozen, required this.onNear, required this.onReady});

  @override
  State<GaddarField> createState() => _GaddarFieldState();
}

class _GaddarFieldState extends State<GaddarField> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_frame);
  final _repaint = ValueNotifier<int>(0);
  ui.Image? _layer;
  List<Sprite> _sprites = const [];
  bool _ready = false;

  final Map<String, _Pos> pos = {};
  double mineX = 0, mineY = 0;
  bool mineInit = false;
  Duration _last = Duration.zero;
  int _sentAt = 0, _nearAt = 0;
  ({double dx, double dy, bool work}) _sent = (dx: 0, dy: 0, work: false);
  double t = 0;
  Near _near = const Near();

  @override
  void initState() {
    super.initState();
    mineX = widget.map.meeting[0];
    mineY = widget.map.meeting[1];
    _build();
  }

  Future<void> _build() async {
    final m = widget.map;
    try {
      // The still village (ground) is drawn once; every frame only copies the part in view
      final layer = await offscreen((m.w * LAYER).round(), (m.h * LAYER).round(), (c) {
        c.scale(LAYER, LAYER);
        drawGround(c, m);
      });
      final sprites = await buildSprites(m, 1.25);
      if (!mounted) {
        layer.dispose();
        for (final s in sprites) {
          s.img.dispose();
        }
        return;
      }
      _layer = layer;
      _sprites = sprites;
    } catch (_) {
      // Draw without the pictures rather than not at all
    }
    if (!mounted) return;
    _ready = true;
    _ticker.start();
    Future<void>.delayed(const Duration(milliseconds: 50), () {
      if (mounted) widget.onReady();
    });
  }

  @override
  void didUpdateWidget(GaddarField old) {
    super.didUpdateWidget(old);
    if (old.map != widget.map) {
      _disposePictures();
      _ready = false;
      _ticker.stop();
      pos.clear();
      mineInit = false;
      mineX = widget.map.meeting[0];
      mineY = widget.map.meeting[1];
      _build();
    }
  }

  void _disposePictures() {
    _layer?.dispose();
    _layer = null;
    for (final s in _sprites) {
      s.img.dispose();
    }
    _sprites = const [];
  }

  @override
  void dispose() {
    _ticker.dispose();
    _disposePictures();
    _repaint.dispose();
    try {
      Realtime.instance.publish(gaddarMoveDest(widget.roomKey), {'dx': 0, 'dy': 0, 'work': false});
    } catch (_) {
      // offline: the server stops you on its own
    }
    super.dispose();
  }

  void _frame(Duration elapsed) {
    final dt = math.min(0.05, (elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    t += dt;
    final now = DateTime.now().millisecondsSinceEpoch;
    final m = widget.map, my = widget.me, plist = widget.players, myId = widget.myId, input = widget.input;
    final snap = input.snap;
    GaddarPlayer? meInfo;
    for (final p in plist) {
      if (p.id == myId) meInfo = p;
    }
    final alive = my != null ? my.alive : meInfo?.alive != false;
    final inVent = my?.vent != null;

    // Server positions
    if (snap != null) {
      final present = <String>{};
      for (final q in snap.p) {
        final id = '${q[0]}';
        present.add(id);
        final x = (q[1] as num).toDouble(), y = (q[2] as num).toDouble();
        final a = q[3] == 1, mv = q[4] == 1;
        final cur = pos[id];
        if (cur == null) {
          pos[id] = _Pos(x, y, a, mv);
        } else {
          cur
            ..tx = x
            ..ty = y
            ..alive = a
            ..moving = mv;
        }
        if (id == myId && !mineInit) {
          mineX = x;
          mineY = y;
          mineInit = true;
        }
      }
      // Someone gone from the picture (in a vent, or left): stop drawing them
      pos.removeWhere((id, _) => !present.contains(id) && id != myId);
    }

    // My own walking, at once (joystick, or W A S D / arrows on a keyboard)
    var dx = input.stickX, dy = input.stickY;
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    if (keys.contains(LogicalKeyboardKey.keyA) || keys.contains(LogicalKeyboardKey.arrowLeft)) dx -= 1;
    if (keys.contains(LogicalKeyboardKey.keyD) || keys.contains(LogicalKeyboardKey.arrowRight)) dx += 1;
    if (keys.contains(LogicalKeyboardKey.keyW) || keys.contains(LogicalKeyboardKey.arrowUp)) dy -= 1;
    if (keys.contains(LogicalKeyboardKey.keyS) || keys.contains(LogicalKeyboardKey.arrowDown)) dy += 1;
    final len = jsHypot(dx, dy);
    if (len > 1) {
      dx /= len;
      dy /= len;
    }
    if (input.work || widget.frozen || inVent) {
      dx = 0;
      dy = 0;
    }
    if (inVent) {
      mineX = my!.vent!.x;
      mineY = my.vent!.y;
      mineInit = true;
    } else if (mineInit) {
      final nx = mineX + dx * m.speed * dt;
      final ny = mineY + dy * m.speed * dt;
      if (!alive) {
        mineX = jsMax(m.radius, jsMin(m.w - m.radius, nx)).toDouble();
        mineY = jsMax(m.radius, jsMin(m.h - m.radius, ny)).toDouble();
      } else {
        if (!blocked(m, nx, mineY)) mineX = nx;
        if (!blocked(m, mineX, ny)) mineY = ny;
      }
      // Follow the server: a big difference (a meeting, a vent) snaps; a small one only when standing still
      final s = pos[myId];
      if (s != null) {
        final err = jsHypot(s.tx - mineX, s.ty - mineY);
        if (err > 120) {
          mineX = s.tx;
          mineY = s.ty;
        } else if (dx == 0 && dy == 0 && err > 1) {
          final k = 1 - math.exp(-dt * 8);
          mineX += (s.tx - mineX) * k;
          mineY += (s.ty - mineY) * k;
        }
      }
      if (dx != 0) pos[myId]?.face = dx > 0 ? 1 : -1;
    }

    // Tell the server (about 15 times a second while it changes, once a second otherwise)
    final wantWork = input.work && !inVent;
    if (now - _sentAt > 66 && ((dx - _sent.dx).abs() > 0.02 || (dy - _sent.dy).abs() > 0.02 || wantWork != _sent.work || now - _sentAt > 1000)) {
      _sentAt = now;
      _sent = (dx: dx, dy: dy, work: wantWork);
      try {
        Realtime.instance.publish(gaddarMoveDest(widget.roomKey), {'dx': jsRound(dx * 100) / 100, 'dy': jsRound(dy * 100) / 100, 'work': wantWork});
      } catch (_) {
        _sentAt = now - 750; // offline for a moment: try again in a quarter second
      }
    }

    // Smooth the others
    for (final e in pos.entries) {
      final p = e.value;
      if (e.key == myId) {
        p
          ..x = mineX
          ..y = mineY;
        continue;
      }
      final k = 1 - math.exp(-dt * 14);
      p.x += (p.tx - p.x) * k;
      p.y += (p.ty - p.y) * k;
      if ((p.tx - p.x).abs() > 1) p.face = p.tx > p.x ? 1 : -1;
    }

    // What is near me
    if (now - _nearAt > 200 && mineInit) {
      _nearAt = now;
      var taskId = 0;
      String? taskKind;
      var best = TASK_RANGE;
      for (final tk in my?.tasks ?? const <GaddarTask>[]) {
        final d = jsHypot(tk.x - mineX, tk.y - mineY);
        if (tk.p < 1 && d <= best) {
          best = d;
          taskId = tk.id;
          taskKind = tk.kind;
        }
      }
      final body = snap?.b.any((b) => jsHypot((b[1] as num) - mineX, (b[2] as num) - mineY) <= REPORT_RANGE) ?? false;
      final chaupal = jsHypot(m.meeting[0] - mineX, m.meeting[1] - mineY) <= EMERGENCY_RANGE;
      var victim = false;
      if (my?.role == 'GADDAR' && !inVent) {
        for (final e in pos.entries) {
          if (e.key != myId && e.value.alive && !my!.mates.contains(e.key) && jsHypot(e.value.x - mineX, e.value.y - mineY) <= KILL_RANGE) victim = true;
        }
      }
      final nearVent = my?.role == 'GADDAR' && !inVent && m.vents.any((v) => jsHypot(v.x - mineX, v.y - mineY) <= VENT_RANGE);
      var fix = false;
      final sb = snap?.sb;
      if (sb != null && my?.role != 'GADDAR' && alive) {
        final pts = sb.$1 == 'L' ? [m.lightFix] : m.reactor;
        fix = pts.any((q) => jsHypot(q[0] - mineX, q[1] - mineY) <= FIX_RANGE);
      }
      final n = Near(task: taskId != 0, taskId: taskId, taskKind: taskKind, body: body, chaupal: chaupal, victim: victim, vent: nearVent, fix: fix);
      if (!n.same(_near)) {
        _near = n;
        widget.onNear(n);
      }
    }
    _repaint.value++;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          painter: _FieldPainter(this, _repaint),
          size: Size.infinite,
          isComplex: true,
          willChange: true,
        ),
      );
}

class _FieldPainter extends CustomPainter {
  final _GaddarFieldState s;
  _FieldPainter(this.s, Listenable repaint) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    if (!s._ready) {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF1C2A1C));
      return;
    }
    final w = s.widget;
    final my = w.me;
    GaddarPlayer? meInfo;
    for (final p in w.players) {
      if (p.id == w.myId) meInfo = p;
    }
    draw(Ctx2D(canvas), size.width, size.height, s._layer, s._sprites, w.map, w.players, my, w.input.snap, s.pos, s.mineX, s.mineY, s.mineInit, w.myId,
        my != null ? my.alive : meInfo?.alive != false, my?.vent != null, w.input.effects, s.t);
  }

  @override
  bool shouldRepaint(covariant _FieldPainter old) => false;
}

/* ---------------- drawing ---------------- */

void draw(Ctx2D ctx, double W, double H, ui.Image? layer, List<Sprite> sprites, GaddarMap m, List<GaddarPlayer> plist, GaddarMe? my, GaddarSnap? snap, Map<String, _Pos> pos, double mineX, double mineY, bool mineInit, String myId,
    bool alive, bool inVent, List<FieldEffect> effects, double t) {
  // Show about 760 world pixels across, but never more than the map is tall (a tall phone zooms in a little)
  final scale = math.max(W / VIEW_W, H / m.h);
  final viewW = W / scale;
  final viewH = H / scale;
  final camX = jsMax(0, jsMin(m.w - viewW, mineX - viewW / 2)).toDouble();
  final camY = jsMax(0, jsMin(m.h - viewH, mineY - viewH / 2)).toDouble();
  ctx.fillStyle = "#1c2a1c";
  ctx.fillRect(0, 0, W, H);
  if (layer != null) ctx.drawImagePart(layer, camX * LAYER, camY * LAYER, viewW * LAYER, viewH * LAYER, 0, 0, W, H);
  ctx.save();
  ctx.scale(scale, scale);
  ctx.translate(-camX, -camY);

  // Cloud shadows drifting slowly over the village
  for (var i = 0; i < 3; i++) {
    final span = m.w + 900;
    final cx = ((t * (14 + i * 5) + i * 700) % span) - 450;
    final cy = (m.h * (0.2 + i * 0.3) + math.sin(t * 0.05 + i) * 60) % m.h;
    if (cx + 420 < camX || cx - 420 > camX + viewW || cy + 260 < camY || cy - 260 > camY + viewH) continue;
    ctx.save();
    ctx.translate(cx, cy);
    ctx.scale(1, 0.6);
    final g = ctx.createRadialGradient(0, 0, 40, 0, 0, 380);
    g.addColorStop(0, "rgba(8,16,30,0.16)");
    g.addColorStop(1, "rgba(8,16,30,0)");
    ctx.fillStyle = g;
    ctx.fillRect(-380, -380, 760, 760);
    ctx.restore();
  }

  final sab = snap?.sb;
  final lightsOut = sab?.$1 == "L";

  // The Sarpanch's bell at the baithak spot: a little wooden frame with a brass bell that swings
  {
    final bx = m.meeting[0], by = m.meeting[1];
    final glow = ctx.createRadialGradient(bx, by, 4, bx, by, 46);
    glow.addColorStop(0, "rgba(255,214,110,${0.35 + math.sin(t * 3) * 0.1})");
    glow.addColorStop(1, "rgba(255,214,110,0)");
    ctx.fillStyle = glow;
    ctx.fillRect(bx - 46, by - 46, 92, 92);
    ctx.fillStyle = "rgba(0,0,0,0.3)";
    ctx.beginPath();
    ctx.ellipse(bx + 8, by + 6, 30, 9, 0, 0, math.pi * 2);
    ctx.fill();
    ctx.fillStyle = "#6b4423";
    ctx.fillRect(bx - 24, by - 52, 6, 54);
    ctx.fillRect(bx + 18, by - 52, 6, 54);
    ctx.fillStyle = "#8a5a32";
    ctx.fillRect(bx - 28, by - 58, 56, 8);
    ctx.save();
    ctx.translate(bx, by - 50);
    ctx.rotate(math.sin(t * 2.4) * 0.18);
    final bell = ctx.createLinearGradient(-14, 0, 14, 0);
    bell.addColorStop(0, "#fff0b0");
    bell.addColorStop(0.45, "#e0b24a");
    bell.addColorStop(1, "#8a5a12");
    ctx.fillStyle = bell;
    ctx.beginPath();
    ctx.moveTo(-5, 4);
    ctx.quadraticCurveTo(-7, 14, -15, 28);
    ctx.lineTo(15, 28);
    ctx.quadraticCurveTo(7, 14, 5, 4);
    ctx.closePath();
    ctx.fill();
    ctx.fillStyle = "#7a5a10";
    ctx.beginPath();
    ctx.arc(0, 30, 4, 0, math.pi * 2);
    ctx.fill();
    ctx.restore();
  }

  // The vent you're hiding in (the grates themselves are part of the ground)
  if (inVent && my?.vent != null) {
    ctx.strokeStyle = "#ff6b6b";
    ctx.lineWidth = 4;
    ctx.strokeRect(my!.vent!.x - 28, my.vent!.y - 19, 56, 38);
  }

  // Sabotage fix points
  if (sab != null) {
    final pts = sab.$1 == "L" ? [(m.lightFix[0], m.lightFix[1], "Bijli ka box")] : [(m.reactor[0][0], m.reactor[0][1], "Pump 1"), (m.reactor[1][0], m.reactor[1][1], "Pump 2")];
    for (final (x, y, label) in pts) {
      ctx.beginPath();
      ctx.arc(x, y, 30 + math.sin(t * 6) * 4, 0, math.pi * 2);
      ctx.fillStyle = "rgba(255,60,60,0.35)";
      ctx.fill();
      ctx.lineWidth = 4;
      ctx.strokeStyle = "#ff4d4d";
      ctx.stroke();
      ctx.fillStyle = "#fff";
      ctx.font = "bold 14px sans-serif";
      ctx.textAlign = "center";
      ctx.fillText(label, x, y - 40);
      ctx.fillText(sab.$1 == "L" ? "💡" : "💧", x, y + 6);
    }
  }

  // My tasks: a glowing ring on the ground with a beam of light and a floating marker
  if (my != null) {
    for (final tk in my.tasks) {
      final done = tk.p >= 1;
      final col = done ? "61,200,110" : "255,206,64";
      final pulse = done ? 0 : math.sin(t * 4) * 0.5 + 0.5;
      ctx.save();
      ctx.translate(tk.x, tk.y);
      ctx.save();
      ctx.scale(1, 0.5);
      final glow = ctx.createRadialGradient(0, 0, 4, 0, 0, 44);
      glow.addColorStop(0, "rgba($col,${0.45 + pulse * 0.2})");
      glow.addColorStop(1, "rgba($col,0)");
      ctx.fillStyle = glow;
      ctx.fillRect(-44, -44, 88, 88);
      ctx.lineWidth = 3;
      ctx.strokeStyle = "rgba($col,0.95)";
      ctx.beginPath();
      ctx.arc(0, 0, 26 + pulse * 3, 0, math.pi * 2);
      ctx.stroke();
      ctx.restore();
      if (!done) {
        final beam = ctx.createLinearGradient(0, -70, 0, 0);
        beam.addColorStop(0, "rgba($col,0)");
        beam.addColorStop(1, "rgba($col,0.35)");
        ctx.fillStyle = beam;
        ctx.beginPath();
        ctx.moveTo(-10, 0);
        ctx.lineTo(-4, -70);
        ctx.lineTo(4, -70);
        ctx.lineTo(10, 0);
        ctx.closePath();
        ctx.fill();
      }
      // floating marker
      final fy = -46 + math.sin(t * 2.5 + tk.id) * 4;
      ctx.fillStyle = "rgba(0,0,0,0.35)";
      ctx.beginPath();
      ctx.arc(1.5, fy + 2, 11, 0, math.pi * 2);
      ctx.fill();
      final mk = ctx.createRadialGradient(-3, fy - 4, 1, 0, fy, 12);
      mk.addColorStop(0, "#fffbe6");
      mk.addColorStop(1, done ? "#2ea44f" : "#f2a81d");
      ctx.fillStyle = mk;
      ctx.beginPath();
      ctx.arc(0, fy, 11, 0, math.pi * 2);
      ctx.fill();
      ctx.fillStyle = done ? "#0f3d1c" : "#4a2a00";
      ctx.font = "900 14px sans-serif";
      ctx.textAlign = "center";
      ctx.fillText(done ? "✓" : "!", 0, fy + 5);
      if (!done && tk.p > 0) {
        ctx.fillStyle = "rgba(0,0,0,0.6)";
        ctx.beginPath();
        ctx.roundRect(-30, 16, 60, 8, 4);
        ctx.fill();
        ctx.fillStyle = "#ffd640";
        ctx.beginPath();
        ctx.roundRect(-30, 16, 60 * tk.p, 8, 4);
        ctx.fill();
      }
      ctx.restore();
      if (jsHypot(tk.x - mineX, tk.y - mineY) < 160) {
        ctx.font = "800 13px sans-serif";
        ctx.textAlign = "center";
        ctx.fillStyle = "rgba(0,0,0,0.55)";
        ctx.fillText(tk.name, tk.x + 1, tk.y - 66 + 1);
        ctx.fillStyle = "#fff";
        ctx.fillText(tk.name, tk.x, tk.y - 66);
      }
    }
  }

  GaddarPlayer? info(String id) {
    for (final p in plist) {
      if (p.id == id) return p;
    }
    return null;
  }

  // Bodies (laash)
  for (final b in snap?.b ?? const <List<dynamic>>[]) {
    final inf = info('${b[0]}');
    ctx.save();
    ctx.translate(b[1] as num, b[2] as num);
    ctx.rotate(-0.4);
    ctx.fillStyle = gaddarColors[(inf?.color ?? 0) % gaddarColors.length];
    ctx.beginPath();
    ctx.ellipse(0, 6, 22, 13, 0, 0, math.pi * 2);
    ctx.fill();
    ctx.fillStyle = "#f2c9a0";
    ctx.beginPath();
    ctx.arc(-18, 0, 10, 0, math.pi * 2);
    ctx.fill();
    ctx.strokeStyle = "#222";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(-23, -4);
    ctx.lineTo(-17, 2);
    ctx.moveTo(-17, -4);
    ctx.lineTo(-23, 2);
    ctx.stroke();
    ctx.restore();
  }

  // People and everything tall, back to front: whoever stands lower on the map is drawn later (in front)
  final isGaddar = my?.role == "GADDAR";
  final vision = isGaddar ? 340 : lightsOut ? 85 : 260;
  final items = <(double, Sprite?, (String, _Pos, GaddarPlayer)?)>[];
  final vx0 = camX - 60, vx1 = camX + viewW + 60, vy0 = camY - 60, vy1 = camY + viewH + 60;
  for (final sp in sprites) {
    if (sp.x < vx1 && sp.x + sp.w > vx0 && sp.y < vy1 && sp.y + sp.h > vy0) items.add((sp.baseY.toDouble(), sp, null));
  }
  final tags = <(double, double, bool, String, bool, bool)>[];
  for (final e in pos.entries) {
    final id = e.key, p = e.value;
    final inf = info(id);
    if (inf == null || inf.gone) continue;
    final isMe = id == myId;
    if (inVent && isMe) continue;
    if (!p.alive && alive) continue; // the living can't see ghosts
    if (!isMe && alive && jsHypot(p.x - mineX, p.y - mineY) > vision + 30) continue;
    items.add((p.y + 18, null, (id, p, inf)));
  }
  items.sort((a, b) => a.$1.compareTo(b.$1));
  for (final it in items) {
    final sp = it.$2;
    if (sp != null) {
      // You're behind it: see through it a little so you never lose yourself
      final behind = mineInit && mineY + 18 < sp.baseY && (covers(sp, mineX, mineY - 4) || covers(sp, mineX, mineY - 22));
      if (behind) ctx.globalAlpha = 0.5;
      ctx.drawImage(sp.img, sp.x, sp.y, sp.w, sp.h);
      ctx.globalAlpha = 1;
    } else if (it.$3 case (final id, final p, final inf)) {
      final isMe = id == myId;
      final mate = my?.mates.contains(id) ?? false;
      drawVillager(ctx, p.x, p.y, gaddarColors[inf.color % gaddarColors.length], p.face, p.moving, t, !p.alive, inf.name, isMe, mate, photoOf(inf.avatarUrl), inf.hat, inf.suit, inf.acc, false);
      tags.add((p.x, p.y, !p.alive, inf.name, isMe, mate));
    }
  }
  // Names on top of everything, so a roof never hides who is where
  for (final tg in tags) {
    drawTag(ctx, tg.$1, tg.$2, tg.$4, tg.$3, tg.$5, tg.$6);
  }

  // Puffs where a gaddaar went into or came out of a vent
  final nowMs = DateTime.now().millisecondsSinceEpoch;
  for (final e in effects) {
    final age = (nowMs - e.at) / 1000;
    if (age > 1.6) continue;
    ctx.globalAlpha = math.max(0, 1 - age / 1.6);
    for (var i = 0; i < 6; i++) {
      final a = (i / 6) * math.pi * 2 + age;
      ctx.beginPath();
      ctx.arc(e.x + math.cos(a) * (10 + age * 28), e.y + math.sin(a) * (10 + age * 20) - age * 14, 8 + age * 6, 0, math.pi * 2);
      ctx.fillStyle = "#c9c9d1";
      ctx.fill();
    }
    ctx.globalAlpha = 1;
  }
  effects.removeWhere((e) => nowMs - e.at > 2000);

  // Fireflies drifting about (cheap: a few dots)
  if (!lightsOut) {
    for (var i = 0; i < 16; i++) {
      final fx = camX + ((i * 197 + t * (6 + (i % 4) * 3) * 10) % viewW);
      final fy = camY + ((i * 113 + math.sin(t * 0.7 + i) * 40 + 400) % viewH);
      final a = 0.35 + 0.35 * math.sin(t * 2.2 + i * 1.7);
      ctx.fillStyle = "rgba(255,235,150,${a * 0.35})";
      ctx.beginPath();
      ctx.arc(fx, fy, 5, 0, math.pi * 2);
      ctx.fill();
      ctx.fillStyle = "rgba(255,250,200,$a)";
      ctx.beginPath();
      ctx.arc(fx, fy, 1.8, 0, math.pi * 2);
      ctx.fill();
    }
  }
  ctx.restore();

  // Fog: the living only see a little way (the traitors a bit further); in a vent the place is dimmed
  if (inVent) {
    ctx.fillStyle = "rgba(10,12,24,0.72)";
    ctx.fillRect(0, 0, W, H);
  } else if (alive) {
    final cx = (mineX - camX) * scale, cy = (mineY - camY) * scale, r = vision * scale;
    final g = ctx.createRadialGradient(cx, cy, r * 0.5, cx, cy, r);
    g.addColorStop(0, "rgba(8,10,20,0)");
    g.addColorStop(1, lightsOut && !isGaddar ? "rgba(2,3,10,0.97)" : "rgba(8,10,20,0.86)");
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, W, H);
  } else {
    ctx.fillStyle = "rgba(60,70,120,0.16)";
    ctx.fillRect(0, 0, W, H);
  }
  // Warm late-afternoon light from the top left
  if (!lightsOut && !inVent) {
    final sun = ctx.createLinearGradient(0, 0, W, H);
    sun.addColorStop(0, "rgba(255,214,150,0.10)");
    sun.addColorStop(0.6, "rgba(255,190,120,0.03)");
    sun.addColorStop(1, "rgba(40,20,80,0.10)");
    ctx.fillStyle = sun;
    ctx.fillRect(0, 0, W, H);
  }
  // A soft dark edge so the middle of the screen stands out
  {
    final vg = ctx.createRadialGradient(W / 2, H / 2, math.min(W, H) * 0.45, W / 2, H / 2, math.max(W, H) * 0.75);
    vg.addColorStop(0, "rgba(10,4,24,0)");
    vg.addColorStop(1, "rgba(10,4,24,0.4)");
    ctx.fillStyle = vg;
    ctx.fillRect(0, 0, W, H);
  }
  // A red edge while something is being sabotaged
  if (sab != null) {
    final a = 0.12 + 0.1 * math.sin(t * 6);
    final g2 = ctx.createRadialGradient(W / 2, H / 2, math.min(W, H) * 0.35, W / 2, H / 2, math.max(W, H) * 0.7);
    g2.addColorStop(0, "rgba(255,0,0,0)");
    g2.addColorStop(1, "rgba(255,30,30,${a + 0.25})");
    ctx.fillStyle = g2;
    ctx.fillRect(0, 0, W, H);
  }
}

void drawVillager(Ctx2D ctx, num x, num y, String color, num face, bool moving, double t, bool ghost, String name, bool isMe, bool mate, ui.Image? photo,
    [int hat = 0, int suit = 0, int acc = 0, bool tag = true]) {
  ctx.save();
  ctx.globalAlpha = ghost ? 0.5 : 1;
  final bob = moving ? math.sin(t * 14) * 2.5 : 0.0;
  ctx.translate(x, y + bob);
  ctx.lineJoin = "round";
  // a soft shadow falling to the bottom right (the same sun as the buildings), squashed while stepping
  ctx.fillStyle = "rgba(0,0,0,0.22)";
  ctx.beginPath();
  ctx.ellipse(6, 22 - bob, 20 - bob.abs(), 6.5, -0.15, 0, math.pi * 2);
  ctx.fill();
  ctx.fillStyle = "rgba(0,0,0,0.3)";
  ctx.beginPath();
  ctx.ellipse(0, 21 - bob, 13, 4.5, 0, 0, math.pi * 2);
  ctx.fill();
  // little puffs of dust at the feet while walking
  if (moving && !ghost) {
    for (var k = 0; k < 3; k++) {
      final ph = (t * 2.2 + k / 3) % 1;
      ctx.fillStyle = "rgba(225,205,165,${0.35 * (1 - ph)})";
      ctx.beginPath();
      ctx.arc(-face * (8 + ph * 16) + (k - 1) * 4, 20 - bob - ph * 8, 2.5 + ph * 4, 0, math.pi * 2);
      ctx.fill();
    }
  }
  if (isMe) {
    ctx.fillStyle = "${color}33";
    ctx.beginPath();
    ctx.ellipse(0, 20, 24, 9, 0, 0, math.pi * 2);
    ctx.fill();
  }
  // legs (rounded, lit from the left) and little juttis
  final step = moving ? math.sin(t * 14) * 4 : 0.0;
  for (final (lx, lh) in [(-9.0, 12 + step), (2.0, 12 - step)]) {
    final lg = ctx.createLinearGradient(lx, 0, lx + 7, 0);
    lg.addColorStop(0, "#4a3226");
    lg.addColorStop(1, "#1e120c");
    ctx.fillStyle = lg;
    ctx.beginPath();
    ctx.roundRect(lx, 10, 7, lh, 3);
    ctx.fill();
    ctx.fillStyle = "#8a3b1a";
    ctx.beginPath();
    ctx.ellipse(lx + 3.5 + face * 1.5, 10 + lh, 5, 2.6, 0, 0, math.pi * 2);
    ctx.fill();
  }
  // kurta
  ctx.lineWidth = 2.6;
  ctx.strokeStyle = "rgba(20,8,30,0.85)";
  ctx.fillStyle = (suit >= 0 && suit < SUIT_COLORS.length ? SUIT_COLORS[suit] : null) ?? color;
  ctx.beginPath();
  ctx.roundRect(-16, -12, 32, 31, 11);
  ctx.fill();
  ctx.stroke();
  ctx.fillStyle = "rgba(255,255,255,0.28)";
  ctx.fillRect(-2, -12, 4, 31);
  // round, 3D-looking body: light from the top left, shade on the lower right
  final sh = ctx.createLinearGradient(-16, -12, 16, 19);
  sh.addColorStop(0, "rgba(255,255,255,0.22)");
  sh.addColorStop(0.55, "rgba(0,0,0,0)");
  sh.addColorStop(1, "rgba(0,0,0,0.38)");
  ctx.fillStyle = sh;
  ctx.beginPath();
  ctx.roundRect(-16, -12, 32, 31, 11);
  ctx.fill();
  // a rim of light on the left edge and a shine on the shoulder: reads as a rounded body
  ctx.strokeStyle = "rgba(255,255,255,0.35)";
  ctx.lineWidth = 1.6;
  ctx.beginPath();
  ctx.moveTo(-14, 14);
  ctx.quadraticCurveTo(-16, -6, -8, -11);
  ctx.stroke();
  ctx.fillStyle = "rgba(255,255,255,0.32)";
  ctx.beginPath();
  ctx.ellipse(-7, -6, 5, 2.6, -0.5, 0, math.pi * 2);
  ctx.fill();
  // head: the player's own picture when there is one
  {
    final hg = ctx.createRadialGradient(-4, -24, 2, 0, -19, 14);
    hg.addColorStop(0, "#ffe2c2");
    hg.addColorStop(1, "#d9a47a");
    ctx.beginPath();
    ctx.arc(0, -19, 13, 0, math.pi * 2);
    ctx.fillStyle = hg;
    ctx.fill();
  }
  if (photo != null) {
    ctx.save();
    ctx.beginPath();
    ctx.arc(0, -19, 12, 0, math.pi * 2);
    ctx.clip();
    final s2 = 24 / math.max(1, math.min(photo.width, photo.height));
    final w2 = photo.width * s2, h2 = photo.height * s2;
    ctx.drawImage(photo, -w2 / 2, -19 - h2 / 2, w2, h2);
    ctx.restore();
  } else {
    ctx.fillStyle = "#222";
    ctx.fillRect(face > 0 ? 1 : -7, -22, 3, 4.5);
    ctx.fillRect(face > 0 ? 6 : -2, -22, 3, 4.5);
  }
  ctx.lineWidth = 2.6;
  ctx.strokeStyle = "rgba(20,8,30,0.85)";
  ctx.beginPath();
  ctx.arc(0, -19, 13, 0, math.pi * 2);
  ctx.stroke();
  drawAcc(ctx, acc);
  drawHat(ctx, hat, color);
  ctx.restore();
  if (tag) drawTag(ctx, x, y, name, ghost, isMe, mate);
}

/// A name tag: a little glass pill above the head.
void drawTag(Ctx2D ctx, num x, num y, String name, bool ghost, bool isMe, bool mate) {
  if (name.isEmpty) return;
  ctx.save();
  ctx.globalAlpha = ghost ? 0.6 : 1;
  ctx.font = "bold 12px sans-serif";
  ctx.textAlign = "center";
  final label = name.characters.length > 12 ? '${name.characters.take(11)}…' : name;
  final w3 = ctx.measureText(label).width + 16;
  ctx.fillStyle = mate ? "rgba(190,18,40,0.85)" : "rgba(14,8,30,0.62)";
  ctx.beginPath();
  ctx.roundRect(x - w3 / 2, y - 62, w3, 17, 8.5);
  ctx.fill();
  ctx.strokeStyle = isMe ? "#ffe08a" : "rgba(255,255,255,0.25)";
  ctx.lineWidth = 1.4;
  ctx.stroke();
  ctx.fillStyle = isMe ? "#ffe08a" : "#fff";
  ctx.fillText(label, x, y - 49.5);
  ctx.restore();
}

/// A one-off villager picture (the lobby, the result screen): [size] px tall, standing still.
class VillagerArt extends StatelessWidget {
  final String color, name;
  final int hat, suit, acc;
  final String? avatarUrl;
  final double size;
  final bool ghost;
  const VillagerArt({super.key, required this.color, this.name = '', this.hat = 0, this.suit = 0, this.acc = 0, this.avatarUrl, this.size = 64, this.ghost = false});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _VillagerPainter(this)),
      );
}

class _VillagerPainter extends CustomPainter {
  final VillagerArt v;
  _VillagerPainter(this.v);

  @override
  void paint(Canvas canvas, Size size) {
    final ctx = Ctx2D(canvas);
    // The villager spans about y -48..24 around its feet line: fit that into the box
    final k = size.height / 76;
    ctx.translate(size.width / 2, size.height * .66);
    ctx.scale(k, k);
    drawVillager(ctx, 0, 0, v.color, 1, false, 0, v.ghost, v.name, false, false, photoOf(v.avatarUrl), v.hat, v.suit, v.acc, false);
  }

  @override
  bool shouldRepaint(covariant _VillagerPainter old) => old.v != v;
}
