/// Sounds for Gaon ka Gaddaar (the web's lib/games/gaddarSound.ts). The web makes them with the browser's synthesiser;
/// here the same notes (oscillator type, frequency, ramp, gain envelope) are rendered once into small WAV clips in
/// memory, so nothing is downloaded and nothing lags. The on/off switch is remembered on this phone.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Sfx { enter, join, click, task, taskAll, kill, report, emergency, vote, alarm, fixed, vent, win, lose, chat, tick, turn, myTurn, voteOpen, voteLock, reveal }

typedef _Note = ({double f, double t, double d, String type, double v, double? to});

_Note _n(double f, double t, double d, [String type = 'sine', double v = .3, double? to]) => (f: f, t: t, d: d, type: type, v: v, to: to);

const _c5 = 523.25, _e5 = 659.25, _g5 = 783.99, _c6 = 1046.5, _a4 = 440.0, _d5 = 587.33;

final Map<Sfx, List<_Note>> _sounds = {
  Sfx.enter: [_n(_c5, 0, .16, 'triangle'), _n(_e5, .12, .16, 'triangle'), _n(_g5, .24, .16, 'triangle'), _n(_c6, .38, .42, 'triangle', .35)],
  Sfx.join: [_n(880, 0, .09, 'sine', .2), _n(1320, .07, .12, 'sine', .2)],
  Sfx.click: [_n(700, 0, .05, 'square', .08)],
  Sfx.tick: [_n(1000, 0, .04, 'square', .06)],
  Sfx.task: [_n(_g5, 0, .14, 'triangle', .35), _n(_c6, .11, .3, 'triangle', .38)],
  Sfx.taskAll: [for (final (i, f) in [_c5, _e5, _g5, _c6, _g5, _c6].indexed) _n(f, i * .1, .2, 'triangle', .35)],
  Sfx.kill: [_n(220, 0, .35, 'sawtooth', .4, 55), _n(90, .05, .3, 'square', .3, 40)],
  Sfx.report: [_n(880, 0, .12, 'square', .2), _n(660, .14, .12, 'square', .2), _n(880, .28, .16, 'square', .2)],
  Sfx.emergency: [
    for (var i = 0; i < 6; i++) ...[_n(988, i * .22, .1, 'square', .28), _n(740, i * .22 + .1, .1, 'square', .28)],
  ],
  Sfx.vote: [_n(520, 0, .08, 'triangle', .3), _n(780, .07, .14, 'triangle', .3)],
  Sfx.alarm: [
    for (var i = 0; i < 3; i++) ...[_n(440, i * .6, .3, 'sawtooth', .22, 880), _n(880, i * .6 + .3, .3, 'sawtooth', .22, 440)],
  ],
  Sfx.fixed: [_n(_a4, 0, .12, 'sine', .3), _n(_d5, .1, .12, 'sine', .3), _n(_e5 * 1.5, .2, .3, 'sine', .3)],
  Sfx.vent: [_n(300, 0, .25, 'sawtooth', .2, 90)],
  Sfx.win: [for (final (i, f) in [_c5, _e5, _g5, _c6, 0.0, _g5, _c6, 1318.5].indexed) _n(f == 0 ? 1 : f, i * .13, .28, 'triangle', f == 0 ? .0001 : .38)],
  Sfx.lose: [_n(392, 0, .3, 'triangle', .33), _n(330, .28, .3, 'triangle', .33), _n(262, .56, .6, 'triangle', .33)],
  Sfx.chat: [_n(1200, 0, .06, 'sine', .12)],
  Sfx.turn: [_n(784, 0, .5, 'sine', .22), _n(1568, 0, .35, 'sine', .08)],
  Sfx.myTurn: [_n(880, 0, .35, 'sine', .3), _n(1320, .18, .5, 'sine', .3), _n(1760, .18, .3, 'sine', .1)],
  Sfx.voteOpen: [_n(110, 0, .25, 'sine', .45, 60), _n(110, .22, .25, 'sine', .45, 60), _n(_c5, .42, .14, 'triangle', .3), _n(_g5, .54, .3, 'triangle', .32)],
  Sfx.voteLock: [_n(660, 0, .07, 'square', .12), _n(990, .06, .18, 'triangle', .32)],
  Sfx.reveal: [for (var i = 0; i < 8; i++) _n(140, i * .07, .06, 'sine', .25 + i * .02, 90)],
};

