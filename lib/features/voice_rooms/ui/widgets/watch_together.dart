/// YouTube Watch Together (components/rooms/WatchTogetherRoom.tsx, YouTubePlayer.tsx, AddVideoModal.tsx and
/// lib/app/youtube.ts). The room's "video" mode: the owner, co-owners and admins pick a YouTube video, and everyone's
/// player follows the room's shared play state (same video, same moment, playing or paused).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:panchayat/core/network/api_client.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/voice_rooms/state/room_media.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

/* ---------------- YouTube helpers ---------------- */

final _idRe = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// The video ID from the link shapes YouTube shares: watch?v=, youtu.be/, /shorts/, /embed/, /live/, m. and music.
/// hosts. Null for anything else (playlists without a video, channels, other sites).
String? parseYouTubeId(String input) {
  final raw = input.trim();
  if (raw.isEmpty) return null;
  if (_idRe.hasMatch(raw)) return raw;
  final uri = Uri.tryParse(RegExp(r'^https?://', caseSensitive: false).hasMatch(raw) ? raw : 'https://$raw');
  if (uri == null || uri.host.isEmpty) return null;
  final host = uri.host.replaceFirst(RegExp(r'^(www\.|m\.|music\.)'), '');
  final parts = uri.path.split('/');
  if (host == 'youtu.be') {
    final id = parts.length > 1 ? parts[1] : '';
    return _idRe.hasMatch(id) ? id : null;
  }
  if (host != 'youtube.com' && host != 'youtube-nocookie.com') return null;
  final v = uri.queryParameters['v'];
  if (v != null && _idRe.hasMatch(v)) return v;
  if (parts.length > 2 && const ['shorts', 'embed', 'live', 'v'].contains(parts[1]) && _idRe.hasMatch(parts[2])) return parts[2];
  return null;
}

String thumbnailUrl(String id) => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
String watchUrl(String id) => 'https://www.youtube.com/watch?v=$id';

/// Title lookup through YouTube's public oEmbed: "blocked" (private / not embeddable), "missing", the title and
/// author, or null when the lookup couldn't run.
Future<Object?> fetchVideoMeta(String id) async {
  try {
    final d = await Api.instance.external('https://www.youtube.com/oembed?format=json&url=${Uri.encodeComponent(watchUrl(id))}', timeout: const Duration(seconds: 4));
    return (d is Map && d['title'] is String ? d['title'] as String : 'YouTube video', d is Map && d['author_name'] is String ? d['author_name'] as String : '');
  } on ApiError catch (e) {
    if (e.status == 401 || e.status == 403) return 'blocked';
    if (e.status == 404 || e.status == 400) return 'missing';
    return null;
  } catch (_) {
    return null;
  }
}

String playerErrorMessage(int code) => switch (code) {
  2 => "That link doesn't point to a valid video.",
  5 => "This video can't be played in the embedded player.",
  100 => 'This video was removed or is private.',
  101 || 150 || 153 => "The owner doesn't allow this video to play outside YouTube, or it's age-restricted.",
  _ => "This video couldn't be played here.",
};

const sampleVideos = [('aqz-KE-bpKQ', 'Big Buck Bunny'), ('eRsGyueVLvQ', 'Sintel'), ('R6MlUcmOul8', 'Tears of Steel')];

/// The YouTube play logo: a red rounded rectangle with a white triangle.
class YouTubeMark extends StatelessWidget {
  final double width, height;
  const YouTubeMark({super.key, this.width = 40, this.height = 28});
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(width, height), painter: _Mark());
}

