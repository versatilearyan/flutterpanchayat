/// My stats (components/profile/StatsScreen.tsx + StatsCards.tsx): followers, following, gifts, guard and BFF from the
/// server, your Active Level from GET /users/me/stats, the ways to earn EXP, and your Charm ladder.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/profile/data/charm_ladder.dart';
import 'package:panchayat/features/profile/data/users_api.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/badges.dart' as badges;
import 'package:panchayat/shared/widgets/kit.dart';

const _expSources = [
  ('game', 'Game wins', '20 EXP per game won', 400),
  ('voice', 'Voice rooms', 'On mic 4 EXP/min, listening 1 EXP/min. Halves after 10 min, quarters after 30 min', 120),
  ('task', 'Daily tasks', '50 EXP per task claimed', 250),
  ('friend', 'Adding friends', '10 EXP per new friend', 50),
  ('purchase', 'Coin packs', '10,000+ coins in one pack: 5,000–10,000 EXP instantly', null),
];

/// The ladder from badges.dart (one source) someone's level is on: name, level number, points needed.
List<(String, int, int)> charmTiersOf(bool? legacy) => [
      for (final t in badges.charmTiersFor(legacy)) (t.name, t.rank, t.min),
    ];

String _count(num? n) {
  if (n == null) return '–';
  if (n >= 10000000) return '${(n / 10000000).toStringAsFixed(1)}Cr';
  if (n >= 100000) return '${(n / 100000).toStringAsFixed(1)}L';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

String _points(int n) => n >= 1000000 ? '${n ~/ 1000000}M' : n >= 1000 ? '${n ~/ 1000}K' : '$n';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  UserStats? _stats;
  int? _followers, _following, _gifts, _guard, _bff;
  bool _showExp = true;
  /// What each EXP source gave today, from GET /users/me/level (as the web's syncLevel).
  Map<String, int> _today = const {};

  @override
  void initState() {
    super.initState();
    // Fresh badge pictures from Admin > Charm levels each time Stats opens
    unawaited(CharmLadder.refresh());
    getMyStats().then((s) => mounted ? setState(() => _stats = s) : null).catchError((_) => null);
    Future<void> grab(String path, void Function(Map<String, dynamic> d) use) async {
      try {
        final raw = await Api.instance.call(path, auth: true, forbiddenIsAccess: true);
        if (mounted) setState(() => use(obj(raw) ?? {'_list': raw}));
      } catch (_) {}
    }

    grab('/api/v1/friends?kind=friends', (d) => (_followers = numOf(d['followers'])?.toInt(), _following = numOf(d['followingCount'])?.toInt()));
    grab('/api/v1/gifts/received/me', (d) => _gifts = numOf(d['totalGifts'])?.toInt() ?? 0);
    grab('/api/v1/guard/me', (d) => _guard = numOf(d['total'])?.toInt() ?? 0);
    grab('/api/v1/tags/me', (d) => _bff = listOf(d['_list']).length);
    grab('/api/v1/users/me/level', (d) {
      final t = obj(d['today']) ?? const {};
      _today = {
        for (final k in const ['game', 'voice', 'task', 'friend', 'purchase'])
          if (numOf(obj(t[k])?['got']) case final n?) k: n.toInt(),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    final cells = [
      ('Followers', _count(_followers)),
      ('Following', _count(_following)),
      ('Gifts received', _count(_gifts)),
      ('Level', s == null ? '–' : '${s.level}'),
      ('Total guard', _count(_guard)),
      ('BFF', _bff == null ? '–' : '$_bff'),
    ];
    final pct = s == null || s.expToNext == 0 ? 0.0 : (s.expInLevel / s.expToNext).clamp(0.0, 1.0);
    return SubPage(
      title: 'My stats',
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
          child: Wrap(runSpacing: 12, children: [
            for (final (k, v) in cells)
              FractionallySizedBox(
                widthFactor: 1 / 3,
                child: Column(children: [
                  Text(v, style: display(17, weight: FontWeight.w700)),
                  Text(k, style: body(10.5, color: P.muted)),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 16),
        // Active Level
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('Active Level ${s?.level ?? '–'}', style: body(12.5, weight: FontWeight.w600)),
              const Spacer(),
              Text(s == null ? '' : '${inr(s.expInLevel)} / ${inr(s.expToNext)} EXP', style: body(12.5, color: P.muted)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Container(
                height: 8,
                color: P.cream.withValues(alpha: .1),
                alignment: Alignment.centerLeft,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: pct),
                  duration: const Duration(milliseconds: 800),
                  curve: Curves.easeOut,
                  builder: (_, v, _) => FractionallySizedBox(
                    widthFactor: v,
                    child: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: [P.coral, P.gold]), borderRadius: BorderRadius.circular(99))),
                  ),
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _showExp = !_showExp),
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(children: [
                  Text('How to earn EXP today', style: body(11.5, weight: FontWeight.w600, color: P.muted)),
                  const Spacer(),
                  AnimatedRotation(turns: _showExp ? .25 : 0, duration: const Duration(milliseconds: 180), child: Icon(LucideIcons.chevronRight, size: 14, color: P.muted)),
                ]),
              ),
            ),
            if (_showExp)
              for (final (key, label, detail, cap) in _expSources)
                Builder(builder: (_) {
                  final got = _today[key] ?? 0;
                  return Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: P.cream.withValues(alpha: .04), borderRadius: BorderRadius.circular(12)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Text(label, style: body(12.5, weight: FontWeight.w600)),
                        const Spacer(),
                        Text(cap == null ? '+${inr(got)} today' : '$got/$cap today',
                            style: body(11.5, weight: FontWeight.w700, color: cap != null && got >= cap ? P.speak : P.gold)),
                      ]),
                      Text(detail, style: body(11, color: P.muted)),
                      if (cap != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: Container(
                              height: 4,
                              color: P.cream.withValues(alpha: .1),
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(widthFactor: (got / cap).clamp(0.0, 1.0), child: Container(color: P.gold.withValues(alpha: .7))),
                            ),
                          ),
                        ),
                    ]),
                  );
                }),
          ]),
        ),
        const SizedBox(height: 12),
        CharmCard(points: s?.charmPoints, legacy: s?.charmLegacy),
      ]),
    );
  }
}

