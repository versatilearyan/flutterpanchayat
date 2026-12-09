/// Room red packets (components/redpacket/RedPacket.tsx + lib/app/redpacket-store.tsx), run by the server:
///   POST /api/v1/voice-rooms/{roomId}/red-packets   { amount, cover, delaySeconds }
///   GET  /api/v1/voice-rooms/{roomId}/red-packets/current
///   POST /api/v1/red-packets/{id}/grab
/// Live: /topic/voice-rooms/{roomId}/redpacket.
///
/// The floating envelope button opens the Send sheet (only packets in your Bag can be sent). A drop shows a small
/// timer, then the last 10 seconds take the stage, then the rain: tap the falling envelopes to loot. When it ends a
/// result card shows what you got, and the room chat names the top five.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/authentication/state/session.dart' show SessionScope;
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/market/ui/shop_screen.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';

/* ---------------- data (lib/app/redpacket.ts) ---------------- */

class RpTier {
  final String id, label, name, tone;
  final int amount;
  const RpTier(this.id, this.amount, this.label, this.name, this.tone);
}

const rpTiers = [
  RpTier('rp-10k', 10000, '10K', 'Gold Red Packet', 'red'),
  RpTier('rp-50k', 50000, '50K', 'Royal Red Packet', 'royal'),
  RpTier('rp-80k', 80000, '80K', 'Maharaja Red Packet', 'maharaja'),
];
RpTier rpTierFor(int amount) => rpTiers.firstWhere((t) => t.amount == amount, orElse: () => rpTiers.first);

const rpCovers = [('red', 'Classic'), ('royal', 'Royal'), ('maharaja', 'Maharaja'), ('genda', 'Genda Phool'), ('mor', 'Mor Pankh')];
const rpTimers = [(10, '10 sec'), (30, '30 sec'), (60, '1 min'), (180, '3 min')];

class _Tone {
  final Color top, bottom, flap, trim;
  const _Tone(this.top, this.bottom, this.flap, this.trim);
}

const _tones = {
  'red': _Tone(Color(0xFFFF5A4E), Color(0xFFD81F2A), Color(0xFFB3121F), Color(0xFFF6D899)),
  'royal': _Tone(Color(0xFFFF4766), Color(0xFFB5102E), Color(0xFF8E0A22), Color(0xFFFFD36E)),
  'maharaja': _Tone(Color(0xFFA3172E), Color(0xFF5C0717), Color(0xFF45040F), Color(0xFFFFCF5A)),
  'genda': _Tone(Color(0xFFFFB03A), Color(0xFFF0641A), Color(0xFFD8401A), Color(0xFFFFF1C9)),
  'mor': _Tone(Color(0xFF1A8AA8), Color(0xFF0A3D52), Color(0xFF08303F), Color(0xFFFFD36E)),
};

/* ---------------- art ---------------- */

/// A red envelope with a gold marigold seal. The cover picks the colours; the amount is printed on it.
class RedPacketArt extends StatelessWidget {
  final String cover;
  final String? label;
  final double size;
  const RedPacketArt({super.key, this.cover = 'red', this.label, this.size = 56});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size * 1.24,
        child: CustomPaint(painter: _EnvelopePainter(_tones[cover] ?? _tones['red']!, cover, label)),
      );
}