class _Mark extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 28;
    c.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(5 * k)), Paint()..color = const Color(0xFFFF0033));
    c.drawPath(
      Path()
        ..moveTo(11 * k, 5.5 * s.height / 20)
        ..lineTo(19 * k, 10 * s.height / 20)
        ..lineTo(11 * k, 14.5 * s.height / 20)
        ..close(),
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/* ---------------- the player ---------------- */

/// YouTube's own embed player, following the room: same position (within 2 s), playing or paused. If you may control
/// it (owner, co-owner, admin), your play / pause / jump goes to everyone; anyone else snaps back to the room.
class YouTubePlayerView extends StatefulWidget {
  final RoomMediaController media;
  final bool canControl;
  final VoidCallback onChooseAnother;

  /// A video only this phone plays (it doesn't follow the room).
  final String? localId;
  const YouTubePlayerView({super.key, required this.media, required this.canControl, required this.onChooseAnother, this.localId});
  @override
  State<YouTubePlayerView> createState() => _YouTubePlayerViewState();
}

class _YouTubePlayerViewState extends State<YouTubePlayerView> {
  late final WebViewController _web;
  String? _videoId;
  String _key = '';
  bool _ready = false;
  int? _error;
  int _quietUntil = 0;
  Timer? _drift;

  RoomMediaController get m => widget.media;

  @override
  void initState() {
    super.initState();
    final PlatformWebViewControllerCreationParams params = WebViewPlatform.instance is WebKitWebViewPlatform
        ? WebKitWebViewControllerCreationParams(allowsInlineMediaPlayback: true, mediaTypesRequiringUserAction: const {})
        : const PlatformWebViewControllerCreationParams();
    _web = WebViewController.fromPlatformCreationParams(params)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('Bridge', onMessageReceived: (msg) => _onBridge(msg.message));
    if (_web.platform is AndroidWebViewController) {
      (_web.platform as AndroidWebViewController).setMediaPlaybackRequiresUserGesture(false);
    }
    m.addListener(_changed);
    RoomSession.silent.addListener(_hush);
    _load();
    _drift = Timer.periodic(const Duration(seconds: 5), (_) => _follow());
  }

  @override
  void dispose() {
    m.removeListener(_changed);
    RoomSession.silent.removeListener(_hush);
    _drift?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(YouTubePlayerView old) {
    super.didUpdateWidget(old);
    if (_wanted != _videoId) {
      _load();
    } else if (old.localId != widget.localId) {
      _follow(); // the room's copy took over
    }
  }

  String? get _wanted => widget.localId ?? m.video?.id;

  /// The room's speaker button silences the video too.
  void _hush() {
    if (_ready) _web.runJavaScript(RoomSession.silent.value ? 'player.mute()' : 'player.unMute()').catchError((_) {});
  }

  void _changed() {
    if (_wanted != _videoId) {
      _load();
    } else if (m.syncKey != _key) {
      _key = m.syncKey;
      _follow();
    }
  }

  void _load() {
    final id = _wanted;
    _videoId = id;
    _key = m.syncKey;
    _ready = false;
    if (mounted) setState(() => _error = null);
    if (id == null) return;
    _web.loadHtmlString(_html(id), baseUrl: 'https://panchayat.world');
  }

  static String _html(String id) => '''<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p,iframe{width:100%;height:100%;border:0;display:block}</style></head>
<body><div id="p"></div><script>
var player=null;
function send(t,d){try{Bridge.postMessage(JSON.stringify({t:t,d:d,time:player&&player.getCurrentTime?player.getCurrentTime():0}))}catch(e){}}
function info(){return JSON.stringify([player&&player.getCurrentTime?player.getCurrentTime():0,player&&player.getPlayerState?player.getPlayerState():-1])}
function onYouTubeIframeAPIReady(){player=new YT.Player('p',{videoId:'$id',host:'https://www.youtube-nocookie.com',width:'100%',height:'100%',
playerVars:{playsinline:1,rel:0,modestbranding:1,origin:'https://panchayat.world'},
events:{onReady:function(){send('ready')},onError:function(e){send('error',e.data)},onStateChange:function(e){send('state',e.data)}}})}
var tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';tag.onerror=function(){send('fail')};document.head.appendChild(tag);
setTimeout(function(){if(!window.YT||!YT.Player)send('fail')},8000);
</script></body></html>''';

  void _onBridge(String raw) {
    final d = jsonDecode(raw);
    if (d is! Map) return;
    switch (d['t']) {
      case 'ready':
        _ready = true;
        if (RoomSession.silent.value) _hush();
        _follow();
      case 'error':
        if (mounted) setState(() => _error = d['d'] is num ? (d['d'] as num).toInt() : -1);
      case 'fail':
        // The player script couldn't load: YouTube's plain embed instead
        if (!_ready && _videoId != null) _web.loadRequest(Uri.parse('https://www.youtube-nocookie.com/embed/$_videoId?playsinline=1&rel=0'));
      case 'state':
        final st = d['d'] is num ? (d['d'] as num).toInt() : -1;
        if (DateTime.now().millisecondsSinceEpoch < _quietUntil || (st != 1 && st != 2) || m.video == null || widget.localId != null) return;
        if (widget.canControl) {
          final at = d['time'] is num ? (d['time'] as num).toDouble() : 0.0;
          m.control(st == 1 ? 'play' : 'pause', at).then((e) {
            if (e != null && mounted) showToast(context, e);
          });
        } else {
          Future.delayed(const Duration(milliseconds: 300), _follow);
        }
    }
  }

  /// Line the player up with the room.
  Future<void> _follow() async {
    final v = m.video;
    if (!_ready || v == null || !mounted || widget.localId != null) return;
    _quietUntil = DateTime.now().millisecondsSinceEpoch + 1500;
    try {
      var r = await _web.runJavaScriptReturningResult('info()');
      var s = r is String ? r : '$r';
      if (s.startsWith('"')) s = jsonDecode(s) as String;
      final l = jsonDecode(s) as List;
      final have = (l[0] as num).toDouble();
      final state = (l[1] as num).toInt();
      final want = max(0.0, m.positionNow());
      if ((have - want).abs() > 2) await _web.runJavaScript('player.seekTo($want,true)');
      if (v.playing && state != 1 && state != 3) await _web.runJavaScript('player.playVideo()');
      if (!v.playing && (state == 1 || state == 3)) await _web.runJavaScript('player.pauseVideo()');
    } catch (_) {
      // the page is still loading
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Stack(children: [
      Positioned.fill(child: WebViewWidget(controller: _web)),
      if (_error case final code?)
        Positioned.fill(
          child: Container(
            color: const Color(0xF20C0B0F),
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text("Can't play this video here", style: body(14, weight: FontWeight.w700)),
              const SizedBox(height: 10),
              Text(playerErrorMessage(code), textAlign: TextAlign.center, style: body(12, color: P.muted, height: 1.3)),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _Pill(icon: LucideIcons.refreshCw, label: 'Choose another', color: P.coral, onTap: widget.onChooseAnother),
                const SizedBox(width: 8),
                _Pill(
                  icon: LucideIcons.externalLink,
                  label: 'Open on YouTube',
                  color: P.cream.withValues(alpha: .1),
                  trailing: true,
                  onTap: () => launchUrl(Uri.parse(watchUrl(_videoId ?? '')), mode: LaunchMode.externalApplication),
                ),
              ]),
            ]),
          ),
        ),
    ]),
  );
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool trailing;
  final VoidCallback onTap;
  const _Pill({required this.icon, required this.label, required this.color, required this.onTap, this.trailing = false});
  @override
  Widget build(BuildContext context) {
    final i = Icon(icon, size: 14, color: P.cream);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!trailing) ...[i, const SizedBox(width: 6)],
          Text(label, style: body(12, weight: FontWeight.w700, color: P.cream)),
          if (trailing) ...[const SizedBox(width: 6), i],
        ]),
      ),
    );
  }
}

