/// CP news while you use the app (components/market/ServerCp.tsx CpProposalPrompt): a full-screen card when someone
/// proposes to you (Say yes / Decline / Decide later), shown over any screen, voice rooms included, and short notes
/// for the rest. Mounted once above every page (app.dart), listening to /user/queue/cp.
library;

import 'dart:async';

import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:flutter/material.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/cp/data/cp_api.dart';
import 'package:panchayat/features/cp/ui/cp_pass_sheet.dart' show CpPassParty;
import 'package:panchayat/features/cp/ui/love_home_screen.dart' show CpRingArt, LoveHomeScreen;
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;

/// The app's navigator, so the prompt (which sits above every page) can open Love Home and show notes.
final appNavigatorKey = GlobalKey<NavigatorState>();

class CpProposalLayer extends StatefulWidget {
  final bool signedIn;
  final Widget child;
  const CpProposalLayer({super.key, required this.signedIn, required this.child});

  @override
  State<CpProposalLayer> createState() => _CpProposalLayerState();
}

class _CpProposalLayerState extends State<CpProposalLayer> {
  CpProposal? _p;
  ({String? ringId, String name})? _yay;
  bool _busy = false;

  /// The CP Room Pass just came on: the celebration.
  bool _party = false;
  VoidCallback? _unsub;
  List<CpRingInfo> _rings = const [];

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void didUpdateWidget(CpProposalLayer old) {
    super.didUpdateWidget(old);
    if (old.signedIn != widget.signedIn) _watch();
  }

  void _watch() {
    _unsub?.call();
    _unsub = null;
    if (!widget.signedIn) {
      setState(() => (_p = null, _yay = null, _party = false));
      return;
    }
    _unsub = Realtime.instance.subscribe(cpQueue, _onEvent);
  }

  @override
  void dispose() {
    _unsub?.call();
    super.dispose();
  }

  void _note(String text) {
    final ctx = appNavigatorKey.currentState?.overlay?.context;
    if (ctx == null) return;
    showToast(ctx, text);
  }

  void _onEvent(dynamic body) {
    final b = obj(body);
    final type = str(b?['type']);
    if (b == null || type == null || !mounted) return;
    final pid = str(b['proposalId']);
    switch (type) {
      case 'PROPOSAL_RECEIVED':
        unawaited(() async {
          try {
            final x = await cpProposals();
            final p = x.received.where((r) => r.id == pid).firstOrNull ?? x.received.firstOrNull;
            if (p == null || !mounted) return;
            try {
              _rings = await cpRings();
            } catch (_) {}
            if (mounted) setState(() => _p = p);
          } catch (_) {}
        }());
      case 'PROPOSAL_ACCEPTED':
        setState(() => _yay = (ringId: str(b['ringId']), name: str(b['name']) ?? str(b['byName']) ?? 'Your partner'));
      case 'PROPOSAL_DECLINED':
        _note('Your proposal was declined. The ring is back in your bag.');
      case 'PROPOSAL_CANCELLED':
        if (_p?.id == pid) setState(() => _p = null);
      case 'END_REQUESTED':
        _note('Your partner asked to end your CP. Open the CP space to answer.');
      case 'END_REQUEST_DECLINED':
        _note('Your partner wants to keep your CP 💞');
      case 'CP_ENDED':
        _note('Your CP has ended.');
      // CP Room Pass (the web's CpRoomPassListener): every event reloads the pass where it's shown
      case 'CP_ROOM_REQUEST_APPROVED':
        cpPassVersion.value++;
        setState(() => _party = true);
      case 'CP_ROOM_REQUEST_REJECTED':
        cpPassVersion.value++;
        _note('CP Room Pass ka payment verify nahi hua. CP page pe dobara try karo.');
      case 'CP_ROOM_EXPIRING':
        cpPassVersion.value++;
        final at = DateTime.tryParse(str(b['expiresAt']) ?? '');
        final days = at == null ? null : (at.difference(DateTime.now()).inMilliseconds / 86400000).ceil().clamp(1, 9999);
        _note('💞 CP Room Pass ${days != null ? '$days din mein' : 'jald'} khatam ho raha hai. Renew karke Couple Room khula rakho.');
      case 'CP_ROOM_EXPIRED':
        cpPassVersion.value++;
        _note('CP Room Pass khatam ho gaya. Couple Room band ho gaya, renew karke wapas kholo.');
      default:
        if (type.startsWith('CP_ROOM_')) cpPassVersion.value++;
    }
  }