class _EnvelopePainter extends CustomPainter {
  final _Tone t;
  final String tone;
  final String? label;
  _EnvelopePainter(this.t, this.tone, this.label);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 124);
    final body = RRect.fromRectAndRadius(const Rect.fromLTWH(4, 4, 92, 116), const Radius.circular(12));
    canvas.drawRRect(body.shift(const Offset(0, 4)), Paint()
      ..color = Colors.black.withValues(alpha: .35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    canvas.drawRRect(body, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [t.top, t.bottom]).createShader(body.outerRect));
    if (tone != 'red') {
      final inner = RRect.fromRectAndRadius(const Rect.fromLTWH(9, 9, 82, 106), const Radius.circular(8));
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = t.trim.withValues(alpha: .7);
      if (tone == 'maharaja') {
        for (final m in (Path()..addRRect(inner)).computeMetrics()) {
          for (double d = 0; d < m.length; d += 5) {
            canvas.drawPath(m.extractPath(d, d + 1), p);
          }
        }
      } else {
        canvas.drawRRect(inner, p);
      }
    }
    final flap = Path()
      ..moveTo(4, 16)
      ..quadraticBezierTo(4, 4, 16, 4)
      ..lineTo(84, 4)
      ..quadraticBezierTo(96, 4, 96, 16)
      ..lineTo(96, 40)
      ..quadraticBezierTo(50, 66, 4, 40)
      ..close();
    canvas.drawPath(flap, Paint()..color = t.flap);
    canvas.drawPath(
        Path()
          ..moveTo(4, 40)
          ..quadraticBezierTo(50, 66, 96, 40),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = t.trim.withValues(alpha: .55));
    // Marigold seal
    canvas.save();
    canvas.translate(50, 54);
    final petal = Paint()..color = t.trim;
    for (var i = 0; i < 12; i++) {
      canvas.save();
      canvas.rotate(i * pi / 6);
      canvas.drawOval(Rect.fromCenter(center: const Offset(0, -12), width: 8.4, height: 14), petal);
      canvas.restore();
    }
    canvas.drawCircle(Offset.zero, 11, Paint()..shader = RadialGradient(center: const Alignment(-.2, -.3), radius: .7, colors: [const Color(0xFFFFF3C4), t.trim, const Color(0xFFB9822F)], stops: const [0, .55, 1]).createShader(Rect.fromCircle(center: Offset.zero, radius: 11)));
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xFF9A6A22);
    canvas.drawCircle(Offset.zero, 11, ring..strokeWidth = 1);
    canvas.drawCircle(Offset.zero, 5, ring..strokeWidth = 1.4);
    canvas.restore();
    if (tone == 'maharaja') {
      canvas.drawPath(
          Path()
            ..moveTo(38, 22)
            ..lineTo(42, 13)
            ..lineTo(50, 19)
            ..lineTo(58, 13)
            ..lineTo(62, 22)
            ..close(),
          Paint()..color = t.trim);
    }
    if (label != null) {
      final tp = TextPainter(text: TextSpan(text: label, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: t.trim)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset(50 - tp.width / 2, 104 - tp.height * .8));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _EnvelopePainter o) => o.tone != tone || o.label != label;
}

/* ---------------- state (redpacket-store.tsx, server rooms) ---------------- */

class RpDrop {
  final String id, senderId, cover;
  final String? senderName;
  final int amount, maxGrabs;
  int rainAt, endAt, left, mine, grabs;
  List<(String, String, int)>? top;
  RpDrop({required this.id, required this.senderId, this.senderName, required this.cover, required this.amount, required this.rainAt, required this.endAt, required this.left, required this.mine, required this.grabs, required this.maxGrabs, this.top});
  RpTier get tier => rpTierFor(amount);
}

