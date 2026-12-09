/// Room level badges and the room level page (components/rooms/RoomLevel.tsx), and charm level badges
/// (components/ui/CharmBadge.tsx, lib/app/progress.ts).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

/* ======================= room level ======================= */

/// lib/app/levels.ts ROOM_LEVEL_TABLE.
const roomLevelTable = [
  (level: 1, exp: 0, members: 1000, admins: 3, coOwners: 0, background: ''),
  (level: 2, exp: 8000, members: 2000, admins: 4, coOwners: 0, background: ''),
  (level: 3, exp: 30000, members: 3000, admins: 5, coOwners: 0, background: 'Club'),
  (level: 4, exp: 100000, members: 5000, admins: 6, coOwners: 0, background: ''),
  (level: 5, exp: 300000, members: 7000, admins: 7, coOwners: 1, background: 'Diamonden Party'),
  (level: 6, exp: 800000, members: 10000, admins: 8, coOwners: 1, background: ''),
  (level: 7, exp: 2000000, members: 20000, admins: 9, coOwners: 1, background: 'Stars of a different world'),
  (level: 8, exp: 4800000, members: 30000, admins: 10, coOwners: 2, background: ''),
  (level: 9, exp: 11000000, members: 40000, admins: 12, coOwners: 2, background: 'Future City'),
  (level: 10, exp: 24000000, members: 50000, admins: 15, coOwners: 2, background: 'Custom background'),
];

/// Room tier names, two levels each ("Levels of Advanced Voice Room").
const roomTiers = ['Basic', 'Basic', 'Advanced', 'Advanced', 'Elite', 'Elite', 'Royal', 'Royal', 'Legend', 'Legend'];

/// Room level 1 to 10 from its EXP.
int roomLevelOf(num? exp) {
  final e = (exp ?? 0).toInt();
  var l = 1;
  for (final r in roomLevelTable) {
    if (e >= r.exp) l = r.level;
  }
  return l;
}

/// lib/app/levels.ts formatPoints: 9,999 · 12K · 1.5M · 24M.
String formatPointsShort(num n) {
  if (n >= 1000000) {
    final s = (n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1);
    return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}M';
  }
  if (n >= 10000) return '${(n / 1000).round()}K';
  return fmtIn(n);
}

/// The room level badge artwork for levels 1 to 10.
class RoomLevelBadge extends StatelessWidget {
  final int level;
  final double size;
  const RoomLevelBadge({super.key, required this.level, this.size = 40});

  @override
  Widget build(BuildContext context) => Image.asset('assets/art/room-level/${level.clamp(1, 10)}.png', width: size, height: size, fit: BoxFit.contain, semanticLabel: 'Room level ${level.clamp(1, 10)}');
}

class RoomLevelInfo {
  final int exp, level, members, admins, coOwners;
  final int? nextExp;
  final bool locked;
  final ({int voice, int voiceCap, int gift, int giftCap, int total, int totalCap}) today;
  const RoomLevelInfo({required this.exp, required this.level, required this.nextExp, required this.members, required this.admins, required this.coOwners, required this.locked, required this.today});
}

Future<RoomLevelInfo> getRoomLevel(String roomId) async {
  final d = await Api.instance.call('/api/v1/voice-rooms/${Uri.encodeComponent(roomId)}/level', auth: true, forbiddenIsAccess: true);
  final m = d is Map ? d : const {};
  final t = m['today'] is Map ? m['today'] as Map : const {};
  int n(dynamic v) => v is num && v.isFinite ? v.toInt() : 0;
  return RoomLevelInfo(
    exp: n(m['exp']),
    level: n(m['level']) == 0 ? 1 : n(m['level']),
    nextExp: m['nextExp'] == null ? null : n(m['nextExp']),
    members: n(m['members']),
    admins: n(m['admins']),
    coOwners: n(m['coOwners']),
    locked: m['locked'] == true,
    today: (voice: n(t['voice']), voiceCap: n(t['voiceCap']), gift: n(t['gift']), giftCap: n(t['giftCap']), total: n(t['total']), totalCap: n(t['totalCap'])),
  );
}

