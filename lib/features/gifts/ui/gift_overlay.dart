/// The gift animation above the voice room (components/gifts/GiftOverlay.tsx).
///
/// - SVGA gifts play once across the whole screen, with their sound.
/// - MP4 gifts play as a video (floating, fading in and out at the top and bottom).
/// - Gifts of 10,000 coins or more without their own animation are "legendary": rotating gold rays,
///   falling gold dust and the gift's name.
/// - Every other gift pops up and floats, with sparkles and a banner of who sent what.
/// - When a gift earned the receiver coins or charm, a gold coin burst shows it.
///
/// Gifts that arrive while one is playing wait their turn (a few at most, the oldest are dropped).
library;

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:video_player/video_player.dart';

import 'package:panchayat/core/storage/snapshot.dart';
import 'package:panchayat/shared/widgets/svga_store.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

class _Fx {
  final GiftEvent e;
  final String from, to;
  final int id;
  _Fx(this.e, this.from, this.to, this.id);
  int get charm => (e.charm ?? 0) > 0 ? e.charm! : e.coins ~/ 5;
}

class GiftOverlay extends StatefulWidget {
  final RoomSession session;
  const GiftOverlay({super.key, required this.session});
  @override
  State<GiftOverlay> createState() => _GiftOverlayState();
}

