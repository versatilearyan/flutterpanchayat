/// Someone else's full profile page (components/profile/UserProfile.tsx UserProfileScreen): banner, picture, name in
/// their font, ID, level, charm, bio; friends / followers / following; CP, BFF, Guard and Family; Moments and gifts;
/// Add friend, Message and Gift at the bottom. Opening it leaves one footprint (POST /api/v1/visitors/{id}).
library;

import 'package:panchayat/features/profile/data/remarks.dart';
import 'package:panchayat/features/newbie/ui/newbie_room_ui.dart';
import 'package:panchayat/features/newbie/data/newbie_api.dart';
import 'package:panchayat/features/parivar/ui/parivar_tag.dart';
import 'package:panchayat/features/profile/ui/profile_layer.dart';
import 'package:panchayat/shared/widgets/vip_name.dart';
import 'package:panchayat/features/parivar/ui/parivar_home_screen.dart' show openParivar;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/discover/data/discover_api.dart';
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart' show Gift, getGiftCatalog, giftById, giftCatalogCached;
import 'package:panchayat/features/social/data/social_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/discover/ui/discover_screen.dart' show openUserMoments;
import 'package:panchayat/shared/countries.dart' show CountryChip, CountryTags;
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/shared/widgets/badges.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/market/ui/ranking_screen.dart' show bffRelations, bffTagLevel;
import 'package:panchayat/features/social/ui/friends_screen.dart' show FriendButton;
import 'package:panchayat/features/profile/ui/edit_profile_sheet.dart' show nameFace;
import 'package:panchayat/features/cp/ui/love_home_screen.dart' show openLoveHome;
import 'package:panchayat/features/cp/ui/bff_space_screen.dart' show openBffSpace;
import 'package:panchayat/features/profile/ui/stats_screen.dart' show openCharmSheet;
import 'package:panchayat/features/profile/ui/guard_screen.dart' show openGuard;
import 'package:panchayat/shared/safety/report.dart' show openProfileSafety;
import 'package:panchayat/features/profile/ui/titles.dart' show WornTitles;
import 'package:panchayat/shared/widgets/net_image.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart' show VoiceRoom, getPublicRooms, RoomRelations;
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;
import 'package:panchayat/features/voice_rooms/ui/widgets/couple_room.dart' show isCoupleRoomOf;
import 'package:panchayat/features/voice_rooms/ui/widgets/room_cover.dart' show RoomCover;

/// Opens [userId]'s profile page. Your own id opens nothing new: your Profile tab is that page.
Future<void> openUserProfile(BuildContext context, String userId) {
  final me = SessionScope.read(context).profile?.id;
  if (userId.isEmpty) return Future.value();
  if (userId == me) {
    showToast(context, 'This is you: your profile is on the Profile tab.');
    return Future.value();
  }
  return pushPage(context, UserProfileScreen(userId: userId));
}

Future<dynamic> _get(String path) => Api.instance.call(path, auth: true, forbiddenIsAccess: true);

class UserProfileScreen extends StatefulWidget {
  final String userId;
  const UserProfileScreen({super.key, required this.userId});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  Map<String, dynamic>? _p;
  String _status = 'loading';
  String? _error;
  FollowStatus? _follow;

  String get _uid => widget.userId;
  String get _name => str(_p?['fullName']) ?? str(_p?['name']) ?? 'Someone';

  @override
  void initState() {
    super.initState();
    // One footprint per opening
    Api.instance.call('/api/v1/visitors/${Uri.encodeComponent(_uid)}', method: 'POST', auth: true, forbiddenIsAccess: true).catchError((_) => null);
    _load();
    _loadFollow();
  }

  Future<void> _load() async {
    setState(() => (_status = 'loading', _error = null));
    try {
      final d = obj(await _get('/api/v1/users/${Uri.encodeComponent(_uid)}/profile'));
      if (mounted) setState(() => (_p = d ?? {}, _status = 'ready'));
    } on ApiError catch (e) {
      if (mounted) setState(() => (_status = e.status == 404 ? 'not-found' : 'error', _error = e.message));
    } catch (_) {
      if (mounted) setState(() => (_status = 'error', _error = "Couldn't load this profile."));
    }
  }

  final _scroll = ScrollController();

