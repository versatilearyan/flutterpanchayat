/// Small pieces shared by the Spy in the Village screens (the web's SpyParts.tsx): glossy buttons, faces, the pop
/// card with Jasoos Chacha peeking over it, the password pad, slide-in pages, the rules, word pairs, the toggle and
/// the 4-8 number wheel.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:panchayat/core/theme/theme.dart' show bodyFont;
import 'package:google_fonts/google_fonts.dart';

import 'package:panchayat/features/games/spy/spy_api.dart';
import 'package:panchayat/features/games/spy/spy_art.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

const kInk = Color(0xFF1B2A4A);
const kBlue = Color(0xFF2B7CF0);
const kSoft = Color(0xFF4A5670);
const kMuted = Color(0xFF8A94A8);
const kLine = Color(0xFFEEF1F6);
const kPageBg = Color(0xFFF6F8FC);
const kNight = Color(0xFF0D2A6B);

/// The game's rounded display face (the web's font-display).
TextStyle spyFont(double size, {FontWeight weight = FontWeight.w800, Color color = Colors.white, double? height, List<Shadow>? shadows}) =>
    GoogleFonts.baloo2(fontSize: size, fontWeight: weight, color: color, height: height, shadows: shadows);
TextStyle spyBody(double size, {FontWeight weight = FontWeight.w600, Color color = kInk, double? height}) =>
    bodyFont(size, weight: weight, color: color, height: height);

const _tones = {
  'blue': [Color(0xFF4AA3FF), Color(0xFF2B7CF0), Color(0xFF1A5FD0), Color(0xFF0D3A8C)],
  'sky': [Color(0xFF8FD8FF), Color(0xFF55B8F5), Color(0xFF2F8FE0), Color(0xFF145AA3)],
  'orange': [Color(0xFFFFD34D), Color(0xFFFFAD1F), Color(0xFFFF7A12), Color(0xFF9A4A06)],
  'gold': [Color(0xFFE8B64A), Color(0xFFC99327), Color(0xFFA8741A), Color(0xFF6A4408)],
  'green': [Color(0xFF5BE08A), Color(0xFF2FBF68), Color(0xFF1C9A4F), Color(0xFF0E5A2C)],
  'red': [Color(0xFFFF7A6B), Color(0xFFF2483A), Color(0xFFC9271C), Color(0xFF7A120B)],
};

/// Shrinks a little while pressed.
class Press extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  const Press({super.key, required this.child, this.onTap, this.scale = .95});
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
        onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
        child: AnimatedScale(scale: _down ? widget.scale : 1, duration: const Duration(milliseconds: 110), child: widget.child),
      );
}

/// A glossy, chunky button with a dark rim (the game's main button look).
class Glossy extends StatelessWidget {
  final String tone;
  final double? width, height;
  final VoidCallback? onTap;
  final Widget child;
  final bool clip;
  const Glossy({super.key, this.tone = 'blue', this.width, this.height, this.onTap, required this.child, this.clip = true});
  @override
  Widget build(BuildContext context) {
    final t = _tones[tone]!;
    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [t[0], t[1], t[2]]),
        border: Border.all(color: t[3], width: 3),
        boxShadow: const [BoxShadow(color: Color(0x59000000), offset: Offset(0, 5))],
      ),
      child: Stack(clipBehavior: clip ? Clip.hardEdge : Clip.none, children: [
        Positioned(
          left: 6,
          right: 6,
          top: 2,
          child: FractionallySizedBox(
            alignment: Alignment.topCenter,
            child: Container(height: (height ?? 60) * .38, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .25), borderRadius: BorderRadius.circular(18))),
          ),
        ),
        Positioned.fill(child: Center(child: DefaultTextStyle(style: spyFont(18), child: IconTheme(data: const IconThemeData(color: Colors.white), child: child)))),
      ]),
    );
    return Opacity(opacity: onTap == null ? .55 : 1, child: Press(onTap: onTap, child: box));
  }
}

class SpyFace extends StatelessWidget {
  final String? name, avatarUrl;
  final double size;
  final bool grey;
  const SpyFace({super.key, this.name, this.avatarUrl, this.size = 56, this.grey = false});
  @override
  Widget build(BuildContext context) {
    final n = (name ?? '').trim();
    final initial = Container(
      alignment: Alignment.center,
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5AA0FF), Color(0xFF2A5BD0)])),
      child: Text(n.isEmpty ? '?' : n.characters.first.toUpperCase(), style: spyBody(size * .4, weight: FontWeight.w900, color: Colors.white)),
    );
    final u = avatarUrl;
    Widget img = u == null || u.isEmpty ? initial : netImage(u, fit: BoxFit.cover, cacheWidth: (size * 3).round(), errorBuilder: (_, _, _) => initial);
    if (grey) img = ColorFiltered(colorFilter: const ColorFilter.matrix([.33, .33, .33, 0, 0, .33, .33, .33, 0, 0, .33, .33, .33, 0, 0, 0, 0, 0, 1, 0]), child: img);
    return SizedBox(width: size, height: size, child: ClipOval(child: img));
  }
}