class _GiftOverlayState extends State<GiftOverlay> {
  StreamSubscription<GiftEvent>? _sub;
  final List<_Fx> _queue = [];
  _Fx? _now;
  _Fx? _burst;
  Timer? _safety;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _sub = widget.session.giftFx.stream.listen(_add);
    _warmup();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _safety?.cancel();
    super.dispose();
  }

  void _add(GiftEvent e) {
    final s = widget.session;
    final fx = _Fx(e, s.nameOf(e.fromUserId), s.nameOf(e.toUserId), _seq++);
    if (_now == null) {
      _play(fx);
    } else {
      _queue.add(fx);
      while (_queue.length > 5) {
        _queue.removeAt(0);
      }
    }
  }

  void _play(_Fx fx) {
    final g = giftById(fx.e.giftId);
    final kind = _kind(g);
    _safety?.cancel();
    // Video and SVGA gifts close when they end; this is only a safety net
    _safety = Timer(Duration(milliseconds: kind == 'SVGA' ? 120000 : kind == 'MP4' ? 16000 : kind == 'LEGENDARY' ? 3800 : 2400), _finish);
    setState(() {
      _now = fx;
      _burst = null;
    });
  }

  void _finish() {
    if (!mounted) return;
    final done = _now;
    _safety?.cancel();
    setState(() => _now = null);
    if (_queue.isNotEmpty) {
      _play(_queue.removeAt(0));
    } else if (done != null && (done.e.earned > 0 || done.charm > 0)) {
      setState(() => _burst = done);
    }
  }

  /// Download the 4 biggest SVGA gifts while the room loads, so they open fast when sent.
  Future<void> _warmup() async {
    await Future<void>.delayed(const Duration(seconds: 4));
    try {
      final list = (await getGiftCatalog()).where((g) => g.animationUrl != null && _kind(g) == 'SVGA').toList()..sort((a, b) => b.price.compareTo(a.price));
      for (final g in list.take(4)) {
        if (!mounted) return;
        try {
          // Downloaded only (kept on the phone): unpacked when sent, not held in memory now
          await SvgaStore.instance.prefetch(g.animationUrl!);
        } catch (_) {}
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final fx = _now;
    final g = fx == null ? null : giftById(fx.e.giftId);
    final kind = _kind(g);
    Widget? child;
    if (fx != null) {
      child = switch (kind) {
        'SVGA' => _SvgaGift(key: ValueKey(fx.id), fx: fx, gift: g!, onDone: _finish),
        'MP4' => _VideoGift(key: ValueKey(fx.id), fx: fx, gift: g!, onDone: _finish),
        'LEGENDARY' => _Legendary(key: ValueKey(fx.id), fx: fx, gift: g),
        _ => _Ordinary(key: ValueKey(fx.id), fx: fx, gift: g),
      };
    } else if (_burst case final b?) {
      child = _CoinBurst(key: ValueKey('burst${b.id}'), fx: b, onDone: () => setState(() => _burst = null));
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: child ?? const SizedBox.shrink(key: ValueKey('none')),
    );
  }
}

String _kind(Gift? g) {
  if (g == null) return 'ORDINARY';
  final u = g.animationUrl;
  if (u != null && u.isNotEmpty) {
    final k = mediaKindOf(u, g.animationFormat);
    if (k == 'SVGA' || k == 'MP4') return k;
  }
  return g.price >= 10000 ? 'LEGENDARY' : 'ORDINARY';
}

/// What kind of animation file a link is (same rules as MediaArt).
String mediaKindOf(String url, String? given) {
  final t = (given ?? '').trim().toUpperCase();
  if (t == 'SVGA' || t == 'MP4') return t;
  final path = url.split(RegExp(r'[?#]')).first.toLowerCase();
  if (path.endsWith('.svga') || path.contains('/raw/upload/')) return 'SVGA';
  if (path.endsWith('.mp4') || path.endsWith('.mov') || path.endsWith('.m4v') || path.endsWith('.webm')) return 'MP4';
  return 'IMAGE';
}

Widget _giftPic(Gift? g, double size) => g?.imageUrl != null
    ? netImage(cacheWidth: 360, g!.imageUrl!, width: size, height: size, fit: BoxFit.contain, errorBuilder: (_, _, _) => Icon(Icons.card_giftcard, size: size * .7, color: P.gold))
    : Icon(Icons.card_giftcard, size: size * .7, color: P.gold);

/* ---------------- the banner: who sent what ---------------- */

class _Banner extends StatelessWidget {
  final _Fx fx;
  final Gift? gift;
  final bool legendary;
  const _Banner({required this.fx, required this.gift, this.legendary = false});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 64;
    return Positioned(
      left: 12,
      right: 12,
      top: top,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: -1.1, end: 0),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutBack,
        builder: (context, v, child) => FractionalTranslation(translation: Offset(v, 0), child: child),
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: legendary
                ? const LinearGradient(colors: [Color(0xFF5A1A28), Color(0xFF3A1622), Color(0xFF1A0B11)])
                : LinearGradient(colors: [P.coral.withValues(alpha: .95), P.pink.withValues(alpha: .8)]),
            border: legendary ? Border.all(color: P.gold.withValues(alpha: .6)) : null,
            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 16, offset: Offset(0, 6))],
          ),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: (legendary ? P.gold : Colors.white).withValues(alpha: .2)),
              child: _giftPic(gift, 28),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text.rich(
                  TextSpan(children: [
                    if (legendary) TextSpan(text: 'LEGENDARY  ', style: body(10, weight: FontWeight.w800, color: P.gold, letterSpacing: 1.8)),
                    TextSpan(text: fx.from, style: body(12.5, weight: FontWeight.w700, color: Colors.white)),
                    TextSpan(text: ' sent ', style: body(12.5, color: Colors.white)),
                    TextSpan(text: fx.to, style: body(12.5, weight: FontWeight.w700, color: Colors.white)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text('${gift?.name ?? 'a gift'}${fx.e.count > 1 ? ' ×${fx.e.count}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w700, color: legendary ? P.goldLight : Colors.white.withValues(alpha: .9))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/* ---------------- ordinary gifts: pop, float and sparkle ---------------- */

class _Ordinary extends StatefulWidget {
  final _Fx fx;
  final Gift? gift;
  const _Ordinary({super.key, required this.fx, required this.gift});
  @override
  State<_Ordinary> createState() => _OrdinaryState();
}

class _OrdinaryState extends State<_Ordinary> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2300))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Stack(children: [
          _Banner(fx: widget.fx, gift: widget.gift),
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final t = (_c.value * 2300 / 1100).clamp(0.0, 1.0);
                // scale 0.2 → 1.2 → 1, rise 40 → 0 → -20
                final scale = t < .5 ? .2 + (1.2 - .2) * Curves.easeOut.transform(t / .5) : 1.2 - .2 * Curves.easeOut.transform((t - .5) / .5);
                final dy = t < .5 ? 40 * (1 - t / .5) : -20 * ((t - .5) / .5);
                final fade = _c.value > .85 ? (1 - (_c.value - .85) / .15) : 1.0;
                final spark = ((_c.value * 2300 - 250) / 1000).clamp(0.0, 1.0);
                return Opacity(
                  opacity: fade.clamp(0.0, 1.0),
                  child: Stack(alignment: Alignment.center, children: [
                    Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(
                        scale: scale,
                        child: SizedBox(
                          width: 144,
                          height: 144,
                          child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                            Container(
                              decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: P.pink.withValues(alpha: .35), blurRadius: 50, spreadRadius: 6)]),
                            ),
                            _giftPic(widget.gift, 144),
                            if (spark > 0 && spark < 1)
                              for (var i = 0; i < 10; i++)
                                Transform.translate(
                                  offset: Offset(cos(i / 10 * pi * 2) * 110 * Curves.easeOut.transform(spark), sin(i / 10 * pi * 2) * 110 * Curves.easeOut.transform(spark)),
                                  child: Opacity(
                                    opacity: 1 - spark,
                                    child: Container(width: 8 * (1 - spark * .6), height: 8 * (1 - spark * .6), decoration: BoxDecoration(shape: BoxShape.circle, color: i.isOdd ? P.gold : P.pink)),
                                  ),
                                ),
                          ]),
                        ),
                      ),
                    ),
                    if (widget.fx.e.count > 1)
                      Align(
                        alignment: const Alignment(0, .26),
                        child: Opacity(
                          opacity: ((_c.value * 2300 - 400) / 300).clamp(0.0, 1.0),
                          child: Transform.scale(
                            scale: 2 - ((_c.value * 2300 - 400) / 300).clamp(0.0, 1.0),
                            child: Text('×${widget.fx.e.count}', style: display(36, color: P.gold).copyWith(fontStyle: FontStyle.italic, shadows: const [Shadow(color: Colors.black54, blurRadius: 6)])),
                          ),
                        ),
                      ),
                  ]),
                );
              },
            ),
          ),
        ]),
      );
}

