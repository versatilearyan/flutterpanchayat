/// Who is signed in, their profile and coins. Screens listen to this (ChangeNotifier).
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:panchayat/features/authentication/data/auth_api.dart' as auth;
import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/profile/data/users_api.dart';
import 'package:panchayat/features/market/data/wallet_api.dart';
import 'package:panchayat/core/storage/token_store.dart';

enum SessionStatus { loading, signedOut, needsProfile, signedIn }

/// The one session for the app (Riverpod). Started in main().
final sessionProvider = ChangeNotifierProvider<Session>((ref) => Session());

/// Gives every screen the session (who is signed in, profile, coins) through the widget tree, for screens not yet
/// moved to Riverpod. It is the same object as [sessionProvider].
class SessionScope extends InheritedNotifier<Session> {
  const SessionScope({super.key, required Session session, required super.child}) : super(notifier: session);

  static Session of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SessionScope>()!.notifier!;

  /// The session without listening for changes (for button handlers).
  static Session read(BuildContext context) => context.getInheritedWidgetOfExactType<SessionScope>()!.notifier!;
}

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
    // Signed in before: open the app at once and load the profile behind it (no waiting screen). A dead login
    // signs out when the server says so; an unfinished profile goes to Complete profile.
    _set(SessionStatus.signedIn);
    await refresh();
  }

  /// Reloads the profile and coin balance from the backend.
  Future<void> refresh() async {
    try {
      final p = await getMyProfile();
      profile = p;
      if (status == SessionStatus.loading || status == SessionStatus.signedOut || status == SessionStatus.needsProfile || p.profileCompleted == false) {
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

  /// A balance the server pushed (live wallet): shown everywhere at once.
  void setCoins(int c) {
    if (coins == c) return;
    coins = c;
    notifyListeners();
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
