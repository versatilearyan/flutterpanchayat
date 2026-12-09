/// Panda sticker scenes (components/rooms/PandaFx.tsx). Every sticker plays its own little scene over the seat:
/// - an ENTRANCE (pop, drop with a bounce, peek up from below, slide out from behind a door, slam in, spin in …),
/// - a BODY move that pivots from the bottom like a real character (wave, nod, head-bang, shiver, swagger, hop …),
///   with a soft ground shadow,
/// - EFFECTS that belong to the feeling (tears, Zzz, steam, a light across the sunglasses, hearts, rings, confetti …),
/// - and an EXIT that fits.
/// All from the one 288 px picture per sticker. 3.6 s in all; drawn from the emote's own clock (no extra tickers).
library;

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

const pandaMs = 3600;
const double _T = pandaMs / 1000;

typedef _Play = ({String enter, String body, List<String> fx});

const Map<String, _Play> _plays = {
  'Boss': (enter: 'drop', body: 'swagger', fx: ['rays', 'shine', 'sparkles']),
  'Love': (enter: 'pop', body: 'heartbeat', fx: ['heartBurst', 'hearts']),
  'Cool': (enter: 'slideL', body: 'nod', fx: ['shine', 'sparkles', 'speed']),
  'Peek': (enter: 'rise', body: 'tilt', fx: ['sparkles']),
  'Gaming': (enter: 'pop', body: 'headbang', fx: ['notes']),
  'Cuddle': (enter: 'pop', body: 'sway', fx: ['hearts']),
  'Angry': (enter: 'slam', body: 'shake', fx: ['redFlash', 'steam', 'anger']),
  'Hug': (enter: 'pop', body: 'heartbeat', fx: ['heartBurst', 'hearts']),
  'Aww': (enter: 'pop', body: 'sway', fx: ['sparkles', 'hearts']),
  'Kiss': (enter: 'pop', body: 'nod', fx: ['kiss', 'hearts']),
  'Crying': (enter: 'drop', body: 'shiver', fx: ['tears', 'cloud']),
  'Huh?': (enter: 'pop', body: 'tilt', fx: ['question']),
  'Swag': (enter: 'slideR', body: 'swagger', fx: ['shine', 'sparkles', 'speed']),
  'Hide': (enter: 'door', body: 'tilt', fx: ['sweat']),
  'Chill': (enter: 'pop', body: 'breathe', fx: ['bubbles', 'sparkles']),
  'Sleep': (enter: 'rise', body: 'breathe', fx: ['zzz']),
  'Mysterious': (enter: 'fade', body: 'breathe', fx: ['smoke']),
  'Blessed': (enter: 'float', body: 'breathe', fx: ['halo', 'sparkles']),
  'Devil': (enter: 'slam', body: 'shake', fx: ['flames', 'smoke']),
  'Romantic': (enter: 'pop', body: 'sway', fx: ['petals', 'hearts']),
  'Heart Eyes': (enter: 'pop', body: 'heartbeat', fx: ['heartBurst', 'hearts']),
  'LOL': (enter: 'pop', body: 'bounce', fx: ['tearsJoy']),
  'Shout': (enter: 'slam', body: 'shake', fx: ['rings', 'flash']),
  'Mad': (enter: 'slam', body: 'shiver', fx: ['steam', 'anger']),
  'Sad': (enter: 'drop', body: 'breathe', fx: ['cloud']),
  'Thinking': (enter: 'pop', body: 'tilt', fx: ['thought', 'question']),
  'Facepalm': (enter: 'drop', body: 'nod', fx: ['sweat']),
  'No': (enter: 'slideL', body: 'headshake', fx: ['redFlash', 'rings']),
  'OK': (enter: 'pop', body: 'nod', fx: ['stars', 'sparkles']),
  'Peek2': (enter: 'door', body: 'tilt', fx: ['sparkles']),
  'Broken': (enter: 'drop', body: 'shiver', fx: ['crack', 'tears']),
  'Legend': (enter: 'spin', body: 'swagger', fx: ['rays', 'shine', 'confetti', 'sparkles']),
  'Strong': (enter: 'slam', body: 'hop', fx: ['rings', 'stars']),
  'Good Job': (enter: 'pop', body: 'nod', fx: ['stars', 'confetti']),
  'Gift': (enter: 'pop', body: 'hop', fx: ['confetti', 'sparkles', 'flash']),
  'Eat': (enter: 'pop', body: 'chomp', fx: ['foodSteam', 'sparkles']),
  'Drink': (enter: 'pop', body: 'breathe', fx: ['bubbles']),
  'Popcorn': (enter: 'pop', body: 'bounce', fx: ['popcorn']),
  'Cheer': (enter: 'slam', body: 'hop', fx: ['confetti', 'rings']),
  'Please': (enter: 'pop', body: 'heartbeat', fx: ['sparkles', 'hearts']),
  'Bye': (enter: 'slideL', body: 'wave', fx: ['sparkles']),
  'Good Night': (enter: 'drop', body: 'swing', fx: ['moon', 'zzz', 'stars']),
};

