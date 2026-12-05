/// The Parivar feature sheets, as in ParivarExtras.tsx, ParivarGift.tsx, ParivarFamilyExtras.tsx, ParivarGuide.tsx and
/// FamilyTreasure.tsx: feature tiles, gift, cheer, shop, Gacha, chests, Kavach, Chori, red packets, help, guide and the
/// Family Treasure with its opening show. The server decides every result; these only show what it answers.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/client.dart' show mediaSrc;
import '../../api/parivar_api.dart';
import '../../api/room_api.dart' show Gift, getGiftCatalog;
import '../../api/voice_rooms_api.dart' show getRoomById;
import '../../main.dart';
import '../../theme.dart';
import '../../widgets/kit.dart' hide errText;
import '../chat_screen.dart' show showToast, confirmDialog;
import '../voice_room_screen.dart' show openRoom;
import 'parivar_home_screen.dart' show errText;
import 'parivar_ui.dart';

const _ink = Color(0xFF2A1A0C);
const _goldGrad = LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFC9954A)]);
const _tileGrad = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xE64A1A26), Color(0xE62C1219), Color(0xE61C0E14)]);
const _rarity = {'COMMON': Color(0xFFB9C0CC), 'UNCOMMON': Color(0xFF7FE0A0), 'RARE': Color(0xFF5FB7FF), 'EPIC': Color(0xFFC58BFF), 'LEGENDARY': Color(0xFFFFD36E), 'MYTHICAL': Color(0xFFFF5D8F)};

String _countdown(DateTime until) {
  final s = max(0, until.difference(DateTime.now()).inSeconds);
  final h = s ~/ 3600, m = (s % 3600) ~/ 60;
  return h > 0 ? '${h}h ${m}m' : '${m}m ${s % 60}s';
}

DateTime _at(dynamic iso) => DateTime.tryParse('${iso ?? ''}')?.toLocal() ?? DateTime.now();

void _refreshCoins(BuildContext context) {
  try {
    SessionScope.read(context).refreshCoins();
  } catch (_) {}
}

/* ------------------------------ small shared pieces ------------------------------ */

class PvSwitch extends StatelessWidget {
  final bool on;
  final Color onColor;
  const PvSwitch({super.key, required this.on, this.onColor = P.gold});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: on ? onColor : Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(width: 22, height: 22, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
      );
}

class _Btn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final String tone;
  final bool wide = false;
  const _Btn(this.label, this.onTap, {this.tone = 'gold'});

  @override
  Widget build(BuildContext context) {
    final gold = tone == 'gold';
    final c = gold ? _ink : (tone == 'danger' ? P.coral : P.cream);
    return Opacity(
      opacity: onTap == null ? .45 : 1,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: wide ? double.infinity : null,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          alignment: wide ? Alignment.center : null,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: gold ? _goldGrad : null,
            color: gold ? null : (tone == 'danger' ? P.coral.withValues(alpha: .15) : P.cream.withValues(alpha: .1)),
          ),
          child: Text(label, textAlign: TextAlign.center, style: body(13, weight: FontWeight.w800, color: c)),
        ),
      ),
    );
  }
}

Widget _loading(String error, VoidCallback retry) => error.isNotEmpty
    ? GestureDetector(
        onTap: retry,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 24),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
          child: Text('$error Tap to retry.', textAlign: TextAlign.center, style: body(13, color: P.coral)),
        ),
      )
    : const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: CircularProgressIndicator(color: P.gold, strokeWidth: 2)));

Widget _label(String t, {double top = 20}) => Padding(
      padding: EdgeInsets.only(top: top, bottom: 8),
      child: Text(t.toUpperCase(), style: body(11, weight: FontWeight.w800, color: P.muted).copyWith(letterSpacing: 1.4)),
    );

Widget _empty(String t) => Container(
      padding: const EdgeInsets.all(16),
      decoration: pnCard(radius: 16),
      child: Text(t, textAlign: TextAlign.center, style: body(12.5, color: P.muted)),
    );

Widget _row({required List<Widget> children, Gradient? gradient, Color? border, EdgeInsets padding = const EdgeInsets.all(12)}) => Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: padding,
      decoration: gradient == null
          ? pnCard(radius: 16)
          : BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: gradient, border: Border.all(color: border ?? P.line)),
      child: Row(children: children),
    );

Widget _titleSub(String title, String sub, {Color? subColor, Widget? extra}) => Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, weight: FontWeight.w800)),
        if (sub.isNotEmpty) Text(sub, style: body(11.5, color: subColor ?? P.muted)),
        ?extra,
      ]),
    );

/// A state that loads [fetch] on open, and again every [every] seconds while open.
mixin _Loader<T extends StatefulWidget, D> on State<T> {
  D? data;
  String error = '';
  Timer? _timer;
  Future<D> fetch();
  int get every => 0;

  @override
  void initState() {
    super.initState();
    reload();
    if (every > 0) _timer = Timer.periodic(Duration(seconds: every), (_) => reload());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> reload() async {
    try {
      final d = await fetch();
      if (mounted) {
        setState(() {
          data = d;
          error = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errText(e, "Couldn't load."));
    }
  }
}

/* ------------------------------ openers ------------------------------ */

const _tiles = [
  ('chat', 'Family chat', 'Talk together', 'P_CHAT'),
  ('redpacket', 'Red packet', 'Mukhiya bhejta hai', null),
  ('help', 'Help and support', 'Ban, unban, rules', null),
  ('gift', 'Send gift', 'To a member', 'P_GIFT'),
  ('gacha', 'Gacha', 'Win rewards', 'P_DICE'),
  ('cheer', 'Cheer', 'Boost activity', 'P_DHOL'),
  ('treasure', 'Family Treasure', 'Weekly chests', 'P_CHEST'),
  ('guide', 'Guide', 'How a Parivar grows', 'P_THALI'),
  ('chests', 'Chests', 'Send and claim', 'P_CHEST'),
  ('shop', 'Shop', 'Cards and chests', 'P_POTLI'),
  ('kavach', 'Kavach', 'Guard the treasury', 'P_KAVACH'),
  ('chori', 'Chori', 'Raid rival treasuries', 'P_MASK'),
];
const _tileEmoji = {'redpacket': '🧧', 'help': '🆘'};

Widget _tileArt(String k, String? art) => Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(14), topRight: Radius.circular(16), bottomLeft: Radius.circular(16), bottomRight: Radius.circular(14)),
        gradient: const RadialGradient(center: Alignment(0, -.3), colors: [Color(0xFF5A2A1C), Color(0xFF2A120F)]),
        border: Border.all(color: P.gold.withValues(alpha: .4)),
      ),
      alignment: Alignment.center,
      child: art != null ? RewardArt(art, size: 34) : Text(_tileEmoji[k] ?? '✨', style: const TextStyle(fontSize: 24)),
    );

/// The "+" on the Parivar page: every feature in tiles, and the family voice room when it is on.
void openFeatureTiles(BuildContext context, ParivarProfile p, void Function(String) onOpen) {
  openSheet<void>(context, title: 'Parivar', tall: true, builder: (c) => _FeatureTiles(p: p, onOpen: (k) {
        Navigator.pop(c);
        onOpen(k);
      }));
}

class _FeatureTiles extends StatefulWidget {
  final ParivarProfile p;
  final void Function(String) onOpen;
  const _FeatureTiles({required this.p, required this.onOpen});

  @override
  State<_FeatureTiles> createState() => _FeatureTilesState();
}

class _FeatureTilesState extends State<_FeatureTiles> with _Loader<_FeatureTiles, Js> {
  @override
  Future<Js> fetch() => parivarVoice(widget.p.id);

  Future<void> _voice() async {
    try {
      var v = data ?? const {};
      if (v['roomId'] == null) {
        if (v['unlocked'] != true) return showToast(context, 'Your Parivar voice room opens at level ${v['minLevel'] ?? 2}.');
        if (v['canStart'] != true) return showToast(context, 'Only the Mukhiya or people they allow can start the voice room.');
        v = await parivarStartVoice(widget.p.id);
        if (mounted) setState(() => data = v);
      }
      final id = v['roomId'];
      if (id == null) return;
      final room = await getRoomById('$id');
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      openRoom(nav.context, room);
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget tile(String k, String label, String sub, String? art, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: _tileGrad,
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(18), topRight: Radius.circular(14), bottomLeft: Radius.circular(16), bottomRight: Radius.circular(18)),
              border: Border.all(color: P.gold.withValues(alpha: .2)),
            ),
            child: Row(children: [
              _tileArt(k, art),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(14)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w600, color: P.gold.withValues(alpha: .6))),
                ]),
              ),
            ]),
          ),
        );
    final v = data;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 2.3,
      children: [
        for (final t in _tiles) tile(t.$1, t.$2, t.$3, t.$4, () => widget.onOpen(t.$1)),
        if (v?['enabled'] == true)
          tile('voice', 'Voice room', v?['roomId'] != null ? 'Open now' : v?['unlocked'] == true ? 'Start one' : 'Unlocks at level ${v?['minLevel']}', 'P_MIC', _voice),
      ],
    );
  }
}

/// Opens one feature sheet by name (Gacha is a full screen of its own).
void openParivarFeature(BuildContext context, String k, ParivarProfile p, {VoidCallback? onChanged, void Function(String)? onGo}) {
  final changed = onChanged ?? () {};
  void go(String s) {
    Navigator.of(context, rootNavigator: true).maybePop();
    onGo?.call(s);
  }

  switch (k) {
    case 'gacha':
      pushPage(context, GachaScreen(p: p, onChanged: changed, onGo: onGo));
    case 'cheer':
      openSheet<void>(context, title: 'Cheer', gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A1420), Color(0xFF24101A), Color(0xFF160C12)]), builder: (_) => _CheerSheet(p: p, onChanged: changed));
    case 'shop':
      openSheet<void>(context, title: '🛒 Parivar shop', tall: true, builder: (_) => _ShopSheet(p: p, onChanged: changed, onGo: go));
    case 'chests':
      openSheet<void>(context, title: 'Chests', tall: true, builder: (_) => _ChestsSheet(p: p, onChanged: changed));
    case 'kavach':
      openSheet<void>(context, title: '🛡️ Kavach', tall: true, builder: (_) => _KavachSheet(p: p, onChanged: changed));
    case 'chori':
      openSheet<void>(context, title: '🥷 Chori', tall: true, builder: (_) => _ChoriSheet(p: p, onChanged: changed));
    case 'redpacket':
      openSheet<void>(context, title: '🧧 Parivar red packet', tall: true, builder: (_) => _RedPacketSheet(p: p, onChanged: changed, onGo: go));
    case 'help':
      openSheet<void>(context, title: '🆘 Help and support', tall: true, builder: (_) => _HelpSheet(p: p, onChanged: changed));
    case 'guide':
      openSheet<void>(context, title: 'How a Parivar grows', tall: true, builder: (_) => _GuideSheet(p: p));
    case 'treasure':
      openSheet<void>(context, title: 'Family Treasure', tall: true, builder: (_) => _TreasureSheet(p: p, onChanged: changed));
    default:
      showToast(context, 'Opening $k…');
  }
}

/* ------------------------------ gift ------------------------------ */

/// Send a gift to someone in your Parivar (or everyone). Coins come from your wallet; the server checks it all.
void openParivarGift(BuildContext context, ParivarProfile p, {String? toId, VoidCallback? onSent}) {
  openSheet<void>(context, title: 'Send a gift to your Parivar', tall: true, builder: (_) => _GiftSheet(p: p, toId: toId, onSent: onSent));
}

class _GiftSheet extends StatefulWidget {
  final ParivarProfile p;
  final String? toId;
  final VoidCallback? onSent;
  const _GiftSheet({required this.p, this.toId, this.onSent});

  @override
  State<_GiftSheet> createState() => _GiftSheetState();
}

