/// The backend-issued JWT, kept on the device (same rules as the web app's lib/auth/token.ts).
///
/// Sign-in returns a short access token and a refresh token. The access token is swapped for a new pair before it
/// runs out (ApiClient.freshToken), so people stay signed in. Never log either token.
library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokenKey = 'panchayat-auth-token-v1';

class StoredToken {
  final String accessToken;
  final String tokenType;
  final String? refreshToken;
  const StoredToken({required this.accessToken, this.tokenType = 'Bearer', this.refreshToken});

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'tokenType': tokenType,
        if (refreshToken != null) 'refreshToken': refreshToken,
      };

  /// `Authorization: Bearer <token>`, with the scheme tidied the same way as the web app.
  Map<String, String> get authHeader {
    final scheme = tokenType.toLowerCase() == 'bearer' || tokenType.isEmpty ? 'Bearer' : tokenType;
    return {'Authorization': '$scheme $accessToken'};
  }
}

/// Seconds since epoch from the JWT's `exp`, or null if it has none or can't be read. Not a signature check.
int? _expiryOf(String jwt) {
  try {
    final parts = jwt.split('.');
    if (parts.length < 2) return null;
    final json = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    final exp = json is Map ? json['exp'] : null;
    return exp is num ? exp.toInt() : null;
  } catch (_) {
    return null;
  }
}

/// Whether this access token still has more than [slack] left.
bool isFresh(StoredToken t, [Duration slack = const Duration(seconds: 60)]) {
  final exp = _expiryOf(t.accessToken);
  return exp == null || exp * 1000 > DateTime.now().add(slack).millisecondsSinceEpoch;
}

/// Kept in the phone's encrypted storage (Android Keystore / iOS Keychain). Reads come from a copy in memory, so they
/// are instant; writes go to the secure store in the background.
class TokenStore {
  TokenStore._();
  static final TokenStore instance = TokenStore._();

  static const _secure = FlutterSecureStorage();
  StoredToken? _cached;

  Future<void> init() async {
    String? raw;
    try {
      raw = await _secure.read(key: _tokenKey);
    } catch (_) {
      // The keystore can fail after a backup restore to a new phone: start signed out rather than crash
      raw = null;
    }
    if (raw == null) {
      // Older builds kept the session in plain SharedPreferences: move it over once, then remove the plain copy
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(_tokenKey);
      if (legacy != null) {
        raw = legacy;
        try {
          await _secure.write(key: _tokenKey, value: legacy);
        } catch (_) {}
        await prefs.remove(_tokenKey);
      }
    }
    _cached = _load(raw);
  }

  StoredToken? _load(String? raw) {
    try {
      if (raw == null) return null;
      final m = jsonDecode(raw);
      if (m is! Map || m['accessToken'] is! String || (m['accessToken'] as String).isEmpty) return null;
      final t = StoredToken(
        accessToken: m['accessToken'] as String,
        tokenType: m['tokenType'] is String ? m['tokenType'] as String : 'Bearer',
        refreshToken: m['refreshToken'] is String ? m['refreshToken'] as String : null,
      );
      // No refresh token (signed in before sessions existed): 30 seconds of slack so it doesn't expire mid-request
      if (t.refreshToken == null && !isFresh(t, const Duration(seconds: 30))) {
        clear();
        return null;
      }
      return t;
    } catch (_) {
      return null;
    }
  }

  /// The stored session, or null when signed out ("am I signed in?"). For a request use ApiClient.freshToken().
  StoredToken? read() => _cached;

  void save(String accessToken, {String? tokenType, String? refreshToken}) {
    final t = StoredToken(
      accessToken: accessToken,
      tokenType: (tokenType == null || tokenType.isEmpty) ? 'Bearer' : tokenType,
      refreshToken: refreshToken,
    );
    _cached = t;
    _secure.write(key: _tokenKey, value: jsonEncode(t.toJson())).catchError((Object _) {});
  }

  void clear() {
    _cached = null;
    _secure.delete(key: _tokenKey).catchError((Object _) {});
  }
}
