/// Music in a voice room (components/rooms/RoomMusic.tsx, useSongRequests.ts):
///  - the spinning-disc pill beside the top seats shows the song playing in the room (the call carries it as an audio
///    track named "music:(title)"), with a red count of song requests for the owner and admins;
///  - the songs sheet: songs people added for the room (GET/POST/DELETE /api/v1/voice-rooms/{id}/song-requests, live on
///    /topic/voice-rooms/{id}/songs) and the library to add from (Panchayat songs, uploads, and an Audius / Jamendo
///    search: /api/v1/music/songs, /api/v1/music/search, /api/v1/music/sources);
///  - "Music off" hides the pill and silences other people's songs on this phone.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart' show AudioPlayer, BytesSource;
import 'package:panchayat/features/gifts/ui/gift_overlay.dart' show giftSoundContext;
import 'package:flutter/services.dart' show MethodChannel;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/voice_rooms/state/room_music_player.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/shared/widgets/kit.dart';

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
        listenable: Listenable.merge([widget.s, widget.requests, ?widget.s.activePlayer]),
        builder: (context, _) {
          final s = widget.s;
          if (s.musicOff) return const SizedBox.shrink();
          // Like the web's MusicPill: your own song first, else what was last broadcast for the room
          // Only a song you actually have going counts as yours: one waiting in your list while someone else's song
          // is on air must not hide what the room is hearing
          final p = s.activePlayer;
          final mine = p != null && !p.othersPlaying && (p.playing || p.pos > 0) ? p.current : null;
          final title = mine?.title ?? s.nowPlaying?.title ?? s.airTitle;
          final playing = mine != null ? s.activePlayer!.playing : (s.nowPlaying != null || (s.airTitle != null && s.songOnAirPlaying));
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
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.fg(.15))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  RotationTransition(
                    turns: _spin,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A2D6B), Color(0xFF111111)]),
                        border: Border.all(color: P.fg(.2)),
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
  late String _tab = widget.s.isStaff ? 'ordered' : 'requests';

  Widget _iconBtn(IconData icon, VoidCallback onTap, {Color? color}) => IconButton(icon: Icon(icon, size: 16, color: color ?? P.cream.withValues(alpha: .6)), onPressed: onTap);

  Widget _orderBtn(String label, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(99)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(LucideIcons.plus, size: 14, color: Colors.white), const SizedBox(width: 4), Text(label, style: body(12, weight: FontWeight.w700, color: Colors.white))]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final player = widget.s.musicPlayer;
    return ListenableBuilder(
        listenable: Listenable.merge([widget.s, widget.requests, ?player]),
        builder: (context, _) {
          final s = widget.s;
          final staff = s.isStaff && player != null;
          final waiting = widget.requests.list;
          final now = s.nowPlaying;
          final tabs = staff
              ? [('ordered', 'Ordered'), ('requests', 'Requests${waiting.isEmpty ? '' : ' ${waiting.length}'}'), ('library', 'Library'), ('upload', 'Upload')]
              : [('requests', 'Requested${waiting.isEmpty ? '' : ' ${waiting.length}'}'), ('library', 'Add songs')];
          final tab = tabs.any((t) => t.$1 == _tab) ? _tab : tabs.first.$1;
          // What the room hears now, for everyone: your own song while it plays, else the room's broadcast
          final mineOn = player != null && !player.othersPlaying && (player.playing || player.pos > 0) ? player.current : null;
          final airTitle = mineOn?.title ?? now?.title ?? s.airTitle;
          final airSub = mineOn != null ? mineOn.artist : now != null ? s.nameOf(now.userId) : '';
          final airOn = mineOn != null ? player!.playing : (now != null || (s.airTitle != null && s.songOnAirPlaying));
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: _blue.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: _blue.withValues(alpha: .3))),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF3A2D6B), Color(0xFF111111)])),
                  child: const Icon(LucideIcons.disc3, size: 20, color: Color(0xFF7FB6FF)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(airTitle == null ? 'NOTHING PLAYING' : airOn ? 'NOW PLAYING' : 'PAUSED', style: body(10.5, weight: FontWeight.w800, color: const Color(0xFF7FB6FF))),
                    Text(airTitle == null ? 'Order a song to start the music' : '$airTitle${airSub.isEmpty ? '' : ' · $airSub'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, weight: FontWeight.w700)),
                  ]),
                ),
              ]),
            ),
            if (!staff)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: P.gold.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                child: Text('Add songs you like. The room owner and admins order and play them.', textAlign: TextAlign.center, style: body(12, weight: FontWeight.w600, color: P.gold)),
              ),
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
              child: Row(children: [
                for (final (id, label) in tabs)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _tab = id),
                      child: Container(
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: tab == id ? _blue : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w700, color: tab == id ? Colors.white : P.cream.withValues(alpha: .65))),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: switch (tab) {
                'ordered' => player!.queue.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(24, 40, 24, 0),
                        child: Column(children: [
                          Icon(LucideIcons.disc3, size: 40, color: P.cream.withValues(alpha: .3)),
                          const SizedBox(height: 8),
                          Text('No songs yet. Order one from the Library.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
                          const SizedBox(height: 12),
                          _orderBtn('Order a song', () => setState(() => _tab = 'library')),
                        ]),
                      )
                    : ListView(children: [
                        for (final (i, id) in player.queue.indexed)
                          if (player.songById(id) case final song?)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => player.playAt(i),
                              child: Container(
                                color: i == player.index ? _blue.withValues(alpha: .12) : Colors.transparent,
                                child: _SongRow(
                                  song: song,
                                  right: Row(mainAxisSize: MainAxisSize.min, children: [
                                    _iconBtn(LucideIcons.heart, () => player.toggleFavourite(id), color: player.favourites.contains(id) ? P.pink : null),
                                    _iconBtn(LucideIcons.trash2, () => player.removeFromQueue(i)),
                                  ]),
                                ),
                              ),
                            ),
                      ]),
                'requests' => waiting.isEmpty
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
                              if (staff) ...[
                                const SizedBox(width: 6),
                                _orderBtn('Order', () {
                                  player.order(player.songById(r.song.id) ?? r.song);
                                  widget.requests.remove(r.id);
                                }),
                              ],
                              if (staff || r.userId == s.myId)
                                _iconBtn(LucideIcons.trash2, () async {
                                  final err = await widget.requests.remove(r.id);
                                  if (err != null && context.mounted) showToast(context, err);
                                }),
                            ]),
                          ),
                      ]),
                'upload' => _Upload(player: player!),
                _ => _Library(
                    label: staff ? 'Order' : 'Add',
                    onPick: (song) async {
                      if (staff) {
                        player.order(song);
                        return;
                      }
                      final msg = await widget.requests.add(song);
                      if (msg != null && context.mounted) showToast(context, msg);
                    }),
              },
            ),
            if (staff)
              _PlayerBar(p: player, bottom: MediaQuery.paddingOf(context).bottom)
            else
              // Now playing, and Music off for this phone
              Container(
                padding: EdgeInsets.fromLTRB(16, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
                decoration: BoxDecoration(color: P.ink2, border: Border(top: BorderSide(color: P.line))),
                child: Row(children: [
                  Expanded(
                    child: Text(now != null ? 'Now playing: ${now.title} · ${s.nameOf(now.userId)}' : s.airTitle != null ? 'Now playing: ${s.airTitle}' : 'Nothing playing', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8))),
                  ),
                  Text('Music', style: body(12, color: P.muted)),
                  Switch(value: !s.musicOff, activeThumbColor: Colors.white, activeTrackColor: P.speak, onChanged: (v) => s.setMusicOff(!v)),
                ]),
              ),
          ]);
        },
      );
  }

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
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A2A8C), P.maroonBottom]),
              border: Border.all(color: P.fg(.15)),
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
  final String label;
  const _Library({required this.onPick, this.label = 'Add'});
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
          child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(LucideIcons.plus, size: 14, color: Colors.white), const SizedBox(width: 4), Text(widget.label, style: body(12, weight: FontWeight.w700, color: Colors.white))]),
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
                    border: Border.all(color: _source == id ? _blue.withValues(alpha: .6) : P.fg(.15)),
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
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.line)),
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

