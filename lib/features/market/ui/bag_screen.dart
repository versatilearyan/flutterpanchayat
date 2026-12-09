/// The Bag (components/market/BagScreen.tsx + BagVip.tsx): everything you own, grouped like a wardrobe. Effects you
/// won and VIP cosmetics can be worn or taken off, shop rings go to your CP, reward gifts wait for the gift panel.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/cp/data/cp_api.dart' show cpRings;
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/parivar/data/parivar_api.dart' show treasureMine;
import 'package:panchayat/features/voice_rooms/data/room_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/people_picker.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/market/ui/frame_customize.dart';
import 'package:panchayat/features/market/ui/shop_screen.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

const _groups = [
  ('vip', 'VIP cosmetics', 'VIP'),
  ('frame', 'Frames', 'Frames'),
  ('bubble', 'Chat bubbles', 'Bubbles'),
  ('entry', 'Entry effects', 'Entry'),
  ('profile', 'Profile effects', 'Profile'),
  ('badge', 'Badges', 'Badges'),
  ('title', 'Titles', 'Titles'),
  ('ring', 'Rings', 'Rings'),
  ('gift', 'Gifts', 'Gifts'),
  ('packet', 'Red packets', 'Packets'),
  ('other', 'Other items', 'Other'),
];

String _groupOf(List<String?> hints) {
  final t = hints.whereType<String>().join(' ').toLowerCase();
  if (RegExp(r'\brings?\b').hasMatch(t)) return 'ring';
  if (t.contains('bubble')) return 'bubble';
  if (RegExp(r'entr(y|ance)').hasMatch(t)) return 'entry';
  if (RegExp(r'\bprofile').hasMatch(t)) return 'profile';
  if (t.contains('frame')) return 'frame';
  if (RegExp('badge|medal').hasMatch(t)) return 'badge';
  if (t.contains('title')) return 'title';
  return 'other';
}

const _slotNote = {
  'FRAME': 'Shows around your picture on your profile and on your seat in rooms.',
  'BUBBLE': 'Your chat messages in rooms use this bubble.',
  'ENTRY': 'Plays with your name when you enter a room. Everyone in the room sees it.',
  'PROFILE': 'Plays across the top of your profile for everyone who visits.',
  'BADGE': 'Shows next to your name on your profile and in rooms.',
};

String _left(DateTime? at) {
  if (at == null) return 'Permanent';
  final d = at.difference(DateTime.now());
  if (d.isNegative) return 'Expired';
  if (d.inDays >= 1) return '${d.inDays}d';
  if (d.inHours >= 1) return '${d.inHours}h';
  return '${d.inMinutes.clamp(1, 59)}m';
}

class _Entry {
  final String key, group, name, kind;
  final Widget art;
  final String? badge, source, note;
  final int? count;
  final bool inUse;
  final List<Color> tint;
  final (String, Future<void> Function(), bool)? action; // label, run, quiet

  /// A second, outlined button under the action (the Royal frame's "Customize name & font").
  final (String, VoidCallback)? extra;
  const _Entry({required this.key, required this.group, required this.name, required this.kind, required this.art, this.badge, this.source, this.note, this.count, this.inUse = false, required this.tint, this.action, this.extra});
}

final _decorTint = [Color(0xFF3A2D6B), P.surface2];
final _itemTint = [Color(0xFF12475A), P.surface2];
final _giftTint = [Color(0xFF5A3A12), P.surface2];
final _rewardTint = [Color(0xFF4A2A6B), P.surface2];

class BagScreen extends StatefulWidget {
  const BagScreen({super.key});

  @override
  State<BagScreen> createState() => _BagScreenState();
}

class _BagScreenState extends State<BagScreen> {
  List<BagReward> _rewards = const [];
  List<RewardGoal> _goals = const [];
  List<Cosmetic> _vip = const [];
  Set<String> _worn = const {};
  List<OwnedItem> _bought = const [];
  Map<String, int> _packets = const {};
  List<RedPacketProduct> _packetInfo = const [];
  Map<String, int> _cpRings = const {};
  Map<String, String> _ringNames = const {};

  /// Badges, titles, animations and pictures won from Family Treasure chests (with how long they last).
  List<Map<String, dynamic>> _chestWon = const [];
  CpCouple? _cp;
  int _loading = 0;
  final _errors = <String>[];
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _part(Future<void> Function() f) async {
    setState(() => _loading++);
    try {
      await f();
    } catch (e) {
      if (mounted) _errors.add(errText(e));
    } finally {
      if (mounted) setState(() => _loading--);
    }
  }

