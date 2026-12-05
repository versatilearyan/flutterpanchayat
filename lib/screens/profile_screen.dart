/// Profile tab, a copy of the website's components/profile/ProfileScreen.tsx and ProfileHero:
/// banner with Settings and Edit profile, your photo, name, ID (tap to copy), level, bio; then Wallet and VIP,
/// Visitors / Shop / Bag / Ranking, "Your level", and More (Refer & earn, Settings & privacy, Log out).
/// Settings & privacy opens the same grouped sheet as the website.
library;

import 'profile/user_profile_screen.dart' show ProfilePanels;
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/client.dart';
import '../api/users_api.dart';
import '../config.dart';
import '../format.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/kit.dart';
import 'market/bag_screen.dart';
import 'market/ranking_screen.dart';
import 'market/shop_screen.dart';
import 'market/wallet_sheet.dart';
import 'rewards/refer_screen.dart';
import 'profile/edit_profile_sheet.dart';
import 'profile/visitors_screen.dart';
import 'profile/stats_screen.dart';
import 'shell.dart' show TabScope;
import 'profile/vip_benefits_screen.dart';

const _rowBg = Color(0xE61C1118); // bg-[#1c1118]/90
const _danger = Color(0xFFFF8A8F);

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserStats? _stats;
  bool _statsLoading = true;
  String? _statsError;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    setState(() {
      _statsLoading = true;
      _statsError = null;
    });
    try {
      final s = await getMyStats();
      if (mounted) setState(() => _stats = s);
    } on ApiError catch (e) {
      if (mounted) setState(() => _statsError = e.message);
    } catch (_) {
      if (mounted) setState(() => _statsError = "Couldn't load your stats.");
    } finally {
      if (mounted) setState(() => _statsLoading = false);
    }
  }

  void _toast(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  void _openTile(String what) => switch (what) {
        'Shop' => pushPage(context, const ShopScreen()),
        'Bag' => pushPage(context, const BagScreen()),
        'Ranking' => pushPage(context, const RankingScreen()),
        'Wallet' => openWallet(context),
        'Visitors' => pushPage(context, const VisitorsScreen()),
        'VIP' => _openVip(),
        _ => _soon(what),
      };

  void _openVip() {
    final tabs = TabScope.of(context);
    pushPage(context, VipBenefitsScreen(onGoRooms: () => tabs.setTab(1)));
  }

  void _soon(String what) => _toast('$what comes in a later update of the app.');

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final p = s.profile;
    return RefreshIndicator(
      color: P.gold,
      onRefresh: () => Future.wait([s.refresh(), _loadStats()]),
      child: ListView(
        padding: EdgeInsets.only(bottom: 96 + MediaQuery.paddingOf(context).bottom),
        children: [
          _Hero(
            profile: p,
            level: _stats?.level ?? p?.level,
            onSettings: () => _openSettings(context),
            onEdit: () => openEditProfile(context),
            onCopied: (id) => _toast('ID $id copied'),
          ),
          const SizedBox(height: 20),
          if (_statsError != null)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(color: _danger.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: _danger.withValues(alpha: .3))),
              child: Row(children: [
                Expanded(child: Text(_statsError!, style: body(12.5, weight: FontWeight.w600, color: _danger))),
                GestureDetector(
                  onTap: _statsLoading ? null : _loadStats,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: P.cream.withValues(alpha: .08), borderRadius: BorderRadius.circular(99)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(LucideIcons.rotateCw, size: 14, color: P.cream),
                      const SizedBox(width: 4),
                      Text(_statsLoading ? 'Loading…' : 'Retry', style: body(12, weight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ]),
            ),
          if (_statsError == null && p?.profileCompleted == false)
            GestureDetector(
              onTap: () => openEditProfile(context),
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(color: P.gold.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .3))),
                child: Row(children: [
                  Expanded(child: Text("Your profile isn't complete yet. Add your details so people can find you.", style: body(12.5, weight: FontWeight.w600))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: P.gold.withValues(alpha: .2), borderRadius: BorderRadius.circular(99)),
                    child: Text('Complete', style: body(12, weight: FontWeight.w700)),
                  ),
                ]),
              ),
            ),
          _Account(coins: s.coins, stats: _stats, statsLoading: _statsLoading, vipMember: (p?.vipLevel ?? 0) > 0, onTopUp: () => openWallet(context), onOpen: _openTile),
          const SizedBox(height: 12),
          _LevelCard(stats: _stats, onTap: () => pushPage(context, const StatsScreen())),
          if (p?.id case final uid?) ProfilePanels(key: ValueKey('panels-$uid'), uid: uid, name: p?.fullName ?? 'You'),
          const SizedBox(height: 28),
          const _GroupLabel('More', big: true),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: _rowBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .07))),
            child: Column(children: [
              _Row(icon: const Text('🧧', style: TextStyle(fontSize: 17, height: 1)), label: 'Refer & earn', onTap: () => pushPage(context, const ReferScreen())),
              _Row(icon: const Icon(LucideIcons.settings, size: 18), label: 'Settings & privacy', onTap: () => _openSettings(context)),
              _Row(icon: const Icon(LucideIcons.logOut, size: 18), label: 'Log out', danger: true, last: true, onTap: s.signOut),
            ]),
          ),
          if (p?.email != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Text('Signed in as ${p!.email}.', textAlign: TextAlign.center, style: body(11, color: P.muted.withValues(alpha: .7))),
            ),
        ],
      ),
    );
  }

  void _openSettings(BuildContext context) {
    final session = SessionScope.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF15101B),
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .88,
        maxChildSize: .94,
        minChildSize: .5,
        builder: (_, scroll) => _SettingsSheet(scroll: scroll, onSignOut: () {
          Navigator.of(sheet).pop();
          session.signOut();
        }),
      ),
    );
  }
}