/* ---------------- the owner's player (RoomMusic.tsx Player) ---------------- */

class _PlayerBar extends StatelessWidget {
  final RoomMusicPlayer p;
  final double bottom;
  const _PlayerBar({required this.p, required this.bottom});

  @override
  Widget build(BuildContext context) {
    final c = p.current;
    final dur = (c?.duration ?? 0).toDouble();
    final max = dur > 0 ? dur : 1.0;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + bottom),
      decoration: BoxDecoration(color: P.ink2, border: Border(top: BorderSide(color: P.line))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(c == null ? 'Nothing playing' : '${c.title} · ${c.artist}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8))),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6), overlayShape: SliderComponentShape.noOverlay),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Slider(value: p.pos.clamp(0.0, max), max: max, activeColor: _blue, onChanged: c == null ? null : (v) => p.seek(v)),
          ),
        ),
        Row(children: [
          Text(mmss(p.pos.round()), style: body(11, color: P.muted)),
          const Spacer(),
          Text(mmss(dur.round()), style: body(11, color: P.muted)),
        ]),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
            onPressed: () => p.setRepeat(!p.repeat),
            icon: Icon(LucideIcons.repeat1, size: 18, color: p.repeat ? const Color(0xFF7FB6FF) : P.cream.withValues(alpha: .6)),
            style: IconButton.styleFrom(backgroundColor: p.repeat ? _blue.withValues(alpha: .2) : Colors.transparent),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: c == null ? null : p.toggle,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c == null ? P.cream.withValues(alpha: .1) : _blue),
              child: Icon(p.playing ? LucideIcons.pause : LucideIcons.play, size: 20, color: c == null ? P.muted : Colors.white),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(onPressed: c == null ? null : p.next, icon: Icon(LucideIcons.skipForward, size: 18, color: P.cream.withValues(alpha: c == null ? .25 : .75))),
          const SizedBox(width: 4),
          Icon(LucideIcons.volume2, size: 16, color: P.cream.withValues(alpha: .6)),
          SizedBox(
            width: 90,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6), overlayShape: SliderComponentShape.noOverlay),
              child: Slider(value: p.volume, divisions: 20, activeColor: _blue, onChanged: p.setVolume),
            ),
          ),
        ]),
      ]),
    );
  }
}