/* ---------------- legendary gifts: gold rays and dust ---------------- */

class _Legendary extends StatefulWidget {
  final _Fx fx;
  final Gift? gift;
  const _Legendary({super.key, required this.fx, required this.gift});
  @override
  State<_Legendary> createState() => _LegendaryState();
}

class _LegendaryState extends State<_Legendary> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3800))..forward();
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat();

  @override
  void dispose() {
    _c.dispose();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge([_c, _spin]),
        builder: (context, _) {
          final ms = _c.value * 3800;
          final pop = (ms / 1200).clamp(0.0, 1.0);
          final scale = pop < .5 ? .2 + 1.05 * Curves.easeOut.transform(pop / .5) : 1.25 - .25 * Curves.easeOut.transform((pop - .5) / .5);
          final rot = pop < .5 ? -12 + 18 * (pop / .5) : 6 - 6 * ((pop - .5) / .5);
          final name = ((ms - 600) / 600).clamp(0.0, 1.0);
          final line = ((ms - 900) / 400).clamp(0.0, 1.0);
          return Opacity(
            opacity: (ms / 350).clamp(0.0, 1.0) * (ms > 3450 ? (1 - (ms - 3450) / 350).clamp(0.0, 1.0) : 1),
            child: Stack(children: [
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(center: Alignment(0, -.1), radius: .9, colors: [Color(0xD95A1A28), Color(0xEB0A0608)], stops: [0, .7]),
                  ),
                ),
              ),
              Positioned(
                left: size.width / 2 - 380,
                top: size.height * .45 - 380,
                width: 760,
                height: 760,
                child: Opacity(opacity: .6, child: Transform.rotate(angle: _spin.value * pi * 2, child: CustomPaint(painter: _Rays()))),
              ),
              _Banner(fx: widget.fx, gift: widget.gift, legendary: true),
              Positioned(
                left: 0,
                right: 0,
                top: size.height * .45 - 140,
                child: Column(children: [
                  Transform.rotate(
                    angle: rot * pi / 180,
                    child: Transform.scale(
                      scale: scale,
                      child: SizedBox(
                        width: 208,
                        height: 208,
                        child: Stack(alignment: Alignment.center, children: [
                          Container(margin: const EdgeInsets.all(16), decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0x1F000000), blurRadius: 60, spreadRadius: 10)])),
                          _giftPic(widget.gift, 208),
                        ]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Opacity(
                    opacity: name,
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - name)),
                      child: ShaderMask(
                        shaderCallback: (r) => P.foil.createShader(r),
                        child: Text(widget.gift?.name ?? 'Gift', style: display(28, color: Colors.white, letterSpacing: 8 * (1 - name))),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Opacity(
                    opacity: line,
                    child: Text('${widget.fx.from} → ${widget.fx.to}${widget.fx.e.count > 1 ? ' ×${widget.fx.e.count}' : ''}', style: body(13, color: P.cream.withValues(alpha: .8))),
                  ),
                ]),
              ),
              // Gold dust falling
              for (var i = 0; i < 26; i++)
                () {
                  final dur = 2600 + (i % 5) * 300.0, delay = (i % 7) * 180.0;
                  final t = ((ms - delay) / dur).clamp(0.0, 1.0);
                  if (t <= 0 || t >= 1) return const SizedBox.shrink();
                  final y = -20 + (size.height + 20) * Curves.easeIn.transform(t);
                  final o = t < .2 ? t / .2 : (t > .8 ? (1 - t) / .2 : 1.0);
                  return Positioned(
                    left: size.width * ((i * 37) % 100) / 100,
                    top: y,
                    child: Opacity(
                      opacity: o,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: i % 3 != 0 ? P.gold : P.cream, boxShadow: [BoxShadow(color: const Color(0x1F000000), blurRadius: 8)]),
                      ),
                    ),
                  );
                }(),
            ]),
          );
        },
      ),
    );
  }
}