/// The white card that pops up in the middle (inside a room's stack), with Jasoos Chacha peeking over its top edge.
class PopCard extends StatelessWidget {
  final bool open;
  final Widget child;
  final VoidCallback? onClose;
  final bool peek, wide;
  const PopCard({super.key, required this.open, required this.child, this.onClose, this.peek = true, this.wide = false});
  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !open,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: !open
              ? const SizedBox.shrink()
              : GestureDetector(
                  key: const ValueKey('pop'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onClose,
                  child: ColoredBox(
                    color: const Color(0x7304102E),
                    child: Center(child: GestureDetector(onTap: () {}, child: _PopBody(peek: peek, wide: wide, child: child))),
                  ),
                ),
        ),
      );
}

class _PopBody extends StatelessWidget {
  final bool peek, wide;
  final Widget child;
  const _PopBody({required this.peek, required this.wide, required this.child});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.elasticOut,
        builder: (context, v, c) => Transform.translate(offset: Offset(0, 40 * (1 - v)), child: Transform.scale(scale: .6 + .4 * v, child: c)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, peek ? 86 : 20, 20, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 360 : 330),
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Color(0xFFEEF5FF)]),
                  border: Border.all(color: const Color(0xFFCFE3FF), width: 4),
                  boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 50, offset: Offset(0, 18), spreadRadius: -10)],
                ),
                child: Material(type: MaterialType.transparency, child: DefaultTextStyle(style: spyBody(14), child: child)),
              ),
              if (peek) const Positioned(left: 12, top: -86, child: JasoosChacha(pose: 'peek', size: 118)),
            ]),
          ),
        ),
      );
}

/// A pop card as a dialog (for confirmations started by a tap).
Future<T?> showPopCard<T>(BuildContext context, {required Widget Function(BuildContext) builder, bool peek = true, bool dismissible = true}) => showGeneralDialog<T>(
      context: context,
      barrierDismissible: dismissible,
      barrierLabel: 'Close',
      barrierColor: const Color(0x7304102E),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, _) => Center(child: _PopBody(peek: peek, wide: false, child: Builder(builder: builder))),
    );

/// Two buttons: a light outlined one and a filled one.
Widget popButtons({required String no, required VoidCallback onNo, required String yes, required VoidCallback? onYes, Color yesColor = kBlue, Gradient? yesGradient, bool busy = false}) =>
    Row(children: [
      Expanded(
        child: Press(
          onTap: onNo,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFF9CC8FF), width: 2)),
            child: Text(no, style: spyBody(15, weight: FontWeight.w700, color: kBlue)),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Opacity(
          opacity: onYes == null ? .5 : 1,
          child: Press(
            onTap: busy ? null : onYes,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: yesGradient == null ? yesColor : null, gradient: yesGradient),
              child: busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(yes, style: spyBody(15, weight: FontWeight.w700, color: Colors.white)),
            ),
          ),
        ),
      ),
    ]);

/// Four digit boxes and a number pad. Gives the 4 digits, or null when cancelled.
Future<String?> askPin(BuildContext context, {String title = 'Enter password'}) => showGeneralDialog<String>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Password',
      barrierColor: Colors.black.withValues(alpha: .55),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, _) => _PinPad(title: title),
    );

