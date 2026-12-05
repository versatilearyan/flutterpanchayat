/// The one place the app talks to the Panchayat backend. A line-by-line port of the web app's lib/api/client.ts:
///
/// - JSON in and out, with a timeout, and errors turned into [ApiError] with a message that is safe to show.
/// - Protected calls (auth: true) send `Authorization: Bearer <backend JWT>`. Public sign-in calls never send a token.
/// - The short access token is renewed with the refresh token before it runs out (POST /api/v1/auth/refresh).
/// - A 401 (or a 403 without forbiddenIsAccess) on a protected call renews once and tries again, then signs out.
/// - Reads, and writes with a requestId, are retried quietly up to 3 times when the server is busy (503) or slow.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../auth/token_store.dart';
import '../config.dart';

const _defaultTimeout = Duration(seconds: 15);
const _updateMessage =
    "We're doing a quick update behind the scenes — sorry for the interruption! Please try again in a minute or two. Thanks for your patience.";

enum ApiErrorCode { network, timeout, config, ngrokInterstitial, unauthorized, forbidden, http }

class ApiError implements Exception {
  final String message;

  /// HTTP status, or 0 when the request never got an answer.
  final int status;
  final ApiErrorCode code;

  /// Field → message, when the backend sent validation errors.
  final Map<String, String> fields;

  /// From a 429's Retry-After header: don't try again for this long.
  final int? retryAfterSeconds;

  ApiError(this.message, this.status, this.code, {this.fields = const {}, this.retryAfterSeconds});

  @override
  String toString() => message;
}

/// A file part for multipart uploads (covers, avatars, backgrounds).
class UploadFile {
  final String field;
  final List<int> bytes;
  final String filename;
  UploadFile(this.field, this.bytes, this.filename);
}

class _RetryWithNewToken implements Exception {}

class Api {
  Api._();
  static final Api instance = Api._();

  final http.Client _http = http.Client();
  final TokenStore _tokens = TokenStore.instance;

  /// The session store registers sign-out here. "expired" or "rejected".
  void Function(String reason)? onUnauthorized;

  String? _suspensionNotice;

  /// Set when the server says this account is banned or suspended, so the sign-out can tell the person why.
  String? takeSuspensionNotice() {
    final n = _suspensionNotice;
    _suspensionNotice = null;
    return n;
  }

  Map<String, String> get _baseHeaders => {
        'Accept': 'application/json',
        if (sendNgrokHeader) 'ngrok-skip-browser-warning': '1',
      };

  /* ---- Sessions: keep the short access token fresh with the refresh token ---- */

  Future<StoredToken?>? _refreshing;
  DateTime _refreshBlockedUntil = DateTime.fromMillisecondsSinceEpoch(0);

  int? _retryAfterOf(http.BaseResponse res) {
    final n = int.tryParse(res.headers['retry-after'] ?? '');
    return n != null && n > 0 ? n : null;
  }

