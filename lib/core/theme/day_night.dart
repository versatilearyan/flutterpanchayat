/// Automatic day / night look (owner, 2026-12-06): from 6 am to 6 pm the app uses the warm light palette, at night
/// the dark wine-and-gold one. Screens that are drawn over their own dark artwork (voice rooms, games, Parivar, CP)
/// always stay dark, like the web app: they mix [AlwaysDark] into their State, and the whole app is dark while one is
/// open.
///
/// Every widget reads its colours from [P] when it builds, so a switch marks the whole tree for one rebuild.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:panchayat/core/storage/snapshot.dart';
import 'package:panchayat/core/theme/theme.dart';

/// Settings > Display > Theme. dark (the default, also for new users), light, or system: the automatic day / night look.
enum ThemeChoice { dark, light, system }

abstract final class DayNight {
  static int _darkHolds = 0;
  static Timer? _clock;
  static _Resume? _resume;

  /// Day is 6:00 to 17:59 on the phone's clock.
  static bool get isDay {
    final h = DateTime.now().hour;
    return h >= 6 && h < 18;
  }

  static const _key = 'themeChoice';
  static ThemeChoice _choice = ThemeChoice.dark;
  static ThemeChoice get choice => _choice;

  /// Changes the theme for good (kept on the phone) and redraws the app.
  static void setChoice(ThemeChoice c) {
    _choice = c;
    Snapshot.write(_key, c.name);
    _apply();
  }

  static const _lightKey = 'lightAllowed';
  static bool _lightAllowed = true;

  /// The admin's Light theme switch: off hides the choice and everyone sees the dark look.
  static bool get lightAllowed => _lightAllowed;
  static void setLightAllowed(bool ok) {
    if (ok == _lightAllowed) return;
    _lightAllowed = ok;
    Snapshot.write(_lightKey, ok);
    _apply();
  }

  static Palette? _festival;

  /// The published festival's colours over the whole app (null: none on).
  static void setFestival(Palette? p) {
    _festival = p;
    _apply();
  }

  static Palette get wanted {
    final fest = _festival;
    // A light festival leaves the always-dark screens (rooms, games) as they are
    if (fest != null && (fest.isDark || _darkHolds == 0)) return fest;
    if (_darkHolds > 0 || !_lightAllowed) return Palette.dark;
    return switch (_choice) {
      ThemeChoice.dark => Palette.dark,
      ThemeChoice.light => Palette.light,
      ThemeChoice.system => isDay ? Palette.light : Palette.dark,
    };
  }

  /// Picks the palette for now and keeps it in step with the clock (checked every minute and when the app comes back).
  static void start() {
    final saved = Snapshot.read(_key);
    _choice = ThemeChoice.values.firstWhere((c) => c.name == saved, orElse: () => ThemeChoice.dark);
    _lightAllowed = Snapshot.read(_lightKey) != false;
    P.current = wanted;
    _clock ??= Timer.periodic(const Duration(minutes: 1), (_) => _apply());
    if (_resume == null) {
      _resume = _Resume();
      WidgetsBinding.instance.addObserver(_resume!);
    }
  }

  static void holdDark() {
    _darkHolds++;
    _apply();
  }

  static void releaseDark() {
    _darkHolds = math.max(0, _darkHolds - 1);
    _apply();
  }

  static void _apply() {
    final w = wanted;
    if (identical(w, P.current)) return;
    P.current = w;
    // Not during this build: the screen that changed it builds with the new colours already, the rest next frame
    WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());
    WidgetsBinding.instance.scheduleFrame();
  }

  static void _rebuildAll() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(mark);
  }
}

class _Resume with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) DayNight._apply();
  }
}

/// Mix into the State of a screen that is always dark (drawn over its own dark artwork).
mixin AlwaysDark<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    DayNight.holdDark();
    super.initState();
  }

  @override
  void dispose() {
    DayNight.releaseDark();
    super.dispose();
  }
}

/// The same for a stateless screen: wrap its page in this.
class DarkZone extends StatefulWidget {
  final Widget child;
  const DarkZone({super.key, required this.child});
  @override
  State<DarkZone> createState() => _DarkZoneState();
}

class _DarkZoneState extends State<DarkZone> with AlwaysDark {
  @override
  Widget build(BuildContext context) => widget.child;
}
