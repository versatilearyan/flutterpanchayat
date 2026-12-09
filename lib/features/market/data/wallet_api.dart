/// Coins (GET /api/v1/wallet/balance) and coin packs (GET /api/v1/wallet/coin-packs). Same as lib/api/wallet.ts.
library;

import 'package:panchayat/core/storage/token_store.dart';
import 'package:panchayat/core/network/api_client.dart';

/// The signed-in person's real coin balance. A 403 here never signs anyone out; a 401 still does.
Future<int> getMyCoinBalance() async {
  final raw = obj(await Api.instance.call('/api/v1/wallet/balance', auth: true, forbiddenIsAccess: true));
  final balance = numOf(raw?['balance'] ?? obj(raw?['data'])?['balance']);
  if (balance == null) throw ApiError("Couldn't read your coin balance.", 200, ApiErrorCode.http);
  return balance < 0 ? 0 : balance.floor();
}

class CoinPack {
  final String id;
  final String name;
  final num coins;
  final num priceInRupees;
  final num bonusCoins;
  final num bonusPercentage;
  final String? badge;
  final num sortOrder;
  final String? imageUrl;
  const CoinPack({
    required this.id,
    required this.name,
    required this.coins,
    required this.priceInRupees,
    this.bonusCoins = 0,
    this.bonusPercentage = 0,
    this.badge,
    this.sortOrder = 0,
    this.imageUrl,
  });

  static CoinPack? read(dynamic raw) {
    final d = obj(raw);
    final id = str(d?['id']);
    final coins = numOf(d?['coins']);
    final price = numOf(d?['priceInRupees']);
    if (d == null || id == null || coins == null || price == null) return null;
    // The backend only returns active packs; skip one that says otherwise
    if (d['active'] == false) return null;
    return CoinPack(
      id: id,
      name: str(d['name']) ?? '',
      coins: coins,
      priceInRupees: price,
      bonusCoins: numOf(d['bonusCoins']) ?? 0,
      bonusPercentage: numOf(d['bonusPercentage']) ?? 0,
      badge: str(d['badge']),
      sortOrder: numOf(d['sortOrder']) ?? 0,
      imageUrl: str(d['imageUrl']),
    );
  }
}

List<dynamic> _strictList(dynamic data) {
  if (data is List) return data;
  if (data is Map) {
    for (final k in ['data', 'content', 'items']) {
      if (data[k] is List) return data[k] as List;
    }
  }
  throw ApiError("The server sent a reply the app couldn't read.", 200, ApiErrorCode.http);
}

/// Keeps the backend's sortOrder; ties keep the order the server sent.
List<CoinPack> _bySortOrder(List<CoinPack> rows) {
  final indexed = [for (var i = 0; i < rows.length; i++) (rows[i], i)];
  indexed.sort((a, b) {
    final c = a.$1.sortOrder.compareTo(b.$1.sortOrder);
    return c != 0 ? c : a.$2 - b.$2;
  });
  return [for (final e in indexed) e.$1];
}

Future<List<CoinPack>> getWalletCoinPacks() async {
  final signedIn = TokenStore.instance.read() != null;
  final rows = _strictList(await Api.instance.call('/api/v1/wallet/coin-packs', auth: signedIn, forbiddenIsAccess: true));
  return _bySortOrder(rows.map(CoinPack.read).whereType<CoinPack>().toList());
}
