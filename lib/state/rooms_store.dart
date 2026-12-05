/// Everything Home and Rooms show from the backend, kept fresh the way the web app does:
/// public rooms (20 s), live and on-mic counts (15 s), newbie rooms (15 s), app status (15 s) and room hosts' profiles.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/client.dart';
import '../api/newbie_api.dart';
import '../api/status_api.dart';
import '../api/users_api.dart';
import '../api/voice_rooms_api.dart';

class RoomsStore extends ChangeNotifier {
  List<VoiceRoom> rooms = const [];
  bool loading = true;
  String? error;

  /// People in each room right now; null until the first answer (then a missing room has nobody in it).
  Map<String, int>? live;
  Map<String, int> onMic = const {};
  List<NewbieRoom> newbie = const [];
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
        _loadStatus();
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

  Future<void> refreshAll() => Future.wait([load(), _loadCounts(), _loadNewbie(), _loadStatus()]);

  Future<void> _loadCounts() async {
    try {
      final c = await getLiveCounts();
      live = c.inRoom;
      onMic = c.onMic;
      notifyListeners();
    } catch (_) {
      /* keep the last numbers */
    }
  }

  Future<void> _loadNewbie() async {
    try {
      newbie = await getNewbieRooms();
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
    if (p == null && _asked.add(userId)) {
      getPublicProfile(userId).then((v) {
        _people[userId] = v;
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
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }
}
