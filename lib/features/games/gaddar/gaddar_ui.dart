/// The look of Gaon ka Gaddaar (the web's GaddarUi.tsx, GaddarGuide.tsx and the screen's small parts): glossy neon
/// buttons, a hold button, glass chips, the bouncy loading screen, confetti on the result, the joystick, the guide,
/// and profile pictures that fall back to a coloured initial.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/features/games/gaddar/canvas2d.dart' show cssColor;
import 'package:panchayat/features/games/gaddar/gaddar_api.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

Color gColor(int i) => cssColor(gaddarColors[((i % gaddarColors.length) + gaddarColors.length) % gaddarColors.length]);

const kGold = Color(0xFFE7BC72);
const kGoldGradient = LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFC9954A)]);
const kSendGradient = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7C4DFF), Color(0xFFFF3D8B)]);

/// The screen background: radial(130% 80% at 50% 0%, #4a2a14, #2a1a14 45%, #141018).
const kBg = BoxDecoration(
  gradient: RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [Color(0xFF4A2A14), Color(0xFF2A1A14), Color(0xFF141018)], stops: [0, .45, 1]),
);

/* ---------------- faces ---------------- */

class Face extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final int color;
  final double size;
  const Face({super.key, required this.name, this.avatarUrl, required this.color, this.size = 40});
  Face.of(GaddarPlayer p, {super.key, this.size = 40})
      : name = p.name,
        avatarUrl = p.avatarUrl,
        color = p.color;

  @override
  Widget build(BuildContext context) {
    final c = gColor(color);
    final initial = Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c, c.withValues(alpha: .67)])),
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: display(size * .42, weight: FontWeight.w800, color: Colors.white)),
    );
    final url = avatarUrl;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: .3),
        boxShadow: [BoxShadow(color: c, spreadRadius: 3), BoxShadow(color: c.withValues(alpha: .4), blurRadius: 14)],
      ),
      child: ClipOval(
        child: url == null || url.isEmpty
            ? initial
            : netImage(url, width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 3).round(), errorBuilder: (_, _, _) => initial),
      ),
    );
  }
}

/* ---------------- buttons ---------------- */

enum Tone { danger, gold, mint, violet }

const _tones = {
  Tone.danger: [Color(0xFFFF8A95), Color(0xFFE0243A), Color(0xFF8A0F22)],
  Tone.gold: [Color(0xFFFFF0B0), Color(0xFFF5B83D), Color(0xFFB8741A)],
  Tone.mint: [Color(0xFFB8FFD9), Color(0xFF22C58B), Color(0xFF0B6B4A)],
  Tone.violet: [Color(0xFFE2D0FF), Color(0xFF8B5CF6), Color(0xFF4C2A9A)],
};

BoxDecoration _orb(Tone tone, bool enabled, {double glow = 18, double ring = 3}) {
  final t = _tones[tone]!;
  return BoxDecoration(
    shape: BoxShape.circle,
    gradient: RadialGradient(
      center: const Alignment(-.4, -.56),
      radius: .9,
      colors: enabled ? t : const [Color(0xFF6B6B78), Color(0xFF2A2A33)],
      stops: enabled ? const [0, .45, 1] : const [0, 1],
    ),
    boxShadow: enabled
        ? [
            BoxShadow(color: Colors.white.withValues(alpha: .22), spreadRadius: ring),
            BoxShadow(color: t[1].withValues(alpha: .67), blurRadius: glow),
            const BoxShadow(color: Colors.black, blurRadius: 18, offset: Offset(0, 10), spreadRadius: -8),
          ]
        : [BoxShadow(color: Colors.white.withValues(alpha: .08), spreadRadius: 2)],
  );
}

/// Gently grows and shrinks while [on] (the web's framer "pulse").
class Pulse extends StatefulWidget {
  final bool on;
  final double to;
  final Duration period;
  final Widget child;
  const Pulse({super.key, required this.on, this.to = 1.08, this.period = const Duration(milliseconds: 1100), required this.child});
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.period);

  @override
  void initState() {
    super.initState();
    if (widget.on) _c.repeat();
  }

  @override
  void didUpdateWidget(Pulse old) {
    super.didUpdateWidget(old);
    if (widget.on && !_c.isAnimating) _c.repeat();
    if (!widget.on && _c.isAnimating) {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.scale(scale: 1 + (widget.to - 1) * math.sin(_c.value * math.pi), child: child),
        child: widget.child,
      );
}