/// Thin gold rays around a centre, fading out towards the edge (repeating-conic-gradient with a radial mask).
class _Rays extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final paint = Paint()
      ..shader = RadialGradient(colors: [P.gold.withValues(alpha: .45), P.gold.withValues(alpha: .35), P.gold.withValues(alpha: 0)], stops: const [0, .2, .6]).createShader(Rect.fromCircle(center: c, radius: r));
    for (var a = 0.0; a < 360; a += 18) {
      final a0 = a * pi / 180, a1 = (a + 6) * pi / 180;
      canvas.drawPath(
        Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx + cos(a0) * r, c.dy + sin(a0) * r)
          ..lineTo(c.dx + cos(a1) * r, c.dy + sin(a1) * r)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Rays old) => false;
}

/* ---------------- "COMBO ×n" and Skip ---------------- */

class _Skip extends StatelessWidget {
  final VoidCallback onTap;
  const _Skip({required this.onTap});
  @override
  Widget build(BuildContext context) => Positioned(
        right: 12,
        top: MediaQuery.paddingOf(context).top + 16,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(99)),
            child: Text('Skip', style: body(12, weight: FontWeight.w700, color: Colors.white)),
          ),
        ),
      );
}

/// The gift's picture for a moment, when its animation can't play.
class _Still extends StatelessWidget {
  final Gift gift;
  const _Still({required this.gift});
  @override
  Widget build(BuildContext context) => Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 500),
          builder: (context, v, child) => Opacity(opacity: v, child: Transform.scale(scale: .7 + .3 * v, child: child)),
          child: SizedBox(width: min(340, MediaQuery.sizeOf(context).width * .72), child: _giftPic(gift, 300)),
        ),
      );
}

/* ---------------- SVGA gifts: the whole screen, once, with sound ---------------- */

class _SvgaGift extends StatefulWidget {
  final _Fx fx;
  final Gift gift;
  final VoidCallback onDone;
  const _SvgaGift({super.key, required this.fx, required this.gift, required this.onDone});
  @override
  State<_SvgaGift> createState() => _SvgaGiftState();
}

class _SvgaGiftState extends State<_SvgaGift> with SingleTickerProviderStateMixin {
  late final SVGAAnimationController _c = SVGAAnimationController(vsync: this);
  String _state = 'loading';
  AudioPlayer? _sound;
  Timer? _t;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // Too slow to download: show the picture instead
    _t = Timer(const Duration(seconds: 45), () {
      if (_state == 'loading') _fail();
    });
    _load();
  }

  void _done1() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  void _fail() {
    if (!mounted) return;
    setState(() => _state = 'failed');
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 2500), _done1);
  }

  Future<void> _load() async {
    try {
      final url = widget.gift.animationUrl!, px = _screenPx(context);
      final MovieEntity item;
      try {
        item = await SvgaStore.instance.acquire(url, shownPx: px, urgent: true);
      } catch (_) {
        SvgaStore.instance.release(url, shownPx: px);
        rethrow;
      }
      if (!mounted) return SvgaStore.instance.release(url, shownPx: px);
      _held = (url: url, px: px);
      _t?.cancel();
      _t = Timer(const Duration(seconds: 20), _done1);
      _c.videoItem = item;
      setState(() => _state = 'playing');
      if (widget.gift.soundUrl case final s?) {
        // Silent while the room's speaker is off
        // Mixed with the room's call, never taking the phone's audio focus: a gift sound that took it left the room
        // silent after the gift (owner, 2026-12-09)
        final a = _sound = AudioPlayer();
        unawaited(() async {
          try {
            await a.setAudioContext(giftSoundContext);
            await a.play(UrlSource(s), volume: RoomSession.silent.value ? 0 : 1);
          } catch (_) {}
        }());
        RoomSession.silent.addListener(_hush);
      }
      await _c.forward(from: 0);
      _done1();
    } catch (_) {
      _fail();
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    RoomSession.silent.removeListener(_hush);
    _sound?.stop();
    _sound?.dispose();
    _c.dispose();
    if (_held case final h?) SvgaStore.instance.release(h.url, shownPx: h.px);
    super.dispose();
  }

  ({String url, double px})? _held;

  void _hush() => _sound?.setVolume(RoomSession.silent.value ? 0 : 1).catchError((_) {});

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: .7))),
        if (_state == 'failed')
          _Still(gift: widget.gift)
        else ...[
          // While it unpacks, the gift's own picture pops up (no spinner), then the animation takes over
          if (_state == 'loading') _Still(gift: widget.gift) else Positioned.fill(child: SVGAImage(_c, fit: BoxFit.cover)),
        ],
        _Skip(onTap: _done1),
      ]);
}