/* ---------------------------------------------------------------- keyframes (framer-motion's rules) */

typedef _Ease = double Function(double);
double _linear(double x) => x;
double _easeOut(double x) => Curves.easeOut.transform(x);
double _easeIn(double x) => Curves.easeIn.transform(x);
double _easeInOut(double x) => Curves.easeInOut.transform(x);

/// The value at [p] (0…1) of keyframes [v] at [times] (evenly spaced when null); [ease] applies to each segment.
double _k(double p, List<double> v, {List<double>? times, _Ease ease = _easeInOut}) {
  if (v.length == 1) return v.first;
  final t = times ?? [for (var i = 0; i < v.length; i++) i / (v.length - 1)];
  if (p <= t.first) return v.first;
  for (var i = 1; i < v.length; i++) {
    if (p <= t[i]) {
      final span = t[i] - t[i - 1];
      final f = span <= 0 ? 1.0 : ease(((p - t[i - 1]) / span).clamp(0.0, 1.0));
      return v[i - 1] + (v[i] - v[i - 1]) * f;
    }
  }
  return v.last;
}

/// A small deterministic spread, so every viewer sees the same scene.
double _rnd(int i, [double k = 1]) => ((sin(i * 12.9898 * k + 78.233) * 43758.5453) % 1 + 1) % 1;

/// A one-off animation: [p] for a part that starts at [delay] s and lasts [dur] s (null before it starts).
double? _once(double sec, double delay, double dur) {
  if (sec < delay) return null;
  return ((sec - delay) / dur).clamp(0.0, 1.0);
}

class _Pose {
  double opacity = 1, x = 0, y = 0, scale = 1, scaleX = 1, scaleY = 1, rotate = 0; // rotate in degrees
  double clipTop = 0, clipBottom = 0, clipLeft = 0, blur = 0;
}

/// Puts [child] at its pose. [origin] is the pivot (0…1 of the box).
Widget _posed(_Pose p, Widget child, {Alignment origin = Alignment.center}) {
  // A zero (or broken) scale can't be drawn: the matrix has no inverse and painting a picture inside it throws on
  // every frame. At that size the part is invisible anyway, so it is simply left out.
  final sx = p.scale * p.scaleX, sy = p.scale * p.scaleY;
  if (!sx.isFinite || !sy.isFinite || sx.abs() < .002 || sy.abs() < .002 || !p.x.isFinite || !p.y.isFinite || !p.rotate.isFinite) {
    return const SizedBox.shrink();
  }
  Widget w = Transform(
    alignment: origin,
    transform: Matrix4.identity()
      ..translateByDouble(p.x, p.y, 0, 1)
      ..rotateZ(p.rotate * pi / 180)
      ..scaleByDouble(p.scale * p.scaleX, p.scale * p.scaleY, 1, 1),
    child: child,
  );
  if (p.opacity < 1) w = Opacity(opacity: p.opacity.clamp(0.0, 1.0), child: w);
  return w;
}

/* ---------------------------------------------------------------- entrance and exit */

_Pose _enter(String kind, double d, double sec) {
  final p = (sec / _T).clamp(0.0, 1.0);
  final o = _Pose();
  switch (kind) {
    case 'drop':
      const List<double> t = [0.0, .1, .15, .19, .9, 1];
      o.y = _k(p, [-d * .9, 0, -d * .12, 0, 0, d * .15], times: t, ease: _easeOut);
      o.scaleY = _k(p, [1.15, .8, 1.06, 1, 1, 1], times: t, ease: _easeOut);
      o.scaleX = _k(p, [.9, 1.18, .96, 1, 1, 1], times: t, ease: _easeOut);
      o.opacity = _k(p, [0, 1, 1, 1, 1, 0], times: t, ease: _easeOut);
    case 'rise':
      const List<double> t = [0.0, .13, .17, .88, 1];
      o.y = _k(p, [d * .55, -3, 0, 0, d * .55], times: t, ease: _easeOut);
      o.opacity = _k(p, [0, 1, 1, 1, 0], times: t, ease: _easeOut);
      o.clipBottom = _k(p, [1, 0, 0, 0, 1], times: t, ease: _easeOut);
    case 'door':
      const List<double> t = [0.0, .13, .17, .88, 1];
      o.x = _k(p, [d * .35, -2, 0, 0, d * .35], times: t, ease: _easeOut);
      o.opacity = _k(p, [0, 1, 1, 1, 0], times: t, ease: _easeOut);
      o.clipLeft = _k(p, [1, 0, 0, 0, 1], times: t, ease: _easeOut);
    case 'slam':
      const List<double> t = [0.0, .07, .11, .15, .9, 1];
      o.scale = _k(p, [2.2, .86, 1.08, 1, 1, .6], times: t, ease: _easeIn);
      o.opacity = _k(p, [0, 1, 1, 1, 1, 0], times: t, ease: _easeIn);
      o.rotate = _k(p, [-12, 3, -1, 0, 0, 0], times: t, ease: _easeIn);
    case 'spin':
      const List<double> t = [0.0, .14, .18, .9, 1];
      o.scale = _k(p, [0, 1.15, 1, 1, .4], times: t, ease: _easeOut);
      o.rotate = _k(p, [-360, 10, 0, 0, 180], times: t, ease: _easeOut);
      o.opacity = _k(p, [0, 1, 1, 1, 0], times: t, ease: _easeOut);
    case 'slideL':
    case 'slideR':
      final s = kind == 'slideL' ? 1 : -1;
      const List<double> t = [0.0, .12, .16, .88, 1];
      o.x = _k(p, [-d * .9 * s, 6.0 * s, 0, 0, d * .9 * s], times: t, ease: _easeOut);
      o.rotate = _k(p, [-14.0 * s, 4.0 * s, 0, 0, 12.0 * s], times: t, ease: _easeOut);
      o.opacity = _k(p, [0, 1, 1, 1, 0], times: t, ease: _easeOut);
    case 'fade':
      const List<double> t = [0.0, .12, .22, .86, 1];
      o.opacity = _k(p, [0, .6, 1, 1, 0], times: t);
      o.scale = _k(p, [.85, .95, 1, 1, 1.05], times: t);
      o.blur = _k(p, [6, 2, 0, 0, 6], times: t);
    case 'float':
      const List<double> t = [0.0, .2, .86, 1];
      o.y = _k(p, [-d * .5, 0, 0, -d * .4], times: t, ease: _easeOut);
      o.opacity = _k(p, [0, 1, 1, 0], times: t, ease: _easeOut);
      o.scale = _k(p, [.8, 1, 1, .9], times: t, ease: _easeOut);
    default: // pop
      const List<double> t = [0.0, .07, .11, .14, .17, .9, 1];
      o.scale = _k(p, [.2, 1.18, .92, 1.04, 1, 1, .5], times: t);
      o.opacity = _k(p, [0, 1, 1, 1, 1, 1, 0], times: t);
      o.y = _k(p, [8, -4, 0, 0, 0, 0, 6], times: t);
  }
  return o;
}