/// Shrinks a little while pressed (whileTap).
class Squish extends StatefulWidget {
  final VoidCallback? onTap;
  final double scale;
  final Widget child;
  const Squish({super.key, required this.onTap, this.scale = .9, required this.child});
  @override
  State<Squish> createState() => _SquishState();
}

class _SquishState extends State<Squish> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
        onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(scale: _down ? widget.scale : 1, duration: const Duration(milliseconds: 90), child: widget.child),
      );
}

const _shadow = [Shadow(color: Color(0x88000000), blurRadius: 3, offset: Offset(0, 1))];

class ActionBtn extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool enabled, pulse;
  final Tone tone;
  final VoidCallback onPress;
  const ActionBtn({super.key, required this.label, required this.icon, required this.enabled, required this.tone, required this.onPress, this.pulse = false});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: enabled,
        label: label,
        child: Pulse(
          on: enabled && pulse,
          child: Squish(
            onTap: enabled ? onPress : null,
            scale: .88,
            child: Opacity(
              opacity: enabled ? 1 : .45,
              child: Container(
                width: 60,
                height: 60,
                decoration: _orb(tone, enabled),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(height: 24, child: Icon(icon, size: 22, color: Colors.white, shadows: _shadow)),
                  const SizedBox(height: 2),
                  Text(label, maxLines: 1, style: body(10, weight: FontWeight.w800, color: Colors.white, height: 1, letterSpacing: .3).copyWith(shadows: _shadow)),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// "Daba ke rakho": held down for as long as the finger stays on it.
class HoldBtn extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool enabled;
  final VoidCallback onDown, onUp;
  const HoldBtn({super.key, required this.label, required this.icon, required this.enabled, required this.onDown, required this.onUp});
  @override
  State<HoldBtn> createState() => _HoldBtnState();
}

class _HoldBtnState extends State<HoldBtn> {
  bool _held = false;

  void _up() {
    if (!_held) return;
    _held = false;
    widget.onUp();
  }

  @override
  void didUpdateWidget(HoldBtn old) {
    super.didUpdateWidget(old);
    if (!widget.enabled) _up();
  }

  @override
  void dispose() {
    if (_held) widget.onUp();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: widget.enabled,
        label: '${widget.label}, daba ke rakho',
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: widget.enabled
              ? (_) {
                  _held = true;
                  widget.onDown();
                }
              : null,
          onPointerUp: (_) => _up(),
          onPointerCancel: (_) => _up(),
          child: Pulse(
            on: widget.enabled,
            to: 1.05,
            period: const Duration(milliseconds: 1200),
            child: Opacity(
              opacity: widget.enabled ? 1 : .45,
              child: Container(
                width: 78,
                height: 78,
                decoration: _orb(Tone.mint, widget.enabled, glow: 22),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(height: 28, child: Icon(widget.icon, size: 24, color: Colors.white, shadows: _shadow)),
                  Text(widget.label, style: body(12, weight: FontWeight.w800, color: Colors.white, height: 1).copyWith(shadows: _shadow)),
                  const SizedBox(height: 2),
                  Text('daba ke rakho', style: body(8.5, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .85), height: 1)),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// A small glass chip for the top bar.
class GChip extends StatelessWidget {
  final String text;
  final String tone; // glass | red | green
  const GChip(this.text, {super.key, this.tone = 'glass'});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: tone == 'glass' ? Colors.white.withValues(alpha: .12) : null,
          gradient: tone == 'red'
              ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF5F6D), Color(0xFFB3123A)])
              : tone == 'green'
                  ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF34D399), Color(0xFF0B7A55)])
                  : null,
          border: Border.all(color: Colors.white.withValues(alpha: .25)),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 10, offset: Offset(0, 4))],
        ),
        child: Text(text, style: body(11.5, weight: FontWeight.w800, color: Colors.white)),
      );
}

/// A round glass icon button (back, guide, sound).
class RoundBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final Color? bg, fg;
  final String label;
  const RoundBtn(this.icon, this.onTap, {super.key, this.size = 40, this.bg, this.fg, required this.label});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Squish(
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: bg ?? Colors.black.withValues(alpha: .35)),
            child: Icon(icon, size: size * .5, color: fg ?? P.cream),
          ),
        ),
      );
}