const _ink = Color(0xFF1F1D3A);
const _blue = Color(0xFF2F9FD8);
const _grey = Color(0xFF8D8A9C);
const _barGradient = LinearGradient(colors: [Color(0xFF36C8E8), Color(0xFF2F8CF0)]);

/// Opens the room level page: "Levels of (tier) Voice Room", progress, Tasks Today and Level Explanation.
Future<void> openRoomLevel(BuildContext context, {required String roomId, num? exp}) => Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => RoomLevelScreen(roomId: roomId, exp: exp)),
    );

class RoomLevelScreen extends StatefulWidget {
  final String roomId;
  final num? exp;
  const RoomLevelScreen({super.key, required this.roomId, this.exp});
  @override
  State<RoomLevelScreen> createState() => _RoomLevelScreenState();
}

class _RoomLevelScreenState extends State<RoomLevelScreen> {
  String _tab = 'levels';
  RoomLevelInfo? _info;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    // Fresh numbers every minute while it stays open
    _t = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  Future<void> _load() async {
    try {
      final i = await getRoomLevel(widget.roomId);
      if (mounted) setState(() => _info = i);
    } catch (_) {}
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final exp = info?.exp ?? (widget.exp ?? 0).toInt();
    final level = info?.level ?? roomLevelOf(exp);
    final cur = roomLevelTable[level - 1];
    final next = level < 10 ? roomLevelTable[level] : null;
    final progress = next == null ? 1.0 : ((exp - cur.exp) / (next.exp - cur.exp)).clamp(0.0, 1.0);
    final tier = roomTiers[level - 1];
    final t = info?.today;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          SizedBox(
            height: 56,
            child: Stack(alignment: Alignment.center, children: [
              Positioned(left: 4, child: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(LucideIcons.chevronLeft, color: _ink, size: 26))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 52),
                child: Text('Levels of $tier Voice Room', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(18, weight: FontWeight.w700, color: _ink)),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
              // progress to the next level
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: BoxDecoration(color: const Color(0xFFE9FBFD), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFCDF1F6))),
                child: Column(children: [
                  Row(children: [
                    RoomLevelBadge(level: level, size: 46),
                    const SizedBox(width: 12),
                    Expanded(child: _Bar(value: progress, height: 10, track: const Color(0xFFCFEEF3))),
                    const SizedBox(width: 12),
                    if (next != null) RoomLevelBadge(level: next.level, size: 46),
                  ]),
                  const SizedBox(height: 8),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text('Lv$level', style: body(15, weight: FontWeight.w800, color: _ink)),
                    Text('$exp${next != null ? '/${next.exp}' : ''}', style: body(14, weight: FontWeight.w700, color: _blue)),
                    Text(next != null ? 'Lv${next.level}' : 'Max', style: body(15, weight: FontWeight.w800, color: _ink)),
                  ]),
                ]),
              ),
              const SizedBox(height: 24),
              // tabs
              Center(
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: const Color(0xFFF4F4F7), borderRadius: BorderRadius.circular(99)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final (k, label) in const [('tasks', 'Tasks Today'), ('levels', 'Level Explanation')])
                      GestureDetector(
                        onTap: () => setState(() => _tab = k),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                          decoration: BoxDecoration(
                            color: _tab == k ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: _tab == k ? const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))] : null,
                          ),
                          child: Text(label, style: body(15, weight: _tab == k ? FontWeight.w800 : FontWeight.w600, color: _tab == k ? _ink : _grey)),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 24),
              if (_tab == 'tasks') ...[
                _LightTask(title: 'Spend time in the room', rule: 'Every person in the room: 5 minutes = 5 EXP (double for VIP)', done: t?.voice ?? 0, cap: t?.voiceCap ?? 5000),
                const SizedBox(height: 12),
                _LightTask(title: 'Send gifts or red packets', rule: '10 coins = 1 EXP. Red packets count for the 10,000 and 50,000 ones', done: t?.gift ?? 0, cap: t?.giftCap ?? 50000),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: const Color(0xFFF7F7FA), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFECECF2))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text('EXP today', style: body(15, weight: FontWeight.w800, color: _ink)),
                      Text('${fmtIn(t?.total ?? 0)}/${fmtIn(t?.totalCap ?? 55000)}', style: body(13, weight: FontWeight.w700, color: _blue)),
                    ]),
                    const SizedBox(height: 8),
                    for (final line in [
                      '• A room can earn at most ${fmtIn(t?.totalCap ?? 55000)} EXP a day.',
                      '• A locked room (private, or with a password) earns no EXP${info?.locked == true ? ': this room is locked now.' : '.'}',
                      "• Gifts from a Bag don't count. The day changes at midnight (India time).",
                    ])
                      Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(line, style: body(12.5, color: _grey, height: 1.35))),
                  ]),
                ),
              ] else ...[
                for (final r in roomLevelTable)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: r.level == level ? const Color(0xFFE9FBFD) : const Color(0xFFF7F7FA),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: r.level == level ? const Color(0xFF9FE3EF) : const Color(0xFFECECF2)),
                      ),
                      child: Row(children: [
                        Opacity(opacity: r.level < level ? .7 : 1, child: RoomLevelBadge(level: r.level, size: 48)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Text('Lv${r.level}', style: body(15, weight: FontWeight.w800, color: _ink)),
                              const SizedBox(width: 8),
                              Text(r.exp > 0 ? '${formatPointsShort(r.exp)} EXP' : 'Start', style: body(12.5, weight: FontWeight.w700, color: _blue)),
                              if (r.level == level) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(99)),
                                  child: Text('Now', style: body(10, weight: FontWeight.w800, color: Colors.white)),
                                ),
                              ],
                            ]),
                            const SizedBox(height: 2),
                            Text(
                              '${r.members ~/ 1000}k members · ${r.admins} admins${r.coOwners > 0 ? ' · ${r.coOwners} co-owner${r.coOwners > 1 ? 's' : ''}' : ''}',
                              style: body(12, color: const Color(0xFF7D7A8C), height: 1.3),
                            ),
                            if (r.background.isNotEmpty)
                              Container(
                                margin: const EdgeInsets.only(top: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(color: const Color(0xFFF1E9FF), borderRadius: BorderRadius.circular(99)),
                                child: Text('🖼 ${r.background}', style: body(10.5, weight: FontWeight.w700, color: const Color(0xFF7B2FD8))),
                              ),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                const SizedBox(height: 6),
                Text('Co-owner is not available in family rooms (More Level Privileges to Come)', style: body(15, color: const Color(0xFFA5A3BD), height: 1.3)),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final double value, height;
  final Color track;
  const _Bar({required this.value, required this.height, required this.track});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: Container(
          height: height,
          color: track,
          alignment: Alignment.centerLeft,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOut,
            builder: (context, v, _) => FractionallySizedBox(widthFactor: v, child: Container(decoration: const BoxDecoration(gradient: _barGradient))),
          ),
        ),
      );
}

