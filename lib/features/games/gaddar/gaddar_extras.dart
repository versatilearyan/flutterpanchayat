/// Lobby extras for Gaon ka Gaddaar (the web's GaddarExtras.tsx): the avatar chooser (topi, kurta, face), the chat
/// box and the sound switch.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/features/games/gaddar/canvas2d.dart';
import 'package:panchayat/features/games/gaddar/gaddar_api.dart';
import 'package:panchayat/features/games/gaddar/gaddar_field.dart' show drawVillager;
import 'package:panchayat/features/games/gaddar/gaddar_sound.dart';
import 'package:panchayat/features/games/gaddar/gaddar_ui.dart';
import 'package:panchayat/features/games/gaddar/looks.dart';

/// A live picture of the villager with the chosen look (bobs gently).
class _Preview extends StatefulWidget {
  final Look look;
  final String color;
  const _Preview({required this.look, required this.color});
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> with SingleTickerProviderStateMixin {
  final _t = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((e) => _t.value = e.inMicroseconds / 1e6)..start();

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Your villager',
        child: RepaintBoundary(child: SizedBox(width: 130, height: 130, child: CustomPaint(painter: _PreviewPainter(widget.look, widget.color, _t)))),
      );
}

class _PreviewPainter extends CustomPainter {
  final Look look;
  final String color;
  final ValueNotifier<double> t;
  _PreviewPainter(this.look, this.color, this.t) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    // The web draws on a 190 px canvas shown at 130 px, scaled 2.6: keep the same picture
    final ctx = Ctx2D(canvas);
    ctx.save();
    ctx.scale(size.width / 190 * 2.6, size.width / 190 * 2.6);
    final s = t.value;
    final bob = math.sin(s * 1000 / 400) * 1.5;
    drawVillager(ctx, 36, 58 + bob, color, 1, false, s, false, '', false, false, null, look.hat, look.suit, look.acc, false);
    ctx.restore();
  }

  @override
  bool shouldRepaint(covariant _PreviewPainter old) => old.look != look || old.color != color;
}

class _PickChip extends StatelessWidget {
  final bool on;
  final VoidCallback onTap;
  final String text;
  const _PickChip({required this.on, required this.onTap, required this.text});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Squish(
          onTap: onTap,
          scale: .95,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: on ? const LinearGradient(colors: [Color(0xFF7C4DFF), Color(0xFFFF3D8B)]) : null,
              color: on ? null : Colors.white.withValues(alpha: .1),
              border: Border.all(color: on ? Colors.white.withValues(alpha: .4) : Colors.white.withValues(alpha: .1)),
              boxShadow: on ? const [BoxShadow(color: Color(0xCCFF3D8B), blurRadius: 14, offset: Offset(0, 4), spreadRadius: -4)] : null,
            ),
            child: Text(text, style: body(12.5, weight: FontWeight.w800, color: on ? Colors.white : P.cream.withValues(alpha: .85))),
          ),
        ),
      );
}

Widget _label(String s) => Text(s.toUpperCase(), style: body(11, weight: FontWeight.w800, color: P.cream.withValues(alpha: .55), letterSpacing: .5));

class LookPicker extends StatelessWidget {
  final Look look;
  final int colorIdx;
  final void Function(Look) onChange;
  const LookPicker({super.key, required this.look, required this.colorIdx, required this.onChange});

  void _set({int? hat, int? suit, int? acc}) {
    sfx(Sfx.click);
    onChange((hat: hat ?? look.hat, suit: suit ?? look.suit, acc: acc ?? look.acc));
  }

  @override
  Widget build(BuildContext context) {
    final color = gaddarColors[colorIdx % gaddarColors.length];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A2147), Color(0xFF1A1326)]),
        border: Border.all(color: Colors.white.withValues(alpha: .15)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('🎭 Apna avatar chuno', style: display(17, weight: FontWeight.w900, color: P.cream)),
        const SizedBox(height: 8),
        Row(children: [
          Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.black.withValues(alpha: .3), border: Border.all(color: Colors.white.withValues(alpha: .1))),
            child: _Preview(look: look, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text('Topi, kurta aur chehre ka saaman chuno. Sab doosre players ko game me yahi dikhega.', style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8), height: 1.35))),
        ]),
        const SizedBox(height: 12),
        _label('Topi / pagdi'),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [for (final (i, h) in HATS.indexed) _PickChip(on: look.hat == i, onTap: () => _set(hat: i), text: h)]),
        ),
        const SizedBox(height: 8),
        _label('Kurta (dress)'),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (i, n) in SUITS.indexed)
            Semantics(
              button: true,
              selected: look.suit == i,
              label: n,
              child: Squish(
                onTap: () => _set(suit: i),
                child: AnimatedScale(
                  scale: look.suit == i ? 1.1 : 1,
                  duration: const Duration(milliseconds: 120),
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cssColor(SUIT_COLORS[i] ?? color),
                      border: Border.all(width: 2, color: look.suit == i ? Colors.white : Colors.white.withValues(alpha: .2)),
                    ),
                    child: i == 0 ? Text('A', style: body(13, weight: FontWeight.w900, color: Colors.white).copyWith(shadows: const [Shadow(color: Color(0x88000000), blurRadius: 3)])) : null,
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        _label('Chehra / gala'),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [for (final (i, a) in ACCS.indexed) _PickChip(on: look.acc == i, onTap: () => _set(acc: i), text: a)]),
        ),
      ]),
    );
  }
}