class _GiftSheetState extends State<_GiftSheet> {
  List<Gift>? _gifts;
  String? _to, _giftId;
  int _count = 1;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    getGiftCatalog().then((g) => mounted ? setState(() => _gifts = g.where((x) => x.id != 'welcome-newbie' && !x.offSale).toList()) : null).catchError((_) {
      if (mounted) setState(() => _gifts = []);
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final myId = session.profile?.id;
    final coins = session.coins ?? 0;
    final others = widget.p.members.where((m) => m.userId != myId).toList();
    final members = [...widget.p.members.where((m) => m.userId == myId), ...others];
    _to ??= widget.toId ?? (members.isNotEmpty ? members.first.userId : null);
    final gifts = _gifts;
    final gift = gifts == null || gifts.isEmpty ? null : gifts.firstWhere((g) => g.id == _giftId, orElse: () => gifts.first);
    final everyone = _to == 'all';
    final total = gift == null ? 0 : gift.price * _count * (everyone ? others.length : 1);
    final receiver = members.where((m) => m.userId == _to).firstOrNull;
    final enough = coins >= total;

    Future<void> send() async {
      if (gift == null || (receiver == null && !everyone) || _busy) return;
      setState(() => _busy = true);
      try {
        if (everyone) {
          final r = await parivarGiftAll(gift.id, _count);
          if (!context.mounted) return;
          showToast(context, 'You sent ${gift.name}${_count > 1 ? ' ×$_count' : ''} to ${r.sent} members · +${pvN(r.charm)} charm, +${pvN(r.earned)} coins for them');
        } else {
          final r = await sendDirectGift(receiver!.userId, gift.id, _count);
          if (!context.mounted) return;
          showToast(context, 'You sent ${receiver.name} ${gift.name}${_count > 1 ? ' ×$_count' : ''}${r.charm > 0 ? ' · +${pvN(r.charm)} charm' : ''}${r.earned > 0 ? ' · +${pvN(r.earned)} coins' : ''} for them');
        }
        _refreshCoins(context);
        widget.onSent?.call();
        Navigator.of(context).pop();
      } catch (e) {
        if (context.mounted) showToast(context, errText(e, "Couldn't send the gift."));
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }

    if (members.isEmpty) return Padding(padding: const EdgeInsets.all(40), child: Text('No one else is in your Parivar yet. Invite people first.', textAlign: TextAlign.center, style: body(13, color: P.muted)));
    Widget person(String id, Widget pic, String name, {Color? nameColor}) {
      final on = _to == id;
      return GestureDetector(
        onTap: () => setState(() => _to = id),
        child: SizedBox(
          width: 64,
          child: Column(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? P.gold : Colors.white10, width: 2)),
              child: ClipOval(child: Stack(fit: StackFit.expand, children: [pic, if (on) Container(color: Colors.black38, child: const Icon(LucideIcons.check, color: P.gold, size: 20))])),
            ),
            const SizedBox(height: 4),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w700, color: nameColor ?? P.cream.withValues(alpha: .8))),
          ]),
        ),
      );
    }

    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
      Text('TO', style: body(11, weight: FontWeight.w800, color: P.cream.withValues(alpha: .5))),
      const SizedBox(height: 8),
      SizedBox(
        height: 84,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          person('all', Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFD9A84F)])), alignment: Alignment.center, child: const Text('👥', style: TextStyle(fontSize: 22))), 'Everyone', nameColor: P.gold),
          for (final m in members) Padding(padding: const EdgeInsets.only(left: 12), child: person(m.userId, PvAvatar(name: m.name, url: m.avatarUrl, size: 56), m.userId == myId ? 'You' : m.name)),
        ]),
      ),
      const SizedBox(height: 16),
      Text('GIFT', style: body(11, weight: FontWeight.w800, color: P.cream.withValues(alpha: .5))),
      const SizedBox(height: 8),
      if (gifts == null)
        _loading('', () {})
      else if (gifts.isEmpty)
        Padding(padding: const EdgeInsets.all(24), child: Text('No gifts are on sale right now.', textAlign: TextAlign.center, style: body(13, color: P.muted)))
      else
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .34),
          child: GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .78,
            children: [
              for (final g in gifts)
                GestureDetector(
                  onTap: () => setState(() => _giftId = g.id),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      color: gift?.id == g.id ? P.gold.withValues(alpha: .15) : Colors.white.withValues(alpha: .05),
                      border: Border.all(color: gift?.id == g.id ? P.gold.withValues(alpha: .6) : Colors.white10),
                    ),
                    child: Column(children: [
                      Expanded(child: MediaArt(url: g.imageUrl, size: 48)),
                      Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .85))),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [const RewardArt('COINS', size: 12), const SizedBox(width: 2), Text(pvN(g.price), style: body(10.5, weight: FontWeight.w800, color: P.gold))]),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      const SizedBox(height: 16),
      Row(children: [
        for (final c in const [1, 5, 10])
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: GestureDetector(
              onTap: () => setState(() => _count = c),
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: _count == c ? P.gold : null, border: Border.all(color: _count == c ? P.gold : Colors.white24)),
                child: Text('×$c', style: body(13, weight: FontWeight.w800, color: _count == c ? P.ink : P.cream.withValues(alpha: .75))),
              ),
            ),
          ),
        const Spacer(),
        Text('Balance ', style: body(12, color: P.cream.withValues(alpha: .6))),
        const RewardArt('COINS', size: 14),
        Text(' ${pvN(coins)}', style: body(12, weight: FontWeight.w800)),
      ]),
      const SizedBox(height: 12),
      PvGoldButton(
        _busy
            ? 'Sending…'
            : !enough
                ? 'Not enough coins'
                : everyone && gift != null
                    ? 'Send to all ${others.length} members · ${pvN(total)} coins'
                    : receiver != null && gift != null
                        ? 'Send to ${receiver.name} · ${pvN(total)} coins'
                        : 'Pick a gift',
        onTap: gift == null || (receiver == null && !everyone) || _busy || !enough ? null : send,
      ),
    ]);
  }
}

/* ------------------------------ cheer ------------------------------ */

class _CheerSheet extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  const _CheerSheet({required this.p, required this.onChanged});

  @override
  State<_CheerSheet> createState() => _CheerSheetState();
}

class _CheerSheetState extends State<_CheerSheet> with _Loader<_CheerSheet, List<Js>>, SingleTickerProviderStateMixin {
  String? _busy;
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  Future<List<Js>> fetch() => parivarCheerTiers(widget.p.id);

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  Future<void> _cheer(Js t) async {
    setState(() => _busy = js(t['id']));
    try {
      await parivarCheer(widget.p.id, js(t['id']));
      if (!mounted) return;
      _refreshCoins(context);
      _burst.forward(from: 0);
      showToast(context, '${t['name']}! +${pvN(jn(t['expGain']))} EXP for the Parivar 🎉');
      widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Stack(children: [
      ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.gold.withValues(alpha: .25))),
          child: Row(children: [
            const RewardArt('P_DHOL', size: 36),
            const SizedBox(width: 12),
            Expanded(child: Text('Bajao dhol! Cheer costs coins from your wallet and gives your Parivar EXP.', style: body(12.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7)))),
          ]),
        ),
        const SizedBox(height: 12),
        if (d == null)
          _loading(error, reload)
        else
          for (final t in d)
            Opacity(
              opacity: _busy != null ? .6 : 1,
              child: GestureDetector(
                onTap: _busy != null ? null : () => _cheer(t),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(gradient: _tileGrad, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.gold.withValues(alpha: .2))),
                  child: Row(children: [
                    _tileArt('cheer', jn(t['times']) >= 100 ? 'P_ANAAR' : jn(t['times']) >= 10 ? 'P_THALI' : 'P_DHOL'),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(js(t['name']), style: display(15)),
                        Text('+${pvN(jn(t['expGain']))} EXP · up to ${pvN(jn(t['dailyLimit']))} a day', style: body(11.5, weight: FontWeight.w600, color: P.gold.withValues(alpha: .6))),
                      ]),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE08A), Color(0xFFE0A842)])),
                      child: Row(children: [const RewardArt('COINS', size: 16), const SizedBox(width: 4), Text(pvN(jn(t['coinsCost'])), style: body(13, weight: FontWeight.w800, color: const Color(0xFF3A2208)))]),
                    ),
                  ]),
                ),
              ),
            ),
      ]),
      Positioned(
        top: 24,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _burst,
            builder: (_, _) => _burst.value == 0 || _burst.value == 1
                ? const SizedBox()
                : Transform.translate(
                    offset: Offset(0, -90 * _burst.value),
                    child: Opacity(
                      opacity: 1 - _burst.value,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (final (i, k) in ['EXP', 'P_ANAAR', 'P_DHOL', 'P_ANAAR', 'EXP'].indexed)
                          Transform.rotate(angle: (i.isOdd ? 1 : -1) * .45 * sin(_burst.value * pi), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: RewardArt(k, size: 30))),
                      ]),
                    ),
                  ),
          ),
        ),
      ),
    ]);
  }
}

/* ------------------------------ shop ------------------------------ */

const _homeOf = {
  'CHEST': ('chests', 'Chests kholo', 'Treasury ke Chests me'),
  'GACHA_CARD': ('gacha', 'Gacha kholo', 'Gacha me'),
  'BARRIER': ('kavach', 'Kavach kholo', 'Kavach me'),
  'ATTEMPT': ('chori', 'Chori kholo', 'Chori me'),
};

class _ShopSheet extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  final void Function(String) onGo;
  const _ShopSheet({required this.p, required this.onChanged, required this.onGo});

  @override
  State<_ShopSheet> createState() => _ShopSheetState();
}

class _ShopSheetState extends State<_ShopSheet> with _Loader<_ShopSheet, List<Js>> {
  String? _busy;
  (String, String)? _got;

  @override
  Future<List<Js>> fetch() => parivarShop(widget.p.id);

  Future<void> _buy(Js i, String pay) async {
    setState(() => _busy = '${i['id']}$pay');
    try {
      await parivarBuy(widget.p.id, js(i['id']), pay);
      if (!mounted) return;
      setState(() => _got = (js(i['name']), js(i['kind'])));
      showToast(context, '${i['name']} kharid liya');
      _refreshCoins(context);
      reload();
      widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final canFunds = p.can('MANAGE_TREASURY') || p.myRole == 'LEADER';
    final d = data;
    final home = _got == null ? null : _homeOf[_got!.$2];
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      Text.rich(TextSpan(style: body(12.5, color: P.muted), children: [
        const TextSpan(text: 'Treasury: '),
        TextSpan(text: pvN(p.funds), style: body(12.5, weight: FontWeight.w800, color: P.gold)),
        const TextSpan(text: ' funds. Kharidne ke baad har cheez apni jagah chali jati hai: chest Treasury me, Gacha card Gacha me, Kavach Kavach me.'),
      ])),
      if (_got != null)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFF3DDC97).withValues(alpha: .12), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF3DDC97).withValues(alpha: .35))),
          child: Row(children: [
            Expanded(child: Text('✅ ${_got!.$1} ab ${home?.$3 ?? 'Parivar ke saaman me'} hai.', style: body(12.5, weight: FontWeight.w700))),
            if (home != null) _Btn(home.$2, () => widget.onGo(home.$1)),
          ]),
        ),
      const SizedBox(height: 12),
      if (d == null)
        _loading(error, reload)
      else
        for (final i in d)
          _row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(12)),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: i['imageUrl'] != null ? MediaArt(url: mediaSrc(i['imageUrl']), size: 48, fit: BoxFit.cover) : RewardArt(js(i['kind']), size: 34),
            ),
            const SizedBox(width: 12),
            _titleSub('${i['name']}${jn(i['qty']) > 1 ? ' ×${i['qty']}' : ''}', jn(i['dailyLimit']) > 0 ? '${i['boughtToday']}/${i['dailyLimit']} bought today' : ''),
            Column(children: [
              if (jn(i['priceFunds']) > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _smallPill('${pvN(jn(i['priceFunds']))} funds', !canFunds || _busy != null ? null : () => _buy(i, 'FUNDS'), P.gold, P.ink),
                ),
              if (jn(i['priceCoins']) > 0) _smallPill('🪙 ${pvN(jn(i['priceCoins']))}', _busy != null ? null : () => _buy(i, 'COINS'), P.coral.withValues(alpha: .15), P.pink),
            ]),
          ]),
    ]);
  }
}

Widget _smallPill(String t, VoidCallback? onTap, Color bg, Color fg) => Opacity(
      opacity: onTap == null ? .4 : 1,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
          child: Text(t, style: body(11.5, weight: FontWeight.w800, color: fg)),
        ),
      ),
    );

/* ------------------------------ Gacha ------------------------------ */

const _pile = [
  (Color(0xFFC2263F), 8.0, 182.0), (Color(0xFF1F9D6B), 54.0, 184.0), (Color(0xFF2F7BD6), 100.0, 182.0), (Color(0xFFD9A032), 146.0, 184.0), //
  (Color(0xFFA24BD6), 192.0, 182.0), (Color(0xFFD9A032), 31.0, 142.0), (Color(0xFFC2263F), 77.0, 144.0), (Color(0xFF1F9D6B), 123.0, 142.0), //
  (Color(0xFF2F7BD6), 169.0, 144.0), (Color(0xFFA24BD6), 54.0, 102.0), (Color(0xFF2F7BD6), 100.0, 104.0), (Color(0xFFC2263F), 146.0, 102.0),
];
const _rank = {'COMMON': 0, 'RARE': 1, 'EPIC': 2, 'LEGENDARY': 3};

class _Capsule extends StatelessWidget {
  final Color color;
  final double size, open;
  const _Capsule({required this.color, this.size = 46, this.open = 0});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: -open * size * .2,
            top: -open * size * .7,
            child: Transform.rotate(
              angle: -open * .66,
              alignment: Alignment.bottomLeft,
              child: Container(
                width: size,
                height: size / 2,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(size)),
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color, color.withValues(alpha: .8), Colors.black54]),
                ),
                child: Align(alignment: const Alignment(-.4, -.3), child: Container(width: size * .16, height: size * .1, decoration: BoxDecoration(color: Colors.white70, borderRadius: BorderRadius.circular(9)))),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: size / 2 + open * size * .35,
            child: Transform.rotate(
              angle: open * .2,
              child: Container(
                width: size,
                height: size / 2,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(size)),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6EDDC), Color(0xFFCDBF9F)]),
                ),
              ),
            ),
          ),
          if (open == 0) Positioned(left: 0, right: 0, top: size / 2 - 1, child: Container(height: 2, color: Colors.black26)),
        ]),
      );
}

class GachaScreen extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  final void Function(String)? onGo;
  const GachaScreen({super.key, required this.p, required this.onChanged, this.onGo});

  @override
  State<GachaScreen> createState() => _GachaScreenState();
}

