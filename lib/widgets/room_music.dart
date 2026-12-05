/// Music in a voice room (components/rooms/RoomMusic.tsx, useSongRequests.ts):
///  - the spinning-disc pill beside the top seats shows the song playing in the room (the call carries it as an audio
///    track named "music:(title)"), with a red count of song requests for the owner and admins;
///  - the songs sheet: songs people added for the room (GET/POST/DELETE /api/v1/voice-rooms/{id}/song-requests, live on
///    /topic/voice-rooms/{id}/songs) and the library to add from (Panchayat songs, uploads, and an Audius / Jamendo
///    search: /api/v1/music/songs, /api/v1/music/search, /api/v1/music/sources);
///  - "Music off" hides the pill and silences other people's songs on this phone.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/client.dart';
import '../realtime/stomp.dart';
import '../screens/chat_screen.dart' show showToast;
import '../state/room_session.dart';
import '../theme.dart';
import 'kit.dart';

class Song {
  final String id, title, artist;
  final String? src, source, uploader, uploaderName;
  final int duration;
  final bool mine;
  const Song(this.id, this.title, this.artist, {this.src, this.source, this.uploader, this.uploaderName, this.duration = 0, this.mine = false});

  static Song? read(dynamic raw, [String? source]) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}', title = '${raw['title'] ?? ''}';
    if (id.isEmpty || title.isEmpty) return null;
    return Song(
      id,
      title,
      '${raw['artist'] ?? 'Unknown artist'}',
      src: raw['src'] is String ? raw['src'] as String : null,
      source: source ?? (raw['source'] is String ? raw['source'] as String : null),
      uploader: raw['uploader'] is String ? raw['uploader'] as String : null,
      uploaderName: raw['uploaderName'] is String ? raw['uploaderName'] as String : null,
      duration: raw['duration'] is num ? (raw['duration'] as num).round() : 0,
      mine: raw['mine'] == true,
    );
  }

  Map<String, dynamic> toBody() => {'id': id, 'title': title, 'artist': artist, 'uploader': uploader, 'uploaderName': uploaderName, 'duration': duration, 'src': src, 'source': source};

  String get sourceLabel => switch (source) {
        'audius' => 'Audius',
        'jamendo' => 'Jamendo',
        'upload' => 'Uploaded by ${mine ? 'you' : (uploaderName ?? 'someone')}',
        _ => 'Panchayat',
      };
}

String mmss(int s) => '${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}';

/// The website's own songs (lib/app/music.ts LIBRARY).
const builtInSongs = [
  Song('panchayat-raag', 'Panchayat Raag', 'Bansuri & tabla · Raag Bhupali', uploader: 'Panchayat', duration: 72, src: '/audio/panchayat-raag.mp3'),
  Song('chai-ki-chuski', 'Chai Ki Chuski', 'Bansuri · Raag Yaman', uploader: 'riya', duration: 73, src: '/audio/songs/chai-ki-chuski.mp3'),
  Song('gaon-ki-shaam', 'Gaon Ki Shaam', 'Santoor · Raag Des', uploader: 'meher', duration: 71, src: '/audio/songs/gaon-ki-shaam.mp3'),
  Song('mela-masti', 'Mela Masti', 'Shehnai · Raag Khamaj', uploader: 'kabir', duration: 61, src: '/audio/songs/mela-masti.mp3'),
  Song('barish-ki-boondein', 'Barish Ki Boondein', 'Sitar · Raag Megh', uploader: 'tara', duration: 77, src: '/audio/songs/barish-ki-boondein.mp3'),
];

class SongRequest {
  final String id, userId, userName;
  final Song song;
  const SongRequest(this.id, this.userId, this.userName, this.song);
}

/// Songs people added for the room, live for everyone in it.
class SongRequests extends ChangeNotifier {
  final RoomSession s;
  SongRequests(this.s);

  List<SongRequest> list = const [];
  int _version = 0;
  VoidCallback? _unsub;
  bool _disposed = false;

  String get _base => '/api/v1/voice-rooms/${Uri.encodeComponent(s.room.id)}/song-requests';

  void start() {
    Api.instance.call(_base, auth: true, forbiddenIsAccess: true).then(_apply, onError: (_) {});
    _unsub = Realtime.instance.subscribe('/topic/voice-rooms/${Uri.encodeComponent(s.room.id)}/songs', _apply);
  }

  void _apply(dynamic raw) {
    if (_disposed || raw is! Map || raw['requests'] is! List) return;
    final v = raw['version'] is num ? (raw['version'] as num).toInt() : 0;
    if (v != 0 && v < _version) return;
    _version = v;
    list = [
      for (final r in raw['requests'] as List)
        if (r is Map && Song.read(r['song']) != null)
          SongRequest('${r['id'] ?? ''}', '${r['userId'] ?? ''}', r['userName'] is String && (r['userName'] as String).isNotEmpty ? r['userName'] as String : 'Someone', Song.read(r['song'])!),
    ];
    notifyListeners();
  }

