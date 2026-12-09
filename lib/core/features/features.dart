/// Feature switches from the admin panel (Settings → Features), the web's lib/api/features.ts. New features ship OFF:
/// the app hides them until a Super Admin turns them on. Read once per app start (again after 5 minutes); anything
/// unknown counts as off.
library;

import 'package:flutter/widgets.dart';

import 'package:panchayat/core/network/api_client.dart';

abstract final class Features {
  static Map<String, bool>? _flags;
  static DateTime? _at;
  static Future<Map<String, bool>>? _loading;

  static Future<Map<String, bool>> _load() {
    final at = _at;
    if (_flags != null && at != null && DateTime.now().difference(at) < const Duration(minutes: 5)) return Future.value(_flags);
    return _loading ??= Api.instance.call('/api/v1/features', auth: true).then((d) {
      final o = obj(d) ?? const {};
      _flags = {for (final e in o.entries) e.key: e.value == true};
      _at = DateTime.now();
      return _flags!;
    }, onError: (_) => _flags ?? const <String, bool>{}).whenComplete(() {
      _loading = null;
    });
  }

  /// The last known value (false until the first answer).
  static bool known(String name) => _flags?[name] == true;

  static Future<bool> isOn(String name) => _load().then((f) => f[name] == true);
}

/// Builds [child] only while the feature [name] is on (nothing while it's off or not known yet).
class FeatureGate extends StatefulWidget {
  final String name;
  final Widget child;
  const FeatureGate({super.key, required this.name, required this.child});
  @override
  State<FeatureGate> createState() => _FeatureGateState();
}

class _FeatureGateState extends State<FeatureGate> {
  late bool _on = Features.known(widget.name);

  @override
  void initState() {
    super.initState();
    Features.isOn(widget.name).then((v) {
      if (mounted && v != _on) setState(() => _on = v);
    });
  }

  @override
  Widget build(BuildContext context) => _on ? widget.child : const SizedBox.shrink();
}