/// ProfileHero: 168px banner (your photo banner or the dusk banyan scene), Settings and Edit profile on it,
/// the 96px photo overlapping it, name, ID with copy, the orange level pill, and the bio.
class _Hero extends StatelessWidget {
  final UserProfile? profile;
  final int? level;
  final VoidCallback onSettings, onEdit;
  final ValueChanged<String> onCopied;
  const _Hero({required this.profile, required this.level, required this.onSettings, required this.onEdit, required this.onCopied});

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final top = MediaQuery.paddingOf(context).top;
    final uid = p?.publicId ?? (p?.id != null ? publicUserId(p!.id!) : '');
    final bio = p?.bio ?? '';
    final vip = p?.vipLevel ?? 0;
    final scene = SvgPicture.asset('assets/art/cover-dusk-banyan.svg', fit: BoxFit.cover);
    final nameStyle = display(26, weight: FontWeight.w800);
    return Stack(children: [
      SizedBox(
        height: 168 + top,
        child: Stack(fit: StackFit.expand, children: [
          p?.bannerUrl != null ? Image.network(p!.bannerUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => scene) : scene,
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0x33050507), P.ink], stops: [0, .5, 1]),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            top: top + 12,
            child: Row(children: [
              _GlassButton(onTap: onSettings, child: const Icon(LucideIcons.settings, size: 18, color: P.cream)),
              const Spacer(),
              _GlassButton(
                onTap: onEdit,
                padX: 14,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(LucideIcons.pencil, size: 14, color: P.cream),
                  const SizedBox(width: 6),
                  Text('Edit profile', style: body(12.5, weight: FontWeight.w700)),
                ]),
              ),
            ]),
          ),
        ]),
      ),
      // -mt-14: the photo sits half over the banner
      Padding(
        padding: EdgeInsets.only(top: 168 + top - 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              decoration: const BoxDecoration(shape: BoxShape.circle, color: P.ink),
              padding: const EdgeInsets.all(4),
              child: Avatar(url: p?.avatarUrl, size: 96),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Flexible(
                child: vip >= 6
                    ? FoilText(p?.fullName ?? 'You', style: nameStyle)
                    : Text(p?.fullName ?? 'You', maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle),
              ),
              if (vip > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(6)),
                  child: Text('VIP $vip', style: body(11, weight: FontWeight.w900, color: P.onGold)),
                ),
              ],
            ]),
            if (uid.isNotEmpty)
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: uid));
                  onCopied(uid);
                },
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('ID $uid', style: body(12.5, color: P.muted)),
                    const SizedBox(width: 4),
                    const Icon(LucideIcons.copy, size: 12, color: P.muted),
                  ]),
                ),
              ),
            const SizedBox(height: 10),
            Row(children: [
              if (p?.gender == 'male') const Padding(padding: EdgeInsets.only(right: 4), child: Icon(LucideIcons.mars, size: 16, color: Color(0xFF3B8CF5))),
              if (p?.gender == 'female') const Padding(padding: EdgeInsets.only(right: 4), child: Icon(LucideIcons.venus, size: 16, color: Color(0xFFFF5C9A))),
              if (level != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF8455), Color(0xFFF0512D)]),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('Lv.$level', style: body(11, weight: FontWeight.w800, color: Colors.white, height: 1)),
                ),
            ]),
            const SizedBox(height: 10),
            Text(
              bio.isNotEmpty ? bio : "Add a bio so people know what you're about.",
              style: body(13.5, color: bio.isNotEmpty ? P.cream.withValues(alpha: .85) : P.muted, height: 1.6),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _GlassButton extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final double padX;
  const _GlassButton({required this.child, required this.onTap, this.padX = 0});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Container(
              height: 36,
              width: padX == 0 ? 36 : null,
              padding: EdgeInsets.symmetric(horizontal: padX),
              alignment: Alignment.center,
              color: Colors.black.withValues(alpha: .4),
              child: child,
            ),
          ),
        ),
      );
}

