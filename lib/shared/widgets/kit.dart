/// Shared pieces for the full-screen pages (components/ui/kit.tsx ScreenHeader, BottomSheet) and the media the
/// server sends (pictures, SVG and SVGA animations: components/market/ShopProductAsset.tsx).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kReleaseMode;

import 'package:panchayat/shared/widgets/svga_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:video_player/video_player.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/chat/state/chat_store.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

/// Opens a full-screen page over the tabs (the web's push(screen)). Chat stays reachable from inside it.
ChatStore? _chatOf(BuildContext context) => context.getInheritedWidgetOfExactType<ChatScope>()?.notifier;
Widget _withChat(ChatStore? chat, Widget child) => chat == null ? child : ChatScope(store: chat, child: child);

Future<T?> pushPage<T>(BuildContext context, Widget page) {
  final chat = _chatOf(context);
  return Navigator.of(context, rootNavigator: true).push<T>(PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => _withChat(chat, page),
    transitionsBuilder: (_, a, _, c) => SlideTransition(
      position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
      child: c,
    ),
  ));
}

/// A page with the web's ScreenHeader: back chevron, centred title, an optional action on the right.
class SubPage extends StatelessWidget {
  final String title;
  final Widget? right;
  final Widget child;
  final Color? background;
  final Widget? bottom;
  final Widget? under;
  const SubPage({super.key, required this.title, this.right, required this.child, this.background, this.bottom, this.under});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: background ?? P.ink,
        body: Column(children: [
          Container(
            color: (background ?? P.ink).withValues(alpha: .85),
            child: SafeArea(
              bottom: false,
              child: Column(children: [
                SizedBox(
                  height: 52,
                  child: Row(children: [
                    IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(LucideIcons.chevronLeft, size: 26, color: P.cream)),
                    Expanded(child: Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(18))),
                    ConstrainedBox(constraints: const BoxConstraints(minWidth: 56), child: Padding(padding: const EdgeInsets.only(right: 10), child: right ?? const SizedBox())),
                  ]),
                ),
                ?under,
              ]),
            ),
          ),
          Expanded(child: child),
          ?bottom,
        ]),
      );
}

/// The web's BottomSheet: rounded top, a grab handle, an optional title.
Future<T?> openSheet<T>(BuildContext context, {String? title, required Widget Function(BuildContext) builder, bool tall = false, Widget? right, Gradient? gradient}) {
  final chat = _chatOf(context);
  return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      clipBehavior: Clip.antiAlias,
      backgroundColor: P.surface,
      barrierColor: Colors.black54,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (c) => _withChat(chat, Container(
        decoration: BoxDecoration(gradient: gradient),
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * (tall ? .9 : .82)),
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 10),
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                  child: Row(children: [Expanded(child: Text(title, style: display(18))), ?right]),
                ),
              Flexible(child: builder(c)),
            ]),
          ),
        ),
      )),
    );
}

/// A loading / failed / empty box, the same on every page.
class ErrorBox extends StatelessWidget {
  final String title, message;
  final VoidCallback onRetry;
  const ErrorBox({super.key, this.title = "Couldn't load this", required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
        decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: P.line)),
        child: Column(children: [
          Text(title, style: body(13, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(message, textAlign: TextAlign.center, style: body(12, color: P.muted)),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: onRetry,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.refreshCw, size: 15, color: P.ink),
                const SizedBox(width: 6),
                Text('Retry', style: body(13, weight: FontWeight.w700, color: P.ink)),
              ]),
            ),
          ),
        ]),
      );
}

class EmptyBox extends StatelessWidget {
  final String text;
  const EmptyBox(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 30),
        decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: P.line)),
        child: Text(text, textAlign: TextAlign.center, style: body(13, color: P.muted)),
      );
}

class Spinner extends StatelessWidget {
  final double pad;
  const Spinner({super.key, this.pad = 40});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.all(pad),
        child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold))),
      );
}

/// A soft pulsing placeholder block.
class Skeleton extends StatefulWidget {
  final double? width, height;
  final double radius;
  const Skeleton({super.key, this.width, this.height, this.radius = 16});

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: .4, end: 1.0).animate(_c),
        child: Container(width: widget.width, height: widget.height, decoration: BoxDecoration(color: P.cream.withValues(alpha: .05), borderRadius: BorderRadius.circular(widget.radius))),
      );
}