  Future<void> _answer(bool yes) async {
    final p = _p;
    if (p == null || _busy) return;
    setState(() => _busy = true);
    try {
      await (yes ? cpAccept(p.id) : cpDecline(p.id));
      if (!mounted) return;
      setState(() {
        if (yes) _yay = (ringId: p.ringId, name: p.from.name);
        _p = null;
      });
    } catch (e) {
      _note(e is ApiError && e.message.isNotEmpty ? e.message : 'That proposal is no longer open.');
      if (mounted) setState(() => _p = null);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openRoom() async {
    setState(() => _party = false);
    try {
      final room = await openCoupleRoomApi();
      final ctx = appNavigatorKey.currentState?.overlay?.context;
      if (ctx != null && ctx.mounted) await openRoom(ctx, room);
    } catch (e) {
      _note(e is ApiError && e.message.isNotEmpty ? e.message : 'Couple Room abhi nahi khula.');
    }
  }

  void _doneYay() {
    setState(() => _yay = null);
    appNavigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => const LoveHomeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final p = _p, yay = _yay;
    return Stack(children: [
      widget.child,
      if (_party)
        Positioned.fill(child: CpPassParty(onOpen: _openRoom, onLater: () => setState(() => _party = false)))
      else if (yay != null)
        Positioned.fill(child: _Yay(ringId: yay.ringId, name: yay.name, rings: _rings, onDone: _doneYay))
      else if (p != null)
        Positioned.fill(
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (_, _) => setState(() => _p = null),
            child: _Ask(p: p, rings: _rings, busy: _busy, onAnswer: _answer, onLater: () => setState(() => _p = null)),
          ),
        ),
    ]);
  }
}

class _Ask extends StatelessWidget {
  final CpProposal p;
  final List<CpRingInfo> rings;
  final bool busy;
  final void Function(bool yes) onAnswer;
  final VoidCallback onLater;
  const _Ask({required this.p, required this.rings, required this.busy, required this.onAnswer, required this.onLater});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.black.withValues(alpha: .75),
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: .85, end: 1),
            duration: const Duration(milliseconds: 420),
            curve: Curves.elasticOut,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              width: 340,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.fromLTRB(20, 30, 20, 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(30),
                gradient: const RadialGradient(center: Alignment(0, -1), radius: 1.4, colors: [Color(0xFF8A2346), Color(0xFF4A1226), Color(0xFF1D0C16)], stops: [0, .5, 1]),
                border: Border.all(color: P.gold.withValues(alpha: .5)),
                boxShadow: const [BoxShadow(color: Color(0x73FF5C8A), blurRadius: 80, offset: Offset(0, 30), spreadRadius: -10)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('EK KHAAS PAIGAAM', style: display(13, weight: FontWeight.w700, color: P.gold.withValues(alpha: .8), letterSpacing: 2.6)),
                const SizedBox(height: 12),
                _RingRise(child: CpRingArt(id: p.ringId, size: 86, catalogue: rings)),
                const SizedBox(height: 6),
                Text('${p.from.name} ne tumhe propose kiya!', textAlign: TextAlign.center, style: display(21, weight: FontWeight.w800)),
                Text('Kya tum unke CP banoge? 💞', style: body(12, color: P.cream.withValues(alpha: .6))),
                if ((p.message ?? '').isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .2))),
                    child: Text('“${p.message}”', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .9)).copyWith(fontStyle: FontStyle.italic)),
                  ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: _Btn(
                      onTap: busy ? null : () => onAnswer(false),
                      color: Colors.white.withValues(alpha: .1),
                      child: Text('Decline', style: body(14, weight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Beat(
                      child: _Btn(
                        onTap: busy ? null : () => onAnswer(true),
                        gradient: LinearGradient(colors: [P.pink, const Color(0xFFFF7A8A), P.gold]),
                        child: Text('💞 Haan, Say yes', style: body(14, weight: FontWeight.w800, color: Colors.white)),
                      ),
                    ),
                  ),
                ]),
                TextButton(onPressed: onLater, child: Text('Decide later', style: body(11.5, color: P.cream.withValues(alpha: .5)))),
              ]),
            ),
          ),
        ),
      );
}

