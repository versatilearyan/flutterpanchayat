/// Panchayat look: the same colours, fonts and gold foil as the web app's app/globals.css.
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class P {
  static const ink = Color(0xFF050507); // primary background
  static const ink2 = Color(0xFF0C0B10);
  static const surface = Color(0xFF15131A); // cards
  static const surface2 = Color(0xFF201D27);
  static const wine = Color(0xFF3A1622); // VIP burgundy
  static const wine2 = Color(0xFF241018);
  static const line = Color(0x17FFF1D5);
  static const lineStrong = Color(0x29FFF1D5);
  static const coral = Color(0xFFF4515B);
  static const pink = Color(0xFFFF687C);
  static const gold = Color(0xFFE7BC72);
  static const cream = Color(0xFFFFF1D5);
  static const muted = Color(0xFFAAA6B0);
  static const speak = Color(0xFF6FE0A6);

  // The royal maroon card and the gold button used across the home screen
  static const maroonTop = Color(0xFF5A1A28);
  static const maroonBottom = Color(0xFF1A0B11);
  static const goldLight = Color(0xFFF6D899);
  static const goldDeep = Color(0xFFC9954A);
  static const goldShadow = Color(0xFF8A5A1F);
  static const onGold = Color(0xFF2A1A0C);
  static const live = Color(0xFF3DDC84);

  static const maroonGradient = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [maroonTop, maroonBottom]);
  static const goldGradient = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [goldLight, goldDeep]);
  static const foil = LinearGradient(
    colors: [Color(0xFFB9853A), Color(0xFFF6D899), Color(0xFFFFF4DC), Color(0xFFE7BC72), Color(0xFFA8742F)],
    stops: [0, .3, .45, .6, 1],
  );
}

/// Display font (Bricolage Grotesque) for titles.
TextStyle display(double size, {FontWeight weight = FontWeight.w800, Color color = P.cream, double? height, double letterSpacing = 0}) =>
    GoogleFonts.bricolageGrotesque(fontSize: size, fontWeight: weight, color: color, height: height, letterSpacing: letterSpacing);

/// Body font (Plus Jakarta Sans).
TextStyle body(double size, {FontWeight weight = FontWeight.w400, Color color = P.cream, double? height, double letterSpacing = 0}) =>
    GoogleFonts.plusJakartaSans(fontSize: size, fontWeight: weight, color: color, height: height, letterSpacing: letterSpacing);

ThemeData panchayatTheme() {
  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: P.ink,
    colorScheme: const ColorScheme.dark(primary: P.gold, secondary: P.pink, surface: P.surface, onPrimary: P.onGold, onSurface: P.cream, error: P.coral),
    textTheme: GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(bodyColor: P.cream, displayColor: P.cream),
    snackBarTheme: SnackBarThemeData(backgroundColor: P.surface2, contentTextStyle: body(13), behavior: SnackBarBehavior.floating),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: P.surface,
      hintStyle: body(14, color: P.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: P.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: P.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: P.gold, width: 1.5)),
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
            boxShadow: const [BoxShadow(color: P.goldShadow, offset: Offset(0, 4)), BoxShadow(color: Color(0x99E7BC72), blurRadius: 18, offset: Offset(0, 10), spreadRadius: -6)],
          ),
          child: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: P.onGold))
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
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF7AB8), Color(0xFFFFB347)]),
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
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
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
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D899), Color(0xFFC2417A)]),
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

/// The web app's .pn-glass surface (header buttons, coin pill).
BoxDecoration pnGlass({double radius = 999}) => BoxDecoration(
      gradient: LinearGradient(begin: const Alignment(-.6, -1), end: const Alignment(.6, 1), colors: [Colors.white.withValues(alpha: .12), Colors.white.withValues(alpha: .04)]),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withValues(alpha: .12)),
      boxShadow: const [BoxShadow(color: Color(0xD9000000), blurRadius: 30, offset: Offset(0, 14), spreadRadius: -16)],
    );

/// The web app's .pn-card surface (shortcut tiles, "Sab games").
BoxDecoration pnCard({double radius = 22}) => BoxDecoration(
      gradient: LinearGradient(begin: const Alignment(-.6, -1), end: const Alignment(.6, 1), colors: [Colors.white.withValues(alpha: .09), Colors.white.withValues(alpha: .03)]),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withValues(alpha: .12)),
      boxShadow: const [BoxShadow(color: Color(0xD9000000), blurRadius: 30, offset: Offset(0, 14), spreadRadius: -16)],
    );

/// The web app's .glass3d surface (room rows).
BoxDecoration glass3d({double radius = 24}) => BoxDecoration(
      gradient: LinearGradient(begin: const Alignment(-.6, -1), end: const Alignment(.6, 1), colors: [Colors.white.withValues(alpha: .11), Colors.white.withValues(alpha: .035)]),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withValues(alpha: .14)),
      boxShadow: const [BoxShadow(color: Color(0xD9000000), blurRadius: 30, offset: Offset(0, 14), spreadRadius: -14)],
    );