/// What kind of file a link is: the server's type when it says, else the file extension.
String mediaKind(String? url, [String? given]) {
  final t = (given ?? '').trim().toUpperCase();
  if (t == 'SVGA' || t == 'MP4' || t == 'SVG') return t;
  if (t == 'IMAGE' || RegExp(r'^(PNG|JPE?G|WEBP|GIF|AVIF|STATIC)$').hasMatch(t)) return 'IMAGE';
  if (url == null) return 'NONE';
  final path = url.split(RegExp(r'[?#]')).first.toLowerCase();
  final ext = path.contains('.') ? path.substring(path.lastIndexOf('.') + 1) : '';
  if (ext == 'svga') return 'SVGA';
  if (ext == 'mp4' || ext == 'webm' || ext == 'mov' || ext == 'm4v') return 'MP4';
  if (ext == 'svg') return 'SVG';
  // Cloudinary "raw" uploads are SVGA files
  if (path.contains('/raw/upload/')) return 'SVGA';
  return 'IMAGE';
}

/// A picture, SVG or SVGA animation from the server, with a quiet placeholder when it can't load.
class MediaArt extends StatelessWidget {
  final String? url;
  final String? type;
  final double? size;
  final BoxFit fit;

  /// Show nothing (not a placeholder) when the file can't load: for frames drawn over a photo.
  final bool quiet;
  const MediaArt({super.key, this.url, this.type, this.size, this.fit = BoxFit.contain, this.quiet = false});

  Widget _placeholder() => quiet ? SizedBox(width: size, height: size) : SizedBox(width: size, height: size, child: Center(child: Icon(LucideIcons.imageOff, size: (size ?? 60) * .32, color: P.muted.withValues(alpha: .5))));

  @override
  Widget build(BuildContext context) {
    final u = url;
    if (u == null || u.isEmpty) return _placeholder();
    final kind = mediaKind(u, type);
    Widget child;
    switch (kind) {
      case 'SVGA':
        child = SvgaView(url: u, fit: fit, quiet: quiet);
      case 'SVG':
        child = SvgPicture.network(u, fit: fit, placeholderBuilder: (_) => const SizedBox());
      case 'MP4':
        child = LoopVideo(url: u, fit: fit);
      default:
        // Decoded at the size it's shown (2× for crispness when zoomed), not the file's full size: smooth lists, less memory.
        final px = size == null ? null : (size! * MediaQuery.devicePixelRatioOf(context) * 1.5).round();
        child = netImage(u, fit: fit, cacheWidth: px, errorBuilder: (_, _, _) => _placeholder(), gaplessPlayback: true);
    }
    return SizedBox(width: size, height: size, child: child);
  }
}

/// A muted MP4 from a link, looping (reward frames, bubbles and page effects can be MP4). Nothing shows until it plays.
class LoopVideo extends StatefulWidget {
  final String url;
  final BoxFit fit;
  const LoopVideo({super.key, required this.url, this.fit = BoxFit.contain});

  @override
  State<LoopVideo> createState() => _LoopVideoState();
}

class _LoopVideoState extends State<LoopVideo> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));

  @override
  void initState() {
    super.initState();
    _c
      ..setLooping(true)
      ..setVolume(0)
      ..initialize().then((_) {
        if (!mounted) return;
        _c.play();
        setState(() {});
      }).catchError((_) {});
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_c.value.isInitialized
      ? const SizedBox.shrink()
      : FittedBox(fit: widget.fit, clipBehavior: Clip.hardEdge, child: SizedBox(width: _c.value.size.width, height: _c.value.size.height, child: VideoPlayer(_c)));
}

/// An SVGA animation from a link, looping. A file that fails shows nothing instead of an error.
class SvgaView extends StatefulWidget {
  final String url;
  final BoxFit fit;
  final bool quiet;
  const SvgaView({super.key, required this.url, this.fit = BoxFit.contain, this.quiet = false});

  @override
  State<SvgaView> createState() => _SvgaViewState();
}

class _SvgaViewState extends State<SvgaView> with SingleTickerProviderStateMixin {
  late final SVGAAnimationController _c = SVGAAnimationController(vsync: this);
  bool _failed = false;

  // TEMPORARY (2026-12-07): each frame view's life, to find why frames never show (capped, plain print)
  static int _logs = 0, _probes = 0;
  void _log(String what) {
    if (!kReleaseMode && _logs++ < 600) print('SV $what ${widget.url.split('/').last} #${identityHashCode(this)}');
  }

  @override
  void initState() {
    super.initState();
    _log('init');
  }

  /// What this view holds from the shared store (released when it goes or changes), and what it is waiting for
  /// (given back at once if the view goes first, so the store can skip unpacking it).
  ({String url, double? px})? _held, _pending;

  /// The space it's drawn in, in device pixels (its longer side): the pictures are unpacked at about that size.
  double? _px;

  @override
  void didUpdateWidget(SvgaView old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _load();
  }