/* ---------------- video gifts ---------------- */

class _VideoGift extends StatefulWidget {
  final _Fx fx;
  final Gift gift;
  final VoidCallback onDone;
  const _VideoGift({super.key, required this.fx, required this.gift, required this.onDone});
  @override
  State<_VideoGift> createState() => _VideoGiftState();
}

class _VideoGiftState extends State<_VideoGift> {
  VideoPlayerController? _ctl;
  VideoPlayerController get _v => _ctl!;
  bool _ready = false, _failed = false, _done = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final url = widget.gift.animationUrl!;
    try {
      // The phone's own copy when it was downloaded ahead
      final kept = await NetImageCache.kept(url);
      if (!mounted) return;
      // Mixed with the room's call (a video gift that took the audio focus left the room silent after it)
      final opts = VideoPlayerOptions(mixWithOthers: true);
      _ctl = kept != null ? VideoPlayerController.file(kept, videoPlayerOptions: opts) : VideoPlayerController.networkUrl(Uri.parse(url), videoPlayerOptions: opts);
      await _v.initialize();
      if (!mounted) return;
      RoomSession.silent.addListener(_hush);
      _hush();
      setState(() => _ready = true);
      _v.addListener(_tick);
      unawaited(_v.play());
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
      _t = Timer(const Duration(milliseconds: 2500), _done1);
    }
  }

  /// Silent while the room's speaker is off.
  void _hush() => _ctl?.setVolume(RoomSession.silent.value ? 0 : 1);

  void _tick() {
    final v = _v.value;
    if (v.isInitialized && !v.isPlaying && v.duration > Duration.zero && v.position >= v.duration - const Duration(milliseconds: 80)) _done1();
  }

  void _done1() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _t?.cancel();
    RoomSession.silent.removeListener(_hush);
    _ctl?.removeListener(_tick);
    _ctl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (_failed) {
      content = _Still(gift: widget.gift);
    } else if (!_ready) {
      content = _Still(gift: widget.gift);
    } else {
      // Fills the width at its own shape, fading out at the top and bottom into the room
      content = Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .92, end: 1),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutBack,
          builder: (context, v, child) => Transform.scale(scale: v, child: child),
          child: AspectRatio(
            aspectRatio: _v.value.aspectRatio,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
                stops: [0, .14, .86, 1],
              ).createShader(r),
              child: VideoPlayer(_v),
            ),
          ),
        ),
      );
    }
    return Stack(children: [
      Positioned.fill(child: content),
      _Skip(onTap: _done1),
    ]);
  }
}

/* ---------------- the coin burst when a gift ends ---------------- */

class _CoinBurst extends StatefulWidget {
  final _Fx fx;
  final VoidCallback onDone;
  const _CoinBurst({super.key, required this.fx, required this.onDone});
  @override
  State<_CoinBurst> createState() => _CoinBurstState();
}

class _CoinBurstState extends State<_CoinBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))
    ..forward().whenComplete(() {
      if (mounted) widget.onDone();
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final cx = size.width / 2, cy = size.height * .46;
    final fx = widget.fx;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final ms = _c.value * 2200;
          final card = (ms / 500).clamp(0.0, 1.0);
          final cardScale = card < .6 ? .4 + .72 * (card / .6) : 1.12 - .12 * ((card - .6) / .4);
          return Opacity(
            opacity: ms > 1900 ? (1 - (ms - 1900) / 300).clamp(0.0, 1.0) : (ms / 300).clamp(0.0, 1.0),
            child: Stack(children: [
              for (var i = 0; i < 22; i++)
                () {
                  final a = i / 22 * pi * 2;
                  final d = 110.0 + (i % 4) * 34;
                  final t = ((ms - (i % 5) * 40) / 1600).clamp(0.0, 1.0);
                  final e = Curves.easeOut.transform(t);
                  final x = cos(a) * d * e;
                  // up and out first, then falling
                  final y = t < .5 ? sin(a) * d * .6 * (t / .5) : sin(a) * d * .6 + (sin(a) * d * .4 + 260) * ((t - .5) / .5);
                  final o = t > .66 ? (1 - (t - .66) / .34) : 1.0;
                  return Positioned(
                    left: cx + x - 12,
                    top: cy + y - 12,
                    child: Opacity(
                      opacity: o.clamp(0.0, 1.0),
                      child: Transform.rotate(angle: t * pi * 2, child: Transform.scale(scale: .4 + .6 * e, child: const CoinIcon(size: 24))),
                    ),
                  );
                }(),
              Positioned(
                left: 0,
                right: 0,
                top: cy - 40,
                child: Center(
                  child: Opacity(
                    opacity: card,
                    child: Transform.scale(
                      scale: cardScale,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xFF4A3214).withValues(alpha: .95), const Color(0xFF1A1008).withValues(alpha: .95)]),
                          border: Border.all(color: P.gold.withValues(alpha: .6)),
                          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 10))],
                        ),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            const CoinIcon(size: 24),
                            const SizedBox(width: 6),
                            Text('+${fmtIn(fx.e.earned)}', style: display(26, color: P.gold)),
                          ]),
                          const SizedBox(height: 2),
                          Text('${fx.to} got ${fmtIn(fx.e.earned)} coins · +${fmtIn(fx.charm)} charm', style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .85))),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/* ---------------- VIP entry banners (components/rooms/ActiveRoomHost.tsx EntryBanner) ---------------- */

