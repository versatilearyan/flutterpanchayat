/// The CP space (components/market/ServerCp.tsx ServerLoveHome + CpCharm.tsx): the couple and their ring, wallpaper,
/// days together and the next day mark, CP level, badge and Charm, blessings, the ring box, the Couple Room and ending
/// (both must agree). Without a CP: your proposals.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:panchayat/core/features/features.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/couple_room.dart' show CoupleBackdrop, CoupleIcon, isCoupleRoom;
import 'package:panchayat/features/voice_rooms/state/rooms_store.dart';
import 'package:panchayat/features/cp/ui/cp_pass_chip.dart';
import 'package:panchayat/features/cp/ui/cp_pass_sheet.dart';
import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/cp/data/cp_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast, confirmDialog;
import 'package:panchayat/features/profile/ui/user_profile_screen.dart' show openUserProfile;
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;
import 'package:panchayat/shared/widgets/net_image.dart';

String _err(Object e, String fallback) => e is ApiError && e.message.isNotEmpty ? e.message : fallback;

String _ago(DateTime t) {
  final s = DateTime.now().difference(t).inSeconds;
  if (s < 60) return 'just now';
  if (s < 3600) return '${s ~/ 60}m ago';
  if (s < 86400) return '${s ~/ 3600}h ago';
  return '${s ~/ 86400}d ago';
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
String _longDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
String _shortDate(String? iso) {
  final d = DateTime.tryParse(iso ?? '')?.toLocal();
  return d == null ? '' : '${d.day} ${_months[d.month - 1].substring(0, 3)} ${d.year}';
}

/// Opens the Love Home of [userId] (null or your own id: yours).
Future<void> openLoveHome(BuildContext context, [String? userId]) => pushPage(context, LoveHomeScreen(userId: userId));

/// A CP ring's picture: the app's art for the built-in rings, the uploaded file for shop rings, else 💍.
class CpRingArt extends StatelessWidget {
  final String id;
  final double size;
  final List<CpRingInfo> catalogue;
  const CpRingArt({super.key, required this.id, this.size = 48, this.catalogue = const []});

  @override
  Widget build(BuildContext context) {
    if (builtInRings.containsKey(id)) {
      return Image.asset('assets/art/rings/$id.png', width: size, height: size, fit: BoxFit.contain);
    }
    final info = catalogue.where((r) => r.id == id).firstOrNull;
    final url = info?.imageUrl;
    if (url != null) {
      return SizedBox(width: size, height: size, child: MediaArt(url: url, type: url.toLowerCase().contains('.svga') ? 'SVGA' : 'IMAGE', size: size));
    }
    return SizedBox(width: size, height: size, child: Center(child: Text('💍', style: TextStyle(fontSize: size * .62))));
  }
}

/// A CP badge picture, glowing when unlocked, grey with a lock when not.
class CpBadgeImg extends StatelessWidget {
  final int level;
  final double size;
  final bool locked;
  const CpBadgeImg({super.key, required this.level, this.size = 64, this.locked = false});

  @override
  Widget build(BuildContext context) {
    Widget img = Image.asset('assets/art/cp-badges/level-${level.clamp(1, 10)}.png', width: size, height: size, fit: BoxFit.contain);
    if (locked) {
      img = Opacity(opacity: .4, child: ColorFiltered(colorFilter: const ColorFilter.matrix([.33, .33, .33, 0, 0, .33, .33, .33, 0, 0, .33, .33, .33, 0, 0, 0, 0, 0, 1, 0]), child: img));
    }
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        if (!locked)
          Container(
            width: size * .8,
            height: size * .8,
            decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0xFFFF7FA8).withValues(alpha: .35), blurRadius: size * .3)]),
          ),
        img,
        if (locked)
          Container(
            width: size * .34,
            height: size * .34,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .65), border: Border.all(color: Colors.white24)),
            child: Icon(LucideIcons.lock, size: size * .18, color: P.cream),
          ),
      ]),
    );
  }
}

class LoveHomeScreen extends StatefulWidget {
  final String? userId;
  const LoveHomeScreen({super.key, this.userId});

  @override
  State<LoveHomeScreen> createState() => _LoveHomeScreenState();
}

class _LoveHomeScreenState extends State<LoveHomeScreen> with AlwaysDark {
  bool _loaded = false;
  CpFull? _c;
  ({CpProposal? sent, List<CpProposal> received})? _props;
  List<CpRingInfo> _catalogue = const [];
  List<CpBlessing>? _blessings;
  String _error = '';
  String _tab = 'rings';
  bool _busy = false;
  double? _upload;
  int? _lastLevel;
  ({bool enabled, int price})? _force;
  VoidCallback? _unsub;

