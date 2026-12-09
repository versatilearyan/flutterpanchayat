/// "Continue with Google" on the phone: Android's own Google account picker gives an ID token, and the
/// backend swaps it for a Panchayat session (POST /api/v1/auth/google), the same as the web app's button.
library;

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'package:panchayat/core/config/config.dart';

Future<void>? _ready;

/// Sets Google up once. The server client id is the web app's Google client id, so the ID token's
/// audience is the one the backend already checks.
Future<void> _init() => _ready ??= GoogleSignIn.instance.initialize(serverClientId: googleClientId).catchError((Object e) {
      _ready = null; // try again on the next tap
      throw e;
    });

/// True where this app can show Google's account picker (Android and iOS, not the Flutter web build).
bool get googleAvailable => !kIsWeb && googleClientId.isNotEmpty;

/// Thrown when the person closed the picker: show nothing, like the web.
class GoogleCancelled implements Exception {
  const GoogleCancelled();
}

/// Opens the account picker and returns the Google ID token.
Future<String> googleIdToken() async {
  if (!googleAvailable) throw Exception("Google sign-in isn't available here.");
  await _init();
  try {
    final account = await GoogleSignIn.instance.authenticate();
    final token = account.authentication.idToken;
    if (token == null || token.isEmpty) throw Exception("Google sign-in didn't finish. Try again.");
    return token;
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) throw const GoogleCancelled();
    debugPrint('Google sign-in failed: ${e.code} ${e.description}');
    throw Exception("Google sign-in didn't work. Try again.");
  }
}

/// Forget the chosen Google account, so the next "Continue with Google" asks again. Never throws.
Future<void> googleSignOut() async {
  if (!googleAvailable || _ready == null) return;
  try {
    await _ready;
    await GoogleSignIn.instance.signOut();
  } catch (_) {}
}
