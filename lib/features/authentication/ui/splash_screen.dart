/// Shown while the app checks the saved sign-in: the dusk village scene along the bottom, the logo fading
/// and growing in, and a small tagline. Same as the Panchayat app's splash (panchayat-native Splash.tsx).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/ui/auth_kit.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 750))..forward();
  late final Animation<double> _fade = CurvedAnimation(parent: _c, curve: const Interval(0, .8, curve: Curves.easeOutCubic));
  // A soft spring: grows from 90 % with a small overshoot
  late final Animation<double> _scale = Tween<double>(begin: .9, end: 1).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutBack));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: const Color(0xFF1A0D1A), systemNavigationBarIconBrightness: Brightness.light),
        child: Scaffold(
          backgroundColor: P.ink,
          body: Stack(fit: StackFit.expand, children: [
            const Positioned(left: 0, right: 0, bottom: 0, height: 260, child: DuskScene()),
            // Ink at the top fading to nothing at the bottom, so the scene rises out of the dark
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.ink, Color(0x33050507), Color(0x00050507)]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 120),
              child: Center(
                child: FadeTransition(
                  opacity: _fade,
                  child: ScaleTransition(
                    scale: _scale,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const BrandLogo(height: 64),
                      const SizedBox(height: 12),
                      Text('Play, chat and connect', style: body(13.5, color: P.muted)),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
}
