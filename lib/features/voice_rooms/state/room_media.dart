/// A room's mode (Normal voice room, YouTube Watch Together, or Kharidari auction) and its shared YouTube video
/// (lib/api/room-media.ts and the media part of useRoomSession.ts). The server keeps one copy and every phone in the
/// room follows it: GET /media, live on /topic/voice-rooms/{id}/media.
///
/// The video's position is "seconds in, as of updatedAt (server clock)", so each phone works out the same current
/// position: position + time since, while it's playing.
library;

import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';

const modeLabel = {'VOICE': 'Normal', 'WATCH': 'YouTube', 'KHARIDARI': 'Kharidari'};

class MediaVideo {
  final String id, title;
  final bool playing;
  final double position;
  final int updatedAt;
  final String? byUserId;
  const MediaVideo({required this.id, required this.title, required this.playing, required this.position, required this.updatedAt, this.byUserId});
}

class RoomMediaController extends ChangeNotifier {
  final RoomSession session;
  RoomMediaController(this.session);

  /// VOICE, WATCH or KHARIDARI.
  String mode = 'VOICE';
  MediaVideo? video;
  int version = -1, _reported = -1;

  /// Server clock minus this phone's clock.
  int _offset = 0;
  bool _loaded = false, _disposed = false;
  VoidCallback? _unsub;

  /// Shown when the mode changes under you (you're lifted off your seat).
  void Function(String)? onToast;

  String get _id => session.room.id;
  String get _base => '/api/v1/voice-rooms/${Uri.encodeComponent(_id)}';

  void start() {
    Api.instance.call('$_base/media', auth: true, forbiddenIsAccess: true).then((d) => _apply(d, false)).catchError((_) {});
    _unsub = Realtime.instance.subscribe('/topic/voice-rooms/$_id/media', (body) {
      if (body is Map && '${body['roomId']}' == _id) _apply(body, true);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _unsub?.call();
    super.dispose();
  }

  static num _num(dynamic v, num or) => v is num ? v : (num.tryParse('$v') ?? or);

  void _apply(dynamic m, bool broadcast) {
    if (_disposed || m is! Map) return;
    final md = m['mode'];
    if (md != 'VOICE' && md != 'WATCH' && md != 'KHARIDARI') return;
    _offset = _num(m['serverTime'], DateTime.now().millisecondsSinceEpoch).toInt() - DateTime.now().millisecondsSinceEpoch;
    final v = _num(m['version'], 0).toInt();
    final ev = m['event'] is Map ? m['event'] as Map : null;
    final report = broadcast && ev != null && v > _reported;
    if (report) _reported = v;
    final before = mode;
    if (v >= version) {
      version = v;
      mode = md as String;
      final raw = m['video'];
      video = raw is Map && raw['id'] != null && '${raw['id']}'.isNotEmpty
          ? MediaVideo(
              id: '${raw['id']}',
              title: raw['title'] is String && (raw['title'] as String).isNotEmpty ? raw['title'] as String : 'YouTube video',
              playing: raw['playing'] == true,
              position: _num(raw['position'], 0).toDouble(),
              updatedAt: _num(raw['updatedAt'], DateTime.now().millisecondsSinceEpoch).toInt(),
              byUserId: raw['byUserId'] == null ? null : '${raw['byUserId']}',
            )
          : null;
    }
    // A new mode starts with the seats cleared: you stand up and take a seat again (the owner keeps the owner's seat)
    // (a couple keeps its two seats when its YouTube screen opens or closes)
    final couple = session.room.settings['cpRoom'] == true || session.room.name.startsWith('💞');
    if (_loaded && before != mode && session.onSeat && !session.isOwner && !(couple && mode != 'KHARIDARI' && before != 'KHARIDARI')) {
      session.leaveSeat();
      onToast?.call('The room changed to ${modeLabel[mode]}. Take a seat again to join the mic.');
    }
    _loaded = true;
    if (report) {
      final actor = ev['actorId'] == null ? null : '${ev['actorId']}';
      final who = actor == null ? 'Someone' : (actor == session.myId ? (session.person(actor)?.name ?? 'You') : session.nameOf(actor));
      final key = 'media:$v';
      switch (ev['type']) {
        case 'MODE_CHANGED':
          session.addSystem(key, '$who changed the mode to ${modeLabel[mode]}');
        case 'VIDEO_CHANGED':
          if (video != null && actor != null) {
            session.addLine(RoomChatLine(key: key, senderId: actor, text: video!.title, kind: 'video', at: DateTime.now().millisecondsSinceEpoch));
          }
        case 'VIDEO_REMOVED':
          session.addSystem(key, '$who removed the video.');
      }
    }
    if (!_disposed) notifyListeners();
  }

  /// Where the video should be right now, in seconds.
  double positionNow() {
    final v = video;
    if (v == null) return 0;
    if (!v.playing) return v.position;
    return v.position + (DateTime.now().millisecondsSinceEpoch + _offset - v.updatedAt) / 1000;
  }

  /// Changes with every update of the shared play state.
  String get syncKey => video == null ? '' : '$version:${video!.updatedAt}:${video!.playing}';

  Future<String?> _call(String path, String method, Map<String, dynamic>? body, String fail) async {
    try {
      _apply(await Api.instance.call('$_base$path', method: method, auth: true, forbiddenIsAccess: true, body: body), false);
      return null;
    } on ApiError catch (e) {
      return e.message.isNotEmpty ? e.message : fail;
    } catch (_) {
      return fail;
    }
  }

  /// Owner and admins: Normal (VOICE), YouTube (WATCH) or Kharidari (KHARIDARI).
  Future<String?> setMode(String m) async {
    if (!session.isStaff) return 'Only the owner or an admin can change the mode';
    if (m == mode) return null;
    return _call('/mode', 'PUT', {'mode': m}, "Couldn't change the mode.");
  }

  Future<String?> setVideo(String id, String title) => _call('/video', 'PUT', {'videoId': id, 'title': title}, "Couldn't change the video.");
  Future<String?> removeVideo() => _call('/video', 'DELETE', null, "Couldn't change the video.");

  /// Owner and admins play, pause or jump for everyone.
  Future<String?> control(String action, double position) => _call('/video/control', 'POST', {'action': action, 'position': max(0, position)}, "Couldn't change the video.");
}
