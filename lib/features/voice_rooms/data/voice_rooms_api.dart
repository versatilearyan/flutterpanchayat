/// Voice rooms (/api/v1/voice-rooms/*). Same paths, bodies and field names as the web app's lib/api/voice-rooms.ts.
/// Phase 1 has the room list and the join call; the in-room calls come with the room screens.
library;

import 'package:flutter/foundation.dart';
import 'package:panchayat/core/storage/snapshot.dart';
import 'package:panchayat/core/network/api_client.dart';

enum VoiceRoomType { voice, watch, kharidari }

VoiceRoomType? readRoomType(dynamic v) => switch (v is String ? v.trim().toUpperCase() : '') {
      'VOICE' => VoiceRoomType.voice,
      'WATCH' => VoiceRoomType.watch,
      'KHARIDARI' => VoiceRoomType.kharidari,
      _ => null,
    };

/// The backend's field names, and the other names it might use (kept in one place, as in the web app).
const joinFields = (
  serverUrl: ['serverUrl', 'livekitUrl', 'liveKitUrl', 'livekitServerUrl', 'url', 'wsUrl'],
  token: ['token', 'accessToken', 'participantToken', 'livekitToken'],
  roomName: ['roomName', 'livekitRoomName', 'liveKitRoomName'],
  ttlSeconds: ['tokenTtlSeconds', 'ttlSeconds', 'tokenTtl', 'ttl', 'expiresIn'],
);
const roomFields = (
  isPrivate: ['isPrivate', 'private', 'privateRoom'],
  ownerId: ['ownerId', 'ownerUserId', 'createdBy', 'hostId'],
  status: ['status', 'roomStatus'],
);

class VoiceRoom {
  final String id;
  final String name;
  final String? description;
  final VoiceRoomType roomType;
  final bool isPrivate;
  final int? maxParticipants;
  final String? ownerId;
  final String? status;
  final String? category;
  final String? coverTheme;
  final String? coverMotif;
  final String? coverImageUrl;
  final String? announcement;
  final bool hasPassword;
  final Map<String, dynamic> settings;
  final int? memberCount;
  final int? fanCount;
  final num? points;
  final num? exp;
  final bool newbie;
  final bool official;
  final bool officialPk;
  final String? officialPkTitle;
  final bool temporary;

  /// A welcome or official room's 6 extra seats are open.
  final bool extraSeats;

  /// The room's own background picture or MP4 (the welcome room, an Official PK room, or a host at level 5+).
  final String? newbieBackground;

  const VoiceRoom({
    required this.id,
    required this.name,
    this.description,
    this.roomType = VoiceRoomType.voice,
    this.isPrivate = false,
    this.maxParticipants,
    this.ownerId,
    this.status,
    this.category,
    this.coverTheme,
    this.coverMotif,
    this.coverImageUrl,
    this.announcement,
    this.hasPassword = false,
    this.settings = const {},
    this.memberCount,
    this.fanCount,
    this.points,
    this.exp,
    this.newbie = false,
    this.official = false,
    this.officialPk = false,
    this.officialPkTitle,
    this.temporary = false,
    this.newbieBackground,
    this.extraSeats = false,
  });

  /// Closed rooms never show as active ones.
  bool get isOpen => status == null || !const ['CLOSED', 'ENDED', 'INACTIVE', 'DELETED'].contains(status);
}

/// A single object answer, also when the backend wraps it as {data: {...}}.
Map<String, dynamic>? _one(dynamic data) {
  final d = obj(data);
  if (d == null) return null;
  if (d['id'] == null && d['data'] is Map) return obj(d['data']);
  return d;
}

