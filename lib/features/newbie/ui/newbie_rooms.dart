/// "Naye ho? Namaste! 🙏" — the newbie welcome rooms, a copy of the website's components/newbie/NewbieUi.tsx:
/// maroon-and-gold cards with the host's photo in a ring that fills as the room fills.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'package:panchayat/features/newbie/data/newbie_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/voice_rooms/ui/room_placeholder.dart';
import 'package:panchayat/features/shell/ui/shell.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

class NewbieRoomsSection extends StatelessWidget {
  const NewbieRoomsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final rooms = RoomsScope.of(context).newbie;
    if (rooms.isEmpty) return const SizedBox.shrink();
    final wide = rooms.length == 1;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 6, height: 20, decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(99))),
                  const SizedBox(width: 8),
                  Flexible(child: Text('Naye ho? Namaste! 🙏', maxLines: 1, overflow: TextOverflow.ellipsis, style: display(21, weight: FontWeight.w900, letterSpacing: -.4))),
                ]),
                Padding(
                  padding: const EdgeInsets.only(left: 14, top: 2),
                  child: Text('Welcome rooms with friendly hosts', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, color: P.cream.withValues(alpha: .6))),
                ),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .3))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 6, height: 6, decoration: BoxDecoration(color: P.live, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Text('${rooms.length} open', style: body(11, weight: FontWeight.w700, color: P.gold)),
              ]),
            ),
          ]),
        ),
        if (wide)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _Card(r: rooms.first, wide: true))
        else
          SizedBox(
            height: 262,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              itemCount: rooms.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _Card(r: rooms[i], wide: false),
            ),
          ),
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  final NewbieRoom r;
  final bool wide;
  const _Card({required this.r, required this.wide});

  @override
  Widget build(BuildContext context) {
    final full = r.seatsFree <= 0;
    final capacity = max(max(r.capacity, r.joined + max(0, r.seatsFree)), 1);
    final fill = min(100, (r.joined / capacity * 100).round());
    final name = r.host.name ?? 'Host';
    final stats = Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
      _Chip(icon: Icons.people_alt_outlined, text: '${r.joined}/$capacity'),
      if (r.newbiesInside > 0) _Chip(icon: Icons.auto_awesome_outlined, text: '${r.newbiesInside} new'),
    ]);
    final button = Container(
      height: 36,
      alignment: Alignment.center,
      decoration: full
          ? BoxDecoration(color: P.cream.withValues(alpha: .1), borderRadius: BorderRadius.circular(99))
          : BoxDecoration(
              gradient: P.goldGradient,
              borderRadius: BorderRadius.circular(99),
              boxShadow: [BoxShadow(color: const Color(0x1F000000), offset: Offset(0, 4)), BoxShadow(color: const Color(0x1F000000), blurRadius: 18, offset: Offset(0, 10), spreadRadius: -8)],
            ),
      child: Text(full ? 'Room full' : 'Namaste 🙏 Join', style: body(12.5, weight: FontWeight.w800, color: full ? P.cream.withValues(alpha: .45) : P.onGold)),
    );
    final nameRow = Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: FoilText(name, style: display(wide ? 19 : 16, weight: FontWeight.w900, height: 1.25))),
      const SizedBox(width: 4),
      Icon(Icons.verified_outlined, size: wide ? 16 : 14, color: P.gold),
    ]);
    final welcome = Text('WELCOME HOST', style: body(wide ? 10 : 9.5, weight: FontWeight.w900, color: P.gold.withValues(alpha: .8), letterSpacing: 1.6));
    return GestureDetector(
      onTap: () => openRoom(context, VoiceRoom(id: '${r.roomId}', name: r.name, newbie: true, memberCount: r.joined)),
      child: Container(
        width: wide ? double.infinity : 158,
        padding: EdgeInsets.all(wide ? 14 : 12),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6B1F30), P.surface2, P.maroonBottom]),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: P.gold.withValues(alpha: .4)),
          boxShadow: [BoxShadow(color: const Color(0x1F000000), blurRadius: 30, offset: Offset(0, 16), spreadRadius: -18)],
        ),
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            top: -70,
            left: 0,
            right: 0,
            child: Center(child: Container(width: 144, height: 144, decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [P.gold.withValues(alpha: .2), P.gold.withValues(alpha: 0)])))),
          ),
          Positioned(
            top: wide ? -4 : -2,
            left: wide ? null : 0,
            right: wide ? -4 : 0,
            child: Center(child: _NewTag()),
          ),
          Column(crossAxisAlignment: wide ? CrossAxisAlignment.stretch : CrossAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
            if (wide)
              Row(children: [
                _FillRing(r: r, fill: fill, full: full, size: 72),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    welcome,
                    const SizedBox(height: 2),
                    nameRow,
                    const SizedBox(height: 6),
                    Align(alignment: Alignment.centerLeft, child: stats),
                  ]),
                ),
              ])
            else ...[
              const SizedBox(height: 24),
              _FillRing(r: r, fill: fill, full: full, size: 76),
              const SizedBox(height: 8),
              welcome,
              const SizedBox(height: 2),
              nameRow,
              const SizedBox(height: 8),
              stats,
            ],
            const SizedBox(height: 12),
            button,
          ]),
        ]),
      ),
    );
  }
}