/* ---------------- the top of the room ---------------- */

/// The player (or the "choose a video" card before one is picked), the title row and the mode switch.
class WatchStage extends StatelessWidget {
  final RoomMediaController media;
  final bool canPick;
  final VoidCallback onAdd;
  final void Function(String?) toast;
  const WatchStage({super.key, required this.media, required this.canPick, required this.onAdd, required this.toast});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: media,
    builder: (context, _) {
      final v = media.video;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: v != null
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(color: const Color(0xFF0C0B0F), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                        child: YouTubePlayerView(media: media, canControl: canPick, onChooseAnother: onAdd),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      const YouTubeMark(width: 24, height: 16),
                      const SizedBox(width: 8),
                      Expanded(child: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w600))),
                      if (canPick)
                        GestureDetector(
                          onTap: onAdd,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(99)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(LucideIcons.refreshCw, size: 12, color: P.cream),
                              const SizedBox(width: 4),
                              Text('Change', style: body(11, weight: FontWeight.w700)),
                            ]),
                          ),
                        ),
                    ]),
                  ])
                : Container(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                    decoration: BoxDecoration(color: const Color(0xFF1C1B21), borderRadius: BorderRadius.circular(22), border: Border.all(color: P.fg(.06))),
                    child: Column(children: [
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const YouTubeMark(),
                        const SizedBox(width: 6),
                        Text('YouTube', style: display(22, weight: FontWeight.w700, letterSpacing: -.6)),
                      ]),
                      const SizedBox(height: 16),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(
                          canPick ? 'Choose a YouTube video to watch and chat with friends in the room' : 'Owner, co-owner ya admin video lagayenge. Tab tak room mein chat karo.',
                          textAlign: TextAlign.center,
                          style: body(14, color: P.cream.withValues(alpha: .75), height: 1.35),
                        ),
                      ),
                      if (canPick) ...[
                        const SizedBox(height: 20),
                        _Press(
                          onTap: onAdd,
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            decoration: BoxDecoration(
                              color: const Color(0xFF14B8A6),
                              borderRadius: BorderRadius.circular(99),
                              boxShadow: const [BoxShadow(color: Color(0xCC14B8A6), blurRadius: 24, offset: Offset(0, 10), spreadRadius: -10)],
                            ),
                            child: Center(widthFactor: 1, child: Text('Add a video', style: body(14.5, weight: FontWeight.w700, color: Colors.white))),
                          ),
                        ),
                      ],
                    ]),
                  ),
          ),
          // Mode switch
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(children: [
              if (canPick)
                _Press(
                  onTap: () async => toast(await media.setMode('VOICE')),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(color: P.cream.withValues(alpha: .08), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.lineStrong)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(LucideIcons.audioLines, size: 14, color: P.cream),
                      const SizedBox(width: 6),
                      Text('Back to voice room', style: body(11.5, weight: FontWeight.w700)),
                    ]),
                  ),
                )
              else
                Text('YouTube mode', style: body(11, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
              const Spacer(),
              Text('Plays on your device · not synced', style: body(10.5, color: P.muted)),
            ]),
          ),
        ],
      );
    },
  );
}

