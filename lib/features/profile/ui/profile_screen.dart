/// Profile tab, a copy of the website's components/profile/ProfileScreen.tsx and ProfileHero:
/// banner with Settings and Edit profile, your photo, name, ID (tap to copy), level, bio; then Wallet and VIP,
/// Visitors / Shop / Bag / Ranking, "Your level", and More (Refer & earn, Settings & privacy, Log out).
/// Settings & privacy opens the same grouped sheet as the website.
library;

import 'package:panchayat/features/newbie/ui/newbie_room_ui.dart';
import 'package:panchayat/features/newbie/data/newbie_api.dart';
import 'package:panchayat/features/profile/ui/profile_layer.dart';
import 'package:panchayat/shared/widgets/vip_name.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/profile/ui/user_profile_screen.dart' show ProfilePanels;
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:panchayat/features/parivar/ui/parivar_tag.dart';
import 'package:panchayat/shared/widgets/badges.dart' show CharmBadge;
import 'package:panchayat/shared/widgets/name_face.dart';
import 'package:panchayat/shared/countries.dart' show CountryChip, CountryTags;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/profile/data/users_api.dart';
import 'package:panchayat/core/config/config.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/day_night.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/market/ui/bag_screen.dart';
import 'package:panchayat/features/market/ui/ranking_screen.dart';
import 'package:panchayat/features/market/ui/shop_screen.dart';
import 'package:panchayat/features/market/ui/wallet_sheet.dart';
import 'package:panchayat/features/rewards/ui/refer_screen.dart';
import 'package:panchayat/features/profile/ui/titles.dart' show WornTitles, MyTitlesButton;
import 'package:panchayat/features/profile/ui/edit_profile_sheet.dart';
import 'package:panchayat/features/profile/ui/visitors_screen.dart';
import 'package:panchayat/features/profile/ui/stats_screen.dart';
import 'package:panchayat/features/shell/ui/shell.dart' show TabScope;
import 'package:panchayat/features/profile/ui/vip_benefits_screen.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