  String? get _myId => SessionScope.read(context).profile?.id;
  String? get _uid => widget.userId ?? _myId;
  bool get _self => _uid != null && _uid == _myId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      cpRings().then((l) => mounted ? setState(() => _catalogue = l) : null, onError: (_) {});
      if (_self) cpForceEndInfo().then((f) => mounted ? setState(() => _force = f) : null, onError: (_) {});
      _unsub = Realtime.instance.subscribe(cpQueue, (body) {
        final t = obj(body)?['type'];
        if (t == 'LEVEL_UP' && mounted) showToast(context, 'Your CP levelled up 💞');
        _load();
      });
    });
  }

  @override
  void dispose() {
    _unsub?.call();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _error = '');
    try {
      final uid = _uid;
      final c = _self ? await cpMine() : uid != null ? await cpOf(uid) : null;
      final props = _self && c == null ? await cpProposals() : null;
      if (!mounted) return;
      final prev = _lastLevel;
      _lastLevel = c?.level;
      final me = _myId;
      setState(() {
        _c = c;
        _props = props;
        _loaded = true;
      });
      if (c != null && prev != null && c.level > prev && me != null && (c.a == me || c.b == me)) _levelUp(c.level, c.charm);
      if (c != null) {
        cpBlessings(c.id).then((b) => mounted ? setState(() => _blessings = b) : null, onError: (_) => mounted ? setState(() => _blessings = const []) : null);
      }
    } catch (e) {
      if (mounted) setState(() => _error = _err(e, "Couldn't load the CP space."));
    }
  }

  Future<void> _run(Future<void> Function() f, [String? ok]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      if (ok != null && mounted) showToast(context, ok);
      await _load();
    } catch (e) {
      if (mounted) showToast(context, _err(e, "That didn't work. Try again."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickWallpaper() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 88);
    if (x == null || !mounted) return;
    final bytes = await x.readAsBytes();
    if (bytes.length > 8 * 1024 * 1024) {
      if (mounted) showToast(context, 'Wallpapers can be up to 8 MB');
      return;
    }
    setState(() => _upload = 0);
    try {
      await cpSetWallpaper(bytes);
      if (mounted) showToast(context, 'Wallpaper set 💞');
      await _load();
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't set the wallpaper."));
    } finally {
      if (mounted) setState(() => _upload = null);
    }
  }

  void _levelUp(int level, int charm) => showGeneralDialog(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'CP level up',
        barrierColor: P.surface.withValues(alpha: 0.9),
        pageBuilder: (ctx, _, _) => _LevelUp(level: level, charm: charm),
      );

  Widget _back() => GestureDetector(
        onTap: () => Navigator.of(context).maybePop(),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .4)),
          child: Icon(LucideIcons.chevronLeft, color: P.cream, size: 24),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    if (!_loaded) {
      return Scaffold(
        backgroundColor: P.ink,
        body: Padding(
          padding: EdgeInsets.fromLTRB(12, top + 8, 12, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _back(),
            const SizedBox(height: 60),
            if (_error.isNotEmpty)
              GestureDetector(
                onTap: _load,
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
                  child: Text('$_error Tap to retry.', textAlign: TextAlign.center, style: body(13, color: P.coral)),
                ),
              )
            else
              const Center(child: Spinner()),
          ]),
        ),
      );
    }
    final c = _c;
    if (c == null) return _noCp(top);
    return _couple(c, top);
  }

  Widget _noCp(double top) {
    final props = _props;
    return Scaffold(
      backgroundColor: P.ink,
      body: Container(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface2, P.surface, P.ink])),
        child: ListView(padding: EdgeInsets.fromLTRB(12, top + 8, 12, 40), children: [
          Align(alignment: Alignment.centerLeft, child: _back()),
          const SizedBox(height: 24),
          const Center(child: _Beat(child: Text('💞', style: TextStyle(fontSize: 54)))),
          const SizedBox(height: 8),
          Text('No CP yet', textAlign: TextAlign.center, style: display(22, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(_self ? "Open someone's profile, choose a ring and propose." : "They don't have a CP yet.", textAlign: TextAlign.center, style: body(13, color: P.muted)),
          const SizedBox(height: 24),
          if (_self && props != null) ...[
            for (final p in props.received)
              _ProposalCard(
                p: p,
                incoming: true,
                busy: _busy,
                catalogue: _catalogue,
                onAccept: () => _run(() => cpAccept(p.id), "You're a CP now 💞"),
                onDecline: () => _run(() => cpDecline(p.id), 'Proposal declined. The ring went back to them.'),
              ),
            if (props.sent case final s?)
              _ProposalCard(p: s, busy: _busy, catalogue: _catalogue, onCancel: () => _run(() => cpCancel(s.id), 'Proposal cancelled. The ring is back in your bag.')),
          ],
        ]),
      ),
    );
  }

  Widget _couple(CpFull c, double top) {
    final me = _myId;
    final iAmIn = me != null && (c.a == me || c.b == me);
    final a = c.people[c.a], b = c.people[c.b];
    final days = cpDaysOf(c.since);
    final mark = cpNextMilestone(days);
    final partner = me == c.a ? c.b : c.a;
    final counts = <String, int>{};
    for (final r in c.rings) {
      counts[r] = (counts[r] ?? 0) + 1;
    }
    final badge = cpBadgeOf(c.level);
    return Scaffold(
      backgroundColor: P.ink,
      body: Container(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface2, P.surface, P.ink])),
        child: Stack(children: [
          if (c.wallpaperUrl != null)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 360,
              child: Stack(fit: StackFit.expand, children: [
                Opacity(opacity: .7, child: netImage(cacheWidth: 1080, c.wallpaperUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())),
                DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1A000000), Color(0x661D0C16), P.surface]))),
              ]),
            )
          else
            const Positioned(left: 0, right: 0, top: 0, height: 320, child: IgnorePointer(child: _FloatingHearts())),
          RefreshIndicator(
            color: P.pink,
            onRefresh: _load,
            child: ListView(padding: EdgeInsets.fromLTRB(0, top + 8, 0, 40), children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  _back(),
                  const Spacer(),
                  if (iAmIn) ...[
                    GestureDetector(
                      onTap: _upload != null ? null : _pickWallpaper,
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .4), borderRadius: BorderRadius.circular(99)),
                        child: Row(children: [
                          Icon(LucideIcons.imagePlus, size: 16, color: P.cream),
                          const SizedBox(width: 6),
                          Text(_upload != null ? 'Uploading…' : 'Wallpaper', style: body(12, weight: FontWeight.w700)),
                        ]),
                      ),
                    ),
                    if (c.wallpaperUrl != null) ...[
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: _busy ? null : () => _run(cpRemoveWallpaper, 'Wallpaper removed'),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .4)),
                          child: Icon(LucideIcons.trash2, size: 16, color: P.cream),
                        ),
                      ),
                    ],
                  ],
                ]),
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                GestureDetector(onTap: () => c.a == me ? null : openUserProfile(context, c.a), child: _Face(p: a, size: 78)),
                const _HeartLine(),
                _Swing(child: CpRingArt(id: c.ring, size: 58, catalogue: _catalogue)),
                const _HeartLine(),
                GestureDetector(onTap: () => c.b == me ? null : openUserProfile(context, c.b), child: _Face(p: b, size: 78)),
              ]),
              const SizedBox(height: 12),
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${a?.name ?? '…'} '),
                  TextSpan(text: '♥', style: TextStyle(color: P.pink)),
                  TextSpan(text: ' ${b?.name ?? '…'}'),
                ]),
                textAlign: TextAlign.center,
                style: display(19, weight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                CpBadgeImg(level: c.level, size: 26),
                const SizedBox(width: 6),
                Text(badge.name, style: body(12, weight: FontWeight.w700, color: P.goldLight)),
              ]),
              const SizedBox(height: 4),
              Text('💞 Together since ${_longDate(c.since.toLocal())}', textAlign: TextAlign.center, style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
              if (c.message != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 4, 32, 0),
                  child: Text('“${c.message}”', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .75)).copyWith(fontStyle: FontStyle.italic)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Row(children: [
                  Expanded(child: _Stat(big: inr(days), label: 'days together')),
                  const SizedBox(width: 8),
                  Expanded(child: _Stat(big: mark == null ? '∞' : '${mark.left}', label: mark == null ? 'all milestones' : 'days to Day ${mark.day}', accent: true)),
                  const SizedBox(width: 8),
                  Expanded(child: _Stat(big: inr(c.rings.length), label: 'rings')),
                ]),
              ),
              // Couple Rooms show only while the admin's "coupleRooms" switch is on (the web's useFeature)
              if (iAmIn) FeatureGate(name: 'coupleRooms', child: _CoupleRoomButton(coupleId: c.id)),
              if (iAmIn) const FeatureGate(name: 'coupleRooms', child: Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 0), child: CpPassChip(withNote: true))),
              if (!iAmIn) FeatureGate(name: 'coupleRooms', child: _CoupleRoomBadge(coupleId: c.id, names: (a?.name ?? '…', b?.name ?? '…'))),
              _CharmCard(c: c, myId: me),
              // Blessings
              Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
                child: Row(children: [
                  const Text('🙏', style: TextStyle(fontSize: 26)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${inr(c.blessings)} blessings', style: body(14, weight: FontWeight.w700)),
                      Text('A kind wish for the couple', style: body(11.5, color: P.cream.withValues(alpha: .55))),
                    ]),
                  ),
                  if (!iAmIn)
                    GestureDetector(
                      onTap: _busy
                          ? null
                          : () async {
                              final ok = await confirmDialog(context, 'Bless this couple?', '99 coins from your balance go to their love.', 'Bless');
                              if (ok) {
                                await _run(() => cpBless(c.id), '🙏 Blessed!');
                                if (mounted) SessionScope.read(context).refreshCoins();
                              }
                            },
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(gradient: LinearGradient(colors: [P.pink, P.gold]), borderRadius: BorderRadius.circular(99)),
                        child: Row(children: [
                          Text('Bless ', style: body(13, weight: FontWeight.w700, color: Colors.white)),
                          const CoinIcon(size: 14),
                          Text(' 99', style: body(13, weight: FontWeight.w700, color: Colors.white)),
                        ]),
                      ),
                    ),
                ]),
              ),
              // Tabs
              Container(
                margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white10)),
                child: Row(children: [
                  for (final (k, label) in const [('rings', 'Ring box'), ('gifts', 'Recent gifts')])
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _tab = k),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            gradient: _tab == k ? LinearGradient(colors: [Color(0xFFFFD1DD), P.gold]) : null,
                          ),
                          child: Text(label, textAlign: TextAlign.center, style: body(12.5, weight: FontWeight.w700, color: _tab == k ? P.ink : P.cream.withValues(alpha: .7))),
                        ),
                      ),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _tab == 'rings' ? _ringBox(c, counts, iAmIn, partner) : _gifts(),
                ),
              ),
              if (iAmIn) _ending(c, me),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _ringBox(CpFull c, Map<String, int> counts, bool iAmIn, String partner) => Column(key: const ValueKey('rings'), children: [
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: .82,
          children: [
            for (final e in counts.entries)
              Builder(builder: (_) {
                final info = _catalogue.where((r) => r.id == e.key).firstOrNull;
                final first = e.key == c.ring;
                final name = info?.name ?? builtInRings[e.key] ?? 'Ring';
                return GestureDetector(
                  onTap: !iAmIn || _busy || first ? null : () => _run(() => cpSetMainRing(e.key), '$name is now your main ring 💍'),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: first ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.pink.withValues(alpha: .25), P.gold.withValues(alpha: .1)]) : null,
                      color: first ? null : P.fg(.05),
                      border: Border.all(color: first ? P.gold : Colors.white10),
                    ),
                    child: Stack(clipBehavior: Clip.none, children: [
                      Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        CpRingArt(id: e.key, size: 54, catalogue: _catalogue),
                        const SizedBox(height: 4),
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, weight: FontWeight.w600)),
                        if (info != null)
                          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            const CoinIcon(size: 12),
                            const SizedBox(width: 2),
                            Text(inr(info.price), style: body(10.5, color: P.gold)),
                          ]),
                      ]),
                      if (first)
                        Positioned(
                          left: 2,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                            child: Text('MAIN', style: body(9, weight: FontWeight.w800, color: P.ink)),
                          ),
                        ),
                      Positioned(right: 2, top: -6, child: Text('×${e.value}', style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7)))),
                    ]),
                  ),
                );
              }),
          ],
        ),
        if (iAmIn) ...[
          const SizedBox(height: 8),
          Text('Tap a ring to make it your main ring. It shows on the CP page and your profiles.', textAlign: TextAlign.center, style: body(11.5, color: P.cream.withValues(alpha: .55))),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => openSheet(context,
                title: 'Add a ring',
                builder: (_) => _AddRingSheet(catalogue: _catalogue, partnerName: c.people[partner]?.name ?? 'your partner', onDone: _load)),
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(gradient: LinearGradient(colors: [P.pink, Color(0xFFFF9AB8)]), borderRadius: BorderRadius.circular(99)),
              child: Text('💍 Add a ring', style: body(14, weight: FontWeight.w700, color: Colors.white)),
            ),
          ),
        ],
      ]);

  Widget _gifts() {
    final list = _blessings;
    return Column(key: const ValueKey('gifts'), children: [
      if (list == null) Padding(padding: const EdgeInsets.all(24), child: Text('Loading…', style: body(13, color: P.muted))),
      if (list != null && list.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('No blessings yet.', style: body(13, color: P.muted))),
      for (final b in list ?? const <CpBlessing>[])
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
          child: Row(children: [
            _Face(p: b.by, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [
                  TextSpan(text: b.by.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' sent a blessing 🙏'),
                ]), style: body(12.5)),
                Text(_ago(b.createdAt), style: body(11, color: P.muted)),
              ]),
            ),
          ]),
        ),
    ]);
  }

  Widget _ending(CpFull c, String? me) {
    final er = c.endRequest;
    final theirs = er != null && er.by != me;
    final force = _force;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(children: [
        if (theirs)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.coral.withValues(alpha: .3))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Your partner asked to end the CP.', style: body(13)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _pill('Keep it', P.pink, Colors.white, () => _run(cpDeclineEnd, 'You kept your CP 💞'))),
                const SizedBox(width: 8),
                Expanded(
                  child: _pill('End it', P.fg(.1), P.cream, () async {
                    if (await confirmDialog(context, 'End your CP?', 'Your love level and ring box are lost. This can’t be undone.', 'End it')) await _run(cpAcceptEnd, 'CP ended');
                  }),
                ),
              ]),
            ]),
          )
        else if (er != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
            child: Column(children: [
              Text('You asked to end the CP. It ends only if your partner agrees.', textAlign: TextAlign.center, style: body(12.5, color: P.cream.withValues(alpha: .8))),
              const SizedBox(height: 8),
              _pill('Take it back', P.pink, Colors.white, () => _run(cpCancelEnd, 'Request taken back')),
            ]),
          )
        else
          GestureDetector(
            onTap: _busy
                ? null
                : () async {
                    if (await confirmDialog(context, 'End your CP?', 'Your CP only ends when your partner accepts. Until then everything stays as it is.', 'Send request')) {
                      await _run(cpEndRequest, 'Asked your partner to end the CP');
                    }
                  },
            child: SizedBox(
              height: 40,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(LucideIcons.heartCrack, size: 16, color: P.cream.withValues(alpha: .55)),
                const SizedBox(width: 6),
                Text('End CP', style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .55))),
              ]),
            ),
          ),
        if (force != null && force.enabled && !theirs)
          GestureDetector(
            onTap: _busy
                ? null
                : () async {
                    final ok = await confirmDialog(context, 'End this CP right now?',
                        "It costs ${inr(force.price)} coins. Your partner can't refuse, and your ring collection is removed. This can't be undone.", 'End now');
                    if (!ok) return;
                    await _run(cpForceEnd, 'CP ended');
                    if (mounted) SessionScope.read(context).refreshCoins();
                  },
            child: Container(
              height: 40,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.coral.withValues(alpha: .3))),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(LucideIcons.heartCrack, size: 16, color: P.coral),
                const SizedBox(width: 6),
                Text('End CP now · ', style: body(12.5, weight: FontWeight.w700, color: P.coral)),
                const CoinIcon(size: 14),
                Text(' ${inr(force.price)}', style: body(12.5, weight: FontWeight.w700, color: P.coral)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _pill(String label, Color bg, Color fg, VoidCallback onTap) => GestureDetector(
        onTap: _busy ? null : onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
          child: Text(label, style: body(13, weight: FontWeight.w700, color: fg)),
        ),
      );
}

