/// Buying inside the app with Google Play (the web's lib/native/play.ts): Google's own payment sheet, at the rate Google
/// shows. The admin panel says which items are on sale; Google gives a purchase token, the server asks Google if it is
/// really paid and credits it once, and only then is the purchase "consumed" so it can be bought again.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/cp/data/cp_api.dart' show cpPassVersion;

/// Something on sale in Google Play.
class PlayItem {
  /// COIN_PACK or CP_ROOM, and our own id of the pack or plan.
  final String purpose, productId;
  final ProductDetails details;
  const PlayItem(this.purpose, this.productId, this.details);

  /// As Google shows it: "₹499.00" → "₹499".
  String get price => details.price.replaceFirst(RegExp(r'[.,]00$'), '');
  double get amount => details.rawPrice;

  /// A worked-out amount (a month's share), in the same money as [price].
  String money(num v) => '${details.currencySymbol}${v.round()}';
}

/// How a purchase ended. [message] is null when there is nothing to say (cancelled).
typedef PlayResult = ({bool ok, String? message});

class PlayStore {
  PlayStore._();
  static final instance = PlayStore._();

  Session? _session;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  Completer<PlayResult>? _waiting;
  List<PlayItem>? _items;
  DateTime? _at;
  bool _recovering = false;
  final Set<String> _busyTokens = {};

  /// From app start: finishes purchases that were paid for but never credited (the app closed right after paying).
  void watch(Session session) {
    if (!Platform.isAndroid) return;
    _session = session;
    _sub = InAppPurchase.instance.purchaseStream.listen(_onPurchases, onError: (_) {});
    var was = false;
    void check() {
      final on = session.status == SessionStatus.signedIn;
      if (on && !was) unawaited(recover());
      was = on;
    }

    session.addListener(check);
    check();
  }

  /// What can be bought now. Empty when nothing is set up, or this phone has no Google Play.
  Future<List<PlayItem>> items(String purpose, {bool force = false}) async {
    final all = await _load(force);
    return [for (final i in all) if (i.purpose == purpose) i];
  }

  Future<List<PlayItem>> _load(bool force) async {
    final have = _items, at = _at;
    if (!force && have != null && at != null && DateTime.now().difference(at) < const Duration(minutes: 1)) return have;
    if (!Platform.isAndroid || _sub == null) return const [];
    try {
      final raw = await Api.instance.call('/api/v1/payments/google-play/products', auth: true, forbiddenIsAccess: true);
      final ours = [
        if (raw is List)
          for (final x in raw)
            if (obj(x) case final o?)
              if ((str(o['purpose']), str(o['productId']), str(o['playProductId'])) case (final String p, final String id, final String play)) (purpose: p, id: id, play: play),
      ];
      if (ours.isEmpty || !await InAppPurchase.instance.isAvailable()) return const [];
      final found = await InAppPurchase.instance.queryProductDetails({for (final o in ours) o.play});
      final byId = {for (final d in found.productDetails) d.id: d};
      final out = [
        for (final o in ours)
          if (byId[o.play] case final d?) PlayItem(o.purpose, o.id, d),
      ];
      _at = DateTime.now();
      return _items = out;
    } catch (_) {
      return have ?? const [];
    }
  }

  /// Opens Google's payment sheet. Done when the server has credited it, or it was cancelled or refused.
  Future<PlayResult> buy(PlayItem item) async {
    if (_waiting != null) return (ok: false, message: 'Ek payment pehle se chal raha hai.');
    final w = _waiting = Completer<PlayResult>();
    try {
      final started = await InAppPurchase.instance.buyConsumable(
        // Whose account: the server credits only this person
        purchaseParam: PurchaseParam(productDetails: item.details, applicationUserName: _session?.profile?.id),
        autoConsume: false,
      );
      if (!started) {
        // An earlier one is still waiting to be credited: that comes first
        final n = await recover();
        return (ok: n > 0, message: n > 0 ? 'Pichla payment mil gaya.' : 'Google Play abhi nahi khula. Dobara try karo.');
      }
      // Never stuck if Google's sheet closes without a word
      return await w.future.timeout(const Duration(minutes: 10), onTimeout: () => (ok: false, message: null));
    } catch (_) {
      return (ok: false, message: 'Google Play abhi nahi khula. Dobara try karo.');
    } finally {
      if (identical(_waiting, w)) _waiting = null;
    }
  }

  void _answer(PlayResult r) {
    final w = _waiting;
    if (w != null && !w.isCompleted) w.complete(r);
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      switch (p.status) {
        case PurchaseStatus.purchased || PurchaseStatus.restored:
          _answer(await _credit(p));
        case PurchaseStatus.pending:
          // Paying in a shop or by a slow UPI: credited when Google says it's paid
          _answer((ok: false, message: 'Payment pending hai. Poora hote hi apne aap mil jaayega.'));
        case PurchaseStatus.canceled:
          _answer((ok: false, message: null));
        case PurchaseStatus.error:
          final owned = p.error?.message.contains('itemAlreadyOwned') ?? false;
          if (owned) {
            final n = await recover();
            _answer((ok: n > 0, message: n > 0 ? 'Pichla payment mil gaya.' : 'Pichla payment abhi check ho raha hai. Thodi der mein dobara try karo.'));
          } else {
            _answer((ok: false, message: 'Payment nahi hua. Dobara try karo.'));
          }
      }
    }
  }

  /// Asks the server to credit it, then consumes it. A refusal leaves it alone: Google refunds it by itself in 3 days.
  Future<PlayResult> _credit(PurchaseDetails p) async {
    final token = p.verificationData.serverVerificationData;
    if (token.isEmpty || !_busyTokens.add(token)) return (ok: false, message: null);
    try {
      final known = _items?.where((i) => i.details.id == p.productID).firstOrNull;
      await Api.instance.call('/api/v1/payments/google-play/verify', method: 'POST', auth: true, forbiddenIsAccess: true, body: {
        if (known != null) 'purpose': known.purpose,
        if (known != null) 'productId': int.tryParse(known.productId),
        'playProductId': p.productID,
        'purchaseToken': token,
      });
      try {
        await InAppPurchase.instance.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>().consumePurchase(p);
      } catch (_) {
        // Credited already; consumed at the next start
      }
      unawaited(_session?.refreshCoins());
      cpPassVersion.value++;
      return (ok: true, message: null);
    } catch (e) {
      return (ok: false, message: e is ApiError && e.message.isNotEmpty ? e.message : 'Payment ho gaya, par abhi add nahi hua. Thodi der mein apne aap add ho jaayega.');
    } finally {
      _busyTokens.remove(token);
    }
  }

  /// Paid purchases that were never finished. Returns how many were credited now.
  Future<int> recover() async {
    if (_recovering || !Platform.isAndroid || _sub == null) return 0;
    _recovering = true;
    var n = 0;
    try {
      if (!await InAppPurchase.instance.isAvailable()) return 0;
      final past = await InAppPurchase.instance.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>().queryPastPurchases();
      for (final p in past.pastPurchases) {
        if (p.status == PurchaseStatus.pending) continue;
        if ((await _credit(p)).ok) n++;
      }
    } catch (_) {
      // Tried again at the next start
    } finally {
      _recovering = false;
    }
    return n;
  }
}
