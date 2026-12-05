/// A stable id for this device, sent on the sign-in calls as X-Device-Id (same header as the web app).
///
/// The web app also sends X-Device-Fp, a browser fingerprint. Phones don't have the same browser signals, so this
/// sends a hash of what Flutter can see about the platform instead. The backend treats both as hints only.
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'panchayat-device-id';

String? _cachedId;

Future<String> deviceId() async {
  if (_cachedId != null) return _cachedId!;
  final prefs = await SharedPreferences.getInstance();
  var id = prefs.getString(_key);
  if (id == null || id.length < 16) {
    final r = Random.secure();
    id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await prefs.setString(_key, id);
  }
  _cachedId = id;
  return id;
}

String _fingerprint() {
  final parts = [defaultTargetPlatform.name, kIsWeb ? 'web' : 'app', PlatformDispatcher.instance.locale.toLanguageTag()];
  // A short, non-reversible summary (not a security check)
  final bytes = utf8.encode(parts.join('||'));
  var h = 0x811c9dc5;
  for (final b in bytes) {
    h ^= b;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// Headers for the sign-in and sign-up calls.
Future<Map<String, String>> deviceHeaders() async => {'X-Device-Id': await deviceId(), 'X-Device-Fp': _fingerprint()};