  Future<void> _loadFollow() async {
    try {
      final s = await friendStatus(_uid);
      if (mounted) setState(() => _follow = s);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final page = (VipFx.fromProfile(p) ?? VipFx.none).page;
    return Scaffold(
      backgroundColor: P.ink2,
      body: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(center: Alignment(0, -.3), radius: 1.3, colors: [P.surface2, P.surface2, P.ink2], stops: [0, .45, 1]),
        ),
        child: Column(
          children: [
            Expanded(
              child: ProfileLayer(scroll: _scroll, page: page, userId: _uid, child: ListView(
                controller: _scroll,
                padding: EdgeInsets.zero,
                children: [
                  _Hero(p: p, uid: _uid, onBack: () => Navigator.of(context).maybePop()),
                  if (_status != 'ready')
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: _status == 'loading' ? P.surface : const Color(0x1AFF8A8F),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _status == 'loading' ? P.line : const Color(0x4DFF8A8F)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _status == 'loading'
                                  ? 'Loading profile…'
                                  : _status == 'not-found'
                                  ? "This user wasn't found. They may have deleted their account."
                                  : _error ?? "Couldn't load this profile.",
                              style: body(12.5, weight: FontWeight.w600, color: _status == 'loading' ? P.muted : const Color(0xFFFF8A8F)),
                            ),
                          ),
                          if (_status == 'error')
                            GestureDetector(
                              onTap: _load,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(color: P.cream.withValues(alpha: .08), borderRadius: BorderRadius.circular(99)),
                                child: Text('Retry', style: body(12, weight: FontWeight.w700)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  _FollowCounts(s: _follow),
                  const _Section('Relationships'),
                  _CpPanel(uid: _uid, name: _name),
                  _BffPanel(uid: _uid),
                  _GuardPanel(uid: _uid, name: _name),
                  _FamilyPanel(uid: _uid),
                  const _Section('Activity'),
                  _MomentsPanel(uid: _uid),
                  _GiftsPanel(uid: _uid),
                  const SizedBox(height: 16),
                ],
              )),
            ),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [P.surface, P.surface2]),
                border: Border(top: BorderSide(color: P.gold.withValues(alpha: .15))),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(child: FriendButton(userId: _uid)),
                    const SizedBox(width: 10),
                    _RoundBtn(
                      color: P.surface2,
                      border: P.gold.withValues(alpha: .25),
                      icon: LucideIcons.messageCircle,
                      iconColor: P.cream,
                      onTap: () => openChatWith(context, userId: _uid, name: _name, avatarUrl: httpsUrl(p?['avatarUrl'])),
                    ),
                    const SizedBox(width: 10),
                    _RoundBtn(color: P.gold, icon: LucideIcons.gift, iconColor: P.ink, onTap: () => showToast(context, 'Gifts go out in rooms. Join a room with $_name to send one.')),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final Color color;
  final Color? border;
  final IconData icon;
  final Color iconColor;
  final VoidCallback onTap;
  const _RoundBtn({required this.color, this.border, required this.icon, required this.iconColor, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: border == null ? null : Border.all(color: border!),
      ),
      child: Icon(icon, size: 20, color: iconColor),
    ),
  );
}

/* ---------------- Hero ---------------- */

class _Hero extends StatelessWidget {
  final Map<String, dynamic>? p;
  final String uid;
  final VoidCallback onBack;
  const _Hero({required this.p, required this.uid, required this.onBack});

  // Redrawn when you change the name you gave them
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(valueListenable: Remarks.version, builder: (context, _, _) => _build(context));

  Widget _build(BuildContext context) {
    final d = p ?? const <String, dynamic>{};
    final ownName = str(d['fullName']) ?? str(d['name']) ?? '';
    // The private name you gave them wins (only you see it); their own name shows beside it
    final remark = Remarks.of(uid);
    final name = remark ?? ownName;
    final banner = httpsUrl(d['bannerUrl']);
    final avatar = httpsUrl(d['avatarUrl']);
    final official = str(d['officialCode']);
    final internal = d['internal'] == true;
    final banned = d['banned'] == true;
    final bannedUntil = DateTime.tryParse(str(d['bannedUntil']) ?? '');
    final level = numOf(d['level'])?.toInt();
    final charm = numOf(d['charmPoints'])?.toInt();
    final charmLegacy = d['charmLegacy'] is bool ? d['charmLegacy'] as bool : null;
    final vip = numOf(d['vipLevel'])?.toInt();
    // Their frame, badge and page effect (vip-cosmetics.ts profileEffects)
    final fx = VipFx.fromProfile(d) ?? VipFx.none;
    final drop = fx.frame == null ? 0.0 : frameFit(fx.frame!.layout, 96).drop;
    final id = official ?? (d['publicId'] == null ? null : '${d['publicId']}');
    final bio = str(d['bio']) ?? '';
    final top = MediaQuery.paddingOf(context).top;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 168 + top,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              banner != null ? netImage(cacheWidth: 1080, banner, fit: BoxFit.cover, errorBuilder: (_, _, _) => const _SunsetFallback()) : const _SunsetFallback(),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, P.ink.withValues(alpha: 0.2), P.surface2]),
                ),
              ),
              Positioned(
                left: 12,
                top: top + 12,
                child: GestureDetector(
                  onTap: onBack,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(color: Colors.black38, shape: BoxShape.circle),
                    child: const Icon(LucideIcons.chevronLeft, size: 24, color: Colors.white),
                  ),
                ),
              ),
              // Someone else's profile: report or block them
              Positioned(
                right: 12,
                top: top + 12,
                child: GestureDetector(
                  onTap: () => openProfileSafety(context, userId: uid, name: str(p?['fullName']) ?? str(p?['name']) ?? 'Someone'),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(color: Colors.black38, shape: BoxShape.circle),
                    child: const Icon(LucideIcons.ellipsisVertical, size: 20, color: Colors.white),
                  ),
                ),
              ),
              Positioned(
                left: fx.frame == null ? 16 : 40,
                bottom: -48,
                child: GestureDetector(
                  onTap: avatar == null ? null : () => _zoom(context, avatar),
                  child: VipAvatar(
                    frame: fx.frame,
                    size: 96,
                    avatar: (s) => fx.frame != null
                        ? Avatar(url: avatar, size: s)
                        : Container(
                            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.ink, width: 4)),
                            child: Avatar(url: avatar, size: s),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 48 + (fx.frame == null ? 0 : drop + 8)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (banned)
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [P.surface2, P.surface]),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0x80FF6B6B)),
                  ),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.ban, size: 20, color: Color(0xFFFF6B6B)),
                      const SizedBox(width: 8),
                      Text(
                        bannedUntil != null ? 'Ye ID ${bannedUntil.day} ${_months[bannedUntil.month - 1]} ${bannedUntil.year} tak suspend hai' : 'Ye ID ban ho chuki hai',
                        style: body(13, weight: FontWeight.w700, color: const Color(0xFFFFB0B4)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  VipName(vip: banned || d['vipActive'] == false ? null : vip, child: Text(
                    name.isEmpty ? ' ' : name,
                    style: nameFace(
                      str(d['nameFont']),
                      display(
                        26,
                        weight: FontWeight.w800,
                        color: banned
                            ? P.cream.withValues(alpha: .5)
                            : vipNameColor(d['vipActive'] == false ? null : vip),
                      ).copyWith(decoration: banned ? TextDecoration.lineThrough : null, decorationColor: const Color(0xB3FF6B6B)),
                    ),
                  )),
                  if (remark != null && ownName.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: P.fg(.08), borderRadius: BorderRadius.circular(6)),
                      child: Text('($ownName)', style: body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
                    ),
                  if (banned)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0xFFE2404A), borderRadius: BorderRadius.circular(6)),
                      child: Text(
                        '🚫 BANNED',
                        style: body(11, weight: FontWeight.w800, color: Colors.white),
                      ),
                    ),
                  if (official != null) ...[
                    const Icon(Icons.verified, size: 22, color: Color(0xFF3B82F6)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)]),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'OFFICIAL',
                        style: body(11, weight: FontWeight.w800, color: Colors.white),
                      ),
                    ),
                  ],
                  if (fx.badge != null)
                    VipBadge(badge: fx.badge!, size: 22)
                  else if (vip != null && vip > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(99)),
                      child: Text(
                        'VIP $vip',
                        style: body(11, weight: FontWeight.w800, color: P.onGold),
                      ),
                    ),
                ],
              ),
              if (id != null)
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: id));
                    showToast(context, 'ID $id copied');
                  },
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('ID ', style: body(12.5, color: P.muted)),
                        Text(
                          id,
                          style: body(12.5, weight: official != null ? FontWeight.w700 : FontWeight.w400, color: official != null ? const Color(0xFF5FB0FF) : P.muted),
                        ),
                        const SizedBox(width: 4),
                        Icon(LucideIcons.copy, size: 12, color: P.muted),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (str(d['gender'])?.toUpperCase() == 'MALE') const Padding(padding: EdgeInsets.only(right: 4), child: Icon(LucideIcons.mars, size: 16, color: Color(0xFF3B8CF5))),
                  if (str(d['gender'])?.toUpperCase() == 'FEMALE') const Padding(padding: EdgeInsets.only(right: 4), child: Icon(LucideIcons.venus, size: 16, color: Color(0xFFFF5C9A))),
                  if (level != null && official == null && !internal)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF8455), Color(0xFFF0512D)]),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('Lv.$level', style: body(11, weight: FontWeight.w800, color: Colors.white, height: 1)),
                    ),
                  if (charm != null && official == null && !internal)
                    GestureDetector(
                      onTap: () => openCharmSheet(context, points: charm, legacy: charmLegacy),
                      child: CharmBadge(points: charm, legacy: charmLegacy, showCount: true, large: true),
                    ),
                  // "🇮🇳 India" in the same row, as the web shows it
                  if (CountryTags.fromProfile(d).country case final c?) CountryChip(code: c),
                  ListenableBuilder(
                listenable: NewbieFlags.instance,
                builder: (_, _) => NewbieFlags.instance.isNewbie(uid) ? Transform.scale(scale: 1.15, child: const NewbieBadge()) : const SizedBox.shrink(),
              ),
                  ParivarTag(userId: uid),
                ],
              ),
              CountryTags(tags: CountryTags.fromProfile(d).tags),
              const SizedBox(height: 8),
              WornTitles(userId: uid),
              const SizedBox(height: 10),
              Text(bio.isEmpty ? 'No bio yet.' : bio, style: body(13.5, color: bio.isEmpty ? P.muted : P.cream.withValues(alpha: .85), height: 1.5)),
            ],
          ),
        ),
      ],
    );
  }

  void _zoom(BuildContext context, String url) => showDialog<void>(
    context: context,
    barrierColor: Colors.black,
    builder: (c) => GestureDetector(
      onTap: () => Navigator.of(c).pop(),
      child: InteractiveViewer(
        child: Center(child: netImage(url, fit: BoxFit.contain)),
      ),
    ),
  );
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _compact(int n) => n >= 10000000
    ? '${(n / 10000000).toStringAsFixed(n >= 100000000 ? 0 : 1)}Cr'
    : n >= 100000
    ? '${(n / 100000).toStringAsFixed(n >= 1000000 ? 0 : 1)}L'
    : n >= 1000
    ? '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}K'
    : '$n';

