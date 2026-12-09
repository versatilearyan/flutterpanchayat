/// One shared STOMP connection for the whole app (private chat, notices, voice-room chat), the same as the web app's
/// lib/realtime/stomp.ts.
///
/// - The signed-in user's JWT goes in the STOMP CONNECT frame (never in the URL, never logged).
/// - Connects only while something is subscribed. Subscriptions are counted here, so screens can subscribe freely.
/// - Reconnects after a drop with capped backoff (1 s, 2 s, 4 s … 30 s, plus jitter). An auth refusal stops retrying
///   until the token changes.
library;

import 'dart:async';

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/storage/token_store.dart';
import 'package:panchayat/core/config/config.dart';

enum StompStatus { idle, connecting, connected, reconnecting, authFailed }

class _Entry {
  final String dest;
  final void Function(dynamic body) cb;
  StompUnsubscribe? sub;
  _Entry(this.dest, this.cb);
}

final _authRefusal = RegExp(r'unauthori[sz]ed|forbidden|access.?denied|authenticat|\b40[13]\b|jwt|token', caseSensitive: false);

class Realtime {
  Realtime._();
  static final Realtime instance = Realtime._();

  final Map<int, _Entry> _subs = {};
  int _nextId = 1;
  StompClient? _client;
  int _attempts = 0;
  Timer? _retry;
  Timer? _idle;
  String? _refusedToken;

  /// The connection's state, for "Connecting…" lines.
  final ValueNotifier<StompStatus> status = ValueNotifier(StompStatus.idle);

  bool get connected => _client?.connected ?? false;

  void _attach(_Entry e) {
    final c = _client;
    if (c == null || !c.connected || e.sub != null) return;
    e.sub = c.subscribe(
      destination: e.dest,
      callback: (frame) {
        final text = frame.body;
        if (text == null || text.isEmpty) return e.cb(null);
        dynamic body;
        try {
          body = jsonDecode(text);
        } catch (_) {
          return; // not JSON: ignored, and never logged (it may be a private message)
        }
        e.cb(body);
      },
    );
  }

  void _stop() {
    _retry?.cancel();
    _retry = null;
    final c = _client;
    _client = null;
    for (final e in _subs.values) {
      e.sub = null;
    }
    try {
      c?.deactivate();
    } catch (_) {}
  }

  void _scheduleRetry() {
    if (_retry != null || _subs.isEmpty) return;
    final delay = min(30000, 1000 * pow(2, _attempts).toInt()) + Random().nextInt(8000);
    _attempts++;
    status.value = StompStatus.reconnecting;
    _retry = Timer(Duration(milliseconds: delay), () {
      _retry = null;
      _ensure();
    });
  }

  Future<void> _ensure() async {
    if (_subs.isEmpty || _client != null) return;
    var t = TokenStore.instance.read();
    if (t == null) {
      status.value = StompStatus.idle;
      return;
    }
    if (_refusedToken == t.accessToken) {
      status.value = StompStatus.authFailed;
      return;
    }
    // Renew an expiring access token first, so a reconnect after a long time still signs in
    try {
      t = await Api.instance.freshToken() ?? t;
    } catch (_) {}
    if (_subs.isEmpty || _client != null) return;
    final token = t!;
    late final StompClient c;
    c = StompClient(
      config: StompConfig(
        url: chatWsUrl,
        reconnectDelay: Duration.zero, // retries are handled here
        heartbeatIncoming: const Duration(seconds: 20),
        heartbeatOutgoing: const Duration(seconds: 20),
        stompConnectHeaders: token.authHeader,
        onConnect: (_) {
          if (_client != c) return;
          _attempts = 0;
          status.value = StompStatus.connected;
          for (final e in _subs.values) {
            e.sub = null;
            _attach(e);
          }
        },
        onStompError: (frame) {
          if (_client != c) return;
          final msg = '${frame.headers['message'] ?? ''} ${frame.body ?? ''}';
          if (_authRefusal.hasMatch(msg)) {
            _refusedToken = TokenStore.instance.read()?.accessToken ?? token.accessToken;
            _stop();
            status.value = StompStatus.authFailed;
          }
        },
        onWebSocketError: (_) => _dropped(c),
        onWebSocketDone: () => _dropped(c),
      ),
    );
    _client = c;
    status.value = _attempts > 0 ? StompStatus.reconnecting : StompStatus.connecting;
    c.activate();
  }

  void _dropped(StompClient c) {
    if (_client != c) return;
    _client = null;
    for (final e in _subs.values) {
      e.sub = null;
    }
    // The socket is already gone: closing it politely throws (StompBadStateException), which would surface as an
    // uncaught error. Nothing to clean up then, so ignore it.
    try {
      c.deactivate();
    } catch (_) {}
    _scheduleRetry();
  }

  /// Listen on a destination. The callback gets each message's JSON body. Returns the function that stops listening.
  VoidCallback subscribe(String dest, void Function(dynamic body) cb) {
    _idle?.cancel();
    _idle = null;
    final id = _nextId++;
    final e = _Entry(dest, cb);
    _subs[id] = e;
    if (connected) {
      _attach(e);
    } else {
      _ensure();
    }
    return () {
      final cur = _subs.remove(id);
      if (cur == null) return;
      try {
        cur.sub?.call();
      } catch (_) {}
      if (_subs.isEmpty && _idle == null) {
        _idle = Timer(const Duration(milliseconds: 1500), () {
          _idle = null;
          if (_subs.isEmpty) {
            _stop();
            _attempts = 0;
            status.value = StompStatus.idle;
          }
        });
      }
    };
  }

  /// Send a JSON body to an /app/... destination. Throws when not connected.
  void publish(String dest, Object? body) {
    final c = _client;
    if (c == null || !c.connected) throw StateError('Not connected to chat right now. Try again in a moment.');
    c.send(destination: dest, body: jsonEncode(body), headers: {'content-type': 'application/json'});
  }

  /// The app is in front again: a waiting reconnect happens now instead of after its pause.
  void nudge() {
    if (_retry == null) return;
    _retry!.cancel();
    _retry = null;
    _attempts = 0;
    _ensure();
  }

  /// Drop the connection and forget any auth refusal (sign-out, or a new sign-in).
  void reset() {
    _refusedToken = null;
    _attempts = 0;
    _stop();
    status.value = StompStatus.idle;
    _ensure();
  }
}
