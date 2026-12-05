/// Who is signed in, their profile and coins. Screens listen to this (ChangeNotifier).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/auth_api.dart' as auth;
import '../api/client.dart';
import '../api/users_api.dart';
import '../api/wallet_api.dart';
import '../auth/token_store.dart';

enum SessionStatus { loading, signedOut, needsProfile, signedIn }

class Session extends ChangeNotifier {
  Session() {
    Api.instance.onUnauthorized = (_) => _signedOut(Api.instance.takeSuspensionNotice());
  }

  SessionStatus status = SessionStatus.loading;
  UserProfile? profile;
  int? coins;

  /// Shown once on the sign-in screen after a forced sign-out (e.g. a suspended account).
  String? notice;

  Future<void> start() async {
    if (TokenStore.instance.read() == null) {
      _set(SessionStatus.signedOut);
      return;
    }
    // Never sit on the splash: if the server hasn't answered in 12 s, open the app and let it load there
    Timer(const Duration(seconds: 12), () {
      if (status == SessionStatus.loading) _set(TokenStore.instance.read() == null ? SessionStatus.signedOut : SessionStatus.signedIn);
    });
    await refresh();
  }

  /// Reloads the profile and coin balance from the backend.
  Future<void> refresh() async {
    try {
      final p = await getMyProfile();
      profile = p;
      if (status == SessionStatus.loading || status == SessionStatus.signedOut || status == SessionStatus.needsProfile) {
        status = p.profileCompleted == false ? SessionStatus.needsProfile : SessionStatus.signedIn;
      }
      notifyListeners();
      refreshCoins();
    } on ApiError catch (e) {
      if (e.code == ApiErrorCode.unauthorized) return; // onUnauthorized already signed out
      // Offline or the server is busy: stay signed in with what we have
      if (status == SessionStatus.loading) _set(SessionStatus.signedIn);
    } catch (e) {
      // Anything unexpected (a reply we couldn't read ...) must never leave the app on the splash screen
      debugPrint('Session.refresh failed: $e');
      if (status == SessionStatus.loading) _set(SessionStatus.signedIn);
    }
  }

  Future<void> refreshCoins() async {
    try {
      coins = await getMyCoinBalance();
      notifyListeners();
    } catch (_) {
      /* keep the last known balance */
    }
  }

  /// After a successful email code or Google sign-in.
  Future<void> signedIn(auth.AuthUser user) async {
    notice = null;
    status = user.profileCompleted ? SessionStatus.signedIn : SessionStatus.needsProfile;
    notifyListeners();
    await refresh();
  }

  Future<void> completeProfile({required String name, required String gender, required String dob}) async {
    await auth.completeProfile(name: name, gender: gender, dob: dob);
    status = SessionStatus.signedIn;
    notifyListeners();
    await refresh();
  }

  void signOut() {
    auth.signOutLocally();
    _signedOut(null);
  }

  void _signedOut(String? why) {
    TokenStore.instance.clear();
    profile = null;
    coins = null;
    notice = why;
    _set(SessionStatus.signedOut);
  }

  void _set(SessionStatus s) {
    status = s;
    notifyListeners();
  }
}