class _LightTask extends StatelessWidget {
  final String title, rule;
  final int done, cap;
  const _LightTask({required this.title, required this.rule, required this.done, required this.cap});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFECECF2)),
          boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 10, offset: Offset(0, 2))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: body(15, weight: FontWeight.w800, color: _ink))),
            Text('${fmtIn(done)}/${fmtIn(cap)}', style: body(13, weight: FontWeight.w700, color: _blue)),
          ]),
          const SizedBox(height: 8),
          _Bar(value: cap > 0 ? (done / cap).clamp(0.0, 1.0) : 0, height: 8, track: const Color(0xFFE8EEF5)),
          const SizedBox(height: 6),
          Text(rule, style: body(12, color: _grey)),
        ]),
      );
}

/* ======================= charm ======================= */

/// lib/app/progress.ts CHARM_TIERS, every milestone ×10 in the app (owner, 2026-12-06).
/// Mutable so a server-sent ladder can replace it: see [applyCharmLadder].
var charmTiers = [
  (name: 'Star 1', rank: 1, min: 10000),
  (name: 'Star 2', rank: 2, min: 40000),
  (name: 'Star 3', rank: 3, min: 120000),
  (name: 'Diamond 4', rank: 4, min: 300000),
  (name: 'Diamond 5', rank: 5, min: 800000),
  (name: 'Diamond 6', rank: 6, min: 1600000),
  (name: 'Crown 7', rank: 7, min: 3000000),
  (name: 'Crown 8', rank: 8, min: 5000000),
  (name: 'Crown 9', rank: 9, min: 10000000),
  (name: 'Crown 10', rank: 10, min: 20000000),
  (name: 'Crown 11', rank: 11, min: 35000000),
  (name: 'Crown 12', rank: 12, min: 60000000),
];

