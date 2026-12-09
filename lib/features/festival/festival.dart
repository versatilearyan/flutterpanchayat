/// The festival the admin published (components/festival/*, lib/festival/types.ts), from GET /api/v1/festival/active
/// (again every 5 minutes and when the app comes back):
///  - FestivalBanner: Home's banner (the admin's picture or animation, title, line and button → Rooms).
///  - FestivalPopup: once per festival version (when the admin chose so), 1.8 s after the app opens.
///  - FestivalBackground: the festival picture softly behind the tabs.
///  - FestivalDecor: fireworks and confetti, string lights along the top and diyas along the bottom; never catches a tap.
/// Its colours paint the whole app (DayNight.setFestival) and its logo takes the app logo's place (FestivalLogo).
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/day_night.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/kit.dart' show MediaArt;

class FestivalConfig {
  final Color primary, accent;

  /// The whole app in the festival's colours.
  final Palette palette;

  /// The logo to show in place of the app's own (the admin's "logo" section on).
  final String? logoUrl;
  final String buttonStyle; // pill | rounded | square
  final String? bannerUrl, backgroundUrl, popupImageUrl;
  final bool decorations, fireworks, diyas, lights, confetti;
  final int intensity;
  final String bannerTitle, bannerSubtitle, bannerButton;
  final String popupTitle, popupBody, popupButton;
  final bool popupShowOnce;
  final bool showBanner, showPopup, showDecorations, showBackground;

  const FestivalConfig({
    required this.primary,
    required this.accent,
    required this.palette,
    this.logoUrl,
    required this.buttonStyle,
    this.bannerUrl,
    this.backgroundUrl,
    this.popupImageUrl,
    required this.decorations,
    required this.fireworks,
    required this.diyas,
    required this.lights,
    required this.confetti,
    required this.intensity,
    required this.bannerTitle,
    required this.bannerSubtitle,
    required this.bannerButton,
    required this.popupTitle,
    required this.popupBody,
    required this.popupButton,
    required this.popupShowOnce,
    required this.showBanner,
    required this.showPopup,
    required this.showDecorations,
    required this.showBackground,
  });

  static Color _c(dynamic v, Color d) {
    final s = (str(v) ?? '').replaceFirst('#', '');
    final n = int.tryParse(s, radix: 16);
    return n == null || s.length != 6 ? d : Color(0xFF000000 | n);
  }

  static FestivalConfig read(Map<String, dynamic> o) {
    final t = obj(o['theme']) ?? const {}, a = obj(o['assets']) ?? const {}, d = obj(o['decorations']) ?? const {};
    final b = obj(o['banner']) ?? const {}, p = obj(o['popup']) ?? const {}, s = obj(o['sections']) ?? const {};
    bool on(Map m, String k, [bool def = false]) => m[k] == null ? def : m[k] == true;
    return FestivalConfig(
      primary: _c(t['primary'], const Color(0xFFE7BC72)),
      accent: _c(t['accent'], const Color(0xFFFF687C)),
      palette: Palette.festival(
        primary: _c(t['primary'], const Color(0xFFE7BC72)),
        accent: _c(t['accent'], const Color(0xFFFF687C)),
        background: _c(t['background'], Palette.dark.ink),
        surface: _c(t['surface'], Palette.dark.surface),
        text: _c(t['text'], Palette.dark.cream),
        light: t['mode'] == 'light',
      ),
      logoUrl: on(s, 'logo', true) ? mediaSrc(a['logoUrl']) : null,
      buttonStyle: str(t['buttonStyle']) ?? 'pill',
      bannerUrl: str(a['bannerUrl']),
      backgroundUrl: str(a['backgroundUrl']),
      popupImageUrl: str(a['popupImageUrl']),
      decorations: on(d, 'enabled'),
      fireworks: on(d, 'fireworks'),
      diyas: on(d, 'diyas'),
      lights: on(d, 'lights'),
      confetti: on(d, 'confetti'),
      intensity: (numOf(d['intensity']) ?? 50).toInt().clamp(0, 100),
      bannerTitle: str(b['title']) ?? 'Happy Festival',
      bannerSubtitle: str(b['subtitle']) ?? '',
      bannerButton: str(b['buttonText']) ?? '',
      popupTitle: str(p['title']) ?? '',
      popupBody: str(p['body']) ?? '',
      popupButton: str(p['buttonText']) ?? 'OK',
      popupShowOnce: on(p, 'showOnce', true),
      showBanner: on(s, 'banner', true),
      showPopup: on(s, 'popup'),
      showDecorations: on(s, 'decorations', true),
      showBackground: on(s, 'background', true),
    );
  }

