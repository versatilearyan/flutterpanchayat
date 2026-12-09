/// Inside a newbie welcome room (components/newbie/NewbieUi.tsx, NewbieBadge.tsx): the golden NEWBIE tag and the
/// welcome card shown once, the first time a newbie enters a welcome room.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:panchayat/core/config/config.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/newbie/data/newbie_api.dart';

/// The golden NEWBIE tag.
class NewbieBadge extends StatelessWidget {
  const NewbieBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFD9A84F)])),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(LucideIcons.sparkles, size: 8, color: Color(0xFF2A1A0C)),
          const SizedBox(width: 2),
          Text('NEWBIE', style: body(8.5, weight: FontWeight.w800, color: const Color(0xFF2A1A0C), height: 1, letterSpacing: .8)),
        ]),
      );
}

const _features = [
  ('🎙️', 'Voice Rooms', 'Talk with people and make new friends.'),
  ('👨‍👩‍👧‍👦', 'Families', 'Create or join your own Panchayat family.'),
  ('🎁', 'Gifts', 'Send beautiful animated gifts to your friends.'),
  ('💎', 'Coins', 'Explore coin rewards, activities and gifting.'),
  ('❤️', 'Friends', 'Follow, connect and chat with people.'),
  ('🏆', 'Rankings', 'Take part in rankings and community activities.'),
  ('🎉', 'Events', 'Join exciting activities and special events.'),
];

/// Shows the welcome card when this is a welcome room, you're a newbie, you haven't seen it yet and it isn't your
/// own room. Title and message come from the admin panel.
Future<void> maybeShowNewbieWelcome(BuildContext context, {required bool newbieRoom, required bool mine, required VoidCallback onMeetHost, required VoidCallback onExploreRooms}) async {
  if (!newbieRoom || mine) return;
  NewbieMe? me;
  try {
    me = await getNewbieMe();
  } catch (_) {
    return;
  }
  if (me == null || !me.newbie || me.welcomeSeen || !context.mounted) return;
  String? next;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: P.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (sheet) => _Welcome(me: me!, onPick: (k) {
      next = k;
      Navigator.pop(sheet);
    }),
  );
  markWelcomeSeen();
  if (next == 'host') onMeetHost();
  if (next == 'rooms') onExploreRooms();
}

class _Welcome extends StatefulWidget {
  final NewbieMe me;
  final void Function(String? next) onPick;
  const _Welcome({required this.me, required this.onPick});

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> {
  bool _tour = false;

  Widget _btn(String label, VoidCallback onTap, {bool gold = false}) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: gold ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D899), Color(0xFFD9A84F)]) : null,
              color: gold ? null : Colors.white.withValues(alpha: .09),
              border: gold ? null : Border.all(color: Colors.white.withValues(alpha: .1)),
            ),
            child: Text(label, style: body(13, weight: gold ? FontWeight.w800 : FontWeight.w700, color: gold ? const Color(0xFF2A1A0C) : P.cream)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A2412), Color(0xFF241409), Color(0xFF150B05)]),
                border: Border.all(color: P.gold.withValues(alpha: .4)),
              ),
              child: Column(children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.elasticOut,
                  builder: (_, t, child) => Transform.rotate(angle: -.2 * (1 - t), child: Transform.scale(scale: .6 + .4 * t, child: child)),
                  child: const Text('🎉', style: TextStyle(fontSize: 44)),
                ),
                const SizedBox(height: 4),
                Text(widget.me.welcomeTitle, textAlign: TextAlign.center, style: display(22, weight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('Hey Newbie! ❤️', style: body(14, weight: FontWeight.w600, color: P.gold)),
                if (widget.me.welcomeMessage.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Text(widget.me.welcomeMessage, textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .75), height: 1.5)),
                  ),
                ],
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  child: !_tour
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Column(children: [
                            for (final (i, (icon, name, text)) in _features.indexed)
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .07)))),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(color: P.gold.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
                                    child: Text(icon, style: const TextStyle(fontSize: 17)),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text('${i + 1}. $name', style: body(13.5, weight: FontWeight.w700)),
                                      Text(text, style: body(12, color: P.cream.withValues(alpha: .55))),
                                    ]),
                                  ),
                                ]),
                              ),
                          ]),
                        ),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              _btn(_tour ? 'Hide features' : 'Explore Panchayat', () => setState(() => _tour = !_tour), gold: true),
              const SizedBox(width: 10),
              _btn('Meet the Host', () => widget.onPick('host')),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              _btn('Explore Voice Rooms', () => widget.onPick('rooms')),
              const SizedBox(width: 10),
              _btn('Community Rules', () => launchUrl(Uri.parse('$siteUrl/terms'), mode: LaunchMode.externalApplication)),
            ]),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => widget.onPick(null),
              child: SizedBox(
                height: 44,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(LucideIcons.gift, size: 16, color: P.gold),
                  const SizedBox(width: 8),
                  Text('Got it, let me in', style: body(13, weight: FontWeight.w700, color: P.cream.withValues(alpha: .6))),
                ]),
              ),
            ),
          ]),
        ),
      );
}
