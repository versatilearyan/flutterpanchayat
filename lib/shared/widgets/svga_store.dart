/// Every SVGA animation in the app comes from here (the web's svga-store + SvgaAnim memory work, 2026-12):
/// - one download per file, kept on the phone (the player's own file cache);
/// - one parse per file and size, shared by every place that shows it (a room of seats in the same VIP frame
///   parses that frame once, not once per seat);
/// - pictures are unpacked at about the size they're shown at: a VIP frame made 750+ px wide but drawn on a 70 pt
///   seat keeps small pictures (same look, a small part of the memory, less heat);
/// - at most 2 files are unpacked at a time, the heavy inflate step off the UI thread;
/// - files nobody shows stay ready for a while (a small list, oldest freed first) and are all freed when the
///   phone runs low on memory.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' as archive;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svga/flutter_svga.dart';

import 'package:panchayat/core/panchayat_binding.dart';
import 'package:panchayat/shared/widgets/media_fetch.dart';

class SvgaStore with WidgetsBindingObserver {
  SvgaStore._() {
    WidgetsBinding.instance.addObserver(this);
  }
  static final SvgaStore instance = SvgaStore._();

  /// Idle files kept ready: small ones (seat frames, badges, bubbles) and big ones (full-screen gifts, entries).
  static const _keepSmall = 24, _keepBig = 6;