int _n(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

class RedPacketController extends ChangeNotifier {
  final RoomSession session;
  RedPacketController(this.session);

  RpDrop? drop;
  int now = DateTime.now().millisecondsSinceEpoch;
  VoidCallback? _unsub;
  Timer? _tick;
  bool _disposed = false;
  final _announced = <String>{}, _ranked = <String>{};

  String get _room => Uri.encodeComponent(session.room.id);

  void start() {
    Api.instance.call('/api/v1/voice-rooms/$_room/red-packets/current', auth: true, forbiddenIsAccess: true).then((d) {
      if (d is Map) _fromServer(d['packet']);
    }).catchError((_) {});
    _unsub = Realtime.instance.subscribe('/topic/voice-rooms/${session.room.id}/redpacket', _fromServer);
  }

  void _fromServer(dynamic raw) {
    if (_disposed || raw is! Map || raw['id'] == null || raw['roomId'] == null) return;
    final t = DateTime.now().millisecondsSinceEpoch;
    final serverTime = _n(raw['serverTime']) == 0 ? t : _n(raw['serverTime']);
    final offset = serverTime - t;
    final id = '${raw['id']}';
    final ev = raw['event'];
    final old = drop?.id == id ? drop : null;
    final ended = raw['settled'] == true || ev == 'ENDED';
    final top = raw['top'] is List
        ? [
            for (final x in raw['top'] as List)
              if (x is Map && _n(x['coins']) > 0) ('${x['userId'] ?? ''}', '${x['name'] ?? 'Someone'}', _n(x['coins'])),
          ]
        : old?.top;
    drop = RpDrop(
      id: id,
      senderId: '${raw['senderId'] ?? ''}',
      senderName: raw['senderName'] is String ? raw['senderName'] as String : old?.senderName,
      cover: _tones.containsKey(raw['cover']) ? raw['cover'] as String : 'red',
      amount: _n(raw['amount']),
      rainAt: _n(raw['rainAt']) - offset,
      endAt: ended ? min(old?.endAt ?? t, t) : _n(raw['endAt']) - offset,
      left: ev == 'ENDED' ? 0 : _n(raw['left']),
      mine: raw['mine'] != null ? _n(raw['mine']) : old?.mine ?? 0,
      grabs: raw['myGrabs'] != null ? _n(raw['myGrabs']) : old?.grabs ?? 0,
      maxGrabs: _n(raw['maxGrabs']) == 0 ? 40 : _n(raw['maxGrabs']),
      top: top,
    );
    _chat(drop!);
    _ticking();
    _notify();
  }

  bool get mineToSend => drop != null && drop!.senderId == session.myId;
  String senderName(RpDrop d) => d.senderId == session.myId ? 'You' : (d.senderName ?? session.nameOf(d.senderId));

  void _chat(RpDrop d) {
    if (_announced.add(d.id) && now < d.endAt) {
      final wait = ((d.rainAt - DateTime.now().millisecondsSinceEpoch) / 1000).round();
      if (wait > 0) {
        session.addSystem('rp:${d.id}', '🧧 ${senderName(d)} dropped a ${d.tier.label} ${d.tier.name}! It rains in ${wait >= 60 ? '${(wait / 60).round()} min' : '$wait sec'}, tap fast to loot.');
      }
    }
    final top = d.top;
    if (top != null && top.isNotEmpty && _ranked.add(d.id)) {
      final who = d.senderId == session.myId ? 'Your' : "${d.senderName ?? session.nameOf(d.senderId)}'s";
      final rows = [
        for (final (i, r) in top.take(5).indexed) '${i + 1}. ${r.$1 == session.myId ? 'You' : r.$2} ${fmtIn(r.$3)}',
      ];
      session.addSystem('rpt:${d.id}', '🧧 $who ${fmtIn(d.amount)}-coin red packet · top looters\n${rows.join('\n')}');
    }
  }

  void _ticking() {
    _tick ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      now = DateTime.now().millisecondsSinceEpoch;
      final d = drop;
      if (d == null || now > d.endAt + 6000) {
        _tick?.cancel();
        _tick = null;
      }
      _notify();
    });
  }

  /// Tap a falling envelope: the server gives a share of what's left. Returns the coins got (0 = none).
  Future<int> grab() async {
    final d = drop;
    final t = DateTime.now().millisecondsSinceEpoch;
    if (d == null || d.left <= 0 || t < d.rainAt || t > d.endAt || d.grabs >= d.maxGrabs) return 0;
    try {
      final r = await Api.instance.call('/api/v1/red-packets/${Uri.encodeComponent(d.id)}/grab', method: 'POST', auth: true, forbiddenIsAccess: true);
      if (r is Map && drop?.id == d.id) {
        d.mine = _n(r['mine']);
        d.grabs = _n(r['myGrabs']);
        d.left = min(d.left, _n(r['left']));
        _notify();
      }
      return r is Map ? _n(r['got']) : 0;
    } catch (_) {
      return 0;
    }
  }

  /// Drop a red packet from your Bag. Returns an error message, or null when it went out.
  Future<String?> send(int amount, String cover, int delaySeconds) async {
    try {
      final r = await Api.instance.call('/api/v1/voice-rooms/$_room/red-packets', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'amount': amount, 'cover': cover, 'delaySeconds': delaySeconds});
      _fromServer(r);
      return null;
    } catch (e) {
      return e is ApiError && e.message.isNotEmpty ? e.message : "The red packet wasn't sent. Try again.";
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _unsub?.call();
    _tick?.cancel();
    super.dispose();
  }
}