/* ---------------- pieces ---------------- */

class _Face extends StatelessWidget {
  final CpPerson? p;
  final double size;
  const _Face({required this.p, this.size = 64});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFD98A), Color(0xFFFF7FA8)])),
        child: p?.avatarUrl != null
            ? Avatar(url: p!.avatarUrl, size: size)
            : Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface2),
                child: Text((p?.name ?? '?').characters.first.toUpperCase(), style: display(size * .4, weight: FontWeight.w800, color: Colors.white)),
              ),
      );
}

class _Stat extends StatelessWidget {
  final String big, label;
  final bool accent;
  const _Stat({required this.big, required this.label, this.accent = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: accent ? null : Colors.black.withValues(alpha: .3),
          gradient: accent ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.gold.withValues(alpha: .2), Colors.transparent]) : null,
          border: Border.all(color: accent ? P.gold.withValues(alpha: .4) : Colors.white10),
        ),
        child: Column(children: [
          Text(big, style: display(22, weight: FontWeight.w800, color: accent ? P.gold : P.cream)),
          Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
        ]),
      );
}

/// The heartbeat line between a face and the ring.
class _HeartLine extends StatefulWidget {
  const _HeartLine();
  @override
  State<_HeartLine> createState() => _HeartLineState();
}

class _HeartLineState extends State<_HeartLine> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(width: 44, height: 20, child: AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(painter: _BeatPainter(_c.value))));
}

