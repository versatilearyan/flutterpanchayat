/// The server-wide red packet notification (RedPacketBanner in components/redpacket/RedPacket.tsx): whenever anyone
/// drops a red packet (/topic/redpackets, event DROPPED), a slim red and gold ribbon slides in across the top of the
/// app for 7 seconds. Tap it to go to that room (it asks for the password when the room has one); in that room it says
/// "Here".
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:panchayat/core/theme/theme.dart';

import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/features/red_packet/ui/red_packet.dart';

class RpBannerItem {
  final String id, roomId, cover;
  final String? senderId, senderName;
  final int amount;
  const RpBannerItem(this.id, this.roomId, this.cover, this.senderId, this.senderName, this.amount);
}

/// One subscription for the whole app; the banners wait in line, oldest first.
class RedPacketBanners extends ValueNotifier<List<RpBannerItem>> {
  RedPacketBanners._() : super(const []);
  static final instance = RedPacketBanners._();

  VoidCallback? _unsub;
  String? myId;
  final _seen = <String>{};

  void start(String? me) {
    myId = me;
    _unsub ??= Realtime.instance.subscribe('/topic/redpackets', (body) {
      if (body is! Map || body['event'] != 'DROPPED' || body['id'] == null || body['roomId'] == null) return;
      final id = '${body['id']}';
      if (!_seen.add(id)) return;
      value = [
        ...value,
        RpBannerItem(
          id,
          '${body['roomId']}',
          '${body['cover'] ?? 'red'}',
          body['senderId'] == null ? null : '${body['senderId']}',
          body['senderName'] is String ? body['senderName'] as String : null,
          body['amount'] is num ? (body['amount'] as num).toInt() : int.tryParse('${body['amount']}') ?? 0,
        ),
      ];
    });
  }

  void stop() {
    _unsub?.call();
    _unsub = null;
    value = const [];
  }

  void dismiss(String id) => value = value.where((b) => b.id != id).toList();
}

/// Put it near the top of a screen's Stack (the Shell, and the voice room).
class RedPacketBanner extends StatefulWidget {
  /// The room you're looking at, if any: its own banner says "Here".
  final String? hereRoomId;
  const RedPacketBanner({super.key, this.hereRoomId});
  @override
  State<RedPacketBanner> createState() => _RedPacketBannerState();
}

class _RedPacketBannerState extends State<RedPacketBanner> with TickerProviderStateMixin {
  late final _wobble = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  Timer? _timer;
  String? _showing;

  @override
  void dispose() {
    _timer?.cancel();
    _wobble.dispose();
    super.dispose();
  }

  void _arm(RpBannerItem b) {
    if (_showing == b.id) return;
    _showing = b.id;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 7), () => RedPacketBanners.instance.dismiss(b.id));
  }

  Future<void> _open(RpBannerItem b) async {
    RedPacketBanners.instance.dismiss(b.id);
    if (b.roomId == widget.hereRoomId || RoomSession.current.value?.room.id == b.roomId && widget.hereRoomId != null) return;
    try {
      final room = await getRoomById(b.roomId);
      if (mounted) await openRoom(context, room);
    } catch (_) {
      // the room closed meanwhile: nothing to open
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return ValueListenableBuilder<List<RpBannerItem>>(
      valueListenable: RedPacketBanners.instance,
      builder: (context, list, _) {
        final b = list.isEmpty ? null : list.first;
        if (b != null) _arm(b);
        return Padding(
          padding: EdgeInsets.only(top: top + 50),
          child: SizedBox(
            height: 48,
            child: ClipRect(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 450),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, a) {
                  final entering = child.key == ValueKey(b?.id);
                  return SlideTransition(
                    position: Tween(begin: Offset(entering ? 1.05 : -1.05, 0), end: Offset.zero).animate(a),
                    child: child,
                  );
                },
                child: b == null ? const SizedBox.shrink(key: ValueKey('none')) : _ribbon(b),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _ribbon(RpBannerItem b) {
    final tier = rpTierFor(b.amount);
    final here = b.roomId == widget.hereRoomId;
    final me = b.senderId != null && b.senderId == RedPacketBanners.instance.myId;
    final who = me ? 'You' : (b.senderName ?? 'Someone');
    return GestureDetector(
      key: ValueKey(b.id),
      onTap: () => _open(b),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
        child: Row(children: [
          // The envelope swings in front of the ribbon
          AnimatedBuilder(
            animation: _wobble,
            builder: (_, child) {
              final t = _wobble.value;
              final a = t < .5 ? -8 + 14 * (t / .5) : 6 - 14 * ((t - .5) / .5);
              final y = -2 * (t < .5 ? t / .5 : 1 - (t - .5) / .5);
              return Transform.translate(offset: Offset(0, y), child: Transform.rotate(angle: a * 3.14159 / 180, child: child));
            },
            child: RedPacketArt(cover: b.cover, size: 32),
          ),
          Expanded(
            child: Transform.translate(
              offset: const Offset(-16, 0),
              child: Container(
                height: 34,
                padding: const EdgeInsets.only(left: 20, right: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  gradient: const LinearGradient(colors: [Color(0xF8960E1E), Color(0xF0CE2026), Color(0xEBF06020)], stops: [0, .55, 1]),
                  border: Border.all(color: const Color(0x99FFD98A)),
                  boxShadow: const [BoxShadow(color: Color(0xBFE6321E), blurRadius: 16, offset: Offset(0, 4), spreadRadius: -4)],
                ),
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(2, 2, 6, 2),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0x66FFD98A))),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const CoinIcon(size: 14),
                      const SizedBox(width: 2),
                      Text(tier.label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFFFFE08A), height: 1)),
                    ]),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _Marquee(
                      key: ValueKey('m${b.id}'),
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: '$who dropped a '),
                          TextSpan(text: tier.name, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFFFE08A))),
                          TextSpan(text: ' in Voice Room ${publicRoomId(b.roomId)}'),
                          const TextSpan(text: ' · Grab the coins!', style: TextStyle(fontWeight: FontWeight.w600, color: Color(0xFFFFE9BF))),
                        ]),
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white, shadows: [Shadow(color: P.surface.withValues(alpha: 0.6), offset: Offset(0, 1), blurRadius: 1)]),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  here
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.fg(.25))),
                          child: const Text('Here', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white)),
                        )
                      : Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.cream, Color(0xFFF0C66A)]),
                            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))],
                          ),
                          child: const Text('Join', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFA3101F))),
                        ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Text that scrolls sideways once when it's too long for the ribbon (Marquee in RedPacket.tsx).
class _Marquee extends StatefulWidget {
  final Widget child;
  const _Marquee({super.key, required this.child});
  @override
  State<_Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<_Marquee> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 550));
      if (!mounted || !_scroll.hasClients) return;
      final shift = _scroll.position.maxScrollExtent;
      if (shift <= 0) return;
      await _scroll.animateTo(shift, duration: Duration(milliseconds: (shift / 40 * 1000 * .7).round() + 700), curve: Curves.linear);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: widget.child,
      );
}
