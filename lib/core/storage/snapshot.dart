/// The last answer for the screens people open first (room list, people counts, newbie rooms, gift list, room hosts),
/// kept on the phone. Next time the app opens they show at once from here while the fresh answer loads quietly, so
/// Home and Rooms never start empty. Only public data that's the same for everyone is kept; nothing private.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class Snapshot {
  Snapshot._();

  static final _mem = <String, dynamic>{};
  static final _dirty = <String>{};
  static Directory? _dir;
  static Timer? _save;

  /// Reads what was kept (off the UI thread). Call once at start; quick, and harmless if it fails.
  static Future<void> init() async {
    if (kIsWeb) return;
    try {
      final d = Directory('${(await getApplicationSupportDirectory()).path}/snapshots');
      if (!await d.exists()) await d.create(recursive: true);
      _dir = d;
      final files = await d.list().where((e) => e is File && e.path.endsWith('.json')).cast<File>().toList();
      final texts = <String, String>{
        for (final f in files) f.uri.pathSegments.last.replaceAll('.json', ''): await f.readAsString(),
      };
      final decoded = await compute(_decodeAll, texts);
      _mem.addAll(decoded);
    } catch (_) {}
  }

  static Map<String, dynamic> _decodeAll(Map<String, String> texts) {
    final out = <String, dynamic>{};
    texts.forEach((k, v) {
      try {
        out[k] = jsonDecode(v);
      } catch (_) {}
    });
    return out;
  }

  /// The kept answer for [key], or null.
  static dynamic read(String key) => _mem[key];

  /// Keeps [value] (JSON data) for [key]; written to the phone a moment later, in one go.
  static void write(String key, dynamic value) {
    _mem[key] = value;
    if (_dir == null) return;
    _dirty.add(key);
    _save ??= Timer(const Duration(seconds: 3), _flush);
  }

  static Future<void> _flush() async {
    _save = null;
    final d = _dir;
    if (d == null) return;
    final keys = _dirty.toList();
    _dirty.clear();
    for (final k in keys) {
      try {
        final text = await compute(jsonEncode, _mem[k]);
        await File('${d.path}/$k.json').writeAsString(text, flush: false);
      } catch (_) {}
    }
  }
}
