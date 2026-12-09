/// The Android foreground service that keeps a voice room running when the app is in the background or the screen is
/// off (android/.../VoiceService.kt, same as the Play app's). It also puts the phone in call audio mode so the echo
/// canceller works, and shows a notification with Mute / Leave buttons.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class VoiceServiceBridge {
  VoiceServiceBridge._();
  static final instance = VoiceServiceBridge._();

  static const _channel = MethodChannel('panchayat/voice');
  bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// What the notification currently shows, so an unchanged state is not sent again.
  String? _room;
  bool? _muted;

  /// The notification's buttons.
  VoidCallback? onToggleMic;
  VoidCallback? onLeave;

  bool _listening = false;
  void _listen() {
    if (_listening || !_supported) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'toggleMic':
          onToggleMic?.call();
        case 'leave':
          onLeave?.call();
      }
    });
  }

  /// In a room with voice: show or update the notification.
  Future<void> show({required String room, required bool muted}) async {
    if (!_supported || (room == _room && muted == _muted)) return;
    _listen();
    final first = _room == null;
    _room = room;
    _muted = muted;
    try {
      await _channel.invokeMethod(first ? 'start' : 'update', {'room': room, 'muted': muted});
    } catch (e) {
      debugPrint('Voice service: $e');
    }
  }

  /// Back in the app: the notification is sent again on the next [show] (the phone may have stopped the service).
  void again() => _muted = null;

  /// Left the room: stop the service and give the audio mode back.
  Future<void> stop() async {
    if (!_supported || _room == null) return;
    _room = null;
    _muted = null;
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }

  /// Send the app to the background (Android back on the first screen), like the Play app.
  Future<void> minimize() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod('minimize');
    } catch (_) {}
  }
}