  BorderRadius get radius => BorderRadius.circular(buttonStyle == 'square' ? 6 : buttonStyle == 'rounded' ? 14 : 999);
}

typedef Festival = ({FestivalConfig config, int? id, int? version});

/// The published festival, or null. Loads on first listen; again every 5 minutes and when the app comes back.
class FestivalStore with WidgetsBindingObserver {
  FestivalStore._();
  static final instance = FestivalStore._();
  final current = ValueNotifier<Festival?>(null);
  Timer? _t;
  bool _started = false;
  String _tag = '';

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _load();
    _t = Timer.periodic(const Duration(minutes: 5), (_) => _load());
  }

  void stop() {
    _t?.cancel();
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final r = obj(await Api.instance.call('/api/v1/festival/active')) ?? const {};
      final c = obj(r['config']);
      final tag = r['active'] == true && c != null ? '${r['id']}:${r['version']}' : '';
      if (tag == _tag) return; // the same festival still on: nothing to redraw
      _tag = tag;
      final f = tag.isEmpty ? null : FestivalConfig.read(c!);
      current.value = f == null ? null : (config: f, id: numOf(r['id'])?.toInt(), version: numOf(r['version'])?.toInt());
      DayNight.setFestival(f?.palette);
    } catch (_) {/* keep what we have */}
  }
}

/// The festival's own logo, [height] tall, or [child] (the app's logo) when there's none.
class FestivalLogo extends StatelessWidget {
  final double height;
  final Widget child;
  const FestivalLogo({super.key, required this.height, required this.child});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: FestivalStore.instance.current,
    builder: (_, f, _) => switch (f?.config.logoUrl) {
      final u? => SizedBox(width: height * 3, height: height, child: MediaArt(url: u, quiet: true)),
      _ => child,
    },
  );
}

/// Home's festival banner; [onOpen] goes to Rooms.
class FestivalBanner extends StatelessWidget {
  final VoidCallback? onOpen;
  const FestivalBanner({super.key, this.onOpen});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Festival?>(
        valueListenable: FestivalStore.instance.current,
        builder: (_, f, _) {
          final c = f?.config;
          if (c == null || !c.showBanner) return const SizedBox.shrink();
          return Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            constraints: const BoxConstraints(minHeight: 124),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.accent, c.primary]),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.primary.withValues(alpha: .4)),
            ),
            child: Stack(children: [
              if (c.bannerUrl != null) Positioned.fill(child: MediaArt(url: c.bannerUrl, fit: BoxFit.cover, quiet: true)),
              const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0x99000000), Color(0x40000000), Colors.transparent])))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 100),
                  child: FractionallySizedBox(
                    widthFactor: .75,
                    alignment: Alignment.centerLeft,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.bannerTitle, style: display(22, color: Colors.white, height: 1.15).copyWith(shadows: const [Shadow(color: Colors.black54, blurRadius: 6)])),
                      if (c.bannerSubtitle.isNotEmpty)
                        Padding(padding: const EdgeInsets.only(top: 4), child: Text(c.bannerSubtitle, style: body(12.5, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .9)))),
                      if (c.bannerButton.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: GestureDetector(
                            onTap: onOpen,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              decoration: BoxDecoration(color: c.primary, borderRadius: c.radius, boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 10, offset: Offset(0, 4))]),
                              child: Text(c.bannerButton, style: body(12.5, weight: FontWeight.w800, color: const Color(0xFF2A1A0C))),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ]),
          );
        },
      );
}

const _popupKey = 'panchayat-festival-popup-seen';

/// Sits in the shell: the festival pop-up once per version, then the background and decorations behind / over the tabs.
class FestivalHost extends StatefulWidget {
  final Widget child;
  final VoidCallback onCta;
  const FestivalHost({super.key, required this.child, required this.onCta});

  @override
  State<FestivalHost> createState() => _FestivalHostState();
}

class _FestivalHostState extends State<FestivalHost> {
  Timer? _popTimer;
  String? _shownTag;

  @override
  void initState() {
    super.initState();
    FestivalStore.instance.start();
    FestivalStore.instance.current.addListener(_maybePopup);
    _maybePopup();
  }

  @override
  void dispose() {
    _popTimer?.cancel();
    FestivalStore.instance.current.removeListener(_maybePopup);
    FestivalStore.instance.stop();
    super.dispose();
  }

