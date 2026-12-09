/// The charm ladder from the server (Admin > Charm levels: GET /api/v1/charm-levels): names, points needed and
/// pictures. The last copy is kept on the phone, so the app starts with it at once; then it is fetched again.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/storage/snapshot.dart';
import 'package:panchayat/shared/widgets/badges.dart';

abstract final class CharmLadder {
  static const _key = 'charmLevels';

  static DateTime? _last;

  /// Applies the kept copy now and refreshes it from the server in the background, and again whenever the app comes
  /// back to the front (at most every 2 minutes), so a change in the admin panel shows without restarting the app.
  static void start() {
    final kept = Snapshot.read(_key);
    if (kept != null) _apply(kept);
    unawaited(refresh());
    AppLifecycleListener(onResume: () {
      final l = _last;
      if (l == null || DateTime.now().difference(l) > const Duration(minutes: 2)) unawaited(refresh());
    });
  }

  static Future<void> refresh() async {
    _last = DateTime.now();
    try {
      final raw = await Api.instance.call('/api/v1/charm-levels');
      if (_apply(raw)) Snapshot.write(_key, raw);
    } catch (_) {
      // Offline or an older server: the app's own ladder (or the kept one) stays
    }
  }

  static bool _apply(dynamic raw) {
    final levels = [
      for (final x in listOf(raw))
        if (obj(x) case final o? when str(o['name']) != null && numOf(o['points']) != null)
          (name: str(o['name'])!, min: numOf(o['points'])!.toInt(), iconUrl: mediaSrc(o['iconUrl'])),
    ];
    if (levels.isEmpty) return false;
    applyCharmLadder(levels);
    return true;
  }
}
