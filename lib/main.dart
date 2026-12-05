import 'package:flutter/material.dart';
import 'package:flutter_svga/flutter_svga.dart';

import 'auth/token_store.dart';
import 'screens/complete_profile_screen.dart';
import 'screens/shell.dart';
import 'screens/sign_in_screen.dart';
import 'state/session.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Animations stay on the phone after the first download (the web keeps heavy files 30 days)
  SVGACache.shared
    ..setMaxAge(const Duration(days: 30))
    ..setMaxCacheSize(300 * 1024 * 1024);
  await TokenStore.instance.init();
  final session = Session();
  runApp(PanchayatApp(session: session));
  session.start();
}

/// Gives every screen the session (who is signed in, profile, coins).
class SessionScope extends InheritedNotifier<Session> {
  const SessionScope({super.key, required Session session, required super.child}) : super(notifier: session);

  static Session of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SessionScope>()!.notifier!;

  /// The session without listening for changes (for button handlers).
  static Session read(BuildContext context) => context.getInheritedWidgetOfExactType<SessionScope>()!.notifier!;
}

class PanchayatApp extends StatelessWidget {
  final Session session;
  const PanchayatApp({super.key, required this.session});

  @override
  Widget build(BuildContext context) => SessionScope(
        session: session,
        child: MaterialApp(
          title: 'Panchayat',
          debugShowCheckedModeBanner: false,
          theme: panchayatTheme(),
          // On a wide screen (web on a laptop) keep the phone-sized app in the middle, like the web app does
          builder: (context, child) => ColoredBox(
            color: Colors.black,
            child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: child)),
          ),
          home: const _Root(),
        ),
      );
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: switch (s.status) {
        SessionStatus.loading => const _Splash(key: ValueKey('splash')),
        SessionStatus.signedOut => const SignInScreen(key: ValueKey('signin')),
        SessionStatus.needsProfile => const CompleteProfileScreen(key: ValueKey('profile')),
        SessionStatus.signedIn => const Shell(key: ValueKey('shell')),
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Image.asset('assets/brand/logo.png', width: 200),
            const SizedBox(height: 24),
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: P.gold)),
          ]),
        ),
      );
}