/* ---------------------------------------------------------------- body moves (after the entrance) */

const _start = .55; // seconds: when the body starts moving

/// Where a repeating body move is at: 0…1 within its loop (holding at 1 through the repeat delay).
double _loop(double sec, double dur, [double repeatDelay = 0]) {
  final local = sec - _start;
  if (local <= 0) return 0;
  final cycle = dur + repeatDelay;
  return ((local % cycle) / dur).clamp(0.0, 1.0);
}

({_Pose pose, Alignment origin}) _body(String kind, double sec) {
  final o = _Pose();
  var origin = const Alignment(0, .84); // 50% 92%
  switch (kind) {
    case 'bounce':
      final p = _loop(sec, .55);
      o.scaleY = _k(p, [1, .86, 1.1, 1]);
      o.scaleX = _k(p, [1, 1.12, .94, 1]);
      o.y = _k(p, [0, 0, -9, 0]);
    case 'wave':
      o.rotate = _k(_loop(sec, 1.3), [0, -12, 10, -12, 10, 0]);
    case 'sway':
      o.rotate = _k(_loop(sec, 1.6), [-5, 5, -5]);
    case 'swagger':
      final p = _loop(sec, 1.1);
      o.rotate = _k(p, [-4, 4, -4]);
      o.x = _k(p, [-2, 2, -2]);
      o.scaleY = _k(p, [1, .97, 1]);
    case 'shake':
      final p = _loop(sec, .5, .25);
      o.x = _k(p, [0, -5, 5, -5, 5, -3, 3, 0]);
      o.rotate = _k(p, [0, -3, 3, -3, 3, 0, 0, 0]);
    case 'nod':
      final p = _loop(sec, 1.2, .2);
      o.rotate = _k(p, [0, 6, 0, 6, 0]);
      o.y = _k(p, [0, 2, 0, 2, 0]);
    case 'breathe':
      final p = _loop(sec, 1.8);
      o.scaleY = _k(p, [1, 1.045, 1]);
      o.scaleX = _k(p, [1, .985, 1]);
    case 'hop':
      final p = _loop(sec, .8, .15);
      o.y = _k(p, [0, 0, -16, 0, 0]);
      o.scaleY = _k(p, [1, .8, 1.12, .88, 1]);
      o.scaleX = _k(p, [1, 1.18, .92, 1.12, 1]);
    case 'headbang':
      final p = _loop(sec, .45);
      o.rotate = _k(p, [-7, 7, -7]);
      o.y = _k(p, [0, 3, 0]);
    case 'shiver':
      final p = _loop(sec, .35, .35);
      o.x = _k(p, [0, -2, 2, -2, 2, 0]);
      o.scaleY = _k(p, [1, .98, 1, .98, 1, 1]);
    case 'heartbeat':
      o.scale = _k(_loop(sec, .9), [1, 1.12, .98, 1.08, 1, 1], times: const [0, .14, .28, .42, .6, 1]);
    case 'tilt':
      o.rotate = _k(_loop(sec, 1.6), [0, -10, -10, 0, 0]);
    case 'swing':
      o.rotate = _k(_loop(sec, 2.2), [-9, 9, -9]);
      origin = Alignment.topCenter;
    case 'headshake':
      o.rotate = _k(_loop(sec, .75, .35), [0, -9, 9, -9, 9, 0]);
    case 'chomp':
      final p = _loop(sec, .6, .15);
      o.scaleY = _k(p, [1, .93, 1, .93, 1]);
      o.y = _k(p, [0, 2, 0, 2, 0]);
  }
  return (pose: o, origin: origin);
}