  Future<String?> add(Song song) async {
    try {
      _apply(await Api.instance.call(_base, method: 'POST', auth: true, forbiddenIsAccess: true, body: {'song': song.toBody()}));
      return '🎵 ${song.title} added. The room owner will play it.';
    } catch (e) {
      return e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't add the song. Try again.";
    }
  }

  Future<String?> remove(String id) async {
    try {
      _apply(await Api.instance.call('$_base/${Uri.encodeComponent(id)}', method: 'DELETE', auth: true, forbiddenIsAccess: true));
      return null;
    } catch (e) {
      return e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't remove it. Try again.";
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _unsub?.call();
    super.dispose();
  }
}

/* ---------------- the pill ---------------- */

class MusicPill extends StatefulWidget {
  final RoomSession s;
  final SongRequests requests;
  const MusicPill({super.key, required this.s, required this.requests});
  @override
  State<MusicPill> createState() => _MusicPillState();
}

class _MusicPillState extends State<MusicPill> with TickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 4));
  late final _slide = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void dispose() {
    _spin.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.s, widget.requests]),
        builder: (context, _) {
          final s = widget.s;
          if (s.musicOff) return const SizedBox.shrink();
          final title = s.nowPlaying?.title;
          final playing = title != null;
          if (playing && !_spin.isAnimating) {
            _spin.repeat();
            _slide.repeat(reverse: true);
          } else if (!playing && _spin.isAnimating) {
            _spin.stop();
            _slide.stop();
            _slide.value = 0;
          }
          final count = s.isStaff ? widget.requests.list.length : 0;
          return GestureDetector(
            onTap: () => openSheet<void>(context, title: '🎵 Songs', tall: true, builder: (_) => _MusicSheet(s: s, requests: widget.requests)),
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                height: 36,
                constraints: const BoxConstraints(maxWidth: 104),
                padding: const EdgeInsets.fromLTRB(4, 4, 9, 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  RotationTransition(
                    turns: _spin,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A2D6B), Color(0xFF111111)]),
                        border: Border.all(color: Colors.white.withValues(alpha: .2)),
                      ),
                      child: Icon(LucideIcons.disc3, size: 16, color: P.cream.withValues(alpha: .85)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: ClipRect(
                      child: title == null
                          ? Text('No songs', maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: body(11, weight: FontWeight.w700))
                          : AnimatedBuilder(
                              animation: _slide,
                              builder: (_, child) => FractionalTranslation(translation: Offset(-.6 * Curves.linear.transform(_slide.value), 0), child: child),
                              child: Text(title, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: body(11, weight: FontWeight.w700)),
                            ),
                    ),
                  ),
                ]),
              ),
              if (count > 0)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 16),
                    height: 16,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFE2242F), borderRadius: BorderRadius.circular(99)),
                    child: Text('$count', style: body(9.5, weight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
            ]),
          );
        },
      );
}

/* ---------------- the sheet ---------------- */

const _blue = Color(0xFF3D9BFF);

class _MusicSheet extends StatefulWidget {
  final RoomSession s;
  final SongRequests requests;
  const _MusicSheet({required this.s, required this.requests});
  @override
  State<_MusicSheet> createState() => _MusicSheetState();
}

class _MusicSheetState extends State<_MusicSheet> {
  String _tab = 'requests';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.s, widget.requests]),
        builder: (context, _) {
          final s = widget.s;
          final staff = s.isStaff;
          final waiting = widget.requests.list;
          final now = s.nowPlaying;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: P.gold.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
              child: Text(
                staff ? 'Songs people added for this room. Play them from the website on a computer or phone browser.' : 'Add songs you like. The room owner and admins order and play them.',
                textAlign: TextAlign.center,
                style: body(12, weight: FontWeight.w600, color: P.gold),
              ),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
              child: Row(children: [
                for (final (id, label) in [('requests', '${staff ? 'Requests' : 'Requested'}${waiting.isEmpty ? '' : ' ${waiting.length}'}'), ('library', 'Add songs')])
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _tab = id),
                      child: Container(
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: _tab == id ? _blue : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                        child: Text(label, style: body(13, weight: FontWeight.w700, color: _tab == id ? Colors.white : P.cream.withValues(alpha: .65))),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _tab == 'requests'
                  ? (waiting.isEmpty
                      ? _empty(staff ? 'No one has asked for a song yet.' : 'No songs added yet. Pick one from Add songs.')
                      : ListView(children: [
                          for (final r in waiting)
                            _SongRow(
                              song: r.song,
                              right: Row(mainAxisSize: MainAxisSize.min, children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 72),
                                  child: Text(r.userId == s.myId ? 'You' : r.userName, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, color: P.muted)),
                                ),
                                if (staff || r.userId == s.myId)
                                  IconButton(
                                    icon: Icon(LucideIcons.trash2, size: 16, color: P.cream.withValues(alpha: .6)),
                                    onPressed: () async {
                                      final err = await widget.requests.remove(r.id);
                                      if (err != null && context.mounted) showToast(context, err);
                                    },
                                  ),
                              ]),
                            ),
                        ]))
                  : _Library(onPick: (song) async {
                      final msg = await widget.requests.add(song);
                      if (msg != null && context.mounted) showToast(context, msg);
                    }),
            ),
            // Now playing, and Music off for this phone
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
              decoration: const BoxDecoration(color: P.ink2, border: Border(top: BorderSide(color: P.line))),
              child: Row(children: [
                Expanded(
                  child: Text(now == null ? 'Nothing playing' : 'Now playing: ${now.title} · ${s.nameOf(now.userId)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8))),
                ),
                Text('Music', style: body(12, color: P.muted)),
                Switch(value: !s.musicOff, activeThumbColor: Colors.white, activeTrackColor: P.speak, onChanged: (v) => s.setMusicOff(!v)),
              ]),
            ),
          ]);
        },
      );

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 0),
        child: Column(children: [
          Icon(LucideIcons.disc3, size: 40, color: P.cream.withValues(alpha: .3)),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: body(13, color: P.muted)),
        ]),
      );
}

