/// Colours for screens drawn over dark artwork: game boards and the inside of a voice room (room backgrounds are
/// dark pictures, like on the web). Everything else in the app uses the light [P] from theme.dart.
///
/// Such a screen imports theme.dart with `hide P, display, body` and imports this file, so its own code stays the same
/// and its text stays light and readable on the artwork.
library;

import 'package:flutter/material.dart';

import 'package:panchayat/core/theme/theme.dart' show Palette, bodyFont, displayFont;

abstract final class P {
  static const Palette current = Palette.dark;

  static Color get ink => current.ink;
  static Color get ink2 => current.ink2;
  static Color get surface => current.surface;
  static Color get surface2 => current.surface2;
  static Color get wine => current.wine;
  static Color get wine2 => current.wine2;
  static Color get line => current.line;
  static Color get lineStrong => current.lineStrong;
  static Color get coral => current.coral;
  static Color get pink => current.pink;
  static Color get gold => current.gold;
  static Color get cream => current.cream;
  static Color get muted => current.muted;
  static Color get speak => current.speak;
  static Color get maroonTop => current.maroonTop;
  static Color get maroonBottom => current.maroonBottom;
  static Color get goldLight => current.goldLight;
  static Color get goldDeep => current.goldDeep;
  static Color get goldShadow => current.goldShadow;
  static Color get onGold => current.onGold;
  static Color get live => current.live;
  static Color get overArt => current.overArt;

  static Color fg(double alpha) => const Color(0xFFFFFFFF).withValues(alpha: alpha);

  static LinearGradient get maroonGradient => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [maroonTop, maroonBottom]);
  static LinearGradient get goldGradient => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [goldLight, goldDeep]);
  static LinearGradient get foil => LinearGradient(colors: current.foilColors, stops: const [0, .3, .45, .6, 1]);
}

TextStyle display(double size, {FontWeight weight = FontWeight.w800, Color? color, double? height, double letterSpacing = 0}) =>
    displayFont(size, weight: weight, color: color ?? P.cream, height: height, letterSpacing: letterSpacing);

TextStyle body(double size, {FontWeight weight = FontWeight.w400, Color? color, double? height, double letterSpacing = 0}) =>
    bodyFont(size, weight: weight, color: color ?? P.cream, height: height, letterSpacing: letterSpacing);
