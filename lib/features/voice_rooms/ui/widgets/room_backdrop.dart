/// The voice room's backdrop (components/rooms/VoiceRoom.tsx + settingsOf in lib/app/store.tsx):
///  - the room's own background (newbieBackground): an MP4 plays muted on a loop, a picture fills the room;
///  - the welcome (newbie) room: its picture;
///  - otherwise one of the four Panchayat backgrounds: the one the owner picked, or always the same one for that room.
library;

import 'package:flutter/material.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:video_player/video_player.dart';

import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

/// id, label. Only these exist now; anything else saved earlier falls back to the room's default.
const roomBackgrounds = [('chaupal', 'Chaupal'), ('gaon-raat', 'Gaon ki raat'), ('mela', 'Mela'), ('khet', 'Sarson ke khet')];
const _bgBase = {'chaupal': Color(0xFF140A07), 'gaon-raat': Color(0xFF080A16), 'mela': Color(0xFF16050A), 'khet': Color(0xFF0F0D08)};

/// Always the same default for a room. The web hashes its app id ("srv-" + the server id).
String defaultBackgroundFor(String roomId) {
  final id = 'srv-$roomId';
  var h = 0;
  for (final c in id.codeUnits) {
    h = (h * 31 + c) & 0xFFFFFFFF;
  }
  return roomBackgrounds[h % roomBackgrounds.length].$1;
}

String roomBackgroundOf(VoiceRoom room) {
  final picked = room.settings['background'];
  return roomBackgrounds.any((b) => b.$1 == picked) ? picked as String : defaultBackgroundFor(room.id);
}

class RoomBackdrop extends StatelessWidget {
  final VoiceRoom room;
  const RoomBackdrop({super.key, required this.room});

  @override
  Widget build(BuildContext context) {
    final own = room.newbieBackground;
    if (own != null && RegExp(r'\.mp4(\?|#|$)', caseSensitive: false).hasMatch(own)) {
      return Stack(fit: StackFit.expand, children: [
        _LoopVideo(url: own),
        const DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1A000000), Color(0x73000000), Color(0xD9000000)])),
        ),
      ]);
    }
    if (room.newbie || own != null) {
      return Stack(fit: StackFit.expand, children: [
        DecoratedBox(
          decoration: BoxDecoration(gradient: RadialGradient(center: Alignment.topCenter, radius: 1.2, colors: [Color(0xFF6B4A1F), P.onGold, Color(0xFF0C0703)], stops: [0, .5, 1])),
        ),
        own != null
            ? netImage(cacheWidth: 1080, own, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, _, _) => const SizedBox.shrink())
            : Image.asset('assets/art/backgrounds/newbie-room.jpg', fit: BoxFit.cover, alignment: Alignment.topCenter),
        const DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1F0A0603), Color(0x800A0603), Color(0xE00A0603)], stops: [0, .62, 1])),
        ),
      ]);
    }
    final bg = roomBackgroundOf(room);
    return ColoredBox(
      color: _bgBase[bg]!,
      child: Stack(fit: StackFit.expand, children: [
        SvgPicture.asset('assets/art/backgrounds/$bg.svg', fit: BoxFit.cover, alignment: Alignment.topCenter),
        const ColoredBox(color: Color(0x33000000)),
      ]),
    );
  }
}

class _LoopVideo extends StatefulWidget {
  final String url;
  const _LoopVideo({required this.url});
  @override
  State<_LoopVideo> createState() => _LoopVideoState();
}

class _LoopVideoState extends State<_LoopVideo> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));

  @override
  void initState() {
    super.initState();
    _c
      ..setLooping(true)
      ..setVolume(0)
      ..initialize().then((_) {
        if (!mounted) return;
        _c.play();
        setState(() {});
      }).catchError((_) {});
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_c.value.isInitialized
      ? const ColoredBox(color: Colors.black)
      : FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: _c.value.size.width, height: _c.value.size.height, child: VideoPlayer(_c)));
}
