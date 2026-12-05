/// Shared Parivar pieces (ParivarUi.tsx, ParivarFrames.tsx, the Emblem / SectionTitle / Band / RolePill of
/// ParivarServer.tsx and the ChestArt of FamilyTreasure.tsx).
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../theme.dart';
import '../../widgets/kit.dart';

Color pvHex(String? v, [Color fallback = P.gold]) {
  final s = (v ?? '').replaceFirst('#', '');
  if (s.length == 6) return Color(int.tryParse('FF$s', radix: 16) ?? fallback.toARGB32());
  if (s.length == 3) return Color(int.tryParse('FF${s.split('').map((c) => '$c$c').join()}', radix: 16) ?? fallback.toARGB32());
  return fallback;
}

String pvN(num v) => inr(v);

String pvAgo(String iso) {
  final t = DateTime.tryParse(iso);
  if (t == null) return '';
  final m = DateTime.now().difference(t).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '$m min ago';
  if (m < 60 * 24) return '${m ~/ 60} h ago';
  return '${m ~/ 60 ~/ 24} d ago';
}

/// 1.2L / 3.4Cr for big numbers.
String lakhCr(num v) {
  if (v >= 10000000) return '${(v / 10000000).toStringAsFixed(v % 10000000 == 0 ? 0 : 1)}Cr';
  if (v >= 100000) return '${(v / 100000).toStringAsFixed(v % 100000 == 0 ? 0 : 1)}L';
  return inr(v);
}

/// The reward / tile art drawn for the web app (assets/art/parivar/reward-*.svg).
class RewardArt extends StatelessWidget {
  final String kind;
  final double size;
  const RewardArt(this.kind, {super.key, this.size = 48});

  static const _known = {
    'COINS', 'FUNDS', 'CHARM', 'CHEST', 'BARRIER', 'EXP', 'WEAPON', 'GIFT_CARD', 'CARD', 'GACHA_CARD', 'GIFT', 'FLAME', 'DICE', 'CHAT', 'MEGAPHONE', 'BAG', 'MASK', 'MIC', //
    'P_CHAT', 'P_GIFT', 'P_DICE', 'P_DHOL', 'P_CHEST', 'P_POTLI', 'P_KAVACH', 'P_MASK', 'P_MIC', 'P_THALI', 'P_ANAAR', 'PODIUM',
  };

  @override
  Widget build(BuildContext context) {
    final k = _known.contains(kind) ? kind : 'EXP';
    return SvgPicture.asset('assets/art/parivar/reward-${k.toLowerCase()}.svg', width: size, height: size);
  }
}

/// A Family Treasure chest by tier (NORMAL, ADVANCED, RARE, SUPER), shut or open.
class ChestArt extends StatelessWidget {
  final String tier;
  final double size;
  final bool open;
  const ChestArt({super.key, required this.tier, this.size = 54, this.open = false});

  static const _tiers = {'NORMAL', 'ADVANCED', 'RARE', 'SUPER'};

  @override
  Widget build(BuildContext context) {
    final t = _tiers.contains(tier) ? tier.toLowerCase() : 'normal';
    return SizedBox(width: size, height: size * .9, child: SvgPicture.asset('assets/art/parivar/chest-$t${open ? '-open' : ''}.svg', fit: BoxFit.contain));
  }
}

/* ---------------- frames and sign badge ---------------- */

const frameOrder = ['wood', 'bronze', 'silver', 'gold', 'ruby', 'diamond', 'royal'];

class _Tier {
  final String name;
  final Color a, b, glow;
  final int wings;
  final Color? gem;
  final bool crown;
  const _Tier(this.name, this.a, this.b, this.wings, this.glow, {this.gem, this.crown = false});
}

const _frames = {
  'wood': _Tier('Lakdi', Color(0xFFB98A5A), Color(0xFF6B4A2B), 0, Colors.transparent),
  'bronze': _Tier('Kaansa', Color(0xFFF0B27A), Color(0xFFA45C26), 0, Color(0x40F0B27A)),
  'silver': _Tier('Chaandi', Color(0xFFF4F6FB), Color(0xFF98A2B8), 1, Color(0x59C8D2EB)),
  'gold': _Tier('Sona', Color(0xFFFFE28F), Color(0xFFD49A2A), 2, Color(0x73FFC85A)),
  'ruby': _Tier('Manik', Color(0xFFFF9AA8), Color(0xFFC2183A), 2, Color(0x80FF4664), gem: Color(0xFFFF3B5C)),
  'diamond': _Tier('Heera', Color(0xFFD9F7FF), Color(0xFF4AA8E8), 3, Color(0x996EC8FF), gem: Color(0xFF7FE3FF)),
  'royal': _Tier('Shahi', Color(0xFFFFEAB0), Color(0xFFB9803A), 3, Color(0xB3FFC86E), gem: Color(0xFFB07BFF), crown: true),
};

