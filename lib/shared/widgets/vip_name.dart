/// VIP names, like the web (lib/app/levels.ts vipName, globals.css .gold-shine / .vip-shine / .vip-red):
/// - VIP 6 and up: a gold name with a light sweeping over it;
/// - VIP 1 to 5: in a room a white name with a red light passing over it, elsewhere a red name with a bright light;
/// - everyone else: the plain name.
/// One shared clock drives every name on screen (4.5 s a sweep); with the phone's battery saver / remove animations
/// the names stay still.
library;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:panchayat/core/panchayat_binding.dart';
import 'package:panchayat/core/theme/theme.dart';

enum NameShine { gold, room, red }

/// The highlight for someone with this VIP level, or null for a plain name. [room]: shown inside a voice room.
NameShine? nameShineOf(int? vip, {bool room = false}) {
  if (isGoldName(vip)) return NameShine.gold;
  if ((vip ?? 0) >= 1) return room ? NameShine.room : NameShine.red;
  return null;
}

/// The colour to give the name's Text: white under a highlight (the highlight paints over it), else [plain].
Color vipNameColor(int? vip, {Color? plain}) => (vip ?? 0) >= 1 ? const Color(0xFFFFFFFF) : (plain ?? P.cream);

class _Sweep {
  final List<Color> colors;
  final List<double> stops;
  final double size; // background-size, times the name's width
  const _Sweep(this.colors, this.stops, this.size);
}

const _sweeps = {
  NameShine.gold: _Sweep(
    [Color(0xFFF2A516), Color(0xFFFFCF3F), Color(0xFFFFE58A), Color(0xFFFFFBE6), Color(0xFFFFE58A), Color(0xFFFFCF3F), Color(0xFFF2A516)],
    [0, .22, .34, .42, .5, .62, 1],
    2.5,
  ),
  NameShine.room: _Sweep(
    [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0xFFFF8AA0), Color(0xFFFF3D5E), Color(0xFFFF8AA0), Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
    [0, .42, .46, .5, .54, .58, 1],
    3,
  ),
  NameShine.red: _Sweep(
    [Color(0xFFFF4F2B), Color(0xFFFF4F2B), Color(0xFFFF9A6E), Color(0xFFFFF1E8), Color(0xFFFF9A6E), Color(0xFFFF4F2B), Color(0xFFFF4F2B)],
    [0, .4, .45, .5, .55, .6, 1],
    3,
  ),
};

/// 0 → 1 every 4.5 s while any name is showing; stops when none is.
class _ShineClock extends ChangeNotifier {
  static final instance = _ShineClock();
  Ticker? _ticker;
  double value = .5;
  int _users = 0;

  void use() {
    _users++;
    if (_ticker != null || PanchayatBinding.saving) return;
    _ticker = Ticker((d) {
      value = (d.inMicroseconds % 4500000) / 4500000;
      notifyListeners();
    })..start();
  }

  void drop() {
    _users--;
    if (_users > 0) return;
    _users = 0;
    _ticker?.dispose();
    _ticker = null;
  }
}

/// [child] (the name's Text, coloured with [vipNameColor]) painted with the highlight for [vip]; the plain child
/// when there's none.
class VipName extends StatefulWidget {
  final int? vip;
  final bool room;
  final Widget child;

  /// Where the name sits when it's given more room than it needs (so the light runs over the name, not the row).
  final AlignmentGeometry align;
  const VipName({super.key, required this.vip, this.room = false, this.align = AlignmentDirectional.centerStart, required this.child});

  @override
  State<VipName> createState() => _VipNameState();
}

class _VipNameState extends State<VipName> {
  bool _on = false;

  void _sync() {
    final want = nameShineOf(widget.vip, room: widget.room) != null;
    if (want == _on) return;
    _on = want;
    want ? _ShineClock.instance.use() : _ShineClock.instance.drop();
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(VipName old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    if (_on) _ShineClock.instance.drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shine = nameShineOf(widget.vip, room: widget.room);
    if (shine == null) return widget.child;
    final s = _sweeps[shine]!;
    return Align(
      alignment: widget.align,
      widthFactor: 1,
      heightFactor: 1,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _ShineClock.instance,
          child: widget.child,
          builder: (context, child) {
            // background-position from 120% to -130%, eased like the web's cubic-bezier(.45, 0, .55, 1)
            final t = Curves.easeInOutCubic.transform(_ShineClock.instance.value);
            final p = 1.2 + (-1.3 - 1.2) * t;
            return ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (r) {
                final w = r.width * s.size;
                return LinearGradient(colors: s.colors, stops: s.stops).createShader(Rect.fromLTWH(r.left + (r.width - w) * p, r.top, w, r.height));
              },
              child: child,
            );
          },
        ),
      ),
    );
  }
}