class _GachaScreenState extends State<GachaScreen> with _Loader<GachaScreen, Js>, TickerProviderStateMixin {
  int _sel = 0;
  String _phase = 'idle';
  List<Js>? _won;
  Color _dropColor = const Color(0xFFC2263F);
  bool _buying = false;
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));
  late final AnimationController _idle = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  late final AnimationController _drop = AnimationController(vsync: this, duration: const Duration(milliseconds: 850));
  late final AnimationController _openC = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));

  @override
  Future<Js> fetch() => parivarGacha(widget.p.id);

  @override
  void dispose() {
    _spin.dispose();
    _idle.dispose();
    _drop.dispose();
    _openC.dispose();
    super.dispose();
  }

  Js? get _m {
    final ms = jl(data?['machines']);
    return ms.isEmpty ? null : ms[_sel.clamp(0, ms.length - 1)];
  }

  bool get _busy => _phase != 'idle';

  Future<void> _buyTickets(int qty) async {
    if (_buying || data == null) return;
    setState(() => _buying = true);
    try {
      final r = await parivarBuyTickets(widget.p.id, qty);
      if (!mounted) return;
      showToast(context, 'You bought $qty Gacha ${qty > 1 ? 'tickets' : 'ticket'} · ${pvN(jn(r['spent']))} gold');
      _refreshCoins(context);
      reload();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  Future<void> _roll(int times) async {
    final m = _m;
    if (m == null || _busy) return;
    setState(() => _phase = 'spin');
    _spin.repeat();
    try {
      final res = await Future.wait([parivarRoll(widget.p.id, js(m['id']), times), Future.delayed(const Duration(milliseconds: 1700))]);
      final r = res[0] as Js;
      final results = jl(r['results']);
      final best = ([...results]..sort((a, b) => (_rank[js(b['rarity'])] ?? 0).compareTo(_rank[js(a['rarity'])] ?? 0))).firstOrNull;
      final rar = js(best?['rarity'], 'COMMON');
      _spin.stop();
      _spin.value = 0;
      if (!mounted) return;
      setState(() {
        _dropColor = rar == 'COMMON' ? const Color(0xFFC2263F) : (_rarity[rar] ?? const Color(0xFFC2263F));
        _phase = 'drop';
      });
      _openC.value = 0;
      await _drop.forward(from: 0);
      await Future.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
      setState(() => _phase = 'open');
      await _openC.forward(from: 0);
      await Future.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      setState(() => _won = results);
      _refreshCoins(context);
      reload();
      widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      _spin.stop();
      _spin.value = 0;
      if (mounted) setState(() => _phase = 'idle');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final m = _m;
    final pad = MediaQuery.paddingOf(context);
    final fundOk = m != null && d != null && jn(d['funds']) >= jn(m['freeFundCost']);
    final canFree = m != null && jn(m['freeLeft']) > 0 && fundOk;
    final tickets = jn(d?['tickets']);
    String tenSub = '';
    if (m != null) {
      final free = canFree ? 1 : 0;
      final tk = min(max(0, 10 - free), tickets);
      final gold = max(0, 10 - free - tk) * jn(m['rollPriceCoins']);
      tenSub = [if (free > 0) '1 free', if (tk > 0) '$tk card${tk > 1 ? 's' : ''}', if (gold > 0) '${pvN(gold)} gold'].join(' + ');
    }
    return Scaffold(
      backgroundColor: const Color(0xFF3A1420),
      body: Stack(children: [
        const Positioned.fill(
          child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(0, -.16), radius: 1.1, colors: [Color(0xFF7A2436), Color(0xFF4A1626), Color(0xFF24101A)], stops: [0, .45, 1]))),
        ),
        Column(children: [
          // curved banner
          Container(
            padding: EdgeInsets.only(top: pad.top),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.vertical(bottom: Radius.elliptical(220, 36)),
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFC2263F), Color(0xFFA3354F), Color(0xFF7A1A30)]),
              boxShadow: [BoxShadow(color: Color(0xFFF2B52E), offset: Offset(0, 6), spreadRadius: -4), BoxShadow(color: Colors.black54, blurRadius: 30, offset: Offset(0, 14))],
            ),
            child: Column(children: [
              SizedBox(
                height: 56,
                child: Row(children: [
                  IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(LucideIcons.chevronLeft, color: Color(0xFFFFF3DA), size: 26)),
                  Expanded(child: Text(m != null ? '${m['name']} Gacha' : 'Parivar Gacha', textAlign: TextAlign.center, style: display(18, color: const Color(0xFFFFF3DA)))),
                  const SizedBox(width: 48),
                ]),
              ),
              if (d != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                  child: Row(children: [
                    Expanded(child: _chip('FUNDS', 'Family Fund', pvN(jn(d['funds'])))),
                    const SizedBox(width: 8),
                    Expanded(child: _chip('GACHA_CARD', 'Gacha Card', pvN(tickets), plus: _buying ? null : () => _buyTickets(1))),
                  ]),
                ),
            ]),
          ),
          Expanded(
            child: d == null
                ? _loading(error, reload)
                : Column(children: [
                    if (jl(d['machines']).length > 1)
                      Container(
                        margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0x40F2B52E))),
                        child: Row(children: [
                          for (final (i, x) in jl(d['machines']).indexed)
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _busy ? null : setState(() => _sel = i),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(99),
                                    gradient: i == _sel ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE08A), Color(0xFFE0A842)]) : null,
                                  ),
                                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Text(js(x['name']), style: body(12.5, weight: FontWeight.w800, color: i == _sel ? const Color(0xFF3A2208) : const Color(0xA6FFF3DA))),
                                    if (x['locked'] == true) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(LucideIcons.lock, size: 12, color: Color(0xA6FFF3DA))),
                                  ]),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    if (m != null) ...[
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: FittedBox(fit: BoxFit.contain, alignment: Alignment.topCenter, child: _machine(m, canFree, tickets, tenSub)),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                        child: Text(
                          m['locked'] == true
                              ? 'Your Parivar needs level ${m['minLevel']} to open this machine.'
                              : canFree
                                  ? '1 free roll today · the Parivar fund pays ${pvN(jn(m['freeFundCost']))}'
                                  : 'Each roll: 1 Gacha Card or ${pvN(jn(m['rollPriceCoins']))} gold',
                          textAlign: TextAlign.center,
                          style: body(12, weight: FontWeight.w600, color: const Color(0xA6FFF3DA)),
                        ),
                      ),
                      if (m['locked'] != true && jn(m['freeLeft']) > 0 && !fundOk)
                        Container(
                          margin: const EdgeInsets.fromLTRB(24, 6, 24, 0),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x4DFF9AB0))),
                          child: Text('Family Fund not enough for the free roll (${pvN(jn(m['freeFundCost']))} needed). Donate to the fund, or use a card or gold.',
                              textAlign: TextAlign.center, style: body(11.5, weight: FontWeight.w600, color: const Color(0xFFFF9AB0))),
                        ),
                      if (m['locked'] != true)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            for (final q in const [1, 5, 10])
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Opacity(
                                  opacity: _buying || _busy ? .5 : 1,
                                  child: GestureDetector(
                                    onTap: _buying || _busy ? null : () => _buyTickets(q),
                                    child: Container(
                                      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
                                      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0x59F2B52E))),
                                      child: Row(children: [
                                        const RewardArt('GACHA_CARD', size: 18),
                                        Text(' ×$q · ', style: body(11, weight: FontWeight.w800, color: const Color(0xFFFFF3DA))),
                                        const RewardArt('COINS', size: 14),
                                        Text(' ${pvN(jn(d['ticketPrice']) * q)}', style: body(11, weight: FontWeight.w800, color: const Color(0xFFFFF3DA))),
                                      ]),
                                    ),
                                  ),
                                ),
                              ),
                          ]),
                        ),
                    ],
                  ]),
          ),
          if (m != null) _preview(m, pad.bottom),
        ]),
        if (_won != null) _result(_won!),
      ]),
    );
  }

  Widget _chip(String art, String label, String value, {VoidCallback? plus}) => Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x66F2B52E))),
        child: Row(children: [
          RewardArt(art, size: 26),
          const SizedBox(width: 6),
          Text(label, style: body(11, weight: FontWeight.w800, color: const Color(0xD9FFF3DA))),
          const Spacer(),
          Text(value, style: body(13.5, weight: FontWeight.w800, color: const Color(0xFFFFE08A))),
          if (plus != null) ...[const SizedBox(width: 6), PvPlus(onTap: plus)],
        ]),
      );

  Widget _machine(Js m, bool canFree, int tickets, String tenSub) {
    final spin = _phase == 'spin';
    return AnimatedBuilder(
      animation: Listenable.merge([_spin, _idle, _drop, _openC]),
      builder: (_, _) {
        final t = _spin.value;
        final shake = spin ? sin(t * pi * 8) * 3 : 0.0;
        return Transform.translate(
          offset: Offset(shake, 0),
          child: Transform.rotate(
            angle: spin ? sin(t * pi * 8) * .01 : 0,
            child: SizedBox(
              width: 316,
              child: Column(children: [
                Container(width: 200, height: 18, decoration: const BoxDecoration(borderRadius: BorderRadius.vertical(top: Radius.circular(100)), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF8A5B), Color(0xFFE0563A)]))),
                Container(
                  width: 300,
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFA3354F), Color(0xFF7A1A30), Color(0xFF5A1426)]),
                    border: Border.all(color: const Color(0xFFE7BC72), width: 3),
                  ),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    for (var i = 0; i < 10; i++)
                      Opacity(
                        opacity: spin ? (.25 + .75 * ((sin((t * 2 - i * .08) * pi * 2) + 1) / 2)) : (.75 + .25 * ((sin((_idle.value - i * .03) * pi * 2) + 1) / 2)),
                        child: Container(width: 12, height: 12, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFFF6D8), boxShadow: [BoxShadow(color: Color(0xFFFFE7A3), blurRadius: 8)])),
                      ),
                  ]),
                ),
                Container(width: 276, height: 12, decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF2D595), Color(0xFFB98B44)]))),
                Container(
                  width: 268,
                  height: 236,
                  clipBehavior: Clip.hardEdge,
                  decoration: const BoxDecoration(
                    border: Border.symmetric(vertical: BorderSide(color: Color(0xFFE7BC72), width: 7)),
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB35A1E2C), Color(0x993A1420), Color(0xCC24101A)]),
                  ),
                  child: Stack(children: [
                    for (final (i, c) in _pile.indexed)
                      Positioned(
                        left: c.$2 + (spin ? sin((t + i * .05) * pi * 2) * (i.isOdd ? 22 : -22) : 0),
                        top: c.$3 + (spin ? -((sin((t + i * .035) * pi * 2).abs()) * (52 + (i % 4) * 14)) : sin((_idle.value + i * .12) * pi * 2) * 1.5),
                        child: Transform.rotate(angle: spin ? t * pi * 2 * (i.isOdd ? 1 : -1) : 0, child: _Capsule(color: c.$1, size: 46)),
                      ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(begin: const Alignment(-1, -1), end: const Alignment(1, 1), colors: [Colors.white.withValues(alpha: .22), Colors.white.withValues(alpha: .05), Colors.transparent, Colors.transparent, Colors.white.withValues(alpha: .07), Colors.transparent], stops: const [0, .18, .3, .7, .82, 1]),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
                Container(
                  width: 300,
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                  decoration: const BoxDecoration(borderRadius: BorderRadius.vertical(top: Radius.circular(14)), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFBE9C0), Color(0xFFF0CD82)])),
                  child: SizedBox(
                    height: 132,
                    child: Row(children: [
                      Container(
                        width: 92,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFA3354F), Color(0xFF6E1428)])),
                        child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                          Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Container(width: 56, height: 8, decoration: BoxDecoration(color: const Color(0xFF2A0A12), borderRadius: BorderRadius.circular(9))),
                            const SizedBox(height: 10),
                            SizedBox(width: 64, height: 16, child: Row(children: [for (var i = 0; i < 6; i++) Expanded(child: Container(decoration: BoxDecoration(color: i.isOdd ? const Color(0xFFFFF6DC) : const Color(0xFFF2B52E), borderRadius: const BorderRadius.vertical(bottom: Radius.circular(9)))))])),
                            Container(width: 56, height: 50, decoration: const BoxDecoration(color: Color(0xFF1A060C), borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)))),
                            const SizedBox(height: 8),
                            Container(width: 56, height: 6, decoration: BoxDecoration(color: const Color(0xFFF2B52E), borderRadius: BorderRadius.circular(9))),
                          ]),
                          if (_phase == 'drop' || _phase == 'open')
                            Positioned(
                              top: 38 + _dropY(_drop.value),
                              child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                                if (_phase == 'open')
                                  Container(
                                    width: 160 * (.2 + _openC.value * 2),
                                    height: 160 * (.2 + _openC.value * 2),
                                    decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [_dropColor.withValues(alpha: 1 - _openC.value), const Color(0x99FFF0C8), Colors.transparent], stops: const [0, .3, .65])),
                                  ),
                                _Capsule(color: _dropColor, size: 58, open: _phase == 'open' ? _openC.value : 0),
                              ]),
                            ),
                        ]),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: m['locked'] == true
                            ? Container(
                                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFA3354F), Color(0xFF6E1428)])),
                                alignment: Alignment.center,
                                padding: const EdgeInsets.all(12),
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  const Icon(LucideIcons.lock, size: 28, color: Color(0xFFF0CD82)),
                                  const SizedBox(height: 6),
                                  Text('Opens at Parivar level ${m['minLevel']}', textAlign: TextAlign.center, style: body(12, weight: FontWeight.w800, color: const Color(0xFFFFF3DA))),
                                ]),
                              )
                            : Row(children: [
                                Expanded(child: _rollButton('Roll ×1', canFree ? 'Free' : tickets > 0 ? '1 Gacha Card' : '${pvN(jn(m['rollPriceCoins']))} gold', true, canFree ? 'FREE' : null, () => _roll(1))),
                                const SizedBox(width: 6),
                                Expanded(child: _rollButton('Roll ×10', tenSub, false, null, () => _roll(10))),
                              ]),
                      ),
                    ]),
                  ),
                ),
                Container(width: 312, height: 12, decoration: const BoxDecoration(borderRadius: BorderRadius.vertical(bottom: Radius.circular(10)), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE0563A), Color(0xFFA3354F)]), boxShadow: [BoxShadow(color: Colors.black87, blurRadius: 30, offset: Offset(0, 18), spreadRadius: -12)])),
              ]),
            ),
          ),
        );
      },
    );
  }

  double _dropY(double v) {
    // -260 → 6 (60%) → -14 (80%) → 6
    if (v < .6) return -260 + 266 * Curves.easeIn.transform(v / .6);
    if (v < .8) return 6 - 20 * ((v - .6) / .2);
    return -14 + 20 * ((v - .8) / .2);
  }

  Widget _rollButton(String label, String sub, bool gold, String? badge, VoidCallback onTap) => Opacity(
        opacity: _busy ? .5 : 1,
        child: GestureDetector(
          onTap: _busy ? null : onTap,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFA3354F), Color(0xFF6E1428)])),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: gold ? const Color(0xFFFFF3D0) : const Color(0xFFFFD3B0), width: 4),
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: gold ? const [Color(0xFFFFE08A), Color(0xFFE0A842)] : const [Color(0xFFFF8A5B), Color(0xFFE0563A)]),
                    boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 4))],
                  ),
                  child: const Icon(Icons.star_rounded, color: Colors.white, size: 30),
                ),
                const SizedBox(height: 6),
                Text(label, style: display(15, color: const Color(0xFFFFF3DA))),
                const SizedBox(height: 2),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10, weight: FontWeight.w700, color: const Color(0xFFF0CD82))),
              ]),
            ),
            if (badge != null)
              Positioned(
                top: -8,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xFF3FD18F), Color(0xFF1F9A63)]), border: Border.all(color: const Color(0xFFFBE9C0), width: 2)),
                  child: Text(badge, style: body(9.5, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
          ]),
        ),
      );

  Widget _preview(Js m, double bottom) => Padding(
        padding: EdgeInsets.only(bottom: max(12, bottom)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 24, 8),
              decoration: const BoxDecoration(borderRadius: BorderRadius.only(topRight: Radius.circular(18)), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFB347), Color(0xFFE0563A)])),
              child: Text('Reward Preview', style: display(16, color: const Color(0xFFFFF3DA))),
            ),
            const Spacer(),
            if (m['locked'] != true && jn(m['freeLeft']) > 0)
              Padding(
                padding: const EdgeInsets.only(right: 12, bottom: 6),
                child: Row(children: [
                  Text('Free roll fee: ', style: body(11.5, weight: FontWeight.w800, color: const Color(0xCCFFF3DA))),
                  const RewardArt('FUNDS', size: 16),
                  Text(' ${pvN(jn(m['freeFundCost']))}', style: body(11.5, weight: FontWeight.w800, color: const Color(0xCCFFF3DA))),
                ]),
              ),
          ]),
          Container(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            decoration: const BoxDecoration(color: Color(0xF21C0C13), border: Border(top: BorderSide(color: Color(0xFFFFB347), width: 3))),
            child: SizedBox(
              height: 100,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                for (final r in jl(m['rewards']))
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: SizedBox(
                      width: 66,
                      child: Column(children: [
                        Container(
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF6E4), Color(0xFFF0DCB4)]),
                            border: Border.all(color: _rarity[js(r['rarity'])] ?? const Color(0xFFE7BC72), width: 2),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(alignment: Alignment.center, children: [
                            r['imageUrl'] != null ? MediaArt(url: mediaSrc(r['imageUrl']), size: 48) : RewardArt(js(r['kind']), size: 46),
                            if (r['kind'] == 'GIFT_CARD')
                              Positioned(left: 0, right: 0, bottom: 0, child: Container(color: const Color(0xD97A1A30), child: Text('Gift Card', textAlign: TextAlign.center, style: body(9, weight: FontWeight.w800, color: const Color(0xFFFFF3DA))))),
                          ]),
                        ),
                        const SizedBox(height: 4),
                        Text(js(r['label']), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10, weight: FontWeight.w800, color: const Color(0xE6FFF3DA))),
                        Text('${r['chance']}%', style: body(10, weight: FontWeight.w800, color: _rarity[js(r['rarity'])] ?? const Color(0xFFE7BC72))),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
      );

  Widget _result(List<Js> won) {
    final many = won.length > 1;
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: .8),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .85, end: 1),
          duration: const Duration(milliseconds: 400),
          curve: Curves.elasticOut,
          builder: (_, s, child) => Transform.scale(scale: s, child: child),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 340),
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2D1A27), Color(0xFF130A11)]),
              border: Border.all(color: P.gold.withValues(alpha: .35)),
              boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 90, offset: Offset(0, 40))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(many ? 'Shabaash!' : 'You won', style: display(24, color: P.cream)),
              Text(many ? '${won.length} rewards' : 'A fresh reward for the Parivar', style: body(11.5, color: P.cream.withValues(alpha: .5))),
              const SizedBox(height: 16),
              Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
                for (final (i, r) in won.indexed)
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 400 + i * 90),
                    curve: Curves.easeOutBack,
                    builder: (_, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform(alignment: Alignment.center, transform: Matrix4.identity()..rotateY((1 - v) * pi / 2), child: child)),
                    child: SizedBox(
                      width: many ? 84 : 120,
                      child: Column(children: [
                        Container(
                          width: many ? 74 : 104,
                          height: many ? 74 : 104,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: Colors.white.withValues(alpha: .06),
                            border: Border.all(color: _rarity[js(r['rarity'])] ?? const Color(0xFFE7BC72), width: 1.5),
                            boxShadow: [BoxShadow(color: (_rarity[js(r['rarity'])] ?? const Color(0xFFE7BC72)).withValues(alpha: .5), blurRadius: 20, offset: const Offset(0, 8), spreadRadius: -8)],
                          ),
                          alignment: Alignment.center,
                          child: RewardArt(js(r['kind']), size: many ? 50 : 78),
                        ),
                        const SizedBox(height: 6),
                        Text(js(r['label']), textAlign: TextAlign.center, style: body(11.5, weight: FontWeight.w700, color: P.cream)),
                        Text(js(r['rarity']).toUpperCase(), style: body(9.5, weight: FontWeight.w800, color: _rarity[js(r['rarity'])] ?? const Color(0xFFE7BC72))),
                      ]),
                    ),
                  ),
              ]),
              const SizedBox(height: 16),
              Text('Coins and charm go to your wallet; funds and chests go to the Parivar treasury (only the Mukhiya sends a chest to the family); Kavach shields the whole Parivar.',
                  textAlign: TextAlign.center, style: body(10.5, height: 1.35, color: P.cream.withValues(alpha: .45))),
              const SizedBox(height: 16),
              PvGoldButton('Collect', onTap: () => setState(() => _won = null)),
              if (widget.onGo != null && won.any((r) => r['kind'] == 'CHEST')) ...[
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () {
                    setState(() => _won = null);
                    Navigator.of(context).pop();
                    widget.onGo!('chests');
                  },
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .3))),
                    child: Text('🧰 Chest Treasury me dekho', style: display(13.5, color: P.cream)),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------ chests ------------------------------ */