class _SunsetFallback extends StatelessWidget {
  const _SunsetFallback();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface2, Color(0xFF7A2F45), Color(0xFFE38B5B)]),
    ),
  );
}

/* ---------------- Counts ---------------- */

class _FollowCounts extends StatelessWidget {
  final FollowStatus? s;
  const _FollowCounts({required this.s});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [P.surface2.withValues(alpha: 0.95), P.surface.withValues(alpha: 0.95)]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: P.gold.withValues(alpha: .15)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (final (label, n) in [('Friends', s?.friendsCount), ('Followers', s?.followers), ('Following', s?.followingCount)])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      children: [
                        Text(n == null ? '–' : '$n', style: display(18, weight: FontWeight.w800)),
                        Text(label, style: body(11, color: P.muted)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (s?.friends == true || s?.followsYou == true)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: P.gold.withValues(alpha: .1))),
              ),
              child: Text(
                s!.friends ? "🤝 You're friends" : 'Follows you',
                textAlign: TextAlign.center,
                style: body(11.5, weight: s!.friends ? FontWeight.w700 : FontWeight.w600, color: s!.friends ? P.speak : P.muted),
              ),
            ),
        ],
      ),
    ),
  );
}

/* ---------------- Cards ---------------- */

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 2),
    child: Padding(
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          Container(
            width: 4,
            height: 14,
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.gold, P.coral]),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            text.toUpperCase(),
            style: body(12, weight: FontWeight.w800, color: P.gold.withValues(alpha: .8), letterSpacing: 1.9),
          ),
        ],
      ),
    ),
  );
}

/// components/profile/ProfileCard.tsx: tinted icon, title, count and "See all".
class ProfileCard extends StatelessWidget {
  final String title;
  final String? meta;
  final IconData icon;
  final Color tone;
  final VoidCallback? onOpen;
  final Widget child;
  final String action;
  const ProfileCard({super.key, required this.title, this.meta, required this.icon, required this.tone, this.onOpen, required this.child, this.action = 'See all'});

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.zero,
    child: Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: P.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: P.fg(.07)),
        gradient: RadialGradient(center: Alignment.topLeft, radius: 1.3, colors: [tone.withValues(alpha: .11), P.surface.withValues(alpha: 0.9)], stops: const [0, .55]),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: tone.withValues(alpha: .15), borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, size: 16, color: tone),
                  ),
                  const SizedBox(width: 10),
                  Text(title, style: display(15.5, weight: FontWeight.w700)),
                  if (meta != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: P.fg(.07), borderRadius: BorderRadius.circular(99)),
                      child: Text(
                        meta!,
                        style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7)),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (onOpen != null) ...[
                    Text(
                      action,
                      style: body(11.5, weight: FontWeight.w600, color: P.muted),
                    ),
                    Icon(LucideIcons.chevronRight, size: 14, color: P.muted),
                  ],
                ],
              ),
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), child: child),
        ],
      ),
    ),
  );
}

