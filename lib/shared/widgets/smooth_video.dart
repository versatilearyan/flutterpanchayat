/// A video that plays the app's way (components/ui/SmoothVideo.tsx): no control bar. It plays by itself (muted,
/// looping) only while at least half of it is on screen and pauses when scrolled away, so a feed of videos stays
/// smooth. Tap = pause / play, the speaker button = sound on / off, a thin line shows the progress, and a spinner
/// shows while it's loading.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:video_player/video_player.dart';

class SmoothVideo extends StatefulWidget {
  final String url;
  final bool sound;
  final BoxFit fit;
  const SmoothVideo({super.key, required this.url, this.sound = false, this.fit = BoxFit.cover});

  @override
  State<SmoothVideo> createState() => _SmoothVideoState();
}

class _SmoothVideoState extends State<SmoothVideo> with WidgetsBindingObserver {
  /// Made the first time the video comes on screen (a feed doesn't open a player for every video it builds:
  /// fewer decoders running, less heat and data).
  VideoPlayerController? _ctl;
  VideoPlayerController get _c => _ctl!;
  late bool _muted = !widget.sound;
  bool _userPaused = false, _visible = false, _ready = false, _failed = false, _appOn = true;
  ScrollPosition? _scroll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _open() {
    if (_ctl != null) return;
    _ctl = VideoPlayerController.networkUrl(Uri.parse(widget.url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true))
      ..setLooping(true)
      ..setVolume(_muted ? 0 : 1)
      ..addListener(_tick);
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _apply();
    }).catchError((Object _) {
      if (mounted) setState(() => _failed = true);
    });
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context)?.position;
    if (p != _scroll) {
      _scroll?.removeListener(_check);
      _scroll = p?..addListener(_check);
    }
    // A hidden tab or a page pushed over this one: TickerMode is off
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appOn = state == AppLifecycleState.resumed;
    _apply();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_check);
    _ctl
      ?..removeListener(_tick)
      ..dispose();
    super.dispose();
  }

  var _lastPos = Duration.zero;
  bool _lastPlaying = false, _lastBuffering = false;

  /// Repaints only when what's drawn changes (progress line, spinner, play icon), not on every video frame.
  void _tick() {
    final v = _c.value;
    final moved = (v.position - _lastPos).inMilliseconds.abs() > 200;
    if (moved || v.isPlaying != _lastPlaying || v.isBuffering != _lastBuffering) {
      _lastPos = v.position;
      _lastPlaying = v.isPlaying;
      _lastBuffering = v.isBuffering;
      if (mounted) setState(() {});
    }
  }

  /// At least half of the video on screen, inside its scroll view and on the visible page.
  void _check() {
    if (!mounted) return;
    var on = TickerMode.valuesOf(context).enabled;
    final box = context.findRenderObject();
    if (on && box is RenderBox && box.hasSize && box.attached) {
      final top = box.localToGlobal(Offset.zero).dy, h = box.size.height;
      final screen = MediaQuery.sizeOf(context).height;
      final shown = (top + h).clamp(0.0, screen) - top.clamp(0.0, screen);
      on = h > 0 && shown / h >= .5;
    }
    if (on != _visible) {
      _visible = on;
      if (on) _open();
      _apply();
    }
  }

  void _apply() {
    if (!_ready || _ctl == null) return;
    if (_visible && _appOn && !_userPaused) {
      _c.play();
    } else {
      _c.pause();
    }
  }

  void _togglePlay() {
    _userPaused = _c.value.isPlaying;
    _apply();
    setState(() {});
  }

  void _toggleSound() {
    _muted = !_muted;
    _ctl?.setVolume(_muted ? 0 : 1);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_ctl == null) return const ColoredBox(color: Colors.black);
    final v = _c.value;
    final dur = v.duration.inMilliseconds;
    final progress = dur > 0 ? (v.position.inMilliseconds / dur).clamp(0.0, 1.0) : 0.0;
    return GestureDetector(
      onTap: _ready ? _togglePlay : null,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
          if (_ready) FittedBox(fit: widget.fit, clipBehavior: Clip.hardEdge, child: SizedBox(width: v.size.width, height: v.size.height, child: VideoPlayer(_c))),
          if (_failed)
            const Center(child: Icon(LucideIcons.videoOff, color: Colors.white54, size: 32))
          else if (!_ready || v.isBuffering)
            const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white70))),
          if (_ready && _userPaused)
            const Center(child: CircleAvatar(radius: 26, backgroundColor: Colors.black54, child: Icon(LucideIcons.play, color: Colors.white))),
          if (_ready)
            Positioned(
              right: 10,
              bottom: 12,
              child: GestureDetector(
                onTap: _toggleSound,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black54),
                  child: Icon(_muted ? LucideIcons.volumeX : LucideIcons.volume2, size: 16, color: Colors.white),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: progress, child: Container(height: 2.5, color: Colors.white.withValues(alpha: .85)))),
          ),
        ]),
      ),
    );
  }
}