class _ChestsSheet extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  const _ChestsSheet({required this.p, required this.onChanged});

  @override
  State<_ChestsSheet> createState() => _ChestsSheetState();
}

class _ChestsSheetState extends State<_ChestsSheet> with _Loader<_ChestsSheet, (Js, List<PvInventoryRow>)> {
  String? _busy;
  String? _got;
  final _odds = <String>{};

  @override
  int get every => 15;

  @override
  Future<(Js, List<PvInventoryRow>)> fetch() async {
    final r = await Future.wait([parivarChestsInfo(widget.p.id), parivarInventory(widget.p.id).catchError((_) => <PvInventoryRow>[])]);
    return (r[0] as Js, r[1] as List<PvInventoryRow>);
  }

  Future<void> _act(String key, Future<void> Function() f, [String? ok]) async {
    setState(() => _busy = key);
    try {
      await f();
      if (!mounted) return;
      if (ok != null) showToast(context, ok);
      _refreshCoins(context);
      await reload();
      widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Widget _oddsOf(List<Js> types, String ref) {
    final odds = jl(types.where((t) => js(t['id']) == ref).firstOrNull?['rewards']);
    if (odds.isEmpty) return const SizedBox();
    final open = _odds.contains(ref);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(onTap: () => setState(() => open ? _odds.remove(ref) : _odds.add(ref)), child: Text('${open ? '▾' : '▸'} Chances: what can come out', style: body(11.5, weight: FontWeight.w800, color: P.gold))),
        if (open)
          for (final o in odds)
            Row(children: [Expanded(child: Text(js(o['label']), style: body(11.5, color: P.cream.withValues(alpha: .8)))), Text('${o['chance']}%', style: body(11.5, weight: FontWeight.w800, color: P.gold))]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dd = data;
    final p = widget.p;
    return Stack(children: [
      if (dd == null)
        _loading(error, reload)
      else
        Builder(builder: (_) {
          final d = dd.$1;
          final types = jl(d['types']);
          final sent = jl(d['sent']).where((c) => c['status'] == 'OPEN').toList();
          final myChests = dd.$2.where((r) => r.kind == 'CHEST' && r.qty > 0).toList();
          final canSend = d['canSend'] == true;
          final ownedOk = d['canSendOwned'] == null ? canSend : d['canSendOwned'] == true;
          final funds = jn(d['funds']);
          return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            _label('In the Parivar treasury', top: 0),
            if (myChests.isEmpty) _empty('No chest in the treasury yet. Chests won in Gacha or bought in the Parivar shop come here.'),
            for (final r in myChests)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: LinearGradient(colors: [P.gold.withValues(alpha: .12), P.surface]), border: Border.all(color: P.gold.withValues(alpha: .25))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const RewardArt('P_GIFT', size: 42),
                    const SizedBox(width: 12),
                    _titleSub(r.name ?? 'Chest', ownedOk ? 'Kholo: poora Parivar apna hissa claim karega.' : 'Treasury mein hai. Sirf Mukhiya ise Parivar ko bhej sakta hai.'),
                    Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: P.gold.withValues(alpha: .2), borderRadius: BorderRadius.circular(99)), child: Text('×${pvN(r.qty)}', style: body(11.5, weight: FontWeight.w800, color: P.gold))),
                    if (ownedOk) ...[const SizedBox(width: 8), _Btn('Open', _busy != null ? null : () => _act('o${r.ref}', () => parivarSendChest(p.id, r.ref), '${r.name ?? 'Chest'} khul gaya: sabko claim karne ko mila 🎁'))],
                  ]),
                  _oddsOf(types, r.ref),
                ]),
              ),
            _label('Open for you'),
            if (sent.isEmpty) _empty('No chest is open right now.'),
            for (final c in sent)
              _row(gradient: LinearGradient(colors: [P.gold.withValues(alpha: .15), P.surface]), border: P.gold.withValues(alpha: .3), children: [
                const RewardArt('P_GIFT', size: 46),
                const SizedBox(width: 12),
                _titleSub(js(c['name']), '${c['claimed']}/${c['pieces']} claimed · closes in ${_countdown(_at(c['expiresAt']))}'),
                if (c['claimedByMe'] == true)
                  Flexible(
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(LucideIcons.check, size: 16, color: P.speak),
                      Flexible(child: Text(c['myLabel'] != null ? ' Mila: ${c['myLabel']}' : ' Claimed', textAlign: TextAlign.right, style: body(12, weight: FontWeight.w800, color: P.speak))),
                    ]),
                  )
                else
                  _Btn('Claim', _busy != null || jn(c['claimed']) >= jn(c['pieces']) ? null : () => _act(js(c['id']), () async {
                        final r = await parivarClaimChest(p.id, js(c['id']));
                        if (mounted) setState(() => _got = js(r['label'], 'A reward'));
                      })),
              ]),
            if (canSend || ownedOk) ...[
              _label('Send a chest to the Parivar'),
              for (final t in types.where((t) => jn(t['owned']) > 0 ? ownedOk : canSend))
                _row(children: [
                  const RewardArt('P_GIFT', size: 40),
                  const SizedBox(width: 12),
                  _titleSub(js(t['name']), '${t['pieces']} pieces · ${jn(t['owned']) > 0 ? 'you have ${pvN(jn(t['owned']))}' : '${pvN(jn(t['priceFunds']))} funds'}'),
                  _Btn('Send', _busy != null || (jn(t['owned']) == 0 && funds < jn(t['priceFunds'])) ? null : () => _act(js(t['id']), () => parivarSendChest(p.id, js(t['id'])), '${t['name']} sent to the Parivar 🎁')),
                ]),
            ] else
              Padding(padding: const EdgeInsets.only(top: 16), child: Text('Sirf Mukhiya chest khol sakta hai.', style: body(12, color: P.muted))),
          ]);
        }),
      if (_got != null)
        Positioned.fill(
          child: Container(
            color: Colors.black.withValues(alpha: .85),
            alignment: Alignment.center,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TweenAnimationBuilder<double>(tween: Tween(begin: .2, end: 1), duration: const Duration(milliseconds: 600), curve: Curves.elasticOut, builder: (_, s, c) => Transform.scale(scale: s, child: c), child: const RewardArt('P_GIFT', size: 96)),
              const SizedBox(height: 8),
              Text(_got!, style: display(22, color: P.gold)),
              const SizedBox(height: 20),
              _Btn('Nice!', () => setState(() => _got = null)),
            ]),
          ),
        ),
    ]);
  }
}

/* ------------------------------ Kavach ------------------------------ */

class _KavachSheet extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  const _KavachSheet({required this.p, required this.onChanged});

  @override
  State<_KavachSheet> createState() => _KavachSheetState();
}

class _KavachSheetState extends State<_KavachSheet> with _Loader<_KavachSheet, Js>, SingleTickerProviderStateMixin {
  String? _busy;
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  Timer? _tick;

  @override
  int get every => 20;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _pulse.dispose();
    _tick?.cancel();
    super.dispose();
  }

  @override
  Future<Js> fetch() => parivarKavachInfo(widget.p.id);

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (d == null) return _loading(error, reload);
    final a = d['active'] == null ? null : jo(d['active']);
    final canManage = d['canManage'] == true;
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: a != null ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF14301F), P.surface]) : null,
          color: a == null ? P.surface : null,
          border: Border.all(color: a != null ? P.speak.withValues(alpha: .4) : P.line),
        ),
        child: Column(children: [
          AnimatedBuilder(animation: _pulse, builder: (_, c) => Transform.scale(scale: a != null ? 1 + .08 * sin(_pulse.value * pi) : 1, child: c), child: Text(a != null ? '🛡️' : '⚠️', style: const TextStyle(fontSize: 44))),
          if (a != null) ...[
            Text('${a['name']} is on', style: display(18)),
            Text('Stops ${a['strength']}% of Chori attempts · ${_countdown(_at(a['expiresAt']))} left', textAlign: TextAlign.center, style: body(12.5, color: P.speak)),
          ] else ...[
            Text('No Kavach', style: display(18)),
            Text('Your treasury (${pvN(widget.p.funds)} funds) is open to Chori.', textAlign: TextAlign.center, style: body(12.5, color: P.muted)),
          ],
        ]),
      ),
      const SizedBox(height: 16),
      for (final t in jl(d['types']))
        _row(children: [
          const Text('🛡️', style: TextStyle(fontSize: 24)),
          const SizedBox(width: 12),
          _titleSub(
            js(t['name']),
            'Stops ${t['strength']}% · lasts ${jn(t['durationMinutes']) >= 60 ? '${(jn(t['durationMinutes']) / 60).round()}h' : '${t['durationMinutes']}m'}${jn(t['owned']) > 0 ? ' · you own ${t['owned']}' : ' · ${pvN(jn(t['priceFunds']))} funds'}',
            extra: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (t['locked'] == true) Text('Needs Parivar level ${t['minLevel']}', style: body(11, color: P.coral)),
              if (jn(t['cooldownLeftSeconds']) > 0) Text('Cooling down ${_countdown(DateTime.now().add(Duration(seconds: jn(t['cooldownLeftSeconds']))))}', style: body(11, color: P.muted)),
            ]),
          ),
          _Btn(
            'Switch on',
            _busy != null || !canManage || t['locked'] == true || jn(t['cooldownLeftSeconds']) > 0
                ? null
                : () async {
                    setState(() => _busy = js(t['id']));
                    try {
                      final r = await parivarActivateKavach(widget.p.id, js(t['id']));
                      if (!mounted) return;
                      setState(() => data = r);
                      showToast(context, '${t['name']} is on 🛡️');
                      widget.onChanged();
                    } catch (e) {
                      if (mounted) showToast(context, errText(e));
                    } finally {
                      if (mounted) setState(() => _busy = null);
                    }
                  },
          ),
        ]),
      if (!canManage) Padding(padding: const EdgeInsets.only(top: 12), child: Text('Only the Mukhiya, or people they allow, can switch on a Kavach.', style: body(12, color: P.muted))),
      if (jl(d['history']).isNotEmpty) ...[
        _label('Recent'),
        for (final h in jl(d['history']))
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('${h['name']} · ${_short(_at(h['startsAt']))}${h['by'] != null ? ' · by ${h['by']}' : ''}', style: body(12, color: P.cream.withValues(alpha: .8))),
          ),
      ],
    ]);
  }
}

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _short(DateTime d, {bool time = true}) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${d.day} ${_mon[d.month - 1]}${time ? ', $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'am' : 'pm'}' : ''}';
}

