/// A Parivar's own page (ParivarHome + ParivarPreview in components/parivar/ParivarServer.tsx): its profile with
/// activeness, treasury, announcement, introduction and activity, and the Tasks, Members, News and Manage tabs. Before
/// joining you see the preview with Join / Apply.
library;

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/parivar/data/parivar_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/profile/ui/user_profile_screen.dart' show openUserProfile;
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast, confirmDialog;
import 'package:panchayat/features/parivar/ui/parivar_chat_screen.dart';
import 'package:panchayat/features/parivar/ui/parivar_extras.dart';
import 'package:panchayat/features/parivar/ui/parivar_ui.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

Future<void> openParivar(BuildContext context, String id) => pushPage(context, ParivarHomeScreen(id: id));

/// Your own Parivar opens on its chat, as on the website (its home if you aren't in it after all).
Future<void> openParivarChat(BuildContext context, String id) => pushPage(context, _ParivarChatGate(id: id));

class _ParivarChatGate extends StatefulWidget {
  final String id;
  const _ParivarChatGate({required this.id});

  @override
  State<_ParivarChatGate> createState() => _ParivarChatGateState();
}

class _ParivarChatGateState extends State<_ParivarChatGate> {
  /// Parivars opened since the app started, so the chat opens at once the next time.
  static final Map<String, ParivarProfile> _kept = {};
  late ParivarProfile? _p = _kept[widget.id];
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    parivarProfile(widget.id).then((p) {
      if (p.myRole != null) _kept[widget.id] = p;
      if (p.myRole == null) _kept.remove(widget.id);
      if (mounted) setState(() => _p = p);
    }, onError: (_) {
      if (mounted && _p == null) setState(() => _failed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    // The home screen shows the problem and tries again by itself
    if (_failed || (p != null && p.myRole == null)) return ParivarHomeScreen(id: widget.id);
    if (p == null) return Scaffold(backgroundColor: P.ink, body: Center(child: CircularProgressIndicator(strokeWidth: 2.4, color: P.gold)));
    return ParivarChatScreen(id: widget.id, profile: p);
  }
}

String errText(Object e, [String fallback = "That didn't work. Try again."]) => e is ApiError && e.message.isNotEmpty ? e.message : fallback;

class ParivarHomeScreen extends StatefulWidget {
  final String id;
  const ParivarHomeScreen({super.key, required this.id});

  @override
  State<ParivarHomeScreen> createState() => _ParivarHomeScreenState();
}

class _ParivarHomeScreenState extends State<ParivarHomeScreen> with AlwaysDark {
  ParivarProfile? _p;
  String _error = '';
  String _tab = 'profile';
  int _unread = 0;
  bool _busy = false;
  Timer? _timer, _tick;
  PvTasks? _wk;
  PvKavach? _kv;
  PvTreasure? _trs;
  DateTime _trLoadedAt = DateTime.now();
  List<PvInventoryRow> _store = const [];
  List<PvChestSent> _sent = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (_trs?.chests.any((c) => c.status == 'TREASURE' && !c.ready && c.secondsLeft > 0) ?? false)) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await parivarProfile(widget.id);
      if (!mounted) return;
      final first = _p == null || _p!.funds != p.funds || _p!.exp != p.exp || (_p!.myRole == null) != (p.myRole == null);
      setState(() {
        _p = p;
        _error = '';
      });
      if (p.myRole != null) {
        parivarUnread(widget.id).then((u) => mounted ? setState(() => _unread = u) : null).catchError((_) => null);
        if (first) _loadExtras();
      }
    } catch (e) {
      if (mounted) setState(() => _error = errText(e, "Couldn't load this Parivar."));
    }
  }

  void _loadExtras() {
    final id = widget.id;
    parivarTasks(id).then((v) => mounted ? setState(() => _wk = v) : null).catchError((_) => null);
    parivarKavach(id).then((v) => mounted ? setState(() => _kv = v) : null).catchError((_) => null);
    parivarInventory(id).then((v) => mounted ? setState(() => _store = v) : null).catchError((_) => null);
    parivarChestsSent(id).then((v) => mounted ? setState(() => _sent = v) : null).catchError((_) => null);
    parivarTreasure(id).then((v) {
      if (mounted) {
        setState(() {
          _trs = v;
          _trLoadedAt = DateTime.now();
        });
      }
    }).catchError((_) => null);
  }

  void _changed() {
    _load();
    _loadExtras();
  }

  Future<void> _run(Future<void> Function() f, [String? ok]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      if (ok != null && mounted) showToast(context, ok);
      await _load();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int _trLeft(PvTreasureChest c) => c.ready ? 0 : (c.secondsLeft - DateTime.now().difference(_trLoadedAt).inSeconds).clamp(0, 1 << 31);

  Future<void> _levelUp(ParivarProfile p) async {
    final lu = p.levelUp!;
    final ok = await confirmDialog(
      context,
      'Level up to ${lu.level}?',
      lu.spendAll ? 'The whole family fund (${pvN(lu.fundUsed == 0 ? p.funds : lu.fundUsed)}) will be used and the fund starts again from 0.' : '${pvN(lu.fundNeeded)} will be taken from the family fund.',
      'Level up',
    );
    if (ok) _run(() => parivarLevelUp(p.id), 'Your Parivar is now level ${lu.level}');
  }

  void _updateNow(ParivarProfile p) {
    final lu = p.levelUp;
    if (lu == null) return;
    if (!lu.ready) {
      showToast(context, 'Family fund needs ${pvN((lu.fundNeeded - p.funds).clamp(0, 1 << 31))} more. Donate to the fund, then level up.');
      _donate(p);
    } else if (p.myRole == 'LEADER') {
      _levelUp(p);
    } else {
      showToast(context, 'Ready! Only the Mukhiya can level the Parivar up.');
    }
  }

  void _donate(ParivarProfile p) => openSheet<void>(context, title: 'Donate to the Parivar', builder: (_) => _DonateForm(funds: p.funds, id: p.id, onDone: _changed));

  void _sheet(String k, ParivarProfile p, {String? giftTo}) {
    switch (k) {
      case 'chat':
        pushPage(context, ParivarChatScreen(id: p.id, profile: p, fromHome: true)).then((_) => _load());
      case 'gift':
        openParivarGift(context, p, toId: giftTo, onSent: _load);
      default:
        openParivarFeature(context, k, p, onChanged: _changed, onGo: (s) => _sheet(s, p));
    }
  }

  void _menu(ParivarProfile p) => openSheet<void>(
        context,
        title: p.name,
        builder: (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _MenuRow(icon: LucideIcons.messageCircle, label: 'Parivar chat', onTap: () {
              Navigator.pop(ctx);
              _sheet('chat', p);
            }),
            _MenuRow(icon: LucideIcons.trophy, label: 'Rankings', onTap: () {
              Navigator.pop(ctx);
              pushPage(context, const ParivarRankingScreen());
            }),
            if (p.myRole != 'LEADER')
              _MenuRow(
                icon: LucideIcons.logOut,
                label: 'Leave Parivar',
                danger: true,
                onTap: () async {
                  Navigator.pop(ctx);
                  if (await confirmDialog(context, 'Leave ${p.name}?', 'You can apply again later.', 'Leave')) {
                    _run(() async {
                      await parivarLeave();
                      if (mounted) Navigator.of(context).pop();
                    }, 'You left the Parivar');
                  }
                },
              ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (p == null) {
      return SubPage(
        title: 'Parivar',
        child: _error.isNotEmpty
            ? GestureDetector(
                onTap: _load,
                child: Container(
                  margin: const EdgeInsets.fromLTRB(24, 40, 24, 0),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
                  child: Text('$_error Tap to retry.', textAlign: TextAlign.center, style: body(13, color: P.coral)),
                ),
              )
            : Padding(padding: EdgeInsets.only(top: 96), child: Align(alignment: Alignment.topCenter, child: CircularProgressIndicator(color: P.gold, strokeWidth: 2))),
      );
    }
    if (p.myRole == null) return _Preview(p: p, busy: _busy, run: _run);

    final tabs = [
      ('profile', 'Profile'),
      ('tasks', 'Tasks'),
      ('members', 'Members ${p.memberCount}'),
      ('news', _unread > 0 ? 'News ($_unread)' : 'News'),
      ('manage', p.pendingApplications > 0 ? 'Manage (${p.pendingApplications})' : 'Manage'),
    ];
    return Scaffold(
      backgroundColor: P.surface,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface2, P.surface, P.surface]),
        ),
        child: Column(children: [
          Container(
            color: P.surface2.withValues(alpha: 0.9),
            child: SafeArea(
              bottom: false,
              child: Column(children: [
                SizedBox(
                  height: 56,
                  child: Row(children: [
                    IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(LucideIcons.chevronLeft, size: 26, color: P.cream)),
                    const SizedBox(width: 40),
                    Expanded(child: Text('Parivar', textAlign: TextAlign.center, style: display(18, weight: FontWeight.w800))),
                    IconButton(onPressed: () => pushPage(context, const ParivarRankingScreen()), icon: const RewardArt('PODIUM', size: 26)),
                    IconButton(onPressed: () => _menu(p), icon: Icon(LucideIcons.ellipsis, size: 20, color: P.cream)),
                  ]),
                ),
                Container(
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: P.fg(.07)))),
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
                    for (final (k, label) in tabs)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _tab = k),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text(label, style: display(15, weight: FontWeight.w800, color: _tab == k ? P.cream : P.cream.withValues(alpha: .45))),
                            const SizedBox(height: 5),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: _tab == k ? 24 : 0,
                              height: 3,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: LinearGradient(colors: [P.goldLight, P.goldDeep])),
                            ),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: switch (_tab) {
                  'tasks' => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
                      TasksTab(p: p, onChanged: _changed, onGo: (m) {
                        if (m == 'CHEERS') {
                          _sheet('cheer', p);
                        } else if (m == 'GIFT_EXP') {
                          _sheet('gift', p);
                        } else if (m == 'DONATED_COINS') {
                          _donate(p);
                        }
                      }),
                    ]),
                  'members' => _MembersPanel(p: p, busy: _busy, run: _run, onGift: (uid) => _sheet('gift', p, giftTo: uid)),
                  'news' => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [NewsTab(p: p, onChanged: _changed)]),
                  'manage' => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [_ManageTab(p: p, busy: _busy, run: _run)]),
                  _ => _profileTab(p),
                },
              ),
            ),
          ),
          // Bottom bar: family chat, Gacha and the rest of the features
          Container(
            decoration: BoxDecoration(color: P.surface.withValues(alpha: 0.95), border: Border(top: BorderSide(color: P.fg(.07)))),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  GestureDetector(
                    onTap: () => _sheet('chat', p),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Stack(alignment: Alignment.center, children: [
                        const RewardArt('P_CHAT', size: 36),
                        if (_unread > 0)
                          Positioned(
                            top: 4,
                            right: 4,
                            child: Container(width: 10, height: 10, decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle, border: Border.all(color: P.surface, width: 2))),
                          ),
                      ]),
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => _sheet('gacha', p),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const _Wobble(child: RewardArt('P_DICE', size: 42)),
                      Transform.translate(
                        offset: const Offset(0, -4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE08A), Color(0xFFE0A842)]),
                          ),
                          child: Text('Gacha', style: body(10, weight: FontWeight.w800, color: P.surface2)),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: () => openFeatureTiles(context, p, (k) => _sheet(k, p)),
                    child: Container(
                      width: 44,
                      height: 44,
                      margin: const EdgeInsets.only(bottom: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(15),
                        gradient: RadialGradient(center: Alignment(0, -.3), colors: [Color(0xFF5A2A1C), P.surface2]),
                        border: Border.all(color: P.gold.withValues(alpha: .45)),
                      ),
                      child: Icon(LucideIcons.plus, color: P.gold, size: 24),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _profileTab(ParivarProfile p) {
    final nextPct = p.nextLevelExp == null || p.nextLevelExp == 0 ? 1.0 : (p.exp / p.nextLevelExp!).clamp(0.0, 1.0);
    final lu = p.levelUp;
    final kavachStock = (_kv?.types ?? const <PvKavachType>[]).fold<int>(0, (a, t) => a + t.owned);
    final storeChests = _store.where((r) => r.kind == 'CHEST' && r.qty > 0).toList();
    final openSent = _sent.where((c) => c.status == 'OPEN').toList();
    final trChests = _trs?.chests ?? const <PvTreasureChest>[];
    final lead = p.leader;
    final created = DateTime.tryParse(p.createdAt);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final color = pvHex(p.color);
    return RefreshIndicator(
      color: P.gold,
      backgroundColor: P.surface,
      onRefresh: () async {
        await _load();
        _loadExtras();
      },
      child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
        // Banner and emblem
        Stack(clipBehavior: Clip.none, children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            height: 84,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: P.gold.withValues(alpha: .35)),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.surface2, P.surface2, P.surface], stops: [0, .7, 1]),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: RadialGradient(center: const Alignment(.7, -1), radius: 1.2, colors: [color.withValues(alpha: .4), color.withValues(alpha: 0)], stops: const [0, .7]),
              ),
            ),
          ),
        ]),
        Transform.translate(
          offset: const Offset(0, -36),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: P.surface,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: P.gold.withValues(alpha: .7), width: 2),
                  boxShadow: [BoxShadow(color: const Color(0x1F000000), blurRadius: 28, spreadRadius: -6)],
                ),
                child: PvEmblem(emblem: p.emblem, color: p.color, logoUrl: p.logoUrl, frame: p.frame, size: 80),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(21, weight: FontWeight.w800)),
                      _LevelShield(level: p.level),
                      SignBadge(sign: p.sign, frame: p.frame, height: 30),
                    ]),
                    const SizedBox(height: 6),
                    Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: '${p.code}'));
                          showToast(context, 'ID copied');
                        },
                        child: Text('ID: ${p.code}', style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .5))),
                      ),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(LucideIcons.usersRound, size: 14, color: P.cream.withValues(alpha: .5)),
                        const SizedBox(width: 4),
                        Text('${pvN(p.memberCount)}/${pvN(p.capacity)}', style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .5))),
                      ]),
                      if (p.weekRank != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: LinearGradient(colors: [P.goldLight, P.gold])),
                          child: Text('Weekly Rank ${p.weekRank}', style: body(10.5, weight: FontWeight.w800, color: P.onGold)),
                        ),
                    ]),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        Transform.translate(
          offset: const Offset(0, -20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              for (final (i, (k, v)) in [
                ('Members', pvN(p.memberCount)),
                ('Level', '${p.level}'),
                ('Week rank', p.weekRank != null ? '#${p.weekRank}' : '–'),
                ('Total rank', p.totalRank != null ? '#${p.totalRank}' : '–'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: pnCard(radius: 16),
                    child: Column(children: [
                      Text(v, style: display(17, weight: FontWeight.w900)),
                      Text(k, style: body(10.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .55))),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ),
        // Activeness
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const PvSectionTitle('Activeness'),
              const SizedBox(width: 8),
              const Spacer(),
              const RewardArt('FLAME', size: 18),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${pvN(p.nextLevelExp != null ? (p.exp < p.nextLevelExp! ? p.exp : p.nextLevelExp!) : p.exp)}${p.nextLevelExp != null ? '/${pvN(p.nextLevelExp!)}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: body(14, weight: FontWeight.w800, color: P.cream.withValues(alpha: .8)),
                ),
              ),
              if (lu?.expOk == true) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: _busy ? null : () => _updateNow(p),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: LinearGradient(colors: [P.goldLight, P.gold])),
                    child: Text('Update', style: body(12.5, weight: FontWeight.w800, color: P.onGold)),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              PvPlus(onTap: () => _sheet('cheer', p)),
            ]),
            const SizedBox(height: 12),
            Stack(clipBehavior: Clip.none, children: [
              Container(height: 10, decoration: BoxDecoration(color: P.fg(.07), borderRadius: BorderRadius.circular(99))),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: nextPct),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => FractionallySizedBox(
                  widthFactor: v,
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: const LinearGradient(colors: [Color(0xFFFFCF6B), Color(0xFFFFB347), Color(0xFFF2862E)]),
                      boxShadow: const [BoxShadow(color: Color(0x59FFB347), blurRadius: 10)],
                    ),
                  ),
                ),
              ),
              for (final t in const [.25, .5, .75])
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: -6,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: t,
                    child: Align(alignment: Alignment.centerRight, child: Container(width: 1, height: 6, color: P.cream.withValues(alpha: .2))),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Text(
              p.nextLevelExp == null
                  ? 'Your Parivar is at the top level 🏆'
                  : lu?.expOk == true
                      ? lu!.fundOk
                          ? 'Activeness complete ✓ · Level ${lu.level} is ready'
                          : 'Activeness complete ✓ · Fill the family fund to level up to Lv.${p.level + 1}'
                      : 'Next level Lv.${p.level + 1}: ${pvN(p.nextLevelExp!)} activeness',
              style: body(11.5, color: P.cream.withValues(alpha: .45)),
            ),
            const SizedBox(height: 12),
            _WeeklyActiveness(p: p, tr: _trs, wk: _wk, onOpen: () => _sheet('treasure', p)),
            if (lu != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.fg(.08))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [const RewardArt('EXP', size: 20), const SizedBox(width: 8), Text('Level ${lu.level} needs both', style: body(13, weight: FontWeight.w800))]),
                  const SizedBox(height: 8),
                  _Need(ok: lu.expOk, text: 'Activity ${lakhCr(p.exp < lu.expNeeded ? p.exp : lu.expNeeded)} / ${lakhCr(lu.expNeeded)}'),
                  const SizedBox(height: 6),
                  _Need(ok: lu.fundOk, text: 'Family fund ${lakhCr(p.funds < lu.fundNeeded ? p.funds : lu.fundNeeded)} / ${lakhCr(lu.fundNeeded)}'),
                  if (lu.ready)
                    p.myRole == 'LEADER'
                        ? Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: PvGoldButton('Level up to ${lu.level} · uses ${lu.spendAll ? 'all the fund' : '${pvN(lu.fundNeeded)} fund'}',
                                height: 44, fontSize: 14, onTap: _busy ? null : () => _levelUp(p)),
                          )
                        : Padding(padding: const EdgeInsets.only(top: 8), child: Text('Ready! The Mukhiya can level the Parivar up now.', style: body(11.5, color: P.gold)))
                  else if (lu.expOk) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Activeness is complete. Add ${pvN((lu.fundNeeded - p.funds).clamp(0, 1 << 31))} more to the family fund, then the Mukhiya can level up. Activeness stops here until you level up.',
                        style: body(12, weight: FontWeight.w700, color: P.gold, height: 1.35),
                      ),
                    ),
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: () => _donate(p),
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: P.fg(.1), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .4))),
                        child: Text('Donate to the fund', style: body(13, weight: FontWeight.w800, color: P.gold)),
                      ),
                    ),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('The Parivar levels up only when the Mukhiya presses Level up, after both are complete. Levelling up uses the family fund.',
                          style: body(11.5, color: P.cream.withValues(alpha: .45), height: 1.35)),
                    ),
                ]),
              ),
            ],
          ]),
        ),
        const PvBand(),
        // Treasury
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(children: [
            Row(children: [
              const PvSectionTitle('Treasury'),
              const SizedBox(width: 12),
              Expanded(
                child: Row(children: [
                  Opacity(opacity: _kv?.active != null || kavachStock > 0 ? 1 : .5, child: const RewardArt('BARRIER', size: 18)),
                  const SizedBox(width: 4),
                  Text('Kavach', style: body(12.5, weight: FontWeight.w800, color: P.cream.withValues(alpha: _kv?.active != null || kavachStock > 0 ? .7 : .4))),
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(color: kavachStock > 0 ? P.gold.withValues(alpha: .2) : P.fg(.1), borderRadius: BorderRadius.circular(99)),
                    child: Text('×$kavachStock', style: body(11, weight: FontWeight.w800, color: kavachStock > 0 ? P.gold : P.cream.withValues(alpha: .5))),
                  ),
                  if (_kv?.active != null)
                    Flexible(child: Text(' · on: ${_kv!.active!.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .55)))),
                ]),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
                decoration: BoxDecoration(color: P.fg(.07), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.fg(.1))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const RewardArt('FUNDS', size: 22),
                  const SizedBox(width: 6),
                  Text(pvN(p.funds), style: body(14, weight: FontWeight.w800)),
                  const SizedBox(width: 6),
                  PvPlus(onTap: () => _donate(p)),
                ]),
              ),
            ]),
            const SizedBox(height: 12),
            SizedBox(
              height: 110,
              child: Row(children: [
                GestureDetector(
                  onTap: () => _sheet('chests', p),
                  child: SizedBox(
                    width: 84,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Opacity(opacity: .45, child: ColorFiltered(colorFilter: _grey, child: RewardArt('CHEST', size: 54))),
                      const SizedBox(height: 6),
                      Text('To Unlock', style: body(12.5, weight: FontWeight.w800, color: P.cream.withValues(alpha: .5))),
                    ]),
                  ),
                ),
                Container(width: 2, margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8), color: P.fg(.1)),
                Expanded(
                  child: trChests.isEmpty && storeChests.isEmpty && openSent.isEmpty
                      ? Center(child: Text('No chest', style: body(14, weight: FontWeight.w800, color: P.cream.withValues(alpha: .4))))
                      : ListView(scrollDirection: Axis.horizontal, children: [
                          for (final c in trChests)
                            _ChestTile(
                              art: ChestArt(tier: c.tier, size: 54, open: c.status == 'TREASURE' && _trLeft(c) <= 0),
                              label: c.status == 'AVAILABLE' ? 'To claim' : _trLeft(c) <= 0 ? 'Unlocked' : 'Unlocking',
                              color: c.status == 'AVAILABLE' ? P.gold : _trLeft(c) <= 0 ? const Color(0xFF7FE0A0) : P.cream.withValues(alpha: .5),
                              onTap: () => _sheet('treasure', p),
                            ),
                          for (final t in storeChests)
                            _ChestTile(art: const RewardArt('CHEST', size: 54), label: t.name ?? 'Chest', color: P.cream.withValues(alpha: .6), badge: '×${t.qty}', onTap: () => _sheet('chests', p)),
                          for (final _ in openSent) _ChestTile(art: const RewardArt('CHEST', size: 54), label: 'Open', color: const Color(0xFF7FE0A0), onTap: () => _sheet('chests', p)),
                        ]),
                ),
              ]),
            ),
          ]),
        ),
        const PvBand(),
        // Announcement
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const PvSectionTitle('Announcement'),
              const Spacer(),
              if (p.can('EDIT_ANNOUNCEMENT'))
                IconButton(
                  onPressed: () => openSheet<void>(context,
                      title: 'Announcement', builder: (ctx) => Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: AnnouncementEditor(p: p, onSave: (t) => _run(() async {
                            await parivarUpdate(p.id, {'announcement': t});
                            if (ctx.mounted) Navigator.pop(ctx);
                          }, 'Announcement saved')))),
                  icon: Icon(LucideIcons.pencil, size: 16, color: P.gold),
                ),
            ]),
            const SizedBox(height: 16),
            Transform.rotate(
              angle: -0.0105,
              child: Stack(clipBehavior: Clip.none, children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.only(topLeft: Radius.circular(14), topRight: Radius.circular(18), bottomRight: Radius.circular(16), bottomLeft: Radius.circular(20)),
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFBF1DC), Color(0xFFF1E0BD)]),
                    boxShadow: [BoxShadow(color: Color(0xBF000000), blurRadius: 24, offset: Offset(0, 10), spreadRadius: -10)],
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(
                      (p.announcement ?? '').isNotEmpty ? p.announcement! : (p.can('EDIT_ANNOUNCEMENT') ? 'Write something for your members.' : 'No announcement yet.'),
                      style: body(14, weight: FontWeight.w600, color: const Color(0xFF3A2612), height: 1.6),
                    ),
                    if (lead != null && (p.announcement ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('— ${lead.name}', textAlign: TextAlign.right, style: _script(19, const Color(0xFF8A5412))),
                      ),
                  ]),
                ),
                const Positioned(top: -12, left: 0, right: 0, child: Center(child: _Pin())),
              ]),
            ),
          ]),
        ),
        const PvBand(),
        // Introduction
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const PvSectionTitle('Introduction'),
            const SizedBox(height: 12),
            Stack(children: [
              Positioned(right: 0, top: 0, child: Icon(LucideIcons.quote, size: 32, color: P.gold.withValues(alpha: .15))),
              Padding(
                padding: const EdgeInsets.only(right: 32),
                child: Text((p.intro ?? '').isNotEmpty ? p.intro! : "This Parivar hasn't written an introduction yet.",
                    style: body(14, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7), height: 1.6)),
              ),
            ]),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: P.fg(.12)))),
              child: Row(children: [
                if (lead != null) ...[
                  PvAvatar(name: lead.name, url: lead.avatarUrl, size: 22),
                  const SizedBox(width: 8),
                  Text('Led by ', style: body(11.5, color: P.cream.withValues(alpha: .5))),
                  Flexible(child: Text(lead.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _script(16, P.gold))),
                ],
                const Spacer(),
                if (created != null) Text('Since ${months[created.month - 1]} ${created.year}', style: body(11.5, color: P.cream.withValues(alpha: .5))),
              ]),
            ),
          ]),
        ),
        const PvBand(),
        // Activity
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const PvSectionTitle('Activity'),
            const SizedBox(height: 8),
            if (p.activity.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('Nothing yet. Gifts between members and donations show here.', textAlign: TextAlign.center, style: body(12.5, color: P.cream.withValues(alpha: .45)))),
              )
            else
              for (final a in p.activity) _ActivityRow(a: a),
          ]),
        ),
      ]),
    );
  }
}