/// The original ladder (lib/app/progress.ts LEGACY_CHARM_TIERS). Everyone who joined before the admin ladder started
/// (the server says charmLegacy: true) keeps it for good, so their level never changes; also used whenever it isn't
/// known which ladder someone has (an older server).
const legacyCharmTiers = [
  (name: 'Star 1', rank: 1, min: 1000),
  (name: 'Star 2', rank: 2, min: 4000),
  (name: 'Star 3', rank: 3, min: 12000),
  (name: 'Diamond 4', rank: 4, min: 30000),
  (name: 'Diamond 5', rank: 5, min: 80000),
  (name: 'Diamond 6', rank: 6, min: 160000),
  (name: 'Crown 7', rank: 7, min: 300000),
  (name: 'Crown 8', rank: 8, min: 500000),
  (name: 'Crown 9', rank: 9, min: 1000000),
  (name: 'Crown 10', rank: 10, min: 2000000),
  (name: 'Crown 11', rank: 11, min: 3500000),
  (name: 'Crown 12', rank: 12, min: 6000000),
];

/// The ladder someone's level is on: [legacy] false = the admin one ([charmTiers]); true or not known = the original.
List<({String name, int rank, int min})> charmTiersFor(bool? legacy) => legacy == false ? charmTiers : legacyCharmTiers;

/// Width ÷ height of each level's badge art (public/charm/).
const _charmRatio = {1: 240 / 86, 2: 240 / 85, 3: 240 / 87, 4: 240 / 86, 5: 240 / 81, 6: 240 / 79, 7: 240 / 72, 8: 240 / 78, 9: 240 / 83, 10: 240 / 87, 11: 240 / 94, 12: 240 / 90};

/// The deep colour of each badge, for the outline of the numbers written on it.
const _charmDeep = {
  1: Color(0xFF7F8FD8),
  2: Color(0xFF12924A),
  3: Color(0xFF1F6FD6),
  4: Color(0xFF1643B5),
  5: Color(0xFF6526CC),
  6: Color(0xFF5544D6),
  7: Color(0xFFD3920A),
  8: Color(0xFFE0461A),
  9: Color(0xFFCC1758),
  10: Color(0xFFB0131C),
  11: Color(0xFF7A1FC4),
  12: Color(0xFFA8700F),
};

/// Pictures the admins uploaded for levels (Admin > Charm levels), by rank. A level without one uses the app's art.
Map<int, String> charmIcons = {};

/// Bumped when the ladder changes, so screens showing it can redraw.
final charmLadderVersion = ValueNotifier<int>(0);

/// Replaces the ladder with the server's (GET /api/v1/charm-levels): names, points needed and pictures, any number of
/// levels. Ignored unless the points rise level by level.
void applyCharmLadder(List<({String name, int min, String? iconUrl})> levels) {
  if (levels.isEmpty || levels.first.min <= 0) return;
  for (var i = 1; i < levels.length; i++) {
    if (levels[i].min <= levels[i - 1].min) return;
  }
  charmTiers = [for (var i = 0; i < levels.length; i++) (name: levels[i].name, rank: i + 1, min: levels[i].min)];
  charmIcons = {for (var i = 0; i < levels.length; i++) if (levels[i].iconUrl != null) i + 1: levels[i].iconUrl!};
  charmLadderVersion.value++;
}