/// The gold pill used for big actions (Join, Start, Samajh gaya).
class GoldPill extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final double height;
  final Widget? lead;
  const GoldPill(this.text, {super.key, required this.onTap, this.height = 48, this.lead});
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? .5 : 1,
        child: Squish(
          onTap: onTap,
          scale: .97,
          child: Container(
            height: height,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: kGoldGradient),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (lead != null) ...[lead!, const SizedBox(width: 8)],
              Text(text, style: display(15, weight: FontWeight.w800, color: const Color(0xFF2A1A0C))),
            ]),
          ),
        ),
      );
}

class Spinner extends StatelessWidget {
  final double size;
  final Color? color;
  const Spinner({super.key, this.size = 18, this.color});
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CircularProgressIndicator(strokeWidth: 2, color: color ?? P.cream));
}

/* ---------------- a segmented choice (lobby rules) ---------------- */

class Segment extends StatelessWidget {
  final String label;
  final List<(int, String)> options;
  final int value;
  final bool disabled;
  final void Function(int) onPick;
  const Segment({super.key, required this.label, required this.options, required this.value, required this.disabled, required this.onPick});

  @override
  Widget build(BuildContext context) => Row(children: [
        SizedBox(width: 112, child: Text(label, style: body(12.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8)))),
        const SizedBox(width: 12),
        Expanded(
          child: Row(children: [
            for (final (i, (v, text)) in options.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Opacity(
                  opacity: disabled ? .6 : 1,
                  child: GestureDetector(
                    onTap: disabled ? null : () => onPick(v),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: value == v ? kGold : Colors.white.withValues(alpha: .1)),
                      child: Text(text, style: body(12.5, weight: FontWeight.w700, color: value == v ? const Color(0xFF14100C) : P.cream.withValues(alpha: .8))),
                    ),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ]);
}

/* ---------------- joystick ---------------- */

/// The movement stick (bottom left). Writes a direction of length 0..1 into [onMove]; Flutter turns the touch into
/// the stick's own (possibly turned) coordinates, so it is right in both orientations.
class Joystick extends StatefulWidget {
  final void Function(double x, double y) onMove;
  const Joystick({super.key, required this.onMove});
  @override
  State<Joystick> createState() => _JoystickState();
}

class _JoystickState extends State<Joystick> {
  static const r = 46.0, box = 116.0;
  Offset _knob = Offset.zero;
  int? _pointer;

  void _set(Offset local) {
    var d = local - const Offset(box / 2, box / 2);
    if (d.distance > r) d = d / d.distance * r;
    setState(() => _knob = d);
    final m = d.distance / r;
    if (m < .15) {
      widget.onMove(0, 0);
    } else {
      widget.onMove(d.dx / r, d.dy / r);
    }
  }

  void _end() {
    _pointer = null;
    setState(() => _knob = Offset.zero);
    widget.onMove(0, 0);
  }

  @override
  void dispose() {
    widget.onMove(0, 0);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Move',
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            _pointer = e.pointer;
            _set(e.localPosition);
          },
          onPointerMove: (e) {
            if (e.pointer == _pointer) _set(e.localPosition);
          },
          onPointerUp: (e) {
            if (e.pointer == _pointer) _end();
          },
          onPointerCancel: (e) {
            if (e.pointer == _pointer) _end();
          },
          child: Container(
            width: box,
            height: box,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .35), border: Border.all(color: Colors.white.withValues(alpha: .25), width: 2)),
            child: Center(
              child: Transform.translate(
                offset: _knob,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .55), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 10, offset: Offset(0, 4))]),
                ),
              ),
            ),
          ),
        ),
      );
}

/* ---------------- confetti ---------------- */