TextStyle _script(double size, Color color) => TextStyle(fontFamily: 'Georgia', fontStyle: FontStyle.italic, fontSize: size, fontWeight: FontWeight.w700, color: color, height: 1);

const _grey = ColorFilter.matrix([0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0, 0, 0, 1, 0]);

class _Wobble extends StatefulWidget {
  final Widget child;
  const _Wobble({required this.child});

  @override
  State<_Wobble> createState() => _WobbleState();
}

class _WobbleState extends State<_Wobble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final t = _c.value * 4.1;
          double a = 0;
          if (t < 1.6) {
            final k = t / 1.6;
            a = k < 1 / 3 ? -6 * (k * 3) : k < 2 / 3 ? -6 + 12 * ((k - 1 / 3) * 3) : 6 - 6 * ((k - 2 / 3) * 3);
          }
          return Transform.rotate(angle: a * 3.14159 / 180, child: child);
        },
        child: widget.child,
      );
}

class _Pin extends StatelessWidget {
  const _Pin();

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: .1,
        child: CustomPaint(size: const Size(22, 26), painter: _PinPainter()),
      );
}

class _PinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(const Offset(11, 14.5), const Offset(11, 24.5), Paint()
      ..color = const Color(0xFF7A6A58)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(const Offset(11, 9), 6.5, Paint()..color = Colors.black26);
    canvas.drawCircle(const Offset(11, 8), 6.5, Paint()..color = const Color(0xFFE0456B));
    canvas.drawCircle(const Offset(9, 6), 2, Paint()..color = P.cream.withValues(alpha: .55));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LevelShield extends StatelessWidget {
  final int level;
  final List<Color> colors;
  const _LevelShield({required this.level, this.colors = const [Color(0xFF3FD18F), Color(0xFF1F9A63)]});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(LucideIcons.shield, size: 12, color: Colors.white),
          const SizedBox(width: 2),
          Text('$level', style: body(11, weight: FontWeight.w800, color: Colors.white)),
        ]),
      );
}

