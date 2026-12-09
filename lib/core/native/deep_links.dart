/// panchayat:// links that open the app (the manifest's intent filter):
///  - ?ref=1234567 is kept as the invite code and sent once the profile is finished (ReferralCapture.tsx);
///  - the path (panchayat://room/1234567, panchayat://game/ludo, panchayat://wallet …) opens that part of the app
///    once the signed-in tabs are showing, through the same routes as Sarpanch links (open_action.dart).
library;

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/widgets.dart';

import 'package:panchayat/features/rewards/ui/refer_screen.dart' show rememberReferral;
import 'package:panchayat/shared/open_action.dart';

class DeepLinks {
  DeepLinks._();

  /// A link waiting for the signed-in tabs.
  static final pending = ValueNotifier<String?>(null);
  static StreamSubscription<Uri>? _sub;

  static Future<void> start() async {
    if (_sub != null) return;
    final links = AppLinks();
    _sub = links.uriLinkStream.listen(_handle, onError: (_) {});
    try {
      final first = await links.getInitialLink();
      if (first != null) _handle(first);
    } catch (_) {}
  }

  static void _handle(Uri u) {
    if (u.scheme != 'panchayat') return;
    final ref = u.queryParameters['ref'];
    if (ref != null) unawaited(rememberReferral(ref));
    // panchayat://room/123 parses with "room" as the host: put it back in front of the path
    final path = '/${[if (u.host.isNotEmpty) u.host, ...u.pathSegments].join('/')}';
    if (path != '/') pending.value = path;
  }
}

/// Sits in the signed-in shell: opens a waiting link, and any link that arrives while the app is open.
class DeepLinkHost extends StatefulWidget {
  final Widget child;
  const DeepLinkHost({super.key, required this.child});

  @override
  State<DeepLinkHost> createState() => _DeepLinkHostState();
}

class _DeepLinkHostState extends State<DeepLinkHost> {
  @override
  void initState() {
    super.initState();
    DeepLinks.pending.addListener(_open);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void dispose() {
    DeepLinks.pending.removeListener(_open);
    super.dispose();
  }

  void _open() {
    final p = DeepLinks.pending.value;
    if (p == null || !mounted) return;
    DeepLinks.pending.value = null;
    openAction(context, p);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