/// Wallet and VIP cards, then the four village-art shortcuts.
class _Account extends StatelessWidget {
  final int? coins;
  final UserStats? stats;
  final bool statsLoading, vipMember;
  final VoidCallback onTopUp;
  final ValueChanged<String> onOpen;
  const _Account({required this.coins, required this.stats, required this.statsLoading, required this.vipMember, required this.onTopUp, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final vip = stats == null ? null : vipLevelFor(stats!.vipPoints, member: vipMember || stats!.vipPoints > 0);
    const shadow = [BoxShadow(color: Color(0xE6000000), blurRadius: 30, offset: Offset(0, 14), spreadRadius: -18)];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: GestureDetector(
              onTap: onTopUp,
              child: Container(
                height: 112,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A2A12), Color(0xFF1C140B)]),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: P.gold.withValues(alpha: .3)),
                  boxShadow: shadow,
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [const CoinIcon(size: 16), const SizedBox(width: 6), Text('Wallet', style: body(11.5, weight: FontWeight.w700, color: P.gold))]),
                  const SizedBox(height: 4),
                  Text(coins == null ? '—' : formatCoins(coins!), maxLines: 1, overflow: TextOverflow.ellipsis, style: display(24, weight: FontWeight.w900, height: 1.2)),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D899), Color(0xFFD9A84F)]),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text('Top up', style: body(11, weight: FontWeight.w800, color: P.onGold)),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: () => onOpen('VIP'),
              child: Container(
                height: 112,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(gradient: P.maroonGradient, borderRadius: BorderRadius.circular(20), border: Border.all(color: P.gold.withValues(alpha: .4)), boxShadow: shadow),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [const Icon(LucideIcons.crown, size: 16, color: P.gold), const SizedBox(width: 6), Text('VIP', style: body(11.5, weight: FontWeight.w700, color: P.gold))]),
                  const SizedBox(height: 4),
                  if (vip != null) ...[
                    FoilText(vip.level > 0 ? 'VIP ${vip.level}' : 'Not VIP yet', style: display(19, weight: FontWeight.w800, height: 1.2)),
                    const Spacer(),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: Stack(children: [
                        Container(height: 6, color: P.cream.withValues(alpha: .1)),
                        FractionallySizedBox(
                          widthFactor: vip.progress,
                          child: Container(height: 6, decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFC9954A)]))),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 4),
                    Text(vip.next != null ? '${formatPoints(vip.points)} / ${formatPoints(vip.next!)} pts' : '${formatPoints(vip.points)} pts',
                        style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
                  ] else
                    Opacity(opacity: .7, child: FoilText(statsLoading ? '…' : 'See benefits', style: display(19, weight: FontWeight.w800))),
                ]),
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final (label, art) in const [('Visitors', 'visitors'), ('Shop', 'shop'), ('Bag', 'bag'), ('Ranking', 'ranking')]) ...[
            if (label != 'Visitors') const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                onTap: () => onOpen(label),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(color: _rowBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .07))),
                  child: Column(children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(16)),
                      child: SvgPicture.asset('assets/art/profile-$art.svg', width: 36, height: 36),
                    ),
                    const SizedBox(height: 6),
                    Text(label, style: body(11.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .9))),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }
}

