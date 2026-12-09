/// What shows between two people sitting side by side (RoomParts.tsx Pair / EdgeLink, RoomSocial.tsx CpLink,
/// TagParts.tsx TagLink): CP partners get their CP level badge, BFF-tagged people their tag badge with little wings
/// and candy bubbles, everyone else an even gap. Each person's CP and tags are asked for at most once a minute,
/// however many seats show them.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/cp/data/cp_api.dart';
import 'package:panchayat/features/market/ui/ranking_screen.dart' show bffRelations;
import 'package:panchayat/shared/widgets/kit.dart';

typedef SeatTag = ({String a, String b, String relation, int intimacy});
typedef TagType = ({String? imageUrl, String? animationUrl, double sizePct, String emoji});

class RoomSocial extends ChangeNotifier {
  RoomSocial._();
  static final instance = RoomSocial._();

  final _cp = <String, ({DateTime at, CpFull? cp})>{};
  final _tags = <String, ({DateTime at, List<SeatTag> tags})>{};
  final _asked = <String, DateTime>{};
  Map<String, TagType> types = const {};
  bool _typesAsked = false;

  /// Loads this person's CP and BFF tags (cached a minute). [me] is your own id (your CP comes from /cp/me).
  void need(String userId, String me) {
    if (userId.isEmpty) return;
    final now = DateTime.now();
    final last = _asked[userId];
    if (last != null && now.difference(last).inSeconds < 60) return;
    _asked[userId] = now;
    (userId == me ? cpMine() : cpOf(userId)).then((c) {
      _cp[userId] = (at: DateTime.now(), cp: c);
      notifyListeners();
    }, onError: (_) {});
    Api.instance.call('/api/v1/tags/user/${Uri.encodeComponent(userId)}', auth: true, forbiddenIsAccess: true).then((d) {
      _tags[userId] = (
        at: DateTime.now(),
        tags: [
          for (final x in listOf(d))
            if (obj(x) case final o? when str(o['a']) != null && str(o['b']) != null)
              (a: str(o['a'])!, b: str(o['b'])!, relation: str(o['relation']) ?? 'besties', intimacy: (numOf(o['intimacy']) ?? 0).toInt()),
        ],
      );
      notifyListeners();
    }, onError: (_) {});
    if (!_typesAsked) {
      _typesAsked = true;
      Api.instance.call('/api/v1/tags/types', auth: true, forbiddenIsAccess: true).then((d) {
        types = {
          for (final x in listOf(d))
            if (obj(x) case final o? when str(o['id']) != null)
              str(o['id'])!: (
                imageUrl: mediaSrc(o['imageUrl']),
                animationUrl: mediaSrc(o['animationUrl']),
                sizePct: (numOf(o['sizePct']) ?? 100).toDouble(),
                emoji: str(o['emoji']) ?? bffRelations[str(o['id'])]?.$2 ?? '🏷️',
              ),
        };
        notifyListeners();
      }, onError: (_) {
        _typesAsked = false;
      });
    }
  }

  /// Forget what was loaded (after a CP or tag changes).
  void forget([String? userId]) {
    if (userId == null) {
      _asked.clear();
    } else {
      _asked.remove(userId);
    }
  }

  /// This person's CP (null: none, or not loaded yet).
  CpFull? coupleOf(String userId) => _cp[userId]?.cp;

  /// The couple's level when [x] and [y] are each other's CP, else null.
  int? cpLevelBetween(String x, String y) {
    final c = _cp[x]?.cp;
    if (c == null) return null;
    return (c.a == x && c.b == y) || (c.b == x && c.a == y) ? c.level : null;
  }

  /// Their BFF tag when [x] and [y] are tagged with each other.
  SeatTag? tagBetween(String x, String y) {
    for (final t in _tags[x]?.tags ?? const <SeatTag>[]) {
      if ((t.a == x && t.b == y) || (t.a == y && t.b == x)) return t;
    }
    return null;
  }
}

/// The link between two seats. Shows nothing (an even gap) unless they're CP partners or BFF-tagged.
class SeatLink extends StatelessWidget {
  final String? x, y;
  final String me;
  final double gap, size;
  final void Function(String personId)? onCp, onTag;
  const SeatLink({super.key, required this.x, required this.y, required this.me, required this.gap, required this.size, this.onCp, this.onTag});

  @override
  Widget build(BuildContext context) {
    final x = this.x, y = this.y;
    if (x == null || y == null) return SizedBox(width: gap, height: size);
    final social = RoomSocial.instance;
    social.need(x, me);
    return ListenableBuilder(
      listenable: social,
      builder: (context, _) {
        final lv = social.cpLevelBetween(x, y);
        if (lv != null) return CpLink(gap: gap, size: size, level: lv, onOpen: onCp == null ? null : () => onCp!(x));
        final tag = social.tagBetween(x, y);
        if (tag != null) return _TagLink(gap: gap, size: size, relation: tag.relation, type: social.types[tag.relation], onOpen: onTag == null ? null : () => onTag!(x));
        return SizedBox(width: gap, height: size);
      },
    );
  }
}

