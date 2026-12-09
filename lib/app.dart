/// The app: one black-and-white light theme, and the root switch between splash, sign-in, profile setup and the signed-in shell.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/authentication/ui/complete_profile_screen.dart';
import 'package:panchayat/features/authentication/ui/sign_in_screen.dart';
import 'package:panchayat/features/cp/ui/cp_proposal_prompt.dart';
import 'package:panchayat/features/shell/ui/shell.dart';
import 'package:panchayat/features/system/ui/status_layer.dart';
import 'package:panchayat/shared/global_prompts.dart';

class PanchayatApp extends ConsumerStatefulWidget {
  const PanchayatApp({super.key});

  @override
  ConsumerState<PanchayatApp> createState() => _PanchayatAppState();
}

class _PanchayatAppState extends ConsumerState<PanchayatApp> {
  @override
  Widget build(BuildContext context) {
    // One look for the whole app: black and white, light
    final palette = P.current;
    final session = ref.watch(sessionProvider);
    return SessionScope(
      session: session,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value:
            (palette.isDark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: palette.ink,
                  systemNavigationBarIconBrightness: palette.isDark
                      ? Brightness.light
                      : Brightness.dark,
                ),
        child: MaterialApp(
          title: 'Panchayat',
          debugShowCheckedModeBanner: false,
          theme: panchayatTheme(palette),
          // On a wide screen keep the phone-sized app in the middle, like the web app does
          navigatorKey: appNavigatorKey,
          // Animations keep playing in battery saver (core/panchayat_binding.dart): the phone's "reduce motion" is
          // not passed on to the screens
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: false),
            child: ColoredBox(
              color: palette.ink2,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  // A CP proposal pops up over any page, voice rooms included (like the web's CpProposalPrompt)
                  // Maintenance and the admin's announcement cover every page
                  child: StatusLayer(child: CpProposalLayer(
                    signedIn: session.status == SessionStatus.signedIn,
                    // Sarpanch messages and spend rewards pop up over any page too (the web's SarpanchBanner + RewardWon)
                    child: GlobalPrompts(
                      signedIn: session.status == SessionStatus.signedIn,
                      myId: session.profile?.id,
                      onCoins: session.setCoins,
                      child: child ?? const SizedBox(),
                    ),
                  )),
                ),
              ),
            ),
          ),
          home: const _Root(),
        ),
      ),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    // No splash screen (owner): the plain page colour for the moment the saved sign-in is read, then straight in.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOut,
      child: switch (s.status) {
        SessionStatus.loading => ColoredBox(
          key: const ValueKey('loading'),
          color: P.ink,
          child: const SizedBox.expand(),
        ),
        SessionStatus.signedOut => const SignInScreen(key: ValueKey('signin')),
        SessionStatus.needsProfile => const CompleteProfileScreen(
          key: ValueKey('profile'),
        ),
        SessionStatus.signedIn => const Shell(key: ValueKey('shell')),
      },
    );
  }
}
