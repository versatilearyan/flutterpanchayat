/// Private names you give people ("Change name" in the ⋯ menu on their profile; lib/app/remarks.ts). Only you see
/// them: in rooms (seats, chat), in your chats, and when you @tag them (by this name or their own).
/// GET /api/v1/remarks · PUT /api/v1/remarks/{userId} { name } (blank removes it).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/authentication/state/session.dart';

abstract final class Remarks {
  static const max = 24;

  static Map<String, String> _names = const {};
  static String? _loadedFor;

  /// Bumped when the names change, so screens showing names redraw.
  static final version = ValueNotifier<int>(0);

  /// The name you gave this user (numeric id), or null.
  static String? of(String? userId) => userId == null ? null : _names[userId];

  static Map<String, String> get all => _names;

  /// Loads your names after sign-in (again for another account), and clears them on sign-out.
  static void watch(Session session) {
    void check() {
      final id = session.status == SessionStatus.signedIn ? session.profile?.id : null;
      if (id == null) {
        if (session.status == SessionStatus.signedOut && _names.isNotEmpty) {
          _loadedFor = null;
          _names = const {};
          version.value++;
        }
        return;
      }
      if (_loadedFor == id) return;
      _loadedFor = id;
      unawaited(_load(id));
    }

    session.addListener(check);
    check();
  }

  static Future<void> _load(String account) async {
    try {
      final d = await Api.instance.call('/api/v1/remarks', auth: true);
      if (_loadedFor != account || d is! Map) return;
      _names = {
        for (final e in d.entries)
          if (e.value is String && (e.value as String).trim().isNotEmpty) '${e.key}': e.value as String,
      };
      version.value++;
    } catch (_) {
      _loadedFor = null; // tried again on the next change
    }
  }

  /// Saves (blank removes) the name you give someone; returns what was saved.
  static Future<String> save(String userId, String name) async {
    final clean = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    await Api.instance.call('/api/v1/remarks/${Uri.encodeComponent(userId)}', method: 'PUT', auth: true, body: {'name': clean});
    final next = Map<String, String>.of(_names);
    if (clean.isEmpty) {
      next.remove(userId);
    } else {
      next[userId] = clean;
    }
    _names = next;
    version.value++;
    return clean;
  }
}