class _Pulse extends StatelessWidget {
  final double h;
  const _Pulse([this.h = 40]);

  @override
  Widget build(BuildContext context) => Container(
    height: h,
    decoration: BoxDecoration(color: P.cream.withValues(alpha: .06), borderRadius: BorderRadius.circular(12)),
  );
}

Widget _mutedText(String t) => Text(t, style: body(12, color: P.muted, height: 1.4));

/* CP */
class _CpPanel extends StatefulWidget {
  final String uid, name;
  const _CpPanel({required this.uid, required this.name});

  @override
  State<_CpPanel> createState() => _CpPanelState();
}

class _CpPanelState extends State<_CpPanel> {
  CpCouple? _c;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    getCpOf(widget.uid)
        .then((c) {
          if (mounted) setState(() => (_c = c, _loaded = true));
        })
        .catchError((_) {
          if (mounted) setState(() => _loaded = true);
        });
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final a = c?.people[c.a], b = c?.people[c.b];
    return ProfileCard(
      title: 'CP',
      icon: LucideIcons.heart,
      tone: const Color(0xFFFF6B9A),
      meta: c == null ? null : 'Lv ${c.level}',
      onOpen: () => openLoveHome(context, widget.uid),
      child: !_loaded
          ? const _Pulse()
          : c == null
          ? _mutedText("${widget.name} doesn't have a CP yet.")
          : Row(
              children: [
                SizedBox(
                  width: 70,
                  height: 44,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        child: Avatar(url: a?.avatarUrl, size: 38, ring: P.surface),
                      ),
                      Positioned(
                        left: 30,
                        child: Avatar(url: b?.avatarUrl, size: 38, ring: P.surface),
                      ),
                      const Positioned(left: 25, bottom: -6, child: Text('💍', style: TextStyle(fontSize: 18))),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${a?.name ?? '…'} & ${b?.name ?? '…'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5)),
                      Text('${DateTime.now().difference(c.since).inDays + 1} days · ${inr(c.love)} Charm · 🙏 ${c.blessings}', style: body(11.5, color: P.muted)),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/* BFF */
class _BffPanel extends StatefulWidget {
  final String uid;
  const _BffPanel({required this.uid});

  @override
  State<_BffPanel> createState() => _BffPanelState();
}

class _BffPanelState extends State<_BffPanel> {
  List<({String partner, String relation, int intimacy})>? _tags;
  final Map<String, ({String name, String? avatar})> _people = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = listOf(await _get('/api/v1/tags/user/${Uri.encodeComponent(widget.uid)}'));
      final tags = [
        for (final x in raw)
          if (obj(x) case final o? when str(o['a']) != null && str(o['b']) != null)
            (partner: str(o['a']) == widget.uid ? str(o['b'])! : str(o['a'])!, relation: str(o['relation']) ?? 'besties', intimacy: (numOf(o['intimacy']) ?? 0).toInt()),
      ]..sort((x, y) => y.intimacy.compareTo(x.intimacy));
      if (mounted) setState(() => _tags = tags);
      await Future.wait([
        for (final t in tags.take(10))
          _get('/api/v1/users/${Uri.encodeComponent(t.partner)}/profile')
              .then((d) {
                final o = obj(d);
                if (o != null && mounted) setState(() => _people[t.partner] = (name: str(o['fullName']) ?? 'Someone', avatar: httpsUrl(o['avatarUrl'])));
              })
              .catchError((_) {}),
      ]);
    } catch (_) {
      if (mounted) setState(() => _tags = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tags = _tags;
    return ProfileCard(
      title: 'BFF',
      icon: LucideIcons.users,
      tone: const Color(0xFFB38BFF),
      onOpen: () => openBffSpace(context, userId: widget.uid),
      meta: tags == null || tags.isEmpty ? null : '${tags.length}',
      child: tags == null
          ? const _Pulse()
          : tags.isEmpty
          ? _mutedText('No BFF yet.')
          : SizedBox(
              height: 46,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: tags.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final t = tags[i];
                  final rel = bffRelations[t.relation] ?? bffRelations['besties']!;
                  final who = _people[t.partner];
                  return GestureDetector(
                    onTap: () => openUserProfile(context, t.partner),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                      decoration: BoxDecoration(
                        color: rel.$3.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: rel.$3.withValues(alpha: .33)),
                      ),
                      child: Row(
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Avatar(url: who?.avatar, size: 32),
                              Positioned(right: -4, bottom: -4, child: Text(rel.$2, style: const TextStyle(fontSize: 12))),
                            ],
                          ),
                          const SizedBox(width: 8),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 90),
                                child: Text(
                                  who?.name ?? '…',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: body(12.5, weight: FontWeight.w700),
                                ),
                              ),
                              Text(
                                '${rel.$1} · Lv ${bffTagLevel(t.intimacy)}',
                                style: body(10.5, weight: FontWeight.w600, color: rel.$3),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}

/* Guard */
typedef _Guardian = ({String userId, String name, String? avatar, int guard, int protects});

class _GuardPanel extends StatefulWidget {
  final String uid, name;
  const _GuardPanel({required this.uid, required this.name});

  @override
  State<_GuardPanel> createState() => _GuardPanelState();
}

class _GuardPanelState extends State<_GuardPanel> {
  List<_Guardian>? _guards;
  bool _done = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _read(dynamic raw) {
    final d = obj(raw) ?? const {};
    _done = d['protectedToday'] == true;
    _guards = [
      for (final x in listOf(d['guards']))
        if (obj(x) case final g?)
          (userId: str(g['userId']) ?? '', name: str(g['name']) ?? 'Someone', avatar: httpsUrl(g['avatarUrl']), guard: (numOf(g['guard']) ?? 0).toInt(), protects: (numOf(g['protects']) ?? 0).toInt()),
    ];
  }

  Future<void> _load() async {
    try {
      final d = await _get('/api/v1/guard/${Uri.encodeComponent(widget.uid)}');
      if (mounted) setState(() => _read(d));
    } catch (_) {
      if (mounted) setState(() => _guards = []);
    }
  }

  Future<void> _protect() async {
    if (_busy || _done) return;
    setState(() => _busy = true);
    try {
      final d = await Api.instance.call('/api/v1/guard/${Uri.encodeComponent(widget.uid)}/protect', method: 'POST', auth: true, forbiddenIsAccess: true);
      if (mounted) setState(() => _read(d));
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't protect.");
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The full Guard page (guardians, protect, removing the Guard); reloads this card after.
  Future<void> _openList() async {
    await openGuard(context, userId: widget.uid, name: widget.name);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final g = _guards;
    return ProfileCard(
      title: 'Guard',
      icon: LucideIcons.shield,
      tone: const Color(0xFF4FD1C5),
      meta: g == null || g.isEmpty ? null : '${g.length} protecting',
      onOpen: _openList,
      child: Row(
        children: [
          if (g != null && g.isNotEmpty)
            SizedBox(
              width: 34 + (g.take(4).length - 1) * 24.0,
              height: 34,
              child: Stack(
                children: [
                  for (var i = g.take(4).length - 1; i >= 0; i--)
                    Positioned(
                      left: i * 24.0,
                      child: Avatar(url: g[i].avatar, size: 34, ring: i == 0 ? P.gold : P.surface),
                    ),
                ],
              ),
            )
          else
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: P.cream.withValues(alpha: .06), shape: BoxShape.circle),
              child: Icon(LucideIcons.shield, size: 18, color: P.muted),
            ),
          const SizedBox(width: 12),
          Expanded(child: _mutedText(g != null && g.isNotEmpty ? 'Friends keeping ${widget.name} safe.' : 'Be the first to protect ${widget.name}.')),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _done || _busy ? null : _protect,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(color: _done ? P.cream.withValues(alpha: .1) : P.gold, borderRadius: BorderRadius.circular(99)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_done ? LucideIcons.shieldCheck : LucideIcons.shield, size: 16, color: _done ? P.muted : P.ink),
                  const SizedBox(width: 6),
                  Text(
                    _done ? 'Protected' : 'Protect',
                    style: body(12.5, weight: FontWeight.w700, color: _done ? P.muted : P.ink),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/* Family (Parivar) */
const _roleLabel = {'LEADER': 'Mukhiya', 'DEPUTY': 'Up-Mukhiya', 'ADMIN': 'Sahayak', 'MEMBER': 'Sadasya'};
const _rolePill = {
  'LEADER': [Color(0xFFFF6B8A), Color(0xFFFF8FA8)],
  'DEPUTY': [Color(0xFF3A8DFF), Color(0xFF5FB7FF)],
  'ADMIN': [Color(0xFF2FBF86), Color(0xFF58D6A2)],
  'MEMBER': [Color(0xFF8A7A6A), Color(0xFFA8957F)],
};

class _FamilyPanel extends StatefulWidget {
  final String uid;
  const _FamilyPanel({required this.uid});

  @override
  State<_FamilyPanel> createState() => _FamilyPanelState();
}

class _FamilyPanelState extends State<_FamilyPanel> {
  Map<String, dynamic>? _f;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final t = obj(await _get('/api/v1/parivar/tag/${Uri.encodeComponent(widget.uid)}'));
      final id = str(t?['id']);
      if (id == null) {
        if (mounted) setState(() => _loaded = true);
        return;
      }
      if (mounted) setState(() => (_f = {...t!}, _loaded = true));
      final p = obj(await _get('/api/v1/parivar/${Uri.encodeComponent(id)}').catchError((_) => null));
      if (p == null || !mounted) return;
      final me = [for (final m in listOf(p['members'])) ?obj(m)].where((m) => str(m['userId']) == widget.uid).firstOrNull;
      setState(() => _f = {..._f!, 'logoUrl': p['logoUrl'] ?? _f!['logoUrl'], 'level': p['level'], 'members': p['memberCount'], 'capacity': p['capacity'], 'role': me?['role']});
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _f;
    final color = _hexOr(str(f?['color']), P.gold);
    final logo = httpsUrl(f?['logoUrl']);
    final role = str(f?['role'])?.toUpperCase();
    final level = numOf(f?['level'])?.toInt();
    return ProfileCard(
      title: 'Family',
      icon: LucideIcons.house,
      tone: const Color(0xFF6EE7A0),
      meta: level == null ? null : 'Lv $level',
      onOpen: str(f?['id']) == null ? null : () => openParivar(context, str(f!['id'])!),
      child: !_loaded
          ? const _Pulse(56)
          : f == null
          ? _mutedText('Abhi kisi Parivar me nahi.')
          : Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: P.gold.withValues(alpha: .5), width: 2),
                    gradient: RadialGradient(center: const Alignment(-.4, -.5), colors: [color.withValues(alpha: .67), color.withValues(alpha: .2)]),
                  ),
                  child: logo != null ? netImage(cacheWidth: 360, logo, fit: BoxFit.cover) : Center(child: Text(str(f['emblem']) ?? '🏠', style: const TextStyle(fontSize: 28))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: ShaderMask(
                              shaderCallback: (r) => LinearGradient(colors: [P.cream, P.cream.withValues(alpha: .72)]).createShader(r),
                              child: Text(
                                str(f['name']) ?? 'Parivar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: display(17, weight: FontWeight.w800, color: Colors.white),
                              ),
                            ),
                          ),
                          if (role != null && _rolePill[role] != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: _rolePill[role]!),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _roleLabel[role]!,
                                style: body(10.5, weight: FontWeight.w700, color: Colors.white),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (str(f['sign']) != null)
                            Container(
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(6)),
                              child: Text(
                                str(f['sign'])!,
                                style: body(10.5, weight: FontWeight.w800, color: P.gold),
                              ),
                            ),
                          if (f['members'] != null) ...[
                            Icon(LucideIcons.usersRound, size: 14, color: P.cream.withValues(alpha: .7)),
                            const SizedBox(width: 4),
                            Text(
                              '${f['members']}${f['capacity'] != null ? '/${f['capacity']}' : ''}',
                              style: body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7)),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

Color _hexOr(String? s, Color fallback) {
  if (s == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s)) return fallback;
  return Color(int.parse('FF${s.substring(1)}', radix: 16));
}

/* Moments */
class _MomentsPanel extends StatefulWidget {
  final String uid;
  const _MomentsPanel({required this.uid});

  @override
  State<_MomentsPanel> createState() => _MomentsPanelState();
}

class _MomentsPanelState extends State<_MomentsPanel> {
  List<Moment>? _items;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    getMoments(scope: 'user', userId: widget.uid, limit: 6)
        .then((r) {
          if (mounted) setState(() => (_items = r.$1, _more = r.$2 != null));
        })
        .catchError((_) {
          if (mounted) setState(() => _items = []);
        });
  }

  void _open() => openUserMoments(context, userId: widget.uid, mine: widget.uid == SessionScope.read(context).profile?.id);

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return ProfileCard(
      title: 'Moments',
      icon: LucideIcons.camera,
      tone: const Color(0xFF5FB0FF),
      onOpen: _open,
      meta: items == null || items.isEmpty ? null : '${items.length}${_more ? '+' : ''}',
      child: items == null
          ? Row(
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: SizedBox(width: 76, child: _Pulse(76)),
                  ),
              ],
            )
          : items.isEmpty
          ? _mutedText('Abhi koi Moment nahi.')
          : SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final m = items[i];
                  final media = m.media.firstOrNull;
                  return GestureDetector(onTap: _open, child: Container(
                    width: 76,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [P.maroonTop, P.surface]),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: P.gold.withValues(alpha: .2)),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (media != null && !media.video)
                          netImage(cacheWidth: 540, media.url, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())
                        else if (media != null)
                          const ColoredBox(
                            color: Colors.black26,
                            child: Center(child: Icon(LucideIcons.play, size: 20, color: Colors.white)),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              m.body ?? '',
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .85), height: 1.3),
                            ),
                          ),
                        if (m.media.length > 1)
                          Positioned(
                            right: 4,
                            top: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(99)),
                              child: Text(
                                '+${m.media.length - 1}',
                                style: body(9.5, weight: FontWeight.w700, color: Colors.white),
                              ),
                            ),
                          ),
                      ],
                    ),
                 ));
                },
              ),
            ),
    );
  }
}