/// The entry banner of whoever just joined: it slides in from the right just below the seats, plays for
/// about 5 seconds and fades. One at a time. A file that can't be loaded is skipped.
class RoomEntryBanners extends StatelessWidget {
  final RoomSession session;
  const RoomEntryBanners({super.key, required this.session});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final item = session.entryQueue.firstOrNull;
            if (item == null) return const SizedBox.shrink();
            return _EntryBanner(key: ValueKey(item.$3), session: session, personId: item.$1, url: item.$2);
          },
        ),
      );
}

class _EntryBanner extends StatefulWidget {
  final RoomSession session;
  final String personId, url;
  const _EntryBanner({super.key, required this.session, required this.personId, required this.url});
  @override
  State<_EntryBanner> createState() => _EntryBannerState();
}

class _EntryBannerState extends State<_EntryBanner> with TickerProviderStateMixin {
  late final SVGAAnimationController _c = SVGAAnimationController(vsync: this);
  late final AnimationController _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  double _ratio = 404 / 94;
  bool _show = false, _done = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final item = await SvgaStore.instance.fresh(widget.url, shownPx: _screenPx(context));
      if (!mounted) return item.dispose();
      final w = item.params.viewBoxWidth, h = item.params.viewBoxHeight;
      if (w > 0 && h > 0) _ratio = w / h;
      await _fillSlots(item);
      if (!mounted) return item.dispose();
      _c
        ..videoItem = item
        ..repeat();
      setState(() => _show = true);
      _slide.forward();
      _t = Timer(const Duration(milliseconds: 4800), () async {
        if (!mounted) return;
        await _slide.reverse();
        _finish();
      });
    } catch (_) {
      _finish();
    }
  }

  /// Slots the picture and name were put into (nothing is drawn over the banner then).
  bool _inSlot = false;

  static final _avatarKey = RegExp(r'(avatar|head|photo|portrait|touxiang|tou_?xiang|user_?(img|pic|icon|head)|^img_?avatar|^pic_?user)', caseSensitive: false);
  static final _nameKey = RegExp(r'(nick|user_?name|^name|_name$|^text_?name)', caseSensitive: false);

  /// The Shop's "in the animation" setting (SvgaAnim.tsx filled): the round picture goes into the avatar image key and the
  /// name into a "name"/"nick" key. A file without an avatar slot falls back to drawing them over the banner.
  Future<void> _fillSlots(MovieEntity item) async {
    final s = widget.session;
    final slot = s.person(widget.personId)?.fx.entrySlot;
    if (slot == null) return;
    final keys = item.bitmapCache.keys.toList();
    final avatarKey = slot.isNotEmpty ? (keys.contains(slot) ? slot : null) : keys.where(_avatarKey.hasMatch).firstOrNull;
    if (avatarKey == null) return;
    final p = s.person(widget.personId);
    final name = widget.personId == s.myId ? (p?.name ?? 'You') : (p?.name ?? 'Someone');
    final nameKey = keys.where((k) => k != avatarKey && _nameKey.hasMatch(k)).firstOrNull;
    try {
      item.dynamicItem.setImage(await _roundPhoto(p?.avatarUrl, name), avatarKey);
      if (nameKey != null) item.dynamicItem.setImage(await _nameImage(name), nameKey);
      _inSlot = true;
    } catch (_) {
      // Drawn over the banner instead
    }
  }

  static Future<ui.Image> _roundPhoto(String? url, String name) async {
    const size = 256.0;
    ui.Image? photo;
    if (url != null) {
      try {
        final codec = await ui.instantiateImageCodec(await NetImageCache.bytes(url));
        photo = (await codec.getNextFrame()).image;
      } catch (_) {}
    }
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.clipPath(Path()..addOval(const Rect.fromLTWH(0, 0, size, size)));
    if (photo != null) {
      final k = max(size / photo.width, size / photo.height);
      final w = photo.width * k, h = photo.height * k;
      c.drawImageRect(photo, Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()), Rect.fromLTWH((size - w) / 2, (size - h) / 2, w, h), Paint()..filterQuality = FilterQuality.medium);
    } else {
      c.drawRect(const Rect.fromLTWH(0, 0, size, size), Paint()..color = const Color(0xFF5B3A8A));
      final letter = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
      final tp = TextPainter(text: TextSpan(text: letter, style: const TextStyle(fontSize: 120, fontWeight: FontWeight.bold, color: Colors.white)), textDirection: TextDirection.ltr)..layout();
      tp.paint(c, Offset((size - tp.width) / 2, (size - tp.height) / 2));
    }
    return rec.endRecording().toImage(size.toInt(), size.toInt());
  }

  static Future<ui.Image> _nameImage(String name) async {
    const w = 480.0, h = 96.0;
    var px = 64.0;
    TextPainter tp(Paint? stroke) => TextPainter(
          text: TextSpan(text: name, style: TextStyle(fontSize: px, fontWeight: FontWeight.w800, color: stroke == null ? Colors.white : null, foreground: stroke)),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
    while (px > 24 && tp(null).width > w - 16) {
      px -= 4;
    }
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final outline = tp(Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(4, px / 8)
      ..color = const Color(0xE6280C00));
    final fill = tp(null);
    final at = Offset((w - fill.width) / 2, (h - fill.height) / 2);
    outline.paint(c, at);
    fill.paint(c, at);
    return rec.endRecording().toImage(w.toInt(), h.toInt());
  }

  void _finish() {
    if (_done) return;
    _done = true;
    // After this frame: the queue changes the parent
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.session.entryDone());
  }

  @override
  void dispose() {
    _t?.cancel();
    _slide.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    final s = widget.session;
    final me = widget.personId == s.myId;
    final p = s.person(widget.personId);
    final name = me ? (p?.name ?? 'You') : (p?.name ?? 'Someone');
    final size = MediaQuery.sizeOf(context);
    final w = min(240.0, size.width * .6);
    final h = w / _ratio;
    // Where the name row sits comes from the wearer's set (effects.ts entryText / entryAvatarAt)
    final l = p?.fx.entry?.layout ?? layoutFor(p?.vipLevel);
    final withAvatar = !l.entryNoAvatar;
    return Stack(children: [
      Positioned(
        right: 8,
        top: size.height * .44,
        width: w,
        height: h,
        child: AnimatedBuilder(
          animation: _slide,
          builder: (context, child) {
            final v = Curves.easeOutCubic.transform(_slide.value);
            return Opacity(opacity: _slide.status == AnimationStatus.reverse ? _slide.value : 1, child: FractionalTranslation(translation: Offset(_slide.status == AnimationStatus.reverse ? 0 : 1.1 * (1 - v), 0), child: child));
          },
          child: Stack(children: [
            Positioned.fill(child: SVGAImage(_c, fit: BoxFit.fill)),
            // The avatar right after the left ornament, then "<name> entered"
            if (!_inSlot)
            Positioned(
              left: w * (withAvatar ? l.entryAvatarAt : l.entryLeft),
              right: w * l.entryRight,
              top: 0,
              bottom: 0,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: withAvatar ? Alignment.centerLeft : Alignment.center,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (withAvatar) ...[
                  Container(
                    width: w * .12,
                    height: w * .12,
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xCCFFE08A), width: 2)),
                    child: ClipOval(child: Avatar(url: p?.avatarUrl, size: w * .12)),
                  ),
                  SizedBox(width: w * .025),
                  ],
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: name, style: const TextStyle(color: Color(0xFFFFE08A))),
                      const TextSpan(text: ' entered'),
                    ]),
                    style: display(min(17, max(11, w * .05)), color: Colors.white).copyWith(shadows: const [Shadow(color: Color(0xE63C1400), blurRadius: 2, offset: Offset(0, 1))]),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

/* ---------------- the Combo button (GiftOverlay.tsx ComboButton) ---------------- */

/// After you send a gift with coins: tap to send the same gift again. The ring runs down over 5 seconds and each
/// tap starts it again. It sits above the gift animation so you can keep tapping while it plays.
class ComboButton extends StatelessWidget {
  final RoomSession session;
  const ComboButton({super.key, required this.session});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: session.combo,
        builder: (context, c, _) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (child, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child),
          child: c == null
              ? const SizedBox.shrink(key: ValueKey('none'))
              : GestureDetector(
                  key: const ValueKey('combo'),
                  onTap: () async {
                    final r = await session.sendCombo();
                    if (r != null && context.mounted) {
                      showToast(context, r);
                    }
                  },
                  child: SizedBox(
                    width: 84,
                    height: 84,
                    child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                      TweenAnimationBuilder<double>(
                        key: ValueKey(c.key),
                        tween: Tween(begin: 1, end: 0),
                        duration: const Duration(milliseconds: 5000),
                        builder: (context, v, _) => CustomPaint(size: const Size(84, 84), painter: _Ring(v)),
                      ),
                      Container(
                        width: 66,
                        height: 66,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFCF6B), Color(0xFFF29B38), Color(0xFFE2552F)]),
                          boxShadow: [BoxShadow(color: Color(0x99F29B38), blurRadius: 24, offset: Offset(0, 6))],
                        ),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          _giftPic(c.gift, 28),
                          Text('COMBO', style: display(13, color: Colors.white, height: 1).copyWith(fontStyle: FontStyle.italic, shadows: const [Shadow(color: Color(0xFF8A3A12), offset: Offset(0, 1))])),
                        ]),
                      ),
                      Positioned(
                        top: -8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xFF2A1205), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .6))),
                          child: Text('×${c.n}', style: display(12, color: P.gold)),
                        ),
                      ),
                    ]),
                  ),
                ),
        ),
      );
}