/* ---------------------------------------------------------------- effects */

const _behind = {'halo', 'rays', 'redFlash'};

/// One moving part of an effect, placed at ([left], [top]) inside the d × d box.
Widget _part(double left, double top, _Pose? pose, Widget child, {Alignment origin = Alignment.center}) {
  if (pose == null || pose.opacity <= 0) return const SizedBox.shrink();
  return Positioned(left: left, top: top, child: _posed(pose, child, origin: origin));
}

Widget _glyph(String s, double size, {Color? color, FontWeight? weight, List<Shadow>? shadows}) =>
    Text(s, style: TextStyle(fontSize: size, height: 1, color: color, fontWeight: weight, shadows: shadows));

Widget _dot(double w, double h, {Color? color, Gradient? gradient, BorderRadius? radius, BoxBorder? border, List<BoxShadow>? shadow, BoxShape shape = BoxShape.rectangle}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: color, gradient: gradient, borderRadius: shape == BoxShape.circle ? null : radius, border: border, boxShadow: shadow, shape: shape),
    );

const _drop = BorderRadius.only(topLeft: Radius.elliptical(50, 60), topRight: Radius.elliptical(50, 60), bottomLeft: Radius.elliptical(50, 40), bottomRight: Radius.elliptical(50, 40));

List<Widget> _fx(String kind, double d, double sec, String asset) {
  _Pose pose(double? p, {List<double>? opacity, List<double>? x, List<double>? y, List<double>? scale, List<double>? scaleX, List<double>? scaleY, List<double>? rotate, List<double>? times, _Ease ease = _easeInOut}) {
    final o = _Pose();
    if (p == null) return o..opacity = 0;
    if (opacity != null) o.opacity = _k(p, opacity, times: times, ease: ease);
    if (x != null) o.x = _k(p, x, times: times, ease: ease);
    if (y != null) o.y = _k(p, y, times: times, ease: ease);
    if (scale != null) o.scale = _k(p, scale, times: times, ease: ease);
    if (scaleX != null) o.scaleX = _k(p, scaleX, times: times, ease: ease);
    if (scaleY != null) o.scaleY = _k(p, scaleY, times: times, ease: ease);
    if (rotate != null) o.rotate = _k(p, rotate, times: times, ease: ease);
    return o;
  }

  switch (kind) {
    case 'hearts':
      return [
        for (var i = 0; i < 7; i++)
          _part(d * (.15 + _rnd(i) * .7), d * .55,
              pose(_once(sec, .5 + i * .36, 1.7), opacity: const [0, 1, 0], y: [0, -d * (.7 + _rnd(i, 3) * .3)], x: [0, (_rnd(i, 4) - .5) * 24, (_rnd(i, 5) - .5) * 30], scale: const [.4, 1.1, .8], ease: _easeOut),
              _glyph(const ['💖', '💕', '❤️', '💗'][i % 4], d * (.12 + _rnd(i, 2) * .08))),
      ];
    case 'heartBurst':
      return [
        for (var i = 0; i < 10; i++)
          _part(d / 2 - d * .06, d / 2 - d * .06,
              pose(_once(sec, .32, 1.1), opacity: const [0, 1, 0], x: [0, cos(i / 10 * 2 * pi) * d * .62], y: [0, sin(i / 10 * 2 * pi) * d * .62], scale: const [.2, 1.2, .6], rotate: [0, (_rnd(i) - .5) * 60], ease: _easeOut),
              _glyph('❤️', d * .13)),
      ];
    case 'tears':
      return [
        for (var i = 0; i < 12; i++)
          _part(d * (i.isOdd ? .66 : .34), d * .46,
              pose(_once(sec, .5 + (i ~/ 2) * .42, .9), opacity: const [0, 1, 1, 0], y: [0, d * .18, d * .42], x: [0, (i.isOdd ? 1 : -1) * d * .04], ease: _easeIn),
              _dot(d * .05, d * .075, radius: _drop, gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFBFE7FF), Color(0xFF4AA8FF)]), shadow: const [BoxShadow(color: Color(0xCC78BEFF), blurRadius: 4)])),
      ];
    case 'tearsJoy':
      return [
        for (var i = 0; i < 12; i++)
          _part(d * (i.isOdd ? .7 : .3), d * .42,
              pose(_once(sec, .55 + (i ~/ 2) * .4, .8), opacity: const [0, 1, 0], x: [0, (i.isOdd ? 1 : -1) * d * .22, (i.isOdd ? 1 : -1) * d * .36], y: [0, -d * .12, d * .16], ease: _easeOut),
              _dot(d * .055, d * .055, shape: BoxShape.circle, gradient: const RadialGradient(center: Alignment(-.3, -.3), colors: [Color(0xFFE8F7FF), Color(0xFF3A9CFF)]))),
      ];
    case 'zzz':
      return [
        for (var i = 0; i < 5; i++)
          _part(d * .62, d * .18,
              pose(_once(sec, .6 + i * .55, 1.6), opacity: const [0, 1, 0], x: [0, d * .32], y: [0, -d * .45], rotate: const [0, -12, 8], ease: _easeOut),
              _glyph('Z', d * (.12 + i * .03), color: const Color(0xFF9FC3FF), weight: FontWeight.w900, shadows: const [Shadow(color: Color(0xE68CB4FF), blurRadius: 6)])),
      ];
    case 'notes':
      return [
        for (var i = 0; i < 8; i++)
          _part(d * (i.isOdd ? .82 : .05), d * .35,
              pose(_once(sec, .5 + i * .33, 1.4), opacity: const [0, 1, 0], y: [0, -d * .6], x: [0, (i.isOdd ? 1 : -1) * 10, (i.isOdd ? -1 : 1) * 6], rotate: const [0, 15, -10], ease: _easeOut),
              _glyph(i.isOdd ? '♫' : '♪', d * .15, color: const [Color(0xFFC9A0FF), Color(0xFFFF9AD5), Color(0xFF9FE0FF)][i % 3], shadows: const [Shadow(color: Color(0xE6C9A0FF), blurRadius: 6)])),
      ];
    case 'sparkles':
      return [
        for (var i = 0; i < 9; i++)
          _part(d * (.02 + _rnd(i, 7) * .9), d * (.02 + _rnd(i, 8) * .8),
              pose(_once(sec, .45 + _rnd(i, 10) * 2.4, .7), opacity: const [0, 1, 0], scale: const [0, 1.3, 0], rotate: const [0, 90]),
              _glyph('✦', d * (.08 + _rnd(i, 9) * .07), color: const Color(0xFFFFE9A8), shadows: const [Shadow(color: Color(0xFFFFD36B), blurRadius: 8)])),
      ];
    case 'steam':
      return [
        for (var i = 0; i < 8; i++)
          _part(d * (i.isOdd ? .66 : .24), d * .08,
              pose(_once(sec, .5 + i * .32, 1), opacity: const [0, .95, 0], y: [0, -d * .35], x: [0, (i.isOdd ? 1 : -1) * d * .15], scale: const [.4, 1.4, 1.9], ease: _easeOut),
              _dot(d * .16, d * .16, shape: BoxShape.circle, gradient: const RadialGradient(colors: [Color(0xF2FFFFFF), Color(0x33FFFFFF), Color(0x00FFFFFF)], stops: [0, .7, 1]))),
      ];
    case 'anger':
      return [
        _part(d * .7, d * .02, pose(_once(sec, .4, 2.8), opacity: const [0, 1, 1, 1, 1, 0], scale: const [.3, 1.3, .9, 1.25, .9, 1.2], times: const [0, .1, .3, .5, .75, 1]), _glyph('💢', d * .22)),
      ];
    case 'rings':
      return [
        for (var i = 0; i < 4; i++)
          _part(d * .1, d * .1, pose(_once(sec, .3 + i * .6, .85), opacity: const [0, .9, 0], scale: const [.5, 1.7], ease: _easeOut),
              _dot(d * .8, d * .8, shape: BoxShape.circle, border: Border.all(color: const Color(0xE6FFE6A0), width: max(2, d * .03)), shadow: const [BoxShadow(color: Color(0xCCFFD278), blurRadius: 12)])),
      ];
    case 'confetti':
      return [
        for (var i = 0; i < 22; i++)
          () {
            final a = -pi / 2 + (_rnd(i, 11) - .5) * 2.2;
            final r = d * (.5 + _rnd(i, 12) * .45);
            return _part(d / 2, d / 2,
                pose(_once(sec, .35 + (i % 2) * 1.3, 1.6), opacity: const [0, 1, 1, 0], x: [0, cos(a) * r, cos(a) * r * 1.1], y: [0, sin(a) * r, sin(a) * r + d * .55], rotate: [0, 720.0 * (_rnd(i, 13) > .5 ? 1 : -1)], ease: _easeOut),
                _dot(d * .045, d * .085, radius: BorderRadius.circular(2), color: const [Color(0xFFFF5C8A), Color(0xFFFFD23F), Color(0xFF3DDC84), Color(0xFF5EC8FF), Color(0xFFC38BFF), Color(0xFFFF8A3D)][i % 6]));
          }(),
      ];
    case 'question':
      return [
        _part(d * .72, -d * .02,
            pose(_once(sec, .4, 2.8), opacity: const [0, 1, 1, 1, 0], y: const [8, 0, -4, 0, -6], rotate: const [0, -15, 12, -10, 0], scale: const [.3, 1.2, 1, 1.15, 1], times: const [0, .1, .4, .7, 1]),
            _glyph('?', d * .24, color: const Color(0xFF9FC3FF), weight: FontWeight.w900, shadows: const [Shadow(color: Color(0xE696BEFF), blurRadius: 8)])),
      ];
    case 'flames':
      return [
        for (var i = 0; i < 2; i++)
          _part(d * (i == 1 ? .78 : 0), d * .62,
              pose(_once(sec, .4 + i * .1, 2.8), opacity: const [0, 1, 1, 1, 0], scaleY: const [.4, 1.2, .9, 1.25, 1], scaleX: const [.8, .9, 1.1, .9, 1], times: const [0, .15, .4, .7, 1]),
              _glyph('🔥', d * .24), origin: Alignment.bottomCenter),
      ];
    case 'halo':
      final p = _once(sec, 0, _T);
      return [
        _part(-d * .15, -d * .15, pose(p, opacity: const [0, 1, .6, 1, .6, 1, 0], scale: const [.6, 1, .95, 1.05, .95, 1, 1.1], times: const [0, .15, .35, .55, .7, .85, 1]),
            _dot(d * 1.3, d * 1.3, shape: BoxShape.circle, gradient: const RadialGradient(colors: [Color(0x8CFFECAA), Color(0x2EFFD678), Color(0x00FFD678)], stops: [0, .45, .7]))),
        _part(-d * .25, -d * .25, pose(p, opacity: const [0, 1, 1, 0], rotate: const [0, 90], times: const [0, .2, .85, 1], ease: _linear), _rays(d * 1.5, const Color(0x47FFF0BE), 6, 24, .3, .68)),
      ];
    case 'rays':
      return [
        _part(-d * .3, -d * .3, pose(_once(sec, 0, _T), opacity: const [0, 1, 1, 0], rotate: const [0, 120], scale: const [.5, 1, 1, 1.1], times: const [0, .15, .85, 1], ease: _linear),
            _rays(d * 1.6, const Color(0x73FFD25A), 8, 22, .25, .66)),
      ];
    case 'petals':
      return [
        for (var i = 0; i < 9; i++)
          _part(d * _rnd(i, 14), -d * .1,
              pose(_once(sec, .4 + i * .3, 1.9), opacity: const [0, 1, 1, 0], y: [0, d * 1.05], x: const [0, 12, -8, 10], rotate: const [0, 160, 320], ease: _linear),
              _dot(d * .07, d * .1,
                  radius: const BorderRadius.only(topLeft: Radius.elliptical(80, 80), bottomRight: Radius.elliptical(80, 80)),
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFC1D9), Color(0xFFFF6B9D)]))),
      ];
    case 'popcorn':
      return [
        for (var i = 0; i < 12; i++)
          () {
            final dir = (_rnd(i, 15) - .5) * 2;
            return _part(d * .46, d * .62,
                pose(_once(sec, .5 + i * .22, 1.1), opacity: const [0, 1, 1, 0], x: [0, dir * d * .3, dir * d * .45], y: [0, -d * (.45 + _rnd(i, 16) * .25), d * .1], rotate: [0, dir * 280], ease: _easeOut),
                _dot(d * .08, d * .07, radius: BorderRadius.circular(d * .04), gradient: const RadialGradient(center: Alignment(-.2, -.2), colors: [Color(0xFFFFFDF2), Color(0xFFF5D98A)]), shadow: const [BoxShadow(color: Color(0x4D000000), offset: Offset(0, 1), blurRadius: 2)]));
          }(),
      ];
    case 'kiss':
      return [
        for (var i = 0; i < 3; i++)
          _part(d * .45, d * .5, pose(_once(sec, .6 + i * .85, 1.2), opacity: const [0, 1, 1, 0], x: [0, d * .35, d * .6], y: [0, -d * .2, -d * .5], scale: const [.3, 1.2, .9], rotate: const [0, 15, -10], ease: _easeOut), _glyph('💋', d * .18)),
      ];
    case 'crack':
      return [
        _part(d * .36, -d * .1, pose(_once(sec, .4, 2.6), opacity: const [0, 1, 1, 1, 0], scale: const [.3, 1.2, 1, 1, .8], x: const [0, 0, -3, 3, 0], y: [0, 0, 0, 0, d * .3], times: const [0, .12, .3, .45, 1]), _glyph('💔', d * .3)),
        for (var i = 0; i < 6; i++)
          _part(d * .5, d * .06, pose(_once(sec, 1.2, 1), opacity: const [0, 1, 0], x: [0, (_rnd(i, 17) - .5) * d * .5], y: [0, d * (.3 + _rnd(i, 18) * .3)], rotate: const [45, 225], ease: _easeIn), _dot(d * .035, d * .035, color: const Color(0xFFFF4D6D))),
      ];
    case 'stars':
      return [
        for (var i = 0; i < 5; i++)
          () {
            final a = i / 5 * 2 * pi;
            return _part(d / 2 - d * .06, d / 2 - d * .06,
                pose(_once(sec, .45, 2.6), opacity: const [0, 1, 1, 0], x: [cos(a) * d * .55, cos(a + 2) * d * .55, cos(a + 4) * d * .55], y: [sin(a) * d * .5, sin(a + 2) * d * .5, sin(a + 4) * d * .5], scale: const [.5, 1, .7], ease: _linear),
                _glyph('⭐', d * .13));
          }(),
      ];
    case 'sweat':
      return [
        for (var i = 0; i < 2; i++)
          _part(d * .68, d * .12, pose(_once(sec, .6 + i * 1.3, 1.1), opacity: const [0, 1, 1, 0], y: [0, 0, d * .25], scale: const [.4, 1, 1], times: const [0, .3, 1], ease: _easeIn),
              _dot(d * .07, d * .1, radius: _drop, gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE6F6FF), Color(0xFF79C4FF)]), shadow: const [BoxShadow(color: Color(0xCC78BEFF), blurRadius: 4)])),
      ];
    case 'cloud':
      return [
        _part(d * .28, -d * .26, pose(_once(sec, .35, 3), opacity: const [0, 1, 1, 0], y: const [-10, 0, 0, -6], x: const [0, -4, 4, 0], times: const [0, .1, .85, 1]),
            ColorFiltered(colorFilter: const ColorFilter.matrix([.55, .25, .05, 0, 0, .15, .65, .05, 0, 0, .15, .25, .45, 0, 0, 0, 0, 0, 1, 0]), child: _glyph('☁️', d * .36))),
        for (var i = 0; i < 10; i++)
          _part(d * (.36 + _rnd(i, 19) * .28), d * .05, pose(_once(sec, .7 + i * .22, .55), opacity: const [0, 1, 0], y: [0, d * .35], ease: _easeIn), _dot(2, d * .07, radius: BorderRadius.circular(2), color: const Color(0xE696C8FF))),
      ];
    case 'smoke':
      return [
        for (var i = 0; i < 7; i++)
          _part(d * (.1 + _rnd(i, 20) * .7), d * .7, pose(_once(sec, .2 + i * .4, 1.6), opacity: const [0, .9, 0], y: [0, -d * .55], scale: const [.6, 1.6], ease: _easeOut),
              _dot(d * .3, d * .3, shape: BoxShape.circle, gradient: const RadialGradient(colors: [Color(0x8C6E5A8C), Color(0x006E5A8C)], stops: [0, .7]))),
      ];
    case 'bubbles':
      return [
        for (var i = 0; i < 9; i++)
          _part(d * (.3 + _rnd(i, 21) * .4), d * .55, pose(_once(sec, .5 + i * .3, 1.5), opacity: const [0, 1, 0], y: [0, -d * .6], x: const [0, 6, -6, 4], ease: _easeOut),
              _dot(d * (.04 + _rnd(i, 22) * .05), d * (.04 + _rnd(i, 22) * .05), shape: BoxShape.circle, color: const Color(0x26FFFFFF), border: Border.all(color: const Color(0xE6DCF0FF), width: 1.5))),
      ];
    case 'flash':
      return [
        _part(-d * .1, -d * .1, pose(_once(sec, .22, .45), opacity: const [0, 1, 0], scale: const [.5, 1.3], ease: _easeOut),
            _dot(d * 1.2, d * 1.2, shape: BoxShape.circle, gradient: const RadialGradient(colors: [Color(0xF2FFFFFF), Color(0x66FFF0C8), Color(0x00FFF0C8)], stops: [0, .4, .7]))),
      ];
    case 'redFlash':
      return [
        _part(-d * .1, -d * .1, pose(_once(sec, .25, 2.6), opacity: const [0, 1, .3, .9, .3, .8, 0]),
            _dot(d * 1.2, d * 1.2, shape: BoxShape.circle, gradient: const RadialGradient(colors: [Color(0x8CFF3C3C), Color(0x00FF3C3C)], stops: [0, .65]))),
      ];
    case 'thought':
      return [
        for (var i = 0; i < 3; i++)
          _part(d * (.6 + i * .08), d * (.3 - i * .09), pose(_once(sec, .4 + i * .25, 2.6), opacity: const [0, 1, 1, 0], scale: const [0, 1, 1, .8], times: const [0, .1, .9, 1]),
              _dot(d * (.04 + i * .025), d * (.04 + i * .025), shape: BoxShape.circle, color: const Color(0xE6FFFFFF))),
      ];
    case 'foodSteam':
      return [
        for (var i = 0; i < 6; i++)
          _part(d * (.3 + (i % 3) * .14), d * .6, pose(_once(sec, .5 + i * .45, 1.3), opacity: const [0, .9, 0], y: [0, -d * .3], x: const [0, 5, -5, 3], scaleY: const [.6, 1.2], ease: _easeOut),
              _dot(3, d * .22, radius: BorderRadius.circular(4), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00FFFFFF), Color(0xD9FFFFFF), Color(0x00FFFFFF)]))),
      ];
    case 'moon':
      return [
        _part(d * .78, -d * .12, pose(_once(sec, .3, 3), opacity: const [0, 1, 1, 0], rotate: const [-20, 15, -15, 10], y: const [-8, 0, 0, -6], times: const [0, .2, .7, 1]),
            _glyph('🌙', d * .24, shadows: const [Shadow(color: Color(0xFFFFE08A), blurRadius: 6)]), origin: Alignment.topCenter),
      ];
    case 'speed':
      return [
        for (var i = 0; i < 5; i++)
          _part(-d * .25, d * (.2 + i * .14), pose(_once(sec, .02 + i * .04, .4), opacity: const [0, 1, 0], x: [-d * .2, d * .1], ease: _easeOut),
              _dot(d * .35, 2, radius: BorderRadius.circular(2), gradient: const LinearGradient(colors: [Color(0x00FFFFFF), Color(0xD9FFFFFF)]))),
      ];
  }
  return const [];
}