/// The room's settings. A Couple Room (roomKind COUPLE) carries its couple and scene in them, as on the web.
Map<String, dynamic> _settingsOf(Map<String, dynamic> r) {
  final st = r['settings'] is Map ? (r['settings'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
  if (r['roomKind'] != 'COUPLE') return st;
  final p = r['partners'] is List ? r['partners'] as List : const [];
  return {
    ...st,
    'cpRoom': true,
    if (r['coupleId'] != null) 'cpCoupleId': '${r['coupleId']}',
    if (p.length == 2) ...{'cpA': '${p[0]}', 'cpB': '${p[1]}'},
    'background': r['scene'] is String ? r['scene'] : 'cp-moonlit',
  };
}

VoiceRoom? readVoiceRoom(dynamic raw) {
  final r = _one(raw);
  if (r == null) return null;
  final id = str(r['id']);
  final name = str(r['name']);
  if (id == null || name == null) return null;
  final priv = firstOf(r, roomFields.isPrivate);
  return VoiceRoom(
    id: id,
    name: name,
    description: str(r['description']),
    roomType: readRoomType(r['roomType'] ?? r['type']) ?? VoiceRoomType.voice,
    isPrivate: priv == true || priv == 'true',
    maxParticipants: numOf(r['maxParticipants'] ?? r['capacity'])?.toInt(),
    ownerId: str(firstOf(r, roomFields.ownerId)),
    status: str(firstOf(r, roomFields.status))?.toUpperCase(),
    category: str(r['category']),
    coverTheme: str(r['coverTheme']),
    coverMotif: str(r['coverMotif']),
    coverImageUrl: httpsUrl(r['coverImageUrl']),
    announcement: str(r['announcement']),
    hasPassword: r['hasPassword'] == true,
    settings: _settingsOf(r),
    memberCount: numOf(r['memberCount'])?.toInt(),
    fanCount: numOf(r['fanCount'])?.toInt(),
    points: numOf(r['points']),
    exp: numOf(r['exp']),
    newbie: r['newbie'] == true,
    official: r['official'] == true,
    officialPk: r['officialPk'] == true,
    officialPkTitle: r['officialPkTitle'] is String && (r['officialPkTitle'] as String).isNotEmpty ? r['officialPkTitle'] as String : null,
    temporary: r['temporary'] == true,
    newbieBackground: httpsUrl(r['newbieBackground']),
    extraSeats: r['extraSeats'] == true,
  );
}

String _path(String id) => '/api/v1/voice-rooms/${Uri.encodeComponent(id)}';

/// GET with a documented path first and the older path as the fallback, only when the first answers 404/405.
final Map<String, String> _preferred = {};
Future<dynamic> _getEither(String key, String primary, String fallback) async {
  if (_preferred[key] == 'fallback') return Api.instance.call(fallback, auth: true, forbiddenIsAccess: true);
  try {
    final d = await Api.instance.call(primary, auth: true, forbiddenIsAccess: true);
    _preferred[key] = 'primary';
    return d;
  } on ApiError catch (e) {
    if (_preferred[key] != 'primary' && (e.status == 404 || e.status == 405)) {
      final d = await Api.instance.call(fallback, auth: true, forbiddenIsAccess: true);
      _preferred[key] = 'fallback';
      return d;
    }
    rethrow;
  }
}

Future<List<VoiceRoom>>? _listInFlight;

/// Public rooms: GET /voice-rooms/public (falls back to GET /voice-rooms).
Future<List<VoiceRoom>> getPublicRooms() {
  return _listInFlight ??= _getEither('list', '/api/v1/voice-rooms/public', '/api/v1/voice-rooms').then((d) {
    Snapshot.write('rooms', d);
    return _readRooms(d);
  })
      .whenComplete(() => _listInFlight = null);
}

List<VoiceRoom> _readRooms(dynamic d) => listOf(d).map(readVoiceRoom).whereType<VoiceRoom>().where((r) => r.isOpen).toList();

/// The room list as last seen (kept on the phone), to show at once while the fresh one loads.
List<VoiceRoom> keptPublicRooms() {
  try {
    return _readRooms(Snapshot.read('rooms'));
  } catch (_) {
    return const [];
  }
}

Future<VoiceRoom> getRoomById(String roomId) async {
  final r = readVoiceRoom(await Api.instance.call(_path(roomId), auth: true, forbiddenIsAccess: true));
  if (r == null) throw ApiError("The server sent a reply the app couldn't read.", 200, ApiErrorCode.http);
  return r;
}

class JoinVoiceRoomResponse {
  final String serverUrl;
  final String token;
  final String? roomName;
  final int? ttlSeconds;
  const JoinVoiceRoomResponse(this.serverUrl, this.token, this.roomName, this.ttlSeconds);
}

/// POST /voice-rooms/{id}/join → the LiveKit server URL and token. Without both it's an error, never a join.
Future<JoinVoiceRoomResponse> joinRoom(String roomId, {String? password}) async {
  final r = _one(await Api.instance.call('${_path(roomId)}/join',
          method: 'POST', auth: true, forbiddenIsAccess: true, body: password != null && password.isNotEmpty ? {'password': password} : null)) ??
      const <String, dynamic>{};
  final serverUrl = str(firstOf(r, joinFields.serverUrl));
  final token = str(firstOf(r, joinFields.token));
  if (serverUrl == null || token == null || !RegExp(r'^(wss?|https?)://', caseSensitive: false).hasMatch(serverUrl)) {
    throw ApiError("The server didn't send voice connection details. Try again in a moment.", 200, ApiErrorCode.http);
  }
  return JoinVoiceRoomResponse(serverUrl, token, str(firstOf(r, joinFields.roomName)), numOf(firstOf(r, joinFields.ttlSeconds))?.toInt());
}

/// How many people are in each room right now, and how many are on a seat (room id → count).
/// GET /voice-rooms/live-counts and /voice-rooms/on-mic-counts, same as the web app's lib/app/live-counts.ts.
Future<({Map<String, int> inRoom, Map<String, int> onMic})> getLiveCounts() async {
  Map<String, int> read(dynamic d) {
    final out = <String, int>{};
    if (d is Map) {
      d.forEach((k, v) {
        final n = numOf(v);
        if (n != null) out['$k'] = n.toInt();
      });
    }
    return out;
  }

  final c = await Api.instance.call('/api/v1/voice-rooms/live-counts', auth: true);
  dynamic m;
  try {
    m = await Api.instance.call('/api/v1/voice-rooms/on-mic-counts', auth: true);
  } catch (_) {
    m = null;
  }
  return (inRoom: read(c), onMic: read(m));
}

/* ------------------------- joined / followed rooms ------------------------ */

/// Which rooms you joined (member) and follow (GET /voice-rooms/me/relations), shared by every screen and kept
/// for the visit; the room's pill changes it (PUT / DELETE .../membership and .../follow).
class RoomRelations extends ChangeNotifier {
  RoomRelations._();
  static final RoomRelations instance = RoomRelations._();

  final Set<String> joined = {}, followed = {};
  Future<void>? _loading;

  Future<void> load({bool again = false}) => (_loading == null || again) ? (_loading = _load()) : _loading!;

  Future<void> _load() async {
    try {
      final d = _one(await Api.instance.call('/api/v1/voice-rooms/me/relations', auth: true, forbiddenIsAccess: true));
      Set<String> ids(dynamic v) => {for (final x in listOf(v)) ?str(x)};
      joined
        ..clear()
        ..addAll(ids(d?['joined']));
      followed
        ..clear()
        ..addAll(ids(d?['followed']));
      notifyListeners();
    } catch (_) {
      _loading = null; // try again next time
    }
  }

  /// Join / leave membership, or follow / unfollow. Shows at once; undone if the server says no.
  Future<void> set(String roomId, {required bool member, required bool on}) async {
    final s = member ? joined : followed;
    on ? s.add(roomId) : s.remove(roomId);
    notifyListeners();
    try {
      await Api.instance.call('${_path(roomId)}/${member ? 'membership' : 'follow'}', method: on ? 'PUT' : 'DELETE', auth: true, forbiddenIsAccess: true);
    } catch (_) {
      on ? s.remove(roomId) : s.add(roomId);
      notifyListeners();
      rethrow;
    }
  }
}