/* ------------------------------ Chori ------------------------------ */

class _ChoriSheet extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  const _ChoriSheet({required this.p, required this.onChanged});

  @override
  State<_ChoriSheet> createState() => _ChoriSheetState();
}

class _ChoriSheetState extends State<_ChoriSheet> with _Loader<_ChoriSheet, Js> {
  String? _busy;
  (String, int, String)? _res;

  @override
  int get every => 20;

  @override
  Future<Js> fetch() => parivarChori(widget.p.id);

  @override
  Widget build(BuildContext context) {
    final c = data;
    return Stack(children: [
      if (c == null)
        _loading(error, reload)
      else
        ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          if (c['canToggle'] == true && c['enabled'] == true)
            GestureDetector(
              onTap: () async {
                try {
                  final r = await parivarSetChoriMembers(widget.p.id, c['membersAllowed'] != true);
                  if (mounted) setState(() => data = r);
                } catch (e) {
                  if (mounted) showToast(context, errText(e));
                }
              },
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: pnCard(radius: 16),
                child: Row(children: [
                  _titleSub('Members can use Chori', 'You, the Mukhiya, decide. Off: only you can.'),
                  PvSwitch(on: c['membersAllowed'] == true, onColor: P.speak.withValues(alpha: .8)),
                ]),
              ),
            ),
          if (c['blockedReason'] != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
              child: Text(js(c['blockedReason']), style: body(13, color: P.coral)),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${c['successPercent']}% chance · takes ${c['takePercent']}% of their treasury (up to ${pvN(jn(c['maxTake']))}) · ${c['attemptsLeft']}/${c['dailyAttempts']} attempts left today${jn(c['failPenalty']) > 0 ? ' · a failed try costs ${pvN(jn(c['failPenalty']))} funds' : ''}',
                style: body(12, color: P.muted),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: c['myKavach'] != null
                ? Text('🛡️ Your ${jo(c['myKavach'])['name']} is on (${jo(c['myKavach'])['strength']}%).', style: body(12, color: P.speak))
                : Text('⚠️ You have no Kavach. Others can take from your treasury.', style: body(12, color: P.coral)),
          ),
          if (c['enabled'] == true && c['blockedReason'] == null) ...[
            _label('Pick a Parivar'),
            if (jl(c['targets']).isEmpty) _empty('No Parivar has enough in its treasury right now.'),
            for (final t in jl(c['targets']))
              _row(children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: pvHex(js(t['color'])).withValues(alpha: .2), borderRadius: BorderRadius.circular(12)),
                  alignment: Alignment.center,
                  child: Text(js(t['emblem'], '🪔'), style: const TextStyle(fontSize: 22)),
                ),
                const SizedBox(width: 12),
                _titleSub(js(t['name']), '[${t['sign']}] · Lv ${t['level']} · ${pvN(jn(t['funds']))} funds${t['kavach'] == true ? ' · 🛡️ Kavach on' : ''}'),
                _Btn(
                  'Chori',
                  _busy != null || jn(c['attemptsLeft']) < 1
                      ? null
                      : () async {
                          if (!await confirmDialog(context, 'Chori', 'Try Chori on ${t['name']}?', 'Chori')) return;
                          setState(() => _busy = js(t['id']));
                          try {
                            final r = await parivarAttempt(widget.p.id, js(t['id']));
                            if (!mounted) return;
                            setState(() => _res = (js(r['result']), jn(r['amount']), js(t['name'])));
                            await reload();
                            widget.onChanged();
                          } catch (e) {
                            if (mounted) showToast(context, errText(e));
                          } finally {
                            if (mounted) setState(() => _busy = null);
                          }
                        },
                  tone: 'danger',
                ),
              ]),
          ],
          if (jl(c['history']).isNotEmpty) ...[
            _label('History'),
            for (final h in jl(c['history']))
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: pnCard(radius: 12),
                child: Text.rich(TextSpan(style: body(12.5), children: _choriLine(h))),
              ),
          ],
        ]),
      if (_res != null)
        Positioned.fill(
          child: Container(
            color: Colors.black.withValues(alpha: .85),
            alignment: Alignment.center,
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: .3, end: 1),
                duration: const Duration(milliseconds: 600),
                curve: Curves.elasticOut,
                builder: (_, s, ch) => Transform.scale(scale: s, child: ch),
                child: Text(_res!.$1 == 'SUCCESS' ? '🥷' : _res!.$1 == 'BLOCKED' ? '🛡️' : '😅', style: const TextStyle(fontSize: 64)),
              ),
              const SizedBox(height: 8),
              Text(_res!.$1 == 'SUCCESS' ? 'Chori worked! +${pvN(_res!.$2)}' : _res!.$1 == 'BLOCKED' ? 'Their Kavach held' : 'Chori failed', textAlign: TextAlign.center, style: display(22)),
              Text(_res!.$3, style: body(12.5, color: P.muted)),
              const SizedBox(height: 20),
              _Btn('OK', () => setState(() => _res = null)),
            ]),
          ),
        ),
    ]);
  }

  List<TextSpan> _choriLine(Js h) {
    final ok = h['result'] == 'SUCCESS';
    final b = body(12.5, weight: FontWeight.w800);
    if (h['direction'] == 'OUT') {
      return [
        TextSpan(text: '${h['who'] ?? 'Someone'} tried Chori on '),
        TextSpan(text: js(h['other']), style: b),
        const TextSpan(text: ': '),
        TextSpan(text: ok ? 'took ${pvN(jn(h['amount']))}' : h['result'] == 'BLOCKED' ? 'stopped by Kavach' : 'failed', style: b.copyWith(color: ok ? P.speak : P.coral)),
      ];
    }
    return [
      TextSpan(text: js(h['other']), style: b),
      const TextSpan(text: ' tried Chori on you: '),
      TextSpan(text: ok ? 'took ${pvN(jn(h['amount']))}' : h['result'] == 'BLOCKED' ? 'your Kavach held' : 'failed', style: b.copyWith(color: ok ? P.coral : P.speak)),
    ];
  }
}

/* ------------------------------ red packets ------------------------------ */

String _left(dynamic iso) {
  final ms = _at(iso).difference(DateTime.now()).inMilliseconds;
  if (ms <= 0) return 'band';
  final h = ms ~/ 3600000, m = (ms % 3600000) ~/ 60000;
  return h > 0 ? '$h ghante $m min' : '$m min';
}

final _packetCache = <String, (DateTime, Js)>{};

/// The red packet card inside the family chat (a system line that starts with ::redpacket::).
class RedPacketChatCard extends StatefulWidget {
  final ParivarProfile p;
  final String packetId, from, message;
  final int total, pieces;
  const RedPacketChatCard({super.key, required this.p, required this.packetId, required this.from, required this.total, required this.pieces, required this.message});

  @override
  State<RedPacketChatCard> createState() => _RedPacketChatCardState();
}

class _RedPacketChatCardState extends State<RedPacketChatCard> {
  Js? _pk;
  bool _busy = false;
  int? _won;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 12), (_) {
      _packetCache.remove(widget.p.id);
      _load();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  void _use(Js d) {
    if (mounted) setState(() => _pk = jl(d['packets']).where((x) => js(x['id']) == widget.packetId).firstOrNull);
  }

  void _load() {
    final hit = _packetCache[widget.p.id];
    if (hit != null && DateTime.now().difference(hit.$1).inMilliseconds < 8000) return _use(hit.$2);
    parivarRedPackets(widget.p.id).then((d) {
      _packetCache[widget.p.id] = (DateTime.now(), d);
      _use(d);
    }).catchError((_) {});
  }

  Future<void> _claim() async {
    if (_busy || _pk == null) return;
    setState(() => _busy = true);
    try {
      final amount = await parivarClaimRedPacket(widget.p.id, widget.packetId);
      if (!mounted) return;
      setState(() => _won = amount);
      _refreshCoins(context);
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      _packetCache.remove(widget.p.id);
      _load();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pk = _pk;
    final open = pk == null || (pk['status'] == 'OPEN' && jn(pk['claimed']) < jn(pk['pieces']));
    const green = Color(0xFF7DFF9A);
    Widget note(String t, Color c) => Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(vertical: 8),
          width: double.infinity,
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
          child: Text(t, textAlign: TextAlign.center, style: body(13.5, weight: FontWeight.w900, color: c)),
        );
    return Center(
      child: Container(
        width: min(320, MediaQuery.sizeOf(context).width * .94 - 24),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFC1121F), Color(0xFF6A0B16)]),
          border: Border.all(color: const Color(0x80FFD36E)),
          boxShadow: const [BoxShadow(color: Color(0xCCC1121F), blurRadius: 28, offset: Offset(0, 12), spreadRadius: -12)],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('🧧 ${widget.from} ne Parivar ko red packet bheja', style: body(12, weight: FontWeight.w800, color: const Color(0xFFFFE9A8))),
          Row(children: [
            const RewardArt('COINS', size: 20),
            Text(' ${pvN(widget.total)}', style: display(22, weight: FontWeight.w900, color: Colors.white)),
            Text(' · ${widget.pieces} hisse', style: body(12, weight: FontWeight.w700, color: Colors.white70)),
          ]),
          if (widget.message.isNotEmpty) Text('“${widget.message}”', style: body(12, color: Colors.white70).copyWith(fontStyle: FontStyle.italic)),
          if (_won != null)
            note('✅ +${pvN(_won!)} coins wallet me aa gaye!', green)
          else if (pk?['claimedByMe'] == true)
            note('Aapne ${pvN(jn(pk?['myCoins']))} coins liye', green)
          else if (open)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Opacity(
                opacity: _busy || pk == null ? .6 : 1,
                child: GestureDetector(
                  onTap: _busy || pk == null ? null : _claim,
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A8), Color(0xFFE0A93A)]),
                      boxShadow: const [BoxShadow(color: Color(0xFF8A5A12), offset: Offset(0, 3))],
                    ),
                    child: Text(_busy ? 'Khul raha hai…' : 'KHOLO', style: display(14, weight: FontWeight.w900, color: const Color(0xFF4A2600))),
                  ),
                ),
              ),
            )
          else
            note('Ye red packet band ho gaya', Colors.white70),
          if (pk != null) ...[
            const SizedBox(height: 8),
            Text('${pk['claimed']}/${pk['pieces']} khule${open ? ' · ${_left(pk['expiresAt'])} baaki' : ''}', style: body(11, weight: FontWeight.w700, color: Colors.white70)),
            if (jl(pk['top']).isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
                child: Column(children: [
                  for (final (i, t) in jl(pk['top']).indexed)
                    Row(children: [
                      SizedBox(width: 16, child: Text('${i + 1}', textAlign: TextAlign.center, style: body(11, weight: FontWeight.w900, color: const Color(0xFFFFD36E)))),
                      const SizedBox(width: 8),
                      Expanded(child: Text(js(t['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w600, color: Colors.white))),
                      Text(pvN(jn(t['coins'])), style: body(12, weight: FontWeight.w800, color: const Color(0xFFFFE27A))),
                    ]),
                ]),
              ),
          ],
        ]),
      ),
    );
  }
}

class _RedPacketSheet extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  final void Function(String) onGo;
  const _RedPacketSheet({required this.p, required this.onChanged, required this.onGo});

  @override
  State<_RedPacketSheet> createState() => _RedPacketSheetState();
}

class _RedPacketSheetState extends State<_RedPacketSheet> with _Loader<_RedPacketSheet, Js> {
  String? _busy;
  int? _won;
  bool _equal = false;
  final _msg = TextEditingController();
  String _key = newKey();

  @override
  int get every => 15;

