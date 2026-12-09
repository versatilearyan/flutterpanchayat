/// Shop, Bag, rankings, PK Coins, spend rewards, VIP cosmetics, red packets and CP (the web's lib/api/shop.ts,
/// rankings.ts, pk-coins.ts, rewards.ts, vip-equipment.ts, wallet.ts and cp.ts). Same endpoints, read defensively.
library;

import 'dart:math';

import 'package:panchayat/core/network/api_client.dart';

final _api = Api.instance;
const _a = true;

String _rid() {
  final r = Random.secure();
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join()}';
}

int _n(dynamic v) => (numOf(v) ?? 0).toInt();

/* ---------------- shop ---------------- */

class ShopCategory {
  final String id, name;
  final num? displayOrder;
  final bool pk;
  const ShopCategory(this.id, this.name, this.displayOrder, this.pk);
}

class ShopProduct {
  final String id, name;
  final String? categoryId, categoryName, description, rarity, assetUrl, assetType, animationUrl, giftId, wearSlot;
  final num? price, displayOrder, validDays;
  final bool pk;
  const ShopProduct({
    required this.id,
    required this.name,
    this.categoryId,
    this.categoryName,
    this.description,
    this.rarity,
    this.assetUrl,
    this.assetType,
    this.animationUrl,
    this.giftId,
    this.wearSlot,
    this.price,
    this.displayOrder,
    this.validDays,
    this.pk = false,
  });

  static ShopProduct? read(dynamic raw) {
    final r = obj(raw);
    final id = str(r?['id']);
    if (r == null || id == null || r['active'] == false) return null;
    return ShopProduct(
      id: id,
      name: str(r['name']) ?? 'Untitled',
      categoryId: str(r['categoryId']),
      categoryName: str(r['categoryName']),
      description: str(r['description']),
      rarity: str(r['rarity']),
      assetUrl: mediaSrc(r['assetUrl']) ?? str(r['assetUrl']),
      assetType: str(r['assetType'])?.toUpperCase(),
      animationUrl: mediaSrc(r['animationUrl']) ?? str(r['animationUrl']),
      giftId: str(r['giftId']),
      wearSlot: str(r['wearSlot'])?.toUpperCase(),
      price: numOf(r['price']),
      displayOrder: numOf(r['displayOrder']),
      validDays: numOf(r['validDays']),
      pk: r['currency'] == 'PK_COINS',
    );
  }

  /// A PK item left on automatic type whose name says "ring" is a CP ring too (same rule as the server).
  bool get isRing => wearSlot == 'RING' || (wearSlot == null && giftId == null && RegExp('ring', caseSensitive: false).hasMatch(name));

  String? get typeLabel => giftId != null
      ? 'Gift'
      : isRing
          ? 'Ring'
          : const {'FRAME': 'Frame', 'BUBBLE': 'Chat bubble', 'ENTRY': 'Entry', 'PROFILE': 'Profile effect', 'BADGE': 'Badge', 'RING': 'Ring'}[wearSlot];
}

List<T> _byOrder<T>(List<T> l, num? Function(T) order) {
  final ix = [for (var i = 0; i < l.length; i++) (l[i], i)];
  ix.sort((a, b) {
    final c = (order(a.$1) ?? double.infinity).compareTo(order(b.$1) ?? double.infinity);
    return c != 0 ? c : a.$2 - b.$2;
  });
  return [for (final e in ix) e.$1];
}

Future<List<ShopCategory>> getShopCategories() async {
  final l = listOf(await _api.call('/api/v1/shop/categories', auth: _a)).map((raw) {
    final r = obj(raw);
    final id = str(r?['id']);
    if (r == null || id == null || r['active'] == false) return null;
    return ShopCategory(id, str(r['name']) ?? 'Untitled', numOf(r['displayOrder']), r['currency'] == 'PK_COINS');
  }).whereType<ShopCategory>().toList();
  return _byOrder(l, (c) => c.displayOrder);
}

Future<List<ShopProduct>> getShopProducts([String? categoryId]) async {
  final q = categoryId != null ? '?categoryId=${Uri.encodeQueryComponent(categoryId)}' : '';
  final l = listOf(await _api.call('/api/v1/shop/products$q', auth: _a)).map(ShopProduct.read).whereType<ShopProduct>().toList();
  return _byOrder(l, (p) => p.displayOrder);
}

Future<ShopProduct?> getShopProduct(String id) async {
  var d = obj(await _api.call('/api/v1/shop/products/${Uri.encodeComponent(id)}', auth: _a));
  if (d != null && d['id'] == null && d['data'] is Map) d = obj(d['data']);
  return ShopProduct.read(d);
}

