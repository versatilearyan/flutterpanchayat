/// Room cards copied from the website's components/rooms/RoomCards.tsx: RoomCard (the tall card in Official and
/// Trending) and RoomRow (the wide row in Popular rooms).
library;

import 'package:flutter/material.dart';

import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/shell/ui/shell.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/core/theme/theme.dart' hide P, display, body;
// RoomRow sits on the light Home/Rooms pages, so it uses the light colours.
import 'package:panchayat/core/theme/theme.dart' as lt show P, display, body;
import 'package:panchayat/shared/widgets/badges.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/couple_room.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_cover.dart';

IconData roomTypeIcon(VoiceRoomType t) => switch (t) {
      VoiceRoomType.watch => Icons.ondemand_video_rounded,
      VoiceRoomType.kharidari => Icons.shopping_bag_outlined,
      VoiceRoomType.voice => Icons.mic_none_rounded,
    };

/// 168 wide, 4:5, the cover with a shade, LIVE pill, type icon, name, Official badge, host and headcount.
class RoomCard extends StatelessWidget {
  final VoiceRoom room;
  final VoidCallback onTap;
  final bool forceLive;
  const RoomCard({super.key, required this.room, required this.onTap, this.forceLive = false});

  @override
  Widget build(BuildContext context) {
    final store = RoomsScope.of(context);
    final host = store.host(room.ownerId);
    final count = store.headcount(room);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 168,
        height: 210,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: P.line)),
        child: Stack(fit: StackFit.expand, children: [
          RoomCover(room, shade: true),
          const Positioned(left: 10, top: 10, child: Pill(tone: PillTone.live, children: [LiveDot(), Text('LIVE')])),
          Positioned(
            right: 10,
            top: 10,
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), shape: BoxShape.circle),
              child: Icon(roomTypeIcon(room.roomType), size: 14, color: P.cream),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(shownRoomName(room), maxLines: 2, overflow: TextOverflow.ellipsis, style: display(15, weight: FontWeight.w700, height: 1.15)),
              if (room.official) const Padding(padding: EdgeInsets.only(top: 4), child: OfficialBadge()),
              if (isCoupleRoom(room)) const Padding(padding: EdgeInsets.only(top: 4), child: CoupleRoomTag()),
              const SizedBox(height: 6),
              DefaultTextStyle(
                style: body(11, color: P.cream.withValues(alpha: .75)),
                child: Row(children: [
                  Avatar(url: host?.avatarUrl, size: 18),
                  const SizedBox(width: 6),
                  Flexible(child: Text(host?.fullName ?? 'Host', maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (count.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.people_alt_outlined, size: 12, color: P.cream.withValues(alpha: .75)),
                    const SizedBox(width: 2),
                    Flexible(child: Text(count, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The glassy row: 68px cover with the host's face, name, Official badge, level, who's online and the host.
class RoomRow extends StatelessWidget {
  final VoiceRoom room;
  final VoidCallback onTap;
  const RoomRow({super.key, required this.room, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final store = RoomsScope.of(context);
    final host = store.host(room.ownerId);
    final n = store.inRoom(room), mic = store.micIn(room);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
        decoration: glass3d(),
        child: Row(children: [
          Container(
            width: 68,
            height: 68,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: lt.P.fg(.15)),
              boxShadow: const [BoxShadow(color: Color(0xCC000000), blurRadius: 20, offset: Offset(0, 8), spreadRadius: -8)],
            ),
            child: Stack(fit: StackFit.expand, children: [
              RoomCover(room),
              Positioned(left: 4, bottom: 4, child: Avatar(url: host?.avatarUrl, size: 26)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(shownRoomName(room), maxLines: 1, overflow: TextOverflow.ellipsis, style: lt.display(17, weight: FontWeight.w900))),
                if (room.official) ...[const SizedBox(width: 6), const OfficialBadge()],
                if (isCoupleRoom(room)) ...[const SizedBox(width: 6), const CoupleRoomTag()],
                if (room.isPrivate || room.hasPassword) ...[const SizedBox(width: 6), Icon(Icons.lock_outline_rounded, size: 14, color: lt.P.muted)],
              ]),
              const SizedBox(height: 4),
              DefaultTextStyle(
                style: lt.body(11.5, color: lt.P.muted),
                child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (room.category != null && room.category != 'Live')
                    _Tag(room.category!, bg: const Color(0xB33A2F6E), fg: const Color(0xFFC9B8FF), weight: FontWeight.w600),
                  room.temporary
                      ? _Tag('Temp', bg: lt.P.cream.withValues(alpha: .1), fg: lt.P.cream.withValues(alpha: .7))
                      : RoomLevelBadge(level: roomLevelOf(room.exp), size: 22),
                  if (store.live != null)
                    n == 0
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: lt.P.cream.withValues(alpha: .25))),
                            const SizedBox(width: 6),
                            const Text('Quiet'),
                          ])
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            LiveDot(color: lt.P.speak, size: 8),
                            const SizedBox(width: 6),
                            Text(mic > 0 ? '$n online · $mic on mic' : '$n online', style: lt.body(12, weight: FontWeight.w700, color: lt.P.speak)),
                          ]),
                  Text(host?.fullName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color bg, fg;
  final FontWeight weight;
  const _Tag(this.text, {required this.bg, required this.fg, this.weight = FontWeight.w700});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: lt.body(11.5, weight: weight, color: fg)),
      );
}