  Future<StoredToken?> _callRefresh(StoredToken stale) async {
    final now = _tokens.read();
    if (now == null) return null;
    if (now.accessToken != stale.accessToken && isFresh(now)) return now;
    if (now.refreshToken == null) {
      _tokens.clear();
      return null;
    }
    final wait = _refreshBlockedUntil.difference(DateTime.now());
    if (wait > Duration.zero) {
      throw ApiError('Too many attempts. Wait a little and try again.', 429, ApiErrorCode.http,
          retryAfterSeconds: (wait.inMilliseconds / 1000).ceil());
    }
    http.Response res;
    try {
      res = await _http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/refresh'),
        headers: {..._baseHeaders, 'Content-Type': 'application/json'},
        body: jsonEncode({'refreshToken': now.refreshToken}),
      ).timeout(_defaultTimeout);
    } catch (_) {
      // Offline or server down: not a sign-out, the session may still be good
      throw ApiError(_updateMessage, 0, ApiErrorCode.network);
    }
    if (res.statusCode == 401 || res.statusCode == 400) {
      _tokens.clear();
      return null;
    }
    if (res.statusCode == 403) {
      final body = _decode(res.body);
      final m = body is Map ? body['message'] : null;
      _suspensionNotice = m is String && m.isNotEmpty ? m : 'Your account is suspended.';
      _tokens.clear();
      onUnauthorized?.call('rejected');
      return null;
    }
    if (res.statusCode == 429) {
      final seconds = _retryAfterOf(res) ?? 30;
      _refreshBlockedUntil = DateTime.now().add(Duration(seconds: seconds));
      throw ApiError('Too many attempts. Wait a little and try again.', 429, ApiErrorCode.http, retryAfterSeconds: seconds);
    }
    final data = _decode(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300 || data is! Map || data['accessToken'] is! String || (data['accessToken'] as String).isEmpty) {
      throw ApiError('The server had a problem. Try again in a moment.', res.statusCode, ApiErrorCode.http);
    }
    _tokens.save(
      data['accessToken'] as String,
      tokenType: data['tokenType'] is String ? data['tokenType'] as String : 'Bearer',
      refreshToken: data['refreshToken'] is String ? data['refreshToken'] as String : now.refreshToken,
    );
    return _tokens.read();
  }

  /// The access token to send, renewed first when it has under a minute left (or always, with [force]).
  /// null = signed out. Only one refresh runs at a time (each refresh token works once).
  Future<StoredToken?> freshToken({bool force = false}) async {
    final t = _tokens.read();
    if (t == null) return null;
    if (!force && isFresh(t)) return t;
    if (t.refreshToken == null) return isFresh(t, Duration.zero) ? t : null;
    _refreshing ??= _callRefresh(t).whenComplete(() => _refreshing = null);
    if (force) return _refreshing;
    try {
      return await _refreshing;
    } catch (e) {
      // Couldn't renew yet (offline, or told to wait), but the token still works: carry on with it
      if (isFresh(t, Duration.zero)) return t;
      rethrow;
    }
  }

  /* ---- Requests ---- */

  /// The same read already on its way: share its answer instead of asking twice.
  final Map<String, Future<dynamic>> _inFlightReads = {};

  /// Calls the backend. [path] starts with /api/v1. Returns the decoded JSON (Map, List, String, num, bool or null).
  ///
  /// [forbiddenIsAccess]: treat 403 as "you can't do this" (a private room ...) instead of a dead session.
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Object? body,
    bool auth = false,
    Duration timeout = _defaultTimeout,
    bool forbiddenIsAccess = false,
    Map<String, String>? headers,
    List<UploadFile>? files,
  }) {
    final opts = _Opts(method, body, auth, timeout, forbiddenIsAccess, headers, files);
    if (method != 'GET' || body != null || headers != null || files != null) return _send(path, opts);
    final key = '${auth ? 1 : 0}|${forbiddenIsAccess ? 1 : 0}|${timeout.inMilliseconds}|$path';
    final running = _inFlightReads[key];
    if (running != null) return running;
    // A block body on purpose: `() => _inFlightReads.remove(key)` returns this same future, and whenComplete would
    // then wait for it forever (every shared read, /users/me included, never finished).
    final c = _send(path, opts).whenComplete(() {
      _inFlightReads.remove(key);
    });
    _inFlightReads[key] = c;
    return c;
  }

  /// Safe to send twice: a read, or a write the server de-duplicates by its requestId (gifts, purchases ...).
  bool _retrySafe(_Opts o) => o.method == 'GET' || (o.body is Map && (o.body as Map).containsKey('requestId'));

  bool _busyOrSlow(Object e) => e is ApiError && (e.status == 503 || e.code == ApiErrorCode.timeout);

  Future<dynamic> _send(String path, _Opts o) async {
    try {
      return await _sendOnce(path, o);
    } catch (e) {
      Object last = e;
      for (var attempt = 1; attempt <= 3 && _retrySafe(o) && _busyOrSlow(last); attempt++) {
        final wait = last is ApiError && last.retryAfterSeconds != null ? last.retryAfterSeconds! : attempt;
        await Future<void>.delayed(Duration(seconds: wait.clamp(1, 5)));
        try {
          return await _sendOnce(path, o);
        } catch (again) {
          last = again;
        }
      }
      if (last is Exception || last is Error) throw last;
      throw ApiError(_updateMessage, 0, ApiErrorCode.network);
    }
  }

  Future<dynamic> _sendOnce(String path, _Opts o) async {
    try {
      return await _request(path, o);
    } on _RetryWithNewToken {
      // The server didn't accept a token we thought was good: renew it once and try again
      final t = await freshToken(force: true);
      if (t != null) return _request(path, o, retried: true);
      onUnauthorized?.call('rejected');
      throw ApiError('Your session has ended. Please sign in again.', 401, ApiErrorCode.unauthorized);
    }
  }

  /// Raw bytes from a protected endpoint (chat photos, View Once). [method] is GET or POST. Throws ApiError with the status.
  Future<Uint8List> bytes(String path, {String method = 'GET', Duration timeout = const Duration(seconds: 30)}) async {
    final token = await freshToken();
    if (token == null) {
      onUnauthorized?.call('expired');
      throw ApiError('Your session has ended. Please sign in again.', 401, ApiErrorCode.unauthorized);
    }
    final req = http.Request(method, Uri.parse('$apiBaseUrl$path'))..headers.addAll({..._baseHeaders, ...token.authHeader});
    http.Response res;
    try {
      res = await _http.send(req).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      throw ApiError('The server is taking too long to answer. Try again.', 0, ApiErrorCode.timeout);
    } catch (_) {
      throw ApiError(_updateMessage, 0, ApiErrorCode.network);
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return res.bodyBytes;
    throw ApiError(_friendly(res.statusCode, ''), res.statusCode, res.statusCode == 401 ? ApiErrorCode.unauthorized : ApiErrorCode.http);
  }

  Future<dynamic> _request(String path, _Opts o, {bool retried = false}) async {
    if (apiBaseUrl.isEmpty) {
      throw ApiError("The app isn't connected to a server yet. Set BACKEND_URL.", 0, ApiErrorCode.config);
    }
    final headers = <String, String>{..._baseHeaders};
    final isForm = o.files != null;
    if (o.body != null && !isForm) headers['Content-Type'] = 'application/json';
    if (o.headers != null) headers.addAll(o.headers!);
    if (o.auth) {
      final token = await freshToken();
      if (token == null) {
        onUnauthorized?.call('expired');
        throw ApiError('Your session has ended. Please sign in again.', 401, ApiErrorCode.unauthorized);
      }
      headers.addAll(token.authHeader);
    }

    final uri = Uri.parse('$apiBaseUrl$path');
    http.Response res;
    try {
      if (isForm) {
        final req = http.MultipartRequest(o.method, uri)..headers.addAll(headers);
        for (final f in o.files!) {
          req.files.add(http.MultipartFile.fromBytes(f.field, f.bytes, filename: f.filename));
        }
        if (o.body is Map) {
          (o.body as Map).forEach((k, v) => req.fields['$k'] = '$v');
        }
        res = await _http.send(req).then(http.Response.fromStream).timeout(o.timeout); // the whole answer, body included
      } else {
        final req = http.Request(o.method, uri)..headers.addAll(headers);
        if (o.body != null) req.body = jsonEncode(o.body);
        res = await _http.send(req).then(http.Response.fromStream).timeout(o.timeout); // the whole answer, body included
      }
    } on TimeoutException {
      throw ApiError('The server is taking too long to answer. Try again.', 0, ApiErrorCode.timeout);
    } catch (_) {
      throw ApiError(_updateMessage, 0, ApiErrorCode.network);
    }

    final type = res.headers['content-type'] ?? '';
    final text = res.body;
    if (type.contains('text/html') && RegExp('ngrok', caseSensitive: false).hasMatch(text)) {
      throw ApiError('The server tunnel showed its warning page instead of answering.', res.statusCode, ApiErrorCode.ngrokInterstitial);
    }
    final data = text.isEmpty ? null : _decode(text);
    if (res.statusCode >= 200 && res.statusCode < 300) return data;

    final err = _readError(data);
    if (res.statusCode == 403 && data is Map && data['error'] == 'ACCOUNT_SUSPENDED') {
      _suspensionNotice = err.message.isNotEmpty ? err.message : 'Your account is suspended.';
      _tokens.clear();
      onUnauthorized?.call('rejected');
      throw ApiError(_suspensionNotice!, 403, ApiErrorCode.forbidden, fields: err.fields);
    }
    if (o.auth && (res.statusCode == 401 || (res.statusCode == 403 && !o.forbiddenIsAccess))) {
      if (!retried && _tokens.read()?.refreshToken != null) throw _RetryWithNewToken();
      // 403 with a token that was just renewed is "you can't do this", never a dead session. Only 401 ends it.
      if (res.statusCode == 403) throw ApiError(_friendly(403, err.message), 403, ApiErrorCode.forbidden, fields: err.fields);
      onUnauthorized?.call('rejected');
      throw ApiError('Your session has ended. Please sign in again.', res.statusCode, ApiErrorCode.unauthorized, fields: err.fields);
    }
    throw ApiError(
      _friendly(res.statusCode, err.message),
      res.statusCode,
      res.statusCode == 401
          ? ApiErrorCode.unauthorized
          : res.statusCode == 403
              ? ApiErrorCode.forbidden
              : ApiErrorCode.http,
      fields: err.fields,
      retryAfterSeconds: res.statusCode == 429 || res.statusCode == 503 ? _retryAfterOf(res) : null,
    );
  }
}

