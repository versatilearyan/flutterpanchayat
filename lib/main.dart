import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svga/flutter_svga.dart';

import 'package:panchayat/core/live_refresh.dart';
import 'package:panchayat/features/profile/data/remarks.dart';
import 'package:panchayat/features/profile/data/charm_ladder.dart';
import 'package:panchayat/core/debug/paint_probe.dart';
import 'package:panchayat/core/warmup.dart';
import 'package:panchayat/core/storage/snapshot.dart';
import 'package:panchayat/app.dart';
import 'package:panchayat/core/panchayat_binding.dart';
import 'package:panchayat/core/theme/day_night.dart';
import 'package:panchayat/core/native/deep_links.dart';
import 'package:panchayat/core/storage/token_store.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/market/state/play_store.dart';

Future<void> main() async {
  // Animations keep playing in battery saver (only quality drops): core/panchayat_binding.dart
  PanchayatBinding.ensureInitialized();
  // Pictures kept in memory: a cap that fits low-memory phones (rooms also hold animations, video and the call).
  // Beyond it the oldest pictures are let go (Flutter itself empties it on a low-memory warning).
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = 60 << 20
    ..maximumSize = 300;
  // A widget error shows a quiet empty box in release builds instead of a red screen
  if (kReleaseMode) ErrorWidget.builder = (_) => const SizedBox.shrink();
  FlutterError.onError = (d) {
    probeBrokenPaint(d);
    // Debug builds print every error in full (not just the first), so each layout problem names its widget.
    if (kDebugMode) {
      FlutterError.dumpErrorToConsole(d, forceReport: true);
    } else {
      FlutterError.presentError(d);
    }
  };
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // Animations stay on the phone after the first download (the web keeps heavy files 30 days)
  SVGACache.shared
    ..setMaxAge(const Duration(days: 30))
    ..setMaxCacheSize(300 * 1024 * 1024);
  await Future.wait([TokenStore.instance.init(), Snapshot.init()]);
  final container = ProviderContainer();
  // Anything thrown outside a widget (a timer, a stream) is logged, never a crash
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught: $error\n$stack');
    return true;
  };
  DayNight.start();
  // The admins' charm ladder (kept copy now, fresh one in the background)
  CharmLadder.start();
  runApp(UncontrolledProviderScope(container: container, child: const PanchayatApp()));
  container.read(sessionProvider).start();
  // Downloads what the app will show (gifts, covers, your frame …) ahead, quietly, after sign-in
  Warmup.watch(container.read(sessionProvider));
  // The private names you gave people (only you see them)
  Remarks.watch(container.read(sessionProvider));
  // The app keeps itself fresh, quietly: on coming back, when the connection returns, and every minute
  LiveRefresh.start(container.read(sessionProvider));
  // Google Play purchases (and any that were paid for but not credited before the app closed)
  PlayStore.instance.watch(container.read(sessionProvider));
  DeepLinks.start();
}
