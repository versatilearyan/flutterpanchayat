/// The page background behind each tab. The web uses dark glows here; the app's single black-and-white light look
/// uses a calm white page with a very faint grey wash at the top, and nothing that moves.
library;

import 'package:flutter/material.dart';
import 'package:panchayat/core/theme/theme.dart';

enum BackdropVariant { home, rooms, chat, discover, profile }

class Backdrop extends StatelessWidget {
  final BackdropVariant variant;
  const Backdrop({super.key, this.variant = BackdropVariant.home});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.ink2, P.ink], stops: const [0, .35]),
        ),
      );
}