class _Ring extends CustomPainter {
  final double left;
  _Ring(this.left);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: 34);
    canvas.drawCircle(rect.center, 34, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = Colors.white.withValues(alpha: .15));
    canvas.drawArc(rect, -pi / 2, 2 * pi * left, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = P.goldLight);
  }

  @override
  bool shouldRepaint(_Ring old) => old.left != left;
}

/// A full-screen effect's size in device pixels (its longer side), kept to about 1440 px: a big gift is 100+
/// screen-sized pictures, so this keeps it sharp without holding hundreds of MB.
double _screenPx(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return min(max(s.width, s.height) * MediaQuery.devicePixelRatioOf(context), 1440);
}

/// Gets a gift's animation ready (downloaded and unpacked at the size the player uses) the moment you pick it, so
/// pressing Send plays it at once. It is kept among the last few big files, nothing is shown.
void warmGiftAnimation(BuildContext context, String? url) => unawaited(warmGiftAnimationNow(context, url));

/// The same, finishing when it's ready (to warm several one after another).
Future<void> warmGiftAnimationNow(BuildContext context, String? url) async {
  if (url == null || url.isEmpty || !VipFx.isSvga(url)) return;
  final px = _screenPx(context);
  try {
    await SvgaStore.instance.acquire(url, shownPx: px, urgent: true);
  } catch (_) {
  } finally {
    SvgaStore.instance.release(url, shownPx: px);
  }
}