  final _dio = Dio(BaseOptions(responseType: ResponseType.bytes, connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 90)));
  final _downloading = <String, Future<Uint8List>>{};
  final _parsing = <String, Future<MovieEntity>>{};
  final _users = <String, int>{};
  final _live = <String, MovieEntity>{};
  final _idle = LinkedHashMap<String, MovieEntity>();
  int _busy = 0;
  final _queue = Queue<Completer<void>>();

  /// The size pictures are kept at, as a step (so one copy serves every place of about that size); 0 = as made.
  static int step(double? px) {
    if (px == null || !px.isFinite || px <= 0) return 0;
    // Battery saver: pictures a bit smaller (about 70 %), so the animation keeps playing with less work
    if (PanchayatBinding.saving) px *= .7;
    // One bucket for every seat-sized frame / bubble (big and small seats share one unpacked copy: they're big files)
    for (final b in const [96, 160, 384, 512, 768, 1024, 1440]) {
      if (px <= b) return b;
    }
    return 0;
  }

  static String _key(String url, int b) => '$url#$b';

  /// The file shown `shownPx` device pixels on its longer side (null: as made). Shared: call [release] with the
  /// same values when done, also when this fails or you stop waiting for it, and don't change the returned movie (its
  /// dynamic items, its autorelease). [urgent]: someone is looking at an empty screen for it (a gift being sent), so
  /// it is unpacked before the frames waiting in line.
  Future<MovieEntity> acquire(String url, {double? shownPx, bool urgent = false}) async {
    final b = step(shownPx);
    final key = _key(url, b);
    _users[key] = (_users[key] ?? 0) + 1;
    final ready = _live[key] ?? _idle.remove(key);
    if (ready != null) {
      _live[key] = ready;
      return ready;
    }
    final m = await (_parsing[key] ??= _parse(url, b, shared: true, urgent: urgent).whenComplete(() {
      // A block, not an arrow: returning the removed future (this one) made it wait for itself, forever
      _parsing.remove(key);
    }));
    if ((_users[key] ?? 0) > 0) {
      _live[key] = m;
    } else if (!_live.containsKey(key)) {
      _park(key, m);
    }
    return m;
  }

  void release(String url, {double? shownPx}) => _drop(_key(url, step(shownPx)));

  void _drop(String key) {
    final n = (_users[key] ?? 0) - 1;
    if (n > 0) {
      _users[key] = n;
      return;
    }
    _users.remove(key);
    final m = _live.remove(key);
    if (m != null) _park(key, m);
  }

  /// A private copy (for a one-off that writes into the animation: a gift with the sender's picture and name).
  /// The caller owns it: the player frees it when done.
  Future<MovieEntity> fresh(String url, {double? shownPx}) => _parse(url, step(shownPx), shared: false, urgent: true);

  /// Download only (kept on the phone), so it opens at once later without holding memory now.
  Future<void> prefetch(String url) => _bytes(url).then((_) {}, onError: (_) {});

  void _park(String key, MovieEntity m) {
    _idle[key] = m;
    bool big(String k) {
      final b = int.tryParse(k.substring(k.lastIndexOf('#') + 1)) ?? 0;
      return b == 0 || b >= 1024;
    }

    for (final isBig in const [true, false]) {
      final keys = _idle.keys.where((k) => big(k) == isBig).toList();
      final keep = isBig ? _keepBig : _keepSmall;
      for (var i = 0; i < keys.length - keep; i++) {
        _idle.remove(keys[i])?.dispose();
      }
    }
  }

  /// Frees every file nobody is showing.
  void trim() {
    for (final m in _idle.values) {
      m.dispose();
    }
    _idle.clear();
  }

  @override
  void didHaveMemoryPressure() => trim();

  Future<Uint8List> _bytes(String url) => _downloading[url] ??= () async {
    try {
      // The player's file cache is phone storage; the browser keeps its own cache
      if (!kIsWeb) {
        try {
          final cached = await SVGACache.shared.getRawBytes(url).timeout(const Duration(seconds: 5));
          if (cached != null) return cached;
        } catch (_) {}
      }
      final data = await fetchMediaBytes(_dio, url);
      if (!kIsWeb) unawaited(SVGACache.shared.putRawBytes(url, data).catchError((_) {}));
      return data;
    } finally {
      unawaited(Future<void>.delayed(Duration.zero, () {
        _downloading.remove(url);
      }));
    }
  }();

  Future<void> _slot({bool urgent = false}) async {
    if (_busy < 3) {
      _busy++;
      return;
    }
    final c = Completer<void>();
    urgent ? _queue.addFirst(c) : _queue.add(c);
    await c.future;
  }

  void _free() {
    if (_queue.isNotEmpty) {
      _queue.removeFirst().complete();
    } else {
      _busy--;
    }
  }

  Future<MovieEntity> _parse(String url, int b, {required bool shared, bool urgent = false}) async {
        final bytes = await _bytes(url);
    await _slot(urgent: urgent);
    // Everyone who wanted it has gone (left the room, closed the profile): don't spend seconds unpacking it
    if (shared && (_users[_key(url, b)] ?? 0) <= 0) {
      _free();
      throw StateError('svga no longer wanted');
    }
    // A file that never finishes unpacking must not hold the slot (every other frame would wait behind it)
    var freed = false;
    void free() {
      if (freed) return;
      freed = true;
      _free();
    }

    try {
      return await _work(url, b, bytes, shared: shared).timeout(const Duration(seconds: 30), onTimeout: () {
        free();
        throw TimeoutException('svga unpack', const Duration(seconds: 30));
      });
    } finally {
      free();
    }
  }


  Future<MovieEntity> _work(String url, int b, Uint8List bytesIn, {required bool shared}) async {
    var bytes = bytesIn;
    {
      Uint8List inflated;
      try {
        inflated = await compute(_inflate, bytes);
      } catch (_) {
        // A broken copy on the phone (cut off by a dropped connection): throw it away and download it again once
        if (!kIsWeb) await SVGACache.shared.remove(url).catchError((_) {});
        bytes = await fetchMediaBytes(_dio, url);
        inflated = await compute(_inflate, bytes);
        if (!kIsWeb) unawaited(SVGACache.shared.putRawBytes(url, bytes).catchError((_) {}));
      }
      final movie = MovieEntity.fromBuffer(inflated);
      _keepShapes(movie);
      final p = movie.params;
      final box = math.max(p.viewBoxWidth, p.viewBoxHeight);
      final k = b == 0 || box <= 0 ? 1.0 : math.min(1.0, b / box);
      final entries = movie.images.entries.toList();
      for (var i = 0; i < entries.length; i += 8) {
        await Future.wait([
          for (final e in entries.skip(i).take(8))
            () async {
              final data = Uint8List.fromList(e.value);
              if (SVGAParser.shared.isMP3Data(data)) {
                movie.audiosData[e.key] = data;
                return;
              }
              final img = await _decode(data, k);
              if (img != null) movie.bitmapCache[e.key] = img;
            }(),
        ]);
      }
      movie.releaseMemory();
      movie.autorelease = !shared;
      return movie;
    }
  }

  static Uint8List _inflate(Uint8List b) => Uint8List.fromList(const archive.ZLibDecoder().decodeBytes(b));

  /// The player's "KEEP" shapes repeat the previous frame's shapes (the same step the player's own parser does).
  ///
  /// Also: a frame saved with no alpha is invisible (protobuf leaves a 0 out of the file; the official SVGA players
  /// read a missing alpha as 0). flutter_svga draws it fully opaque instead, so in a picture-sequence frame (VIP8:
  /// 32 pictures, one shown per frame) every picture was drawn at once and the frame looked frozen on the last one.
  static void _keepShapes(MovieEntity m) {
    for (final sprite in m.sprites) {
      List<ShapeEntity>? last;
      for (final f in sprite.frames) {
        if (!f.hasAlpha()) f.alpha = 0;
        if (f.shapes.isEmpty) continue;
        if (f.shapes[0].type.name == 'KEEP' && last != null) {
          f.shapes = last;
        } else {
          last = f.shapes;
        }
      }
    }
  }

  /// One picture, `k` times its size (1 = as made).
  static Future<ui.Image?> _decode(Uint8List data, double k) async {
    ui.ImmutableBuffer? buf;
    ui.ImageDescriptor? d;
    try {
      buf = await ui.ImmutableBuffer.fromUint8List(data);
      d = await ui.ImageDescriptor.encoded(buf);
      final codec = k < .98 ? await d.instantiateCodec(targetWidth: math.max(1, (d.width * k).round()), targetHeight: math.max(1, (d.height * k).round())) : await d.instantiateCodec();
      final f = await codec.getNextFrame();
      codec.dispose();
      return f.image;
    } catch (_) {
      return null;
    } finally {
      d?.dispose();
      buf?.dispose();
    }
  }
}