class _BeatPainter extends CustomPainter {
  final double t;
  _BeatPainter(this.t);
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 48, sy = size.height / 20;
    final pts = const [Offset(0, 10), Offset(13, 10), Offset(16, 6), Offset(19.5, 17), Offset(23.5, 2), Offset(27, 15), Offset(30, 9), Offset(33, 12), Offset(48, 10)];
    final path = Path()..moveTo(pts[0].dx * sx, pts[0].dy * sy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx * sx, p.dy * sy);
    }
    final len = t < .6 ? .15 + (t / .6) * .85 : 1.0;
    final metric = path.computeMetrics().first;
    final part = metric.extractPath(0, metric.length * len);
    final op = .7 + .3 * math.sin(t * math.pi);
    canvas.drawPath(part, Paint()
      ..color = P.pink.withValues(alpha: op * .6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawPath(part, Paint()
      ..color = P.pink.withValues(alpha: op)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_BeatPainter o) => o.t != t;
}

class _Beat extends StatefulWidget {
  final Widget child;
  const _Beat({required this.child});
  @override
  State<_Beat> createState() => _BeatState();
}

class _BeatState extends State<_Beat> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (_, c) => Transform.scale(scale: 1 + .08 * math.sin(_c.value * math.pi), child: c), child: widget.child);
}

