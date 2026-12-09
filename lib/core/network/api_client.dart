/// The one place the app talks to the network (Dio). Same rules as the web app's lib/api/client.ts:
///
/// - JSON in and out, with a timeout, and errors turned into [ApiError] with a message that is safe to show.
/// - Protected calls (auth: true) send `Authorization: Bearer <backend JWT>`. Public sign-in calls never send a token.
/// - The short access token is renewed with the refresh token before it runs out (POST /api/v1/auth/refresh).
/// - A 401 (or a 403 without forbiddenIsAccess) on a protected call renews once and tries again, then signs out.
/// - Reads, and writes with a requestId, are retried quietly up to 3 times when the server is busy (503) or slow.
///   Anything else (payments, coins, gifts without a requestId) is never sent twice.
/// - The same read already on its way is shared instead of being asked twice.
/// - Requests log in debug builds only, never with tokens or bodies.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:panchayat/core/config/config.dart';
import 'package:panchayat/core/config/app_version.dart';
import 'package:panchayat/core/storage/token_store.dart';

const _defaultTimeout = Duration(seconds: 15);
const _updateMessage =
    "We're doing a quick update behind the scenes — sorry for the interruption! Please try again in a minute or two. Thanks for your patience.";

enum ApiErrorCode { network, timeout, config, ngrokInterstitial, unauthorized, forbidden, http, cancelled }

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

/// What came back: status, headers we need, and the raw body text.
class _Reply {
  final int status;
  final String contentType;
  final int? retryAfter;
  final String text;
  const _Reply(this.status, this.contentType, this.retryAfter, this.text);
}

class Api {
  Api._();
  static final Api instance = Api._();

  final Dio _dio = _makeDio();
  final TokenStore _tokens = TokenStore.instance;

