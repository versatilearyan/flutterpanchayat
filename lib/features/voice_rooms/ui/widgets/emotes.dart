/// Room emotes (components/rooms/Emotes.tsx): animated emoji float up over a seat, panda stickers play a little
/// scene, and the game emotes (dice, rock paper scissors, coin, lucky number) spin and land on the server's roll,
/// so everyone sees the same result.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/panda_fx.dart';

const quickReactions = ['👏', '😂', '🔥', '❤️', '🎉', '🙏'];
const animatedEmotes = ['😂', '😍', '😭', '😡', '🥳', '👏', '🔥', '💯', '😎', '🤔', '😴', '🙏', '💋', '👀', '🫶', '🤯'];
const gameEmotes = [('lucky', 'Lucky number', '🍀'), ('dice', 'Dice', '🎲'), ('rps', 'Rock paper scissors', '✊'), ('coin', 'Coin flip', '🪙')];
const stickerEmotes = [
  ('bear-1', 'Boss'), ('bear-2', 'Love'), ('bear-3', 'Cool'), ('bear-4', 'Peek'), ('bear-5', 'Gaming'), ('bear-6', 'Cuddle'),
  ('bear-7', 'Angry'), ('bear-8', 'Hug'), ('bear-9', 'Aww'), ('bear-10', 'Kiss'), ('bear-11', 'Crying'), ('bear-12', 'Huh?'),
  ('bear-13', 'Swag'), ('bear-14', 'Hide'), ('bear-15', 'Chill'), ('bear-16', 'Sleep'), ('bear-17', 'Mysterious'), ('bear-18', 'Blessed'),
  ('bear-19', 'Devil'), ('bear-20', 'Romantic'), ('bear-21', 'Heart Eyes'), ('bear-22', 'LOL'), ('bear-23', 'Shout'), ('bear-24', 'Mad'),
  ('bear-25', 'Sad'), ('bear-26', 'Thinking'), ('bear-27', 'Facepalm'), ('bear-28', 'No'), ('bear-29', 'OK'), ('bear-30', 'Peek2'),
  ('bear-31', 'Broken'), ('bear-32', 'Legend'), ('bear-33', 'Strong'), ('bear-34', 'Good Job'), ('bear-35', 'Gift'), ('bear-36', 'Eat'),
  ('bear-37', 'Drink'), ('bear-38', 'Popcorn'), ('bear-39', 'Cheer'), ('bear-40', 'Please'), ('bear-41', 'Bye'), ('bear-42', 'Good Night'),
];

bool isSticker(String e) => stickerEmotes.any((x) => x.$1 == e);
bool isGameEmote(String e) => gameEmotes.any((x) => x.$1 == e);

const _dice = ['⚀', '⚁', '⚂', '⚃', '⚄', '⚅'];
const _rps = {'rock': '✊', 'paper': '✋', 'scissors': '✌️'};

/// The emote over a seat of [size]. [result] is the server's roll for game emotes.
class EmoteBurst extends StatefulWidget {
  final String emote;
  final String? result;
  final double size;
  const EmoteBurst({super.key, required this.emote, this.result, this.size = 56});
  @override
  State<EmoteBurst> createState() => _EmoteBurstState();
}

