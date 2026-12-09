/// Panchayat look: the same colours, fonts and gold foil as the web app's app/globals.css.
library;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// One full set of app colours. The names keep the web's roles (ink = page, cream = text, gold = the accent the
/// eye goes to first, coral = alerts/unread), but the values are the owner's black-and-white look.
class Palette {
  final Brightness brightness;
  final Color ink, ink2, surface, surface2, wine, wine2, line, lineStrong;
  final Color cream, muted, gold, onGold, goldLight, goldDeep, goldShadow;
  final Color coral, pink, speak, live, maroonTop, maroonBottom;
  final List<Color> foilColors;

  /// The colour content sits on when it is drawn over a photo or artwork (always light, both themes).
  final Color overArt;

  const Palette({
    required this.brightness,
    required this.ink,
    required this.ink2,
    required this.surface,
    required this.surface2,
    required this.wine,
    required this.wine2,
    required this.line,
    required this.lineStrong,
    required this.cream,
    required this.muted,
    required this.gold,
    required this.onGold,
    required this.goldLight,
    required this.goldDeep,
    required this.goldShadow,
    required this.coral,
    required this.pink,
    required this.speak,
    required this.live,
    required this.maroonTop,
    required this.maroonBottom,
    required this.foilColors,
    this.overArt = const Color(0xFFFFFFFF),
  });

  bool get isDark => brightness == Brightness.dark;

  /// The admin's festival colours as a full palette (the web's lib/festival/theme.ts festivalVars).
  factory Palette.festival({required Color primary, required Color accent, required Color background, required Color surface, required Color text, required bool light}) {
    final base = light ? Palette.light : Palette.dark;
    // Mixed with white (above 0) or black (below 0)
    Color shade(Color c, double a) => Color.lerp(c, a >= 0 ? const Color(0xFFFFFFFF) : const Color(0xFF000000), a.abs())!;
    return Palette(
      brightness: base.brightness,
      ink: background,
      ink2: shade(background, light ? -.04 : .06),
      surface: surface,
      surface2: shade(surface, light ? -.06 : .12),
      wine: light ? base.wine : shade(accent, -.7),
      wine2: light ? base.wine2 : shade(accent, -.82),
      line: text.withValues(alpha: .1),
      lineStrong: text.withValues(alpha: .18),
      cream: text,
      muted: shade(text, light ? .45 : -.35),
      gold: primary,
      onGold: primary.computeLuminance() > .4 ? const Color(0xFF2A1A0C) : const Color(0xFFFFFFFF),
      goldLight: shade(primary, .3),
      goldDeep: shade(primary, -.15),
      goldShadow: shade(primary, -.4),
      coral: accent,
      pink: accent,
      speak: base.speak,
      live: base.live,
      maroonTop: light ? base.maroonTop : shade(accent, -.7),
      maroonBottom: light ? base.maroonBottom : surface,
      foilColors: [shade(primary, -.2), shade(primary, .3), shade(primary, .75), primary, shade(primary, -.28)],
    );
  }

  /// Night: the web app's own look (bharatxaryan app/globals.css @theme), cream text, gold accents, wine for VIP,
  /// lifted a little off pure black so it reads softer (owner, 2026-12-06: "not totally dark").
  static const dark = Palette(
    brightness: Brightness.dark,
    ink: Color(0xFF0D0B12),
    ink2: Color(0xFF131119),
    surface: Color(0xFF1B1822),
    surface2: Color(0xFF26222E),
    wine: Color(0xFF3A1622),
    wine2: Color(0xFF241018),
    line: Color(0x1AFFF1D5),
    lineStrong: Color(0x2EFFF1D5),
    cream: Color(0xFFFFF1D5),
    muted: Color(0xFFAFAAB6),
    gold: Color(0xFFE7BC72),
    onGold: Color(0xFF2A1A0C),
    goldLight: Color(0xFFF6D899),
    goldDeep: Color(0xFFC9954A),
    goldShadow: Color(0xFF8A5A1E),
    coral: Color(0xFFF4515B),
    pink: Color(0xFFFF687C),
    speak: Color(0xFF6FE0A6),
    live: Color(0xFF22C55E),
    maroonTop: Color(0xFF4A1626),
    maroonBottom: Color(0xFF1C1824),
    foilColors: [Color(0xFFB9853A), Color(0xFFF6D899), Color(0xFFFFF4DC), Color(0xFFE7BC72), Color(0xFFA8742F)],
  );