  static Dio _makeDio() {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      // Every status comes back as a reply; this client decides what is an error
      validateStatus: (_) => true,
      responseType: ResponseType.plain,
      followRedirects: true,
    ));
    if (kDebugMode) {
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (o, h) {
          debugPrint('→ ${o.method} ${o.uri.path}');
          h.next(o);
        },
        onResponse: (r, h) {
          debugPrint('← ${r.statusCode} ${r.requestOptions.method} ${r.requestOptions.uri.path}');
          h.next(r);
        },
      ));
    }
    return dio;
  }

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
        // Which app and version (admin panel > Play Store numbers); not on the web build, where it would need CORS
        if (!kIsWeb) 'X-Panchayat-App': 'android/$appVersion',
      };

  /// One request with a hard overall [timeout]; network failures become [ApiError].
  Future<_Reply> _raw(String method, String url, {Map<String, String>? headers, Object? data, required Duration timeout, CancelToken? cancel}) async {
    // Our own token: the overall timeout cancels it, and so does the caller's [cancel]
    final token = CancelToken();
    cancel?.whenCancel.then((_) => token.cancel('user'));
    final timer = Timer(timeout, () => token.cancel('timeout'));
    try {
      final r = await _dio.request<String>(
        url,
        data: data,
        cancelToken: token,
        options: Options(method: method, headers: headers, receiveTimeout: timeout, sendTimeout: data is FormData ? null : timeout),
      );
      return _Reply(
        r.statusCode ?? 0,
        r.headers.value('content-type') ?? '',
        int.tryParse(r.headers.value('retry-after') ?? '')?.let((n) => n > 0 ? n : null),
        r.data ?? '',
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) && (cancel?.isCancelled ?? false)) {
        throw ApiError('Cancelled.', 0, ApiErrorCode.cancelled);
      }
      if (CancelToken.isCancel(e) || e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.sendTimeout) {
        throw ApiError('The server is taking too long to answer. Try again.', 0, ApiErrorCode.timeout);
      }
      throw ApiError(_updateMessage, 0, ApiErrorCode.network);
    } catch (_) {
      throw ApiError(_updateMessage, 0, ApiErrorCode.network);
    } finally {
      timer.cancel();
    }
  }

  /* ---- Sessions: keep the short access token fresh with the refresh token ---- */

  Future<StoredToken?>? _refreshing;
  DateTime _refreshBlockedUntil = DateTime.fromMillisecondsSinceEpoch(0);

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
    _Reply res;
    try {
      res = await _raw('POST', '$apiBaseUrl/api/v1/auth/refresh',
          headers: {..._baseHeaders, 'Content-Type': 'application/json'}, data: jsonEncode({'refreshToken': now.refreshToken}), timeout: _defaultTimeout);
    } catch (_) {
      // Offline or server down: not a sign-out, the session may still be good
      throw ApiError(_updateMessage, 0, ApiErrorCode.network);
    }
    if (res.status == 401 || res.status == 400) {
      _tokens.clear();
      return null;
    }
    if (res.status == 403) {
      final body = _decode(res.text);
      final m = body is Map ? body['message'] : null;
      _suspensionNotice = m is String && m.isNotEmpty ? m : 'Your account is suspended.';
      _tokens.clear();
      onUnauthorized?.call('rejected');
      return null;
    }
    if (res.status == 429) {
      final seconds = res.retryAfter ?? 30;
      _refreshBlockedUntil = DateTime.now().add(Duration(seconds: seconds));
      throw ApiError('Too many attempts. Wait a little and try again.', 429, ApiErrorCode.http, retryAfterSeconds: seconds);
    }
    final data = _decode(res.text);
    if (res.status < 200 || res.status >= 300 || data is! Map || data['accessToken'] is! String || (data['accessToken'] as String).isEmpty) {
      throw ApiError('The server had a problem. Try again in a moment.', res.status, ApiErrorCode.http);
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
  /// [cancel]: cancel the request when the screen that asked for it goes away.
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Object? body,
    bool auth = false,
    Duration timeout = _defaultTimeout,
    bool forbiddenIsAccess = false,
    Map<String, String>? headers,
    List<UploadFile>? files,
    CancelToken? cancel,
  }) {
    final opts = _Opts(method, body, auth, timeout, forbiddenIsAccess, headers, files, cancel);
    if (method != 'GET' || body != null || headers != null || files != null || cancel != null) return _send(path, opts);
    final key = '${auth ? 1 : 0}|${forbiddenIsAccess ? 1 : 0}|${timeout.inMilliseconds}|$path';
    final running = _inFlightReads[key];
    if (running != null) return running;
    // A block body on purpose: `() => _inFlightReads.remove(key)` returns this same future, and whenComplete would
    // then wait for it forever.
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
      for (var attempt = 1; attempt <= 3 && _retrySafe(o) && _busyOrSlow(last) && !(o.cancel?.isCancelled ?? false); attempt++) {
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
    final cancel = CancelToken();
    final timer = Timer(timeout, () => cancel.cancel('timeout'));
    try {
      final r = await _dio.request<List<int>>(
        '$apiBaseUrl$path',
        cancelToken: cancel,
        options: Options(method: method, headers: {..._baseHeaders, ...token.authHeader}, responseType: ResponseType.bytes, receiveTimeout: timeout),
      );
      final status = r.statusCode ?? 0;
      if (status >= 200 && status < 300) return Uint8List.fromList(r.data ?? const []);
      throw ApiError(_friendly(status, ''), status, status == 401 ? ApiErrorCode.unauthorized : ApiErrorCode.http);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.connectionTimeout) {
        throw ApiError('The server is taking too long to answer. Try again.', 0, ApiErrorCode.timeout);
      }
      throw ApiError(_updateMessage, 0, ApiErrorCode.network);
    } finally {
      timer.cancel();
    }
  }

  /// A plain GET to another site (YouTube titles ...): no Panchayat headers or token. Returns decoded JSON or null.
  Future<dynamic> external(String url, {Duration timeout = const Duration(seconds: 8)}) async {
    final r = await _raw('GET', url, headers: const {'Accept': 'application/json'}, timeout: timeout);
    if (r.status < 200 || r.status >= 300) throw ApiError(_friendly(r.status, ''), r.status, ApiErrorCode.http);
    return r.text.isEmpty ? null : _decode(r.text);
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

    Object? data;
    if (isForm) {
      final form = FormData();
      for (final f in o.files!) {
        form.files.add(MapEntry(f.field, MultipartFile.fromBytes(f.bytes, filename: f.filename)));
      }
      if (o.body is Map) (o.body as Map).forEach((k, v) => form.fields.add(MapEntry('$k', '$v')));
      data = form;
    } else if (o.body != null) {
      data = jsonEncode(o.body);
    }

    final res = await _raw(o.method, '$apiBaseUrl$path', headers: headers, data: data, timeout: o.timeout, cancel: o.cancel);

    if (res.contentType.contains('text/html') && RegExp('ngrok', caseSensitive: false).hasMatch(res.text)) {
      throw ApiError('The server tunnel showed its warning page instead of answering.', res.status, ApiErrorCode.ngrokInterstitial);
    }
    final body = res.text.isEmpty ? null : _decode(res.text);
    if (res.status >= 200 && res.status < 300) return body;

    final err = _readError(body);
    if (res.status == 403 && body is Map && body['error'] == 'ACCOUNT_SUSPENDED') {
      _suspensionNotice = err.message.isNotEmpty ? err.message : 'Your account is suspended.';
      _tokens.clear();
      onUnauthorized?.call('rejected');
      throw ApiError(_suspensionNotice!, 403, ApiErrorCode.forbidden, fields: err.fields);
    }
    if (o.auth && (res.status == 401 || (res.status == 403 && !o.forbiddenIsAccess))) {
      if (!retried && _tokens.read()?.refreshToken != null) throw _RetryWithNewToken();
      // 403 with a token that was just renewed is "you can't do this", never a dead session. Only 401 ends it.
      if (res.status == 403) throw ApiError(_friendly(403, err.message), 403, ApiErrorCode.forbidden, fields: err.fields);
      onUnauthorized?.call('rejected');
      throw ApiError('Your session has ended. Please sign in again.', res.status, ApiErrorCode.unauthorized, fields: err.fields);
    }
    throw ApiError(
      _friendly(res.status, err.message),
      res.status,
      res.status == 401
          ? ApiErrorCode.unauthorized
          : res.status == 403
              ? ApiErrorCode.forbidden
              : ApiErrorCode.http,
      fields: err.fields,
      retryAfterSeconds: res.status == 429 || res.status == 503 ? res.retryAfter : null,
    );
  }
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

class _Opts {
  final String method;
  final Object? body;
  final bool auth;
  final Duration timeout;
  final bool forbiddenIsAccess;
  final Map<String, String>? headers;
  final List<UploadFile>? files;
  final CancelToken? cancel;
  _Opts(this.method, this.body, this.auth, this.timeout, this.forbiddenIsAccess, this.headers, this.files, this.cancel);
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
  if (s == null) return null;
  if (RegExp(r'^https://', caseSensitive: false).hasMatch(s)) return s;
  return _sitePicture(s);
}

/// A picture the website itself ships (the name frames: /frames/royal-name.webp), on the website's address.
String? _sitePicture(String u) => RegExp(r'^/frames/[\w.-]+$').hasMatch(u) ? '$siteUrl$u' : null;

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
  return _sitePicture(u);
}
