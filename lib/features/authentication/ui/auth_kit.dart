/// The sign-in screens' building blocks, matched to the web app's components/auth (parts.tsx, OtpInput.tsx,
/// GoogleButton.tsx) and the dusk village scene + logo header from AuthFlow.tsx.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/festival/festival.dart' show FestivalLogo;

/// The web's error red (#ff8a8f) and success green (#5ee0a0) under inputs.
const authErrorRed = Color(0xFFFF8A8F);
const authOkGreen = Color(0xFF5EE0A0);

/// The village sunset ("dusk" sky, banyan tree): the web's `<SunsetScene theme="dusk" motif="banyan" />`.
class DuskScene extends StatelessWidget {
  const DuskScene({super.key});

  @override
  Widget build(BuildContext context) => SvgPicture.asset('assets/art/cover-dusk-banyan.svg', fit: BoxFit.cover, alignment: Alignment.center);
}

/// The official Panchayat logo (public/brand/panchayat-logo.png on the web), [height] tall.
class BrandLogo extends StatelessWidget {
  final double height;
  const BrandLogo({super.key, required this.height});

  @override
  Widget build(BuildContext context) => FestivalLogo(
        height: height,
        child: Image.asset(
          'assets/brand/panchayat-logo.png',
          height: height,
          // The file is 2096 px wide: decode only what the screen shows
          cacheHeight: (height * MediaQuery.devicePixelRatioOf(context)).round(),
          filterQuality: FilterQuality.medium,
          semanticLabel: 'Panchayat',
        ),
      );
}

enum AuthTone { coral, gold, soft }

/// The web's AuthButton: 48 px pill, bold 15 px label, spinner while loading (same size, nothing shifts).
class AuthButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final AuthTone tone;
  final bool loading;
  final bool disabled;
  const AuthButton({super.key, required this.child, this.onPressed, this.tone = AuthTone.coral, this.loading = false, this.disabled = false});

  /// A plain text label.
  AuthButton.text(String label, {Key? key, VoidCallback? onPressed, AuthTone tone = AuthTone.coral, bool loading = false, bool disabled = false})
      : this(key: key, child: Text(label), onPressed: onPressed, tone: tone, loading: loading, disabled: disabled);

  @override
  State<AuthButton> createState() => _AuthButtonState();
}

class _AuthButtonState extends State<AuthButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.disabled && !widget.loading;
    final fg = switch (widget.tone) { AuthTone.coral || AuthTone.gold => P.onGold, AuthTone.soft => P.cream };
    // Black and white: the main action is a solid black pill, the secondary one a light grey pill
    final decoration = switch (widget.tone) {
      AuthTone.coral || AuthTone.gold => BoxDecoration(
          color: P.gold,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [BoxShadow(color: Color(0x29000000), offset: Offset(0, 6), blurRadius: 16, spreadRadius: -6)],
        ),
      AuthTone.soft => BoxDecoration(
          color: P.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: P.line),
        ),
    };
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: () => setState(() => _down = false),
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                widget.onPressed!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? .98 : 1,
          duration: const Duration(milliseconds: 90),
          child: AnimatedOpacity(
            opacity: widget.disabled || widget.loading ? .6 : 1,
            duration: const Duration(milliseconds: 150),
            child: Container(
              height: 48,
              width: double.infinity,
              decoration: decoration,
              alignment: Alignment.center,
              child: Stack(alignment: Alignment.center, children: [
                Visibility(
                  visible: !widget.loading,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: DefaultTextStyle(
                    style: body(15, weight: FontWeight.w700, color: fg),
                    child: IconTheme(data: IconThemeData(color: fg, size: 18), child: widget.child),
                  ),
                ),
                if (widget.loading) SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Icon + label in a button, 10 px apart (the web's `gap-2.5`).
class IconLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  final double size;
  const IconLabel(this.icon, this.label, {super.key, this.size = 18});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: size), const SizedBox(width: 10), Text(label)]);
}

/// The web's Field: an uppercase label, a 48 px rounded input row, and a message line that always keeps its space.
class AuthField extends StatefulWidget {
  final String label;
  final String? hint;
  final IconData? icon;
  final String error;
  final Widget child;

  /// Space above the label (the web's `mt-5`).
  final double top;
  final VoidCallback? onTap;
  const AuthField({super.key, required this.label, required this.child, this.hint, this.icon, this.error = '', this.top = 20, this.onTap});

  @override
  State<AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<AuthField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final hasError = widget.error.isNotEmpty;
    final ring = hasError
        ? Border.all(color: authErrorRed)
        : _focused
            ? Border.all(color: P.gold.withValues(alpha: .7), width: 2)
            : Border.all(color: P.line);
    return Padding(
      padding: EdgeInsets.only(top: widget.top),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Text(widget.label.toUpperCase(), style: body(12, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.68))),
          if (widget.hint != null) Text(widget.hint!, style: body(11, weight: FontWeight.w600, color: P.muted.withValues(alpha: .8))),
        ]),
        const SizedBox(height: 8),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (f) => setState(() => _focused = f),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: ring),
              child: Row(children: [
                if (widget.icon != null) ...[Icon(widget.icon, size: 18, color: P.cream.withValues(alpha: .5)), const SizedBox(width: 10)],
                Expanded(child: widget.child),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 18),
          child: Text(widget.error, style: body(12, weight: FontWeight.w600, color: authErrorRed)),
        ),
      ]),
    );
  }
}

