/// Voice for a Gaddaar table (a game of its own, not inside a voice room): the web's lib/games/gaddar-voice.ts.
/// Everyone in the game joins a LiveKit channel and listens; in the baithak the server lets only the player whose
/// 30-second turn it is speak, and this turns that player's mic on for their turn and off again after.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import 'package:panchayat/features/games/gaddar/gaddar_api.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';

String _idOf(String identity) => identity.startsWith('user-') ? identity.substring(5) : identity;

class TableVoice extends ChangeNotifier {
  /// off | connecting | on | error
  String state = 'off';

  /// User ids talking right now.
  List<String> talking = const [];
  bool micOn = false;

  String? _key;
  bool _speak = false;
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _ev;
  VoidCallback? _unduck;
  int _gen = 0;
  bool _disposed = false;

  /// [key]: the table key while a game runs there (null otherwise); [speak]: it's my turn in the baithak.
  void update(String? key, bool speak) {
    final turnStarted = speak && !_speak;
    _speak = speak;
    if (key != _key) {
      _stop();
      _key = key;
      if (key != null) unawaited(_start(key));
    } else {
      _applyMic();
      // A tap started the turn on some phones: make sure sound plays
      if (turnStarted) unawaited(_room?.startAudio().catchError((_) {}));
    }
  }

  void _set() {
    if (!_disposed) notifyListeners();
  }

  void _sync() {
    final r = _room;
    if (r == null) return;
    final ids = [for (final p in r.activeSpeakers) _idOf(p.identity)];
    if (!listEquals(ids, talking)) talking = ids;
    micOn = r.localParticipant?.isMicrophoneEnabled() ?? false;
    _set();
  }

  /// The server gives the right to speak a moment after the turn starts: (re)try the mic when it arrives.
  void _applyMic() {
    final r = _room;
    final lp = r?.localParticipant;
    if (r == null || lp == null || r.connectionState != lk.ConnectionState.connected) return;
    final want = _speak && lp.permissions.canPublish != false;
    if (want != lp.isMicrophoneEnabled()) {
      lp.setMicrophoneEnabled(want).then((_) => _sync()).catchError((_) {});
    }
  }

  Future<void> _start(String key) async {
    final gen = ++_gen;
    final r = lk.Room(
      roomOptions: const lk.RoomOptions(
        adaptiveStream: false,
        dynacast: false,
        defaultAudioCaptureOptions: lk.AudioCaptureOptions(echoCancellation: true, noiseSuppression: true, autoGainControl: true),
        defaultAudioPublishOptions: lk.AudioPublishOptions(dtx: true, red: true),
      ),
    );
    final ev = r.createListener();
    ev
      ..on<lk.ActiveSpeakersChangedEvent>((_) => _sync())
      ..on<lk.LocalTrackPublishedEvent>((_) => _sync())
      ..on<lk.LocalTrackUnpublishedEvent>((_) => _sync())
      ..on<lk.ParticipantPermissionsUpdatedEvent>((_) {
        _applyMic();
        _sync();
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        state = 'on';
        _applyMic();
        _set();
      })
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (gen == _gen) {
          state = 'off';
          _set();
        }
      });
    _room = r;
    _ev = ev;
    state = 'connecting';
    _set();
    // One voice at a time: a voice room you're in goes quiet while the game's voice is on
    _unduck = RoomSession.duckRoomVoice();
    try {
      final v = await GaddarApi.voice(key);
      if (gen != _gen || v.token.isEmpty || v.url.isEmpty) {
        if (gen == _gen) {
          state = 'error';
          _set();
        }
        return;
      }
      await r.connect(v.url, v.token, connectOptions: const lk.ConnectOptions(autoSubscribe: true));
      if (gen != _gen) return;
      state = 'on';
      await r.startAudio().catchError((_) {});
      _applyMic();
      _sync();
    } catch (_) {
      if (gen == _gen) {
        state = 'error';
        _set();
      }
    }
  }

  void _stop() {
    _gen++;
    _unduck?.call();
    _unduck = null;
    final r = _room, ev = _ev;
    _room = null;
    _ev = null;
    if (r != null) {
      unawaited(() async {
        try {
          await r.disconnect();
        } catch (_) {}
        await ev?.dispose();
        await r.dispose();
      }());
    }
    talking = const [];
    micOn = false;
    state = 'off';
    _set();
  }

  @override
  void dispose() {
    _stop();
    _disposed = true;
    super.dispose();
  }
}