/* Gifts received */
class _GiftsPanel extends StatefulWidget {
  final String uid;
  const _GiftsPanel({required this.uid});

  @override
  State<_GiftsPanel> createState() => _GiftsPanelState();
}

class _GiftsPanelState extends State<_GiftsPanel> {
  Map<String, int>? _gifts;
  int _total = 0;
  List<_RecentGift> _recent = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_get('/api/v1/gifts/received/${Uri.encodeComponent(widget.uid)}'), getGiftCatalog().catchError((_) => <Gift>[])]);
      final d = obj(r[0]) ?? const {};
      final g = <String, int>{};
      (obj(d['gifts']) ?? const {}).forEach((k, v) => g[k] = (numOf(v) ?? 0).toInt());
      if (!mounted) return;
      setState(() {
        _gifts = g;
        _total = (numOf(d['totalGifts']) ?? g.values.fold<int>(0, (a, b) => a + b)).toInt();
        _recent = [for (final x in listOf(d['recent'])) ?_RecentGift.read(obj(x))];
      });
    } catch (_) {
      if (mounted) setState(() => _gifts = {});
    }
  }

  List<MapEntry<String, int>> get _sorted {
    final l = (_gifts ?? {}).entries.where((e) => e.value > 0).toList();
    l.sort((a, b) => (giftById(b.key)?.price ?? 0).compareTo(giftById(a.key)?.price ?? 0));
    return l;
  }

  Widget _gift(MapEntry<String, int> e, double size) {
    final g = giftById(e.key);
    return SizedBox(
      width: size + 8,
      child: Column(
        children: [
          SizedBox(
            width: size,
            height: size,
            child: g?.imageUrl != null
                ? netImage(cacheWidth: 360, g!.imageUrl!, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Text('🎁'))
                : const Center(child: Text('🎁', style: TextStyle(fontSize: 24))),
          ),
          Text(
            '×${_compact(e.value)}',
            style: body(10, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8)),
          ),
        ],
      ),
    );
  }

  void _openWall() => pushPage(context, _GiftWallPage(gifts: _gifts ?? const {}, total: _total, recent: _recent));

  @override
  Widget build(BuildContext context) {
    final top = _sorted.take(5).toList();
    return ProfileCard(
      title: 'Gifts received',
      icon: LucideIcons.gift,
      tone: const Color(0xFFF6C453),
      meta: _total > 0 ? '${_compact(_total)} · ${giftWallStars(_gifts ?? const {})}★' : null,
      onOpen: _gifts == null ? null : _openWall,
      child: _gifts == null
          ? const _Pulse(56)
          : top.isEmpty
          ? _mutedText('No gifts yet.')
          : Row(children: [for (final e in top) _gift(e, 40)]),
    );
  }
}