class BuyResult {
  final int owned, balance;
  final int? pkCoins, validDays;
  final bool pk;
  const BuyResult(this.owned, this.balance, this.pkCoins, this.validDays, this.pk);
}

/// POST /shop/products/{id}/buy: the server charges the catalog price; the request id makes a retry safe.
Future<BuyResult> buyShopProduct(String id, {int quantity = 1}) async {
  final d = obj(await _api.call('/api/v1/shop/products/${Uri.encodeComponent(id)}/buy', method: 'POST', auth: _a, forbiddenIsAccess: true, body: {'quantity': quantity, 'requestId': _rid()}));
  return BuyResult(_n(d?['owned']), _n(d?['balance']), numOf(d?['pkCoins'])?.toInt(), numOf(d?['validDays'])?.toInt(), d?['currency'] == 'PK_COINS');
}

class OwnedItem {
  final String id, name;
  final String? description, categoryName, rarity, assetUrl, assetType, wearSlot;
  final int quantity;
  final bool? ring;
  const OwnedItem(this.id, this.name, this.description, this.categoryName, this.rarity, this.assetUrl, this.assetType, this.wearSlot, this.quantity, this.ring);
  bool get isRing => ring ?? RegExp('ring', caseSensitive: false).hasMatch(categoryName ?? '');
}

Future<List<OwnedItem>> getMyShopItems() async {
  final d = await _api.call('/api/v1/shop/me/items', auth: _a, forbiddenIsAccess: true);
  if (d is! List) return const [];
  return d
      .map((raw) {
        final o = obj(raw);
        final id = str(o?['productId']);
        if (o == null || id == null) return null;
        return OwnedItem(id, str(o['name']) ?? 'Item', str(o['description']), str(o['categoryName']), str(o['rarity']), mediaSrc(o['assetUrl']) ?? str(o['assetUrl']), str(o['assetType'])?.toUpperCase(),
            str(o['wearSlot'])?.toUpperCase(), _n(o['quantity']) == 0 ? 1 : _n(o['quantity']), o['ring'] is bool ? o['ring'] as bool : null);
      })
      .whereType<OwnedItem>()
      .toList();
}

/* ---------------- PK Coins ---------------- */

class PkMe {
  final int balance, earned, itemDays;
  final ({int score, int? rank}) week, month, all;
  final bool enabled;
  final num percent, officialBonus;
  const PkMe(this.balance, this.earned, this.itemDays, this.week, this.month, this.all, this.enabled, [this.percent = 10, this.officialBonus = 0]);
  PkMe withBalance(int b) => PkMe(b, earned, itemDays, week, month, all, enabled, percent, officialBonus);
}

({int score, int? rank}) _standing(dynamic v) {
  final o = obj(v);
  return (score: _n(o?['score']), rank: o?['rank'] is num ? (o!['rank'] as num).toInt() : null);
}

Future<PkMe> getPkMe() async {
  final d = obj(await _api.call('/api/v1/pk-coins/me', auth: _a, forbiddenIsAccess: true)) ?? {};
  return PkMe(_n(d['balance']), _n(d['earned']), _n(d['itemDays']) == 0 ? 7 : _n(d['itemDays']), _standing(d['week']), _standing(d['month']), _standing(d['all']), d['enabled'] != false,
      numOf(d['percent']) ?? 10, numOf(d['officialBonus']) ?? 0);
}

class PkTx {
  final String id, kind;
  final int amount, balanceAfter;
  final String? reason;
  final DateTime? at;
  const PkTx(this.id, this.kind, this.amount, this.balanceAfter, this.reason, this.at);
}

Future<List<PkTx>> getPkHistory([int limit = 50]) async {
  final d = await _api.call('/api/v1/pk-coins/me/transactions?limit=$limit', auth: _a, forbiddenIsAccess: true);
  if (d is! List) return const [];
  return [
    for (final x in d)
      if (obj(x) case final o?) PkTx(str(o['id']) ?? '', str(o['kind']) ?? 'EARN', _n(o['amount']), _n(o['balanceAfter']), str(o['reason']), DateTime.tryParse(str(o['at']) ?? '')),
  ];
}

/* ---------------- rankings ---------------- */

class RankRow {
  final int rank, value;
  final String? userId, roomId;
  final String name;
  final String? avatarUrl, avatarB;
  final int? vipLevel;
  final bool live;
  final String? nameB, userB;
  const RankRow({required this.rank, required this.value, this.userId, this.roomId, required this.name, this.avatarUrl, this.vipLevel, this.live = false, this.nameB, this.userB, this.avatarB});
}

