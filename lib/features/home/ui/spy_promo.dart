/// Home: the featured card for Spy in the Village, at the very top (components/home/SpyPromo.tsx). A gold-framed
/// night chaupal: four villagers in a line, one of them a shadow with glowing eyes, and Jasoos Chacha sweeping his
/// magnifier over them.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/features/games/spy/spy_art.dart';
import 'package:panchayat/features/games/spy/spy_home.dart';
import 'package:panchayat/features/games/spy/spy_parts.dart' show Press, spyFont;
import 'package:panchayat/features/games/ui/games_hub_screen.dart' show rememberPlayed;

const _out = '#1a0b12';

String _villager(double x, String kind) {
  if (kind == 'spy') {
    return '<g transform="translate($x 0)">'
        '<path d="M-26 120 Q-27 78 0 76 Q27 78 26 120Z" fill="#0b0f1f" stroke="#2a3560" stroke-width="2"/>'
        '<circle cx="0" cy="56" r="21" fill="#0b0f1f" stroke="#2a3560" stroke-width="2"/>'
        '<ellipse cx="0" cy="40" rx="30" ry="6" fill="#05070f" stroke="#2a3560" stroke-width="2"/>'
        '<path d="M-17 39 Q-16 18 0 18 Q16 18 17 39Z" fill="#05070f" stroke="#2a3560" stroke-width="2"/>'
        '<rect x="-16" y="32" width="32" height="5" fill="#c0262d"/>'
        '<ellipse cx="-8" cy="56" rx="9" ry="6" fill="#ff3b3b" opacity="0.35"/><ellipse cx="8" cy="56" rx="9" ry="6" fill="#ff3b3b" opacity="0.35"/>'
        '<ellipse cx="-8" cy="56" rx="5" ry="3" fill="#ff3b3b"/><ellipse cx="8" cy="56" rx="5" ry="3" fill="#ff3b3b"/>'
        '<path d="M-5 4 C-5 -3 5 -3 5 4 C5 8 0 8 0 12" stroke="#5a2a06" stroke-width="5" fill="none" stroke-linecap="round"/>'
        '<path d="M-5 4 C-5 -3 5 -3 5 4 C5 8 0 8 0 12" stroke="#ffd24a" stroke-width="3" fill="none" stroke-linecap="round"/>'
        '<circle cx="0" cy="17" r="2.4" fill="#ffd24a"/></g>';
  }
  final cloth = kind == 'pagdi' ? '#2f9e5b' : (kind == 'dupatta' ? '#e0457b' : '#3a7bd5');
  final head = switch (kind) {
    'pagdi' => '<path d="M-22 50 Q-24 28 0 26 Q24 28 22 50 Q0 40 -22 50Z" fill="#ff8a1f"/><path d="M-20 44 Q0 34 20 44" fill="none" stroke="#c25e00"/>'
        '<path d="M-10 68 Q0 64 10 68" fill="#2a1a10"/>',
    'dupatta' => '<path d="M-24 64 Q-28 30 0 30 Q28 30 24 64 Q22 44 0 40 Q-22 44 -24 64Z" fill="#2b1830"/>'
        '<path d="M-28 70 Q-30 30 0 26 Q30 30 28 70 L22 66 Q24 38 0 34 Q-24 38 -22 66Z" fill="#ff5fa2" opacity="0.85"/><circle cx="0" cy="46" r="2.4" fill="#d8352a" stroke="none"/>',
    _ => '<path d="M-21 48 Q-20 30 0 30 Q20 30 21 48Z" fill="#f4efe2"/><path d="M-21 48 L21 48"/>',
  };
  return '<g transform="translate($x 0)" stroke="$_out" stroke-width="2.5" stroke-linejoin="round">'
      '<path d="M-26 120 Q-27 78 0 76 Q27 78 26 120Z" fill="$cloth"/><path d="M-10 78 Q0 88 10 78" fill="none"/>'
      '<circle cx="0" cy="56" r="21" fill="#e7a46a"/>$head'
      '<circle cx="-7" cy="57" r="2.6" fill="$_out" stroke="none"/><circle cx="7" cy="57" r="2.6" fill="$_out" stroke="none"/>'
      '<path d="M-6 66 Q0 70 6 66" fill="none" stroke-width="2"/></g>';
}

final _lineUp = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 -6 260 130">'
    '${_villager(36, 'pagdi')}${_villager(98, 'dupatta')}${_villager(160, 'spy')}${_villager(222, 'cap')}</svg>';

const _corner = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 40">'
    '<path d="M4 36 V12 Q4 4 12 4 H36" fill="none" stroke="#ffe08a" stroke-width="3.5" stroke-linecap="round"/>'
    '<path d="M10 30 V16 Q10 10 16 10 H30" fill="none" stroke="#c98a1e" stroke-width="2" stroke-linecap="round"/>'
    '<circle cx="6" cy="6" r="4" fill="#ffd24a" stroke="#7a4a08" stroke-width="1.5"/></svg>';

class SpyPromo extends StatefulWidget {
  const SpyPromo({super.key});
  @override
  State<SpyPromo> createState() => _SpyPromoState();
}