class _Need extends StatelessWidget {
  final bool ok;
  final String text;
  const _Need({required this.ok, required this.text});

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: ok ? const Color(0xFF7FE0A0) : null, border: ok ? null : Border.all(color: P.cream.withValues(alpha: .3))),
          child: ok ? Text('✓', style: body(10, color: P.ink, weight: FontWeight.w800)) : null,
        ),
        const SizedBox(width: 8),
        Text(text, style: body(12, weight: FontWeight.w600, color: ok ? const Color(0xFF7FE0A0) : P.cream.withValues(alpha: .65))),
      ]);
}

class _ChestTile extends StatelessWidget {
  final Widget art;
  final String label;
  final Color color;
  final String? badge;
  final VoidCallback onTap;
  const _ChestTile({required this.art, required this.label, required this.color, this.badge, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 74,
          child: Stack(children: [
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              art,
              const SizedBox(height: 6),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w800, color: color)),
            ]),
            if (badge != null)
              Positioned(
                right: 4,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
                  child: Text(badge!, style: body(10, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
          ]),
        ),
      );
}

class _ActivityRow extends StatelessWidget {
  final PvFeed a;
  const _ActivityRow({required this.a});

  @override
  Widget build(BuildContext context) {
    final kind = '${a.kind} ${a.text}'.toLowerCase();
    final art = kind.contains('gacha')
        ? 'P_DICE'
        : kind.contains('donat')
            ? 'FUNDS'
            : kind.contains('join') || kind.contains('creat')
                ? 'P_THALI'
                : kind.contains('kavach') || kind.contains('shield')
                    ? 'P_KAVACH'
                    : kind.contains('cheer')
                        ? 'P_DHOL'
                        : kind.contains('chest')
                            ? 'P_CHEST'
                            : kind.contains('chori') || kind.contains('raid')
                                ? 'P_MASK'
                                : kind.contains('gift') || kind.contains('sent')
                                    ? 'P_GIFT'
                                    : kind.contains('level')
                                        ? 'P_ANAAR'
                                        : 'EXP';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        SizedBox(
          width: 44,
          height: 44,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface),
              child: PvAvatar(name: a.who ?? '?', url: a.whoAvatar, size: 38),
            ),
            Positioned(
              right: -6,
              bottom: -6,
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(center: Alignment(0, -.3), colors: [Color(0xFF5A2A1C), P.surface2]),
                  border: Border.all(color: P.gold.withValues(alpha: .6), width: 1.5),
                ),
                child: RewardArt(art, size: 18),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: a.who ?? 'Someone', style: body(13, weight: FontWeight.w700)),
                TextSpan(text: ' ${a.text}'),
                if (a.other != null) ...[const TextSpan(text: ' to '), TextSpan(text: a.other, style: body(13, weight: FontWeight.w700))],
              ]),
              style: body(13, color: P.cream.withValues(alpha: .85), height: 1.3),
            ),
            Text(pvAgo(a.at), style: body(11, color: P.cream.withValues(alpha: .4))),
          ]),
        ),
        if (a.exp > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: P.gold.withValues(alpha: .12), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .25))),
            child: Text('+${pvN(a.exp)}', style: body(11, weight: FontWeight.w800, color: P.gold)),
          ),
      ]),
    );
  }
}