/// The app's own art for a level: levels past 12 (added by the admins, with no picture) use Crown 12's.
int _artRank(int rank) => rank.clamp(1, 12);
Color _deepOf(int rank) => _charmDeep[_artRank(rank)] ?? const Color(0xFF7F8FD8);
double _ratioOf(int rank) => _charmRatio[_artRank(rank)] ?? 2.8;

/// An uploaded level picture at height [h] (its own width).
Widget _iconPic(String url, double h) => netImage(url, height: h, cacheHeight: (h * 4).round(), fit: BoxFit.contain, errorBuilder: (_, _, _) => SizedBox(height: h));

/// The charm level for these points, or null below the first level. [legacy]: see [charmTiersFor].
({String name, int rank, int min})? charmTierOf(num points, {bool? legacy}) {
  ({String name, int rank, int min})? t;
  for (final c in charmTiersFor(legacy)) {
    if (points >= c.min) t = c;
  }
  return t;
}

/// Someone's charm badge. With [showCount] (profiles and the room profile card) the charm count is written in the
/// badge's pill and the level number on its emblem; otherwise the level number is. Below Star 1 there's no badge:
/// with [showCount] just "(n) charm", elsewhere nothing.
class CharmBadge extends StatelessWidget {
  final int points;
  final bool showCount, large, light;

  /// The server's charmLegacy for this person: which ladder their level is on (null: not known, the original).
  final bool? legacy;
  const CharmBadge({super.key, required this.points, this.legacy, this.showCount = false, this.large = false, this.light = false});

  // Rebuilt when the ladder from the admin panel arrives or changes
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(valueListenable: charmLadderVersion, builder: (context, _, _) => _build(context));

  Widget _build(BuildContext context) {
    final reached = charmTierOf(points, legacy: legacy);
    // Below the first level: profiles and the room card still show the count inside the first level's badge (owner,
    // 2026-12-09: the badge, never a bare "12,55,279 charm"); elsewhere nothing yet
    if (reached == null && !showCount) return const SizedBox.shrink();
    final tier = reached ?? charmTiersFor(legacy).first;
    final deep = _deepOf(tier.rank);
    final ratio = _ratioOf(tier.rank);
    // The admins' uploaded picture for this level, on both ladders (the original one keeps its points, owner 2026-12-09)
    final icon = charmIcons[tier.rank];
    if (icon != null) {
      // The admins' own picture for this level, with the count after it on profiles
      final h = large ? 26.0 : (showCount ? 22.0 : 16.0);
      if (!showCount) return Tooltip(message: 'Charm ${tier.name}', child: _iconPic(icon, h));
      // The count written inside the uploaded badge, like the app's own art (owner, 2026-12-09)
      final count = points >= 1000000 ? '${(points / 1000000).toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')}M' : '$points';
      return Tooltip(
        message: 'Charm ${tier.name} · ${fmtIn(points)} points',
        child: _UploadedCount(url: icon, count: count, h: ((large ? 22 : 17) * 1.35).roundToDouble(), deep: deep),
      );
    }
    if (!showCount) {
      // The level number painted where the art's own number was (level 1 has its own picture)
      final h = large ? 22.0 : 16.0;
      if (tier.rank == 1) return Image.asset('assets/art/charm/1.png', height: h, width: h * ratio, fit: BoxFit.contain);
      return _art(tier.rank, h, ratio, '${tier.rank}', deep, left: .47, right: .09, size: h * .56, emblem: null);
    }
    final count = points >= 1000000 ? '${(points / 1000000).toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')}M' : '$points';
    final h = ((large ? 22 : 17) * 1.35).roundToDouble();
    final fs = h * (count.length > 5 ? .33 : count.length > 4 ? .38 : .44);
    return Tooltip(message: 'Charm ${tier.name} · ${fmtIn(points)} points', child: _art(tier.rank, h, ratio, count, deep, left: .46, right: .09, size: fs, emblem: tier.rank));
  }

  Widget _art(int rank, double h, double ratio, String text, Color deep, {required double left, required double right, required double size, int? emblem}) {
    final w = (h * ratio).roundToDouble();
    return SizedBox(
      width: w,
      height: h,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(child: Image.asset('assets/art/charm/${_artRank(rank)}-blank.png', fit: BoxFit.contain)),
        Positioned(
          left: w * left,
          right: w * right,
          top: 0,
          bottom: 0,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(text,
                  style: display(size, weight: FontWeight.w900, color: Colors.white, height: 1).copyWith(
                    fontStyle: FontStyle.italic,
                    shadows: [Shadow(color: deep, offset: const Offset(0, 1)), const Shadow(color: Color(0x99000000), blurRadius: 3, offset: Offset(0, 1))],
                  )),
            ),
          ),
        ),
        if (emblem != null)
          Positioned(
            left: h * .74,
            bottom: h * .02,
            child: Stack(children: [
              Text('$emblem',
                  style: display((h * .36).roundToDouble(), weight: FontWeight.w900, height: 1).copyWith(
                    fontStyle: FontStyle.italic,
                    foreground: Paint()
                      ..style = PaintingStyle.stroke
                      ..strokeWidth = (h / 11).clamp(2, 6)
                      ..color = deep,
                  )),
              Text('$emblem', style: display((h * .36).roundToDouble(), weight: FontWeight.w900, color: Colors.white, height: 1).copyWith(fontStyle: FontStyle.italic)),
            ]),
          ),
      ]),
    );
  }
}