class _NewTag extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.auto_awesome, size: 10, color: P.onGold),
          const SizedBox(width: 4),
          Text('NEW', style: body(9, weight: FontWeight.w900, color: P.onGold, letterSpacing: 1.4)),
        ]),
      );
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Chip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .25))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 12, color: P.gold),
          const SizedBox(width: 4),
          Text(text, style: body(10.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .85))),
        ]),
      );
}

class _FillRing extends StatelessWidget {
  final NewbieRoom r;
  final int fill;
  final bool full;
  final double size;
  const _FillRing({required this.r, required this.fill, required this.full, required this.size});

  @override
  Widget build(BuildContext context) {
    const stroke = 3.5;
    final inner = size - stroke * 2 - 6;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        Container(margin: const EdgeInsets.all(4), decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0x1F000000), blurRadius: 12)])),
        CustomPaint(size: Size(size, size), painter: _Ring(fill: max(fill, 4) / 100, full: full)),
        ClipOval(
          child: Container(
            width: inner,
            height: inner,
            color: P.surface2,
            alignment: Alignment.center,
            child: r.host.avatarUrl != null
                ? netImage(cacheWidth: 360, r.host.avatarUrl!, width: inner, height: inner, fit: BoxFit.cover)
                : Text((r.host.name ?? 'H').substring(0, 1).toUpperCase(), style: body(inner * .4, weight: FontWeight.w700, color: P.gold)),
          ),
        ),
        Positioned(
          right: 4,
          bottom: 4,
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(shape: BoxShape.circle, color: r.host.online ? P.live : const Color(0xFF8A8290), border: Border.all(color: P.surface, width: 2.5)),
          ),
        ),
      ]),
    );
  }
}

class _Ring extends CustomPainter {
  final double fill;
  final bool full;
  _Ring({required this.fill, required this.full});

  @override
  void paint(Canvas canvas, Size s) {
    const stroke = 3.5;
    final rect = Rect.fromCircle(center: s.center(Offset.zero), radius: s.width / 2 - stroke / 2);
    canvas.drawArc(rect, 0, 2 * pi, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = P.gold.withValues(alpha: 0.18));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    if (full) {
      p.color = const Color(0xFFFF8A7A);
    } else {
      p.shader = LinearGradient(colors: [P.cream, Color(0xFFF5B347)]).createShader(rect);
    }
    canvas.drawArc(rect, -pi / 2, 2 * pi * fill, false, p);
  }

  @override
  bool shouldRepaint(_Ring old) => old.fill != fill || old.full != full;
}