  @override
  Future<Js> fetch() => parivarRedPackets(widget.p.id);

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  Future<void> _claim(Js pk) async {
    if (_busy != null) return;
    setState(() => _busy = js(pk['id']));
    try {
      final a = await parivarClaimRedPacket(widget.p.id, js(pk['id']));
      if (!mounted) return;
      setState(() => _won = a);
      _refreshCoins(context);
      widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      reload();
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _send(Js o) async {
    if (_busy != null) return;
    setState(() => _busy = 'send${o['typeId']}');
    try {
      await parivarSendRedPacket(widget.p.id, {'typeId': int.tryParse(js(o['typeId'])) ?? o['typeId'], 'equal': _equal, 'message': _msg.text}, _key);
      if (!mounted) return;
      showToast(context, 'Red packet Parivar ko bhej diya 🧧');
      _msg.clear();
      reload();
      widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      _key = newKey();
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Stack(children: [
      if (d == null)
        _loading(error, reload)
      else
        ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          if (d['canSend'] == true)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7A1226), Color(0xFF2A0B14)]), border: Border.all(color: P.gold.withValues(alpha: .3))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Parivar ke store me jo red packet hain unhe bhejo. Naya chahiye to Parivar shop se kharido.', style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .85))),
                if (jl(d['owned']).isEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      Expanded(child: Text('Abhi store me koi red packet nahi hai.', style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7)))),
                      _Btn('🛒 Shop kholo', () => widget.onGo('shop')),
                    ]),
                  )
                else ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    for (final (v, label) in const [(false, 'Random hisse'), (true, 'Barabar hisse')])
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: v ? 0 : 8),
                          child: GestureDetector(
                            onTap: () => setState(() => _equal = v),
                            child: Container(
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: _equal == v ? P.gold : Colors.white.withValues(alpha: .1)),
                              child: Text(label, style: body(12.5, weight: FontWeight.w800, color: _equal == v ? P.ink : P.cream)),
                            ),
                          ),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white10)),
                    alignment: Alignment.center,
                    child: TextField(
                      controller: _msg,
                      maxLength: 80,
                      style: body(13.5),
                      decoration: InputDecoration(isCollapsed: true, counterText: '', border: InputBorder.none, hintText: 'Sandesh (optional)', hintStyle: body(13.5, color: P.cream.withValues(alpha: .35))),
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final o in jl(d['owned']))
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0xFFC1121F), borderRadius: BorderRadius.circular(12)), alignment: Alignment.center, child: const Text('🧧', style: TextStyle(fontSize: 24))),
                        const SizedBox(width: 12),
                        _titleSub('${o['name']} ×${pvN(jn(o['qty']))}', '${pvN(jn(o['coins']))} coins · ${min(jn(o['pieces']), jn(d['members']))} hisse', subColor: P.cream.withValues(alpha: .6)),
                        _smallPill(_busy == 'send${o['typeId']}' ? '…' : 'Bhejo', _busy != null ? null : () => _send(o), const Color(0xFFE0A93A), const Color(0xFF4A2600)),
                      ]),
                    ),
                  GestureDetector(
                    onTap: () => widget.onGo('shop'),
                    child: Container(height: 36, alignment: Alignment.center, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)), child: Text('🛒 Aur red packet kharido', style: body(12, weight: FontWeight.w700))),
                  ),
                ],
              ]),
            )
          else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(16)),
              child: Text('Red packet Mukhiya (ya jise admin ne ijazat di ho) bhejta hai. Jab bheje, yahan kholna.', style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7))),
            ),
          _label('Parivar ke red packets'),
          if (jl(d['packets']).isEmpty) _empty('Abhi koi red packet nahi hai.'),
          for (final pk in jl(d['packets'])) _packetRow(pk),
        ]),
      if (_won != null)
        Positioned.fill(
          child: Container(
            color: Colors.black.withValues(alpha: .85),
            alignment: Alignment.center,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TweenAnimationBuilder<double>(tween: Tween(begin: .2, end: 1), duration: const Duration(milliseconds: 700), curve: Curves.elasticOut, builder: (_, s, c) => Transform.scale(scale: s, child: c), child: const Text('🧧', style: TextStyle(fontSize: 84))),
              const SizedBox(height: 8),
              Row(mainAxisSize: MainAxisSize.min, children: [const RewardArt('COINS', size: 32), Text(' +${pvN(_won!)}', style: display(30, weight: FontWeight.w900, color: const Color(0xFFFFE27A)))]),
              Text('Coins aapke wallet me aa gaye!', style: body(13, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8))),
              const SizedBox(height: 20),
              _smallPill('Shukriya', () => setState(() => _won = null), P.gold, P.ink),
            ]),
          ),
        ),
    ]);
  }

  Widget _packetRow(Js pk) {
    final open = pk['status'] == 'OPEN' && jn(pk['claimed']) < jn(pk['pieces']);
    final hot = open && pk['claimedByMe'] != true;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: hot ? LinearGradient(colors: [const Color(0xB37A1226), P.surface]) : null,
        color: hot ? null : P.surface,
        border: Border.all(color: hot ? P.gold.withValues(alpha: .4) : P.line),
      ),
      child: Column(children: [
        Row(children: [
          Container(width: 48, height: 48, decoration: BoxDecoration(color: const Color(0xFFC1121F), borderRadius: BorderRadius.circular(12)), alignment: Alignment.center, child: const Text('🧧', style: TextStyle(fontSize: 26))),
          const SizedBox(width: 12),
          _titleSub(
            '${pk['sender']} ka red packet · ${pvN(jn(pk['total']))} coins',
            '${pk['message'] != null && js(pk['message']).isNotEmpty ? '“${pk['message']}” · ' : ''}${pk['claimed']}/${pk['pieces']} khule · ${open ? '${_left(pk['expiresAt'])} baaki' : pk['status'] == 'DONE' ? 'sab hisse ho gaye' : 'band'}',
          ),
          if (pk['claimedByMe'] == true)
            Row(children: [const RewardArt('COINS', size: 16), Text(' +${pvN(jn(pk['myCoins']))}', style: body(12, weight: FontWeight.w800, color: const Color(0xFF7DFF9A)))])
          else if (open)
            _smallPill('Kholo', _busy != null ? null : () => _claim(pk), const Color(0xFFE0A93A), const Color(0xFF4A2600)),
        ]),
        if (jl(pk['top']).isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .1)))),
            child: Column(children: [
              for (final (i, t) in jl(pk['top']).indexed)
                Row(children: [
                  SizedBox(width: 16, child: Text('${i + 1}', textAlign: TextAlign.center, style: body(11, weight: FontWeight.w900, color: P.gold))),
                  const SizedBox(width: 8),
                  Expanded(child: Text(js(t['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8)))),
                  const RewardArt('COINS', size: 14),
                  Text(' ${pvN(jn(t['coins']))}', style: body(12, weight: FontWeight.w800, color: const Color(0xFFFFE27A))),
                ]),
            ]),
          ),
      ]),
    );
  }
}

/* ------------------------------ help ------------------------------ */

class _HelpSheet extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  const _HelpSheet({required this.p, required this.onChanged});

  @override
  State<_HelpSheet> createState() => _HelpSheetState();
}

class _HelpSheetState extends State<_HelpSheet> {
  List<Js>? _bans;
  String? _busy;
  bool get _canManage => widget.p.myRole == 'LEADER' || widget.p.can('REMOVE_MEMBERS');

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    if (!_canManage) return;
    parivarBans(widget.p.id).then((b) => mounted ? setState(() => _bans = b) : null).catchError((_) => mounted ? setState(() => _bans = []) : null);
  }

  static const _items = [
    ('🧧', 'Red packet: Mukhiya Parivar ke liye coins ka red packet bhejta hai (apne wallet ya treasury se). Har member ek hissa kholta hai.'),
    ('🚫', 'Ban: Members tab me kisi member ke saamne Ban dabao. Wo Parivar se nikal jata hai aur dobara jud ya apply nahi kar sakta.'),
    ('✅', 'Unban: neeche ban ki list me Unban dabao, wo phir se jud sakta hai.'),
    ('🚪', 'Remove: member ko sirf nikalna ho (ban nahi) to Remove dabao. Wo dobara apply kar sakta hai.'),
    ('📣', 'Announcement, join karne ka tareeka (Open ya Approval), naam aur logo: Manage tab me Mukhiya badalta hai.'),
    ('🛡️', 'Kavach, Chests, Gacha, Treasury: Mukhiya inhe chalata hai. Chest sirf Mukhiya kholta hai.'),
    ('🆘', 'Koi dikkat ho to Parivar chat me Mukhiya ko batao. Admin team bhi har Parivar ke ban aur red packets dekh sakti hai.'),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      for (final (icon, text) in _items)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: pnCard(radius: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(icon, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: body(12.5, weight: FontWeight.w600, height: 1.35, color: P.cream.withValues(alpha: .85)))),
          ]),
        ),
      if (_canManage) ...[
        _label('Ban ki list'),
        if (_bans == null) _empty('Dhoondh rahe hain…') else if (_bans!.isEmpty) _empty('Abhi koi ban nahi hai.'),
        for (final b in _bans ?? const <Js>[])
          _row(children: [
            _titleSub('${b['name']}  #${b['publicId']}', js(b['reason'])),
            _smallPill('Unban', _busy != null
                ? null
                : () async {
                    setState(() => _busy = js(b['userId']));
                    try {
                      await parivarUnban(widget.p.id, js(b['userId']));
                      if (!mounted) return;
                      showToast(context, '${b['name']} ka ban hata diya');
                      _load();
                      widget.onChanged();
                    } catch (e) {
                      if (mounted) showToast(context, errText(e));
                    } finally {
                      if (mounted) setState(() => _busy = null);
                    }
                  }, P.gold, P.ink),
          ]),
      ],
    ]);
  }
}

/* ------------------------------ guide ------------------------------ */

class _GuideSheet extends StatefulWidget {
  final ParivarProfile p;
  const _GuideSheet({required this.p});

  @override
  State<_GuideSheet> createState() => _GuideSheetState();
}

class _GuideSheetState extends State<_GuideSheet> {
  Js? _t;

  @override
  void initState() {
    super.initState();
    treasureState(widget.p.id).then((t) => mounted ? setState(() => _t = t) : null).catchError((_) => null);
  }

  @override
  Widget build(BuildContext context) {
    final lu = widget.p.levelUp;
    final t = _t;
    final txt = body(12.5, height: 1.45, color: P.cream.withValues(alpha: .75));
    final b = body(12.5, weight: FontWeight.w800, color: P.gold);
    Widget h(String s) => Padding(padding: const EdgeInsets.only(top: 24, bottom: 8), child: Text(s.toUpperCase(), style: body(11, weight: FontWeight.w800, color: P.gold.withValues(alpha: .8)).copyWith(letterSpacing: 1.4)));
    Widget step(int no, String title, List<InlineSpan> kids) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: pnCard(radius: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: 32, height: 32, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D899), Color(0xFFC9954A)])), alignment: Alignment.center, child: Text('$no', style: display(14, color: _ink))),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: display(14)), const SizedBox(height: 2), Text.rich(TextSpan(style: txt, children: kids))])),
          ]),
        );
    Widget feat(String icon, String title, String text) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(icon, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: body(13.5, weight: FontWeight.w800)), Text(text, style: txt)])),
          ]),
        );
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
      Text.rich(TextSpan(style: body(13, height: 1.45, color: P.cream.withValues(alpha: .8)), children: [
        const TextSpan(text: 'A Parivar is your family on Panchayat. Together you earn '),
        TextSpan(text: 'activity', style: b),
        const TextSpan(text: ', build a '),
        TextSpan(text: 'family fund', style: b),
        const TextSpan(text: ', level up, climb the ranking and open '),
        TextSpan(text: 'weekly treasure chests', style: b),
        const TextSpan(text: '.'),
      ])),
      h('The path to a bigger Parivar'),
      step(1, 'Join or create a Parivar', [const TextSpan(text: 'Find a Parivar in Search and join (or ask to join). You can also create your own and become its Mukhiya (Leader). Gather friends: a higher level lets more members in.')]),
      step(2, 'Earn weekly activity together', [
        const TextSpan(text: "Activity comes from what the family does together: sending gifts to each other, cheering, daily check-in and tasks. Every member's effort adds to the same number. It restarts every Monday 00:00, so be active every week."),
        if (t != null) ...[const TextSpan(text: ' This week your Parivar has '), TextSpan(text: lakhCr(jn(t['weekActivity'])), style: b), const TextSpan(text: '.')],
      ]),
      step(3, 'Fill the family fund', [const TextSpan(text: 'Members donate coins to the Parivar treasury. The fund pays for chests, Kavach, the shop and level ups, so a rich fund makes a strong Parivar.')]),
      step(4, 'Level up', [
        const TextSpan(text: 'A new level needs '),
        TextSpan(text: 'both', style: body(12.5, weight: FontWeight.w800)),
        const TextSpan(text: ' enough activity and enough fund. When both are ready, the Mukhiya presses '),
        TextSpan(text: 'Level up', style: body(12.5, weight: FontWeight.w800)),
        const TextSpan(text: '.'),
        if (lu != null) ...[
          TextSpan(text: ' Level ${lu.level} needs '),
          TextSpan(text: '${lakhCr(lu.expNeeded)} activity ${lu.expOk ? '✓' : ''}', style: b.copyWith(color: lu.expOk ? P.speak : P.gold)),
          const TextSpan(text: ' and '),
          TextSpan(text: '${lakhCr(lu.fundNeeded)} fund ${lu.fundOk ? '✓' : ''}', style: b.copyWith(color: lu.fundOk ? P.speak : P.gold)),
          const TextSpan(text: '.'),
        ],
        const TextSpan(text: ' '),
        if (lu?.spendAll == true) TextSpan(text: 'Levelling up uses up the whole family fund, so the fund starts again from 0. ', style: b),
        const TextSpan(text: 'A higher level gives a bigger frame, more members and more features.'),
      ]),
      step(5, 'Climb the ranking and win prizes', [const TextSpan(text: 'The weekly and the total ranking compare all Parivars. Top Parivars get prizes and appear in the World news.')]),
      h('Weekly Family Treasure'),
      Text.rich(TextSpan(style: txt, children: [
        const TextSpan(text: 'Reach a weekly activity target and the Parivar earns a chest. Any member can '),
        TextSpan(text: 'Claim', style: body(12.5, weight: FontWeight.w800)),
        const TextSpan(text: ' it into the Treasure. After its unlock timer ends it says '),
        TextSpan(text: 'Ready to Open', style: body(12.5, weight: FontWeight.w800)),
        const TextSpan(text: ', and the Mukhiya or a Deputy sends it: to everyone by luck, to one member, or takes it all. Rewards go straight to your wallet, Diamond wallet, bag and Parivar collection.'),
      ])),
      const SizedBox(height: 8),
      if (t != null)
        for (final x in jl(t['tiers']).where((x) => x['enabled'] != false))
          _row(children: [
            _titleSub(js(x['name']), '🪙 ${lakhCr(jn(x['poolCoins']))}${jn(x['poolDiamonds']) > 0 ? ' · 💎 ${lakhCr(jn(x['poolDiamonds']))}' : ''} · unlocks ${x['unlockMinutes']} min after claiming'),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text(lakhCr(jn(x['target'])), style: body(12, weight: FontWeight.w800, color: P.gold)), Text('ACTIVITY / WEEK', style: body(9, weight: FontWeight.w700, color: P.muted))]),
          ]),
      h('What you can do inside'),
      feat('💬', 'Family chat', 'Talk with everyone. Gifts and big wins appear here too.'),
      feat('🎁', 'Send gift', 'Gifts to a member (or to all) add activity for the Parivar and Charm for the receiver.'),
      feat('📣', 'Cheer', 'Spend coins to cheer the family and boost its activity and fund.'),
      feat('🎰', 'Gacha', 'Roll for coins, gifts, frames and more. Your free rolls are paid by the family fund.'),
      feat('🛒', 'Shop and Chests', 'The Parivar buys cards, Kavach and chests with its fund. Chests are shared piece by piece.'),
      feat('🛡️', 'Kavach', 'A shield for the treasury. While it is on, other Parivars find it harder to steal from you.'),
      feat('🥷', 'Chori', "Try to take a part of a rival Parivar's treasury. Success is a chance, and a failed try can cost you. Keep your own Kavach on."),
      feat('🎤', 'Family voice room', 'Unlocks at a Parivar level. Talk live together.'),
      h('Roles'),
      feat('👑', 'Mukhiya (Leader)', 'Runs the Parivar: levels it up, appoints Deputies, changes settings, and sends the weekly chests.'),
      feat('⭐', 'Deputy', 'Helps the Mukhiya and can also send the weekly chests.'),
      feat('🛠️', 'Admin', 'Helps with joins and members, as the Mukhiya allows.'),
      feat('🙂', 'Member', 'Be active, donate, claim chests and enjoy the rewards.'),
      h('Tips to grow fast'),
      for (final s in const [
        'Check in and finish the Tasks every day.',
        'Send gifts inside the Parivar. Many small gifts from many members add up fast.',
        'Reach the weekly targets before Monday, because the week starts again from zero.',
        'Keep a healthy fund for the level up, and use Kavach before rivals try Chori.',
        'Invite active friends. A Parivar with more active members opens better chests.',
      ])
        Padding(padding: const EdgeInsets.only(bottom: 6, left: 4), child: Text('•  $s', style: txt)),
    ]);
  }
}