/* ---------------- Add a YouTube video ---------------- */

/// [onAdd] takes the picked video instead of setting it for the room (the couple's screen).
Future<void> openAddVideo(BuildContext context, RoomMediaController media, {Future<void> Function(String id, String title)? onAdd}) =>
    openSheet<void>(context, title: 'Add a YouTube video', builder: (_) => _AddVideo(media: media, onAdd: onAdd));

class _AddVideo extends StatefulWidget {
  final RoomMediaController media;
  final Future<void> Function(String id, String title)? onAdd;
  const _AddVideo({required this.media, this.onAdd});
  @override
  State<_AddVideo> createState() => _AddVideoState();
}

class _AddVideoState extends State<_AddVideo> {
  final _url = TextEditingController();

  /// idle, invalid, checking, ok, blocked or missing.
  String _state = 'idle';
  String? _id, _title, _author;
  int _run = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _url.addListener(_check);
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  // Checked as you type or paste
  void _check() {
    final run = ++_run;
    final text = _url.text;
    final id = text.trim().isEmpty ? null : parseYouTubeId(text);
    if (id == null) {
      setState(() {
        _state = text.trim().isEmpty ? 'idle' : 'invalid';
        _id = null;
      });
      return;
    }
    if (id == _id && _state != 'invalid') return;
    setState(() {
      _state = 'checking';
      _id = id;
    });
    fetchVideoMeta(id).then((meta) {
      if (!mounted || run != _run) return;
      setState(() {
        if (meta == 'blocked' || meta == 'missing') {
          _state = meta as String;
        } else {
          // If the lookup couldn't run, still allow it: the player reports real errors
          final t = meta is (String, String) ? meta : null;
          _state = 'ok';
          _title = t?.$1 ?? sampleVideos.where((v) => v.$1 == id).map((v) => v.$2).firstOrNull ?? 'YouTube video';
          _author = t?.$2 ?? '';
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final ok = _state == 'ok';
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
            child: Row(children: [
              Icon(LucideIcons.link2, size: 18, color: P.muted),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _url,
                  autofocus: true,
                  keyboardType: TextInputType.url,
                  style: body(14),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    hintText: 'Paste a YouTube link or search',
                    hintStyle: body(14, color: P.muted.withValues(alpha: .7)),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          Text('Works with youtube.com/watch, youtu.be, Shorts and live links.', style: body(11, color: P.muted)),
          if (_state == 'invalid' && !RegExp(r'[/.]').hasMatch(_url.text))
            // Words, not a link: look for the video or song on YouTube, then copy its link back here
            GestureDetector(
              onTap: () => launchUrl(Uri.parse('https://www.youtube.com/results?search_query=${Uri.encodeComponent(_url.text.trim())}'), mode: LaunchMode.externalApplication),
              child: Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  Icon(LucideIcons.search, size: 16, color: P.muted),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Search YouTube for “${_url.text.trim()}”', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w600))),
                  Icon(LucideIcons.externalLink, size: 14, color: P.muted),
                ]),
              ),
            )
          else if (_state == 'invalid')
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(children: [
                const Icon(LucideIcons.triangleAlert, size: 16, color: Color(0xFFFFB0B4)),
                const SizedBox(width: 6),
                Text("That doesn't look like a YouTube video link.", style: body(12.5, color: const Color(0xFFFFB0B4))),
              ]),
            ),
          if (_id case final id?)
            Container(
              margin: const EdgeInsets.only(top: 12),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(fit: StackFit.expand, children: [
                    ColoredBox(
                      color: Colors.black,
                      child: netImage(cacheWidth: 720, 
                        thumbnailUrl(id),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -.2), colors: [Color(0xFF2A1A22), Color(0xFF0C0B0F)], stops: [0, .7])),
                          child: const Center(child: YouTubeMark(width: 48, height: 32)),
                        ),
                      ),
                    ),
                    if (_state == 'checking')
                      ColoredBox(
                        color: Color(0x66000000),
                        child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: P.cream))),
                      ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: switch (_state) {
                    'ok' => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_title ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600)),
                      if ((_author ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(_author!, style: body(11, color: P.muted))),
                    ]),
                    'blocked' => Text("This video is private or its owner doesn't allow it to play in other apps.", style: body(12.5, color: const Color(0xFFFFB0B4))),
                    'missing' => Text("This video couldn't be found. It may have been removed.", style: body(12.5, color: const Color(0xFFFFB0B4))),
                    _ => Text('Checking video…', style: body(12.5, color: P.muted)),
                  },
                ),
              ]),
            ),
          if (_state == 'idle') ...[
            const SizedBox(height: 16),
            Text('TRY A SAMPLE', style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (id, title) in sampleVideos)
                GestureDetector(
                  onTap: () => _url.text = 'https://youtu.be/$id',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(99)),
                    child: Text(title, style: body(12, weight: FontWeight.w600)),
                  ),
                ),
            ]),
          ],
          const SizedBox(height: 20),
          Opacity(
            opacity: ok ? 1 : .45,
            child: _PrimaryButton(
              label: _busy ? 'Adding…' : 'Add to room',
              onTap: !ok || _busy
                  ? null
                  : () async {
                      if (widget.onAdd case final add?) {
                        Navigator.pop(context);
                        unawaited(add(_id!, _title ?? 'YouTube video'));
                        return;
                      }
                      setState(() => _busy = true);
                      final err = await widget.media.setVideo(_id!, _title ?? 'YouTube video');
                      if (!context.mounted) return;
                      if (err != null) showToast(context, err);
                      Navigator.pop(context);
                    },
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              'Playback is local to your device in this preview. Syncing with others needs a live service.',
              textAlign: TextAlign.center,
              style: body(11, color: P.muted, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shrinks a little while pressed (whileTap scale .95).
class _Press extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Press({required this.child, this.onTap});
  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTapDown: (_) => setState(() => _down = true),
    onTapCancel: () => setState(() => _down = false),
    onTapUp: (_) => setState(() => _down = false),
    onTap: widget.onTap,
    child: AnimatedScale(scale: _down ? .95 : 1, duration: const Duration(milliseconds: 100), child: widget.child),
  );
}

/// The web's primary button (pink to orange, with a pressed-in edge), large size.
class _PrimaryButton extends StatefulWidget {
  final String label;
  final VoidCallback? onTap;
  const _PrimaryButton({required this.label, this.onTap});
  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
    onTapCancel: () => setState(() => _down = false),
    onTapUp: (_) => setState(() => _down = false),
    onTap: widget.onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 80),
      height: 48,
      transform: Matrix4.translationValues(0, _down ? 2 : 0, 0),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: const LinearGradient(colors: [Color(0xFFFF3D8B), Color(0xFFFF7A45)]),
        boxShadow: [
          BoxShadow(color: const Color(0xFFA3204F), offset: Offset(0, _down ? 2 : 4)),
          const BoxShadow(color: Color(0xB3FF3D8B), blurRadius: 22, offset: Offset(0, 12), spreadRadius: -10),
        ],
      ),
      child: Text(widget.label, style: body(15, weight: FontWeight.w800, color: Colors.white)),
    ),
  );
}