class Confetti extends StatefulWidget {
  final List<String> pieces;
  final int count;
  const Confetti({super.key, this.pieces = const ['🎉', '✨', '🪔', '🎊', '⭐'], this.count = 26});
  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 60))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: LayoutBuilder(builder: (context, box) {
          final items = [
            for (var i = 0; i < widget.count; i++)
              (
                x: ((i * 37 + 13) % 100) / 100,
                delay: ((i * 53) % 30) / 10,
                dur: 3.2 + ((i * 17) % 20) / 10,
                size: 14.0 + ((i * 11) % 14),
                char: widget.pieces[i % widget.pieces.length],
                spin: i.isOdd ? 1.0 : -1.0,
              ),
          ];
          return AnimatedBuilder(
            animation: _c,
            builder: (_, _) {
              final secs = _c.value * 60;
              return Stack(clipBehavior: Clip.hardEdge, children: [
                for (final p in items)
                  if (secs >= p.delay)
                    Builder(builder: (_) {
                      final k = ((secs - p.delay) % p.dur) / p.dur; // 0..1 through one fall (easeIn)
                      final e = k * k;
                      final o = k < .15 ? k / .15 : (k > .85 ? (1 - k) / .15 : 1.0);
                      return Positioned(
                        left: p.x * box.maxWidth,
                        top: -40 + 560 * e,
                        child: Opacity(
                          opacity: o.clamp(0, 1),
                          child: Transform.rotate(angle: p.spin * 2 * math.pi * e, child: Text(p.char, style: TextStyle(fontSize: p.size))),
                        ),
                      );
                    }),
              ]);
            },
          );
        }),
      );
}

/* ---------------- loading ---------------- */

class GaddarLoading extends StatefulWidget {
  final double progress;
  final List<(String, bool)> steps;
  final List<String> hints;
  const GaddarLoading({super.key, required this.progress, required this.steps, required this.hints});
  @override
  State<GaddarLoading> createState() => _GaddarLoadingState();
}

class _GaddarLoadingState extends State<GaddarLoading> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 120))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const emojis = ['🪔', '🌾', '🛖', '🗡️', '🌙', '🔔'];
    return Semantics(
      label: 'Loading the game',
      child: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment(-.6, -1), end: Alignment(.6, 1), colors: [Color(0xFF2A1450), Color(0xFF7A2A5A), Color(0xFFE07A3A)], stops: [0, .45, 1])),
        child: LayoutBuilder(builder: (context, box) {
          return AnimatedBuilder(
            animation: _c,
            builder: (_, _) {
              final s = _c.value * 120;
              final hint = widget.hints[(DateTime.now().millisecondsSinceEpoch ~/ 2600) % widget.hints.length];
              return Stack(alignment: Alignment.center, children: [
                for (final (i, e) in emojis.indexed)
                  Builder(builder: (_) {
                    final dur = 5 + i * .6, delay = i * .5;
                    if (s < delay) return const SizedBox.shrink();
                    final k = ((s - delay) % dur) / dur;
                    final eased = 1 - (1 - k) * (1 - k);
                    final o = k < .5 ? k / .5 * .8 : (1 - k) / .5 * .8;
                    return Positioned(
                      left: box.maxWidth * (.08 + i * .16),
                      bottom: -30 + 420 * eased,
                      child: Opacity(opacity: (o * .6).clamp(0, 1), child: Text(e, style: const TextStyle(fontSize: 26))),
                    );
                  }),
                SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Transform.translate(
                      offset: Offset(0, -6 * math.sin((s % 2) / 2 * math.pi)),
                      child: Image.asset('assets/brand/panchayat-logo-email.png', width: 128, filterQuality: FilterQuality.medium),
                    ),
                    const SizedBox(height: 8),
                    ShaderMask(
                      shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFFF1B0), Color(0xFFFFB3D1), Color(0xFFC8B6FF)]).createShader(r),
                      child: Text('Gaon ka Gaddaar', style: display(26, weight: FontWeight.w800, color: Colors.white)),
                    ),
                    const SizedBox(height: 2),
                    Text('Gaon load ho raha hai…', style: body(12, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .8))),
                    const SizedBox(height: 12),
                    Container(
                      width: 256,
                      height: 12,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .3), border: Border.all(color: Colors.white.withValues(alpha: .25))),
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: const Duration(milliseconds: 300),
                        widthFactor: math.max(.08, widget.progress.clamp(0, 1)),
                        child: Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xFF7DF9C8), Color(0xFFFFF1B0), Color(0xFFFF9AD5)]))),
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final (label, done) in widget.steps)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text('${done ? '✓' : '…'} $label', style: body(11, weight: done ? FontWeight.w700 : FontWeight.w400, color: done ? const Color(0xFFA7FFD9) : Colors.white.withValues(alpha: .75))),
                      ),
                    const SizedBox(height: 12),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 320),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .25)),
                      child: Text(hint, textAlign: TextAlign.center, style: body(11.5, color: Colors.white.withValues(alpha: .8)).copyWith(fontStyle: FontStyle.italic)),
                    ),
                  ]),
                ),
              ]);
            },
          );
        }),
      ),
    );
  }
}