final _rowBg = P.surface.withValues(alpha: 0.9); // bg-[#1c1118]/90
const _danger = Color(0xFFFF8A8F);

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserStats? _stats;

  /// Your visitors (total and new since you last looked), for the badge on Visitors.
  ({int visitors, int newCount})? _visits;

  Future<void> _loadVisits() async {
    try {
      final v = await getVisitorStats();
      if (mounted) setState(() => _visits = v);
    } catch (_) {}
  }
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _statsLoading = true;
  String? _statsError;
  final Future<ReferralRates?> _referral = referralRates();

  @override
  void initState() {
    super.initState();
    _loadStats();
    _loadVisits();
    // Fresh /users/me on every open, so a frame / badge you just put on (or that ran out) shows here at once
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) SessionScope.read(context).refresh();
    });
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

  void _toast(String t) => showToast(context, t);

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
      onRefresh: () => Future.wait([s.refresh(), _loadStats(), _loadVisits()]),
      child: ProfileLayer(scroll: _scroll, page: p?.fx?.page, userId: p?.id, mine: true, child: ListView(
        controller: _scroll,
        padding: EdgeInsets.only(bottom: 96 + MediaQuery.paddingOf(context).bottom),
        children: [
          _Hero(
            profile: p,
            level: _stats?.level ?? p?.level,
            charm: _stats?.charmPoints ?? p?.charmPoints,
            charmLegacy: _stats?.charmLegacy ?? p?.charmLegacy,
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
                      Icon(LucideIcons.rotateCw, size: 14, color: P.cream),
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
          _Account(coins: s.coins, visits: _visits, stats: _stats, statsLoading: _statsLoading, vipMember: (p?.vipLevel ?? 0) > 0, onTopUp: () => openWallet(context), onOpen: _openTile),
          const SizedBox(height: 12),
          _LevelCard(stats: _stats, onTap: () => pushPage(context, const StatsScreen())),
          if (p?.id case final uid?) ProfilePanels(key: ValueKey('panels-$uid'), uid: uid, name: p?.fullName ?? 'You'),
          const SizedBox(height: 28),
          const _GroupLabel('More', big: true),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: _rowBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: P.fg(.07))),
            child: Column(children: [
              FutureBuilder<ReferralRates?>(
                future: _referral,
                builder: (_, r) => r.data?.enabled == false
                    ? const SizedBox.shrink()
                    : _Row(
                        icon: const Text('🧧', style: TextStyle(fontSize: 17, height: 1)),
                        label: (r.data?.reward ?? 0) > 0 ? 'Refer & earn ${inr(r.data!.reward)} coins' : 'Refer & earn',
                        onTap: () => pushPage(context, const ReferScreen()),
                      ),
              ),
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
      )),
    );
  }

  void _openSettings(BuildContext context) {
    final session = SessionScope.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: P.surface,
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
  final int? level, charm;
  final bool? charmLegacy;
  final VoidCallback onSettings, onEdit;
  final ValueChanged<String> onCopied;
  const _Hero({required this.profile, required this.level, this.charm, this.charmLegacy, required this.onSettings, required this.onEdit, required this.onCopied});

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final top = MediaQuery.paddingOf(context).top;
    final uid = p?.publicId ?? (p?.id != null ? publicUserId(p!.id!) : '');
    final bio = p?.bio ?? '';
    final vip = p?.vipActive == false ? 0 : p?.vipLevel ?? 0;
    final scene = SvgPicture.asset('assets/art/cover-dusk-banyan.svg', fit: BoxFit.cover);
    // Your name in the font you picked (Edit profile → Name font), like the web
    final nameStyle = nameFace(p?.nameFont, display(26, weight: FontWeight.w800));
    final fx = p?.fx ?? VipFx.none;
    final drop = fx.frame == null ? 0.0 : frameFit(fx.frame!.layout, 96).drop;
    return Stack(children: [
      SizedBox(
        height: 168 + top,
        child: Stack(fit: StackFit.expand, children: [
          p?.bannerUrl != null ? netImage(cacheWidth: 1080, p!.bannerUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => scene) : scene,
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, P.ink.withValues(alpha: 0.2), P.ink], stops: [0, .5, 1]),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            top: top + 12,
            child: Row(children: [
              _GlassButton(onTap: onSettings, child: Icon(LucideIcons.settings, size: 18, color: P.cream)),
              const Spacer(),
              _GlassButton(
                onTap: onEdit,
                padX: 14,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(LucideIcons.pencil, size: 14, color: P.cream),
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
            // Their VIP / reward frame round the photo, fitted like the web (VipAvatar)
            Padding(
              padding: EdgeInsets.only(left: fx.frame == null ? 0 : 24, bottom: fx.frame == null ? 0 : drop + 8),
              child: VipAvatar(
                frame: fx.frame,
                size: 96,
                avatar: (s) => fx.frame != null
                    ? Avatar(url: p?.avatarUrl, size: s)
                    : Container(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: P.ink),
                        padding: const EdgeInsets.all(4),
                        child: Avatar(url: p?.avatarUrl, size: s),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Flexible(
                child: VipName(
                  vip: vip,
                  child: Text(p?.fullName ?? 'You', maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle.copyWith(color: vipNameColor(vip))),
                ),
              ),
              if (fx.badge != null) ...[
                const SizedBox(width: 8),
                VipBadge(badge: fx.badge!, size: 22),
              ] else if (vip > 0) ...[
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
                    // "@technoo · ID 2795913": the handle is the name in lowercase letters and digits (the web's handleFor)
                    Text('${_handle(p?.fullName)} · ID $uid', style: body(12.5, color: P.muted)),
                    const SizedBox(width: 4),
                    Icon(LucideIcons.copy, size: 12, color: P.muted),
                  ]),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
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
              // The charm badge with its count, then their Parivar's sign (the web's row)
              if (charm case final n?)
                GestureDetector(
                  onTap: () => openCharmSheet(context, points: n, legacy: charmLegacy),
                  child: CharmBadge(points: n, legacy: charmLegacy, showCount: true, large: true),
                ),
              // "🇮🇳 India" in the same row, as the web shows it
              if (p?.country case final c?) CountryChip(code: c),
              if (p?.id case final me?) ListenableBuilder(
                listenable: NewbieFlags.instance,
                builder: (_, _) => NewbieFlags.instance.isNewbie(me) ? Transform.scale(scale: 1.15, child: const NewbieBadge()) : const SizedBox.shrink(),
              ),
              if (p?.id case final me?) ParivarTag(userId: me),
            ]),
            CountryTags(tags: p?.tags ?? const []),
            const SizedBox(height: 8),
            if (p?.id case final me?) WornTitles(userId: me),
            const SizedBox(height: 6),
            const MyTitlesButton(),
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
  final ({int visitors, int newCount})? visits;
  final bool statsLoading, vipMember;
  final VoidCallback onTopUp;
  final ValueChanged<String> onOpen;
  const _Account({required this.coins, this.visits, required this.stats, required this.statsLoading, required this.vipMember, required this.onTopUp, required this.onOpen});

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
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A2A12), P.surface2]),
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
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]),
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
                  Row(children: [Icon(LucideIcons.crown, size: 16, color: P.gold), const SizedBox(width: 6), Text('VIP', style: body(11.5, weight: FontWeight.w700, color: P.gold))]),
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
                          child: Container(height: 6, decoration: BoxDecoration(gradient: LinearGradient(colors: [P.goldLight, P.goldDeep]))),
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
                  decoration: BoxDecoration(color: _rowBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.fg(.07))),
                  child: Stack(clipBehavior: Clip.none, children: [
                  // Visitors: "+13" (coral) when there are new ones, else how many in all
                  if (label == 'Visitors' && visits != null && (visits!.newCount > 0 || visits!.visitors > 0))
                    Positioned(
                      right: 6,
                      top: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: visits!.newCount > 0 ? P.coral : Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                        child: Text(visits!.newCount > 0 ? '+${visits!.newCount}' : '${visits!.visitors}', style: body(9.5, weight: FontWeight.w800, color: visits!.newCount > 0 ? Colors.white : P.cream.withValues(alpha: .8))),
                      ),
                    ),
                  Align(alignment: Alignment.topCenter, child: Column(children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(16)),
                      child: SvgPicture.asset('assets/art/profile-$art.svg', width: 36, height: 36),
                    ),
                    const SizedBox(height: 6),
                    Text(label, style: body(11.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .9))),
                  ])),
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
        decoration: BoxDecoration(color: _rowBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: P.fg(.07))),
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
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.coral, P.gold]),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [BoxShadow(color: P.coral.withValues(alpha: 0.8), blurRadius: 20, offset: Offset(0, 8), spreadRadius: -8)],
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
                        child: Container(height: 8, decoration: BoxDecoration(gradient: LinearGradient(colors: [P.coral, P.gold]))),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 6),
                Text('Play games, talk in rooms and finish tasks to level up.', style: body(11, color: P.muted)),
              ]),
            ),
            const SizedBox(width: 8),
            Icon(LucideIcons.chevronRight, size: 16, color: P.muted),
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
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.gold, P.coral]), borderRadius: BorderRadius.circular(99)),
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
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: P.line))),
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: danger ? P.wine : P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(12)),
              child: IconTheme(data: IconThemeData(color: danger ? _danger : P.cream.withValues(alpha: .85), size: 18), child: icon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: body(14, weight: FontWeight.w500, color: danger ? _danger : P.cream)),
                if (sub != null) Text(sub!, style: body(11.5, color: P.muted)),
              ]),
            ),
            right ?? Icon(LucideIcons.chevronRight, size: 16, color: P.muted),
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

  void _toast(String t) => showToast(context, t);

  void _set(String k, bool v, String onText, String offText) {
    setState(() => _on[k] = v);
    _prefs?.setBool(_keys[k]!, v);
    _toast(v ? onText : offText);
  }

  Future<void> _open(String path) async {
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
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.surface2.withValues(alpha: 0.95), P.surface.withValues(alpha: 0.95)]),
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
        // Admins can switch the Light theme off: then there's nothing to choose
        if (DayNight.lightAllowed) Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(children: [
            Row(children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(12)),
                child: Icon(LucideIcons.sunMoon, size: 18, color: P.cream.withValues(alpha: .85)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Theme', style: body(14, weight: FontWeight.w500)),
                  Text(
                    switch (DayNight.choice) {
                      ThemeChoice.dark => 'Black night theme, hamesha',
                      ThemeChoice.light => 'Light theme, hamesha',
                      ThemeChoice.system => 'Din me light, raat me dark (apne aap)',
                    },
                    style: body(11.5, color: P.muted),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            SegmentedPills<ThemeChoice>(
              value: DayNight.choice,
              options: const [(ThemeChoice.light, 'Light'), (ThemeChoice.dark, 'Dark'), (ThemeChoice.system, 'System')],
              onPick: (c) => setState(() => DayNight.setChoice(c)),
            ),
          ]),
        ),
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
            SegmentedPills<String>(
              value: _graphics,
              options: graphics,
              onPick: (id) {
                setState(() => _graphics = id);
                _prefs?.setString('pn.graphics', id);
              },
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

/// "@technoo" from "Technoo 🩸" (EditProfileSheet.tsx handleFor).
String _handle(String? name) {
  final h = (name ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
  return '@${h.isEmpty ? 'you' : h}';
}