/* ---------------- room layer ---------------- */

/// The floating red packet button in a room, plus the countdown, rain and result for this room.
class RoomRedPacket extends StatefulWidget {
  final RedPacketController c;
  const RoomRedPacket({super.key, required this.c});
  @override
  State<RoomRedPacket> createState() => _RoomRedPacketState();
}

class _RoomRedPacketState extends State<RoomRedPacket> with SingleTickerProviderStateMixin {
  late final _wiggle = AnimationController(vsync: this, duration: const Duration(milliseconds: 4600))..repeat();

  @override
  void dispose() {
    _wiggle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ListenableBuilder(
      listenable: widget.c,
      builder: (context, _) {
        final d = widget.c.drop;
        return Stack(children: [
          if (d != null && widget.c.now < d.endAt + 6000) Positioned.fill(child: _RainLayer(key: ValueKey(d.id), c: widget.c, d: d)),
          Positioned(
            right: 12,
            bottom: bottom + 76,
            child: GestureDetector(
              onTap: () => openSendRedPacket(context, widget.c),
              child: AnimatedBuilder(
                animation: _wiggle,
                builder: (_, child) {
                  // A shake of 0.6 s, then 4 s still (rotate 0, -6, 6, 0)
                  final v = _wiggle.value * 4.6;
                  final a = v > .6 ? 0.0 : (v < .2 ? -6 * v / .2 : v < .4 ? -6 + 12 * (v - .2) / .2 : 6 - 6 * (v - .4) / .2);
                  return Transform.rotate(angle: a * pi / 180, child: child);
                },
                child: const RedPacketArt(size: 34),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

class _Falling {
  final int key, born;
  final double x, dur, size, rot;
  String? st; // pending, got, miss
  int n = 0;
  _Falling(this.key, this.born, this.x, this.dur, this.size, this.rot);
}

class _RainLayer extends StatefulWidget {
  final RedPacketController c;
  final RpDrop d;
  const _RainLayer({super.key, required this.c, required this.d});
  @override
  State<_RainLayer> createState() => _RainLayerState();
}

class _RainLayerState extends State<_RainLayer> with TickerProviderStateMixin {
  final _rnd = Random();
  final _falling = <_Falling>[];
  int _seq = 0, _inFlight = 0, _lastSpawn = 0;
  bool _closed = false;
  late final Ticker _ticker = createTicker(_frame);
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat();
  late final _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));

  RpDrop get d => widget.d;

  void _frame(Duration _) {
    final t = DateTime.now().millisecondsSinceEpoch;
    final raining = t >= d.rainAt && t < d.endAt;
    if (raining && t - _lastSpawn >= 340) {
      _lastSpawn = t;
      _falling.add(_Falling(++_seq, t, 3 + _rnd.nextDouble() * 78, 4400 + _rnd.nextDouble() * 1200, 44 + _rnd.nextDouble() * 12, -16 + _rnd.nextDouble() * 32));
      if (_falling.length > 31) _falling.removeAt(0);
    }
    _falling.removeWhere((f) => t - f.born > f.dur);
    if (!raining && _falling.isEmpty && t >= d.endAt) _ticker.stop();
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shake.dispose();
    _pop.dispose();
    super.dispose();
  }

  void _tap(_Falling f) {
    if (f.st != null) return;
    HapticFeedback.lightImpact();
    if (d.left <= 0 || d.grabs + _inFlight >= d.maxGrabs) {
      setState(() => f.st = 'miss');
      return;
    }
    setState(() => f.st = 'pending');
    _inFlight++;
    widget.c.grab().then((got) {
      f.st = got > 0 ? 'got' : 'miss';
      f.n = got;
    }).catchError((_) {
      f.st = 'miss';
    }).whenComplete(() {
      _inFlight = max(0, _inFlight - 1);
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.c.now;
    final top = MediaQuery.paddingOf(context).top;
    final p = d.tier;
    final counting = now < d.rainAt;
    final raining = now >= d.rainAt && now < d.endAt;
    final over = !counting && !raining;
    if (over && _closed) return const SizedBox.shrink();
    if (over && !_pop.isAnimating && _pop.value == 0) _pop.forward();
    final mine = widget.c.mineToSend;
    final sender = mine ? 'Your' : "${widget.c.senderName(d)}'s";
    final secs = max(1, ((d.rainAt - now) / 1000).ceil());
    final clock = secs >= 60 ? '${secs ~/ 60}:${'${secs % 60}'.padLeft(2, '0')}' : '$secs';
    final potEmpty = d.left <= 0;
    final outOfGrabs = d.grabs >= d.maxGrabs;

    return LayoutBuilder(builder: (context, box) {
      final h = box.maxHeight;
      final t = DateTime.now().millisecondsSinceEpoch;
      return Stack(clipBehavior: Clip.hardEdge, children: [
        // A long wait shows as a small timer; the last 10 seconds take the stage
        if (counting && secs > 10)
          Positioned(
            right: 12,
            top: top + 108,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  RedPacketArt(cover: d.cover, size: 20),
                  const SizedBox(width: 6),
                  Text.rich(TextSpan(text: '${p.label} · rain in ', children: [TextSpan(text: clock, style: body(12, weight: FontWeight.w700, color: P.gold))]), style: body(12, weight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
        if (counting && secs <= 10)
          Positioned(
            left: 0,
            right: 0,
            top: h * .34,
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 300),
                builder: (_, v, child) => Opacity(opacity: v, child: Transform.scale(scale: .8 + .2 * v, child: child)),
                child: Column(children: [
                  AnimatedBuilder(
                    animation: _shake,
                    builder: (_, child) {
                      final v = _shake.value / .7;
                      final a = v >= 1 ? 0.0 : sin(v * 2 * pi * 2) * 8;
                      return Transform.rotate(angle: a * pi / 180, child: child);
                    },
                    child: RedPacketArt(cover: d.cover, label: p.label, size: 86),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(99)),
                    child: Text('$sender ${p.label} ${p.name}', style: body(12.5, weight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 6),
                  Text('Rain in $secs', style: display(30, color: P.gold).copyWith(shadows: const [Shadow(color: Colors.black87, blurRadius: 6, offset: Offset(0, 2))])),
                ]),
              ),
            ),
          ),
        if (raining) ...[
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment.topCenter, radius: 1.1, colors: [Color(0x40FF5A28), Color(0x00FF5A28)], stops: [0, .65]))),
            ),
          ),
          for (final f in _falling)
            Positioned(
              left: box.maxWidth * f.x / 100,
              top: -90 + (h + 130) * ((t - f.born) / f.dur).clamp(0.0, 1.0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: f.st == null ? (_) => _tap(f) : null,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: f.st == null
                      ? Transform.rotate(angle: (f.rot - 2 * f.rot * ((t - f.born) / f.dur)) * pi / 180, child: RedPacketArt(cover: d.cover, size: f.size))
                      : SizedBox(
                          width: f.size + 16,
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Opacity(opacity: .55, child: RedPacketArt(cover: d.cover, size: f.size * .8)),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .65), borderRadius: BorderRadius.circular(99)),
                              child: f.st == 'got'
                                  ? Row(mainAxisSize: MainAxisSize.min, children: [const CoinIcon(size: 14), const SizedBox(width: 4), Text('+${fmtIn(f.n)}', style: display(13, color: P.gold))])
                                  : f.st == 'pending'
                                      ? Text('…', style: display(13, color: P.gold))
                                      : Text(potEmpty ? 'All grabbed' : outOfGrabs ? 'No taps left' : 'Missed', maxLines: 1, softWrap: false, style: body(11.5, weight: FontWeight.w700)),
                            ),
                          ]),
                        ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            top: top + 108,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(99)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '${mine ? 'Your red packet! ' : ''}${potEmpty ? 'All grabbed! ' : outOfGrabs ? "You've grabbed your share! " : 'Tap the red packets! '}You: '),
                        TextSpan(text: fmtIn(d.mine), style: TextStyle(color: P.gold)),
                        TextSpan(text: ' · ${max(0, d.maxGrabs - d.grabs)} taps left · ${max(0, ((d.endAt - now) / 1000).ceil())}s'),
                      ]),
                      textAlign: TextAlign.center,
                      style: body(12.5, weight: FontWeight.w700),
                    ),
                    Text('Coins land in your wallet when the rain ends', style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
                  ]),
                ),
              ),
            ),
          ),
        ],
        if (over)
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => _closed = true),
              child: Container(
                color: Colors.black.withValues(alpha: .55),
                padding: const EdgeInsets.symmetric(horizontal: 32),
                alignment: Alignment.center,
                child: ScaleTransition(
                  scale: CurvedAnimation(parent: _pop, curve: Curves.elasticOut).drive(Tween(begin: .7, end: 1)),
                  child: _Result(d: d, sender: sender, mine: mine, onOk: () => setState(() => _closed = true)),
                ),
              ),
            ),
          ),
      ]);
    });
  }
}