class _PinPad extends StatefulWidget {
  final String title;
  const _PinPad({required this.title});
  @override
  State<_PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<_PinPad> {
  String _pin = '';
  void _press(String d) => setState(() => _pin = d == 'del' ? (_pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1)) : (_pin.length >= 4 ? _pin : _pin + d));
  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: Column(children: [
          Expanded(
            child: Center(
              child: Container(
                width: 320,
                margin: const EdgeInsets.symmetric(horizontal: 24),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('🔒 ${widget.title}', style: spyFont(19, color: kInk)),
                  const SizedBox(height: 16),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (var i = 0; i < 4; i++)
                      Container(
                        width: 48,
                        height: 56,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: _pin.length == i ? const Color(0xFFE6F1FF) : const Color(0xFFF1F3F7),
                          border: _pin.length == i ? Border.all(color: kBlue, width: 2) : null,
                        ),
                        child: Text(i < _pin.length ? _pin[i] : '', style: spyBody(26, weight: FontWeight.w900, color: kInk)),
                      ),
                  ]),
                  const SizedBox(height: 20),
                  popButtons(no: 'Cancel', onNo: () => Navigator.pop(context), yes: 'Confirm', onYes: _pin.length == 4 ? () => Navigator.pop(context, _pin) : null),
                ]),
              ),
            ),
          ),
          Container(
            color: const Color(0xFFD3D8E0),
            padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + MediaQuery.paddingOf(context).bottom),
            child: GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.6,
              children: [
                for (final d in const ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', 'del'])
                  d.isEmpty
                      ? const SizedBox.shrink()
                      : Press(
                          scale: .97,
                          onTap: () => _press(d),
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), boxShadow: const [BoxShadow(color: Color(0xFF8A8F99), offset: Offset(0, 1))]),
                            child: Text(d == 'del' ? '⌫' : d, style: spyBody(24, weight: FontWeight.w600, color: const Color(0xFF111111))),
                          ),
                        ),
              ],
            ),
          ),
        ]),
      );
}

/// A full-screen page that slides in from the right (rules, word pairs, room details ...).
Future<T?> pushSpyPage<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, a, _, child) => SlideTransition(position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
    ));

class SpyPage extends StatelessWidget {
  final String title;
  final Widget child;
  final VoidCallback? onClose;
  const SpyPage({super.key, required this.title, required this.child, this.onClose});
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: kPageBg,
          body: Column(children: [
            Container(
              color: Colors.white,
              padding: EdgeInsets.fromLTRB(12, MediaQuery.paddingOf(context).top + 12, 12, 12),
              child: Row(children: [
                IconButton(onPressed: onClose ?? () => Navigator.maybePop(context), icon: const Icon(Icons.close_rounded, color: kInk, size: 26)),
                Expanded(child: Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyFont(18, color: kInk))),
                const SizedBox(width: 48),
              ]),
            ),
            Expanded(child: DefaultTextStyle(style: spyBody(14), child: child)),
          ]),
        ),
      );
}

