/// Sign-in against the Panchayat backend (/api/v1/auth/*). Same calls and bodies as the web app's lib/auth/auth.ts.
library;

import 'package:panchayat/core/storage/device.dart';
import 'package:panchayat/features/authentication/data/google_auth.dart';
import 'package:panchayat/core/storage/token_store.dart';
import 'package:panchayat/core/network/api_client.dart';

const otpLength = 6;
const resendSeconds = 30;

enum AuthMethod { google, apple, email }

class AuthUser {
  final AuthMethod method;
  final String email;
  final String? name;
  final bool profileCompleted;
  const AuthUser({required this.method, required this.email, this.name, required this.profileCompleted});
}

String cleanEmail(String email) => email.trim().toLowerCase();

String? emailError(String email) {
  final e = email.trim();
  if (e.isEmpty) return 'Enter your email address';
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(e)) return 'Enter a valid email, like name@example.com';
  return null;
}

String maskEmail(String email) {
  final at = email.split('@');
  if (at.length < 2) return email;
  final user = at[0], domain = at[1];
  if (user.length <= 2) return '${user[0]}*@$domain';
  return '${user.substring(0, 2)}${'*' * (user.length - 3).clamp(1, 99)}${user.substring(user.length - 1)}@$domain';
}

/// Keep the backend JWT and turn the response into an [AuthUser].
AuthUser _accept(dynamic r, AuthMethod method, String fallbackEmail, [String? fallbackName]) {
  final m = obj(r);
  final access = m?['accessToken'];
  if (m == null || access is! String || access.isEmpty) throw Exception("The server didn't send a sign-in token. Try again.");
  TokenStore.instance.save(
    access,
    tokenType: m['tokenType'] is String ? m['tokenType'] as String : null,
    refreshToken: m['refreshToken'] is String ? m['refreshToken'] as String : null,
  );
  return AuthUser(
    method: method,
    email: cleanEmail(m['email'] is String && (m['email'] as String).isNotEmpty ? m['email'] as String : fallbackEmail),
    name: str(m['fullName']) ?? str(m['name']) ?? fallbackName,
    profileCompleted: m['profileCompleted'] == true,
  );
}

/// Sends a 6-digit code to the email. Same result as the web's requestEmailCode: the cleaned email,
/// seconds until Resend unlocks, and the backend's message to show (may be empty).
Future<({String email, int resendIn, String message})> requestEmailCode(String email) async {
  final err = emailError(email);
  if (err != null) throw Exception(err);
  final clean = cleanEmail(email);
  final r = await Api.instance.call('/api/v1/auth/send-otp', method: 'POST', body: {'email': clean}, headers: await deviceHeaders());
  return (email: clean, resendIn: resendSeconds, message: obj(r)?['message'] is String ? obj(r)!['message'] as String : '');
}

Future<AuthUser> verifyEmailCode(String email, String code) async {
  if (!RegExp('^\\d{$otpLength}\$').hasMatch(code)) throw Exception('Enter all $otpLength digits');
  final clean = cleanEmail(email);
  final r = await Api.instance.call('/api/v1/auth/verify-otp',
      method: 'POST', body: {'email': clean, 'otp': code}, headers: await deviceHeaders());
  return _accept(r, AuthMethod.email, clean);
}

/// Swap a Google ID token for a Panchayat session (POST /api/v1/auth/google).
Future<AuthUser> signInWithGoogle(String idToken, {String email = '', String? name}) async {
  final r = await Api.instance.call('/api/v1/auth/google', method: 'POST', body: {'idToken': idToken}, headers: await deviceHeaders());
  return _accept(r, AuthMethod.google, email, name);
}

/// gender: "male" or "female"; dob: yyyy-MM-dd. Same body as the web app.
Future<void> completeProfile({required String name, required String gender, required String dob}) async {
  await Api.instance.call('/api/v1/auth/complete-profile', method: 'POST', auth: true, headers: await deviceHeaders(), body: {
    'fullName': name.trim(),
    'gender': gender == 'male' ? 'Male' : 'Female',
    'dateOfBirth': dob,
  });
}

void signOutLocally() {
  // Forget the Google account too, so "Continue with Google" asks which account next time (like the web)
  googleSignOut();
  // End this device's session on the server too (best effort; the refresh token stops working)
  final refresh = TokenStore.instance.read()?.refreshToken;
  if (refresh != null) {
    Api.instance.call('/api/v1/auth/logout', method: 'POST', body: {'refreshToken': refresh}).catchError((_) => null);
  }
  TokenStore.instance.clear();
}