/* ------------------------------ Family Treasure ------------------------------ */

const _treasureAccent = {'NORMAL': Color(0xFFF2C777), 'ADVANCED': Color(0xFF9D7BFF), 'RARE': Color(0xFFFFD36E), 'SUPER': Color(0xFFB04DFF)};
const _treasureBody = {'NORMAL': (Color(0xFF8A5A32), Color(0xFF4A2C16)), 'ADVANCED': (Color(0xFF3F5FD0), Color(0xFF1D2A6B)), 'RARE': (Color(0xFF7B2FC9), Color(0xFF35125F)), 'SUPER': (Color(0xFFD9A62B), Color(0xFF6B4208))};
const _treasureGlow = {'NORMAL': Color(0xFFF2C777), 'ADVANCED': Color(0xFF7AA2FF), 'RARE': Color(0xFFC07BFF), 'SUPER': Color(0xFFFFCF4A)};
const _tRarity = {'COMMON': Color(0xFFB9C0CC), 'PREMIUM': Color(0xFF5FB7FF), 'EPIC': Color(0xFFC58BFF), 'LEGENDARY': Color(0xFFFFD36E), 'ULTRA_RARE': Color(0xFFFF5D8F)};
const _tRarityLabel = {'COMMON': 'Common', 'PREMIUM': 'Premium', 'EPIC': 'Epic', 'LEGENDARY': 'Legendary', 'ULTRA_RARE': 'Ultra Rare'};
const _kindEmoji = {'GIFT': '🎁', 'ITEM': '🖼️', 'VIP_CARD': '👑', 'TITLE': '🏷️', 'BADGE': '🎖️', 'COLLECTIBLE': '✨', 'PROFILE_TITLE': '🏷️'};
bool _big(String r) => r == 'LEGENDARY' || r == 'ULTRA_RARE';
Color _accent(String t) => _treasureAccent[t] ?? _treasureAccent['NORMAL']!;
(Color, Color) _bodyOf(String t) => _treasureBody[t] ?? _treasureBody['NORMAL']!;

String _tClock(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '${h}h ${two(m)}m ${two(sec)}s' : '${two(m)}m ${two(sec)}s';
}

String _timeLeft(dynamic iso) {
  if (iso == null || '$iso'.isEmpty) return 'No time limit';
  final ms = _at(iso).difference(DateTime.now()).inMilliseconds;
  if (ms <= 0) return 'Expired';
  if (ms < 86400000) return '${max(1, (ms / 3600000).ceil())} hours left';
  final days = (ms / 86400000).ceil();
  return '$days day${days == 1 ? '' : 's'} left';
}

class _ItemChip extends StatelessWidget {
  final Js it;
  const _ItemChip(this.it);

  @override
  Widget build(BuildContext context) {
    final r = js(it['rarity'], 'COMMON');
    final c = _tRarity[r] ?? _tRarity['COMMON']!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: .13), borderRadius: BorderRadius.circular(99), border: Border.all(color: c.withValues(alpha: .4))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (it['imageUrl'] != null) MediaArt(url: mediaSrc(it['imageUrl']), size: 20) else Text(_kindEmoji[js(it['kind'])] ?? '🎁', style: const TextStyle(fontSize: 12)),
        const SizedBox(width: 6),
        Text(js(it['label']), style: body(11.5, weight: FontWeight.w800, color: c)),
        if (_big(r)) Text('  ${_tRarityLabel[r]!.toUpperCase()}', style: body(9.5, weight: FontWeight.w800, color: c.withValues(alpha: .8))),
      ]),
    );
  }
}

class _TreasureSheet extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  const _TreasureSheet({required this.p, required this.onChanged});

  @override
  State<_TreasureSheet> createState() => _TreasureSheetState();
}

class _TreasureSheetState extends State<_TreasureSheet> with _Loader<_TreasureSheet, Js> {
  Js? _mine;
  String? _busy;
  String _tab = 'chests';
  DateTime _loadedAt = DateTime.now();
  Timer? _tick;

  @override
  int get every => 15;

  @override
  Future<Js> fetch() async {
    final r = await treasureState(widget.p.id);
    _loadedAt = DateTime.now();
    return r;
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _play(String did) async {
    try {
      final o = await treasureOpening(widget.p.id, did);
      treasureSeen(widget.p.id, did).catchError((_) {});
      if (!mounted) return;
      await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder(opaque: false, pageBuilder: (_, _, _) => TreasureOpeningStage(data: o), transitionsBuilder: (_, a, _, c) => FadeTransition(opacity: a, child: c)));
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    }
  }

  Future<void> _run(String key, Future<void> Function() f) async {
    setState(() => _busy = key);
    try {
      await f();
      await reload();
      widget.onChanged();
      if (mounted) _refreshCoins(context);
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _sendChest(Js d, Js c) {
    openSheet<void>(context, title: 'Send Chest', builder: (sc) => _SendChest(
          chest: c,
          members: jl(d['members']),
          busy: _busy != null,
          onSend: (mode, target, targets) => _run('send', () async {
            final did = await treasureSend(widget.p.id, js(c['id']), mode, target: target, targets: targets);
            if (sc.mounted) Navigator.of(sc).pop();
            await _play(did);
          }),
        ));
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (d == null) return _loading(error, reload);
    final passed = DateTime.now().difference(_loadedAt).inSeconds;
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: pnCard(radius: 16),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text("THIS WEEK'S ACTIVITY", style: body(11, weight: FontWeight.w800, color: P.muted)),
              Text(pvN(jn(d['weekActivity'])), style: display(18)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('MY DIAMONDS', style: body(11, weight: FontWeight.w800, color: P.muted)),
            Text('💎 ${pvN(jn(d['diamonds']))}', style: display(18, color: const Color(0xFF7FD6FF))),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        for (final (k, label) in const [('chests', 'Treasure'), ('history', 'Openings'), ('mine', 'My rewards')])
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: k == 'mine' ? 0 : 8),
              child: GestureDetector(
                onTap: () {
                  setState(() => _tab = k);
                  if (k == 'mine') treasureMine(widget.p.id).then((m) => mounted ? setState(() => _mine = m) : null).catchError((_) => null);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: _tab == k ? P.gold.withValues(alpha: .9) : P.cream.withValues(alpha: .1)),
                  child: Text(label, style: body(12.5, weight: FontWeight.w800, color: _tab == k ? _ink : P.cream)),
                ),
              ),
            ),
          ),
      ]),
      if (_tab == 'chests') ...[
        _label('Your chests'),
        if (jl(d['chests']).isEmpty) _empty('No chest yet. Reach a weekly activity target below to earn one.'),
        for (final c in jl(d['chests'])) _chestRow(d, c, passed),
        _label('Weekly activity chests', top: 24),
        for (final t in jl(d['tiers']).where((t) => t['enabled'] != false)) _tierRow(d, t),
      ],
      if (_tab == 'history') ...[
        const SizedBox(height: 16),
        if (jl(d['history']).isEmpty) _empty('No chest has been opened yet.'),
        for (final h in jl(d['history']))
          GestureDetector(
            onTap: () => _play(js(h['id'])),
            child: _row(children: [
              ChestArt(tier: js(h['tier'], 'NORMAL'), size: 48, open: true),
              const SizedBox(width: 12),
              _titleSub(
                js(h['name']),
                '${h['mode'] == 'ALL' ? '${h['members']} members' : h['mode'] == 'TAKE_ALL' ? 'Taken by the sender' : h['mode'] == 'MULTIPLE' ? '${h['members']} chosen members' : 'Sent to one member'} · 🪙 ${pvN(jn(h['coins']))}${jn(h['diamonds']) > 0 ? ' · 💎 ${pvN(jn(h['diamonds']))}' : ''}',
                extra: Text('${h['sentBy'] != null ? 'by ${h['sentBy']} · ' : ''}${_short(_at(h['at']))}', style: body(11, color: P.cream.withValues(alpha: .5))),
              ),
              Text('Watch', style: body(11.5, weight: FontWeight.w800, color: P.gold)),
            ]),
          ),
      ],
      if (_tab == 'mine') _mineTab(),
    ]);
  }

  Widget _chestRow(Js d, Js c, int passed) {
    final tier = js(c['tier'], 'NORMAL');
    final bodyC = _bodyOf(tier);
    final accent = _accent(tier);
    final isTreasure = c['status'] == 'TREASURE';
    final left = isTreasure ? max(0, jn(c['secondsLeft']) - passed) : 0;
    final ready = isTreasure && left == 0;
    final p = widget.p;
    Widget action;
    if (!isTreasure) {
      action = _Btn('Claim', _busy != null ? null : () => _run(js(c['id']), () async {
            await treasureClaim(p.id, js(c['id']));
            if (mounted) showToast(context, 'Moved to the Family Treasure 🗝️');
          }));
    } else if (ready && d['canSend'] == true) {
      action = _Btn('Send Chest', _busy != null ? null : () => _sendChest(d, c));
    } else if (ready) {
      action = Text('Waiting for the Leader or a Deputy to send it', style: body(12, color: P.cream.withValues(alpha: .7)));
    } else {
      final rate = jn(jl(d['tiers']).where((t) => t['code'] == tier).firstOrNull?['skipCoinsPerMinute']);
      final cost = rate > 0 ? (left / 60).ceil() * rate : 0;
      action = Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(99)), child: Text('🔒 Locked', style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8)))),
        if (cost > 0)
          _Btn('⚡ Open now · ${pvN(cost)} coins', _busy != null
              ? null
              : () async {
                  if (!await confirmDialog(context, 'Open now', 'Open the ${c['name']} now for ${pvN(cost)} coins from your wallet?', 'Open')) return;
                  _run(js(c['id']), () async {
                    await treasureOpenNow(p.id, js(c['id']), cost);
                    if (mounted) showToast(context, 'Chest opened ⚡');
                  });
                }),
      ]);
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [bodyC.$2.withValues(alpha: .93), const Color(0xFF160A1F)]), border: Border.all(color: Colors.white.withValues(alpha: .15))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          ChestArt(tier: tier, size: 86),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(js(c['name']), style: display(15)),
              Text.rich(TextSpan(style: body(12, weight: FontWeight.w700, color: const Color(0xFFFFD36E)), children: [
                TextSpan(text: '🪙 ${pvN(jn(c['poolCoins']))}'),
                if (jn(c['poolDiamonds']) > 0) TextSpan(text: ' · 💎 ${pvN(jn(c['poolDiamonds']))}', style: const TextStyle(color: Color(0xFF7FD6FF))),
              ])),
              Text(!isTreasure ? 'Available to claim' : ready ? 'Ready to Open' : 'Unlocks in ${_tClock(left)}', style: body(12, weight: FontWeight.w700, color: accent)),
              if (c['claimedBy'] != null) Text('Claimed by ${c['claimedBy']}', style: body(11, color: P.cream.withValues(alpha: .6))),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Align(alignment: Alignment.centerRight, child: action),
      ]),
    );
  }

  Widget _tierRow(Js d, Js t) {
    final code = js(t['code'], 'NORMAL');
    final accent = _accent(code);
    final target = max(1, jn(t['target']));
    final week = jn(d['weekActivity']);
    final earned = t['earnedThisWeek'] == true;
    final pct = earned ? 1.0 : min(1.0, week / target);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: pnCard(radius: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          ChestArt(tier: code, size: 52),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(js(t['name']), style: display(14))),
                Text(earned ? 'Earned ✓' : '${pvN(min(week, target))} / ${pvN(target)}', style: body(11.5, weight: FontWeight.w800, color: accent)),
              ]),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  height: 8,
                  color: Colors.black38,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(widthFactor: pct, child: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: [_bodyOf(code).$1, accent])))),
                ),
              ),
              const SizedBox(height: 4),
              Text('🪙 ${pvN(jn(t['poolCoins']))}${jn(t['poolDiamonds']) > 0 ? ' · 💎 ${pvN(jn(t['poolDiamonds']))}' : ''} · unlocks ${t['unlockMinutes']} min after claiming', style: body(11, color: P.muted)),
            ]),
          ),
        ]),
        if (jl(t['rewards']).isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('CHANCES OF WHAT YOU CAN GET', style: body(10, weight: FontWeight.w800, color: P.muted)),
          const SizedBox(height: 4),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final r in jl(t['rewards']).take(16))
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: (_tRarity[js(r['rarity'])] ?? P.muted).withValues(alpha: .13), borderRadius: BorderRadius.circular(99)),
                child: Text('${_kindEmoji[js(r['kind'])] ?? '🎁'} ${r['label']}${r['chance'] is num ? ' · ${r['chance']}%' : ''}', style: body(10.5, weight: FontWeight.w700, color: _tRarity[js(r['rarity'])] ?? P.muted)),
              ),
          ]),
        ],
      ]),
    );
  }

  Widget _mineTab() {
    final m = _mine;
    if (m == null) return _loading('', () {});
    Widget tile(String? img, String fallback, String label, String sub, {String? badge, String? extra}) => Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .25))),
          child: Stack(children: [
            Column(children: [
              Container(width: 64, height: 64, decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)), alignment: Alignment.center, child: img != null ? MediaArt(url: img, size: 60) : Text(fallback, style: const TextStyle(fontSize: 26))),
              const SizedBox(height: 4),
              Text(label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: body(11.5, weight: FontWeight.w800, height: 1.2)),
              Text(sub, style: body(9.5, weight: FontWeight.w700, color: P.gold.withValues(alpha: .8))),
              if (extra != null) Text(extra, style: body(9.5, weight: FontWeight.w700, color: P.gold.withValues(alpha: .8))),
            ]),
            if (badge != null) Positioned(top: 0, right: 0, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)), child: Text(badge, style: body(10, weight: FontWeight.w800, color: Colors.white)))),
          ]),
        );
    Widget grid(List<Widget> kids) => GridView.count(crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: .72, children: kids);
    final bag = jl(m['bag']);
    final coll = jl(m['collection']);
    final wins = jl(m['wins']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (bag.isNotEmpty) ...[
        _label('Gifts and items won (in my Bag)', top: 16),
        grid([
          for (final b in bag)
            tile(mediaSrc(b['imageUrl']), b['kind'] == 'GIFT' ? '🎁' : '🖼️', js(b['label']), _timeLeft(b['expiresAt']), badge: b['kind'] == 'GIFT' && jn(b['qty']) > 1 ? '×${b['qty']}' : null),
        ]),
      ],
      if (coll.isNotEmpty) ...[
        _label('My Parivar collection', top: 16),
        grid([
          for (final c in coll)
            tile(mediaSrc(c['imageUrl']), c['kind'] == 'TITLE' ? '🏷️' : c['kind'] == 'GIFT' ? '🎁' : '🎖️', js(c['label']), js(c['category'], js(c['kind'])).toUpperCase(), extra: c['expiresAt'] != null ? _timeLeft(c['expiresAt']) : null),
        ]),
      ],
      const SizedBox(height: 12),
      if (wins.isEmpty) _empty("You haven't won from a chest yet."),
      for (final w in wins)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: pnCard(radius: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(js(w['chest']), style: body(13, weight: FontWeight.w800))), Text(_short(_at(w['at']), time: false), style: body(11, color: P.muted))]),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (jn(w['coins']) > 0) Text('🪙 ${pvN(jn(w['coins']))}', style: body(12.5, weight: FontWeight.w800, color: const Color(0xFFFFD36E))),
              if (jn(w['diamonds']) > 0) Text('💎 ${pvN(jn(w['diamonds']))}', style: body(12.5, weight: FontWeight.w800, color: const Color(0xFF7FD6FF))),
              for (final it in jl(w['items'])) _ItemChip(it),
            ]),
          ]),
        ),
    ]);
  }
}

