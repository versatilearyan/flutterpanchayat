/// The room's song player for the owner and admins (lib/app/music-store.tsx): the ordered queue, play / pause /
/// next / seek / repeat / volume, favourites, and uploading your own song.
///
/// The song goes to everyone through the call: the phone decodes it and mixes it into the audio it sends (and into
/// what it plays here, so the echo canceller keeps it out of the mic). That's android/…/MusicMixer.kt, driven over
/// the "panchayat/music" channel. Everyone's music pill shows the title from /topic/voice-rooms/{id}/music, the same
/// broadcast the website sends.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/core/config/config.dart';
import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_music.dart' show Song, builtInSongs;

const maxSongMb = 15;

typedef RoomNowPlaying = ({String title, String artist, bool playing});

class RoomMusicPlayer extends ChangeNotifier {
  final String roomId;

  /// Turns the phone's mic on (silent) so the song can go out, and back off after. Returns an error to show, or null.
  final Future<String?> Function() holdMic;
  final void Function() releaseMic;
  final void Function(String) toast;

  /// Could someone else in the room really be sending a song right now? The room's "now playing" can be left over from
  /// someone who left or whose phone closed (nobody clears it then), and a left-over must not block everyone.
  final bool Function() songPossible;

  /// Sends on the room's music topic (throws when not connected); the app's live connection unless a test gives one.
  final void Function(String dest, Object? body) _publish;
  final DateTime Function() _clock;

  RoomMusicPlayer({
    required this.roomId,
    required this.holdMic,
    required this.releaseMic,
    required this.toast,
    required this.songPossible,
    void Function(String dest, Object? body)? publish,
    DateTime Function()? clock,
    bool online = true,
  })  : _publish = publish ?? Realtime.instance.publish,
        _clock = clock ?? DateTime.now {
    _owner = this;
    _ch.setMethodCallHandler((c) async => _owner?._fromNative(c));
    _loadSaved();
    if (!online) return;
    refreshSongs();
    _listen();
  }

  /// The player the phone's mixer belongs to: the newest one (an old room's player closing late must not touch it).
  static RoomMusicPlayer? _owner;

  static const _ch = MethodChannel('panchayat/music');
  static const _savedKey = 'panchayat-music-v2';
  bool _disposed = false;

  /* ---- the shared library ---- */

  List<Song> uploaded = const [];
  final Map<String, Song> _external = {};

  List<Song> get library => [...uploaded, ...builtInSongs];
  List<Song> get mine => uploaded.where((s) => s.mine).toList();
  Song? songById(String id) => library.where((s) => s.id == id).firstOrNull ?? _external[id];

  Future<void> refreshSongs() async {
    try {
      final d = await Api.instance.call('/api/v1/music/songs', auth: true);
      uploaded = [if (d is List) for (final x in d) ?Song.read(x, 'upload')];
      _notify();
    } catch (_) {}
  }

  /// Uploads an MP3 or M4A; it is in everyone's library at once.
  Future<bool> upload({required String name, required Uint8List bytes, required String title, required String artist, required int duration}) async {
    if (!RegExp(r'\.(mp3|m4a)$', caseSensitive: false).hasMatch(name)) {
      toast('Pick an MP3 or M4A file');
      return false;
    }
    if (bytes.length > maxSongMb * 1024 * 1024) {
      toast('Songs can be up to $maxSongMb MB');
      return false;
    }
    try {
      final raw = await Api.instance.call(
        '/api/v1/music/songs',
        method: 'POST',
        auth: true,
        timeout: const Duration(minutes: 2),
        body: {'title': title.trim(), 'artist': artist.trim().isEmpty ? 'Unknown artist' : artist.trim(), 'duration': '$duration', 'rights': 'true'},
        files: [UploadFile('file', bytes, name)],
      );
      final s = Song.read(raw, 'upload');
      if (s != null) uploaded = [s, ...uploaded.where((x) => x.id != s.id)];
      toast('Your song is live for everyone 🎵');
      _notify();
      return true;
    } catch (e) {
      toast(e is ApiError && e.status == 413
          ? "The server couldn't take this song because of its size limit. Please try again later, or use a smaller MP3."
          : e is ApiError && e.message.isNotEmpty
              ? e.message
              : "Couldn't upload the song");
      return false;
    }
  }