  Future<void> _maybePopup() async {
    final f = FestivalStore.instance.current.value;
    if (f == null || !f.config.showPopup) return;
    final tag = '${f.id}:${f.version}';
    if (_shownTag == tag) return;
    final prefs = await SharedPreferences.getInstance();
    if (f.config.popupShowOnce && prefs.getString(_popupKey) == tag) return;
    _shownTag = tag;
    _popTimer?.cancel();
    _popTimer = Timer(const Duration(milliseconds: 1800), () async {
      if (!mounted) return;
      final go = await showGeneralDialog<bool>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: Colors.black.withValues(alpha: .65),
        transitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, _, _) => _Popup(c: f.config),
        transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .85, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child)),
      );
      await prefs.setString(_popupKey, tag);
      if (go == true) widget.onCta();
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Festival?>(
        valueListenable: FestivalStore.instance.current,
        builder: (_, f, child) {
          final c = f?.config;
          final bg = c != null && c.showBackground && c.backgroundUrl != null;
          final decor = c != null && c.showDecorations && c.decorations;
          if (!bg && !decor) return child!;
          return Stack(children: [
            child!,
            if (bg)
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: .18,
                    child: MediaArt(url: c.backgroundUrl, fit: BoxFit.cover, quiet: true),
                  ),
                ),
              ),
            if (decor) Positioned.fill(child: IgnorePointer(child: RepaintBoundary(child: FestivalDecor(c: c)))),
          ]);
        },
        child: widget.child,
      );
}

class _Popup extends StatelessWidget {
  final FestivalConfig c;
  const _Popup({required this.c});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            constraints: const BoxConstraints(maxWidth: 320),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(26), border: Border.all(color: c.primary.withValues(alpha: .4))),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                height: 144,
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.accent, c.primary])),
                child: c.popupImageUrl != null ? MediaArt(url: c.popupImageUrl, fit: BoxFit.cover, quiet: true) : null,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(children: [
                  Text(c.popupTitle, textAlign: TextAlign.center, style: display(19, color: P.cream)),
                  const SizedBox(height: 6),
                  Text(c.popupBody, textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .75), height: 1.5)),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(true),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c.primary, borderRadius: c.radius),
                      child: Text(c.popupButton, style: body(14, weight: FontWeight.w800, color: const Color(0xFF2A1A0C))),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(false),
                    child: Padding(padding: const EdgeInsets.only(top: 10), child: Text('Not now', style: body(12, weight: FontWeight.w600, color: P.muted))),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      );
}

const _palette = [Color(0xFFFFD36E), Color(0xFFFF8A5C), Color(0xFFFF5D8F), Color(0xFF7FD6FF), Color(0xFFC58BFF), Color(0xFF6FE0A6), Color(0xFFFFF1D5)];

class _Part {
  double x, y, vx, vy, life = 0, rot;
  final double max, size;
  final Color color;
  final bool spark;
  _Part(this.x, this.y, this.vx, this.vy, this.max, this.color, this.size, this.spark, [this.rot = 0]);
}

/// Fireworks and confetti, string lights and diyas (FestivalDecor.tsx).
class FestivalDecor extends StatefulWidget {
  final FestivalConfig c;
  const FestivalDecor({super.key, required this.c});

  @override
  State<FestivalDecor> createState() => _FestivalDecorState();
}