class RulesPage extends StatefulWidget {
  const RulesPage({super.key});
  @override
  State<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<RulesPage> {
  bool _wordless = false;

  Widget _card(String title, Widget body) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 4)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: spyBody(14.5, weight: FontWeight.w800)), body]),
      );

  Widget _role(Widget pic, Color bg, String name, String what, String goal) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 80, height: 80, alignment: Alignment.center, clipBehavior: Clip.hardEdge, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)), child: pic),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: spyBody(14.5, weight: FontWeight.w800)),
            Text(what, style: spyBody(14.5, weight: FontWeight.w400, color: kSoft, height: 1.5)),
            const SizedBox(height: 4),
            Text('Goal', style: spyBody(14.5, weight: FontWeight.w800)),
            Text(goal, style: spyBody(14.5, weight: FontWeight.w400, color: kSoft, height: 1.5)),
          ]),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final w = _wordless;
    final soft = spyBody(14.5, weight: FontWeight.w400, color: kSoft, height: 1.5);
    const steps = [
      'Everyone picks a category, then each player secretly sees their word.',
      "One by one, each player describes their word on the mic. Don't say the word itself!",
      'After everyone has spoken, vote for who you think is the spy. The most-voted player is out.',
      'Time is short, so think fast. Throw a free 🍅 at a bad clue and a 🌼 at a good one.',
    ];
    return SpyPage(
      title: 'Game Rules',
      child: Column(children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            for (final (k, label) in const [(false, "Who's the Spy"), (true, 'Wordless Spy')])
              GestureDetector(
                onTap: () => setState(() => _wordless = k),
                child: Container(
                  margin: const EdgeInsets.only(right: 24),
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: w == k ? kBlue : Colors.transparent, width: 3))),
                  child: Text(label, style: spyBody(15, weight: FontWeight.w700, color: w == k ? kBlue : kMuted)),
                ),
              ),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(20), children: [
            _role(const Text('🧑‍🌾', style: TextStyle(fontSize: 42)), const Color(0xFFFFE9CF), 'Villager', 'All villagers get the same secret word.', 'Find the spy from how everyone describes their word.'),
            const SizedBox(height: 20),
            _role(
              const JasoosChacha(pose: 'peek', size: 80),
              const Color(0xFFD9E8FF),
              'Spy',
              w ? 'Gets no word at all, and knows it.' : "Gets a similar but different word, and doesn't know they are the spy!",
              w ? "Guess the villagers' word from their clues and hide your identity." : "Blend in and don't get voted out.",
            ),
            const SizedBox(height: 20),
            _card('How many spies', Text(w ? '4 to 8 players: 1 spy.' : '4 to 6 players: 1 spy. 7 or 8 players: 2 spies.', style: soft)),
            const SizedBox(height: 20),
            _card(
              'How to play',
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var i = 0; i < steps.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 20, child: Text('${i + 1}.', style: soft)), Expanded(child: Text(steps[i], style: soft))]),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 20),
            _card(
              'How to win',
              Text(
                w
                    ? "If the spy survives to the end, or is voted out but guesses the villagers' word, the spy wins. If the spy is caught and guesses wrong, the villagers win."
                    : 'Villagers win when every spy is voted out. Spies win when they are as many as the villagers, or when they survive the last round.',
                style: soft,
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Send a word pair; gold when the team adds it. Also shows what I sent before.
class ContributePage extends StatefulWidget {
  final List<SpyCategory> categories;
  final int reward;
  const ContributePage({super.key, required this.categories, required this.reward});
  @override
  State<ContributePage> createState() => _ContributePageState();
}

class _ContributePageState extends State<ContributePage> {
  late String _cat = widget.categories.isEmpty ? '' : widget.categories.first.key;
  final _a = TextEditingController(), _b = TextEditingController();
  bool _busy = false;
  (bool, String)? _msg;
  List<SpySubmission> _mine = const [];

  @override
  void initState() {
    super.initState();
    _a.addListener(_redraw);
    _b.addListener(_redraw);
    unawaited(_loadMine());
  }

  void _redraw() => setState(() {});

  Future<void> _loadMine() async {
    try {
      final m = await SpyApi.mine();
      if (mounted) setState(() => _mine = m);
    } catch (_) {}
  }

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      await SpyApi.submit(_cat, _a.text.trim(), _b.text.trim());
      _msg = (true, "Sent! You get ${widget.reward} gold if it's added.");
      _a.clear();
      _b.clear();
      await _loadMine();
    } catch (e) {
      _msg = (false, e is Exception ? spyErr(e) : "Couldn't send.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, String hint, TextEditingController c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: spyBody(12, weight: FontWeight.w700, color: kMuted)),
        const SizedBox(height: 4),
        TextField(
          controller: c,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r"[A-Za-z0-9 '&.\-]")), LengthLimitingTextInputFormatter(40)],
          style: spyBody(16),
          decoration: InputDecoration(
            hintText: hint,
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFDFE5EF))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: kBlue, width: 2)),
          ),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final can = !_busy && _a.text.trim().isNotEmpty && _b.text.trim().isNotEmpty && _cat.isNotEmpty;
    final cap = spyBody(12, weight: FontWeight.w700, color: kMuted).copyWith(letterSpacing: 1.2);
    return SpyPage(
      title: 'Contribute word pairs',
      child: ListView(padding: const EdgeInsets.all(20), children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: const LinearGradient(colors: [Color(0xFFFFE9A8), Color(0xFFFFD36B)])),
          child: Row(children: [
            const Icon(Icons.card_giftcard_rounded, size: 32, color: Color(0xFF5A3A00)),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Send two similar English words, like '),
                  const TextSpan(text: 'Tea / Coffee', style: TextStyle(fontWeight: FontWeight.w800)),
                  const TextSpan(text: '. When our team adds your pair to the game you get '),
                  TextSpan(text: '${widget.reward} gold', style: const TextStyle(fontWeight: FontWeight.w800)),
                  const TextSpan(text: '.'),
                ]),
                style: spyBody(13.5, color: const Color(0xFF5A3A00), height: 1.35),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Text('CATEGORY', style: cap),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in widget.categories)
            GestureDetector(
              onTap: () => setState(() => _cat = c.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  color: _cat == c.key ? kBlue : Colors.white,
                  border: _cat == c.key ? null : Border.all(color: const Color(0xFFDFE5EF)),
                ),
                child: Text('${c.icon} ${c.name}', style: spyBody(13, weight: FontWeight.w700, color: _cat == c.key ? Colors.white : kSoft)),
              ),
            ),
        ]),
        const SizedBox(height: 16),
        Row(children: [Expanded(child: _field('Villager word', 'Tea', _a)), const SizedBox(width: 12), Expanded(child: _field('Spy word', 'Coffee', _b))]),
        if (_msg case (final ok, final text)) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: ok ? const Color(0xFFE3F8EA) : const Color(0xFFFFE7E5)),
            child: Text(text, style: spyBody(13, color: ok ? const Color(0xFF16713B) : const Color(0xFFB3261E))),
          ),
        ],
        const SizedBox(height: 16),
        Opacity(
          opacity: can ? 1 : .45,
          child: Press(
            onTap: can ? _send : null,
            child: Container(
              height: 48,
              decoration: BoxDecoration(color: kBlue, borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : const Icon(Icons.check_rounded, color: Colors.white),
                const SizedBox(width: 8),
                Text('Send pair', style: spyBody(16, weight: FontWeight.w800, color: Colors.white)),
              ]),
            ),
          ),
        ),
        if (_mine.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('YOUR PAIRS', style: cap),
          const SizedBox(height: 8),
          for (final s in _mine)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 4)]),
              child: Row(children: [
                Expanded(child: Text('${s.a} / ${s.b}', style: spyBody(14))),
                Text(
                  s.status == 'APPROVED' ? 'Added +${s.reward} gold' : (s.status == 'REJECTED' ? 'Not added' : 'Waiting'),
                  style: spyBody(12, weight: FontWeight.w700, color: s.status == 'APPROVED' ? const Color(0xFF16713B) : (s.status == 'REJECTED' ? const Color(0xFFB3261E) : const Color(0xFFA06A00))),
                ),
              ]),
            ),
        ],
      ]),
    );
  }
}

