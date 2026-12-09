/// The Wallet sheet (components/sheets/GlobalSheets.tsx CoinsSheet). It shows your coins
/// and PK Coins, sells the coin packs that are on sale in Google Play, and opens the Shop and Bag.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart' show mediaSrc;
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/market/data/wallet_api.dart';
import 'package:panchayat/features/market/state/play_store.dart';
import 'package:panchayat/shared/widgets/net_image.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/market/ui/bag_screen.dart';
import 'package:panchayat/features/market/ui/shop_screen.dart';

Future<void> openWallet(BuildContext context) {
  SessionScope.read(context).refreshCoins();
  return openSheet<void>(context, title: 'Wallet', builder: (_) => const _Wallet());
}

class _Wallet extends StatefulWidget {
  const _Wallet();

  @override
  State<_Wallet> createState() => _WalletState();
}

class _WalletState extends State<_Wallet> {
  PkMe? _pk;

  /// The packs on sale in Google Play (null while loading).
  List<(CoinPack, PlayItem)>? _packs;
  String? _buying;

  @override
  void initState() {
    super.initState();
    getPkMe().then((p) => mounted ? setState(() => _pk = p) : null, onError: (_) {});
    _loadPacks();
  }

  Future<void> _loadPacks() async {
    var out = <(CoinPack, PlayItem)>[];
    try {
      final (packs, play) = await (getWalletCoinPacks(), PlayStore.instance.items('COIN_PACK')).wait;
      final byId = {for (final i in play) i.productId: i};
      out = [
        for (final p in packs)
          if (byId[p.id] case final i?) (p, i),
      ];
    } catch (_) {}
    if (mounted) setState(() => _packs = out);
  }

  Future<void> _buy(CoinPack pack, PlayItem item) async {
    if (_buying != null) return;
    setState(() => _buying = pack.id);
    final r = await PlayStore.instance.buy(item);
    if (!mounted) return;
    setState(() => _buying = null);
    final text = r.message ?? (r.ok ? '${inr(pack.coins + pack.bonusCoins)} coins aapke wallet mein aa gaye' : null);
    if (text != null) showToast(context, text);
    if (r.ok) SessionScope.read(context).refreshCoins();
  }

  Widget _pack(CoinPack p, PlayItem item) {
    final img = mediaSrc(p.imageUrl);
    return GestureDetector(
      onTap: () => _buy(p, item),
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.line)),
          child: Column(children: [
            SizedBox(height: 44, child: img == null ? const Center(child: CoinIcon(size: 38)) : netImage(img, height: 44, fit: BoxFit.contain, cacheWidth: 240, errorBuilder: (_, _, _) => const CoinIcon(size: 38))),
            const SizedBox(height: 6),
            FittedBox(fit: BoxFit.scaleDown, child: Text(inr(p.coins), style: display(18, weight: FontWeight.w900))),
            Text(p.bonusCoins > 0 ? '+${inr(p.bonusCoins)} bonus' : 'coins', style: body(11, weight: FontWeight.w700, color: p.bonusCoins > 0 ? P.gold : P.muted)),
            const SizedBox(height: 8),
            Container(
              height: 34,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: LinearGradient(colors: [P.goldLight, P.gold])),
              child: Text(_buying == p.id ? '…' : item.price, style: body(13.5, weight: FontWeight.w800, color: P.onGold)),
            ),
          ]),
        ),
        if ((p.badge ?? '').isNotEmpty)
          Positioned(
            top: -8,
            right: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
              child: Text(p.badge!, style: body(10, weight: FontWeight.w800, color: Colors.white)),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final coins = SessionScope.of(context).coins ?? 0;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4A3214), P.onGold, P.surface]),
            border: Border.all(color: P.gold.withValues(alpha: .4)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Coin balance', style: body(12, color: P.gold.withValues(alpha: .8))),
            const SizedBox(height: 4),
            Row(children: [
              const CoinIcon(size: 32),
              const SizedBox(width: 8),
              Text(inr(coins), style: display(34, weight: FontWeight.w900)),
            ]),
            const SizedBox(height: 4),
            Text('Send gifts, red packets and more in any room', style: body(11.5, color: P.cream.withValues(alpha: .6))),
            if (_pk != null && _pk!.balance > 0) ...[
              const SizedBox(height: 10),
              Row(children: [
                const PkCoinIcon(size: 18),
                const SizedBox(width: 6),
                Text('${inr(_pk!.balance)} PK Coins', style: body(13, weight: FontWeight.w800, color: P.cream.withValues(alpha: .85))),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        if (_packs == null)
          const SizedBox(height: 60, child: Center(child: Spinner()))
        else if (_packs!.isNotEmpty) ...[
          Text('Coins kharido', style: display(16, weight: FontWeight.w800)),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, k) {
            final w = (k.maxWidth - 10) / 2;
            return Wrap(spacing: 10, runSpacing: 14, children: [for (final (p, i) in _packs!) SizedBox(width: w, child: _pack(p, i))]);
          }),
          const SizedBox(height: 8),
          Text('Google Play se surakshit payment (UPI, card, Google Pay)', textAlign: TextAlign.center, style: body(11, color: P.muted)),
        ] else
          Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.line)),
          child: Text("Coins can't be bought in this app.", textAlign: TextAlign.center, style: body(12.5, color: P.muted)),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _Tile(icon: LucideIcons.store, label: 'Shop', onTap: () {
            Navigator.pop(context);
            pushPage(context, const ShopScreen());
          })),
          const SizedBox(width: 10),
          Expanded(child: _Tile(icon: LucideIcons.backpack, label: 'Bag', onTap: () {
            Navigator.pop(context);
            pushPage(context, const BagScreen());
          })),
        ]),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Tile({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 54,
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: P.line)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 18, color: P.gold), const SizedBox(width: 8), Text(label, style: body(14, weight: FontWeight.w800))]),
        ),
      );
}

/// The PK Coin (components/market/PkCoin.tsx): a red and blue split coin with "PK" on it.
class PkCoinIcon extends StatelessWidget {
  final double size;
  const PkCoinIcon({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFE2324F), Color(0xFFE2324F), Color(0xFF2F6BF0), Color(0xFF2F6BF0)], stops: [0, .5, .5, 1]),
          border: Border.all(color: const Color(0xFFFFD36E), width: size / 12),
        ),
        child: Text('PK', style: display(size * .38, weight: FontWeight.w900, color: Colors.white, height: 1)),
      );
}