/// GET /api/v1/rankings?type=charm|wealth|room&period=today|yesterday|week|month|total
Future<(List<RankRow>, int?, int)> getRanking(String type, String period) async {
  final d = obj(await _api.call('/api/v1/rankings?type=$type&period=$period', auth: _a, forbiddenIsAccess: true));
  final rows = [
    for (final r in (d?['rows'] is List ? d!['rows'] as List : const []))
      if (obj(r) case final o?)
        RankRow(
          rank: _n(o['rank']),
          value: _n(o['value']),
          userId: str(o['userId']),
          roomId: str(o['roomId']),
          name: str(o['name']) ?? 'Someone',
          avatarUrl: mediaSrc(o['avatarUrl']),
          vipLevel: o['vipLevel'] is num ? (o['vipLevel'] as num).toInt() : null,
          live: o['live'] == true,
        ),
  ];
  final me = obj(d?['me']);
  return (rows, me?['rank'] is num ? (me!['rank'] as num).toInt() : null, _n(me?['value']));
}

/// GET /api/v1/cp/ranking?period=: couples by the love they gained.
Future<List<RankRow>> getCpRanking(String period, [int limit = 50]) async {
  final d = await _api.call('/api/v1/cp/ranking?period=$period&limit=$limit', auth: _a, forbiddenIsAccess: true);
  final out = <RankRow>[];
  for (final r in (d is List ? d : const [])) {
    final o = obj(r);
    final c = obj(o?['couple']);
    if (o == null || c == null) continue;
    final a = str(c['a']) ?? '', b = str(c['b']) ?? '';
    final people = obj(c['people']) ?? {};
    final pa = obj(people[a]), pb = obj(people[b]);
    out.add(RankRow(
      rank: _n(o['rank']),
      value: _n(o['love']),
      userId: a,
      userB: b,
      name: str(pa?['name']) ?? 'Someone',
      nameB: str(pb?['name']) ?? 'Someone',
      avatarUrl: mediaSrc(pa?['avatarUrl']),
      avatarB: mediaSrc(pb?['avatarUrl']),
    ));
  }
  return out;
}

/// GET /api/v1/pk-coins/ranking?period=week|month|all
Future<(List<RankRow>, ({int score, int? rank}))> getPkRanking(String period) async {
  final d = obj(await _api.call('/api/v1/pk-coins/ranking?period=$period', auth: _a, forbiddenIsAccess: true)) ?? {};
  final rows = [
    for (final r in (d['rows'] is List ? d['rows'] as List : const []))
      if (obj(r) case final o?) RankRow(rank: _n(o['rank']), value: _n(o['score']), userId: str(o['userId']), name: str(o['name']) ?? 'Player', avatarUrl: mediaSrc(o['avatarUrl']), vipLevel: o['vipLevel'] is num ? (o['vipLevel'] as num).toInt() : null),
  ];
  return (rows, _standing(d['me']));
}

/* ---------------- spend rewards (the Bag) ---------------- */

class BagReward {
  final String id, ruleName, itemName, itemType;
  final String? giftId, slot, mediaUrl, mediaFormat;
  final int quantity;
  final int? remaining;
  final bool equipped;
  final DateTime? expiresAt;

  /// Your own name frame (the Royal frame): the name and font on its plate, whether you can change them, and how the
  /// frame is fitted (the server's `nameFrame`).
  final String? plateName, plateFont;
  final bool customizable;
  final Map<String, dynamic>? frameFit;
  const BagReward(this.id, this.ruleName, this.itemName, this.itemType, this.giftId, this.slot, this.mediaUrl, this.mediaFormat, this.quantity, this.remaining, this.equipped, this.expiresAt,
      {this.plateName, this.plateFont, this.customizable = false, this.frameFit});

  static BagReward? read(dynamic raw) {
    final o = obj(raw);
    final id = str(o?['id']);
    if (o == null || id == null) return null;
    final slot = str(o['slot']);
    return BagReward(id, str(o['ruleName']) ?? '', str(o['itemName']) ?? 'Reward', str(o['itemType']) ?? '', str(o['giftId']),
        const ['FRAME', 'BUBBLE', 'ENTRY', 'PROFILE', 'BADGE'].contains(slot) ? slot : null, mediaSrc(o['mediaUrl']), str(o['mediaFormat'])?.toUpperCase(), _n(o['quantity']) == 0 ? 1 : _n(o['quantity']),
        numOf(o['remaining'])?.toInt(), o['equipped'] == true, DateTime.tryParse(str(o['expiresAt']) ?? ''),
        plateName: str(o['plateName']), plateFont: str(o['plateFont']), customizable: o['customizable'] == true, frameFit: obj(o['nameFrame']));
  }
}

