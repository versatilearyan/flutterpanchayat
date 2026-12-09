import 'package:flutter/material.dart';

import 'package:panchayat/core/theme/theme.dart';

/// A tab that isn't ported yet. It says which phase brings it, so nothing looks broken.
class ComingSoon extends StatelessWidget {
  final String title;
  final IconData icon;
  final int phase;
  const ComingSoon({super.key, required this.title, required this.icon, required this.phase});

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(gradient: P.maroonGradient, shape: BoxShape.circle, border: Border.all(color: P.gold.withValues(alpha: .4))),
                child: Icon(icon, color: P.gold, size: 32),
              ),
              const SizedBox(height: 16),
              FoilText(title, style: display(24, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text('Coming in phase $phase of the Flutter app.', textAlign: TextAlign.center, style: body(13.5, color: P.muted)),
            ]),
          ),
        ),
      );
}