class _Btn extends StatelessWidget {
  final VoidCallback? onTap;
  final Color? color;
  final Gradient? gradient;
  final Widget child;
  const _Btn({this.onTap, this.color, this.gradient, required this.child});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .6 : 1,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color, gradient: gradient, borderRadius: BorderRadius.circular(99)),
            child: child,
          ),
        ),
      );
}

/// The yes button's gentle beat (1 → 1.05 → 1 every 1.2 s).
class _Beat extends StatefulWidget {
  final Widget child;
  const _Beat({required this.child});

  @override
  State<_Beat> createState() => _BeatState();
}

class _BeatState extends State<_Beat> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.scale(scale: 1 + .05 * (1 - (2 * _c.value - 1).abs()), child: child),
        child: widget.child,
      );
}

/// The ring rising out of its box, then swaying.
class _RingRise extends StatefulWidget {
  final Widget child;
  const _RingRise({required this.child});

  @override
  State<_RingRise> createState() => _RingRiseState();
}

class _RingRiseState extends State<_RingRise> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();
  final _start = DateTime.now();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 120,
        width: 170,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) {
            final ms = DateTime.now().difference(_start).inMilliseconds;
            final rise = Curves.elasticOut.transform(((ms - 300) / 900).clamp(0.0, 1.0));
            final sway = ms < 1200 ? 0.0 : _c.value;
            return Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
              // the velvet box
              Container(
                width: 118,
                height: 44,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB0123F), Color(0xFF5C0A22)]),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(8), bottom: Radius.circular(18)),
                  border: Border.all(color: P.gold.withValues(alpha: .6)),
                ),
              ),
              Positioned(
                bottom: 20 + 30 * rise,
                child: Opacity(
                  opacity: rise.clamp(0.0, 1.0),
                  child: Transform.rotate(
                    angle: sin2(sway) * .1,
                    child: Transform.scale(scale: .5 + .5 * rise.clamp(0.0, 1.2), child: child),
                  ),
                ),
              ),
            ]);
          },
          child: widget.child,
        ),
      );

  static double sin2(double t) => t < .25 ? -t * 4 : t < .75 ? -1 + (t - .25) * 4 : 1 - (t - .75) * 4;
}

/// After a yes: a short celebration, then Love Home.
class _Yay extends StatefulWidget {
  final String? ringId;
  final String name;
  final List<CpRingInfo> rings;
  final VoidCallback onDone;
  const _Yay({this.ringId, required this.name, required this.rings, required this.onDone});

  @override
  State<_Yay> createState() => _YayState();
}

class _YayState extends State<_Yay> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer(const Duration(milliseconds: 3200), widget.onDone);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () {
          _t?.cancel();
          widget.onDone();
        },
        child: Material(
          color: Colors.black.withValues(alpha: .8),
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: .6, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.elasticOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (widget.ringId != null) CpRingArt(id: widget.ringId!, size: 110, catalogue: widget.rings) else const Text('💞', style: TextStyle(fontSize: 80)),
                const SizedBox(height: 14),
                Text('You and ${widget.name} are CP now!', textAlign: TextAlign.center, style: display(22, weight: FontWeight.w800, color: P.gold)),
                const SizedBox(height: 6),
                Text('Tap to open your Love Home 💞', style: body(12.5, color: P.cream.withValues(alpha: .7))),
              ]),
            ),
          ),
        ),
      );
}
