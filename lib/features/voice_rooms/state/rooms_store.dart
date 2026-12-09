/// Everything Home and Rooms show from the backend, kept fresh the way the web app does:
/// public rooms (20 s), live and on-mic counts (15 s), newbie rooms (15 s), app status (15 s) and room hosts' profiles.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/storage/snapshot.dart';
import 'package:panchayat/features/newbie/data/newbie_api.dart';
import 'package:panchayat/features/system/data/status_api.dart';
import 'package:panchayat/features/profile/data/users_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';

class RoomsStore extends ChangeNotifier {
  // Starts from the copy kept on the phone, so Home and Rooms are full the moment the app opens
  List<VoiceRoom> rooms = keptPublicRooms();
  late bool loading = rooms.isEmpty;
  String? error;

  /// People in each room right now; null until the first answer (then a missing room has nobody in it).
  Map<String, int>? live = _keptCounts('live');
  Map<String, int> onMic = _keptCounts('onMic') ?? const {};
  List<NewbieRoom> newbie = _keptNewbie();

  static Map<String, int>? _keptCounts(String key) {
    final m = Snapshot.read(key);
    if (m is! Map) return null;
    return {for (final e in m.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()};
  }

  static List<NewbieRoom> _keptNewbie() {
    try {
      return listOf(Snapshot.read('newbie')).map(NewbieRoom.read).whereType<NewbieRoom>().toList();
    } catch (_) {
      return const [];
    }
  }

  /// The app's store while signed in (the shell makes one): for screens outside Home / Rooms that look up a room.
  static RoomsStore? current;

  RoomsStore() {
    current = this;
    // Room hosts' names and photos as last seen
    final hosts = Snapshot.read('hosts');
    if (hosts is Map) {
      hosts.forEach((k, v) {
        try {
          _people['$k'] = UserProfile.read(v);
          _hostRaw['$k'] = v;
        } catch (_) {}
      });
    }
  }

  final Map<String, dynamic> _hostRaw = {};
  AppStatus? status;

  final Map<String, UserProfile> _people = {};
  final Set<String> _asked = {};
  final List<Timer> _timers = [];

  void start() {
    load();
    _loadCounts();
    _loadNewbie();
    _loadStatus();
    _timers
      ..add(Timer.periodic(const Duration(seconds: 20), (_) => load()))
      ..add(Timer.periodic(const Duration(seconds: 15), (_) {
        _loadCounts();
        _loadNewbie();
      }));
  }

  Future<void> load() async {
    try {
      rooms = await getPublicRooms();
      error = null;
    } on ApiError catch (e) {
      if (rooms.isEmpty) error = e.message;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> refreshAll() => Future.wait([load(), _loadCounts(), _loadNewbie()]);

  Future<void> _loadCounts() async {
    try {
      final c = await getLiveCounts();
      live = c.inRoom;
      onMic = c.onMic;
      Snapshot.write('live', c.inRoom);
      Snapshot.write('onMic', c.onMic);
      notifyListeners();
    } catch (_) {
      /* keep the last numbers */
    }
  }

  Future<void> _loadNewbie() async {
    try {
      final raw = await Api.instance.call('/api/v1/newbie/rooms', auth: true, forbiddenIsAccess: true);
      newbie = listOf(raw).map(NewbieRoom.read).whereType<NewbieRoom>().toList();
      Snapshot.write('newbie', raw);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _loadStatus() async {
    final s = await getAppStatus();
    if (s != null) {
      status = s;
      notifyListeners();
    }
  }

  /// A room's host profile (name and photo), loaded once in the background.
  UserProfile? host(String? userId) {
    if (userId == null) return null;
    final p = _people[userId];
    // Kept hosts show at once and are refreshed once per start
    if (_asked.add(userId)) {
      Api.instance.call('/api/v1/users/${Uri.encodeComponent(userId)}/profile', auth: true, forbiddenIsAccess: true).then((raw) {
        _people[userId] = UserProfile.read(raw);
        _hostRaw[userId] = raw;
        Snapshot.write('hosts', _hostRaw);
        notifyListeners();
      }).catchError((_) {});
    }
    return p;
  }

  int inRoom(VoiceRoom r) => live == null ? (r.memberCount ?? 0) : (live![r.id] ?? 0);
  int micIn(VoiceRoom r) => onMic[r.id] ?? 0;

  /// "🎙 3 on mic · 12 in room", or "12 in room", as the web app's headcount().
  String headcount(VoiceRoom r) {
    if (live == null) return r.maxParticipants != null ? 'Up to ${r.maxParticipants}' : '${r.memberCount ?? 0}';
    final n = inRoom(r), mic = micIn(r);
    return mic > 0 ? '🎙 $mic on mic · $n in room' : '$n in room';
  }

  int _byOnline(VoiceRoom a, VoiceRoom b) => inRoom(b).compareTo(inRoom(a));

  /// Official rooms (not newbie ones), busiest first.
  List<VoiceRoom> get official => rooms.where((r) => r.official && !r.newbie).toList()..sort(_byOnline);

  /// Rooms with people in them right now, most online first (top 5); before the counts arrive, the biggest 4.
  List<VoiceRoom> get popular {
    if (live == null) return (rooms.toList()..sort((a, b) => (b.memberCount ?? 0).compareTo(a.memberCount ?? 0))).take(4).toList();
    return (rooms.where((r) => inRoom(r) > 0).toList()..sort(_byOnline)).take(5).toList();
  }

  /// Live public voice rooms with people in them, busiest first (the "Trending voice rooms" row).
  List<VoiceRoom> get trending {
    int busy(VoiceRoom r) => live == null ? 0 : inRoom(r);
    return rooms.where((r) => r.roomType == VoiceRoomType.voice && !r.hasPassword && !r.isPrivate && busy(r) > 0).toList()..sort(_byOnline);
  }

  @override
  void dispose() {
    if (identical(current, this)) current = null;
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }
}