class _Opts {
  final String method;
  final Object? body;
  final bool auth;
  final Duration timeout;
  final bool forbiddenIsAccess;
  final Map<String, String>? headers;
  final List<UploadFile>? files;
  _Opts(this.method, this.body, this.auth, this.timeout, this.forbiddenIsAccess, this.headers, this.files);
}

dynamic _decode(String text) {
  try {
    return jsonDecode(text);
  } catch (_) {
    return null;
  }
}

/// Pull a message and field errors out of the common Spring Boot error shapes.
({String message, Map<String, String> fields}) _readError(dynamic data) {
  final fields = <String, String>{};
  if (data is! Map) return (message: '', fields: fields);
  final errs = data['errors'] ?? data['fieldErrors'];
  if (errs is List) {
    for (final e in errs) {
      if (e is Map) {
        final f = e['field'] is String ? e['field'] as String : '';
        final m = e['defaultMessage'] is String ? e['defaultMessage'] as String : (e['message'] is String ? e['message'] as String : '');
        if (f.isNotEmpty && m.isNotEmpty) fields[f] = m;
      }
    }
  } else if (errs is Map) {
    errs.forEach((k, v) {
      if (v is String) fields['$k'] = v;
    });
  }
  String? raw;
  for (final v in [data['message'], data['error_description'], data['detail'], data['error']]) {
    if (v is String && v.trim().isNotEmpty) {
      raw = v;
      break;
    }
  }
  return (message: raw ?? (fields.values.isNotEmpty ? fields.values.first : ''), fields: fields);
}