class _EmoteBurstState extends State<EmoteBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: isSticker(widget.emote) ? pandaMs : (isGameEmote(widget.emote) ? 3200 : 2000)),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final ms = _c.value * _c.duration!.inMilliseconds;
            final total = _c.duration!.inMilliseconds;
            final fadeOut = ms > total - 300 ? ((total - ms) / 300).clamp(0.0, 1.0) : 1.0;
            if (isSticker(widget.emote)) return _sticker(ms);
            if (isGameEmote(widget.emote)) return _game(ms, fadeOut);
            return _plain(ms, fadeOut);
          },
        ),
      );

  /// Plain emoji: pop up big, wobble and float.
  Widget _plain(double ms, double fade) {
    final t = (ms / 900).clamp(0.0, 1.0);
    final y = t < .4 ? 10 - 50 * (t / .4) : -40 + 6 * ((t - .4) / .6);
    final scale = t < .4 ? .4 + .95 * (t / .4) : 1.35 - .25 * ((t - .4) / .6);
    final rot = sin(t * pi * 2) * 12 * (1 - t) * pi / 180;
    return Opacity(
      opacity: (min(1.0, t * 4) * fade).clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, y),
        child: Transform.rotate(
          angle: rot,
          child: Transform.scale(
            scale: scale,
            child: Text(widget.emote, style: const TextStyle(fontSize: 30, shadows: [Shadow(color: Color(0x73000000), blurRadius: 10, offset: Offset(0, 4))])),
          ),
        ),
      ),
    );
  }

  /// Dice, rock paper scissors, coin, lucky number: a white card that spins through the faces, then lands.
  Widget _game(double ms, double fade) {
    final e = widget.emote;
    final r = widget.result;
    final finalFace = switch (e) {
      'dice' => _dice[((int.tryParse(r ?? '') ?? 1) - 1).clamp(0, 5)],
      'rps' => _rps[r] ?? '✊',
      'coin' => r == 'heads' ? '🌕' : '🌑',
      _ => r ?? '?',
    };
    final faces = switch (e) {
      'dice' => _dice,
      'rps' => _rps.values.toList(),
      'coin' => const ['🌕', '🌑'],
      _ => const ['🍀', '7', '🍀', '3'],
    };
    final rise = Curves.elasticOut.transform((ms / 600).clamp(0.0, 1.0));
    final spinning = ms < 900;
    final land = ((ms - 950) / 300).clamp(0.0, 1.0);
    return Opacity(
      opacity: fade,
      child: Transform.translate(
        offset: Offset(0, 10 - 50 * rise),
        child: Transform.scale(
          scale: .4 + .6 * rise,
          child: Container(
            height: 44,
            constraints: const BoxConstraints(minWidth: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .95), borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 20, offset: Offset(0, 6))]),
            child: spinning
                ? Transform.rotate(
                    angle: Curves.easeOut.transform(ms / 900) * 4 * pi,
                    child: Text(faces[(ms ~/ 120) % faces.length], style: const TextStyle(fontSize: 26, color: Color(0xFF1A1638), fontWeight: FontWeight.w800)),
                  )
                : Transform.scale(
                    scale: 1.6 - .6 * Curves.elasticOut.transform(land),
                    child: Text(finalFace, style: TextStyle(fontSize: e == 'lucky' ? 18 : 26, color: const Color(0xFF1A1638), fontWeight: FontWeight.w800)),
                  ),
          ),
        ),
      ),
    );
  }

  /// A panda sticker over the seat: a little bigger than the photo, centred on it, playing its own scene.
  Widget _sticker(double ms) {
    final d = max(44.0, widget.size) * 1.3;
    final label = stickerEmotes.firstWhere((x) => x.$1 == widget.emote).$2;
    // A fixed box the seat's size: the scene hangs over it (OverflowBox). Without the box the overflow area had no
    // limit inside the seat's Positioned, grew to infinity and couldn't be painted.
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Transform.translate(
        offset: Offset(0, -d * .15),
        child: OverflowBox(
          minWidth: d,
          minHeight: d,
          maxWidth: d,
          maxHeight: d,
          alignment: Alignment.topCenter,
          child: PandaScene(asset: 'assets/art/emotes/${widget.emote}.webp', label: label, d: d, ms: ms),
        ),
      ),
    );
  }
}

/// The Emoji sheet's content: quick reactions, animated emotes, panda stickers, games, and emoji to add to a message.
class EmotePicker extends StatelessWidget {
  final void Function(String emote) onEmote;
  final void Function(String emoji) onInsert;
  final bool seated;
  final List<String> messageEmoji;
  const EmotePicker({super.key, required this.onEmote, required this.onInsert, required this.seated, required this.messageEmoji});

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(t.toUpperCase(), style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.5)),
      );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Quick reactions'),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (final e in quickReactions) _Tap(onTap: () => onEmote(e), child: _box(48, Text(e, style: const TextStyle(fontSize: 26)))),
          ]),
          _label('Emotes'),
          GridView.count(
            crossAxisCount: 8,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [for (final e in animatedEmotes) _Tap(onTap: () => onEmote(e), child: _box(null, Text(e, style: const TextStyle(fontSize: 22)), radius: 12))],
          ),
          _label('Panda stickers'),
          GridView.count(
            crossAxisCount: 5,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .8,
            children: [
              for (final (id, label) in stickerEmotes)
                _Tap(
                  onTap: () => onEmote(id),
                  child: Column(children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .3))),
                        child: Image.asset('assets/art/emotes/$id.webp', fit: BoxFit.contain),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(9.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
                  ]),
                ),
            ],
          ),
          _label('Games'),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .95,
            children: [
              for (final (id, label, icon) in gameEmotes)
                _Tap(
                  onTap: () => onEmote(id),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A2F6E), Color(0xFF1F1A3D)]),
                      border: Border.all(color: const Color(0x4D8F74FF)),
                    ),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(icon, style: const TextStyle(fontSize: 24)),
                      const SizedBox(height: 4),
                      Text(label, textAlign: TextAlign.center, maxLines: 2, style: body(10.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8), height: 1.1)),
                    ]),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(seated ? 'Emotes play above your seat for everyone.' : 'Take a seat to show emotes above your avatar.', style: body(11, color: P.muted)),
          _label('Add to message'),
          GridView.count(
            crossAxisCount: 8,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final e in messageEmoji)
                InkWell(borderRadius: BorderRadius.circular(12), onTap: () => onInsert(e), child: Center(child: Text(e, style: const TextStyle(fontSize: 24)))),
            ],
          ),
        ]),
      );

  Widget _box(double? size, Widget child, {double radius = 16}) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: P.cream.withValues(alpha: .06), borderRadius: BorderRadius.circular(radius)),
        child: child,
      );
}

/// Shrinks a little while pressed (whileTap scale).
class _Tap extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const _Tap({required this.child, required this.onTap});
  @override
  State<_Tap> createState() => _TapState();
}

class _TapState extends State<_Tap> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(scale: _down ? .85 : 1, duration: const Duration(milliseconds: 120), child: widget.child),
      );
}