class _Swing extends StatefulWidget {
  final Widget child;
  const _Swing({required this.child});
  @override
  State<_Swing> createState() => _SwingState();
}

class _SwingState extends State<_Swing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, c) {
          final v = _c.value;
          return Transform.translate(offset: Offset(0, -5 * math.sin(v * math.pi)), child: Transform.rotate(angle: math.sin(v * 2 * math.pi) * .1, child: c));
        },
        child: widget.child,
      );
}

class _FloatingHearts extends StatefulWidget {
  const _FloatingHearts();
  @override
  State<_FloatingHearts> createState() => _FloatingHeartsState();
}

class _FloatingHeartsState extends State<_FloatingHearts> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) => AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Stack(children: [
            for (var i = 0; i < 10; i++)
              Builder(builder: (_) {
                final dur = 6 + i % 4;
                final secs = _c.value * 12 - i * .7;
                final t = ((secs % dur) + dur) % dur / dur;
                final op = t < .3 ? t / .3 * .9 : .9 * (1 - (t - .3) / .7);
                return Positioned(
                  left: box.maxWidth * ((i * 37) % 100) / 100,
                  bottom: -20 + t * 340,
                  child: Opacity(opacity: op.clamp(0.0, 1.0), child: Text(i % 3 == 0 ? '✨' : '💗', style: const TextStyle(fontSize: 14))),
                );
              }),
          ]),
        ),
      );
}

class _CoupleRoomButton extends StatefulWidget {
  final String coupleId;
  const _CoupleRoomButton({required this.coupleId});
  @override
  State<_CoupleRoomButton> createState() => _CoupleRoomButtonState();
}

class _CoupleRoomButtonState extends State<_CoupleRoomButton> {
  bool _busy = false;
  CpPass? _pass;

  @override
  void initState() {
    super.initState();
    cpPassVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    cpPassVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await cpMyPass();
      if (mounted) setState(() => _pass = p);
    } catch (_) {}
  }

  /// The Couple Room comes with the CP Room Pass.
  bool get _locked => _pass != null && !_pass!.active;

  Future<void> _open() async {
    if (_busy) return;
    if (_locked) return openCpPassSheet(context);
    setState(() => _busy = true);
    try {
      final room = await openCoupleRoomApi();
      if (mounted) await openRoom(context, room);
    } catch (e) {
      if (!mounted) return;
      if (e is ApiError && e.status == 402) {
        openCpPassSheet(context);
      } else {
        showToast(context, _err(e, "Couldn't open the Couple Room."));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _pass;
    final listed = RoomsStore.current?.rooms.any((r) => isCoupleRoom(r) && '${r.settings['cpCoupleId'] ?? ''}' == widget.coupleId) ?? false;
    return GestureDetector(
      onTap: _open,
      child: Opacity(
        opacity: _busy ? .7 : 1,
        child: _CoupleCard(
          colors: const [Color(0xFF5A1236), Color(0xFF2A0B22)],
          border: .4,
          scene: 'cp-stars',
          sceneOpacity: .7,
          icon: const CoupleIcon(lock: false),
          children: [
            Text(_busy ? 'Opening…' : _locked ? (p!.hadRewards || p.planName != null ? 'Renew CP Room Pass' : 'Get CP Room Pass') : 'Enter our Couple Room', style: display(16, weight: FontWeight.w800, color: Colors.white)),
            Text(
              _locked
                  ? (p!.pending ? 'Munshi ji aapka payment check kar rahe hain…' : '🔒 Couple Room + 4 rewards dono ke liye · 15 din se')
                  : listed
                      ? 'Your room is open · only you two can go in'
                      : 'A room just for you two: romantic scenes, CP gifts and quality time',
              style: body(11.5, color: Colors.white.withValues(alpha: .75)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A Couple Room card: one of the couple scenes moving faintly behind the medallion and the words.
class _CoupleCard extends StatelessWidget {
  final List<Color> colors;
  final double border, sceneOpacity;
  final String scene;
  final Widget icon;
  final List<Widget> children;
  const _CoupleCard({required this.colors, required this.border, required this.scene, required this.sceneOpacity, required this.icon, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          border: Border.all(color: const Color(0xFFFF8FB0).withValues(alpha: border)),
        ),
        child: Stack(children: [
          Positioned.fill(child: Opacity(opacity: sceneOpacity, child: CoupleBackdrop(scene: scene, mini: true))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              icon,
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)),
            ]),
          ),
        ]),
      );
}

class _CharmCard extends StatelessWidget {
  final CpFull c;
  final String? myId;
  const _CharmCard({required this.c, required this.myId});

  @override
  Widget build(BuildContext context) {
    final p = cpProgress(c.charm);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface2.withValues(alpha: 0.8), P.surface.withValues(alpha: 0.9)]),
        border: Border.all(color: P.goldLight.withValues(alpha: .35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CpBadgeImg(level: p.badge.level, size: 84),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CP LEVEL ${p.badge.level}', style: body(10.5, weight: FontWeight.w700, color: P.goldLight).copyWith(letterSpacing: 1.6)),
              Text(p.badge.name, style: display(20, weight: FontWeight.w800, color: Colors.white)),
              Row(children: [
                Icon(LucideIcons.sparkles, size: 14, color: P.goldLight),
                const SizedBox(width: 4),
                Text(inr(c.charm), style: body(13, weight: FontWeight.w700, color: const Color(0xFFFFD3E1))),
                Text(' Charm', style: body(13, weight: FontWeight.w600, color: Colors.white60)),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: Container(
            height: 10,
            color: Colors.white10,
            alignment: Alignment.centerLeft,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: p.progress),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOut,
              builder: (_, v, _) => FractionallySizedBox(
                widthFactor: v,
                child: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF5F94), Color(0xFFFF9AB8), P.goldLight]))),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (p.next case final next?)
          Row(children: [
            CpBadgeImg(level: next.level, size: 34, locked: true),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [
                  const TextSpan(text: 'Next: '),
                  TextSpan(text: 'Level ${next.level} · ${next.name}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ]), style: body(12, color: Colors.white70)),
                Text.rich(TextSpan(children: [
                  TextSpan(text: 'Needs ${inr(next.need)} · '),
                  TextSpan(text: '${inr(p.remaining)} to go', style: TextStyle(color: P.goldLight, fontWeight: FontWeight.w700)),
                ]), style: body(11, color: Colors.white70)),
              ]),
            ),
          ])
        else
          Text('Top level reached. Legendary! 👑', style: body(12, weight: FontWeight.w600, color: P.goldLight)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _mini(inr(c.giftCount), 'CP gifts sent', false)),
          const SizedBox(width: 8),
          Expanded(child: _mini(inr(c.giftCoins), 'gift value', true)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: GestureDetector(
              onTap: () => openSheet(context, title: 'CP badges', tall: true, builder: (_) => _BadgeCollection(c: c)),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF7FA8), P.goldLight]), borderRadius: BorderRadius.circular(99)),
                child: Text('All badges', style: body(13, weight: FontWeight.w800, color: P.surface2)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: () => openSheet(context, title: 'Charm history', tall: true, builder: (_) => _CharmHistory(c: c, myId: myId)),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white24)),
                child: Text('Charm history', style: body(13, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Center(child: Text('Only gifts you send each other add Charm.', style: body(11, color: Colors.white54))),
      ]),
    );
  }

  Widget _mini(String v, String label, bool coin) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (coin) ...[const CoinIcon(size: 14), const SizedBox(width: 4)],
            Text(v, style: display(16, weight: FontWeight.w800, color: coin ? P.goldLight : Colors.white)),
          ]),
          Text(label, style: body(10.5, color: Colors.white54)),
        ]),
      );
}

