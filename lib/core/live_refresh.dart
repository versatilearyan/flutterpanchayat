/// Keeps the app fresh by itself, quietly (owner, 2026-12-09: "app apne aap refresh hota rahe, bina kisi affect ke").
///
/// Live updates come over the realtime connection; this catches up on whatever it missed: when the app comes back to
/// the front, when the connection comes back, and every minute while the app is open. Each refresh only swaps in
/// newer data where it is shown (no spinners, nothing jumps), and a failed one is simply tried again next time.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/state/chat_store.dart';
import 'package:panchayat/features/profile/data/charm_ladder.dart';
import 'package:panchayat/features/voice_rooms/state/rooms_store.dart';

abstract final class LiveRefresh {
  static const _every = Duration(seconds: 60);
  static const _gap = Duration(seconds: 8);

  static Session? _session;
  static Timer? _timer;
  static DateTime? _last;
  static DateTime? _awaySince;
  static bool _running = false;
  static bool _linked = true;

  static void start(Session session) {
    if (_session != null) return;
    _session = session;
    AppLifecycleListener(
      onResume: () {
        final away = _awaySince;
        _awaySince = null;
        // Back after a moment away: catch up at once
        if (away != null && DateTime.now().difference(away) > const Duration(seconds: 3)) run(force: true);
        _arm();
      },
      onPause: () {
        _awaySince = DateTime.now();
        _timer?.cancel();
      },
      onHide: () => _awaySince ??= DateTime.now(),
    );
    final rt = Realtime.instance;
    _linked = rt.status.value == StompStatus.connected;
    rt.status.addListener(() {
      final on = rt.status.value == StompStatus.connected;
      // The live connection came back: what it missed meanwhile is fetched
      if (on && !_linked) run(force: true);
      _linked = on;
    });
    _arm();
  }

  static void _arm() {
    _timer?.cancel();
    _timer = Timer.periodic(_every, (_) => run());
  }

  /// Refreshes everything shown, quietly. At most once every few seconds.
  static Future<void> run({bool force = false}) async {
    final s = _session;
    if (s == null || s.status != SessionStatus.signedIn || _running) return;
    final now = DateTime.now();
    if (!force && _last != null && now.difference(_last!) < _gap) return;
    if (force && _last != null && now.difference(_last!) < const Duration(seconds: 2)) return;
    _last = now;
    _running = true;
    try {
      await Future.wait([
        s.refresh(),
        if (ChatStore.current case final c?) c.catchUp(),
        if (RoomsStore.current case final r?) r.refreshAll(),
        CharmLadder.refresh(),
      ].map((f) => f.catchError((_) {})));
    } finally {
      _running = false;
    }
  }
}