/// A charm level's badge on its own (components/ui/CharmBadge.tsx CharmLevelArt): the level's art with its number
/// painted on (level 1 has its own picture). Used on the charm ladder.
class CharmLevelArt extends StatelessWidget {
  final int rank;
  final double size;

  /// Which ladder (see [charmTiersFor]). Uploaded pictures are drawn for both.
  final bool? legacy;
  const CharmLevelArt({super.key, required this.rank, this.size = 22, this.legacy});

  // Rebuilt when the ladder from the admin panel arrives or changes
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(valueListenable: charmLadderVersion, builder: (context, _, _) => _build(context));

  Widget _build(BuildContext context) {
    if (charmIcons[rank] case final icon?) return _iconPic(icon, size);
    final ratio = _ratioOf(rank);
    if (rank == 1) return Image.asset('assets/art/charm/1.png', height: size, width: size * ratio, fit: BoxFit.contain);
    return const CharmBadge(points: 0)._art(rank, size, ratio, '$rank', _deepOf(rank), left: .47, right: .09, size: size * .56, emblem: null);
  }
}

/// The charm icon (CharmIconArt): a star (levels 1–3), diamond (4–6) or crown (7–12), drawn with the web's colours.
class CharmIconArt extends StatelessWidget {
  final int rank;
  final double size;
  const CharmIconArt({super.key, required this.rank, this.size = 18});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _CharmIconPainter(rank <= 3 ? 0 : rank <= 6 ? 1 : 2));
}

class _CharmIconPainter extends CustomPainter {
  final int kind; // 0 star, 1 diamond, 2 crown
  _CharmIconPainter(this.kind);

