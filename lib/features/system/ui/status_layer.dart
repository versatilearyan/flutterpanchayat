/// The admin panel's App settings, over the whole app (components/system/MaintenanceGuard.tsx), checked every 15 seconds:
///  - maintenance mode: a full-screen "briefly closing" page, gone by itself when staff turn it off,
///  - the announcement: a slim line at the top; closing it hides that text for good, a new text shows again,
///  - the Light theme switch.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:panchayat/core/storage/snapshot.dart';
import 'package:panchayat/core/theme/day_night.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/ui/auth_kit.dart' show BrandLogo;
import 'package:panchayat/features/system/data/status_api.dart';

const _dismissedKey = 'announcementDismissed';

class StatusLayer extends StatefulWidget {
  final Widget child;
  const StatusLayer({super.key, required this.child});

  @override
  State<StatusLayer> createState() => _StatusLayerState();
}

class _StatusLayerState extends State<StatusLayer> with WidgetsBindingObserver {
  AppStatus? _status;
  Timer? _t;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
    _t = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_hidden) _check();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _hidden = s != AppLifecycleState.resumed && s != AppLifecycleState.inactive;
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final s = await getAppStatus();
    if (s == null || !mounted) return;
    DayNight.setLightAllowed(s.lightTheme);
    final o = _status;
    // Redrawn only when something showing changed (during maintenance also for the minutes left)
    if (o != null && !s.maintenance && !o.maintenance && o.announcement == s.announcement) return;
    setState(() => _status = s);
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final down = s?.maintenance == true;
    final text = s?.announcement.trim() ?? '';
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      if (down)
        Positioned.fill(child: _Maintenance(s: s!, onRetry: _check))
      else if (text.isNotEmpty && text != Snapshot.read(_dismissedKey))
        Positioned(
          left: 0,
          right: 0,
          top: MediaQuery.paddingOf(context).top,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [P.coral.withValues(alpha: .95), P.pink.withValues(alpha: .9)]),
                boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 4))],
              ),
              child: Row(children: [
                Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, weight: FontWeight.w600, color: Colors.white))),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => Snapshot.write(_dismissedKey, text)),
                  child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.close, size: 16, color: Colors.white, semanticLabel: 'Dismiss')),
                ),
              ]),
            ),
          ),
        ),
    ]);
  }
}

class _Maintenance extends StatelessWidget {
  final AppStatus s;
  final VoidCallback onRetry;
  const _Maintenance({required this.s, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final until = s.until;
    final left = until == null ? null : ((until - DateTime.now().millisecondsSinceEpoch) / 60000).ceil();
    return Material(
      color: P.ink,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const BrandLogo(height: 64),
          const SizedBox(height: 24),
          SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)),
          const SizedBox(height: 24),
          Text("We're briefly closing for maintenance", textAlign: TextAlign.center, style: display(20, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (s.message.isNotEmpty) Text(s.message, textAlign: TextAlign.center, style: body(15, color: P.muted, height: 1.5)),
          if (left != null) ...[
            const SizedBox(height: 8),
            Text(left > 0 ? 'Back in about $left minute${left == 1 ? '' : 's'}' : 'Just a little longer…', style: body(14, weight: FontWeight.w600, color: P.gold)),
          ],
          const SizedBox(height: 24),
          GestureDetector(
            onTap: onRetry,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .4))),
              child: Text('Try again', style: body(14, weight: FontWeight.w600, color: P.gold)),
            ),
          ),
        ]),
      ),
    );
  }
}