/* ---------------- the result ---------------- */

class GaddarEnded extends StatelessWidget {
  final GaddarState state;
  final String myId;
  final bool busy;
  final VoidCallback onLobby, onExit;
  final String exitLabel;
  const GaddarEnded({super.key, required this.state, required this.myId, required this.busy, required this.onLobby, required this.onExit, required this.exitLabel});

  @override
  Widget build(BuildContext context) {
    GaddarPlayer? mine;
    for (final p in state.players) {
      if (p.id == myId) mine = p;
    }
    final villagersWon = state.winner == 'GAONWALE';
    final won = villagersWon ? mine?.role == 'GAONWALA' : mine?.role == 'GADDAR';
    return Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(-.4, -.4),
          radius: 1.2,
          colors: villagersWon ? const [Color(0xEB107A55), Color(0xF5080E16)] : const [Color(0xEB961432), Color(0xF50E0810)],
        ),
      ),
      child: Stack(children: [
        Positioned.fill(child: Confetti(pieces: won ? const ['🎉', '✨', '🪔', '🎊', '⭐'] : const ['💀', '🗡️', '🔥', '💨'])),
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 24, runSpacing: 16, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: .6, end: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.elasticOut,
                builder: (_, v, child) => Transform.scale(scale: v, child: child),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  _Wobble(child: Text(villagersWon ? '🏆' : '🗡️', style: const TextStyle(fontSize: 56, height: 1))),
                  const SizedBox(height: 8),
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(colors: [Colors.white, Color(0xFFFFE9A8), Colors.white]).createShader(r),
                    child: Text(villagersWon ? 'Gaonwale jeet gaye!' : 'Gaddaar jeet gaye!', style: display(28, weight: FontWeight.w800, color: Colors.white)),
                  ),
                  const SizedBox(height: 4),
                  Text(mine != null ? (won ? 'Tum jeet gaye 🎉' : 'Is baar haar gaye 😅') : 'Game khatam', style: body(14, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .9))),
                  const SizedBox(height: 16),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Squish(
                      onTap: onExit,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.white.withValues(alpha: .15), border: Border.all(color: Colors.white.withValues(alpha: .25))),
                        child: Text(exitLabel, style: body(13, weight: FontWeight.w700, color: Colors.white)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Opacity(
                      opacity: busy ? .6 : 1,
                      child: Squish(
                        onTap: busy ? null : onLobby,
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            gradient: const LinearGradient(colors: [Color(0xFFFFF0B0), Color(0xFFF5B83D)]),
                            boxShadow: const [BoxShadow(color: Color(0xCCF5B83D), blurRadius: 20, offset: Offset(0, 8), spreadRadius: -6)],
                          ),
                          child: Text('Phir se khelo', style: body(13, weight: FontWeight.w800, color: const Color(0xFF3A2400))),
                        ),
                      ),
                    ),
                  ]),
                ]),
              ),
              SizedBox(
                width: 288,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final (i, p) in state.players.indexed)
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: Duration(milliseconds: 350 + 150 + i * 60),
                      curve: Interval((150 + i * 60) / (500 + i * 60), 1, curve: Curves.easeOut),
                      builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(40 * (1 - v), 0), child: child)),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.white.withValues(alpha: .1), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                        child: Row(children: [
                          Face.of(p, size: 34),
                          const SizedBox(width: 12),
                          Expanded(child: Text('${p.name}${p.id == myId ? ' (you)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, weight: FontWeight.w700, color: Colors.white))),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              gradient: LinearGradient(colors: p.role == 'GADDAR' ? const [Color(0xFFFF5F6D), Color(0xFFB3123A)] : const [Color(0xFF34D399), Color(0xFF0B7A55)]),
                            ),
                            child: Text(p.role == 'GADDAR' ? 'Gaddaar' : 'Gaonwala', style: body(10.5, weight: FontWeight.w800, color: Colors.white)),
                          ),
                        ]),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Wobble extends StatefulWidget {
  final Widget child;
  const _Wobble({required this.child});
  @override
  State<_Wobble> createState() => _WobbleState();
}