class RewardGoal {
  final String ruleId, name, kind;
  final int threshold, spent, remaining;
  const RewardGoal(this.ruleId, this.name, this.kind, this.threshold, this.spent, this.remaining);
}

Future<(List<BagReward>, List<RewardGoal>)> getMyRewards() async {
  final d = obj(await _api.call('/api/v1/rewards/me', auth: _a, forbiddenIsAccess: true));
  final rewards = [for (final r in (d?['rewards'] is List ? d!['rewards'] as List : const [])) ?BagReward.read(r)];
  final goals = [
    for (final g in (d?['goals'] is List ? d!['goals'] as List : const []))
      if (obj(g) case final o? when str(o['ruleId']) != null)
        RewardGoal(str(o['ruleId'])!, str(o['name']) ?? '', o['kind'] == 'GUARANTEED' ? 'GUARANTEED' : 'RANDOM', _n(o['coinThreshold']), _n(o['spent']), _n(o['remaining'])),
  ];
  return (rewards, goals);
}

/// Rename your own name frame and pick its font (PUT /rewards/{id}/plate).
Future<void> customizeFrame(String id, String plateName, String font) =>
    _api.call('/api/v1/rewards/${Uri.encodeComponent(id)}/plate', method: 'PUT', auth: _a, forbiddenIsAccess: true, body: {'plateName': plateName, 'font': font});

Future<void> wearReward(String id, bool on) => _api.call('/api/v1/rewards/${Uri.encodeComponent(id)}/wear', method: on ? 'POST' : 'DELETE', auth: _a, forbiddenIsAccess: true);

/* ---------------- VIP cosmetics ---------------- */

class Cosmetic {
  final String id, type;
  final int? level;
  final String? format, url;
  const Cosmetic(this.id, this.type, this.level, this.format, this.url);

  static Cosmetic? read(dynamic raw) {
    var d = obj(raw);
    if (d == null) return null;
    final nested = obj(d['cosmetic']);
    if (nested != null) d = {...nested, 'cosmeticId': d['cosmeticId'] ?? nested['id'] ?? nested['cosmeticId']};
    final id = str(d['cosmeticId']) ?? str(d['id']);
    final type = (str(d['type']) ?? str(d['cosmeticType']))?.toUpperCase();
    if (id == null || !const ['FRAME', 'BUBBLE', 'ENTRY', 'BADGE'].contains(type)) return null;
    return Cosmetic(id, type!, d['vipLevel'] is num ? (d['vipLevel'] as num).toInt() : null, str(d['format'])?.toUpperCase(), httpsUrl(d['url']) ?? httpsUrl(d['secureUrl']));
  }
}

List<dynamic> _bodyList(dynamic b) => b is List ? b : (b is Map && b['data'] is List ? b['data'] as List : const []);

Future<List<Cosmetic>> getCosmeticInventory() async {
  final out = <Cosmetic>[];
  for (final r in _bodyList(await _api.call('/api/v1/vip/cosmetics/inventory', auth: _a, forbiddenIsAccess: true))) {
    final c = Cosmetic.read(r);
    if (c != null && !out.any((x) => x.id == c.id)) out.add(c);
  }
  return out;
}

/// What one VIP level comes with (GET /vip/cosmetics?level=N): a preview, not what the person owns or wears.
Future<List<Cosmetic>> getCosmeticsByLevel(int level) async {
  final out = <Cosmetic>[];
  for (final r in _bodyList(await _api.call('/api/v1/vip/cosmetics?level=$level', auth: _a, forbiddenIsAccess: true))) {
    final c = Cosmetic.read(r);
    // Rows need a level 1–11, a known format and an https link; anything else is left out, never guessed
    if (c != null && c.url != null && (c.level ?? 0) >= 1 && (c.level ?? 0) <= 11 && (c.format == 'SVGA' || c.format == 'PNG')) out.add(c);
  }
  return out;
}

Future<List<Cosmetic>> getEquippedCosmetics() async => [for (final r in _bodyList(await _api.call('/api/v1/vip/cosmetics/equipped', auth: _a, forbiddenIsAccess: true))) ?Cosmetic.read(r)];

Future<void> wearCosmetic(String id, bool on) => _api.call('/api/v1/vip/cosmetics/${Uri.encodeComponent(id)}/wear', method: on ? 'POST' : 'DELETE', auth: _a, forbiddenIsAccess: true);