/// A borderless text input that sits inside an [AuthField].
InputDecoration bareInput(String hint) => InputDecoration(
      isCollapsed: true,
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      contentPadding: EdgeInsets.zero,
      hintText: hint,
      hintStyle: body(15, color: P.cream.withValues(alpha: .35)),
    );

const _googleG = '<svg viewBox="0 0 48 48" xmlns="http://www.w3.org/2000/svg">'
    '<path fill="#FFC107" d="M43.6 20.5H42V20H24v8h11.3C33.7 32.7 29.2 36 24 36c-6.6 0-12-5.4-12-12s5.4-12 12-12c3.1 0 5.8 1.2 7.9 3l5.7-5.7C34 6.1 29.3 4 24 4 12.9 4 4 12.9 4 24s8.9 20 20 20 20-8.9 20-20c0-1.3-.1-2.4-.4-3.5z"/>'
    '<path fill="#FF3D00" d="M6.3 14.7l6.6 4.8C14.7 15.1 19 12 24 12c3.1 0 5.8 1.2 7.9 3l5.7-5.7C34 6.1 29.3 4 24 4 16.3 4 9.7 8.3 6.3 14.7z"/>'
    '<path fill="#4CAF50" d="M24 44c5.2 0 9.9-2 13.4-5.2l-6.2-5.2C29.2 35.1 26.7 36 24 36c-5.2 0-9.6-3.3-11.3-7.9l-6.5 5C9.5 39.6 16.2 44 24 44z"/>'
    '<path fill="#1976D2" d="M43.6 20.5H42V20H24v8h11.3c-.8 2.2-2.2 4.2-4.1 5.6l6.2 5.2C37 39.2 44 34 44 24c0-1.3-.1-2.4-.4-3.5z"/>'
    '</svg>';

