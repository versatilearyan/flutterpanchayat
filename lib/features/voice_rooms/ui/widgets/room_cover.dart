/// A room's cover: its uploaded picture, or the exact village sunset artwork from the website
/// (`assets/art/cover-THEME-MOTIF.svg`, exported from components/art/SunsetScene.tsx).
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

const _themes = ['dusk', 'rose', 'gold', 'night', 'monsoon', 'ember'];
const _motifs = ['banyan', 'lanterns', 'temple', 'river', 'kites', 'huts'];

/// Same hash as the web app's server-rooms.tsx, so a room gets the same default cover everywhere.
int _hash(String s) => s.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0xFFFFFFFF);

String coverAsset(VoiceRoom r) {
  if (r.coverTheme != null && r.coverMotif != null && _themes.contains(r.coverTheme) && _motifs.contains(r.coverMotif)) {
    return 'assets/art/cover-${r.coverTheme}-${r.coverMotif}.svg';
  }
  final h = _hash(r.id);
  return 'assets/art/cover-${_themes[h % _themes.length]}-${_motifs[(h >> 3) % _motifs.length]}.svg';
}

class RoomCover extends StatelessWidget {
  final VoiceRoom room;

  /// Darken the bottom so text on top stays readable.
  final bool shade;
  const RoomCover(this.room, {super.key, this.shade = false});

  @override
  Widget build(BuildContext context) {
    final scene = SvgPicture.asset(coverAsset(room), fit: BoxFit.cover);
    return Stack(fit: StackFit.expand, children: [
      scene,
      if (room.coverImageUrl != null) netImage(cacheWidth: 720, room.coverImageUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
      if (shade)
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: room.coverImageUrl != null
                ? const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xBF000000), Color(0x1A000000), Colors.transparent], stops: [0, .5, 1])
                : const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xD90B0A0D)], stops: [.35, 1]),
          ),
        ),
    ]);
  }
}