  Future<void> removeSong(String id) async {
    try {
      await Api.instance.call('/api/v1/music/songs/${Uri.encodeComponent(id.replaceFirst(RegExp(r'^u-'), ''))}', method: 'DELETE', auth: true);
      uploaded = uploaded.where((s) => s.id != id).toList();
      for (var i = _queue.length - 1; i >= 0; i--) {
        if (_queue[i] == id) removeFromQueue(i);
      }
      _notify();
    } catch (e) {
      toast(e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't remove the song");
    }
  }

  /* ---- favourites and volume (kept on this phone) ---- */

  List<String> favourites = [];
  double volume = .8;

  Future<void> _loadSaved() async {
    try {
      final p = await SharedPreferences.getInstance();
      final d = jsonDecode(p.getString(_savedKey) ?? '{}');
      if (d is Map) {
        if (d['favourites'] is List) favourites = [for (final x in d['favourites'] as List) '$x'];
        if (d['volume'] is num) volume = (d['volume'] as num).toDouble().clamp(0.0, 1.0);
      }
      _notify();
    } catch (_) {}
  }

  void _save() => SharedPreferences.getInstance().then((p) => p.setString(_savedKey, jsonEncode({'favourites': favourites, 'volume': volume})), onError: (_) {});

  void toggleFavourite(String id) {
    favourites = favourites.contains(id) ? favourites.where((x) => x != id).toList() : [id, ...favourites];
    _save();
    _notify();
  }

  void setVolume(double v) {
    volume = v.clamp(0.0, 1.0);
    _ch.invokeMethod('volume', {'v': volume}).catchError((_) => null);
    _save();
    _notify();
  }

  /* ---- the queue and the player ---- */

  final List<String> _queue = [];
  List<String> get queue => List.unmodifiable(_queue);
  int index = 0;
  bool playing = false;
  bool repeat = false;
  double pos = 0;
  String? _loadedId;

  Song? get current => index < _queue.length ? songById(_queue[index]) : null;

  /// Orders a song from the library, or one found in Audius / Jamendo. With no song of yours playing it starts at once;
  /// else it waits its turn in the list (tap it there to play it now).
  void order(Song s) {
    if (songById(s.id) == null) _external[s.id] = s;
    _queue.add(s.id);
    if (!playing && !_starting) {
      index = _queue.length - 1;
      _failed = 0;
      unawaited(_start(user: true));
      toast('🎵 ${s.title} added to the room\'s songs');
    } else {
      toast('🎵 ${s.title} list mein add ho gaya. Abhi chalane ke liye Ordered mein us par tap karo.');
    }
    _notify();
  }

  void removeFromQueue(int at) {
    if (at < 0 || at >= _queue.length) return;
    final wasCurrent = at == index;
    final wasOn = playing || _starting;
    _queue.removeAt(at);
    if (at < index) {
      index--;
    } else if (wasCurrent) {
      if (index >= _queue.length) index = 0;
      if (_queue.isEmpty) _waiting = false;
      unawaited(wasOn && _queue.isNotEmpty ? _start() : _stop());
    }
    _notify();
  }

  void playAt(int at) {
    if (at < 0 || at >= _queue.length) return;
    index = at;
    _failed = 0;
    unawaited(_start(user: true));
    _notify();
  }

  void toggle() {
    final c = current;
    if (c == null || _starting) return;
    if (_loadedId != c.id) {
      _failed = 0;
      unawaited(_start(user: true));
    } else if (playing) {
      _ch.invokeMethod('pause').catchError((_) => null);
      playing = false;
      _broadcast();
      _notify();
    } else {
      unawaited(_resume());
    }
  }

  Future<void> _resume() async {
    // Paused while someone else's song came on: theirs plays, yours waits (press again to play yours instead)
    if (_blocked(user: true)) return;
    final run = ++_run;
    final err = await holdMic();
    if (run != _run || _disposed) return;
    if (err != null) return toast(err);
    final ok = await _ch.invokeMethod('play').catchError((_) => false);
    if (run != _run || _disposed) return;
    if (ok == false) return _start(user: true);
    playing = true;
    _broadcast();
    _notify();
  }

  /// Skip: the song now playing leaves the ordered list and the next ordered one plays.
  void next() {
    if (_queue.isEmpty) return;
    _failed = 0;
    unawaited(_advance(user: true));
    _notify();
  }

  /// The current song is done (ended or skipped): it leaves the ordered list, and the next ordered song plays in its
  /// place. The list never loops back to a song that already played; when it's empty the music stops for the room.
  Future<void> _advance({bool user = false}) {
    if (index < _queue.length) _queue.removeAt(index);
    if (_queue.isEmpty) {
      index = 0;
      _waiting = false;
      return _stop();
    }
    if (index >= _queue.length) index = 0;
    _loadedId = null;
    return _start(user: user);
  }

  void seek(double t) {
    pos = t;
    _ch.invokeMethod('seek', {'sec': t}).catchError((_) => null);
    _notify();
  }

  void setRepeat(bool v) {
    repeat = v;
    _notify();
  }

  String _srcOf(Song s) {
    final src = s.src ?? '';
    if (src.startsWith('http')) return src;
    if (src.startsWith('/uploads/')) return mediaSrc(src) ?? '$siteUrl$src';
    return '$siteUrl$src';
  }

  /// Someone else's song is on air in this room right now (owner, 2026-12-07: one song at a time, no two songs
  /// playing over each other). Yours never counts: while yours is playing, you can change it freely.
  bool get othersPlaying => !playing && _someoneElseOnAir;

  /// The room's on-air song is playing and isn't one you announced lately (the music topic carries no sender, so
  /// the songs you sent tell yours from theirs; a late echo of your previous song after "next" is still yours).
  bool get _someoneElseOnAir {
    final np = roomNowPlaying;
    if (np == null || !np.playing) return false;
    return !_sent.contains(_songKey(np.title, np.artist)) && songPossible();
  }

  final List<String> _sent = [];
  static String _songKey(String title, String artist) => '$title|$artist';

  /// Each start has a number; an older one still waiting for something stops when a newer one began.
  int _run = 0;
  bool _starting = false;

  /// Songs in a row that couldn't be played (the list isn't tried round and round forever).
  int _failed = 0;

  /// The number the phone gave the song now loaded.
  int? _songNo;

  /// Yours waits for someone else's song to end; then it starts by itself.
  bool _waiting = false;
  DateTime? _warnedAt;

  /// Someone else's song is on: yours waits for it. A second press within 8 seconds plays yours instead (theirs stops).
  bool _blocked({required bool user}) {
    if (!othersPlaying) return false;
    final now = _clock();
    if (user && _warnedAt != null && now.difference(_warnedAt!) < const Duration(seconds: 8)) {
      _warnedAt = null;
      _waiting = false;
      return false;
    }
    _warnedAt = now;
    _waiting = true;
    toast('🎵 "${roomNowPlaying!.title}" chal raha hai. Khatam hote hi aapka gaana chalega. Abhi chalana hai to dobara dabao.');
    _notify();
    return true;
  }

  /// Something changed in the room (a song ended, someone left): a waiting song starts if the way is clear.
  void recheck() {
    if (_disposed || !_waiting || playing || _starting || othersPlaying) return;
    _waiting = false;
    unawaited(_start());
  }

  /// Someone else started a song after yours: yours stops so the room never hears two songs at once. Their song stays
  /// the room's now-playing (nothing is broadcast for yours stopping).
  Future<void> _yield(String title) {
    _hadCurrent = false;
    toast('🎵 "$title" chal raha hai, isliye aapka gaana rok diya.');
    return _stop();
  }

  Future<void> _start({bool user = false}) async {
    final s = current;
    if (s == null || _blocked(user: user)) return;
    if ((s.src ?? '').isEmpty) return _couldNot();
    final run = ++_run;
    _starting = true;
    _waiting = false;
    _notify();
    final err = await holdMic();
    if (run != _run || _disposed) return;
    if (err != null) {
      toast(err);
      return _stop();
    }
    try {
      final no = await _ch.invokeMethod('load', {'url': _srcOf(s), 'volume': volume}).timeout(const Duration(seconds: 40));
      if (run != _run || _disposed) return;
      _songNo = no is int ? no : null;
      _loadedId = s.id;
      pos = 0;
      playing = true;
      _starting = false;
      _failed = 0;
      _broadcast();
      _notify();
    } catch (e) {
      if (run != _run || _disposed) return;
      _starting = false;
      if (e is PlatformException && e.code == 'voice') {
        toast('Voice is still connecting. Try again in a moment.');
        return _stop();
      }
      return _couldNot();
    }
  }

  /// This song can't be played: on to the next one in the list, or stop when they all failed.
  Future<void> _couldNot() {
    final bad = current;
    toast(bad == null ? "This song couldn't be played" : '"${bad.title}" couldn\'t be played');
    if (++_failed < _queue.length) {
      index = (index + 1) % _queue.length;
      return _start();
    }
    _failed = 0;
    return _stop();
  }

  /// Stops the song for the room (you left your seat, or the queue emptied).
  void stopAll() {
    _waiting = false;
    if (_loadedId != null || _starting) unawaited(_stop());
  }

  /// Stops and tells the room. What others see and your mic never wait for the phone's player.
  Future<void> _stop() async {
    _run++;
    _starting = false;
    _loadedId = null;
    _songNo = null;
    playing = false;
    pos = 0;
    _broadcast();
    _sent.clear();
    if (_owner == this) _ch.invokeMethod('stop').catchError((_) => null);
    releaseMic();
    _notify();
  }

  Future<dynamic> _fromNative(MethodCall c) async {
    if (_disposed) return null;
    // About a song that isn't the one playing any more
    bool old() => _loadedId == null || _starting || (c.arguments is int && _songNo != null && c.arguments != _songNo);
    switch (c.method) {
      case 'pos':
        if (!playing) return null;
        pos = (c.arguments as num?)?.toDouble() ?? pos;
        _notify();
      case 'ended':
        if (old()) return null;
        if (repeat) {
          // Repeat: the same song plays again from the start
          seek(0);
          await _ch.invokeMethod('play').catchError((_) => null);
        } else {
          // The next ordered song plays (the finished one leaves the list)
          await _advance();
        }
        _notify();
      case 'error':
        if (old()) return null;
        playing = false;
        await _couldNot();
    }
    return null;
  }

  /* ---- what everyone's pill shows ---- */

  RoomNowPlaying? roomNowPlaying;
  VoidCallback? _unsub;
  bool _hadCurrent = false;

  String get _topic => '/topic/voice-rooms/${Uri.encodeComponent(roomId)}/music';

  bool get _numbered => RegExp(r'^\d+$').hasMatch(roomId);

  void _listen() {
    if (!_numbered) return;
    _snapshot();
    _unsub = Realtime.instance.subscribe(_topic, applyNow);
    _linked = Realtime.instance.status.value == StompStatus.connected;
    Realtime.instance.status.addListener(_link);
  }

  void _snapshot() => Api.instance.call('/api/voice-rooms/${Uri.encodeComponent(roomId)}/music/now-playing', auth: true).then((d) {
        if (!playing) applyNow(d);
      }, onError: (_) {});

  bool _linked = true;

  /// The live connection came back: say what's playing again (it may not have gone out), or ask what is.
  void _link() {
    final on = Realtime.instance.status.value == StompStatus.connected;
    if (on == _linked || _disposed) return;
    _linked = on;
    if (!on) return;
    if (_loadedId != null || _hadCurrent) {
      _broadcast();
    } else {
      _snapshot();
    }
  }

  /// Messages of yours the room hasn't sent back yet. Everyone gets the room's messages in the same order, so the last
  /// one to start wins for all: theirs that come before your own don't stop you, theirs after yours do.
  int _unseen = 0;
  Timer? _unseenTimer;

  /// A message on the room's music topic.
  @visibleForTesting
  void applyNow(dynamic d) {
    if (_disposed) return;
    final np = roomNowPlaying = d is Map && d['title'] is String && (d['title'] as String).isNotEmpty
        ? (title: d['title'] as String, artist: d['artist'] is String ? d['artist'] as String : '', playing: d['playing'] == true)
        : null;
    if (np != null && _sent.contains(_songKey(np.title, np.artist))) {
      if (_unseen > 0) _unseen--;
    } else if (playing && _unseen == 0) {
      if (_someoneElseOnAir) {
        unawaited(_yield(np!.title));
        return;
      }
      // Someone cleared the room's song while yours is on: yours is put back
      if (np == null) _broadcast();
    }
    _notify();
    recheck();
  }

  void _broadcast() {
    if (!_numbered) return;
    final c = _loadedId == null ? null : songById(_loadedId!);
    final dest = '/app/voice-rooms/${Uri.encodeComponent(roomId)}/music';
    if (c != null) {
      _hadCurrent = true;
      final k = _songKey(c.title, c.artist);
      _sent
        ..remove(k)
        ..insert(0, k);
      if (_sent.length > 5) _sent.removeRange(5, _sent.length);
      if (_send(dest, {'title': c.title, 'artist': c.artist, 'playing': playing})) {
        _unseen++;
        _unseenTimer?.cancel();
        _unseenTimer = Timer(const Duration(seconds: 4), () => _unseen = 0);
      }
    } else if (_hadCurrent) {
      // An empty title clears it. (A bare null never reached the room: the server refuses an empty message, so the
      // last song stayed "playing" for everyone and blocked the next person.)
      if (_send(dest, {'title': '', 'artist': '', 'playing': false})) _hadCurrent = false;
    }
  }

  /// False when not connected right now (said again once the connection is back: [_link]).
  bool _send(String dest, Object? body) {
    try {
      _publish(dest, body);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Leaving the room stops its music.
  @override
  void dispose() {
    if (_disposed) return;
    final live = _loadedId != null || _starting;
    _run++;
    _loadedId = null;
    if (_hadCurrent) _broadcast();
    _disposed = true;
    if (_owner == this) {
      if (live) _ch.invokeMethod('stop').catchError((_) => null);
      _owner = null;
    }
    if (live) releaseMic();
    _unseenTimer?.cancel();
    _unsub?.call();
    Realtime.instance.status.removeListener(_link);
    super.dispose();
  }
}
