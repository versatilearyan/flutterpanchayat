/// The Shop (components/market/ShopScreen.tsx): categories and products from the backend, bought with coins or
/// PK Coins (POST /shop/products/{id}/buy). Bought items go to the Bag.
library;

import 'package:flutter/material.dart';
import 'package:panchayat/features/profile/ui/titles.dart' show openMyTitles;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/market/ui/bag_screen.dart';
import 'package:panchayat/features/market/ui/pk_coins_screen.dart';
import 'package:panchayat/features/market/ui/wallet_sheet.dart';

final _rarityTint = {'common': P.muted, 'rare': Color(0xFF7FDCFF), 'epic': Color(0xFFB48BFF), 'legendary': P.gold};
Color rarityTint(String? r) => _rarityTint[(r ?? '').toLowerCase()] ?? P.muted;

/// What a card shows: the item's own animation, else the gift's animation (Gift items), else its picture.
(String?, String?) cardArt(ShopProduct p) {
  if (p.animationUrl != null) return (p.animationUrl, null);
  if (p.giftId != null) {
    final g = giftById(p.giftId!);
    if (g?.animationUrl != null && g?.animationFormat != 'MP4') return (g!.animationUrl, g.animationFormat);
    if (p.assetUrl == null && g?.imageUrl != null) return (g!.imageUrl, 'IMAGE');
  }
  return (p.assetUrl, p.assetType);
}

class ShopScreen extends StatefulWidget {
  /// 'rings' or 'bubbles' opens that category first.
  final String? initialTab;
  const ShopScreen({super.key, this.initialTab});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  List<ShopCategory>? _cats;
  String? _catError;
  String? _tab;
  final _products = <String, Object>{}; // List<ShopProduct> | String (error) | null while loading
  PkMe? _pk;
  bool _buying = false;

  @override
  void initState() {
    super.initState();
    getGiftCatalog().then((_) => mounted ? setState(() {}) : null, onError: (_) {});
    _loadCats();
    _loadPk();
  }

  void _loadPk() => getPkMe().then((p) => mounted ? setState(() => _pk = p) : null, onError: (_) {});

  Future<void> _loadCats() async {
    setState(() {
      _cats = null;
      _catError = null;
    });
    try {
      final c = await getShopCategories();
      if (!mounted) return;
      final want = widget.initialTab == 'rings'
          ? RegExp('ring', caseSensitive: false)
          : widget.initialTab == 'bubbles'
              ? RegExp('bubble', caseSensitive: false)
              : null;
      final match = want == null ? null : c.where((x) => want.hasMatch(x.name)).firstOrNull;
      setState(() {
        _cats = c;
        _tab ??= match != null ? 'cat:${match.id}' : 'all';
      });
      _loadProducts(_tab!);
    } catch (e) {
      if (mounted) setState(() => _catError = errText(e));
    }
  }

  Future<void> _loadProducts(String key) async {
    setState(() => _products.remove(key));
    try {
      final l = await getShopProducts(key == 'all' ? null : key.substring(4));
      if (mounted) setState(() => _products[key] = l);
    } catch (e) {
      if (mounted) setState(() => _products[key] = errText(e));
    }
  }

  void _pick(String key) {
    setState(() => _tab = key);
    if (!_products.containsKey(key)) _loadProducts(key);
  }

  int _daysOf(ShopProduct p) => (p.pk ? ((p.validDays ?? 0) > 0 ? p.validDays! : (_pk?.itemDays ?? 7)) : (p.validDays ?? 0)).toInt();

  void _buy(ShopProduct p) {
    final coins = SessionScope.read(context).coins ?? 0;
    if (p.price == null) return showToast(context, "This item doesn't have a price yet.");
    if (p.pk) {
      if ((_pk?.balance ?? 0) < p.price!) return showToast(context, 'Not enough PK Coins. Send gifts during a live PK to earn them.');
    } else if (coins < p.price!) {
      showToast(context, 'Not enough coins to buy this.');
      return;
    }
    _confirm(p);
  }