/// A chat bubble (lobby and baithak): mine on the right in a pink-violet gradient, others with their colour's name.
class ChatBubble extends StatelessWidget {
  final GaddarChat c;
  final bool mine;
  final double size, maxFactor;
  const ChatBubble({super.key, required this.c, required this.mine, this.size = 13, this.maxFactor = .85});
  @override
  Widget build(BuildContext context) => Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: maxFactor,
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Align(
            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: size >= 13 ? 12 : 10, vertical: size >= 13 ? 6 : 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: mine ? kSendGradient : null,
                color: mine ? null : Colors.white.withValues(alpha: .12),
                boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: Text.rich(
                TextSpan(children: [
                  if (!mine) TextSpan(text: '${c.name}  ', style: body(size - 1.5, weight: FontWeight.w800, color: gColor(c.color))),
                  TextSpan(text: c.text),
                ]),
                style: body(size, weight: size >= 13 ? FontWeight.w600 : FontWeight.w400, color: Colors.white, height: 1.3),
              ),
            ),
          ),
        ),
      );
}

/// The lobby chat.
class LobbyChat extends StatefulWidget {
  final List<GaddarChat> chat;
  final String myId;
  final void Function(String) onSay;
  const LobbyChat({super.key, required this.chat, required this.myId, required this.onSay});
  @override
  State<LobbyChat> createState() => _LobbyChatState();
}

class _LobbyChatState extends State<LobbyChat> {
  final _draft = TextEditingController();
  final _log = ScrollController();

  @override
  void initState() {
    super.initState();
    _draft.addListener(() => setState(() {}));
    _toEnd();
  }

  @override
  void didUpdateWidget(LobbyChat old) {
    super.didUpdateWidget(old);
    if (old.chat.length != widget.chat.length) _toEnd();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_log.hasClients) _log.jumpTo(_log.position.maxScrollExtent);
      });

  @override
  void dispose() {
    _draft.dispose();
    _log.dispose();
    super.dispose();
  }

  void _say() {
    final t = _draft.text.trim();
    if (t.isEmpty) return;
    widget.onSay(t);
    sfx(Sfx.click);
    _draft.clear();
  }

  @override
  Widget build(BuildContext context) {
    final can = _draft.text.trim().isNotEmpty;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), color: Colors.black.withValues(alpha: .3), border: Border.all(color: Colors.white.withValues(alpha: .1))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text('💬 Chat', style: display(17, weight: FontWeight.w900, color: P.cream))),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 70, maxHeight: 180),
          child: widget.chat.isEmpty
              ? Padding(padding: const EdgeInsets.only(top: 16), child: Text('Sabko hello bolo 👋', textAlign: TextAlign.center, style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .45))))
              : ListView.separated(
                  controller: _log,
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                  itemCount: widget.chat.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) => ChatBubble(c: widget.chat[i], mine: widget.chat[i].from == widget.myId),
                ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .1)))),
          child: Row(children: [
            Expanded(
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.white.withValues(alpha: .1)),
                child: TextField(
                  controller: _draft,
                  maxLength: 140,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _say(),
                  style: body(14, weight: FontWeight.w600, color: P.cream),
                  cursorColor: kGold,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    counterText: '',
                    border: InputBorder.none,
                    hintText: 'Kuch likho…',
                    hintStyle: body(14, weight: FontWeight.w600, color: P.cream.withValues(alpha: .4)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Opacity(
              opacity: can ? 1 : .4,
              child: Semantics(
                button: true,
                label: 'Send',
                child: GestureDetector(
                  onTap: can ? _say : null,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFD86B), Color(0xFFFF9A3D)])),
                    child: const Icon(LucideIcons.send, size: 20, color: Color(0xFF14100C)),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// A round speaker button: sound on or off.
class SoundToggle extends StatefulWidget {
  final double size;
  final Color? bg;
  const SoundToggle({super.key, this.size = 40, this.bg});
  @override
  State<SoundToggle> createState() => _SoundToggleState();
}

class _SoundToggleState extends State<SoundToggle> {
  @override
  Widget build(BuildContext context) {
    final on = GaddarSound.on;
    return Semantics(
      button: true,
      toggled: on,
      label: on ? 'Sound band karo' : 'Sound chalu karo',
      child: Squish(
        onTap: () async {
          await GaddarSound.set(!on);
          if (mounted) setState(() {});
          if (!on) sfx(Sfx.join);
        },
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: widget.bg ?? Colors.black.withValues(alpha: .4), border: Border.all(color: Colors.white.withValues(alpha: .15))),
          child: Icon(on ? LucideIcons.volume2 : LucideIcons.volumeX, size: widget.size / 2, color: P.cream),
        ),
      ),
    );
  }
}