class _Result extends StatelessWidget {
  final RpDrop d;
  final String sender;
  final bool mine;
  final VoidCallback onOk;
  const _Result({required this.d, required this.sender, required this.mine, required this.onOk});

  @override
  Widget build(BuildContext context) {
    final p = d.tier;
    return Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE8352F), Color(0xFF9E0F1D)]),
        border: Border.all(color: P.goldLight.withValues(alpha: .7), width: 2),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        RedPacketArt(cover: d.cover, size: 58),
        const SizedBox(height: 8),
        Text('$sender ${p.label} ${p.name}', textAlign: TextAlign.center, style: body(12.5, weight: FontWeight.w600, color: const Color(0xFFFFE2B8))),
        if (mine && d.mine == 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(d.left > 0 ? 'The room looted ${fmtIn(d.amount - d.left)} coins 🎉' : 'The room looted it all 🎉', textAlign: TextAlign.center, style: display(20, color: Colors.white)),
          )
        else if (d.mine > 0) ...[
          const SizedBox(height: 4),
          Text('You looted', style: body(12, color: Colors.white.withValues(alpha: .8))),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [const CoinIcon(size: 28), const SizedBox(width: 6), Text(fmtIn(d.mine), style: display(32, color: const Color(0xFFFFD36E)))]),
          Text('from ${d.grabs} ${d.grabs == 1 ? 'packet' : 'packets'} · added to your wallet', textAlign: TextAlign.center, style: body(11.5, color: Colors.white.withValues(alpha: .75))),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Too slow this time! Tap faster next rain.', textAlign: TextAlign.center, style: display(19, color: Colors.white)),
          ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 40,
          child: TextButton(
            onPressed: onOk,
            style: TextButton.styleFrom(backgroundColor: const Color(0xFFFFD36E), foregroundColor: const Color(0xFF7A1010), shape: const StadiumBorder()),
            child: Text('OK', style: body(13.5, weight: FontWeight.w800, color: const Color(0xFF7A1010))),
          ),
        ),
      ]),
    );
  }
}