class _BadgeCollection extends StatefulWidget {
  final CpFull c;
  const _BadgeCollection({required this.c});
  @override
  State<_BadgeCollection> createState() => _BadgeCollectionState();
}

class _BadgeCollectionState extends State<_BadgeCollection> {
  int? _view;
  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final p = cpProgress(c.charm);
    final v = _view;
    if (v != null) {
      final b = cpBadgeOf(v);
      final locked = b.level > p.badge.level;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CpBadgeImg(level: b.level, size: 190, locked: locked),
          const SizedBox(height: 8),
          Text(b.name, style: display(22, weight: FontWeight.w800)),
          Text('Level ${b.level} · ${b.need > 0 ? '${inr(b.need)} Charm' : 'Where every couple starts'}', style: body(12.5, color: P.muted)),
          const SizedBox(height: 4),
          Text(locked ? '${inr(math.max(0, b.need - c.charm))} Charm to unlock' : 'Unlocked ${_shortDate(c.unlocks['${b.level}'])}', style: body(12, color: P.pink)),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => setState(() => _view = null),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(99)),
              child: Text('Back', style: body(13, weight: FontWeight.w700)),
            ),
          ),
        ]),
      );
    }
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: .78,
      children: [
        for (final b in cpBadges)
          Builder(builder: (_) {
            final on = b.level <= p.badge.level;
            final cur = b.level == p.badge.level;
            return GestureDetector(
              onTap: () => setState(() => _view = b.level),
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: on ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xFFFF7FA8).withValues(alpha: .15), P.goldLight.withValues(alpha: .1)]) : null,
                  color: on ? null : P.fg(.04),
                  border: Border.all(color: cur ? P.goldLight : on ? P.goldLight.withValues(alpha: .4) : Colors.white10, width: cur ? 2 : 1),
                ),
                child: Column(children: [
                  CpBadgeImg(level: b.level, size: 92, locked: !on),
                  const SizedBox(height: 6),
                  Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w700)),
                  Text('Lv ${b.level} · ${b.need > 0 ? '${inr(b.need)} Charm' : 'Start'}', style: body(11, color: P.muted)),
                  Text(on ? (cur ? 'Equipped' : 'Unlocked ${_shortDate(c.unlocks['${b.level}'])}') : 'Locked', style: body(10.5, weight: FontWeight.w600, color: on ? P.pink : P.muted)),
                ]),
              ),
            );
          }),
      ],
    );
  }
}

class _CharmHistory extends StatefulWidget {
  final CpFull c;
  final String? myId;
  const _CharmHistory({required this.c, required this.myId});
  @override
  State<_CharmHistory> createState() => _CharmHistoryState();
}