/// A gentle up-and-down bob (the web's y: [0, -2, 0]).
class _Bob extends StatefulWidget {
  final Widget child;
  final double by;
  final int ms, delayMs;
  const _Bob({required this.child, this.by = 2, this.ms = 2400, this.delayMs = 0});

  @override
  State<_Bob> createState() => _BobState();
}

class _BobState extends State<_Bob> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.ms));

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _c.repeat();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.translate(offset: Offset(0, -widget.by * (0.5 - 0.5 * cos(2 * pi * _c.value))), child: child),
        child: widget.child,
      );
}

class CpLink extends StatelessWidget {
  final double gap, size;
  final int level;
  final VoidCallback? onOpen;
  const CpLink({super.key, required this.gap, required this.size, required this.level, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final icon = max(30.0, min(gap * 2.3, size * .95)).roundToDouble();
    return SizedBox(
      width: gap,
      height: size,
      child: OverflowBox(
        maxWidth: icon,
        maxHeight: icon,
        child: GestureDetector(
          onTap: onOpen,
          child: RepaintBoundary(
            child: _Bob(
              child: SizedBox(
                width: icon,
                height: icon,
                child: Stack(alignment: Alignment.center, children: [
                  Container(
                    margin: EdgeInsets.all(icon * .12),
                    decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0x59FF7FA8), blurRadius: icon * .3, spreadRadius: icon * .05)]),
                  ),
                  Image.asset('assets/art/cp-badges/level-${level.clamp(1, 10)}.png', width: icon, height: icon, fit: BoxFit.contain),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TagLink extends StatelessWidget {
  final double gap, size;
  final String relation;
  final TagType? type;
  final VoidCallback? onOpen;
  const _TagLink({required this.gap, required this.size, required this.relation, this.type, this.onOpen});

  static const _bubbles = [
    (x: -.42, y: -.62, d: .22, c: [Color(0xFF7FD4FF), Color(0xFF3A8DFF)]),
    (x: .46, y: -.5, d: .17, c: [Color(0xFFFFB3D9), Color(0xFFFF5CA8)]),
    (x: .3, y: .55, d: .2, c: [Color(0xFFC9B6FF), Color(0xFF7B5CFF)]),
  ];

  @override
  Widget build(BuildContext context) {
    final scale = ((type?.sizePct ?? 100) / 100).clamp(.5, 2.0);
    final icon = (max(24.0, min(36.0, min(gap * 1.05, size * .52))) * scale).roundToDouble();
    final media = type?.animationUrl ?? type?.imageUrl;
    final rel = bffRelations[relation];
    final badge = media != null
        ? SizedBox(width: icon, height: icon, child: MediaArt(url: media, size: icon, quiet: true))
        : Container(
            width: icon,
            height: icon,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF1B8), Color(0xFFE8B04A), Color(0xFFA8691A)]),
              border: Border.all(color: const Color(0xFF6E420E), width: 1),
            ),
            child: Text(type?.emoji ?? rel?.$2 ?? '🏷️', style: TextStyle(fontSize: icon * .5)),
          );
    final wing = CustomPaint(size: Size(icon * .5, icon * .36), painter: _Wing());
    return SizedBox(
      width: gap,
      height: size,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        for (final (i, b) in _bubbles.indexed)
          Positioned(
            left: gap / 2 + b.x * gap - size * b.d / 2,
            top: size / 2 + b.y * size * .5 - size * b.d / 2,
            child: _Bob(
              by: 3,
              ms: 2200 + i * 500,
              delayMs: i * 300,
              child: Container(
                width: size * b.d,
                height: size * b.d,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // Candy stripes 3 px wide at 135°
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment(-1 + 8.5 / (size * b.d), -1 + 8.5 / (size * b.d)), colors: [b.c[0], b.c[0], b.c[1], b.c[1]], stops: const [0, .5, .5, 1], tileMode: TileMode.repeated),
                  boxShadow: const [BoxShadow(color: Color(0x40000000), offset: Offset(-1, -1), blurRadius: 2)],
                ),
              ),
            ),
          ),
        OverflowBox(
          maxWidth: icon * 2,
          child: GestureDetector(
            onTap: onOpen,
            child: RepaintBoundary(
              child: _Bob(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Transform.translate(offset: Offset(icon * .14, 0), child: wing),
                  badge,
                  Transform.translate(offset: Offset(-icon * .14, 0), child: Transform.flip(flipX: true, child: wing)),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// A little white wing (the web's 20 × 14 path).
class _Wing extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / 20, s.height / 14);
    final p = Path()
      ..moveTo(20, 8)
      ..cubicTo(14, 1, 6, 0, 1, 2)
      ..cubicTo(4, 4, 5, 5, 6, 6)
      ..cubicTo(3, 6, 2, 7, 1, 8)
      ..cubicTo(5, 9, 8, 9, 9, 9)
      ..cubicTo(7, 10, 6, 11, 6, 12)
      ..cubicTo(11, 13, 16, 12, 20, 8)
      ..close();
    canvas.drawPath(p, Paint()..color = Colors.white);
    canvas.drawPath(p, Paint()
      ..color = const Color(0xFFF3C6DD)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8);
  }

  @override
  bool shouldRepaint(_Wing old) => false;
}