/// The weekly activity card: one chest per Family Treasure target. Tap to open the Treasure.
class _WeeklyActiveness extends StatelessWidget {
  final ParivarProfile p;
  final PvTreasure? tr;
  final PvTasks? wk;
  final VoidCallback onOpen;
  const _WeeklyActiveness({required this.p, required this.tr, required this.wk, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final tiers = (tr?.tiers ?? const <PvTreasureTier>[]).where((t) => t.enabled).toList()..sort((a, b) => a.target.compareTo(b.target));
    final week = tr?.weekActivity ?? wk?.weekExp ?? p.weekExp;
    String short(int v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}K' : '$v';
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: P.fg(.045),
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(18), topRight: Radius.circular(14), bottomRight: Radius.circular(18), bottomLeft: Radius.circular(14)),
        border: Border.all(color: P.fg(.07)),
      ),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Transform.rotate(
            angle: -0.026,
            child: Container(
              width: 112,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF6E4), Color(0xFFF0DCB4)]),
                boxShadow: const [BoxShadow(color: Color(0xB3000000), blurRadius: 14, offset: Offset(0, 6), spreadRadius: -6)],
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('Weekly Activeness', style: body(10.5, weight: FontWeight.w800, color: const Color(0xFF6B4A22))),
                FittedBox(child: Text(pvN(week), style: display(24, weight: FontWeight.w800, color: P.onGold))),
                Text('Refresh on Mon. 0:00', style: body(9.5, weight: FontWeight.w700, color: const Color(0xFF8A6A42))),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: tiers.isEmpty
                ? Center(child: Text('Weekly chests appear here when the admin adds them.', textAlign: TextAlign.center, style: body(11.5, color: P.cream.withValues(alpha: .5))))
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final t in tiers)
                        Builder(builder: (_) {
                          final reached = t.earnedThisWeek || week >= t.target;
                          final waiting = (tr?.chests ?? const <PvTreasureChest>[]).any((c) => c.tier == t.code && c.status == 'AVAILABLE');
                          return GestureDetector(
                            onTap: onOpen,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Stack(clipBehavior: Clip.none, children: [
                                Column(mainAxisSize: MainAxisSize.min, children: [
                                  Opacity(opacity: reached ? 1 : .55, child: ChestArt(tier: t.code, size: 46)),
                                  Text(short(t.target), style: body(12, weight: FontWeight.w800, color: reached ? P.gold : P.cream.withValues(alpha: .45))),
                                ]),
                                if (waiting)
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: Container(
                                        width: 12,
                                        height: 12,
                                        decoration: BoxDecoration(color: const Color(0xFFFF4D4F), shape: BoxShape.circle, border: Border.all(color: P.surface, width: 2))),
                                  )
                                else if (t.earnedThisWeek)
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: Container(
                                      width: 16,
                                      height: 16,
                                      decoration: BoxDecoration(color: P.speak, shape: BoxShape.circle),
                                      child: Icon(LucideIcons.check, size: 12, color: P.ink),
                                    ),
                                  ),
                              ]),
                            ),
                          );
                        }),
                    ]),
                  ),
          ),
        ]),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool danger;
  final VoidCallback onTap;
  const _MenuRow({required this.icon, required this.label, this.danger = false, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          child: Row(children: [
            Icon(icon, size: 18, color: danger ? P.coral : P.gold),
            const SizedBox(width: 12),
            Text(label, style: body(14, weight: FontWeight.w600, color: danger ? P.coral : P.cream)),
          ]),
        ),
      );
}