/// The relationship and activity panels of a profile (CP, BFF, Guard, Family, Moments, Gifts), for your own Profile
/// tab (the web shows UserProfileBody there too).
class ProfilePanels extends StatelessWidget {
  final String uid, name;
  const ProfilePanels({super.key, required this.uid, required this.name});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _Section('Relationships'),
        _CpPanel(uid: uid, name: name),
        _BffPanel(uid: uid),
        _GuardPanel(uid: uid, name: name),
        _FamilyPanel(uid: uid),
        const _Section('Activity'),
        _MomentsPanel(uid: uid),
        _GiftsPanel(uid: uid),
        _RoomsPanel(uid: uid, name: name),
      ]);
}

/* ---------------- Rooms (UserProfile.tsx Rooms panel + UserRoomsScreen) ---------------- */

/// The room they host and, for you, the rooms you joined or follow (from the live room list).
Future<({List<VoiceRoom> hosting, List<VoiceRoom> joined})> _userRooms(String uid, bool me) async {
  final all = await getPublicRooms();
  if (me) await RoomRelations.instance.load();
  // Their own room, plus their Couple Room (either partner's)
  final normal = all.where((r) => r.ownerId == uid && !isCoupleRoomOf(r, uid)).toList();
  final hosting = [?(normal.where((r) => !r.temporary).firstOrNull ?? normal.firstOrNull), ...all.where((r) => isCoupleRoomOf(r, uid))];
  final ids = {for (final r in hosting) r.id};
  final rel = RoomRelations.instance;
  final joined = [
    for (final r in all)
      if (!ids.contains(r.id) && (me ? (rel.joined.contains(r.id) || rel.followed.contains(r.id)) : r.ownerId == uid)) r,
  ];
  return (hosting: hosting, joined: joined);
}