  static const _pal = [
    [Color(0xFFFFF4C9), Color(0xFFF2C063), Color(0xFFB07A1E)],
    [Color(0xFFE6FBFF), Color(0xFF6FD6FF), Color(0xFF2A6FD1)],
    [Color(0xFFFFF1D5), Color(0xFFFF8FA3), Color(0xFFB0245A)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.save();
    canvas.scale(k);
    final p = _pal[kind];
    final fill = Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: p, stops: const [0, .5, 1]).createShader(const Rect.fromLTWH(0, 0, 24, 24));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..strokeJoin = StrokeJoin.round
      ..color = p[2];
    Path poly(List<double> xy) {
      final path = Path()..moveTo(xy[0], xy[1]);
      for (var i = 2; i < xy.length; i += 2) {
        path.lineTo(xy[i], xy[i + 1]);
      }
      return path..close();
    }

    if (kind == 0) {
      final s = poly(const [12, 1.8, 14.9, 8.3, 22, 9, 16.6, 13.7, 18.2, 20.7, 12, 17, 5.8, 20.7, 7.4, 13.7, 2, 9, 9.1, 8.3]);
      canvas.drawPath(s, fill);
      canvas.drawPath(s, stroke);
    } else if (kind == 1) {
      final d = poly(const [6, 3, 18, 3, 22.5, 9, 12, 21.5, 1.5, 9]);
      canvas.drawPath(d, fill);
      canvas.drawPath(d, stroke);
      final shine = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7
        ..color = const Color(0x8CFFFFFF);
      canvas.drawPath(
          Path()
            ..moveTo(1.5, 9)
            ..lineTo(22.5, 9)
            ..moveTo(6, 3)
            ..lineTo(9, 9)
            ..lineTo(12, 21.5)
            ..lineTo(15, 9)
            ..lineTo(18, 3)
            ..moveTo(9, 9)
            ..lineTo(12, 3)
            ..lineTo(15, 9),
          shine);
    } else {
      final c = poly(const [3, 8, 7.5, 12, 12, 4.5, 16.5, 12, 21, 8, 19.3, 18.5, 4.7, 18.5]);
      canvas.drawPath(c, fill);
      canvas.drawPath(c, stroke);
      final band = RRect.fromRectAndRadius(const Rect.fromLTWH(4.7, 18.6, 14.6, 2.6), const Radius.circular(1));
      canvas.drawRRect(band, fill);
      canvas.drawRRect(band, stroke..strokeWidth = .6);
      canvas.drawCircle(const Offset(12, 13.5), 1.6, Paint()..color = Colors.white);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CharmIconPainter old) => old.kind != kind;
}


/// A badge picture uploaded in Admin > Charm levels with the charm count written on it. A wide badge (emblem left, pill
/// right) gets it in the pill; a round or square one (a crown) in its middle. Its shape is read once it has loaded.
class _UploadedCount extends StatefulWidget {
  final String url, count;
  final double h;
  final Color deep;
  const _UploadedCount({required this.url, required this.count, required this.h, required this.deep});

  static final Map<String, double> _ratios = {};

  @override
  State<_UploadedCount> createState() => _UploadedCountState();
}

class _UploadedCountState extends State<_UploadedCount> {
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    if (_UploadedCount._ratios.containsKey(widget.url)) return;
    final stream = _stream = NetworkImage(widget.url).resolve(ImageConfiguration.empty);
    final l = _listener = ImageStreamListener((info, _) {
      final w = info.image.width, h = info.image.height;
      if (w > 0 && h > 0) {
        _UploadedCount._ratios[widget.url] = w / h;
        if (mounted) setState(() {});
      }
    }, onError: (_, _) {});
    stream.addListener(l);
  }

  @override
  void dispose() {
    if (_listener case final l?) _stream?.removeListener(l);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _UploadedCount._ratios[widget.url] ?? 2.8;
    final h = widget.h, w = (h * r).roundToDouble();
    final wide = r >= 1.8;
    final c = widget.count;
    final fs = h * (wide ? (c.length > 5 ? .33 : c.length > 4 ? .38 : .44) : (c.length > 4 ? .26 : .32));
    return SizedBox(
      width: w,
      height: h,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(child: _iconPic(widget.url, h)),
        Positioned(
          left: w * (wide ? .46 : .08),
          right: w * (wide ? .09 : .08),
          top: 0,
          bottom: 0,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Stack(children: [
                Text(c,
                    style: display(fs, weight: FontWeight.w900, height: 1).copyWith(
                      fontStyle: FontStyle.italic,
                      foreground: Paint()
                        ..style = PaintingStyle.stroke
                        ..strokeWidth = (h / 14).clamp(1.5, 4)
                        ..color = widget.deep,
                    )),
                Text(c, style: display(fs, weight: FontWeight.w900, color: Colors.white, height: 1).copyWith(fontStyle: FontStyle.italic, shadows: const [Shadow(color: Color(0x99000000), blurRadius: 3, offset: Offset(0, 1))])),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
