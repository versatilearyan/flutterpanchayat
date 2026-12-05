/// A game that lives only on the website (Gaddaar: a 3D game of about 5,000 lines on the web), opened inside the
/// app. The website is signed in with this app's session (access token only, so the app's own refresh token is
/// never shared or rotated by the page).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../api/client.dart';
import '../../main.dart';

const String websiteUrl = String.fromEnvironment('WEBSITE_URL', defaultValue: 'https://panchayat.world');

class WebGameScreen extends StatefulWidget {
  final String title;
  const WebGameScreen({super.key, required this.title});
  @override
  State<WebGameScreen> createState() => _WebGameScreenState();
}

class _WebGameScreenState extends State<WebGameScreen> {
  late final WebViewController _web;
  int _progress = 0;
  bool _signedIn = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF120A1E))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
        onPageFinished: (_) => _signIn(),
      ))
      ..loadRequest(Uri.parse(websiteUrl));
  }

  /// Puts the app's session in the website's storage (same key and shape as the web's lib/auth/token.ts), then
  /// reloads once so the website opens signed in.
  Future<void> _signIn() async {
    if (_signedIn) return;
    _signedIn = true;
    final t = await Api.instance.freshToken();
    if (t == null) return;
    final data = jsonEncode({'accessToken': t.accessToken, 'tokenType': t.tokenType});
    if (!mounted) return;
    final me = SessionScope.read(context).profile;
    // The website's own "signed in" record (lib/app/store.tsx SESSION_KEY), next to the token
    final user = jsonEncode({'method': 'email', 'email': me?.email ?? '', if (me?.fullName != null) 'name': me!.fullName, 'profileCompleted': true});
    await _web.runJavaScript('''
      (function(){
        try {
          var k = 'panchayat-auth-token-v1';
          var cur = JSON.parse(localStorage.getItem(k) || 'null');
          var su = JSON.parse(localStorage.getItem('panchayat-session-v3') || 'null');
          if (!cur || cur.accessToken !== ${jsonEncode(t.accessToken)} || !su) {
            localStorage.setItem(k, ${jsonEncode(data)});
            localStorage.setItem('panchayat-session-v3', ${jsonEncode(user)});
            location.reload();
          }
        } catch (e) {}
      })();
    ''');

  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: const Color(0xFF120A1E),
      body: Padding(
        padding: EdgeInsets.only(top: top),
        child: Stack(children: [
          Positioned.fill(child: WebViewWidget(controller: _web)),
          if (_progress < 100) Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(value: _progress / 100, minHeight: 2)),
          Positioned(
            // The left edge half way down: clear of the website's own header and bottom tabs
            left: 0,
            top: MediaQuery.of(context).size.height * .42,
            child: GestureDetector(
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                width: 30,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .6),
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(14)),
                  border: Border.all(color: Colors.white24),
                ),
                child: const Icon(LucideIcons.chevronLeft, color: Colors.white),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