class _CharmHistoryState extends State<_CharmHistory> {
  String _filter = 'all';
  List<CpCharmEntry>? _rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _rows = null);
    final f = _filter;
    try {
      final r = await cpCharmHistory(f);
      if (mounted && f == _filter) setState(() => _rows = r);
    } catch (_) {
      if (mounted) setState(() => _rows = const []);
    }
  }

  String _name(String id) => id == widget.myId ? 'You' : (widget.c.people[id]?.name ?? 'Partner');

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white10)),
        child: Row(children: [
          for (final (k, label) in const [('all', 'All'), ('sent', 'Sent by me'), ('received', 'Received by me')])
            Expanded(
              child: GestureDetector(
                onTap: () {
                  _filter = k;
                  _load();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: _filter == k ? LinearGradient(colors: [Color(0xFFFFD1DD), P.goldLight]) : null),
                  child: Text(label, textAlign: TextAlign.center, style: body(12.5, weight: FontWeight.w700, color: _filter == k ? P.ink : P.cream.withValues(alpha: .7))),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      if (rows == null) Padding(padding: const EdgeInsets.all(32), child: Center(child: Text('Loading…', style: body(13, color: P.muted)))),
      if (rows != null && rows.isEmpty)
        Padding(padding: const EdgeInsets.all(32), child: Text('No Charm gifts yet. Send your partner a gift to start.', textAlign: TextAlign.center, style: body(13, color: P.muted))),
      for (final r in rows ?? const <CpCharmEntry>[])
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${_name(r.senderId)} → ${_name(r.receiverId)}', style: body(12.5, weight: FontWeight.w700)),
                  Text('${r.count > 1 ? '${r.count} × ' : ''}${r.giftName}', style: body(11.5, color: P.cream.withValues(alpha: .7))),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Row(children: [const CoinIcon(size: 12), const SizedBox(width: 4), Text(inr(r.coins), style: body(12, weight: FontWeight.w700, color: P.gold))]),
                Text('+${inr(r.charm)} Charm', style: body(12.5, weight: FontWeight.w800, color: const Color(0xFFFF9AB8))),
              ]),
            ]),
            if (r.at case final at?)
              Text('${at.day} ${_months[at.month - 1].substring(0, 3)}, ${at.hour % 12 == 0 ? 12 : at.hour % 12}:${at.minute.toString().padLeft(2, '0')} ${at.hour < 12 ? 'am' : 'pm'}',
                  style: body(10.5, color: P.muted)),
          ]),
        ),
    ]);
  }
}

class _ProposalCard extends StatelessWidget {
  final CpProposal p;
  final bool incoming, busy;
  final List<CpRingInfo> catalogue;
  final VoidCallback? onAccept, onDecline, onCancel;
  const _ProposalCard({required this.p, this.incoming = false, required this.busy, required this.catalogue, this.onAccept, this.onDecline, this.onCancel});

  @override
  Widget build(BuildContext context) {
    final left = (p.createdAt.add(const Duration(days: 7)).difference(DateTime.now()).inHours / 24).ceil();
    Widget btn(String label, IconData? icon, Gradient? g, Color? bg, VoidCallback? f) => GestureDetector(
          onTap: busy ? null : f,
          child: Container(
            height: 40,
            decoration: BoxDecoration(gradient: g, color: bg, borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) ...[Icon(icon, size: 16, color: Colors.white), const SizedBox(width: 4)],
              Text(label, style: body(13, weight: FontWeight.w700, color: Colors.white)),
            ]),
          ),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A1A36), P.surface2]),
        border: Border.all(color: P.pink.withValues(alpha: .4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CpRingArt(id: p.ringId, size: 52, catalogue: catalogue),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(incoming ? '${p.from.name} proposed to you!' : 'Waiting for ${p.to.name}…', style: body(14, weight: FontWeight.w700)),
              Text(left > 0 ? '$left day${left == 1 ? '' : 's'} left' : 'expiring', style: body(11.5, color: P.cream.withValues(alpha: .6))),
            ]),
          ),
        ]),
        if (p.message != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(12)),
            child: Text('“${p.message}”', style: body(12.5, color: P.cream.withValues(alpha: .85)).copyWith(fontStyle: FontStyle.italic)),
          ),
        const SizedBox(height: 12),
        if (incoming)
          Row(children: [
            Expanded(child: btn('Decline', LucideIcons.x, null, Colors.white10, onDecline)),
            const SizedBox(width: 8),
            Expanded(child: btn('Say yes', LucideIcons.check, LinearGradient(colors: [P.pink, P.gold]), null, onAccept)),
          ])
        else
          btn('Cancel proposal', null, null, Colors.white10, onCancel),
      ]),
    );
  }
}

class _AddRingSheet extends StatefulWidget {
  final List<CpRingInfo> catalogue;
  final String partnerName;
  final Future<void> Function() onDone;
  const _AddRingSheet({required this.catalogue, required this.partnerName, required this.onDone});
  @override
  State<_AddRingSheet> createState() => _AddRingSheetState();
}