class _FestivalDecorState extends State<FestivalDecor> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _parts = <_Part>[];
  final _rnd = Random();
  final _tick = ValueNotifier(0);
  Duration _last = Duration.zero;
  double _nextBurst = 0, _nextConfetti = 0, _now = 0;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_step);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Plays in battery saver too (owner, 2026-12-07: animations never stop, only quality drops)
    final want = widget.c.fireworks || widget.c.confetti || widget.c.lights || widget.c.diyas;
    if (want && !_ticker.isActive) _ticker.start();
    if (!want && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tick.dispose();
    super.dispose();
  }

  void _step(Duration e) {
    final dt = min(48.0, (e - _last).inMicroseconds / 1000);
    _last = e;
    _now = e.inMicroseconds / 1000;
    final c = widget.c, w = _size.width, h = _size.height, level = c.intensity;
    if (w > 0) {
      if (c.fireworks && _now > _nextBurst && _parts.length < 320) {
        final x = w * (.15 + _rnd.nextDouble() * .7), y = h * (.12 + _rnd.nextDouble() * .35);
        final color = _palette[_rnd.nextInt(_palette.length)];
        final n = 26 + (level / 4).round();
        for (var i = 0; i < n; i++) {
          final a = pi * 2 * i / n, s = 1.2 + _rnd.nextDouble() * 2.2;
          _parts.add(_Part(x, y, cos(a) * s, sin(a) * s, 900 + _rnd.nextDouble() * 500, color, 1.6, true));
        }
        _nextBurst = _now + 2600 - level * 17 + _rnd.nextDouble() * 500;
      }
      if (c.confetti && _now > _nextConfetti && _parts.length < 320) {
        for (var i = 0; i < 2 + (level / 40).round(); i++) {
          _parts.add(_Part(_rnd.nextDouble() * w, -8, (_rnd.nextDouble() - .5) * .6, .7 + _rnd.nextDouble() * 1.1, 7000, _palette[_rnd.nextInt(_palette.length)], 5 + _rnd.nextDouble() * 4, false, _rnd.nextDouble() * 6));
        }
        _nextConfetti = _now + 260 - level * 1.6;
      }
    }
    final k = dt / 16;
    for (var i = _parts.length - 1; i >= 0; i--) {
      final p = _parts[i];
      p.life += dt;
      if (p.life > p.max || p.y > h + 12) {
        _parts.removeAt(i);
        continue;
      }
      if (p.spark) {
        p.vy += .035 * k;
        p.vx *= .988;
        p.vy *= .988;
      } else {
        p.rot += .06 * k;
      }
      p.x += p.vx * k;
      p.y += p.vy * k;
    }
    _tick.value++;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        _size = box.biggest;
        return CustomPaint(size: box.biggest, painter: _DecorPainter(this, _tick));
      });
}

class _DecorPainter extends CustomPainter {
  final _FestivalDecorState s;
  _DecorPainter(this.s, Listenable tick) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final p in s._parts) {
      paint.color = p.color.withValues(alpha: max(0, 1 - p.life / p.max));
      if (p.spark) {
        canvas.drawCircle(Offset(p.x, p.y), p.size, paint);
      } else {
        canvas
          ..save()
          ..translate(p.x, p.y)
          ..rotate(p.rot)
          ..drawRect(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size / 2), paint)
          ..restore();
      }
    }
    final c = s.widget.c, t = s._now / 1000;
    if (c.lights) {
      final wire = Paint()..color = Colors.white.withValues(alpha: .25);
      for (var i = 0; i < 16; i++) {
        final x = 4 + (size.width - 8) * i / 15;
        final col = _palette[i % _palette.length];
        final period = 1.2 + (i % 5) * .25;
        final on = .55 + .45 * (.5 + .5 * sin((t - i * .12) / period * pi * 2));
        canvas.drawRect(Rect.fromLTWH(x, 0, 1, 8), wire);
        canvas.drawCircle(Offset(x, 13), 7, Paint()..color = col.withValues(alpha: .35 * on)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        canvas.drawCircle(Offset(x, 13), 5, Paint()..color = col.withValues(alpha: on));
      }
    }
    if (c.diyas) {
      final y = size.height - 78 - 22;
      for (var i = 0; i < 6; i++) {
        final x = size.width * (i + .5) / 6 - 13;
        final flick = 1 + .12 * sin((t - i * .15) / (.9 + (i % 3) * .2) * pi * 2);
        canvas.save();
        canvas.translate(x, y);
        canvas.scale(26 / 30);
        canvas.drawCircle(const Offset(15, 7), 8, Paint()..color = const Color(0x80FFB347)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        canvas.save();
        canvas.translate(15, 9);
        canvas.scale(1, flick);
        canvas.translate(-15, -9);
        canvas.drawPath(
            Path()
              ..moveTo(15, 1)
              ..cubicTo(17, 3.8, 18, 5.6, 15, 8.8)
              ..cubicTo(12, 5.6, 13, 3.8, 15, 1)
              ..close(),
            Paint()..color = const Color(0xFFFFCF5A));
        canvas.restore();
        final bowl = Path()
          ..moveTo(3, 11)
          ..cubicTo(7, 18, 23, 18, 27, 11)
          ..cubicTo(23, 12.6, 7, 12.6, 3, 11)
          ..close();
        canvas.drawPath(bowl, Paint()..color = const Color(0xFFD9A84F));
        canvas.drawPath(bowl, Paint()
          ..color = const Color(0xFF8A5412)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_DecorPainter old) => false;
}
