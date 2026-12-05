/// Small shared pieces, each a copy of the website's: CoinBalance, Coin, PersonAvatar, Pill, LiveDot, OfficialBadge.
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../format.dart';
import '../theme.dart';

/// The coin balance pill in the header (components/ui/premium.tsx CoinBalance).
class CoinPill extends StatelessWidget {
  final int? coins;
  final VoidCallback? onTap;
  const CoinPill({super.key, this.coins, this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.only(left: 6, right: 14),
          decoration: pnGlass(),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: P.gold.withValues(alpha: .15), border: Border.all(color: P.gold.withValues(alpha: .4))),
              child: const CoinIcon(size: 20),
            ),
            const SizedBox(width: 6),
            Text(formatCoins(coins ?? 0), style: display(15, weight: FontWeight.w900).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(width: 6),
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D899), Color(0xFFD9A84F)])),
              child: Text('+', style: body(14, weight: FontWeight.w900, color: P.onGold, height: 1)),
            ),
          ]),
        ),
      );
}

/// The gold coin (components/ui/kit.tsx Coin).
class CoinIcon extends StatelessWidget {
  final double size;
  const CoinIcon({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) => SvgPicture.asset('assets/art/coin.svg', width: size, height: size);
}

/// A round photo, or the website's illustrated default avatar when there is none.
class Avatar extends StatelessWidget {
  final String? url;
  final double size;
  final Color? ring;
  const Avatar({super.key, this.url, this.size = 44, this.ring});

  @override
  Widget build(BuildContext context) {
    final art = SvgPicture.asset('assets/art/avatar-default.svg', width: size, height: size, fit: BoxFit.cover);
    final pic = ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url == null ? art : Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => art),
      ),
    );
    if (ring == null) return pic;
    return Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring!, width: 2)), child: pic);
  }
}

/// The small white dot that pings (components/ui/kit.tsx LiveDot).
class LiveDot extends StatefulWidget {
  final Color color;
  final double size;
  const LiveDot({super.key, this.color = Colors.white, this.size = 6});

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(clipBehavior: Clip.none, children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Transform.scale(
              scale: 1 + _c.value,
              child: Opacity(
                opacity: (1 - _c.value) * .8,
                child: Container(decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
              ),
            ),
          ),
          Container(decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
        ]),
      );
}

enum PillTone { normal, live, vip, isNew, muted }

/// components/ui/kit.tsx Pill: 10px black uppercase, a thin white ring.
class Pill extends StatelessWidget {
  final List<Widget> children;
  final PillTone tone;
  const Pill({super.key, required this.children, this.tone = PillTone.normal});

  @override
  Widget build(BuildContext context) {
    final (Color? bg, Gradient? grad, Color fg) = switch (tone) {
      PillTone.normal => (P.cream.withValues(alpha: .1), null, P.cream),
      PillTone.live => (P.coral, null, Colors.white),
      PillTone.vip => (null, const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFC9954A)]), P.onGold),
      PillTone.isNew => (const Color(0xFF3FBF7F), null, Colors.white),
      PillTone.muted => (Colors.black.withValues(alpha: .45), null, P.cream),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, gradient: grad, borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .2))),
      child: DefaultTextStyle(
        style: body(10, weight: FontWeight.w900, color: fg, letterSpacing: .25),
        child: IconTheme(data: IconThemeData(color: fg, size: 12), child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: children)),
      ),
    );
  }
}

/// The gold "Official" badge (components/rooms/OfficialBadge.tsx).
class OfficialBadge extends StatelessWidget {
  const OfficialBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFC9954A)]),
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [BoxShadow(color: Color(0x73E7BC72), blurRadius: 6, offset: Offset(0, 1))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.verified_outlined, size: 12, color: P.onGold),
          const SizedBox(width: 4),
          Text('Official', style: body(10, weight: FontWeight.w800, color: P.onGold, height: 1)),
        ]),
      );
}

/// A note in a card, used for empty and error states.
class EmptyNote extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  const EmptyNote({super.key, required this.icon, required this.text, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), shape: BoxShape.circle),
            child: Icon(icon, color: P.gold, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: body(12.5, color: P.muted, height: 1.35))),
          if (action != null) ...[
            const SizedBox(width: 12),
            GestureDetector(
              onTap: onAction,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
                child: Text(action!, style: body(12, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ],
        ]),
      );
}