/* ---------------- red packets ---------------- */

class RedPacketProduct {
  final String id, name;
  final int coinValue;
  final num price;
  final String? imageUrl;
  const RedPacketProduct(this.id, this.name, this.coinValue, this.price, this.imageUrl);
}

Future<List<RedPacketProduct>> getWalletRedPackets() async => [
      for (final r in listOf(await _api.call('/api/v1/wallet/red-packets', auth: true, forbiddenIsAccess: true)))
        if (obj(r) case final d? when str(d['id']) != null && d['active'] != false)
          RedPacketProduct(str(d['id'])!, str(d['name']) ?? 'Red packet', _n(d['coinValue']), numOf(d['priceInRupees']) ?? 0, mediaSrc(d['imageUrl']) ?? str(d['imageUrl'])),
    ];

Future<Map<String, int>> getMyRedPacketInventory() async {
  final out = <String, int>{};
  for (final r in listOf(await _api.call('/api/v1/wallet/me/red-packets/inventory', auth: true))) {
    final d = obj(r);
    if (d == null) continue;
    final p = obj(d['product']) ?? obj(d['redPacketProduct']) ?? obj(d['redPacket']);
    final id = str(d['productId']) ?? str(d['redPacketProductId']) ?? str(d['redPacketId']) ?? str(p?['id']);
    final q = numOf(d['quantity']) ?? numOf(d['count']) ?? numOf(d['ownedQuantity']) ?? numOf(d['availableQuantity']);
    if (id == null || q == null) continue;
    out[id] = (out[id] ?? 0) + max(0, q.floor());
  }
  return out;
}

/* ---------------- CP ---------------- */

class CpCouple {
  final String id, a, b, ring;
  final int love, level, blessings;
  final int? nextLevelLove;
  final DateTime since;
  final Map<String, ({String name, String? avatarUrl})> people;
  final String? wallpaperUrl, message;
  const CpCouple(this.id, this.a, this.b, this.ring, this.love, this.level, this.blessings, this.nextLevelLove, this.since, this.people, this.wallpaperUrl, this.message);

  static CpCouple? read(dynamic v) {
    final o = obj(v);
    final id = str(o?['id']);
    if (o == null || id == null) return null;
    final people = <String, ({String name, String? avatarUrl})>{};
    (obj(o['people']) ?? {}).forEach((k, p) => people[k] = (name: str(obj(p)?['name']) ?? 'Someone', avatarUrl: mediaSrc(obj(p)?['avatarUrl'])));
    return CpCouple(id, str(o['a']) ?? '', str(o['b']) ?? '', str(o['ring']) ?? '', _n(o['love']), _n(o['level']) == 0 ? 1 : _n(o['level']), _n(o['blessings']),
        o['nextLevelLove'] == null ? null : _n(o['nextLevelLove']), DateTime.tryParse(str(o['since']) ?? '') ?? DateTime.now(), people, mediaSrc(o['wallpaperUrl']), str(o['message']));
  }

  String other(String me) => a == me ? b : a;
}

Future<CpCouple?> getMyCp() async => CpCouple.read(await _api.call('/api/v1/cp/me', auth: _a, forbiddenIsAccess: true));
Future<CpCouple?> getCpOf(String userId) async => CpCouple.read(await _api.call('/api/v1/users/${Uri.encodeComponent(userId)}/cp', auth: _a, forbiddenIsAccess: true));

Future<CpCouple?> addCpRing(String ringId) async => CpCouple.read(await _api.call('/api/v1/cp/me/rings', method: 'POST', auth: _a, forbiddenIsAccess: true, body: {'ringId': ringId, 'source': 'BAG'}));

Future<void> proposeCp(String toUserId, String ringId, String message) => _api.call('/api/v1/cp/proposals',
    method: 'POST', auth: _a, forbiddenIsAccess: true, body: {'toUserId': int.tryParse(toUserId) ?? toUserId, 'ringId': ringId, if (message.isNotEmpty) 'message': message});

Future<Map<String, int>> getCpRingBag() async {
  final d = obj(await _api.call('/api/v1/cp/me/rings', auth: _a, forbiddenIsAccess: true)) ?? {};
  return {for (final e in d.entries) e.key: _n(e.value)};
}

Future<void> sendCpBlessing(String coupleId) =>
    _api.call('/api/v1/cp/${Uri.encodeComponent(coupleId)}/blessings', method: 'POST', auth: _a, forbiddenIsAccess: true, headers: {'Idempotency-Key': _rid()});