class _RoomsPanel extends StatefulWidget {
  final String uid, name;
  const _RoomsPanel({required this.uid, required this.name});

  @override
  State<_RoomsPanel> createState() => _RoomsPanelState();
}

class _RoomsPanelState extends State<_RoomsPanel> {
  List<VoiceRoom>? _rooms;
  bool get _me => widget.uid == SessionScope.read(context).profile?.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _userRooms(widget.uid, _me).then((r) {
        if (mounted) setState(() => _rooms = [...r.hosting, ...r.joined]);
      }, onError: (_) {
        if (mounted) setState(() => _rooms = const []);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms;
    return ProfileCard(
      title: 'Rooms',
      icon: LucideIcons.mic,
      tone: const Color(0xFFFF8A6B),
      meta: rooms == null || rooms.isEmpty ? null : '${rooms.length}',
      onOpen: () => pushPage(context, _UserRoomsPage(uid: widget.uid, name: widget.name, me: _me)),
      child: rooms == null
          ? const _Pulse()
          : rooms.isEmpty
          ? _mutedText(_me ? 'Rooms you join or host show up here.' : 'No rooms yet.')
          : SizedBox(
              height: 94,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: rooms.length > 6 ? 6 : rooms.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => SizedBox(
                  width: 72,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 72,
                      height: 72,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: P.line)),
                      child: RoomCover(rooms[i]),
                    ),
                    const SizedBox(height: 4),
                    Text(rooms[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8))),
                  ]),
                ),
              ),
            ),
    );
  }
}

class _UserRoomsPage extends StatefulWidget {
  final String uid, name;
  final bool me;
  const _UserRoomsPage({required this.uid, required this.name, required this.me});

  @override
  State<_UserRoomsPage> createState() => _UserRoomsPageState();
}

class _UserRoomsPageState extends State<_UserRoomsPage> {
  ({List<VoiceRoom> hosting, List<VoiceRoom> joined})? _r;

  @override
  void initState() {
    super.initState();
    _userRooms(widget.uid, widget.me).then((r) => mounted ? setState(() => _r = r) : null, onError: (_) {
      if (mounted) setState(() => _r = (hosting: const [], joined: const []));
    });
  }

  Widget _row(VoiceRoom r) => InkWell(
    onTap: () => openRoom(context, r),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(children: [
        Container(
          width: 56,
          height: 56,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
          child: Stack(fit: StackFit.expand, children: [
            RoomCover(r),
            if (r.hasPassword)
              Positioned(
                right: 4,
                bottom: 4,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x8C000000)),
                  child: const Icon(LucideIcons.lock, size: 12, color: Colors.white),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text.rich(TextSpan(style: body(11.5, color: P.muted), children: [
              TextSpan(text: r.category ?? ''),
              if (r.exp != null) TextSpan(text: '  Lv.${roomLevelOf(r.exp)}', style: body(11.5, color: P.gold)),
            ])),
          ]),
        ),
        Icon(LucideIcons.chevronRight, size: 16, color: P.muted),
      ]),
    ),
  );

  Widget _box(List<Widget> rows, String empty) => Container(
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xF22C1622), Color(0xF21B1622)]),
      border: Border.all(color: P.gold.withValues(alpha: .15)),
    ),
    child: rows.isEmpty
        ? Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Text(empty, style: body(13, color: P.muted)))
        : Column(children: [
            for (final (i, w) in rows.indexed) ...[if (i > 0) Divider(height: 1, color: P.line), w],
          ]),
  );

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
    child: Text(t.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5)),
  );

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return SubPage(
      title: widget.me ? 'My rooms' : "${widget.name}'s rooms",
      child: r == null
          ? Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)))
          : ListView(padding: const EdgeInsets.only(bottom: 32), children: [
              _label('Hosting'),
              _box([for (final x in r.hosting) _row(x)], 'No room yet.'),
              _label('Joined'),
              _box([for (final x in r.joined) _row(x)], 'No rooms joined yet.'),
            ]),
    );
  }
}


/* ---------------- Gift wall (components/profile/UserProfile.tsx GiftWallScreen) ---------------- */

/// A star at 1, 10 and 100 received (lib/app/social.ts giftStars).
int giftStars(int n) => n >= 100 ? 3 : n >= 10 ? 2 : n >= 1 ? 1 : 0;

/// Every gift on sale plus any received gift no longer on sale, cheapest first (giftWallList).
List<Gift> _wallList(Map<String, int> received) {
  final list = [...?giftCatalogCached()];
  final ids = {for (final g in list) g.id};
  for (final e in received.entries) {
    if (e.value > 0 && !ids.contains(e.key)) {
      final g = giftById(e.key);
      if (g != null) list.add(g);
    }
  }
  return list..sort((a, b) => a.price.compareTo(b.price));
}

