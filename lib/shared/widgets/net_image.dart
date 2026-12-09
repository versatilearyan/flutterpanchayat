/// Pictures from the internet, kept on the phone (Image.network keeps them only in memory, so every app start
/// downloaded them all again: slow lists, extra data, extra battery).
/// - one download per picture at a time (a list showing the same avatar 10 times downloads it once);
/// - kept in the app's cache folder for 30 days (older files are cleared quietly after start);
/// - decoded at the size asked for (cacheWidth / cacheHeight), like Image.network.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'package:panchayat/shared/widgets/media_fetch.dart';

/// Drop-in for Image.network (same arguments), with the picture kept on the phone.
Image netImage(
  String src, {
  Key? key,
  double? width,
  double? height,
  BoxFit? fit,
  AlignmentGeometry alignment = Alignment.center,
  Color? color,
  BlendMode? colorBlendMode,
  Animation<double>? opacity,
  ImageRepeat repeat = ImageRepeat.noRepeat,
  FilterQuality filterQuality = FilterQuality.medium,
  bool gaplessPlayback = true,
  int? cacheWidth,
  int? cacheHeight,
  String? semanticLabel,
  bool excludeFromSemantics = false,
  ImageFrameBuilder? frameBuilder,
  ImageLoadingBuilder? loadingBuilder,
  ImageErrorWidgetBuilder? errorBuilder,
}) => Image(
  key: key,
  image: ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, DiskNetImage(src)),
  width: width,
  height: height,
  fit: fit,
  alignment: alignment,
  color: color,
  colorBlendMode: colorBlendMode,
  opacity: opacity,
  repeat: repeat,
  filterQuality: filterQuality,
  gaplessPlayback: gaplessPlayback,
  semanticLabel: semanticLabel,
  excludeFromSemantics: excludeFromSemantics,
  frameBuilder: frameBuilder,
  loadingBuilder: loadingBuilder,
  errorBuilder: errorBuilder,
);

/// An internet picture read from the phone's copy when there is one (else downloaded once and kept).
@immutable
class DiskNetImage extends ImageProvider<DiskNetImage> {
  final String url;
  const DiskNetImage(this.url);

  @override
  Future<DiskNetImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<DiskNetImage>(this);

  @override
  ImageStreamCompleter loadImage(DiskNetImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _codec(decode), scale: 1, debugLabel: url);

  Future<ui.Codec> _codec(ImageDecoderCallback decode) async {
    final bytes = await NetImageCache.bytes(url);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is DiskNetImage && other.url == url;

  @override
  int get hashCode => url.hashCode;

  @override
  String toString() => 'DiskNetImage("$url")';
}

class NetImageCache {
  NetImageCache._();

  static const _maxAge = Duration(days: 30);
  static final _dio = Dio(BaseOptions(responseType: ResponseType.bytes, connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 45)));
  static final _loading = <String, Future<Uint8List>>{};
  static Future<Directory>? _dir;

  static Future<Directory> _folder() => _dir ??= () async {
    final d = Directory('${(await getTemporaryDirectory()).path}/net_images');
    if (!await d.exists()) await d.create(recursive: true);
    unawaited(Future<void>.delayed(const Duration(seconds: 20), () => _sweep(d)));
    return d;
  }();

  /// A file name for a link: two 32-bit FNV-1a hashes of the address (different seeds, no clashes in practice)
  /// plus its length. 32-bit maths so it also builds for the web.
  static String _name(String url) {
    int fnv(int seed) {
      var h = seed;
      for (final c in url.codeUnits) {
        h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
      }
      return h;
    }

    return '${fnv(0x811c9dc5).toRadixString(16)}${fnv(0x050c5d1f).toRadixString(16)}_${url.length}';
  }

  /// The picture's bytes: the phone's copy, else downloaded (one download per link at a time) and kept.
  static Future<Uint8List> bytes(String url) => _loading[url] ??= () async {
    try {
      // The browser keeps its own cache: no files on the web.
      if (kIsWeb) return await fetchMediaBytes(_dio, url);
      final f = File('${(await _folder()).path}/${_name(url)}');
      if (await f.exists()) {
        final b = await f.readAsBytes();
        if (b.isNotEmpty) return b;
      }
      final b = await fetchMediaBytes(_dio, url);
      unawaited(f.writeAsBytes(b, flush: false).then((_) {}, onError: (_) {}));
      return b;
    } finally {
      unawaited(Future<void>.delayed(Duration.zero, () => _loading.remove(url)));
    }
  }();

  /// The phone's copy of a file downloaded ahead (null: not here).
  static Future<File?> kept(String url) async {
    if (kIsWeb) return null;
    try {
      final f = File('${(await _folder()).path}/${_name(url)}');
      return await f.exists() && await f.length() > 0 ? f : null;
    } catch (_) {
      return null;
    }
  }

  /// Download a file to keep (a gift's video), unless it's here already.
  static Future<void> keep(String url) async {
    if (kIsWeb || await kept(url) != null) return;
    final f = File('${(await _folder()).path}/${_name(url)}');
    final part = File('${f.path}.part');
    await part.writeAsBytes(await fetchMediaBytes(_dio, url));
    await part.rename(f.path);
  }

  /// Download ahead without showing (a feed's next pictures), so they appear at once when scrolled to.
  static void prefetch(String url) => unawaited(bytes(url).then((_) {}, onError: (_) {}));

  static Future<void> _sweep(Directory d) async {
    try {
      final old = DateTime.now().subtract(_maxAge);
      await for (final e in d.list()) {
        if (e is File && (await e.lastModified()).isBefore(old)) await e.delete();
      }
    } catch (_) {}
  }
}