/* ---------------- gifts ready before anyone sends them ---------------- */

/// The animations of the gifts you sent last from this phone, newest first (kept between app runs).
List<String> _sentGifts() => [for (final x in (Snapshot.read('sentGifts') is List ? Snapshot.read('sentGifts') as List : const [])) if (x is String) x];

/// Remembers a gift you sent, so the next room has it unpacked before you open the gift panel.
void rememberSentGift(String? url) {
  if (url == null || url.isEmpty || !VipFx.isSvga(url)) return;
  Snapshot.write('sentGifts', [url, ..._sentGifts().where((u) => u != url)].take(6).toList());
}

/// On joining a room: the gifts you send most (your last few) and the first ones in the gift panel are unpacked in
/// the background, one at a time and after the seat frames, so a gift plays the moment it is sent. Only 4: big gifts
/// are 100+ full-screen pictures each, and more would fill the phone's memory.
Future<void> warmRoomGifts(BuildContext context, List<Gift> catalog) async {
  final svga = [for (final g in catalog) if ((g.animationUrl ?? '').isNotEmpty && VipFx.isSvga(g.animationUrl!)) g];
  final firstTab = svga.isEmpty ? const <Gift>[] : (svga.where((g) => g.category == catalog.first.category).toList()..sort((a, b) => a.price.compareTo(b.price)));
  final urls = <String>{..._sentGifts().take(3), for (final g in firstTab) g.animationUrl!}.take(4).toList();
  for (final u in urls) {
    if (!context.mounted) return;
    await warmGiftAnimationNow(context, u);
  }
}

/// Gift sounds play alongside the room's voice call: no audio focus (taking it silenced the call after the gift).
final giftSoundContext = AudioContext(
  android: const AudioContextAndroid(
    isSpeakerphoneOn: false,
    stayAwake: false,
    contentType: AndroidContentType.sonification,
    usageType: AndroidUsageType.media,
    audioFocus: AndroidAudioFocus.none,
  ),
  iOS: AudioContextIOS(category: AVAudioSessionCategory.playAndRecord, options: const {AVAudioSessionOptions.mixWithOthers, AVAudioSessionOptions.defaultToSpeaker}),
);