class _WobbleState extends State<_Wobble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.rotate(angle: -6 * math.pi / 180 * math.cos(_c.value * 2 * math.pi), child: child),
        child: widget.child,
      );
}

/* ---------------- the guide ---------------- */

const guideSeenKey = 'gaddar.guide.seen.v1';

Future<bool> guideSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getString(guideSeenKey) != null;
  } catch (_) {
    return true;
  }
}

Future<void> markGuideSeen() async {
  try {
    await (await SharedPreferences.getInstance()).setString(guideSeenKey, '1');
  } catch (_) {}
}

/// "Kaise khelte hain", opened from the lobby and shown by itself the first time (the web's GaddarGuide.tsx).
class GaddarGuide extends StatefulWidget {
  final VoidCallback onClose;
  const GaddarGuide({super.key, required this.onClose});
  @override
  State<GaddarGuide> createState() => _GaddarGuideState();
}

typedef _Rich = List<(String, bool)>; // text runs, bold or not

_Rich _r(String s) {
  // **bold** marks, like the web's <b>
  final out = <(String, bool)>[];
  final parts = s.split('**');
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].isNotEmpty) out.add((parts[i], i.isOdd));
  }
  return out;
}

class _GaddarGuideState extends State<GaddarGuide> {
  static const _tabs = ['Basics', 'Roles', 'Controls', 'Maps', 'Tips'];
  String _tab = 'Basics';

  Widget _p(String s, {double size = 13}) => Text.rich(
        TextSpan(children: [for (final (t, b) in _r(s)) TextSpan(text: t, style: b ? body(size, weight: FontWeight.w800, color: P.cream, height: 1.55) : null)]),
        style: body(size, color: P.cream.withValues(alpha: .85), height: 1.55),
      );

