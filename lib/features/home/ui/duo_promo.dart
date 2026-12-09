/// Home: the big "new game" card for Duo Dash under the greeting (components/home/DuoPromo.tsx).
/// The × hides it for a day; it stops showing for good once this phone has opened Duo Dash 3 times.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/features/games/ui/duo_screen.dart';
import 'package:panchayat/core/theme/theme.dart';

const _hideKey = 'panchayat.duo.promo.hidden';
const _opensKey = 'panchayat.duo.promo.opens';

class DuoPromo extends StatefulWidget {
  const DuoPromo({super.key});
  @override
  State<DuoPromo> createState() => _DuoPromoState();
}

class _DuoPromoState extends State<DuoPromo> with TickerProviderStateMixin {
  bool _show = false;
  late final AnimationController _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat(reverse: true);
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 550))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final hidden = p.getInt(_hideKey) ?? 0;
      final opens = p.getInt(_opensKey) ?? 0;
      if (mounted) setState(() => _show = DateTime.now().millisecondsSinceEpoch > hidden && opens < 3);
    });
  }

  @override
  void dispose() {
    _glow.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(_opensKey, (p.getInt(_opensKey) ?? 0) + 1);
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const DuoStartScreen()));
  }

  Future<void> _hide() async {
    setState(() => _show = false);
    final p = await SharedPreferences.getInstance();
    await p.setInt(_hideKey, DateTime.now().millisecondsSinceEpoch + 24 * 3600 * 1000);
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutBack,
      builder: (context, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.translate(offset: Offset(0, 10 * (1 - v)), child: child)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Stack(clipBehavior: Clip.none, children: [
          // breathing glow
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _glow,
              builder: (context, _) => Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(color: const Color(0xFFFF3D8B).withValues(alpha: .35 + .45 * _glow.value), blurRadius: 18, offset: const Offset(-20, 0)),
                    BoxShadow(color: const Color(0xFF8B5CF6).withValues(alpha: .35 + .45 * _glow.value), blurRadius: 18, offset: const Offset(20, 0)),
                  ],
                ),
              ),
            ),
          ),
          GestureDetector(
            onTap: _open,
            child: Container(
              height: 168,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), border: Border.all(color: const Color(0xCCFFD84D), width: 2)),
              child: Stack(fit: StackFit.expand, children: [
                Image.asset('assets/art/coop/slide-love.jpg', fit: BoxFit.cover),
                const DecoratedBox(
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xCC000000), Color(0x59000000), Colors.transparent])),
                ),
                FractionallySizedBox(
                  widthFactor: .62,
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Row(children: [
                        ScaleTransition(
                          scale: Tween(begin: 1.0, end: 1.1).animate(_pulse),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: const Color(0xFFC6FF3D), borderRadius: BorderRadius.circular(99)),
                            child: Text('NEW GAME', style: body(10, weight: FontWeight.w900, color: P.surface2)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(99)),
                          child: Text('2 players', style: body(10, weight: FontWeight.w700, color: Colors.white)),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      FittedBox(
                        child: Text('DUO DASH',
                            style: display(28, weight: FontWeight.w900, color: Colors.white, height: 1)
                                .copyWith(fontStyle: FontStyle.italic, shadows: const [Shadow(color: Color(0xFFFF3D8B), offset: Offset(0, 3))])),
                      ),
                      const SizedBox(height: 4),
                      Row(children: [
                        const Icon(Icons.favorite, size: 14, color: Color(0xFFFF3D8B)),
                        const SizedBox(width: 4),
                        Flexible(child: Text('Do dil, ek mission · 150 levels', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .85)))),
                      ]),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: const LinearGradient(colors: [Color(0xFFFF3D8B), Color(0xFFFF7A2F)]),
                          boxShadow: const [BoxShadow(color: Color(0x66FF3D8B), blurRadius: 20, offset: Offset(0, 8))],
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.play_arrow_rounded, size: 18, color: Colors.white),
                          const SizedBox(width: 4),
                          Text('ABHI KHELO', style: body(13, weight: FontWeight.w900, color: Colors.white)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          Positioned(
            right: 10,
            top: 10,
            child: GestureDetector(
              onTap: _hide,
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .45)),
                child: Icon(LucideIcons.x, size: 16, color: P.cream.withValues(alpha: .85)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