/// Sun rays (a repeating conic pattern) faded out towards the edge.
Widget _rays(double size, Color color, double on, double every, double solid, double fade) => ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => RadialGradient(colors: const [Colors.black, Colors.black, Colors.transparent], stops: [0, solid, fade]).createShader(r),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: SweepGradient(
            endAngle: every * pi / 180,
            colors: [color, color, color.withValues(alpha: 0), color.withValues(alpha: 0)],
            stops: [0, on / every, on / every, 1],
            tileMode: TileMode.repeated,
          ),
        ),
      ),
    );

/// One panda sticker scene, [d] × [d], at [ms] into its 3.6 s.
class PandaScene extends StatelessWidget {
  final String asset, label;
  final double d, ms;
  const PandaScene({super.key, required this.asset, required this.label, required this.d, required this.ms});

  @override
  Widget build(BuildContext context) {
    final sec = ms / 1000;
    final play = _plays[label] ?? (enter: 'pop', body: 'sway', fx: ['sparkles']);
    final enter = _enter(play.enter, d, sec);
    final body = _body(play.body, sec);
    final p = (sec / _T).clamp(0.0, 1.0);

    Widget panda = Image.asset(asset, width: d, height: d, fit: BoxFit.contain);
    panda = Stack(clipBehavior: Clip.none, children: [
        // drop-shadow(0 6px 10px rgba(0,0,0,.55)): a dark copy just below, without a per-frame blur
        Transform.translate(
          offset: const Offset(0, 5),
          child: ColorFiltered(colorFilter: const ColorFilter.mode(Color(0x47000000), BlendMode.srcIn), child: Image.asset(asset, width: d, height: d, fit: BoxFit.contain)),
        ),
        if (play.fx.contains('shine')) _shine(panda, sec) else panda,
      ]);
    panda = _posed(body.pose, SizedBox(width: d, height: d, child: panda), origin: body.origin);
    // The entrance and exit (the peek-in clip moves with the panda, as on the web)
    if (enter.clipBottom > 0 || enter.clipLeft > 0) {
      panda = ClipRect(clipper: _Inset(bottom: enter.clipBottom, left: enter.clipLeft), child: panda);
    }
    Widget moving = _posed(enter, panda);
    if (enter.blur > .05) moving = ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: enter.blur / 2, sigmaY: enter.blur / 2), child: moving);

    return IgnorePointer(
      child: SizedBox(
        width: d,
        height: d,
        child: Stack(clipBehavior: Clip.none, children: [
          for (final f in play.fx.where(_behind.contains)) ..._fx(f, d, sec, asset),
          // Soft ground shadow
          Positioned(
            left: d * .22,
            right: d * .22,
            bottom: d * .02,
            height: d * .09,
            child: Opacity(
              opacity: _k(p, const [0, 1, 1, 0], times: const [0, .15, .88, 1]),
              child: Transform.scale(
                scaleX: _k(p, const [.5, 1, 1, .6], times: const [0, .15, .88, 1]),
                child: const DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(colors: [Color(0x73000000), Color(0x00000000)]))),
              ),
            ),
          ),
          Positioned.fill(child: moving),
          for (final f in play.fx.where((f) => !_behind.contains(f) && f != 'shine')) ..._fx(f, d, sec, asset),
        ]),
      ),
    );
  }

  /// A light sweeping across the sticker (only over its own shape).
  Widget _shine(Widget panda, double sec) {
    // 0.75 s sweeps from 0.7 s, 3 times with 0.55 s between
    final local = sec - .7;
    double? at;
    if (local >= 0) {
      final cycle = .75 + .55;
      final n = local ~/ cycle;
      final f = (local % cycle) / .75;
      if (n < 3 && f <= 1) at = Curves.easeInOut.transform(f);
    }
    if (at == null) return panda;
    final x = -.6 + 2.0 * at; // -0.6d → 1.4d
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        transform: const GradientRotation(-.35),
        colors: const [Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0xF2FFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF)],
        stops: [0, (x).clamp(0.0, 1.0), (x + .15).clamp(0.0, 1.0), (x + .3).clamp(0.0, 1.0), 1],
      ).createShader(r),
      child: panda,
    );
  }
}

class _Inset extends CustomClipper<Rect> {
  final double bottom, left;
  _Inset({this.bottom = 0, this.left = 0});

  @override
  Rect getClip(Size s) => Rect.fromLTRB(s.width * left, -s.height, s.width * 2, s.height * (1 - bottom));

  @override
  bool shouldReclip(_Inset old) => old.bottom != bottom || old.left != left;
}