/* ---------------- donate ---------------- */

class _DonateForm extends StatefulWidget {
  final int funds;
  final String id;
  final VoidCallback onDone;
  const _DonateForm({required this.funds, required this.id, required this.onDone});

  @override
  State<_DonateForm> createState() => _DonateFormState();
}

class _DonateFormState extends State<_DonateForm> {
  final _amount = TextEditingController();
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _go(int v) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await parivarDonate(widget.id, v);
      if (!mounted) return;
      SessionScope.read(context).refreshCoins();
      showToast(context, 'You donated ${pvN(v)} coins');
      widget.onDone();
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errText(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = int.tryParse(_amount.text) ?? 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text("The treasury now has ${pvN(widget.funds)} coins. Your donation is taken from your own wallet and can't be taken back.", style: body(12.5, color: P.muted)),
        const SizedBox(height: 12),
        Row(children: [
          for (final (i, x) in const [100, 500, 1000, 5000].indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _amount.text = '$x'),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: v == x ? P.gold.withValues(alpha: .15) : P.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: v == x ? P.gold.withValues(alpha: .5) : P.line),
                  ),
                  child: Text(pvN(x), style: body(13, weight: FontWeight.w700, color: v == x ? P.gold : P.cream.withValues(alpha: .8))),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _amount,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
          style: body(15),
          decoration: InputDecoration(
            hintText: 'Or type an amount',
            hintStyle: body(15, color: P.muted),
            filled: true,
            fillColor: P.surface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.gold.withValues(alpha: .5))),
          ),
        ),
        if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: body(12, color: P.coral))),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _busy || v < 1 ? null : () => _go(v),
          child: Opacity(
            opacity: _busy || v < 1 ? .5 : 1,
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
              child: Text(_busy ? 'Donating…' : 'Donate ${v >= 1 ? pvN(v) : ''} coins', style: display(15, weight: FontWeight.w800, color: P.ink)),
            ),
          ),
        ),
      ]),
    );
  }
}