class _SendChest extends StatefulWidget {
  final Js chest;
  final List<Js> members;
  final bool busy;
  final Future<void> Function(String mode, String? target, List<String>? targets) onSend;
  const _SendChest({required this.chest, required this.members, required this.busy, required this.onSend});

  @override
  State<_SendChest> createState() => _SendChestState();
}

class _SendChestState extends State<_SendChest> {
  String _mode = 'ALL';
  String _target = '';
  final _sel = <String>[];
  bool _sending = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.chest;
    Widget person(Js m, {bool on = false, VoidCallback? onTap, bool role = false}) => GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(color: on ? P.gold.withValues(alpha: .2) : null, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              PvAvatar(name: js(m['name']), url: mediaSrc(m['avatarUrl']), size: 24),
              const SizedBox(width: 8),
              Expanded(child: Text(js(m['name']), style: body(12.5))),
              if (role) Text(js(m['role']), style: body(10.5, color: P.muted)),
              if (on) const Text('✓', style: TextStyle(color: P.gold)),
            ]),
          ),
        );
    Widget list(List<Widget> kids) => Container(
          margin: const EdgeInsets.only(top: 12),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .28),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
          child: ListView(shrinkWrap: true, children: kids),
        );
    final label = _sending
        ? 'Opening…'
        : _mode == 'ALL'
            ? 'Open for everyone'
            : _mode == 'TARGET'
                ? 'Send to this member'
                : _mode == 'MULTIPLE'
                    ? 'Send to ${_sel.isEmpty ? 'these' : _sel.length} members'
                    : 'Take all';
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
      Text('${c['name']} · 🪙 ${pvN(jn(c['poolCoins']))}${jn(c['poolDiamonds']) > 0 ? ' · 💎 ${pvN(jn(c['poolDiamonds']))}' : ''}. Everything inside is chosen on the server by luck.', style: body(12.5, color: P.muted)),
      for (final (k, title, sub) in const [
        ('ALL', 'Distribute to All Members', 'Every member gets a lucky share. Some get more than others.'),
        ('TARGET', 'Send to a particular member', 'That one member receives the whole chest.'),
        ('MULTIPLE', 'Send to a few members', 'Pick any members (1, 4, 10, 20…); only they share the chest.'),
        ('TAKE_ALL', 'Take All', 'You keep the whole chest for yourself.'),
      ])
        GestureDetector(
          onTap: () => setState(() => _mode = k),
          child: Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: _mode == k ? P.gold.withValues(alpha: .15) : P.surface, border: Border.all(color: _mode == k ? P.gold : P.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_mode == k ? '◉' : '○'} $title', style: body(14, weight: FontWeight.w800)),
              Text(sub, style: body(12, color: P.muted)),
            ]),
          ),
        ),
      if (_mode == 'ALL') list([for (final m in widget.members) person(m, role: true)]),
      if (_mode == 'TARGET') list([for (final m in widget.members) person(m, on: _target == js(m['userId']), onTap: () => setState(() => _target = js(m['userId'])))]),
      if (_mode == 'MULTIPLE')
        list([
          for (final m in widget.members)
            person(m, on: _sel.contains(js(m['userId'])), onTap: () => setState(() => _sel.contains(js(m['userId'])) ? _sel.remove(js(m['userId'])) : _sel.add(js(m['userId'])))),
        ]),
      if (_mode == 'MULTIPLE' && _sel.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6, left: 4), child: Text('${_sel.length} chosen', style: body(11, color: P.muted))),
      const SizedBox(height: 16),
      PvGoldButton(
        label,
        onTap: _sending || widget.busy || (_mode == 'TARGET' && _target.isEmpty) || (_mode == 'MULTIPLE' && _sel.isEmpty)
            ? null
            : () async {
                setState(() => _sending = true);
                await widget.onSend(_mode, _mode == 'TARGET' ? _target : null, _mode == 'MULTIPLE' ? List.of(_sel) : null);
                if (mounted) setState(() => _sending = false);
              },
      ),
    ]);
  }
}

/// The opening show every member sees: names, the chest shakes and opens, then each reward from the smallest to the biggest.
class TreasureOpeningStage extends StatefulWidget {
  final Js data;
  const TreasureOpeningStage({super.key, required this.data});

  @override
  State<TreasureOpeningStage> createState() => _TreasureOpeningStageState();
}

class _TreasureOpeningStageState extends State<TreasureOpeningStage> with TickerProviderStateMixin {
  String _phase = 'names';
  int _shown = 0;
  final _timers = <Timer>[];
  late final List<Js> _order = [...jl(widget.data['payouts'])]..sort((a, b) => jn(a['score']).compareTo(jn(b['score'])));
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final AnimationController _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();

  void _later(void Function() f, int ms) => _timers.add(Timer(Duration(milliseconds: ms), () => mounted ? f() : null));

  @override
  void initState() {
    super.initState();
    final names = min(4200, 1400 + _order.length * 160);
    _later(() {
      setState(() => _phase = 'shake');
      _shake.forward(from: 0);
    }, names);
    _later(() {
      setState(() => _phase = 'open');
      _flash.forward(from: 0);
    }, names + 1700);
    _later(() {
      setState(() => _phase = 'reveal');
      _next();
    }, names + 3200);
  }

  void _next() {
    if (_phase != 'reveal') return;
    if (_shown >= _order.length) {
      _later(() => setState(() => _phase = 'done'), 700);
      return;
    }
    final cur = _order[_shown];
    final big = jl(cur['items']).any((i) => _big(js(i['rarity'])));
    _later(() {
      setState(() => _shown++);
      _next();
    }, big ? 2600 : 1700);
  }

  void _skip() {
    for (final t in _timers) {
      t.cancel();
    }
    setState(() {
      _shown = _order.length;
      _phase = 'done';
    });
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _shake.dispose();
    _flash.dispose();
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final tier = js(d['tier'], 'NORMAL');
    final accent = _accent(tier);
    final glow = _treasureGlow[tier] ?? accent;
    final small = _phase == 'reveal' || _phase == 'done';
    final opened = _phase == 'open' || small;
    final top = js(d['topUserId']);
    final current = _phase == 'reveal' && _order.isNotEmpty ? _order[min(_shown, _order.length - 1)] : null;
    final pad = MediaQuery.paddingOf(context);
    return Material(
      color: const Color(0xFF0B0610),
      child: Stack(children: [
        Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -.24), radius: .9, colors: [accent.withValues(alpha: .27), Colors.transparent])))),
        // rising sparks
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _float,
              builder: (_, _) => CustomPaint(painter: _Sparks(glow, _float.value, tier == 'SUPER' ? 44 : 26)),
            ),
          ),
        ),
        Positioned(
          right: 16,
          top: pad.top + 12,
          child: GestureDetector(
            onTap: _phase == 'done' ? () => Navigator.of(context).pop() : _skip,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white24)),
              child: Text(_phase == 'done' ? 'Close' : 'Skip', style: body(12, weight: FontWeight.w800)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, pad.top + 56, 16, 0),
          child: Column(children: [
            Text(js(d['name']).toUpperCase(), style: display(13, color: accent).copyWith(letterSpacing: 2.6)),
            const SizedBox(height: 4),
            Text(d['sentBy'] != null ? 'Opened by ${d['sentBy']}' : 'Family Treasure', style: body(12, color: P.cream.withValues(alpha: .7))),
            const SizedBox(height: 24),
            AnimatedContainer(
              duration: const Duration(milliseconds: 500),
              height: small ? 110 : 190,
              child: Stack(alignment: Alignment.center, children: [
                AnimatedScale(
                  scale: small ? .62 : 1,
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeOutBack,
                  child: AnimatedBuilder(
                    animation: _shake,
                    builder: (_, c) {
                      final s = _phase == 'shake' ? sin(_shake.value * pi * 14) * (1 - _shake.value * .3) : 0.0;
                      return Transform.translate(offset: Offset(s * 5, 0), child: Transform.rotate(angle: s * .08, child: c));
                    },
                    child: Container(
                      decoration: BoxDecoration(boxShadow: [BoxShadow(color: glow.withValues(alpha: .5), blurRadius: 40)], shape: BoxShape.circle),
                      child: ChestArt(tier: tier, size: 190, open: opened),
                    ),
                  ),
                ),
                if (_phase == 'open') FadeTransition(opacity: ReverseAnimation(_flash), child: Container(color: Colors.white)),
              ]),
            ),
            if (!small)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                  for (final (i, p) in jl(d['payouts']).indexed)
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: Duration(milliseconds: 300 + i * 150),
                      builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 12 * (1 - v)), child: c)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white24)),
                        child: Text(js(p['name']), style: body(12, weight: FontWeight.w800)),
                      ),
                    ),
                ]),
              ),
            if (current != null)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                transitionBuilder: (c, a) => ScaleTransition(scale: Tween(begin: .6, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: FadeTransition(opacity: a, child: c)),
                child: Padding(
                  key: ValueKey(js(current['userId'])),
                  padding: const EdgeInsets.only(top: 12),
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 340), child: _RewardCard(p: current, accent: accent, isTop: top == js(current['userId']) && _order.length > 1)),
                ),
              ),
            if (_phase == 'done')
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: ListView(padding: EdgeInsets.fromLTRB(0, 8, 0, pad.bottom + 32), children: [
                    Text(_order.length > 1 ? "Everyone's rewards" : 'Rewards', textAlign: TextAlign.center, style: display(15)),
                    const SizedBox(height: 8),
                    for (final p in _order.reversed) Padding(padding: const EdgeInsets.only(bottom: 10), child: _RewardCard(p: p, accent: accent, isTop: top == js(p['userId']) && _order.length > 1, compact: true)),
                  ]),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Sparks extends CustomPainter {
  final Color color;
  final double t;
  final int count;
  _Sparks(this.color, this.t, this.count);

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < count; i++) {
      final x = ((i * 37) % 100) / 100 * size.width;
      final dur = 2.4 + ((i * 13) % 20) / 10 + 1.5;
      final phase = ((t * 4 / dur) + ((i * 7) % 30) / 30) % 1;
      final y = size.height + 10 - phase * 520;
      final op = phase < .5 ? phase * 2 : (1 - phase) * 2;
      final r = (3 + (i % 4) * 2) / 2;
      canvas.drawCircle(Offset(x, y), r * 2, Paint()..color = color.withValues(alpha: op * .3)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
      canvas.drawCircle(Offset(x, y), r, Paint()..color = color.withValues(alpha: op));
    }
  }

  @override
  bool shouldRepaint(_Sparks old) => old.t != t;
}

class _RewardCard extends StatelessWidget {
  final Js p;
  final Color accent;
  final bool isTop, compact;
  const _RewardCard({required this.p, required this.accent, required this.isTop, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final items = jl(p['items']);
    return Stack(clipBehavior: Clip.none, children: [
      Container(
        width: double.infinity,
        padding: EdgeInsets.all(compact ? 12 : 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF22B1636), Color(0xF214091D)]),
          border: Border.all(color: isTop ? accent : Colors.white.withValues(alpha: .14), width: isTop ? 2 : 1),
          boxShadow: isTop ? [BoxShadow(color: accent.withValues(alpha: .4), blurRadius: 28)] : null,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            PvAvatar(name: js(p['name']), url: mediaSrc(p['avatarUrl']), size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(js(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w800)),
                Wrap(spacing: 12, children: [
                  if (jn(p['coins']) > 0) Text('🪙 ${pvN(jn(p['coins']))}', style: body(12.5, weight: FontWeight.w800, color: const Color(0xFFFFD36E))),
                  if (jn(p['diamonds']) > 0) Text('💎 ${pvN(jn(p['diamonds']))}', style: body(12.5, weight: FontWeight.w800, color: const Color(0xFF7FD6FF))),
                ]),
              ]),
            ),
          ]),
          if (items.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: [for (final it in items) _ItemChip(it)])),
        ]),
      ),
      if (isTop)
        Positioned(
          top: -10,
          left: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(99)),
            child: Text('👑 TOP PRIZE', style: body(10.5, weight: FontWeight.w900, color: _ink)),
          ),
        ),
    ]);
  }
}