  Widget _list(List<String> items, {bool numbered = false}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, s) in items.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 20, child: Text(numbered ? '${i + 1}.' : '•', style: body(13, color: P.cream.withValues(alpha: .85), height: 1.55))),
              Expanded(child: _p(s)),
            ]),
          ),
      ]);

  Widget _card(String icon, String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.white.withValues(alpha: .06), border: Border.all(color: Colors.white.withValues(alpha: .1))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(icon, style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: display(15, weight: FontWeight.w800, color: kGold))),
          ]),
          const SizedBox(height: 6),
          for (final (i, c) in children.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 6), child: c),
        ]),
      );

  Widget _key(String icon, String name, String text) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .25), border: Border.all(color: Colors.white.withValues(alpha: .1))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 44, height: 44, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1)), child: Text(icon, style: const TextStyle(fontSize: 22))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: body(13.5, weight: FontWeight.w800, color: P.cream)),
              _p(text, size: 12.5),
            ]),
          ),
        ]),
      );

  List<Widget> _content() => switch (_tab) {
        'Roles' => [
            _card('🧑‍🌾', 'Gaonwala (villager)', [
              _p('Aapke paas **4 kaam** hote hain (list upar left me, map par peele **!** circle). Har kaam poora karo to gaon ki bar badhti hai. Aap **mar jao** to bhoot ban jate ho: tab bhi kaam kar sakte ho aur gaon ki madad kar sakte ho, par vote ya baat nahi.'),
              _p('Gaonwale ko **Report**, **Baithak** aur **Kaam** milte hain. Andhera hone par nazar bahut kam ho jati hai, to bijli ka box theek karo.'),
            ]),
            _card('🗡️', 'Gaddaar (traitor)', [
              _p('Aapke paas koi asli kaam nahi hota (sirf dikhawe ki list). Aapke hathiyar:'),
              _list([
                '**Hatao**: paas wale gaonwale ko hatao. Cooldown hota hai (host chunta hai: 15, 25 ya 40 sec).',
                '**Andhera**: bijli gul. Gaonwalon ko kuch nahi dikhta jab tak koi bijli ke box par jaake switch-panel ke saare switch ON na kar de.',
                '**Kuan sukha**: 40 sec ka countdown. Do gaonwale **ek saath** do alag pumps par Kaam daba ke rakhein warna aap jeet jaoge. Is dauran Baithak ghanti band hoti hai.',
                '**Surang (vent)**: zameen ki jaali ke paas **Surang** dabao, chhup jao aur doosri jaali se nikal jao. Jo paas hoga wo aapko ghusta ya nikalta dekh sakta hai!',
              ]),
              _p('Aapko doosra gaddaar (agar hai) lal naam se dikhta hai. Gaddaar ki nazar gaonwale se zyada door tak hoti hai, andhere me bhi.'),
            ]),
            _card('👻', 'Bhoot (jo mar gaya ya nikala gaya)', [_p('Deewaron se guzar sakte ho, kaam kar sakte ho, par vote aur chat nahi. Zinda logon ko bhoot dikhte nahi.')]),
          ],
        'Controls' => [
            _card('🕹️', 'Chalna', [_p('Neeche left me **joystick** hai: ungli se ghumao. Computer par **W A S D** ya arrow keys. Deewaron aur imaraton se tak karate ho to ruk jate ho.')]),
            _key('🛠️', 'Kaam (daba ke rakho)', 'Peele **!** circle ke paas jao, button **daba ke rakho** jab tak bar bhar na jaye (3 sec). Computer par Space.'),
            _key('🪔', 'Kaam (chhota game)', 'Kuch kaam me button dabate hi chhota game khulta hai: diye **1 se 5** tak jalao, **taar** ek rang ke jodo, **card swipe** karo (na tez, na dheere), **engine slider** align karke Lock karo, ya **shield** ki laal tiles dabao.'),
            _key('📢', 'Report', 'Laash ke paas jao aur dabao. Seedha Baithak lagti hai.'),
            _key('🔔', 'Baithak', 'Map ki ghanti ke paas jao. Har player ek hi baar, shuru ke 15 sec baad. Kuan sukha me band.'),
            _key('🗡️', 'Hatao (sirf gaddaar)', 'Kisi ke paas jao. Cooldown me number dikhta hai.'),
            _key('💡', 'Andhera / 💧 Kuan sukha (sirf gaddaar)', 'Sabotage. Ek samay me ek hi chalta hai, aur dobara ke liye 30 sec rukna padta hai.'),
            _key('🕳️', 'Surang (sirf gaddaar)', 'Jaali ke paas dabao. Andar: **Agla / Pichla** doosri jaali par jao, **Bahar** nikalo.'),
          ],
        'Maps' => [
            _card('🌾', 'Gaon', [_p('Chaupal, haveli, mandir, mandi aur khet. Khula gaon, saaf nazar. Seedha shuru karne ke liye achha map. 8 kaam, 5 surang.')]),
            _card('🎡', 'Mela', [_p('Jhoola, halwai, chai ki dukan aur maut ka kuan. Bheed jaise stalls, kai raaste. 8 kaam, 4 surang.')]),
            _card('🏰', 'Haveli', [_p('9 kamre aur beech me aangan. Darwaze se darwaze, andhere kone: gaddaar ke liye jannat, gaonwale ke liye dhyan rakhne wala map. 9 kaam, 6 surang.')]),
            _card('🎲', 'Random', [_p('Host “Random” chune to game shuru hone par koi bhi ek map aata hai.')]),
          ],
        'Tips' => [
            _card('🧑‍🌾', 'Gaonwale ke liye', [
              _list([
                'Akele mat ghoomo. Do-teen log saath rahenge to gaddaar hamla nahi kar paayega.',
                'Laash dikhte hi Report karo, aur Baithak me batao **kahan** thi aur **kaun** paas tha.',
                'Kaam karte waqt koi gaddaar ko surang me ghusta dekho to turant Baithak me bolo: surang sirf gaddaar use karte hain.',
                'Andhera ho to bijli ke box (laal circle) par jao. Kuan sukha me **do log do pumps** par chahiye.',
              ]),
            ]),
            _card('🗡️', 'Gaddaar ke liye', [
              _list([
                'Dikhawe ke kaam ki jagah par jao, jaise kaam kar rahe ho.',
                'Hatao tabhi karo jab koi aur paas na ho. Phir door chale jao ya surang me chhup jao.',
                'Kuan sukha se Baithak ghanti band ho jati hai: us dauran hamla karo.',
                'Baithak me shant raho, koi sahi jawab do (“main mela wali taraf tha”).',
              ]),
            ]),
            _card('❓', 'Aksar poochhe jane wale sawal', [
              _p('**Game beech me chhod diya to?** Aap gaon se chupchap nikal jate ho (laash nahi). 20 sec tak phone shant raha to bhi yahi hota hai.'),
              _p('**Kya mic chalu kar sakte hain?** Nahi. Is game me mic band hai; sirf Baithak ka text chat hai.'),
              _p('**Kitne log?** 4 se 10. 7 ya zyada ho to 2 gaddaar (host badal sakta hai).'),
              _p('**Phone lag kare to?** Wi-Fi ya achhe network par khelo. Aapka apna character turant chalta hai, server baad me sahi kar deta hai.'),
            ]),
          ],
        _ => [
            _card('🛖', 'Game kya hai?', [
              _p('Ek gaon me kuch log **Gaonwale** hain aur 1 ya 2 chhupe hue **Gaddaar**. Gaonwale apne kaam poore karte hain, gaddaar chupke se unhe hatate hain. Jab koi laash mile ya shak ho, **Sarpanch ki baithak** lagti hai: sab text me baat karte hain aur vote karke ek ko gaon se nikalte hain.'),
            ]),
            _card('🏆', 'Jeet kaise hoti hai?', [
              _p('**Gaonwale jeette** jab: gaon ka poora kaam ho jaye (upar wali bar full), ya sab gaddaar gaon se nikal jayein.'),
              _p('**Gaddaar jeette** jab: gaddaar ginti me baaki logon ke barabar ho jayein, ya **Kuan sukha** (sabotage) ka waqt khatam ho jaye.'),
            ]),
            _card('🎬', 'Ek round kaise chalta hai?', [
              _list([
                'Room me **Gaddaar** game kholo, **Join** karo. Host **Start** karta hai (kam se kam 4 players).',
                'Aapko apna role dikhega: Gaonwala ya Gaddaar. Kisi ko mat batao!',
                'Sab chaupal (ya map ki ghanti) se shuru karte hain aur gaon me ghoomte hain.',
                'Laash dikhe to **Report**. Ya ghanti par jakar **Baithak** bulao.',
                'Baithak me text me baat karo, phir vote do. Sabse zyada vote wala gaon se bahar.',
                'Jab tak jeet na ho, round dobara chalta hai.',
              ], numbered: true),
            ]),
            _card('📵', 'Mic band, sirf text', [
              _p('Is game me **mic band** rehta hai. Baat sirf Baithak ke text chat me hoti hai (zinda log hi likh sakte hain). Game aada (**landscape**) chalta hai: phone ko ghuma lo. Seedhe phone par game khud ghum jata hai.'),
            ]),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) widget.onClose();
      },
      child: Material(
        color: Colors.transparent,
        child: Container(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A2412), Color(0xFF120D0A)])),
          child: Column(children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16 + pad.left, pad.top + 12, 16 + pad.right, 4),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('📖 Kaise khelte hain', style: display(20, weight: FontWeight.w800, color: kGold)),
                    Text('Gaon ka Gaddaar: 4 se 10 dost, ek gaddaar, ek gaon.', style: body(12, color: P.cream.withValues(alpha: .65))),
                  ]),
                ),
                RoundBtn(LucideIcons.x, widget.onClose, label: 'Close the guide', bg: Colors.black.withValues(alpha: .4)),
              ]),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.fromLTRB(16 + pad.left, 8, 16, 8),
                children: [
                  for (final t in _tabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: GestureDetector(
                        onTap: () => setState(() => _tab = t),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: _tab == t ? kGold : Colors.white.withValues(alpha: .1)),
                          child: Text(t, style: body(13, weight: FontWeight.w700, color: _tab == t ? const Color(0xFF14100C) : P.cream.withValues(alpha: .8))),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(padding: EdgeInsets.fromLTRB(16 + pad.left, 0, 16 + pad.right, 24), children: _content()),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16 + pad.left, 8, 16 + pad.right, 20 + pad.bottom),
              child: GoldPill('Samajh gaya, khelte hain', onTap: widget.onClose),
            ),
          ]),
        ),
      ),
    );
  }
}