class _SongRow extends StatelessWidget {
  final Song song;
  final Widget right;
  const _SongRow({required this.song, required this.right});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(15, 10, 8, 10),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A2A8C), Color(0xFF1A0B11)]),
              border: Border.all(color: Colors.white.withValues(alpha: .15)),
            ),
            child: Icon(LucideIcons.disc3, size: 18, color: P.cream.withValues(alpha: .7)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700)),
              Text('${song.artist}${song.duration > 0 ? ' · ${mmss(song.duration)}' : ''} · ${song.sourceLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, color: P.muted)),
            ]),
          ),
          right,
        ]),
      );
}

class _Library extends StatefulWidget {
  final Future<void> Function(Song) onPick;
  const _Library({required this.onPick});
  @override
  State<_Library> createState() => _LibraryState();
}

class _LibraryState extends State<_Library> {
  String _source = 'ours';
  bool _jamendo = false;
  List<Song> _uploads = const [];
  final _q = TextEditingController();
  List<Song>? _rows;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Api.instance.call('/api/v1/music/sources', auth: true).then((d) {
      if (mounted && d is Map) setState(() => _jamendo = d['jamendo'] == true);
    }, onError: (_) {});
    Api.instance.call('/api/v1/music/songs', auth: true).then((d) {
      if (mounted && d is List) setState(() => _uploads = [for (final x in d) ?Song.read(x, 'upload')]);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.length < 2 || _busy) return;
    setState(() => _busy = true);
    try {
      final d = await Api.instance.call('/api/v1/music/search?source=$_source&q=${Uri.encodeQueryComponent(q)}', auth: true);
      final list = d is Map && d['results'] is List ? d['results'] as List : const [];
      if (mounted) setState(() => _rows = [for (final x in list) ?Song.read(x, _source)]);
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't search right now");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _add(Song s) => GestureDetector(
        onTap: () => widget.onPick(s),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(99)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(LucideIcons.plus, size: 14, color: Colors.white), const SizedBox(width: 4), Text('Add', style: body(12, weight: FontWeight.w700, color: Colors.white))]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final chips = [('ours', 'Panchayat'), ('audius', 'Audius'), if (_jamendo) ('jamendo', 'Jamendo')];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          for (final (id, label) in chips)
            Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 8),
              child: GestureDetector(
                onTap: () => setState(() {
                  _source = id;
                  _rows = null;
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _source == id ? _blue.withValues(alpha: .2) : Colors.transparent,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: _source == id ? _blue.withValues(alpha: .6) : Colors.white.withValues(alpha: .15)),
                  ),
                  child: Text(label, style: body(12.5, weight: FontWeight.w700, color: _source == id ? const Color(0xFF7FB6FF) : P.cream.withValues(alpha: .65))),
                ),
              ),
            ),
        ]),
      ),
      if (_source != 'ours')
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _q,
                maxLength: 60,
                onSubmitted: (_) => _search(),
                style: body(14),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'Search ${_source == 'audius' ? 'Audius' : 'Jamendo'}',
                  hintStyle: body(14, color: P.muted),
                  filled: true,
                  fillColor: P.surface,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: P.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: P.line)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _search,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(12)),
                child: _busy
                    ? const Padding(padding: EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(LucideIcons.search, size: 18, color: Colors.white),
              ),
            ),
          ]),
        ),
      Expanded(
        child: ListView(children: [
          for (final song in _source == 'ours' ? [...builtInSongs, ..._uploads] : (_rows ?? const <Song>[])) _SongRow(song: song, right: _add(song)),
          if (_source != 'ours' && _rows != null && _rows!.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('No songs found.', textAlign: TextAlign.center, style: body(13, color: P.muted))),
        ]),
      ),
    ]);
  }
}