/* ---------------- announcement editor ---------------- */

class AnnouncementEditor extends StatefulWidget {
  final ParivarProfile p;
  final void Function(String) onSave;
  const AnnouncementEditor({super.key, required this.p, required this.onSave});

  @override
  State<AnnouncementEditor> createState() => _AnnouncementEditorState();
}

class _AnnouncementEditorState extends State<AnnouncementEditor> {
  late final _t = TextEditingController(text: widget.p.announcement ?? '');

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final same = _t.text == (widget.p.announcement ?? '');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFBF1DC), Color(0xFFF1E0BD)]),
          ),
          child: Stack(children: [
            TextField(
              controller: _t,
              maxLength: 500,
              maxLines: 4,
              minLines: 4,
              onChanged: (_) => setState(() {}),
              style: body(14, weight: FontWeight.w600, color: const Color(0xFF3A2612), height: 1.7),
              decoration: InputDecoration(
                counterText: '',
                hintText: 'Write something for your members…',
                hintStyle: body(14, color: const Color(0x998A6A42)),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              ),
            ),
            Positioned(right: 12, bottom: 6, child: Text('${_t.text.length}/500', style: body(10.5, weight: FontWeight.w700, color: const Color(0xB38A6A42)))),
          ]),
        ),
        const SizedBox(height: 12),
        PvGoldButton('Save', height: 44, fontSize: 14, onTap: same ? null : () => widget.onSave(_t.text)),
      ]),
    );
  }
}

/* ---------------- members ---------------- */

class _MembersPanel extends StatefulWidget {
  final ParivarProfile p;
  final bool busy;
  final Future<void> Function(Future<void> Function(), [String?]) run;
  final void Function(String userId) onGift;
  const _MembersPanel({required this.p, required this.busy, required this.run, required this.onGift});

  @override
  State<_MembersPanel> createState() => _MembersPanelState();
}

class _MembersPanelState extends State<_MembersPanel> {
  final _q = TextEditingController();
  String _metric = 'gold';
  String _sort = 'total';
  static final _tint = [P.goldLight.withValues(alpha: 0.13), Color(0x1A5FB7FF), Color(0x1AFF8FA8)];

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  int _v(PvMember m, String period) => _metric == 'gold' ? (period == 'weekly' ? m.goldWeekly : m.goldTotal) : (period == 'weekly' ? m.activityWeekly : m.activityTotal);

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final me = SessionScope.of(context).profile?.id;
    final needle = _q.text.trim().toLowerCase();
    final rows = p.members.where((m) => needle.isEmpty || m.name.toLowerCase().contains(needle)).toList()..sort((a, b) => _v(b, _sort).compareTo(_v(a, _sort)));
    Widget sortHead(String period, String label) => GestureDetector(
          onTap: () => setState(() => _sort = period),
          child: Row(children: [
            Text(label, style: body(11.5, weight: FontWeight.w700, color: _sort == period ? P.gold : P.cream.withValues(alpha: .45))),
            Icon(_sort == period ? LucideIcons.arrowDown : LucideIcons.chevronsUpDown, size: 12, color: _sort == period ? P.gold : P.cream.withValues(alpha: .45)),
          ]),
        );
    return ListView(padding: const EdgeInsets.only(top: 16, bottom: 24), children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Expanded(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: P.fg(.08), borderRadius: BorderRadius.circular(99)),
              child: Row(children: [
                Icon(LucideIcons.search, size: 16, color: P.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _q,
                    onChanged: (_) => setState(() {}),
                    style: body(14),
                    decoration: InputDecoration.collapsed(hintText: 'Search', hintStyle: body(14, color: P.cream.withValues(alpha: .35))),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(width: 12),
          Icon(LucideIcons.usersRound, size: 20, color: P.gold),
          const SizedBox(width: 6),
          Text('${pvN(p.memberCount)}/${pvN(p.capacity)}', style: body(13, weight: FontWeight.w600, color: P.gold)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(children: [
          for (final (k, label) in const [('gold', 'Gold Donation'), ('activity', 'Activity Donation')]) ...[
            GestureDetector(
              onTap: () => setState(() => _metric = k),
              child: Column(children: [
                Text(label, style: body(12.5, weight: FontWeight.w700, color: _metric == k ? P.gold : P.cream.withValues(alpha: .45))),
                const SizedBox(height: 3),
                Container(width: 3, height: 3, decoration: BoxDecoration(shape: BoxShape.circle, color: _metric == k ? P.gold : Colors.transparent)),
              ]),
            ),
            const SizedBox(width: 16),
          ],
          const Spacer(),
          sortHead('weekly', 'Weekly'),
          const SizedBox(width: 12),
          sortHead('total', 'Total'),
        ]),
      ),
      for (final (i, m) in rows.indexed)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: needle.isEmpty && i < 3 ? _tint[i] : null,
            border: Border(bottom: BorderSide(color: P.fg(.06))),
          ),
          child: Row(children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => m.userId == me ? null : openUserProfile(context, m.userId),
                child: Row(children: [
                  PvAvatar(name: m.name, url: m.avatarUrl, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w700))),
                        if (m.role == 'LEADER') ...[const SizedBox(width: 6), Icon(LucideIcons.crown, size: 14, color: P.gold)],
                      ]),
                      if (m.role != 'MEMBER') Padding(padding: const EdgeInsets.only(top: 4), child: RolePill(m.role)),
                    ]),
                  ),
                ]),
              ),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(pvN(_v(m, 'weekly')), style: body(14, weight: FontWeight.w600, color: _sort == 'weekly' ? P.gold : P.cream.withValues(alpha: .7))),
              Text('${pvN(_v(m, 'total'))} total', style: body(11.5, weight: _sort == 'total' ? FontWeight.w600 : FontWeight.w400, color: _sort == 'total' ? P.gold : P.cream.withValues(alpha: .5))),
            ]),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () => widget.onGift(m.userId),
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(shape: BoxShape.circle, color: P.gold.withValues(alpha: .15), border: Border.all(color: P.gold.withValues(alpha: .3))),
                child: Icon(LucideIcons.gift, size: 16, color: P.gold),
              ),
            ),
            if (p.can('REMOVE_MEMBERS') && m.role != 'LEADER' && p.myRole != m.role) ...[
              const SizedBox(width: 8),
              Column(children: [
                _SmallPill(
                  label: 'Remove',
                  bg: P.coral.withValues(alpha: .15),
                  fg: P.coral,
                  onTap: widget.busy
                      ? null
                      : () async {
                          if (await confirmDialog(context, 'Remove ${m.name}?', 'They can apply again later.', 'Remove')) widget.run(() => parivarRemoveMember(p.id, m.userId), '${m.name} was removed');
                        },
                ),
                const SizedBox(height: 4),
                _SmallPill(
                  label: '🚫 Ban',
                  bg: const Color(0xFF7A1226),
                  fg: Colors.white,
                  onTap: widget.busy
                      ? null
                      : () async {
                          if (await confirmDialog(context, '${m.name} ko ban karein?', 'Wo dobara jud nahi payega.', 'Ban')) widget.run(() => parivarBan(p.id, m.userId), '${m.name} ko ban kiya');
                        },
                ),
              ]),
            ],
          ]),
        ),
      if (rows.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 40), child: Center(child: Text('No member matches.', style: body(13, color: P.muted)))),
    ]);
  }
}