  /// Day: warm ivory pages, cream-white cards, deep brown text and the same gold accent, darker so it reads on a
  /// light page (owner, 2026-12-06: "not totally white").
  static const light = Palette(
    brightness: Brightness.light,
    ink: Color(0xFFF8F2E7),
    ink2: Color(0xFFF2EADC),
    surface: Color(0xFFFFFBF4),
    surface2: Color(0xFFF1E6D3),
    wine: Color(0xFFF6E4E7),
    wine2: Color(0xFFFBF1F2),
    line: Color(0x1F3A2414),
    lineStrong: Color(0x333A2414),
    cream: Color(0xFF2B1A10),
    muted: Color(0xFF7D6E62),
    gold: Color(0xFFA26F25),
    onGold: Color(0xFFFFFFFF),
    goldLight: Color(0xFFD6A24C),
    goldDeep: Color(0xFFA26F25),
    goldShadow: Color(0xFFD9C3A0),
    coral: Color(0xFFE0414B),
    pink: Color(0xFFE2486A),
    speak: Color(0xFF1F9D63),
    live: Color(0xFF16A34A),
    maroonTop: Color(0xFFF5E3DC),
    maroonBottom: Color(0xFFEDE5F1),
    foilColors: [Color(0xFF9A6A22), Color(0xFFD6A24C), Color(0xFFF3D9A4), Color(0xFFC08A3A), Color(0xFF8A5A1E)],
  );
}

/// The colours every screen uses: day or night ([DayNight] in day_night.dart picks one).
abstract final class P {
  static Palette current = Palette.dark;

  static Color get ink => current.ink; // primary background
  static Color get ink2 => current.ink2;
  static Color get surface => current.surface; // cards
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

  /// Text and lines drawn on top of photos and artwork: stays light in both themes.
  static Color get overArt => current.overArt;

  /// The page's own foreground at [alpha] (white on dark, black on light): glass, hairlines, faint text.
  static Color fg(double alpha) => (current.isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000)).withValues(alpha: alpha);

  static LinearGradient get maroonGradient => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [maroonTop, maroonBottom]);
  static LinearGradient get goldGradient => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [goldLight, goldDeep]);
  static LinearGradient get foil => LinearGradient(colors: current.foilColors, stops: const [0, .3, .45, .6, 1]);
}

/// Display font (Bricolage Grotesque) for titles.
TextStyle display(double size, {FontWeight weight = FontWeight.w800, Color? color, double? height, double letterSpacing = 0}) =>
    displayFont(size, weight: weight, color: color ?? P.cream, height: height, letterSpacing: letterSpacing);

/// Body font (Plus Jakarta Sans).
TextStyle body(double size, {FontWeight weight = FontWeight.w400, Color? color, double? height, double letterSpacing = 0}) =>
    bodyFont(size, weight: weight, color: color ?? P.cream, height: height, letterSpacing: letterSpacing);

/// Bricolage Grotesque from the app's own files (assets/fonts, a variable font): the weight and, like the web's
/// font-optical-sizing, the optical size follow the text.
TextStyle displayFont(double size, {FontWeight weight = FontWeight.w800, Color? color, double? height, double letterSpacing = 0}) => TextStyle(
      fontFamily: 'Bricolage Grotesque',
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation.weight(weight.value.toDouble()), FontVariation.opticalSize(size.clamp(12, 96).toDouble())],
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );

/// Plus Jakarta Sans from the app's own files (assets/fonts, a variable font).
TextStyle bodyFont(double size, {FontWeight weight = FontWeight.w400, Color? color, double? height, double letterSpacing = 0}) => TextStyle(
      fontFamily: 'Plus Jakarta Sans',
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation.weight(weight.value.clamp(200, 800).toDouble())],
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );

/// The Material theme for one palette. Calm motion: plain fades for page changes, no ink splash ripples.
ThemeData panchayatTheme([Palette? palette]) {
  final c = palette ?? P.current;
  final base = ThemeData(brightness: c.brightness, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: c.ink,
    splashFactory: NoSplash.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
    colorScheme: c.isDark
        ? ColorScheme.dark(primary: c.gold, secondary: c.pink, surface: c.surface, onPrimary: c.onGold, onSurface: c.cream, error: c.coral)
        : ColorScheme.light(primary: c.gold, secondary: c.pink, surface: c.surface, onPrimary: c.onGold, onSurface: c.cream, error: c.coral),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: c.ink2, modalBackgroundColor: c.ink2),
    dialogTheme: DialogThemeData(backgroundColor: c.ink2),
    textTheme: base.textTheme.apply(fontFamily: 'Plus Jakarta Sans', bodyColor: P.cream, displayColor: P.cream),
    snackBarTheme: SnackBarThemeData(backgroundColor: P.surface2, contentTextStyle: body(13), behavior: SnackBarBehavior.floating),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: P.surface,
      hintStyle: body(14, color: P.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.gold, width: 1.5)),
    ),
  );
}

/// Gold foil text (the web app's `text-foil`).
class FoilText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final int maxLines;
  const FoilText(this.text, {super.key, required this.style, this.maxLines = 1});

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => P.foil.createShader(r),
        child: Text(text, style: style.copyWith(color: Colors.white), maxLines: maxLines, overflow: TextOverflow.ellipsis),
      );
}

/// The raised gold pill button (Join, Save ...).
class GoldButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool expand;
  const GoldButton(this.label, {super.key, this.onPressed, this.busy = false, this.expand = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : .55,
      child: GestureDetector(
        onTap: enabled ? onPressed : null,
        child: Container(
          width: expand ? double.infinity : null,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: P.goldGradient,
            borderRadius: BorderRadius.circular(999),
            boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 12, offset: Offset(0, 4), spreadRadius: -4)],
          ),
          child: busy
              ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: P.onGold))
              : Text(label, style: body(15, weight: FontWeight.w800, color: P.onGold)),
        ),
      ),
    );
  }
}

/// The web app's SectionTitle (components/ui/kit.tsx): pink-to-orange bar, 21px black title, optional "SEE ALL" pill.
class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionTitle(this.title, {super.key, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            width: 6,
            height: 20,
            decoration: BoxDecoration(
              color: P.cream,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(21, weight: FontWeight.w900, letterSpacing: -.4, height: 1.25))),
          if (action != null && onAction != null)
            GestureDetector(
              onTap: onAction,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 4, 8, 4),
                decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(action!.toUpperCase(), style: body(11, weight: FontWeight.w800, color: P.cream.withValues(alpha: .8), letterSpacing: 1.3)),
                  Icon(Icons.chevron_right_rounded, size: 15, color: P.cream.withValues(alpha: .8)),
                ]),
              ),
            ),
        ]),
      );
}

/// The web app's SectionHeader (components/ui/premium.tsx): champagne-to-rose bar, 20px title, an icon after it.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? icon;
  final String? sub;
  const SectionHeader(this.title, {super.key, this.icon, this.sub});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 6,
              height: 20,
              decoration: BoxDecoration(
                color: P.cream,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(20, weight: FontWeight.w900, letterSpacing: -.4, height: 1.25))),
            if (icon != null) ...[const SizedBox(width: 8), icon!],
          ]),
          if (sub != null) Padding(padding: const EdgeInsets.only(left: 14, top: 2), child: Text(sub!, style: body(12, color: P.cream.withValues(alpha: .55)))),
        ]),
      );
}

/// The web app's .pn-glass surface (header buttons, coin pill): a light chip with a hairline.
BoxDecoration pnGlass({double radius = 999}) => BoxDecoration(
      color: P.ink,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: P.line),
      boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 3), spreadRadius: -2)],
    );

/// The web app's .pn-card surface (shortcut tiles, "Sab games"): a white card with a hairline and a soft shadow.
BoxDecoration pnCard({double radius = 22}) => BoxDecoration(
      color: P.ink,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: P.line),
      boxShadow: const [BoxShadow(color: Color(0x12000000), blurRadius: 16, offset: Offset(0, 6), spreadRadius: -6)],
    );

/// The web app's .glass3d surface (room rows).
BoxDecoration glass3d({double radius = 24}) => BoxDecoration(
      color: P.ink,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: P.line),
      boxShadow: const [BoxShadow(color: Color(0x12000000), blurRadius: 16, offset: Offset(0, 6), spreadRadius: -6)],
    );

/// A gold name is a VIP 6+ perk (the web's GOLD_NAME_VIP / isGoldName in lib/app/levels.ts); everyone else,
/// lower VIPs included, has the normal (white) name.
const goldNameVip = 6;
bool isGoldName(int? vip) => (vip ?? 0) >= goldNameVip;