/// Show the backend's own message for client errors, but never anything that looks internal.
String _friendly(int status, String message) {
  final internal = message.isEmpty ||
      message.length > 160 ||
      RegExp(r'exception|stack|sql|jdbc|hibernate|smtp|at [\w.$]+\(|org\.|java\.', caseSensitive: false).hasMatch(message);
  if (status >= 500) return _updateMessage;
  if (status == 413) return 'That file is too large for the server. Choose a smaller file.';
  if (status == 415) return "The server doesn't accept that file type. Use a JPG, PNG or WebP image.";
  if (status == 429) return internal ? 'Too many attempts. Wait a little and try again.' : message;
  if (internal) return status == 404 ? "That service isn't available right now." : "That didn't work. Check your details and try again.";
  return message;
}

/* ---- Small readers shared by the API modules (same as the web app's str/num/list helpers) ---- */

String? str(dynamic v) {
  if (v is String && v.trim().isNotEmpty) return v.trim();
  if (v is num && v.isFinite) return v is int ? '$v' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');
  return null;
}

num? numOf(dynamic v) {
  if (v is num && v.isFinite) return v;
  if (v is String) return num.tryParse(v.trim());
  return null;
}

Map<String, dynamic>? obj(dynamic v) => v is Map ? v.cast<String, dynamic>() : null;

/// A list answer, also when the backend wraps it as {content: [...]}, {data: [...]} or {items: [...]}.
List<dynamic> listOf(dynamic v) {
  if (v is List) return v;
  if (v is Map) {
    for (final k in ['content', 'data', 'items', 'rooms', 'results']) {
      if (v[k] is List) return v[k] as List;
    }
  }
  return const [];
}

/// Only real https web addresses are used as pictures.
String? httpsUrl(dynamic v) {
  final s = str(v);
  return s != null && RegExp(r'^https://', caseSensitive: false).hasMatch(s) ? s : null;
}

dynamic firstOf(Map r, List<String> keys) {
  for (final k in keys) {
    if (r[k] != null) return r[k];
  }
  return null;
}

/// A picture address from the backend: https, or an /uploads/ path on the backend (lib/api/rewards.ts mediaSrc).
String? mediaSrc(dynamic v) {
  final u = str(v);
  if (u == null) return null;
  if (RegExp(r'^https://', caseSensitive: false).hasMatch(u)) return u;
  if (u.startsWith('/uploads/')) return '$apiBaseUrl$u';
  return null;
}