class _SmallPill extends StatelessWidget {
  final String label;
  final Color bg, fg;
  final VoidCallback? onTap;
  const _SmallPill({required this.label, required this.bg, required this.fg, this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
          child: Text(label, style: body(11.5, weight: FontWeight.w700, color: fg)),
        ),
      );
}

/* ---------------- manage ---------------- */

/// A card on the Manage and News tabs: warm surface, a leaf-marked heading.
class PvSection extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget child;
  const PvSection({super.key, required this.title, this.hint, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(16), bottomRight: Radius.circular(20), bottomLeft: Radius.circular(18)),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.fg(.06), P.fg(.025)]),
          border: Border.all(color: P.fg(.08)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PvSectionTitle(title),
          if (hint != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(hint!, style: body(11.5, color: P.cream.withValues(alpha: .45)))),
          const SizedBox(height: 12),
          DefaultTextStyle.merge(style: body(13.5, color: P.cream.withValues(alpha: .9)), child: child),
        ]),
      );
}

class _ManageTab extends StatefulWidget {
  final ParivarProfile p;
  final bool busy;
  final Future<void> Function(Future<void> Function(), [String?]) run;
  const _ManageTab({required this.p, required this.busy, required this.run});

  @override
  State<_ManageTab> createState() => _ManageTabState();
}

class _ManageTabState extends State<_ManageTab> {
  List<PvApplication>? _apps;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant _ManageTab old) {
    super.didUpdateWidget(old);
    if (old.p.pendingApplications != widget.p.pendingApplications) _reload();
  }

  void _reload() {
    if (!widget.p.can('ACCEPT_APPLICATIONS')) return;
    parivarApplications(widget.p.id).then((a) => mounted ? setState(() => _apps = a) : null).catchError((_) => mounted ? setState(() => _apps = []) : null);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final leader = p.myRole == 'LEADER';
    final run = widget.run;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (p.can('ACCEPT_APPLICATIONS')) ...[
        PvSection(
          title: 'Requests to join${_apps != null ? ' (${_apps!.length})' : ''}',
          child: (_apps ?? const []).isEmpty
              ? Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: P.fg(.12))),
                  child: Row(children: [
                    const Opacity(opacity: .6, child: ColorFiltered(colorFilter: _grey, child: RewardArt('CHAT', size: 30))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('No requests right now', style: body(13.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .75))),
                        Text('New requests to join show up here.', style: body(11.5, color: P.cream.withValues(alpha: .4))),
                      ]),
                    ),
                  ]),
                )
              : Column(children: [
                  for (final a in _apps!)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .2), borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        PvAvatar(name: a.name, url: a.avatarUrl, size: 34),
                        const SizedBox(width: 10),
                        Expanded(child: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, weight: FontWeight.w600))),
                        GestureDetector(
                          onTap: widget.busy
                              ? null
                              : () => run(() async {
                                    await parivarDecide(p.id, a.id, true);
                                    _reload();
                                  }, '${a.name} joined'),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: const BoxDecoration(
                                shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3FD18F), Color(0xFF1F9A63)])),
                            child: const Icon(LucideIcons.check, size: 16, color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _SmallPill(
                          label: 'Reject',
                          bg: P.coral.withValues(alpha: .15),
                          fg: P.coral,
                          onTap: widget.busy
                              ? null
                              : () => run(() async {
                                    await parivarDecide(p.id, a.id, false);
                                    _reload();
                                  }),
                        ),
                      ]),
                    ),
                ]),
        ),
        const SizedBox(height: 12),
      ],
      if (p.can('EDIT_ANNOUNCEMENT')) ...[
        PvSection(
          title: 'Announcement',
          hint: 'Shown on the Parivar profile as a pinned note.',
          child: AnnouncementEditor(p: p, onSave: (t) => run(() => parivarUpdate(p.id, {'announcement': t}), 'Announcement saved')),
        ),
        const SizedBox(height: 12),
      ],
      if (p.can('EDIT_PROFILE')) ...[
        PvSection(
          title: 'How people join',
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.fg(.06))),
            child: Row(children: [
              for (final (k, label) in const [('OPEN', 'Anyone'), ('APPROVAL', 'By approval')])
                Expanded(
                  child: GestureDetector(
                    onTap: widget.busy || p.joinMode == k ? null : () => run(() => parivarUpdate(p.id, {'joinMode': k}), 'Saved'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: p.joinMode == k ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]) : null,
                      ),
                      child: Text(label, style: body(13, weight: FontWeight.w800, color: p.joinMode == k ? P.onGold : P.cream.withValues(alpha: .55))),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (leader) ...[IdentityEditor(p: p, run: run, busy: widget.busy), const SizedBox(height: 12)],
      if ((p.can('APPOINT_DEPUTY') || p.can('APPOINT_ADMIN') || leader) && p.members.length > 1) ...[
        PvSection(
          title: 'Roles',
          child: Column(children: [
            for (final m in p.members.where((m) => m.role != 'LEADER'))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  PvAvatar(name: m.name, url: m.avatarUrl, size: 30),
                  const SizedBox(width: 10),
                  Expanded(child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, weight: FontWeight.w600))),
                  PopupMenuButton<String>(
                    enabled: !widget.busy,
                    color: P.wine2,
                    onSelected: (r) async {
                      if (r == 'LEADER' && !await confirmDialog(context, 'Make ${m.name} Mukhiya?', 'You will become a member.', 'Make Mukhiya')) return;
                      run(() => parivarSetRole(p.id, m.userId, r), 'Role changed');
                    },
                    itemBuilder: (_) => [
                      for (final r in const ['DEPUTY', 'ADMIN', 'MEMBER']) PopupMenuItem(value: r, child: Text(roleLabel[r]!, style: body(13, color: r == m.role ? P.gold : P.cream))),
                      if (leader) PopupMenuItem(value: 'LEADER', child: Text('Make Mukhiya', style: body(13, color: P.cream))),
                    ],
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .25))),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(roleLabel[m.role] ?? m.role, style: body(12.5, weight: FontWeight.w700, color: P.gold)),
                        const SizedBox(width: 4),
                        Icon(LucideIcons.chevronDown, size: 14, color: P.gold),
                      ]),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 12),
      ],
      const SizedBox(height: 8),
      GestureDetector(
        onTap: widget.busy
            ? null
            : () async {
                final ok = await confirmDialog(context, 'Leave Parivar?',
                    p.myRole == 'LEADER' ? 'Leave and close this Parivar? (Only possible when you are the last member.)' : 'Leave this Parivar?', 'Leave');
                if (ok) {
                  run(() async {
                    await parivarLeave();
                    if (context.mounted) Navigator.of(context).pop();
                  }, 'You left the Parivar');
                }
              },
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: P.coral.withValues(alpha: .45), width: 1.5)),
          child: Text('Leave Parivar', style: body(14, weight: FontWeight.w800, color: P.coral)),
        ),
      ),
    ]);
  }
}

