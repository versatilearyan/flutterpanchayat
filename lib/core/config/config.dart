/// Public backend settings. Same values as the web app's lib/config.ts. Never put secrets here.
///
/// Override at build time without editing code:
///   flutter run --dart-define=BACKEND_URL=https://your-ngrok-url
library;

import 'package:flutter/foundation.dart';

const String defaultBackendUrl = 'https://api.panchayat.world/';

/// Backend origin with any trailing slash or /api/v1 removed (paths in the app already start with /api/v1).
String backendOrigin(String url) =>
    url.trim().replaceAll(RegExp(r'/+$'), '').replaceAll(RegExp(r'/api/v1$', caseSensitive: false), '');

const String _backendUrlSetting = String.fromEnvironment('BACKEND_URL', defaultValue: defaultBackendUrl);

/// The path on the web app's own server that forwards to the backend, exactly like the Next.js app's /backend rewrite.
/// The browser then calls its own origin, so the backend needs no CORS change. (tool/serve_web.py does this locally.)
const String apiProxyPath = '/backend';

/// On the web the browser calls the proxy; set USE_API_PROXY=false only when the backend allows this site's origin.
const bool _useProxy = bool.fromEnvironment('USE_API_PROXY', defaultValue: true);

/// Every API path is added to this, e.g. `$apiBaseUrl/api/v1/users/me`. Phones call the backend directly.
final String apiBaseUrl = kIsWeb && _useProxy ? '${Uri.base.origin}$apiProxyPath' : backendOrigin(_backendUrlSetting);

/// A picture or animation link to download. On the web, the backend's own files (/uploads/…) only allow the real
/// site's address, so they go through the same /backend proxy as API calls. Phones download them directly.
String mediaFetchUrl(String url) {
  if (!kIsWeb || !_useProxy) return url;
  final backend = backendOrigin(_backendUrlSetting);
  if (url.toLowerCase().startsWith('${backend.toLowerCase()}/')) return '${Uri.base.origin}$apiProxyPath${url.substring(backend.length)}';
  return url;
}

/// Sends `ngrok-skip-browser-warning: 1` (same as the web app) so an ngrok warning page never replaces an answer.
const bool sendNgrokHeader = bool.fromEnvironment('SEND_NGROK_HEADER', defaultValue: true);

/// The backend's STOMP WebSocket (private chat and voice-room chat), same default as the web app.
/// Testing the web build on this computer (tool/serve_web.py): the backend refuses live chat from a localhost page,
/// so it goes through the local proxy like the API calls. Phones and the real site connect directly.
final bool _localWeb = kIsWeb && _useProxy && (Uri.base.host == 'localhost' || Uri.base.host == '127.0.0.1');

final String chatWsUrl = const String.fromEnvironment('CHAT_WS_URL').isNotEmpty
    ? const String.fromEnvironment('CHAT_WS_URL')
    : _localWeb
        ? '${Uri.base.origin.replaceFirst(RegExp(r'^http', caseSensitive: false), 'ws')}$apiProxyPath/ws'
        : '${backendOrigin(defaultBackendUrl).replaceFirst(RegExp(r'^http', caseSensitive: false), 'ws')}/ws';

const String googleClientId = String.fromEnvironment(
  'GOOGLE_CLIENT_ID',
  defaultValue: '688204337983-ao5gnds2t1p6tq0qn5m9p53ttoo9t1mt.apps.googleusercontent.com',
);

/// Where the website's pages (/about, /privacy, /terms …) live. On the web it is this site; on a phone set
/// --dart-define=SITE_URL=https://your-site to point the phone somewhere else (panchayat.world by default).
final String siteUrl = const String.fromEnvironment('SITE_URL').isNotEmpty
    ? const String.fromEnvironment('SITE_URL').replaceAll(RegExp(r'/+$'), '')
    : (kIsWeb ? Uri.base.origin : 'https://panchayat.world');

/// The chess server (the web's NEXT_PUBLIC_CHESS_WS_URL). Override with --dart-define=CHESS_WS_URL=wss://….
const String chessWsUrl = String.fromEnvironment('CHESS_WS_URL', defaultValue: 'wss://panchayat.world/chess-ws');