class _SpyPromoState extends State<SpyPromo> with SingleTickerProviderStateMixin {
  // One 6 s loop drives the frame, the spotlight, Chacha's sway and the Hot badge
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _open() {
    rememberPlayed('spy');
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const SpyScreen()));
  }

  Widget _chip(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: spyFont(10, weight: FontWeight.w900, color: fg, height: 1.3)),
      );

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Featured game: Spy in the Village',
        button: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Press(
            scale: .98,
            onTap: _open,
            child: Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), boxShadow: const [BoxShadow(color: Color(0x8CFF7828), blurRadius: 26, spreadRadius: 2)]),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: Stack(children: [
                  // gold frame: a turning gradient border
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _c,
                      builder: (context, _) => DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: SweepGradient(
                            transform: GradientRotation(_c.value * 2 * math.pi),
                            colors: const [Color(0xFF7A4A08), Color(0xFFFFE08A), Color(0xFFC98A1E), Color(0xFFFFF6CF), Color(0xFF7A4A08), Color(0xFFFFD24A), Color(0xFF7A4A08)],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(3),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(27),
                      child: SizedBox(
                        height: 212,
                        child: Stack(children: [
                          const Positioned.fill(child: ChaupalBackdrop(dim: .25)),
                          const Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xF207112B), Color(0x9907112B), Colors.transparent])),
                            ),
                          ),
                          const Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 106,
                            child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0x8C000000), Colors.transparent]))),
                          ),
                          // line-up across the bottom right, with a spotlight sweeping along it
                          Positioned(
                            right: 70,
                            bottom: 0,
                            width: 200,
                            height: 104,
                            child: Stack(children: [
                              AnimatedBuilder(
                                animation: _c,
                                builder: (context, _) {
                                  final p = (1 - math.cos(_c.value * 2 * math.pi)) / 2;
                                  final cx = (40 + 180 * p) / 260 * 200;
                                  return Positioned(
                                    left: cx - 31,
                                    top: 4,
                                    width: 62,
                                    height: 96,
                                    child: const DecoratedBox(
                                      decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0x8CFFF3C4), Color(0x00FFF3C4)])),
                                    ),
                                  );
                                },
                              ),
                              Positioned.fill(child: Opacity(opacity: .95, child: SvgPicture.string(_lineUp))),
                            ]),
                          ),
                          Positioned(
                            right: -8,
                            bottom: -12,
                            child: AnimatedBuilder(
                              animation: _c,
                              builder: (context, child) {
                                final s = math.sin(_c.value * 4 * math.pi);
                                return Transform.translate(offset: Offset(0, -1.5 + 1.5 * -s.abs()), child: Transform.rotate(angle: 3 * s * math.pi / 180, child: child));
                              },
                              child: const JasoosChacha(size: 118),
                            ),
                          ),
                          Positioned(
                            left: 16,
                            top: 16,
                            right: 120,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                AnimatedBuilder(
                                  animation: _c,
                                  builder: (context, child) => Transform.scale(scale: 1 + .1 * math.sin((_c.value * 6 / 1.1 % 1) * math.pi), child: child),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(99),
                                      gradient: const LinearGradient(colors: [Color(0xFFFF3B3B), Color(0xFFFF8A1F)]),
                                      boxShadow: const [BoxShadow(color: Color(0xCCFF5028), blurRadius: 12)],
                                    ),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      const Icon(LucideIcons.flame, size: 12, color: Colors.white),
                                      const SizedBox(width: 3),
                                      Text('HOT', style: spyFont(10, weight: FontWeight.w900, height: 1.3)),
                                    ]),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _chip('NEW', const Color(0xFFC6FF3D), const Color(0xFF14210A)),
                                const SizedBox(width: 6),
                                _chip('4–8 players', Colors.black.withValues(alpha: .45), Colors.white),
                              ]),
                              const SizedBox(height: 8),
                              Text('SPY IN THE', style: spyFont(13, weight: FontWeight.w900, color: const Color(0xFFFFE08A), height: 1).copyWith(letterSpacing: 3.2)),
                              ShaderMask(
                                blendMode: BlendMode.srcIn,
                                shaderCallback: (b) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF6CF), Color(0xFFFFD24A), Color(0xFFFF8A1F)]).createShader(b),
                                child: Text('VILLAGE',
                                    style: spyFont(34, weight: FontWeight.w900, height: 1.05, shadows: const [Shadow(color: Color(0xFF5A2A06), offset: Offset(0, 3))]).copyWith(fontStyle: FontStyle.italic)),
                              ),
                              const SizedBox(height: 4),
                              Row(children: [
                                const Icon(LucideIcons.search, size: 14, color: Color(0xFFFFD24A)),
                                const SizedBox(width: 4),
                                Flexible(child: Text('Ek word, ek jasoos. Pakad sakoge?', maxLines: 1, overflow: TextOverflow.ellipsis, style: spyFont(12, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .85)))),
                              ]),
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE08A), Color(0xFFFF9A1F)]),
                                  boxShadow: const [BoxShadow(color: Color(0xFFA35400), offset: Offset(0, 4))],
                                ),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  const Icon(LucideIcons.play, size: 16, color: Color(0xFF4A2200)),
                                  const SizedBox(width: 6),
                                  Text('ABHI KHELO', style: spyFont(13, weight: FontWeight.w900, color: const Color(0xFF4A2200), height: 1.2)),
                                ]),
                              ),
                            ]),
                          ),
                          for (final (l, t, turns) in const [(true, true, 0), (false, true, 1), (false, false, 2), (true, false, 3)])
                            Positioned(
                              left: l ? 4 : null,
                              right: l ? null : 4,
                              top: t ? 4 : null,
                              bottom: t ? null : 4,
                              child: IgnorePointer(child: RotatedBox(quarterTurns: turns, child: SvgPicture.string(_corner, width: 36, height: 36))),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}