String frameKey(String? v) => frameOrder.contains(v) ? v! : 'wood';

String _c(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// A picture with the level frame around it (ParivarFrames.tsx FramedPicture).
class FramedPicture extends StatelessWidget {
  final String? frame;
  final double size, radius;
  final Widget child;
  const FramedPicture({super.key, this.frame, required this.size, this.radius = .3, required this.child});

  @override
  Widget build(BuildContext context) {
    final key = frameKey(frame);
    final t = _frames[key]!;
    final rank = frameOrder.indexOf(key);
    final pad = (size * (0.04 + rank * 0.006)).roundToDouble().clamp(2.0, 99.0);
    final r = size * radius;
    final wingScale = (size / 84) * (0.55 + t.wings * 0.18);
    final wing =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 28 24"><defs><linearGradient id="w" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${_c(t.a)}"/><stop offset="1" stop-color="${_c(t.b)}"/></linearGradient></defs><path d="M28 12 C22 2, 10 0, 1 6 C8 6, 12 8, 14 11 C8 10, 4 12, 1 16 C8 17, 13 16, 16 14 C12 17, 10 20, 9 23 C17 22, 24 19, 28 12Z" fill="url(#w)"/></svg>';
    final total = size + pad * 2;
    return SizedBox(
      width: total,
      height: total,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(r + pad),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [t.a, t.b, t.a], stops: const [0, .55, 1]),
              boxShadow: t.glow == Colors.transparent ? null : [BoxShadow(color: t.glow, blurRadius: 8.0 + rank * 3)],
            ),
          ),
        ),
        Positioned(
          left: pad,
          top: pad,
          width: size,
          height: size,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(r), boxShadow: const [BoxShadow(color: Color(0x73000000), spreadRadius: 1.5)]),
            child: child,
          ),
        ),
        if (t.wings > 0) ...[
          Positioned(left: -size * .2, top: total / 2 - 12 * wingScale, child: SvgPicture.string(wing, width: 28 * wingScale, height: 24 * wingScale)),
          Positioned(
            right: -size * .2,
            top: total / 2 - 12 * wingScale,
            child: Transform.flip(flipX: true, child: SvgPicture.string(wing, width: 28 * wingScale, height: 24 * wingScale)),
          ),
        ],
        if (t.gem != null)
          Positioned(
            left: total / 2 - size * .07,
            top: -size * .05,
            child: Transform.rotate(
              angle: .785,
              child: Container(
                width: size * .14,
                height: size * .14,
                decoration: BoxDecoration(color: t.gem, borderRadius: BorderRadius.circular(3), boxShadow: [BoxShadow(color: t.gem!, blurRadius: 8)]),
              ),
            ),
          ),
        if (t.crown)
          Positioned(
            left: 0,
            right: 0,
            top: -size * .3,
            child: Text('👑', textAlign: TextAlign.center, style: TextStyle(fontSize: size * .3, shadows: const [Shadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 2))])),
          ),
      ]),
    );
  }
}

/// The Parivar's picture: its logo, or its emblem on its colour, inside the level frame.
class PvEmblem extends StatelessWidget {
  final String emblem, color;
  final String? logoUrl, frame;
  final double size;
  const PvEmblem({super.key, required this.emblem, required this.color, this.logoUrl, this.frame, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final c = pvHex(color);
    final fallback = Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF1C1B22),
        gradient: RadialGradient(center: const Alignment(-.4, -.5), radius: 1, colors: [c.withValues(alpha: .67), c.withValues(alpha: .2)], stops: const [0, .7]),
      ),
      child: Text(emblem, style: TextStyle(fontSize: size * .52, height: 1)),
    );
    return FramedPicture(
      frame: frame,
      size: size,
      child: logoUrl != null ? Image.network(logoUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback) : fallback,
    );
  }
}

class _SignArt {
  final String src;
  final double ar;
  final List<double> plate;
  final List<Color> fill;
  final Color stroke, glow;
  const _SignArt(this.src, this.ar, this.plate, this.fill, this.stroke, this.glow);
}

