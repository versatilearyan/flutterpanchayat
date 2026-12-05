/// The Wallet sheet (components/sheets/GlobalSheets.tsx CoinsSheet). Like the website's store app, nothing is sold
/// inside the app: the sheet shows your coins and PK Coins and opens the Shop and Bag.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/market_api.dart';
import '../../main.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/kit.dart';
import 'bag_screen.dart';
import 'shop_screen.dart';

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

  @override
  void initState() {
    super.initState();
    getPkMe().then((p) => mounted ? setState(() => _pk = p) : null, onError: (_) {});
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
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4A3214), Color(0xFF2A1A0C), Color(0xFF1A1008)]),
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