/* ---------------- send sheet ---------------- */

Future<void> openSendRedPacket(BuildContext context, RedPacketController c) =>
    openSheet<void>(context, title: '🧧 Send a red packet', tall: true, builder: (_) => _SendSheet(c: c));

const _orange = Color(0xFFFF7A1A);
const _orangeText = Color(0xFFFF9A4A);
const _teal = Color(0xFF7FE8DC);
const _sendGradient = LinearGradient(colors: [Color(0xFFFF7A1A), Color(0xFFE2242F)]);

class _SendSheet extends StatefulWidget {
  final RedPacketController c;
  const _SendSheet({required this.c});
  @override
  State<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends State<_SendSheet> {
  RpTier _packet = rpTiers.first;
  String _cover = 'red';
  int _delay = rpTimers.first.$1;
  bool _sending = false;

  /// coinValue → how many of that red packet are in your Bag (null while loading).
  Map<int, int>? _have;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final products = await getWalletRedPackets();
      final inv = await getMyRedPacketInventory();
      final out = <int, int>{};
      for (final x in products) {
        out[x.coinValue] = (out[x.coinValue] ?? 0) + (inv[x.id] ?? 0);
      }
      if (mounted) setState(() => _have = out);
    } catch (_) {
      if (mounted) setState(() => _have = {});
    }
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(t.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5)),
      );

  BoxDecoration _chip(bool on, {double r = 16}) => BoxDecoration(
        color: on ? _orange.withValues(alpha: .15) : P.surface,
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: on ? _orange : P.line),
      );

  Future<void> _send() async {
    final have = _have?[_packet.amount] ?? 0;
    if (have == 0) {
      Navigator.of(context).pop();
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ShopScreen()));
      return;
    }
    setState(() => _sending = true);
    final err = await widget.c.send(_packet.amount, _cover, _delay);
    if (!mounted) return;
    setState(() => _sending = false);
    if (err != null) {
      showToast(context, err);
      return;
    }
    SessionScope.read(context).refreshCoins();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final have = _have?[_packet.amount] ?? 0;
    final loading = _have == null;
    final coins = SessionScope.of(context).coins;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.only(top: 4), child: _label('Select amount')),
        Row(children: [
          for (final (i, x) in rpTiers.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _packet = x),
                child: Stack(clipBehavior: Clip.none, children: [
                  Container(
                    height: 48,
                    alignment: Alignment.center,
                    decoration: _chip(x == _packet),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const CoinIcon(size: 14),
                      const SizedBox(width: 4),
                      Text(fmtIn(x.amount), style: body(14, weight: FontWeight.w800, color: x == _packet ? _orangeText : P.cream.withValues(alpha: .7))),
                    ]),
                  ),
                  if ((_have?[x.amount] ?? 0) > 0)
                    Positioned(
                      right: -4,
                      top: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(color: const Color(0xFF19C3B2), borderRadius: BorderRadius.circular(99)),
                        child: Text('×${_have![x.amount]}', style: body(9.5, weight: FontWeight.w800, color: P.ink)),
                      ),
                    ),
                ]),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: _chip(false),
          child: Row(children: [
            Text('Bag', style: body(14, weight: FontWeight.w700)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                loading ? 'Checking your Bag…' : have > 0 ? 'Using 1 of your $have' : 'Not in your Bag. Buy it in the Shop first.',
                textAlign: TextAlign.right,
                style: body(12, weight: FontWeight.w600, color: loading ? P.muted : have > 0 ? _teal : P.coral),
              ),
            ),
          ]),
        ),
        _label('Cover'),
        SizedBox(
          height: 84,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final (id, name) in rpCovers)
              GestureDetector(
                onTap: () => setState(() => _cover = id),
                child: Container(
                  width: 74,
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: _chip(id == _cover),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    RedPacketArt(cover: id, label: _packet.label, size: 34),
                    const SizedBox(height: 4),
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, weight: FontWeight.w700, color: id == _cover ? _orangeText : P.cream.withValues(alpha: .7))),
                  ]),
                ),
              ),
          ]),
        ),
        _label('Rain starts in'),
        Row(children: [
          for (final (i, (s, label)) in rpTimers.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _delay = s),
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: _chip(s == _delay, r: 99),
                  child: Text(label, style: body(12.5, weight: FontWeight.w700, color: s == _delay ? _orangeText : P.cream.withValues(alpha: .7))),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        Text('Everyone in Panchayat gets a banner and can join before the rain. Everyone in the room can loot it, on a seat or not, you too.', style: body(11.5, color: P.muted)),
        const SizedBox(height: 16),
        Divider(color: P.line, height: 1),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('Balance ', style: body(12, color: P.muted)),
          const CoinIcon(size: 12),
          Text(' ${coins == null ? '…' : fmtIn(coins)}', style: body(12, color: P.muted)),
          const Spacer(),
          Text(have > 0 ? '×$have in Bag' : '0 in Bag', style: display(22, color: _teal)),
        ]),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _sending || loading ? null : _send,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: _sending || loading ? null : _sendGradient,
              color: _sending || loading ? P.cream.withValues(alpha: .1) : null,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              _sending ? 'Sending…' : have == 0 && !loading ? 'Buy this red packet in the Shop' : 'Send red packet',
              style: body(15, weight: FontWeight.w800, color: _sending || loading ? P.muted : Colors.white),
            ),
          ),
        ),
      ]),
    );
  }
}