const _signs = {
  'wood': _SignArt('sign-1', 2.701, [.4319, .9556, .4085, .7454], [Color(0xFFFFFFFF), Color(0xFFE9EDF3), Color(0xFF9AA3B2)], Color(0xFF1D2230), Color(0x59DCE4F0)),
  'bronze': _SignArt('sign-2', 2.701, [.4314, .955, .4085, .7454], [Color(0xFFFFFFFF), Color(0xFFE3F1FF), Color(0xFF8FC4FF)], Color(0xFF0A2350), Color(0x665AAAFF)),
  'silver': _SignArt('sign-3', 2.6979, [.4272, .9471, .405, .7392], [Color(0xFFFFFFFF), Color(0xFFF1E6FF), Color(0xFFC9A3FF)], Color(0xFF2E0C5A), Color(0x73B07BFF)),
  'gold': _SignArt('sign-4', 2.7195, [.4328, .9499, .4062, .7413], [Color(0xFFFFFFFF), Color(0xFFFFE6F0), Color(0xFFFF9CC2)], Color(0xFF4A0A24), Color(0x73FF5C96)),
  'ruby': _SignArt('sign-5', 2.7489, [.4389, .956, .4062, .7413], [Color(0xFFFFF6C8), Color(0xFFFFD45A), Color(0xFFD98F1A)], Color(0xFF3A1C02), Color(0x80FFBE46)),
  'diamond': _SignArt('sign-6', 2.8407, [.4748, .9478, .4011, .732], [Color(0xFFFFFFFF), Color(0xFFE6F8FF), Color(0xFF8FDCFF)], Color(0xFF06244A), Color(0x8C6EC8FF)),
  'royal': _SignArt('sign-7', 2.9088, [.4842, .9483, .41, .73], [Color(0xFFFFF6C8), Color(0xFFFFD45A), Color(0xFFD98F1A)], Color(0xFF3A0606), Color(0x8CFF783C)),
};

/// The Parivar sign on its level badge: a winged crest with the sign written on the name plate.
class SignBadge extends StatelessWidget {
  final String sign;
  final String? frame;
  final double height;
  const SignBadge({super.key, required this.sign, this.frame, this.height = 40});