/// "Your level": the coral-to-gold Lv tile, EXP in this level and the bar.
class _LevelCard extends StatelessWidget {
  final UserStats? stats;
  final VoidCallback onTap;
  const _LevelCard({required this.stats, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final st = stats;
    final progress = st == null ? 0.0 : (st.expToNext > 0 ? st.expInLevel / st.expToNext : 0.0).clamp(0.0, 1.0);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: _rowBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .07))),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: const BoxDecoration(
            gradient: RadialGradient(center: Alignment.topLeft, radius: 1.3, colors: [Color(0x24FF7A5C), Color(0x00FF7A5C)], stops: [0, .55]),
          ),
          child: Row(children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.coral, P.gold]),
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Color(0xCCF4515B), blurRadius: 20, offset: Offset(0, 8), spreadRadius: -8)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('LV', style: body(9, weight: FontWeight.w800, color: P.ink.withValues(alpha: .8), height: 1, letterSpacing: .8)),
                Text(st == null ? '–' : '${st.level}', style: display(19, weight: FontWeight.w900, color: P.ink, height: 1)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('Your level', style: body(12.5, weight: FontWeight.w700)),
                  const Spacer(),
                  Text(
                    st == null ? '…' : (st.expToNext > 0 ? '${formatCount(st.expInLevel)} / ${formatCount(st.expToNext)} EXP' : '${formatCount(st.expPoints)} EXP'),
                    style: body(12.5, weight: FontWeight.w600, color: P.muted),
                  ),
                ]),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: Stack(children: [
                    Container(height: 8, color: P.cream.withValues(alpha: .1)),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: progress),
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeOut,
                      builder: (_, v, _) => FractionallySizedBox(
                        widthFactor: v,
                        child: Container(height: 8, decoration: const BoxDecoration(gradient: LinearGradient(colors: [P.coral, P.gold]))),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 6),
                Text('Play games, talk in rooms and finish tasks to level up.', style: body(11, color: P.muted)),
              ]),
            ),
            const SizedBox(width: 8),
            const Icon(LucideIcons.chevronRight, size: 16, color: P.muted),
          ]),
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  final bool big;
  const _GroupLabel(this.text, {this.big = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: big ? 20 : 4),
        child: Row(children: [
          if (big)
            Container(
              width: 4,
              height: 14,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.gold, P.coral]), borderRadius: BorderRadius.circular(99)),
            ),
          Text(text.toUpperCase(), style: body(big ? 12 : 11.5, weight: FontWeight.w800, color: P.gold.withValues(alpha: big ? .8 : .7), letterSpacing: big ? 1.9 : 1.6)),
        ]),
      );
}