  void _load() {
    _errors.clear();
    getGiftCatalog().then((_) => mounted ? setState(() {}) : null, onError: (_) {});
    _part(() async {
      final r = await getMyRewards();
      if (mounted) setState(() => (_rewards = r.$1, _goals = r.$2));
    });
    _part(() async {
      final inv = await getCosmeticInventory();
      final on = await getEquippedCosmetics();
      if (mounted) setState(() => (_vip = inv, _worn = {for (final c in on) c.id}));
    });
    _part(() async {
      final l = await getMyShopItems();
      if (mounted) setState(() => _bought = l);
    });
    _part(() async {
      final inv = await getMyRedPacketInventory();
      final info = await getWalletRedPackets().catchError((_) => <RedPacketProduct>[]);
      if (mounted) setState(() => (_packets = inv, _packetInfo = info));
    });
    getMyCp().then((c) => mounted ? setState(() => _cp = c) : null, onError: (_) {});
    getCpRingBag().then((b) => mounted ? setState(() => _cpRings = b) : null, onError: (_) {});
    cpRings().then((l) => mounted ? setState(() => _ringNames = {for (final r in l) r.id: r.name}) : null, onError: (_) {});
    treasureMine('0').then((m) {
      if (!mounted) return;
      setState(() => _chestWon = [for (final c in listOf(m['collection'])) if (obj(c) case final o? when o['source'] == 'TREASURE') o]);
    }, onError: (_) {});
  }

  Future<void> _wearReward(BagReward r, bool on) async {
    try {
      await wearReward(r.id, on);
      if (!mounted) return;
      showToast(context, on ? '${r.itemName} is on. Everyone sees it in rooms and on your profile.' : '${r.itemName} taken off');
      SessionScope.read(context).refresh();
      final l = await getMyRewards();
      if (mounted) setState(() => _rewards = l.$1);
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    }
  }

  Future<void> _wearVip(Cosmetic c, bool on) async {
    try {
      await wearCosmetic(c.id, on);
      final now = await getEquippedCosmetics();
      if (!mounted) return;
      // Your profile (and its frame) follows what you wear
      SessionScope.read(context).refresh();
      setState(() => _worn = {for (final x in now) x.id});
      showToast(context, on ? 'VIP ${c.type.toLowerCase()} is on.' : 'Taken off');
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    }
  }

  Future<void> _ring(String ringId, String name) async {
    if (_cp != null) {
      try {
        await addCpRing(ringId);
        if (!mounted) return;
        showToast(context, '$name added to your CP 💞');
        _load();
      } catch (e) {
        if (mounted) showToast(context, errText(e));
      }
      return;
    }
    final who = await pickPerson(context, title: 'Propose with $name', action: 'Propose');
    if (who == null || !mounted) return;
    try {
      await proposeCp(who.id, ringId, '');
      if (mounted) showToast(context, 'Proposal sent to ${who.name} 💍');
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    }
  }

  Widget _netArt(String? url, String? format, {double size = 70}) => ClipRRect(borderRadius: BorderRadius.circular(10), child: MediaArt(url: url, type: format, size: size));