class SpyToggle extends StatelessWidget {
  final bool on;
  final ValueChanged<bool> onChange;
  const SpyToggle({super.key, required this.on, required this.onChange});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => onChange(!on),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 56,
          height: 32,
          decoration: BoxDecoration(color: on ? const Color(0xFF2B9CF0) : const Color(0xFFDFE3EA), borderRadius: BorderRadius.circular(99)),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 24,
              height: 24,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 3)]),
            ),
          ),
        ),
      );
}

/// A bottom sheet with the 4-8 wheel. Gives the picked number, or null.
Future<int?> pickPlayers(BuildContext context, int value) => showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        var v = value;
        return StatefulBuilder(
          builder: (ctx, set) => SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(children: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: spyBody(16, weight: FontWeight.w400))),
                  Expanded(child: Text('Players', textAlign: TextAlign.center, style: spyBody(17, weight: FontWeight.w800))),
                  TextButton(onPressed: () => Navigator.pop(ctx, v), child: Text('OK', style: spyBody(16, weight: FontWeight.w700, color: kBlue))),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(children: [
                  for (final n in const [4, 5, 6, 7, 8])
                    GestureDetector(
                      onTap: () => set(() => v = n),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: 44,
                        width: double.infinity,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: v == n ? const Color(0xFFF1F4F9) : Colors.transparent, borderRadius: BorderRadius.circular(12)),
                        child: Text('$n', style: spyBody(v == n ? 26 : 18, weight: v == n ? FontWeight.w700 : FontWeight.w400, color: v == n ? kInk : const Color(0xFFA8B1C2))),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        );
      },
    );

/// A white list row: label on the left, value / control on the right.
class SpyRow extends StatelessWidget {
  final String label;
  final Widget? child;
  final VoidCallback? onTap;
  final Widget? icon;
  final int badge;
  final bool chevron;
  final String? value;
  const SpyRow({super.key, required this.label, this.child, this.onTap, this.icon, this.badge = 0, this.chevron = true, this.value});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(children: [
              if (icon != null) ...[icon!, const SizedBox(width: 12)],
              Expanded(child: Text(label, style: spyBody(15.5))),
              if (badge > 0)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0xFFF2483A), borderRadius: BorderRadius.circular(99)),
                  child: Text('$badge', style: spyBody(11, weight: FontWeight.w900, color: Colors.white)),
                ),
              if (value != null)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .5),
                  child: Text(value!, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(14.5, weight: FontWeight.w400, color: const Color(0xFF6A7690))),
                ),
              ?child,
              if (onTap != null && chevron) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.chevron_right_rounded, size: 20, color: Color(0xFFB5BDCB))),
            ]),
          ),
        ),
      );
}

/// White rows with thin lines between them.
Widget spySection(List<Widget> rows, {String? title}) => Container(
      margin: const EdgeInsets.only(top: 12),
      color: Colors.white,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Text(title.toUpperCase(), style: spyBody(11.5, weight: FontWeight.w700, color: kMuted).copyWith(letterSpacing: 1.6)),
          ),
        for (var i = 0; i < rows.length; i++) ...[if (i > 0) const Divider(height: 1, thickness: 1, color: kLine), rows[i]],
      ]),
    );

/// A small loading spinner in the game's blue.
const spySpinner = Center(child: Padding(padding: EdgeInsets.only(top: 40), child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: kBlue))));