class _Row extends StatelessWidget {
  final Widget icon;
  final String label;
  final String? sub;
  final VoidCallback? onTap;
  final Widget? right;
  final bool danger, last;
  const _Row({required this.icon, required this.label, this.sub, this.onTap, this.right, this.danger = false, this.last = false});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: P.line))),
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: danger ? const Color(0xFF3A1418) : P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(12)),
              child: IconTheme(data: IconThemeData(color: danger ? _danger : P.cream.withValues(alpha: .85), size: 18), child: icon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: body(14, weight: FontWeight.w500, color: danger ? _danger : P.cream)),
                if (sub != null) Text(sub!, style: body(11.5, color: P.muted)),
              ]),
            ),
            right ?? const Icon(LucideIcons.chevronRight, size: 16, color: P.muted),
          ]),
        ),
      );
}

/// components/ui/kit.tsx Toggle: a 48×28 switch, coral when on.
class _Toggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const _Toggle({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 48,
          height: 28,
          padding: const EdgeInsets.all(3),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(color: value ? P.coral : P.cream.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
          child: Container(width: 22, height: 22, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
        ),
      );
}

/// "Settings & privacy", grouped like the website: Notifications & sound, Display, Privacy & safety, About, Account.
class _SettingsSheet extends StatefulWidget {
  final ScrollController scroll;
  final VoidCallback onSignOut;
  const _SettingsSheet({required this.scroll, required this.onSignOut});

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  static const _keys = {'notify': 'pn.notify', 'sounds': 'pn.roomSounds', 'msgSound': 'pn.msgSound', 'vibrate': 'pn.vibrate', 'giftNews': 'pn.giftNews'};
  final Map<String, bool> _on = {for (final k in _keys.keys) k: true};
  String _graphics = 'auto';
  bool? _showOnline;
  bool _canDelete = false;
  SharedPreferences? _prefs;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        _prefs = p;
        for (final e in _keys.entries) {
          _on[e.key] = p.getBool(e.value) ?? true;
        }
        _graphics = p.getString('pn.graphics') ?? 'auto';
      });
    });
    unawaited(getShowOnline().then((v) {
      if (mounted) setState(() => _showOnline = v);
    }).catchError((_) {
      if (mounted) setState(() => _showOnline = true);
    }));
    unawaited(getCanDeleteAccount().then((v) {
      if (mounted) setState(() => _canDelete = v);
    }).catchError((_) {}));
  }

  void _toast(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  void _set(String k, bool v, String onText, String offText) {
    setState(() => _on[k] = v);
    _prefs?.setBool(_keys[k]!, v);
    _toast(v ? onText : offText);
  }

  Future<void> _open(String path) async {
    if (siteUrl.isEmpty) {
      _toast('This page opens on the Panchayat website.');
      return;
    }
    await launchUrl(Uri.parse('$siteUrl$path'), mode: LaunchMode.externalApplication);
  }

  Widget _group(String title, List<Widget> rows) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _GroupLabel(title),
          const SizedBox(height: 6),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xF22C1622), Color(0xF21B1622)]),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: P.gold.withValues(alpha: .15)),
            ),
            child: Material(type: MaterialType.transparency, child: Column(children: rows)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    const graphics = [('auto', 'Auto'), ('hd', 'HD'), ('smooth', 'Smooth')];
    return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
      Text('Settings & privacy', textAlign: TextAlign.center, style: display(18, weight: FontWeight.w800)),
      _group('Notifications & sound', [
        _Row(icon: const Icon(LucideIcons.bell), label: 'Notifications', right: _Toggle(value: _on['notify']!, onChanged: (v) => _set('notify', v, 'Notifications on', 'Notifications off'))),
        _Row(icon: const Icon(LucideIcons.volume2), label: 'Room sounds', right: _Toggle(value: _on['sounds']!, onChanged: (v) => _set('sounds', v, 'Room sounds on', 'Room sounds off'))),
        _Row(icon: const Icon(LucideIcons.messageCircle), label: 'Message sound', right: _Toggle(value: _on['msgSound']!, onChanged: (v) => _set('msgSound', v, 'Message sound on', 'Message sound off'))),
        _Row(icon: const Icon(LucideIcons.smartphone), label: 'Vibration', right: _Toggle(value: _on['vibrate']!, onChanged: (v) => _set('vibrate', v, 'Vibration on', 'Vibration off'))),
        _Row(
          icon: const Icon(LucideIcons.gift),
          label: 'Server gift notifications',
          last: true,
          right: _Toggle(value: _on['giftNews']!, onChanged: (v) => _set('giftNews', v, 'Server gift notifications on', 'Server gift notifications off (only your own gifts show)')),
        ),
      ]),
      _group('Display', [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(children: [
            Row(children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(12)),
                child: Icon(LucideIcons.sparkles, size: 18, color: P.cream.withValues(alpha: .85)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Graphics', style: body(14, weight: FontWeight.w500)),
                  Text(
                    _graphics == 'auto' ? 'Phone ke hisaab se, bina lag' : _graphics == 'hd' ? 'Har phone par full quality' : 'Battery saver: chalti sajawat ruk jaati hai',
                    style: body(11.5, color: P.muted),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .2))),
              child: Row(children: [
                for (final (id, label) in graphics)
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        setState(() => _graphics = id);
                        _prefs?.setString('pn.graphics', id);
                      },
                      child: Container(
                        height: 32,
                        alignment: Alignment.center,
                        decoration: _graphics == id
                            ? BoxDecoration(
                                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D899), Color(0xFFD9A84F)]),
                                borderRadius: BorderRadius.circular(99),
                              )
                            : null,
                        child: Text(label, style: body(12.5, weight: FontWeight.w700, color: _graphics == id ? P.onGold : P.cream.withValues(alpha: .7))),
                      ),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ]),
      _group('Privacy & safety', [
        _Row(
          icon: const Icon(LucideIcons.eye),
          label: 'Show my online status',
          right: _Toggle(
            value: _showOnline ?? true,
            onChanged: (v) {
              final was = _showOnline;
              setState(() => _showOnline = v);
              setShowOnline(v).then((r) {
                if (!mounted) return;
                setState(() => _showOnline = r);
                _toast(r ? "People can see when you're online" : 'Your online status is hidden');
              }).catchError((_) {
                if (!mounted) return;
                setState(() => _showOnline = was);
                _toast("Couldn't change that. Try again.");
              });
            },
          ),
        ),
        _Row(
          icon: const Icon(LucideIcons.shield),
          label: 'Content: Safe Mode',
          sub: 'Hamesha on. Galat photos aur videos dikhne se pehle hi rok di jaati hain.',
          last: true,
          right: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: const Color(0xFF3DDC97).withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
            child: Text('On', style: body(11, weight: FontWeight.w700, color: const Color(0xFF3DDC97))),
          ),
        ),
      ]),
      _group('About', [
        _Row(icon: const Icon(LucideIcons.info), label: 'About Panchayat', onTap: () => _open('/about')),
        _Row(icon: const Icon(LucideIcons.shield), label: 'Privacy Policy', onTap: () => _open('/privacy')),
        _Row(icon: const Icon(LucideIcons.fileText), label: 'Terms of Service', onTap: () => _open('/terms')),
        _Row(icon: const Icon(LucideIcons.shield), label: 'Child Safety Standards', last: true, onTap: () => _open('/child-safety')),
      ]),
      _group('Account', [
        _Row(icon: const Icon(LucideIcons.logOut), label: 'Log out', danger: true, last: !_canDelete, onTap: widget.onSignOut),
        if (_canDelete) _Row(icon: const Icon(LucideIcons.trash2), label: 'Delete my account', danger: true, last: true, onTap: () => _open('/delete-account')),
      ]),
    ]);
  }
}