  List<_Entry> _entries() {
    final out = <_Entry>[];
    // Effects you won (spend rewards)
    for (final r in _rewards.where((r) => r.itemType != 'GIFT')) {
      out.add(_Entry(
        key: 'reward-${r.id}',
        group: _groupOf([r.slot, r.itemType]),
        name: r.itemName,
        kind: r.slot != null ? (const {'FRAME': 'Frame', 'BUBBLE': 'Chat bubble', 'ENTRY': 'Entry effect', 'PROFILE': 'Profile effect', 'BADGE': 'Badge'}[r.slot] ?? 'Reward') : 'Reward',
        art: r.mediaFormat == 'MP3' ? Icon(LucideIcons.music, size: 32, color: P.gold) : _netArt(r.mediaUrl, r.mediaFormat, size: 78),
        badge: _left(r.expiresAt),
        count: r.quantity > 1 ? r.quantity : null,
        inUse: r.equipped,
        source: '${r.ruleName} (spend reward)',
        tint: _rewardTint,
        note: r.slot != null ? _slotNote[r.slot] : 'Kept in your Bag.',
        action: r.slot == null ? null : (r.equipped ? ('Take off', () => _wearReward(r, false), true) : ('Wear', () => _wearReward(r, true), false)),
        // Your own name frame (the Royal frame): change its name and font
        extra: r.customizable && r.frameFit != null
            ? (
                'Customize name & font',
                () => openFrameCustomize(context, r).then((saved) async {
                  if (saved != true) return;
                  final l = await getMyRewards();
                  if (mounted) setState(() => _rewards = l.$1);
                }),
              )
            : null,
      ));
    }
    // Reward gifts, one card per gift
    final gifts = <String, (int, DateTime?, String)>{};
    for (final r in _rewards.where((r) => r.itemType == 'GIFT' && r.giftId != null && (r.remaining ?? 0) > 0)) {
      final g = gifts[r.giftId!];
      final exp = g == null ? r.expiresAt : (r.expiresAt != null && (g.$2 == null || r.expiresAt!.isBefore(g.$2!)) ? r.expiresAt : g.$2);
      gifts[r.giftId!] = ((g?.$1 ?? 0) + (r.remaining ?? 0), exp, r.ruleName);
    }
    gifts.forEach((id, g) {
      final gift = giftById(id);
      out.add(_Entry(
        key: 'gift-$id',
        group: 'gift',
        name: gift?.name ?? 'Gift',
        kind: 'Reward gift',
        art: gift?.imageUrl != null ? netImage(cacheWidth: 360, gift!.imageUrl!, width: 52, height: 52) : Icon(LucideIcons.gift, size: 36, color: P.gold),
        badge: _left(g.$2),
        count: g.$1,
        source: g.$3 == 'Parivar Gacha' ? 'Family chest / Gacha' : '${g.$3} (spend reward)',
        tint: _giftTint,
        note: 'Free to send: in a room, open Gifts and pick the Package tab.',
      ));
    });
    // VIP cosmetics
    for (final c in _vip) {
      final on = _worn.contains(c.id);
      final name = const {'FRAME': 'Frame', 'BUBBLE': 'Bubble', 'ENTRY': 'Entry', 'BADGE': 'Badge'}[c.type]!;
      out.add(_Entry(
        key: 'vip-${c.id}',
        group: 'vip',
        name: 'VIP${c.level != null ? ' ${c.level}' : ''} $name',
        kind: const {'FRAME': 'Animated frame', 'BUBBLE': 'Chat bubble', 'ENTRY': 'Entry effect', 'BADGE': 'VIP badge'}[c.type]!,
        // A frame is shown round your own photo, as you'd wear it (like the web's Bag)
        art: c.type == 'FRAME' && c.url != null && VipFx.isSvga(c.url!)
            ? Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: VipFrame(frame: FxPiece(c.url!, layoutFor(c.level)), size: 42, child: Avatar(url: SessionScope.read(context).profile?.avatarUrl, size: 42)))
            : _netArt(c.url, c.format),
        inUse: on,
        source: 'VIP${c.level != null ? ' ${c.level}' : ''} reward',
        tint: _decorTint,
        note: 'Shows while your VIP is active.',
        action: on ? ('Take off', () => _wearVip(c, false), true) : ('Wear', () => _wearVip(c, true), false),
      ));
    }
    // Bought in the Shop
    for (final b in _bought) {
      out.add(_Entry(
        key: 'shop-${b.id}',
        group: b.isRing ? 'ring' : _groupOf([b.categoryName, b.name]),
        name: b.name,
        kind: b.isRing ? 'CP ring' : (b.categoryName ?? 'Shop item'),
        art: _netArt(b.assetUrl, b.assetType),
        badge: 'Permanent',
        count: b.quantity > 1 ? b.quantity : null,
        source: 'Bought in the Shop',
        tint: _itemTint,
        note: b.isRing ? (_cp != null ? "Add it to your CP's ring box. It only adds Charm when partners send each other gifts." : 'Propose to someone with this ring.') : b.description,
        action: b.isRing ? (_cp != null ? '💍 Add to CP' : '💍 Propose', () => _ring('shop-${b.id}', b.name), false) : null,
      ));
    }
    // Rings won from Family chests
    _cpRings.forEach((id, n) {
      if (!id.startsWith('lib-') || n <= 0) return;
      final name = _ringNames[id] ?? 'Ring';
      out.add(_Entry(
        key: 'chest-ring-$id',
        group: 'ring',
        name: name,
        kind: 'CP ring',
        art: const Text('💍', style: TextStyle(fontSize: 40)),
        badge: 'Permanent',
        count: n > 1 ? n : null,
        source: 'Family chest',
        tint: _itemTint,
        note: _cp != null ? "Add it to your CP's ring box. It only adds Charm when partners send each other gifts." : 'Propose to someone with this ring.',
        action: (_cp != null ? '💍 Add to CP' : '💍 Propose', () => _ring(id, name), false),
      ));
    });
    // Won from Family chests: the same badge or title twice is one card (count up, the later expiry)
    final same = <String, (Map<String, dynamic>, int, String?)>{};
    for (final c in _chestWon) {
      final k = '${c['kind']}|${c['label']}|${c['imageUrl'] ?? ''}';
      final exp = str(c['expiresAt']);
      final was = same[k];
      DateTime? at(String? x) => x == null || x.isEmpty ? null : DateTime.tryParse(x);
      final later = was == null ? (exp?.isEmpty ?? true ? null : exp) : (was.$3 == null || exp == null || exp.isEmpty ? null : (at(exp)!.isAfter(at(was.$3)!) ? exp : was.$3));
      same[k] = (was?.$1 ?? c, (was?.$2 ?? 0) + 1, later);
    }
    for (final (c, count, exp) in same.values) {
      final kind = str(c['kind']) ?? 'ITEM';
      final label = str(c['label']) ?? 'Reward';
      final img = mediaSrc(c['imageUrl']);
      out.add(_Entry(
        key: 'chest-won-$kind-$label-${img ?? ''}',
        group: kind == 'TITLE' ? 'title' : kind == 'BADGE' ? 'badge' : _groupOf([kind, label]),
        name: label,
        kind: kind == 'TITLE' ? 'Title' : kind == 'BADGE' ? 'Badge' : kind == 'ITEM' ? 'Chest reward' : '${kind[0]}${kind.substring(1).toLowerCase()}',
        art: img != null ? _netArt(img, img.split('?').first.split('.').last.toUpperCase(), size: 78) : Text(kind == 'TITLE' ? '🏷️' : '🎖️', style: const TextStyle(fontSize: 34)),
        badge: _left(exp == null ? null : DateTime.tryParse(exp)),
        count: count > 1 ? count : null,
        source: 'Family chest',
        tint: _giftTint,
        note: 'Won from a Family Treasure chest. It stays in your Bag until its time runs out.',
      ));
    }
    // Red packets
    _packets.forEach((id, n) {
      if (n <= 0) return;
      final p = _packetInfo.where((x) => x.id == id).firstOrNull;
      out.add(_Entry(
        key: 'packet-$id',
        group: 'packet',
        name: p?.name ?? 'Red packet',
        kind: 'Red packet',
        art: p?.imageUrl != null ? _netArt(p!.imageUrl, null, size: 56) : const Text('🧧', style: TextStyle(fontSize: 40)),
        badge: 'Permanent',
        count: n,
        tint: [Color(0xFF6B1A1A), P.surface],
        note: p != null ? '${inr(p.coinValue)} coins for the room to loot. In any room, tap the red packet button to send it.' : 'In any room, tap the red packet button to send it.',
      ));
    });
    return out;
  }

  void _open(_Entry e) => openSheet<void>(
        context,
        title: e.name,
        builder: (sheet) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: 150,
              width: double.infinity,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: e.tint)),
              child: Center(child: Transform.scale(scale: 1.5, child: e.art)),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(e.kind, style: body(13, weight: FontWeight.w600, color: P.muted)),
              if (e.badge != null || e.count != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: P.cream.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (e.badge != null) ...[const Icon(LucideIcons.clock, size: 12), const SizedBox(width: 3), Text(e.badge!, style: body(11.5, weight: FontWeight.w700))],
                    if (e.count != null) Text('${e.badge != null ? ' · ' : ''}×${e.count}', style: body(11.5, weight: FontWeight.w700)),
                  ]),
                ),
              if (e.inUse) const _InUse(),
            ]),
            if (e.source != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('From: ${e.source}', style: body(12, color: P.muted))),
            if (e.note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(e.note!, style: body(12.5, color: P.cream.withValues(alpha: .75)))),
            if (e.action != null) ...[
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () {
                  Navigator.pop(sheet);
                  e.action!.$2();
                },
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: e.action!.$3 ? P.cream.withValues(alpha: .1) : P.gold, borderRadius: BorderRadius.circular(99)),
                  child: Text(e.action!.$1, style: body(14, weight: FontWeight.w700, color: e.action!.$3 ? P.cream : P.ink)),
                ),
              ),
            ],
            if (e.extra != null) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () {
                  Navigator.pop(sheet);
                  e.extra!.$2();
                },
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: P.cream.withValues(alpha: .1), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .4))),
                  child: Text(e.extra!.$1, style: body(14, weight: FontWeight.w700, color: P.gold)),
                ),
              ),
            ],
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final all = _entries();
    final groups = [
      for (final g in _groups)
        if (all.where((e) => e.group == g.$1).toList() case final l when l.isNotEmpty) (g, l..sort((a, b) => (b.inUse ? 1 : 0) - (a.inUse ? 1 : 0))),
    ];
    final shown = _filter == 'all' ? groups : groups.where((g) => g.$1.$1 == _filter).toList();
    return SubPage(
      title: 'Bag',
      right: GestureDetector(
        onTap: () => pushPage(context, const ShopScreen()),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(LucideIcons.shoppingBag, size: 16), const SizedBox(width: 5), Text('Shop', style: body(12.5, weight: FontWeight.w700))]),
        ),
      ),
      child: RefreshIndicator(
        color: P.gold,
        onRefresh: () async => _load(),
        child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          if (_goals.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Spend rewards', style: display(19)),
                for (final g in _goals)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.line)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(g.name, style: body(12.5, weight: FontWeight.w700))),
                        Text(g.kind == 'RANDOM' ? 'Random prize' : 'Guaranteed', style: body(12, color: P.muted)),
                      ]),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(value: (g.spent / (g.threshold == 0 ? 1 : g.threshold)).clamp(0, 1), minHeight: 6, backgroundColor: P.cream.withValues(alpha: .1), color: P.gold),
                      ),
                      const SizedBox(height: 4),
                      Text('Spend ${inr(g.remaining)} more coins on gifts to win', style: body(11, color: P.muted)),
                    ]),
                  ),
              ]),
            ),
          for (final e in _errors.toSet())
            Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.coral.withValues(alpha: .3))),
              child: Row(children: [
                Expanded(child: Text(e, style: body(12.5, color: P.cream.withValues(alpha: .8)))),
                TextButton(onPressed: _load, child: Text('Retry', style: body(12, weight: FontWeight.w700, color: P.gold))),
              ]),
            ),
          if (groups.length > 1)
            SizedBox(
              height: 52,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), children: [
                for (final g in [(('all', 'All', 'All'), all), ...groups])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => setState(() => _filter = g.$1.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: _filter == g.$1.$1 ? P.gold : P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: _filter == g.$1.$1 ? P.gold : P.line)),
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: g.$1.$3, style: body(12.5, weight: FontWeight.w700, color: _filter == g.$1.$1 ? P.ink : P.cream)),
                          TextSpan(text: '  ${g.$2.length}', style: body(12.5, weight: FontWeight.w700, color: _filter == g.$1.$1 ? P.ink.withValues(alpha: .6) : P.muted)),
                        ])),
                      ),
                    ),
                  ),
              ]),
            ),
          if (_loading > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(children: [
                SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)),
                const SizedBox(width: 6),
                Text('Loading your Bag…', style: body(12, color: P.muted)),
              ]),
            ),
          for (final g in shown)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [TextSpan(text: g.$1.$2, style: display(19)), TextSpan(text: '  ${g.$2.length}', style: body(12.5, weight: FontWeight.w700, color: P.muted))])),
                const SizedBox(height: 12),
                GridView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 10, mainAxisSpacing: 16, childAspectRatio: .66),
                  itemCount: g.$2.length,
                  itemBuilder: (_, i) => _Tile(e: g.$2[i], onTap: () => _open(g.$2[i])),
                ),
              ]),
            ),
          if (groups.isEmpty && _loading == 0)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.line)),
              child: Column(children: [
                Text('Your Bag is empty. Frames, bubbles, rings, gifts and red packets you buy or win land here.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () => pushPage(context, const ShopScreen()),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
                    child: Text('Go to Shop', style: body(13, weight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _InUse extends StatelessWidget {
  const _InUse();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: P.live)),
        child: Text('In Use', style: body(10, weight: FontWeight.w700, color: P.live)),
      );
}

class _Tile extends StatelessWidget {
  final _Entry e;
  final VoidCallback onTap;
  const _Tile({required this.e, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: e.tint),
                border: Border.all(color: P.fg(.1)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(children: [
                Center(child: e.art),
                if (e.badge != null || e.count != null)
                  Positioned(
                    left: 6,
                    right: 6,
                    bottom: 6,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(99)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (e.badge != null) ...[const Icon(LucideIcons.clock, size: 11), const SizedBox(width: 3), Flexible(child: Text(e.badge!, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10, weight: FontWeight.w700)))],
                          if (e.count != null) Text(' ×${e.count}', style: body(10, weight: FontWeight.w700, color: const Color(0xFF7FE8DC))),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w700, height: 1.2))),
            if (e.inUse) const _InUse(),
          ]),
          Text(e.kind, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w600, color: P.muted)),
        ]),
      );
}

/// A coin amount with the coin (used by a few market pages).
class CoinAmount extends StatelessWidget {
  final int n;
  final double size;
  const CoinAmount(this.n, {super.key, this.size = 14});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [CoinIcon(size: size), const SizedBox(width: 4), Text(inr(n), style: body(size, weight: FontWeight.w800, color: P.gold))]);
}