/// Stars on the wall; legendary gifts (10,000+ coins, as the web reads server gifts) count five times.
int giftWallStars(Map<String, int> received) =>
    _wallList(received).fold(0, (a, g) => a + giftStars(received[g.id] ?? 0) * (g.price >= 10000 ? 5 : 1));

class _RecentGift {
  final String id, fromUserId, fromName, giftId, at;
  final String? fromAvatarUrl, roomName;
  final int count, charm;
  const _RecentGift(this.id, this.fromUserId, this.fromName, this.giftId, this.at, this.fromAvatarUrl, this.roomName, this.count, this.charm);

  static _RecentGift? read(Map<String, dynamic>? o) {
    if (o == null || o['giftId'] == null) return null;
    return _RecentGift('${o['id'] ?? ''}', '${o['fromUserId'] ?? ''}', str(o['fromName']) ?? 'Someone', '${o['giftId']}', str(o['at']) ?? '',
        httpsUrl(o['fromAvatarUrl']), str(o['roomName']), (numOf(o['count']) ?? 1).toInt(), (numOf(o['charm']) ?? 0).toInt());
  }
}

class _GiftWallPage extends StatefulWidget {
  final Map<String, int> gifts;
  final int total;
  final List<_RecentGift> recent;
  const _GiftWallPage({required this.gifts, required this.total, required this.recent});

  @override
  State<_GiftWallPage> createState() => _GiftWallPageState();
}

class _GiftWallPageState extends State<_GiftWallPage> {
  String _tab = 'wall';

  @override
  void initState() {
    super.initState();
    // New gifts the admins added appear on the wall straight away
    getGiftCatalog().then((_) => mounted ? setState(() {}) : null, onError: (_) {});
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String _when(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '${t.day} ${_months[t.month - 1]} ${t.year} · $h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';
  }

  Widget _art(String id, double size) {
    final g = giftById(id);
    return SizedBox(
      width: size,
      height: size,
      child: g?.imageUrl != null ? MediaArt(url: g!.imageUrl, size: size, quiet: true) : Center(child: Text('🎁', style: TextStyle(fontSize: size * .55))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final received = widget.gifts;
    final wall = _wallList(received);
    final stars = giftWallStars(received);
    final card = BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      gradient: const LinearGradient(colors: [Color(0xF22C1622), Color(0xF21B1622)]),
      border: Border.all(color: P.gold.withValues(alpha: .15)),
    );
    return Scaffold(
      backgroundColor: const Color(0xFF141018),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [Color(0xFF3A1424), Color(0xFF221220), Color(0xFF141018)], stops: [0, .45, 1]),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 8),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(LucideIcons.chevronLeft, color: Colors.white)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Gifts received', style: display(20, color: Colors.white)),
                    Text('${inr(widget.total)} gifts · $stars stars', style: body(12, color: Colors.white.withValues(alpha: .6))),
                  ]),
                ),
              ]),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .2))),
              child: Row(children: [
                for (final t in const [('wall', 'Gift wall'), ('recent', 'Recently received')])
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _tab = t.$1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: _tab == t.$1 ? P.gold : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                        child: Text(t.$2, style: body(13, weight: FontWeight.w700, color: _tab == t.$1 ? const Color(0xFF14070A) : Colors.white.withValues(alpha: .7))),
                      ),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: _tab == 'recent'
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                      children: [
                        if (widget.recent.isEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(16)),
                            child: Text('No gifts received yet.', textAlign: TextAlign.center, style: body(13, color: Colors.white.withValues(alpha: .5))),
                          ),
                        for (final r in widget.recent)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: card,
                            child: Row(children: [
                              GestureDetector(onTap: () => openUserProfile(context, r.fromUserId), child: Avatar(url: r.fromAvatarUrl, size: 40)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text.rich(
                                    TextSpan(children: [
                                      TextSpan(text: r.fromName, style: const TextStyle(fontWeight: FontWeight.w800)),
                                      const TextSpan(text: ' sent '),
                                      TextSpan(text: giftById(r.giftId)?.name ?? 'a gift', style: TextStyle(fontWeight: FontWeight.w800, color: P.gold)),
                                      if (r.count > 1) TextSpan(text: ' ×${r.count}'),
                                    ]),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: body(13.5, color: Colors.white),
                                  ),
                                  Text(
                                    '${_when(r.at)}${r.roomName != null ? ' · in ${r.roomName}' : ' · direct'} · +${inr(r.charm)} charm',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: body(11, color: Colors.white.withValues(alpha: .5)),
                                  ),
                                ]),
                              ),
                              const SizedBox(width: 8),
                              _art(r.giftId, 40),
                            ]),
                          ),
                      ],
                    )
                  : CustomScrollView(slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Text('Each gift earns a star at 1, 10 and 100 received. Legendary gifts count five times.', style: body(11.5, color: Colors.white.withValues(alpha: .5))),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                        sliver: SliverGrid(
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: .82),
                          delegate: SliverChildBuilderDelegate(childCount: wall.length, (_, i) {
                            final g = wall[i];
                            final n = received[g.id] ?? 0;
                            final st = giftStars(n);
                            final tile = Container(
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                              decoration: card,
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                _art(g.id, 48),
                                const SizedBox(height: 4),
                                Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w600, color: Colors.white)),
                                Text(n > 0 ? '×${inr(n)}' : '—', style: body(11, weight: FontWeight.w800, color: P.gold)),
                                Text.rich(TextSpan(children: [
                                  TextSpan(text: '★' * st, style: TextStyle(color: P.gold)),
                                  TextSpan(text: '★' * (3 - st), style: TextStyle(color: Colors.white.withValues(alpha: .15))),
                                ]), style: body(11)),
                              ]),
                            );
                            // Not received yet: faded and grey, like the web
                            return n > 0
                                ? tile
                                : Opacity(opacity: .4, child: ColorFiltered(colorFilter: const ColorFilter.matrix([.33, .59, .11, 0, 0, .33, .59, .11, 0, 0, .33, .59, .11, 0, 0, 0, 0, 0, 1, 0]), child: tile));
                          }),
                        ),
                      ),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}
