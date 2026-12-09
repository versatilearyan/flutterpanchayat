/// What lies over a profile and scrolls with it: the profile effect (a phone-shaped animation as wide as the screen,
/// whole, over the cards below too) and the CP pill above it, as on the website.
library;

import 'package:flutter/material.dart';

import 'package:panchayat/features/cp/ui/profile_cp_pill.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';

class ProfileLayer extends StatelessWidget {
  final ScrollController scroll;
  final FxPage? page;
  final String? userId;
  final bool mine;

  /// The scrolling profile.
  final Widget child;
  const ProfileLayer({super.key, required this.scroll, required this.page, required this.userId, this.mine = false, required this.child});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final pg = page;
    final effect = pg == null ? null : VipPageEffect(key: ValueKey(pg.url), page: pg);
    final pill = ProfileCpPill(userId: userId, mine: mine);
    return Stack(children: [
      Positioned.fill(child: child),
      Positioned.fill(
        child: ClipRect(
          child: AnimatedBuilder(
            animation: scroll,
            builder: (context, _) {
              final y = scroll.hasClients ? -scroll.offset : 0.0;
              return Stack(clipBehavior: Clip.none, children: [
                if (effect != null) Positioned(left: 0, right: 0, top: y, child: effect),
                // At the bottom right of the 168 pt banner
                Positioned(right: -16, top: y + top + 168 - 12 - 56, child: pill),
              ]);
            },
          ),
        ),
      ),
    ]);
  }
}
