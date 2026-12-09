/// The app's Flutter binding. Battery saver (and Android's "Remove animations") turns the system's "disable
/// animations" on, which makes every one-time Flutter animation finish at once (gifts, entries, sheets sliding in).
/// The owner wants animations to keep playing there (2026-12-07): only their quality drops (see [SvgaStore.step]).
library;

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';

class PanchayatBinding extends WidgetsFlutterBinding {
  /// Never cut animations short, whatever the phone says.
  @override
  bool get disableAnimations => false;

  /// The phone's own setting (battery saver / remove animations): used to lower picture quality instead.
  static bool get saving => PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;

  /// Call first thing in main(), instead of WidgetsFlutterBinding.ensureInitialized().
  static void ensureInitialized() {
    PanchayatBinding();
  }
}