/* ---------------- preview (not a member) ---------------- */

class _Preview extends StatelessWidget {
  final ParivarProfile p;
  final bool busy;
  final Future<void> Function(Future<void> Function(), [String?]) run;
  const _Preview({required this.p, required this.busy, required this.run});

  @override
  Widget build(BuildContext context) {
    const order = ['LEADER', 'DEPUTY', 'ADMIN'];
    final majors = (p.members.where((m) => m.role != 'MEMBER').toList()..sort((a, b) => order.indexOf(a.role).compareTo(order.indexOf(b.role)))).take(4).toList();
    final full = p.memberCount >= p.capacity;
    final color = pvHex(p.color, const Color(0xFF5A2A3A));
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: P.ink,
      body: Stack(children: [
        ListView(padding: const EdgeInsets.only(bottom: 128), children: [
          SizedBox(
            height: 190 + top,
            child: Stack(fit: StackFit.expand, children: [
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color, P.surface]))),
              if (p.logoUrl != null)
                Opacity(opacity: .55, child: ImageFiltered(imageFilter: _blur, child: Transform.scale(scale: 1.25, child: netImage(cacheWidth: 360, p.logoUrl!, fit: BoxFit.cover))))
              else
                Center(child: Opacity(opacity: .2, child: Text(p.emblem, style: const TextStyle(fontSize: 120)))),
              DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x4D000000), Colors.transparent, P.ink], stops: [0, .5, 1])),
              ),
            ]),
          ),
          Transform.translate(
            offset: const Offset(0, -48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                PvEmblem(emblem: p.emblem, color: p.color, logoUrl: p.logoUrl, frame: p.frame, size: 84),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(20, weight: FontWeight.w800)),
                      _LevelShield(level: p.level, colors: const [Color(0xFF2D6F9E), Color(0xFF3FA7FF)]),
                      SignBadge(sign: p.sign, frame: p.frame, height: 32),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('ID: ${p.code}', style: body(13, color: P.cream.withValues(alpha: .55))),
                      const SizedBox(height: 2),
                      Row(children: [
                        Icon(LucideIcons.flame, size: 16, color: P.gold),
                        const SizedBox(width: 4),
                        Text('Activeness: ${pvN(p.exp)}', style: body(13, color: P.cream.withValues(alpha: .7))),
                      ]),
                    ]),
                  ),
                  if (p.weekRank != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: LinearGradient(colors: [P.goldLight, P.gold])),
                      child: Text('Weekly Rank: ${p.weekRank}', style: body(12.5, weight: FontWeight.w800, color: P.onGold)),
                    ),
                ]),
                const SizedBox(height: 20),
                Row(children: [
                  const PvSectionTitle('Major Members'),
                  const Spacer(),
                  Text('${pvN(p.memberCount)}/${pvN(p.capacity)}', style: body(13, color: P.cream.withValues(alpha: .5))),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  for (final m in majors)
                    Expanded(
                      child: GestureDetector(
                        onTap: () => openUserProfile(context, m.userId),
                        child: Column(children: [
                          PvAvatar(name: m.name, url: m.avatarUrl, size: 62),
                          const SizedBox(height: 6),
                          Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          RolePill(m.role),
                        ]),
                      ),
                    ),
                  for (var i = majors.length; i < 4; i++) const Expanded(child: SizedBox()),
                ]),
                const SizedBox(height: 24),
                Container(height: 1, color: P.fg(.07)),
                const SizedBox(height: 20),
                const PvSectionTitle('Introduction'),
                const SizedBox(height: 12),
                Text((p.intro ?? '').isNotEmpty ? p.intro! : 'This Parivar has not written an introduction yet.', style: body(14, color: P.cream.withValues(alpha: .75), height: 1.6)),
                const SizedBox(height: 24),
                Container(height: 1, color: P.fg(.07)),
                const SizedBox(height: 20),
                Row(children: [
                  const PvSectionTitle('Prerequisites'),
                  const Spacer(),
                  Text(p.joinMode == 'OPEN' ? 'Free to join' : 'Leader approval', style: body(13, color: P.cream.withValues(alpha: .5))),
                ]),
              ]),
            ),
          ),
        ]),
        Positioned(
          top: top + 8,
          left: 8,
          child: GestureDetector(
            onTap: () => Navigator.of(context).maybePop(),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .35)),
              child: Icon(LucideIcons.chevronLeft, color: P.cream, size: 24),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(16, 32, 16, 16 + MediaQuery.paddingOf(context).bottom),
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [P.ink, P.ink.withValues(alpha: 0.95), Colors.transparent])),
            child: p.myApplication == 'PENDING'
                ? GestureDetector(
                    onTap: busy ? null : () => run(() => parivarWithdraw(p.id), 'Request withdrawn'),
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: P.fg(.1), borderRadius: BorderRadius.circular(99)),
                      child: Text('Request sent · tap to withdraw', style: body(15, weight: FontWeight.w700)),
                    ),
                  )
                : PvGoldButton(
                    full ? 'Full' : p.joinMode == 'OPEN' ? 'Join' : 'Apply',
                    height: 52,
                    fontSize: 16,
                    onTap: busy || full
                        ? null
                        : () => run(() async {
                              final r = await parivarJoin(p.id);
                              if (r?.myRole == null && context.mounted) showToast(context, 'Request sent. The Mukhiya will answer it.');
                            }, p.joinMode == 'OPEN' ? 'You joined ${p.name}' : null),
                  ),
          ),
        ),
      ]),
    );
  }
}

final _blur = ImageFilter.blur(sigmaX: 20, sigmaY: 20);