const _rate = 22050;
const _master = .5;

/// Renders the notes like WebAudio would: each oscillator starts at t, its gain rises from silence to v in 15 ms and
/// falls back exponentially by t + d; an optional exponential pitch glide to [to] over d.
Uint8List _render(List<_Note> notes) {
  var end = 0.0;
  for (final n in notes) {
    end = math.max(end, n.t + n.d + .05);
  }
  final len = (end * _rate).ceil() + 1;
  final mix = Float64List(len);
  for (final n in notes) {
    final s0 = (n.t * _rate).floor();
    final s1 = math.min(len, ((n.t + n.d + .05) * _rate).ceil());
    var phase = 0.0;
    for (var s = s0; s < s1; s++) {
      final lt = (s - s0) / _rate; // time since this note started
      final f = n.to == null ? n.f : n.f * math.pow(n.to! / n.f, math.min(1, lt / n.d));
      phase += f / _rate;
      phase -= phase.floorToDouble();
      final w = switch (n.type) {
        'square' => phase < .5 ? 1.0 : -1.0,
        'sawtooth' => 2 * phase - 1,
        'triangle' => phase < .5 ? 4 * phase - 1 : 3 - 4 * phase,
        _ => math.sin(2 * math.pi * phase),
      };
      // exponential attack 0.0001 -> v over 15 ms, then exponential release to 0.0001 at d
      final double g;
      if (lt < .015) {
        g = .0001 * math.pow(n.v / .0001, lt / .015);
      } else if (lt < n.d) {
        g = n.v * math.pow(.0001 / n.v, (lt - .015) / math.max(.001, n.d - .015));
      } else {
        g = .0001;
      }
      mix[s] += w * g * _master;
    }
  }
  final data = ByteData(44 + len * 2);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  data.setUint32(4, 36 + len * 2, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, _rate, Endian.little);
  data.setUint32(28, _rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  str(36, 'data');
  data.setUint32(40, len * 2, Endian.little);
  for (var i = 0; i < len; i++) {
    data.setInt16(44 + i * 2, (mix[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

abstract final class GaddarSound {
  static const _key = 'gaddar.sound.v1';
  static bool _muted = false;
  static bool _loaded = false;
  static final Map<Sfx, Uint8List> _clips = {};
  static final List<AudioPlayer> _pool = [];
  static int _next = 0;

  static bool get on => !_muted;

  /// Reads the saved switch (call once when the game opens).
  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      _muted = (await SharedPreferences.getInstance()).getString(_key) == 'off';
    } catch (_) {}
  }

  static Future<void> set(bool on) async {
    _muted = !on;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, on ? 'on' : 'off');
    } catch (_) {}
  }

  static AudioPlayer _player() {
    if (_pool.length < 4) {
      final p = AudioPlayer()..setReleaseMode(ReleaseMode.stop);
      // Mix with the game's voice channel and any room audio: never take the audio focus away from them
      p.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build()).catchError((_) {});
      _pool.add(p);
      return p;
    }
    return _pool[_next++ % _pool.length];
  }

  static void play(Sfx s) {
    if (_muted) return;
    try {
      final bytes = _clips[s] ??= _render(_sounds[s]!);
      final p = _player();
      p.stop().then((_) => p.play(BytesSource(bytes, mimeType: 'audio/wav'))).catchError((_) {});
    } catch (_) {
      // a sound must never break the game
    }
  }

  /// Frees the players when the game closes.
  static void release() {
    for (final p in _pool) {
      p.dispose().catchError((_) {});
    }
    _pool.clear();
    _next = 0;
  }
}

void sfx(Sfx s) => GaddarSound.play(s);