/// Tapping someone's charm badge (the web's Charm sheet): their points, progress and every level.
Future<void> openCharmSheet(BuildContext context, {required int points, bool? legacy}) => openSheet<void>(
  context,
  title: 'Charm',
  builder: (_) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
    child: CharmCard(points: points, legacy: legacy),
  ),
);

/// Charm: points from gifts received and the Star / Diamond / Crown ladder.
class CharmCard extends StatelessWidget {
  final int? points;
  final bool? legacy;
  const CharmCard({super.key, this.points, this.legacy});

  @override
  Widget build(BuildContext context) {
    final p = points ?? 0;
    final charmTiers = charmTiersOf(legacy);
    final tierIdx = charmTiers.lastIndexWhere((t) => p >= t.$3);
    final tier = tierIdx < 0 ? null : charmTiers[tierIdx];
    final next = tierIdx + 1 < charmTiers.length ? charmTiers[tierIdx + 1] : null;
    final floor = tier?.$3 ?? 0;
    final progress = next == null ? 1.0 : ((p - floor) / (next.$3 - floor)).clamp(0.0, 1.0);
    final weekend = DateTime.now().weekday >= DateTime.saturday;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.surface2, P.surface2]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x4DB48BFF)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (tier != null) ...[badges.CharmIconArt(rank: tier.$2, size: 18), const SizedBox(width: 6)],
          Text('Charm${tier != null ? ' · ${tier.$1}' : ''}', style: body(12.5, weight: FontWeight.w600)),
          const Spacer(),
          if (weekend)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: P.pink.withValues(alpha: .2), borderRadius: BorderRadius.circular(99)),
              child: Text('Double Charm Day ×2', style: body(10.5, weight: FontWeight.w800, color: P.pink)),
            ),
        ]),
        const SizedBox(height: 4),
        Text.rich(TextSpan(children: [
          TextSpan(text: points == null ? '–' : inr(p), style: display(24, weight: FontWeight.w800)),
          TextSpan(text: ' points', style: body(12, weight: FontWeight.w600, color: P.muted)),
        ])),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: Container(
            height: 8,
            color: Colors.black.withValues(alpha: .35),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: progress,
              child: Container(decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFB48BFF), Color(0xFFFF8FA3)]), borderRadius: BorderRadius.circular(99))),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${next != null ? '${inr(next.$3 - p)} points to ${next.$1}' : 'Top charm icon reached'} · Charm only comes from gifts you receive: 5 coins = 1 point, and you also get 30% of each gift back as coins${weekend ? ' (2.5 coins today)' : ''}.',
          style: body(11, color: P.cream.withValues(alpha: .65), height: 1.4),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 6,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          childAspectRatio: .72,
          children: [
            for (final t in charmTiers)
              Opacity(
                opacity: p >= t.$3 ? 1 : .4,
                child: Container(
                  decoration: BoxDecoration(color: p >= t.$3 ? P.fg(.08) : Colors.transparent, borderRadius: BorderRadius.circular(8)),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    SizedBox(height: 22, child: FittedBox(child: badges.CharmLevelArt(rank: t.$2, size: 22, legacy: legacy))),
                    const SizedBox(height: 2),
                    FittedBox(child: Text(t.$1, style: body(9.5, weight: FontWeight.w700))),
                    Text(_points(t.$3), style: body(8.5, color: P.cream.withValues(alpha: .55))),
                  ]),
                ),
              ),
          ],
        ),
      ]),
    );
  }
}