  void _confirm(ShopProduct p) {
    final coins = SessionScope.read(context).coins ?? 0;
    final have = p.pk ? (_pk?.balance ?? 0) : coins;
    final days = _daysOf(p);
    openSheet<void>(
      context,
      title: 'Buy this item?',
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.line)),
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(color: Colors.black26, width: 64, height: 64, child: MediaArt(url: cardArt(p).$1, type: cardArt(p).$2, size: 64)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Row(children: [p.pk ? const PkCoinIcon(size: 15) : const CoinIcon(size: 15), const SizedBox(width: 4), Text(inr(p.price ?? 0), style: body(13, weight: FontWeight.w700, color: P.gold))]),
                    if (days > 0) Text('Valid for $days days', style: body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Text(
              p.pk
                  ? 'You have ${inr(have)} PK Coins. After buying: ${inr((have - (p.price ?? 0)).clamp(0, 1 << 62))}. It goes to your Bag, where you can wear it or take it off.'
                  : 'You have ${formatCoins(have)} coins. After buying: ${formatCoins((have - (p.price ?? 0)).clamp(0, 1 << 62))}.',
              style: body(12.5, color: P.muted),
            ),
            const SizedBox(height: 16),
            GoldButton(_buying ? 'Buying…' : 'Buy for ${inr(p.price ?? 0)}', expand: true, busy: _buying, onPressed: _buying
                ? null
                : () async {
                    set(() => _buying = true);
                    try {
                      final r = await buyShopProduct(p.id);
                      if (!mounted) return;
                      if (sheet.mounted) Navigator.pop(sheet);
                      if (r.pk) {
                        setState(() => _pk = _pk?.withBalance(r.pkCoins ?? ((_pk?.balance ?? 0) - (p.price ?? 0)).toInt()));
                        showToast(context, p.isRing ? '${p.name} is in your Bag. Use it to propose in CP.' : (p.giftId != null ? '${p.name} is in your Package. Send it from the gift panel.' : '${p.name} is yours for ${r.validDays ?? days} days. Wear it from your Bag.'));
                      } else {
                        SessionScope.read(context).refreshCoins();
                        showToast(context, '${p.name} is yours${r.owned > 1 ? ' (you have ${r.owned})' : ''}. Find it in your Bag.');
                      }
                    } catch (e) {
                      if (mounted) showToast(context, errText(e).isEmpty ? "The purchase didn't go through. Try again." : errText(e));
                    } finally {
                      _buying = false;
                      if (sheet.mounted) set(() {});
                    }
                  }),
          ]),
        ),
      ),
    );
  }

  void _details(ShopProduct preview) => openSheet<void>(context, title: preview.name, builder: (_) => _ProductSheet(preview: preview, onBuy: (p) {
        Navigator.pop(context);
        _buy(p);
      }));

  @override
  Widget build(BuildContext context) {
    final coins = SessionScope.of(context).coins ?? 0;
    final cats = _cats;
    final pkTab = cats?.any((c) => c.pk && 'cat:${c.id}' == _tab) ?? false;
    final cur = _tab == null ? null : _products[_tab!];
    return SubPage(
      title: 'Shop',
      right: GestureDetector(
        onTap: () => pushPage(context, const BagScreen()),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(LucideIcons.backpack, size: 16), const SizedBox(width: 5), Text('Bag', style: body(12.5, weight: FontWeight.w700))]),
        ),
      ),
      child: RefreshIndicator(
        color: P.gold,
        onRefresh: () async {
          _loadPk();
          await _loadCats();
        },
        child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          // Balance strip: PK Coins on a PK tab, coins otherwise
          GestureDetector(
            onTap: () => pkTab ? pushPage(context, const PkCoinsScreen()) : openWallet(context),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: pkTab ? null : P.surface,
                gradient: pkTab ? LinearGradient(colors: [P.surface2, P.surface, P.surface2]) : null,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: P.line),
              ),
              child: Row(children: [
                pkTab ? const PkCoinIcon(size: 20) : const CoinIcon(size: 20),
                const SizedBox(width: 8),
                Text(pkTab ? inr(_pk?.balance ?? 0) : formatCoins(coins), style: display(17, weight: FontWeight.w700)),
                if (!pkTab && (_pk?.balance ?? 0) > 0) ...[
                  const SizedBox(width: 10),
                  const PkCoinIcon(size: 15),
                  const SizedBox(width: 4),
                  Text(inr(_pk!.balance), style: body(13, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8))),
                ],
                const Spacer(),
                Text(pkTab ? 'PK Coins · earn by gifting in a live PK' : 'Wallet', style: body(11.5, weight: FontWeight.w600, color: P.gold)),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          if (cats == null && _catError == null)
            const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Skeleton(height: 44, radius: 99))
          else if (cats != null)
            PillTabs(
              tabs: [('all', 'All'), for (final c in cats) ('cat:${c.id}', c.name), ('titles', 'Titles')],
              value: _tab,
              // "Titles" isn't a real tab: it opens the titles you can buy with coins
              onPick: (k) => k == 'titles' ? openMyTitles(context) : _pick(k),
            ),
          if (_catError != null)
            ErrorBox(title: "Couldn't load the shop", message: _catError!, onRetry: _loadCats)
          else if (cats != null && cats.isEmpty)
            const EmptyBox('The shop has nothing on its shelves yet. Check back soon.')
          else if (cur == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: GridView.count(
                padding: EdgeInsets.zero,
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: .68,
                children: List.generate(4, (_) => const Skeleton(radius: 24)),
              ),
            )
          else if (cur is String)
            ErrorBox(title: "Couldn't load the shop", message: cur, onRetry: () => _loadProducts(_tab!))
          else if ((cur as List<ShopProduct>).isEmpty)
            const EmptyBox('Nothing in this category yet.')
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: GridView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: .64),
                itemCount: cur.length,
                itemBuilder: (_, i) => _Card(p: cur[i], days: _daysOf(cur[i]), onOpen: () => _details(cur[i]), onBuy: () => _buy(cur[i])),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final ShopProduct p;
  final int days;
  final VoidCallback onOpen, onBuy;
  const _Card({required this.p, required this.days, required this.onOpen, required this.onBuy});

  @override
  Widget build(BuildContext context) {
    final top = [if (p.rarity != null) p.rarity!.toUpperCase(), if (days > 0) '$days DAYS', if (p.pk && p.typeLabel != null) p.typeLabel!.toUpperCase()].join(' · ');
    final art = cardArt(p);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: P.line)),
      child: Column(children: [
        Expanded(
          child: GestureDetector(
            onTap: onOpen,
            behavior: HitTestBehavior.opaque,
            child: Column(children: [
              SizedBox(height: 15, child: Text(top, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10, weight: FontWeight.w800, color: p.rarity != null ? rarityTint(p.rarity) : const Color(0xFFF5C451), letterSpacing: 1.2))),
              Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: MediaArt(url: art.$1, type: art.$2))),
              Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(15, weight: FontWeight.w700)),
              if (p.description != null) Text(p.description!, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: body(11, color: P.muted)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        _PriceButton(p: p, onBuy: onBuy),
      ]),
    );
  }
}

