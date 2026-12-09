/// Voice for a Spy in the Village room (the web's lib/games/spy-voice.ts): one LiveKit channel per room. Everyone
/// listens; the server decides who may talk (players in the lobby and on the result screen, only the speaker while
/// describing). wantMic: this phone wants its mic on (my turn, or I tapped the mic in the lobby). speakerOn: false
/// mutes what I hear.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import 'package:panchayat/features/games/spy/spy_api.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';

String _idOf(String identity) => identity.startsWith('user-') ? identity.substring(5) : identity;

class SpyVoice extends ChangeNotifier {
  /// off | connecting | on | error
  String state = 'off';
  List<String> talking = const [];
  bool micOn = false;

  /// Set when the mic could not be opened (no permission, no device).
  String? micError;

  String? _id;
  bool _want = false;
  bool _speaker = true;
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _ev;
  VoidCallback? _unduck;
  int _gen = 0;
  bool _disposed = false;

  /// [roomId]: the Spy room (null = off); [wantMic]; [speakerOn].
  void update(String? roomId, {required bool wantMic, required bool speakerOn}) {
    final wantChanged = wantMic != _want;
    _want = wantMic;
    if (speakerOn != _speaker) {
      _speaker = speakerOn;
      _applySpeaker();
    }
    if (roomId != _id) {
      _stop();
      _id = roomId;
      if (roomId != null) unawaited(_start(roomId));
    } else if (wantChanged) {
      _applyMic();
      if (wantMic) unawaited(_room?.startAudio().catchError((_) {}));
    }
  }

  void _set() {
    if (!_disposed) notifyListeners();
  }

  void _sync() {
    final r = _room;
    if (r == null) return;
    final ids = [for (final p in r.activeSpeakers) _idOf(p.identity)];
    final mic = r.localParticipant?.isMicrophoneEnabled() ?? false;
    if (listEquals(ids, talking) && mic == micOn) return;
    talking = ids;
    micOn = mic;
    _set();
  }

  void _applyMic() {
    final r = _room;
    final lp = r?.localParticipant;
    if (r == null || lp == null || r.connectionState != lk.ConnectionState.connected) return;
    final want = _want && lp.permissions.canPublish != false;
    if (want == lp.isMicrophoneEnabled()) return;
    lp.setMicrophoneEnabled(want).then((_) {
      micError = null;
      _sync();
    }).catchError((Object e) {
      if (!want || _disposed) return;
      final s = '$e'.toLowerCase();
      micError = s.contains('permission') || s.contains('notallowed') || s.contains('denied')
          ? 'Allow the microphone for Panchayat in your phone settings to talk.'
          : s.contains('notfound')
              ? 'No microphone was found on this device.'
              : "Your mic couldn't start. Try again.";
      _set();
    });
  }

  /// Mute or unmute what I hear: stop or resume each remote voice.
  void _applySpeaker() {
    final r = _room;
    if (r == null) return;
    for (final p in r.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        unawaited((_speaker ? pub.enable() : pub.disable()).catchError((_) {}));
      }
    }
  }

  Future<void> _start(String id) async {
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
      ..on<lk.TrackSubscribedEvent>((e) {
        if (!_speaker && e.publication.kind == lk.TrackType.AUDIO) unawaited(e.publication.disable().catchError((_) {}));
      })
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
      final v = await SpyApi.voice(id);
      if (gen != _gen) return;
      if (v.token.isEmpty || v.url.isEmpty) throw StateError('no voice');
      await r.connect(v.url, v.token, connectOptions: const lk.ConnectOptions(autoSubscribe: true));
      if (gen != _gen) return;
      state = 'on';
      await r.startAudio().catchError((_) {});
      _applyMic();
      _applySpeaker();
      _sync();
      _set();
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
    micError = null;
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