/// The white "Continue with Google" pill (the web's GoogleButton inside the Android app).
class GoogleButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool busy;
  final bool disabled;
  const GoogleButton({super.key, this.onPressed, this.busy = false, this.disabled = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy && !disabled;
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Continue with Google',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onPressed : null,
        child: AnimatedOpacity(
          opacity: enabled || busy ? 1 : .6,
          duration: const Duration(milliseconds: 150),
          child: Container(
            height: 48,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999), border: Border.all(color: P.lineStrong)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(
                width: 20,
                height: 20,
                child: busy ? const CircularProgressIndicator(strokeWidth: 2.4, color: Color(0xFF1F1F1F)) : SvgPicture.string(_googleG),
              ),
              const SizedBox(width: 10),
              Text('Continue with Google', style: body(15, weight: FontWeight.w600, color: const Color(0xFF1F1F1F))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The "—— OR ——" separator.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final line = Expanded(child: Container(height: 1, color: P.line));
    return Semantics(
      label: 'or',
      child: Row(children: [
        line,
        const SizedBox(width: 12),
        Text('OR', style: body(11, weight: FontWeight.w700, color: P.muted.withValues(alpha: .8), letterSpacing: 1.98)),
        const SizedBox(width: 12),
        line,
      ]),
    );
  }
}

/// Six boxes for the code (the web's OtpInput). One hidden field takes the typing, so the keyboard's
/// suggestion, paste and Backspace all work; the box being typed in shows the gold ring.
class OtpBoxes extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final int length;
  final bool invalid;
  final bool disabled;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onComplete;
  const OtpBoxes({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onComplete,
    this.length = 6,
    this.invalid = false,
    this.disabled = false,
  });

  @override
  State<OtpBoxes> createState() => _OtpBoxesState();
}

class _OtpBoxesState extends State<OtpBoxes> {
  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_redraw);
    widget.controller.addListener(_redraw);
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_redraw);
    widget.controller.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.controller.text;
    final focused = widget.focusNode.hasFocus && !widget.disabled;
    final active = math.min(value.length, widget.length - 1);
    return Semantics(
      label: '${widget.length}-digit code',
      child: LayoutBuilder(builder: (context, c) {
        final w = math.min(52.0, (c.maxWidth - 8 * (widget.length - 1)) / widget.length);
        return SizedBox(
          height: 56,
          child: Stack(children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (var i = 0; i < widget.length; i++) _box(i < value.length ? value[i] : '', w, focused && i == active),
            ]),
            // The real input lies over the boxes, invisible: taps focus it and long-press offers Paste
            Positioned.fill(
              child: Opacity(
                opacity: 0,
                child: TextField(
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  enabled: !widget.disabled,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  showCursor: false,
                  enableSuggestions: false,
                  autocorrect: false,
                  maxLength: widget.length,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(widget.length)],
                  decoration: const InputDecoration(counterText: '', border: InputBorder.none, filled: false, contentPadding: EdgeInsets.zero),
                  style: const TextStyle(color: Colors.transparent, height: 3),
                  onChanged: (v) {
                    widget.onChanged(v);
                    if (v.length == widget.length) widget.onComplete(v);
                  },
                  onSubmitted: (v) => widget.onComplete(v),
                ),
              ),
            ),
          ]),
        );
      }),
    );
  }

  Widget _box(String digit, double width, bool focus) {
    final Color color;
    final double stroke;
    if (widget.invalid) {
      color = authErrorRed;
      stroke = focus ? 2 : 1;
    } else if (focus) {
      color = P.gold;
      stroke = 2;
    } else if (digit.isNotEmpty) {
      color = P.gold.withValues(alpha: .5);
      stroke = 1;
    } else {
      color = P.line;
      stroke = 1;
    }
    return AnimatedOpacity(
      opacity: widget.disabled ? .6 : 1,
      duration: const Duration(milliseconds: 150),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: width,
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: color, width: stroke)),
        child: Text(digit, style: display(24, weight: FontWeight.w800)),
      ),
    );
  }
}

/// The round back button on the scene (black glass, cream arrow).
class SceneBackButton extends StatelessWidget {
  final VoidCallback onPressed;
  const SceneBackButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Back',
        child: GestureDetector(
          onTap: onPressed,
          child: ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                width: 40,
                height: 40,
                color: Colors.black.withValues(alpha: .35),
                alignment: Alignment.center,
                child: Icon(LucideIcons.arrowLeft, size: 20, color: P.cream),
              ),
            ),
          ),
        ),
      );
}