class _AddRingSheetState extends State<_AddRingSheet> {
  Map<String, int> _bag = const {};
  String? _ring;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    cpBag().then((b) {
      if (!mounted) return;
      setState(() {
        _bag = b;
        _ring = b.keys.firstOrNull ?? widget.catalogue.firstOrNull?.id;
      });
    }, onError: (_) {
      if (mounted) setState(() => _ring = widget.catalogue.firstOrNull?.id);
    });
  }

  Future<void> _go() async {
    final ring = _ring;
    if (ring == null || _busy) return;
    final info = widget.catalogue.where((r) => r.id == ring).firstOrNull;
    final owned = _bag[ring] ?? 0;
    if (owned == 0) {
      final ok = await confirmDialog(context, 'Buy and add this ring?', '${inr(info?.price ?? 0)} coins for ${info?.name ?? 'the ring'}.', 'Buy & add');
      if (!ok) return;
    }
    setState(() => _busy = true);
    try {
      await cpAddRing(ring, owned > 0);
      if (!mounted) return;
      SessionScope.read(context).refreshCoins();
      showToast(context, '${info?.name ?? 'Ring'} added to your ring box 💍');
      Navigator.of(context).pop();
      unawaited(widget.onDone());
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't add the ring."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.catalogue.where((r) => r.onSale || (_bag[r.id] ?? 0) > 0).toList();
    final ring = _ring;
    final info = widget.catalogue.where((r) => r.id == ring).firstOrNull;
    final owned = ring == null ? 0 : (_bag[ring] ?? 0);
    final coins = SessionScope.of(context).coins ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('For you and ${widget.partnerName}.', style: body(12.5, color: P.muted)),
        const SizedBox(height: 8),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final r = list[i];
              final on = r.id == ring;
              return GestureDetector(
                onTap: () => setState(() => _ring = r.id),
                child: AnimatedScale(
                  scale: on ? 1.03 : 1,
                  duration: const Duration(milliseconds: 150),
                  child: Container(
                    width: 92,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: on ? P.pink.withValues(alpha: .15) : P.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: on ? P.pink : P.line),
                    ),
                    child: Column(children: [
                      CpRingArt(id: r.id, size: 46, catalogue: widget.catalogue),
                      Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w600)),
                      Text((_bag[r.id] ?? 0) > 0 ? 'You have ${_bag[r.id]}' : r.rarity, style: body(10, color: P.muted)),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const CoinIcon(size: 12),
                        const SizedBox(width: 2),
                        Text(inr(r.price), style: body(10.5, weight: FontWeight.w700, color: P.gold)),
                      ]),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: ring == null || _busy ? null : _go,
          child: Opacity(
            opacity: ring == null || _busy ? .5 : 1,
            child: Container(
              height: 48,
              decoration: BoxDecoration(gradient: LinearGradient(colors: [P.pink, P.gold]), borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (_busy)
                  Text('Adding…', style: body(15, weight: FontWeight.w700, color: Colors.white))
                else if (owned > 0)
                  Text('💍 Add from my bag', style: body(15, weight: FontWeight.w700, color: Colors.white))
                else ...[
                  Text('Buy & add · ', style: body(15, weight: FontWeight.w700, color: Colors.white)),
                  const CoinIcon(size: 16),
                  Text(' ${inr(info?.price ?? 0)}', style: body(15, weight: FontWeight.w700, color: Colors.white)),
                ],
              ]),
            ),
          ),
        ),
        if (owned == 0 && info != null)
          Padding(padding: const EdgeInsets.only(top: 8), child: Center(child: Text('Your balance: ${inr(coins)} coins', style: body(11, color: P.muted)))),
      ]),
    );
  }
}

class _LevelUp extends StatelessWidget {
  final int level, charm;
  const _LevelUp({required this.level, required this.charm});

  @override
  Widget build(BuildContext context) {
    final b = cpBadgeOf(level);
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: .6, end: 1),
        duration: const Duration(milliseconds: 500),
        curve: Curves.elasticOut,
        builder: (_, s, child) => Transform.scale(scale: s, child: child),
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 320,
            padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xE64A1D82), P.surface.withValues(alpha: 0.95)]),
              border: Border.all(color: P.goldLight.withValues(alpha: .7), width: 2),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('CP LEVEL UP!', style: body(11, weight: FontWeight.w700, color: P.goldLight).copyWith(letterSpacing: 2.2)),
              CpBadgeImg(level: b.level, size: 200),
              Text('Level ${b.level}', style: display(28, weight: FontWeight.w800, color: Colors.white)),
              Text(b.name, style: display(19, weight: FontWeight.w700, color: const Color(0xFFFFD3E1))),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(LucideIcons.sparkles, size: 16, color: P.goldLight),
                const SizedBox(width: 4),
                Text('${inr(charm)} Charm', style: body(13, weight: FontWeight.w700, color: P.goldLight)),
              ]),
              const SizedBox(height: 4),
              Text('New badge unlocked and equipped for both of you.', textAlign: TextAlign.center, style: body(11.5, color: Colors.white60)),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF7FA8), P.goldLight]), borderRadius: BorderRadius.circular(99)),
                  child: Text('Lovely!', style: body(14, weight: FontWeight.w800, color: P.surface2)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}


/// For everyone else on a couple's Love Home (the web's CoupleRoomBadge): "Aryan & Siddhi have a Couple Room", and
/// whether they're in it now. It can't be entered: tapping it just says it's only for the couple.
class _CoupleRoomBadge extends StatelessWidget {
  final String coupleId;
  final (String, String) names;
  const _CoupleRoomBadge({required this.coupleId, required this.names});

  @override
  Widget build(BuildContext context) {
    final store = RoomsStore.current;
    if (store == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final room = store.rooms.where((r) => isCoupleRoom(r) && '${r.settings['cpCoupleId'] ?? ''}' == coupleId).firstOrNull;
        if (room == null) return const SizedBox.shrink();
        final inside = (store.live?[room.id] ?? 0) > 0;
        return GestureDetector(
          onTap: () => showToast(context, '💞 Only ${names.$1} and ${names.$2} can enter their Couple Room'),
          child: _CoupleCard(
            colors: const [Color(0xFF3D0F28), Color(0xFF1A0816)],
            border: .3,
            scene: 'cp-roses',
            sceneOpacity: .6,
            icon: const CoupleIcon(),
            children: [
              Text('${names.$1} & ${names.$2} have a Couple Room', style: display(15, weight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 2),
              Row(children: [
                Icon(inside ? Icons.favorite : LucideIcons.lock, size: 12, color: inside ? const Color(0xFFFF5C8A) : const Color(0xFFF6D899)),
                const SizedBox(width: 4),
                Text(inside ? 'Spending time together now' : 'Only the couple can enter', style: body(11.5, color: Colors.white.withValues(alpha: .75))),
              ]),
            ],
          ),
        );
      },
    );
  }
}