/* ---------------- upload your song (RoomMusic.tsx UploadTab) ---------------- */

class _Upload extends StatefulWidget {
  final RoomMusicPlayer player;
  const _Upload({required this.player});
  @override
  State<_Upload> createState() => _UploadState();
}

class _UploadState extends State<_Upload> {
  ({String name, Uint8List? bytes})? _file;
  static const _files = MethodChannel('panchayat/files');
  final _title = TextEditingController();
  final _artist = TextEditingController();
  bool _rights = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.player.refreshSongs();
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final r = await _files.invokeMethod<Map<Object?, Object?>>('pickAudio').catchError((_) => null);
    if (r == null || !mounted) return;
    final f = (name: '${r['name'] ?? 'song.mp3'}', bytes: r['bytes'] is Uint8List ? r['bytes'] as Uint8List : null);
    setState(() {
      _file = f;
      if (_title.text.trim().isEmpty) _title.text = f.name.replaceFirst(RegExp(r'\.[^.]+$'), '').replaceAll(RegExp(r'[-_]+'), ' ');
    });
  }

  /// The song's length in seconds (the web reads it from an <audio> element; 0 when it can't be read).
  Future<int> _duration(Uint8List bytes, String name) async {
    final a = AudioPlayer();
    try {
      // Only reads the length: never takes the audio focus from the room's call
      await a.setAudioContext(giftSoundContext);
      await a.setSource(BytesSource(bytes, mimeType: name.toLowerCase().endsWith('.m4a') ? 'audio/mp4' : 'audio/mpeg'));
      final d = await a.getDuration().timeout(const Duration(seconds: 5));
      return d?.inSeconds ?? 0;
    } catch (_) {
      return 0;
    } finally {
      unawaited(a.dispose());
    }
  }

  Future<void> _submit() async {
    final f = _file;
    final bytes = f?.bytes;
    if (f == null || bytes == null || _title.text.trim().isEmpty || !_rights || _busy) return;
    setState(() => _busy = true);
    final ok = await widget.player.upload(name: f.name, bytes: bytes, title: _title.text, artist: _artist.text, duration: await _duration(bytes, f.name));
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) {
        _file = null;
        _title.clear();
        _artist.clear();
        _rights = false;
      }
    });
  }

  InputDecoration _deco(String hint) => InputDecoration(
        counterText: '',
        hintText: hint,
        hintStyle: body(14, color: P.muted),
        filled: true,
        fillColor: P.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.line)),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final can = _file != null && _title.text.trim().isNotEmpty && _rights && !_busy;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
        Text('Upload your song (MP3 or M4A). It goes live for everyone right away. Only upload music you made or have the rights to; songs that break this are removed.',
            style: body(12.5, color: P.muted)),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _pick,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(color: _blue.withValues(alpha: .05), borderRadius: BorderRadius.circular(16), border: Border.all(color: _blue.withValues(alpha: .6))),
            child: Row(children: [
              const Icon(LucideIcons.upload, size: 20, color: Color(0xFF7FB6FF)),
              const SizedBox(width: 12),
              Expanded(child: Text(_file?.name ?? 'Choose an MP3 or M4A (up to $maxSongMb MB)', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, weight: FontWeight.w600))),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        TextField(controller: _title, maxLength: 60, style: body(14), decoration: _deco('Song title'), onChanged: (_) => setState(() {})),
        const SizedBox(height: 8),
        TextField(controller: _artist, maxLength: 60, style: body(14), decoration: _deco('Artist')),
        const SizedBox(height: 8),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _rights = !_rights),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 24, height: 24, child: Checkbox(value: _rights, onChanged: (v) => setState(() => _rights = v == true), activeColor: _blue)),
            const SizedBox(width: 8),
            Expanded(child: Text('I made this song or I have the right to share it.', style: body(12, color: P.cream.withValues(alpha: .75)))),
          ]),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: can ? _submit : null,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: can ? _blue : P.cream.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
            child: Text(_busy ? 'Uploading…' : 'Upload song', style: body(14, weight: FontWeight.w700, color: can ? Colors.white : P.muted)),
          ),
        ),
        if (p.mine.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('YOUR SONGS', style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5)),
          const SizedBox(height: 8),
          for (final c in p.mine)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700)),
                      Text('${c.artist}${c.duration > 0 ? ' · ${mmss(c.duration)}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, color: P.muted)),
                    ]),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFF3DDC84).withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                    child: Text('Live ✓', style: body(11, weight: FontWeight.w700, color: const Color(0xFF3DDC84))),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  GestureDetector(onTap: () => p.order(c), child: Text('Order in this room', style: body(11.5, weight: FontWeight.w600, color: const Color(0xFF7FB6FF)))),
                  const Spacer(),
                  GestureDetector(
                    onTap: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (d) => AlertDialog(
                          content: Text('Remove "${c.title}" for everyone?'),
                          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Remove'))],
                        ),
                      );
                      if (ok == true) await p.removeSong(c.id);
                    },
                    child: Text('Remove', style: body(11.5, weight: FontWeight.w600, color: const Color(0xFFFF8A8F))),
                  ),
                ]),
              ]),
            ),
        ],
      ]),
    );
  }
}