  void _sized(BoxConstraints c) {
    final side = math.max(c.maxWidth.isFinite ? c.maxWidth : 0.0, c.maxHeight.isFinite ? c.maxHeight : 0.0);
    final px = side > 0 ? side * MediaQuery.devicePixelRatioOf(context) : null;
    if (_held == null && !_loading) {
      _px = px;
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  bool _loading = false;

  Future<void> _load() async {
    final url = widget.url, px = _px;
    _loading = true;
    _log('load px=$px');
    final ask = (url: url, px: px);
    if (_pending case final p?) SvgaStore.instance.release(p.url, shownPx: p.px);
    _pending = ask;
    try {
      final item = await SvgaStore.instance.acquire(url, shownPx: px);
      _log('got mounted=$mounted');
      // Gone or changed meanwhile: its claim was given back then
      if (!identical(_pending, ask)) return;
      _pending = null;
      if (!mounted || url != widget.url) {
        SvgaStore.instance.release(url, shownPx: px);
        return;
      }
      final was = _held;
      _held = (url: url, px: px);
      _c
        ..videoItem = item
        ..repeat();
      if (was != null) SvgaStore.instance.release(was.url, shownPx: was.px);
      setState(() => _failed = false);
      _log('OK box=${item.params.viewBoxWidth}x${item.params.viewBoxHeight} frames=${item.params.frames} bitmaps=${item.bitmapCache.length}');
      // TEMPORARY (2026-12-07): is the frame's clock moving? (the first 3 frames, every 2 s, for 20 s)
      if (!kReleaseMode && _probes++ < 3) {
        var n = 0;
        Timer.periodic(const Duration(seconds: 2), (t) {
          if (!mounted || ++n > 10) return t.cancel();
          print('SV-TICK ${widget.url.split('/').last.split('?').first} value=${_c.value.toStringAsFixed(2)} frame=${_c.currentFrame}/${_c.frames} animating=${_c.isAnimating} ticker=${TickerMode.valuesOf(context).enabled} noAnim=${WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations}');
        });
      }
    } catch (e) {
      _log('FAIL $e');
      if (identical(_pending, ask)) {
        _pending = null;
        SvgaStore.instance.release(url, shownPx: px);
      } else {
        return;
      }
      _loading = false;
      if (!mounted) return;
      setState(() => _failed = true);
      // A dropped connection shouldn't hide a frame for good: try again a little later (3 more times)
      if (_tries < 3) {
        final wait = const [4, 12, 30][_tries++];
        _retry?.cancel();
        _retry = Timer(Duration(seconds: wait), () {
          if (mounted && _held == null) _load();
        });
      }
    }
  }

  int _tries = 0;
  Timer? _retry;

  @override
  void dispose() {
    _log('dispose held=${_held != null}');
    _retry?.cancel();
    _c.dispose();
    if (_pending case final p?) SvgaStore.instance.release(p.url, shownPx: p.px);
    _pending = null;
    if (_held case final h?) SvgaStore.instance.release(h.url, shownPx: h.px);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _failed
      ? (widget.quiet ? const SizedBox() : Center(child: Icon(LucideIcons.sparkles, color: P.gold.withValues(alpha: .5))))
      : LayoutBuilder(
          builder: (context, c) {
            _sized(c);
            // Its own layer: a playing frame repaints only itself, not the room around it
            return RepaintBoundary(child: SVGAImage(_c, fit: widget.fit));
          },
        );
}

/// A row of pill tabs (the web's segmented `rounded-full bg-surface p-1` switch).
class PillTabs extends StatelessWidget {
  final List<(String, String)> tabs;
  final String? value;
  final void Function(String) onPick;
  final Color? active;
  final Color activeText;
  const PillTabs({super.key, required this.tabs, required this.value, required this.onPick, this.active, this.activeText = Colors.white});

  @override
  Widget build(BuildContext context) => Container(
        height: 44,
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final (k, l) in tabs)
            GestureDetector(
              onTap: () => onPick(k),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: value == k ? (active ?? P.coral) : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                child: Text(l, style: body(12.5, weight: FontWeight.w700, color: value == k ? activeText : P.cream.withValues(alpha: .65))),
              ),
            ),
        ]),
      );
}

/// Indian number grouping (toLocaleString("en-IN")).
String inr(num n) {
  final neg = n < 0;
  var s = n.abs().floor().toString();
  if (s.length > 3) {
    final last = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    s = '${parts.join(',')},$last';
  }
  return neg ? '-$s' : s;
}

String errText(Object e) => e is ApiError && e.message.isNotEmpty ? e.message : 'Something went wrong. Try again.';

/// A row of choices in a rounded track; the picked one is a solid pill (Theme, Graphics …). Black/white in both themes.
class SegmentedPills<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onPick;
  const SegmentedPills({super.key, required this.value, required this.options, required this.onPick});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
        child: Row(children: [
          for (final (id, label) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: id == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: id == value ? P.gold : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                    child: Text(label, style: body(12.5, weight: FontWeight.w700, color: id == value ? P.onGold : P.cream.withValues(alpha: .7))),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// The server's message, or [fallback] when there is none.
String errOr(Object e, String fallback) => e is ApiError && e.message.isNotEmpty ? e.message : fallback;