  @override
  Widget build(BuildContext context) {
    if (sign.isEmpty) return const SizedBox.shrink();
    final art = _signs[frameKey(frame)]!;
    final w = height * art.ar;
    final p = art.plate;
    final x0 = (p[0] + .008) * w, x1 = (p[1] - .03) * w, y0 = p[2] * height, y1 = p[3] * height;
    return Container(
      width: w,
      height: height,
      decoration: BoxDecoration(boxShadow: [BoxShadow(color: art.glow, blurRadius: height < 36 ? 3 : 6)], shape: BoxShape.rectangle),
      child: Stack(children: [
        Positioned.fill(child: Image.asset('assets/art/parivar/${art.src}.webp', fit: BoxFit.fill)),
        Positioned(
          left: x0,
          top: y0,
          width: x1 - x0,
          height: y1 - y0,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ShaderMask(
              shaderCallback: (r) => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: art.fill).createShader(r),
              child: Text(
                sign.toUpperCase(),
                style: TextStyle(
                  fontSize: (y1 - y0) * .86,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.1,
                  letterSpacing: (y1 - y0) * .017,
                  shadows: [Shadow(color: art.stroke, blurRadius: 1.5, offset: const Offset(0, 1))],
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/* ---------------- headings, bands, pills ---------------- */

const _leaf =
    '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="18" viewBox="0 0 16 18"><path d="M8 1.5C12.6 3 14.4 8.2 8 14.2 1.6 8.2 3.4 3 8 1.5Z" fill="#e7bc72" stroke="#b9803a" stroke-width="0.9"/><path d="M8 3.4c-.3 3.4-.2 6.9.1 10.6M8 6.4 5.9 4.9M8.1 9.2l2.3-1.6" stroke="#8a5412" stroke-width="0.8" stroke-linecap="round" fill="none"/><path d="M8.1 14.2c.1 1 .5 1.7 1.2 2.2" stroke="#b9803a" stroke-width="0.9" stroke-linecap="round" fill="none"/></svg>';
const _ink =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 6" preserveAspectRatio="none"><path d="M1 3.8C14 2.2 23 4.6 37 3.1S63 1.9 76 3.6 92 3.9 99 2.4" stroke="#e7bc72" stroke-opacity="0.55" stroke-width="1.6" stroke-linecap="round" fill="none"/></svg>';

/// A section heading with a little peepal-leaf mark and a pen-drawn underline.
class PvSectionTitle extends StatelessWidget {
  final String text;
  const PvSectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) => IntrinsicWidth(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Stack(clipBehavior: Clip.none, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              SvgPicture.string(_leaf, width: 16, height: 18),
              const SizedBox(width: 6),
              Text(text, style: display(17, weight: FontWeight.w800)),
            ]),
            Positioned(left: 20, right: 4, bottom: -6, height: 5, child: SvgPicture.string(_ink, fit: BoxFit.fill)),
          ]),
        ),
      );
}

const _band =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 360 12" preserveAspectRatio="none"><path d="M14 6.6C60 5.2 104 7.3 150 5.9M210 6.2c44-1.3 92 .9 136-.6" stroke="#e7bc72" stroke-opacity="0.32" stroke-width="1.1" stroke-linecap="round" stroke-dasharray="1 0 7 3" fill="none"/></svg>';
const _diya =
    '<svg xmlns="http://www.w3.org/2000/svg" width="30" height="16" viewBox="0 0 30 16"><path d="M15 1.6c1.6 2.2 2.4 3.6 0 6.1-2.4-2.5-1.6-3.9 0-6.1Z" fill="#ffb347"/><path d="M4 9c3.2 4.6 18.8 4.6 22 0-3.4 1.2-18.6 1.2-22 0Z" fill="#d9a84f" stroke="#8a5412" stroke-width="0.7"/></svg>';

/// The divider between Profile sections: a hand-inked rule with a little diya in the middle.
class PvBand extends StatelessWidget {
  const PvBand({super.key});

  @override
  Widget build(BuildContext context) => Container(
        height: 24,
        margin: const EdgeInsets.symmetric(vertical: 24),
        color: Colors.black.withValues(alpha: .25),
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(child: Center(child: SizedBox(height: 12, width: double.infinity, child: SvgPicture.string(_band, fit: BoxFit.fill)))),
          SvgPicture.string(_diya, width: 30, height: 16),
        ]),
      );
}

const _rolePill = {
  'LEADER': [Color(0xFFFF6B8A), Color(0xFFFF8FA8)],
  'DEPUTY': [Color(0xFF3A8DFF), Color(0xFF5FB7FF)],
  'ADMIN': [Color(0xFF2FBF86), Color(0xFF58D6A2)],
};

class RolePill extends StatelessWidget {
  final String role;
  final String? label;
  final double size;
  const RolePill(this.role, {super.key, this.label, this.size = 11});

  @override
  Widget build(BuildContext context) {
    final c = _rolePill[role];
    if (c == null) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.symmetric(horizontal: size * .8, vertical: size * .15),
      decoration: BoxDecoration(gradient: LinearGradient(colors: c), borderRadius: BorderRadius.circular(6)),
      child: Text(label ?? const {'LEADER': 'Mukhiya', 'DEPUTY': 'Up-Mukhiya', 'ADMIN': 'Sahayak'}[role]!, style: body(size, weight: FontWeight.w700, color: Colors.white)),
    );
  }
}

/// A member's picture, or their first letter.
class PvAvatar extends StatelessWidget {
  final String name;
  final String? url;
  final double size;
  const PvAvatar({super.key, required this.name, this.url, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final letter = Container(
      alignment: Alignment.center,
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A2A3A), Color(0xFF2A1520)])),
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: body(size * .4, weight: FontWeight.w700, color: P.gold)),
    );
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.gold.withValues(alpha: .35))),
      child: url != null ? Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => letter) : letter,
    );
  }
}

/// The gold pill button used across the Parivar screens.
class PvGoldButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final double height, fontSize;
  const PvGoldButton(this.label, {super.key, this.onTap, this.height = 48, this.fontSize = 15});

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? .5 : 1,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: height,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFC9954A)]),
            ),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(fontSize, weight: FontWeight.w800, color: P.onGold)),
          ),
        ),
      );
}

/// A small round "+" in gold.
class PvPlus extends StatelessWidget {
  final VoidCallback onTap;
  final double size;
  const PvPlus({super.key, required this.onTap, this.size = 24});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE08A), Color(0xFFF2B52E)]),
            boxShadow: [BoxShadow(color: Color(0x73F2B52E), blurRadius: 6, offset: Offset(0, 2))],
          ),
          child: Icon(Icons.add_rounded, size: size * .7, color: const Color(0xFF7A4A10)),
        ),
      );
}

/// The frame's name (Lakdi, Kaansa, ... Shahi).
String frameName(String? v) => _frames[frameKey(v)]!.name;
