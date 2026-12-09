/// The phone's notification sound for a new chat message or friend request (owner's ask, 2026-12-07; the old app had
/// it through its push notifications). At most once every 1.5 s, so a burst of messages is one sound.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class NotifySound {
  static const _ch = MethodChannel('panchayat/sound');
  static DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  static void play() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final now = DateTime.now();
    if (now.difference(_last) < const Duration(milliseconds: 1500)) return;
    _last = now;
    _ch.invokeMethod('notify').catchError((_) => null);
  }
}