class _PriceButton extends StatelessWidget {
  final ShopProduct p;
  final VoidCallback onBuy;
  final bool big;
  const _PriceButton({required this.p, required this.onBuy, this.big = false});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onBuy,
        child: Container(
          height: big ? 44 : 36,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: p.pk ? null : P.gold,
            gradient: p.pk ? const LinearGradient(colors: [Color(0xFFE2324F), Color(0xFF2F6BF0)]) : null,
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (p.price != null) ...[p.pk ? const PkCoinIcon(size: 15) : const CoinIcon(size: 15), const SizedBox(width: 4)],
            Text(p.price == null ? 'Price not set' : inr(p.price!), style: body(big ? 14 : 13, weight: FontWeight.w700, color: p.pk ? Colors.white : P.ink)),
          ]),
        ),
      );
}

class _ProductSheet extends StatefulWidget {
  final ShopProduct preview;
  final void Function(ShopProduct) onBuy;
  const _ProductSheet({required this.preview, required this.onBuy});

  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  ShopProduct? _fresh;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    getShopProduct(widget.preview.id).then((p) {
      if (mounted) setState(() => p == null ? _gone = true : _fresh = p);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return Padding(padding: const EdgeInsets.all(28), child: Text("This product isn't available any more.", style: body(13, color: P.muted)));
    final p = _fresh ?? widget.preview;
    final art = cardArt(p);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(children: [
        SizedBox(width: 200, height: 200, child: MediaArt(url: art.$1, type: art.$2)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          if (p.rarity != null) _chip(p.rarity!.toUpperCase(), rarityTint(p.rarity)),
          if (p.categoryName != null) _chip(p.categoryName!, P.cream.withValues(alpha: .7)),
        ]),
        if (p.description != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(p.description!, textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .8), height: 1.5))),
        const SizedBox(height: 16),
        _PriceButton(p: p, big: true, onBuy: () => widget.onBuy(p)),
      ]),
    );
  }

  Widget _chip(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: body(11, weight: FontWeight.w700, color: c, letterSpacing: 1)),
      );
}
