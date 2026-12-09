/// PK battles in a voice room: red against blue (components/rooms/usePk.ts and PkParts.tsx).
/// 1v1: the host on top, seat 1 fights for red and seat 2 for blue. Multiplayer: the owner's seat and the left pairs
/// are red, the partner seat and the right pairs are blue. Rules: by gifts (1 charm received = 1 score) or by votes
/// (each listener backs one side). The owner or an admin sets it up, starts it and can close it; the server runs the
/// timer and the scores, and everyone sees the same battle (/topic/voice-rooms/{id}/pk).
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';

const pkMinutes = [3, 5, 10, 15, 30, 60];
const pkRed = Color(0xFFFF4F7B), pkBlue = Color(0xFF3D9BFF);
const _redSoft = Color(0x29FF4F7B), _blueSoft = Color(0x293D9BFF);
Color pkSolid(String side) => side == 'red' ? pkRed : pkBlue;
Color pkSoft(String side) => side == 'red' ? _redSoft : _blueSoft;
String pkSideName(String side) => side == 'red' ? 'Red' : 'Blue';

const pkRedSeat = 1, pkBlueSeat = 2;

/// Which side a seat is on, or null. Seats 2+ come in pairs laid out two pairs per row.
String? pkSideOfSeat(String mode, int index) {
  if (mode == '1v1') return index == pkRedSeat ? 'red' : (index == pkBlueSeat ? 'blue' : null);
  if (index == 0) return 'red';
  if (index == 1) return 'blue';
  return ((index - 2) ~/ 2) % 2 == 0 ? 'red' : 'blue';
}

class Pk {
  final String mode, rule, phase;
  final int minutes, red, blue;

  /// The end time on this phone's clock.
  final int endsAt;
  final Map<String, Map<String, int>> backers;
  final String? myVote, winner;
  const Pk({
    required this.mode,
    required this.rule,
    required this.phase,
    required this.minutes,
    required this.red,
    required this.blue,
    required this.endsAt,
    required this.backers,
    this.myVote,
    this.winner,
  });
}

int _n(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

Map<String, int> _side(dynamic v) => {
  if (v is Map)
    for (final e in v.entries)
      if (e.value is num) '${e.key}': (e.value as num).toInt(),
};

const _ruleText = {'gifts': 'based on Charm received from gifts', 'votes': 'based on votes from the room (PK support)'};

class PkController extends ChangeNotifier {
  final RoomSession session;
  PkController(this.session);

  /// A finished battle you closed on your screen stays closed for this room until the app restarts.
  static final _hidden = <String, int>{};

  Map? _pk;
  int _version = -1, _reported = -1, _offset = 0;
  int now = DateTime.now().millisecondsSinceEpoch;
  String? _lastPhase;
  bool _seenOnce = false;

  /// Goes up each time the "RED VS BLUE" splash should play.
  int splash = 0;
  VoidCallback? _unsub;
  Timer? _tick;
  bool _disposed = false;

  String get _id => session.room.id;
  String get _path => '/api/v1/voice-rooms/${Uri.encodeComponent(_id)}/pk';

  void start() {
    Api.instance.call(_path, auth: true, forbiddenIsAccess: true).then((d) => _apply(d, false)).catchError((_) {});
    _unsub = Realtime.instance.subscribe('/topic/voice-rooms/$_id/pk', (body) {
      if (body is Map && '${body['roomId']}' == _id) _apply(body, true);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _unsub?.call();
    _tick?.cancel();
    super.dispose();
  }

  String _who(String? u) => u == null || u.isEmpty ? 'Someone' : (u == session.myId ? (session.person(u)?.name ?? 'You') : session.nameOf(u));

  void _apply(dynamic m, bool broadcast) {
    if (_disposed || m is! Map) return;
    final serverTime = m['serverTime'] is num ? _n(m['serverTime']) : DateTime.now().millisecondsSinceEpoch;
    _offset = serverTime - DateTime.now().millisecondsSinceEpoch;
    final version = _n(m['version']);
    final ev = m['event'] is Map ? m['event'] as Map : null;
    final report = broadcast && ev != null && version > _reported;
    if (report) _reported = version;
    if (version >= _version) {
      _version = version;
      _pk = m['pk'] is Map ? m['pk'] as Map : null;
    }
    final p = pk;
    // The splash plays when a PK goes live, or for someone who arrives in its first few seconds
    final phase = p?.phase;
    if (phase == 'live' && _lastPhase != 'live') {
      final startedAt = p!.endsAt - p.minutes * 60000;
      if (_seenOnce || DateTime.now().millisecondsSinceEpoch - startedAt <= 3000) splash++;
    }
    _lastPhase = phase;
    _seenOnce = true;
    _ticking();
    if (report) {
      final type = ev['type'];
      final by = _who(ev['actorId'] == null ? null : '${ev['actorId']}');
      final raw = m['pk'] is Map ? m['pk'] as Map : null;
      final key = 'pk:$version';
      if (type == 'SETUP' && raw != null) {
        session.addSystem(key, '$by set up a ${raw['mode'] == 'team' ? 'Multiplayer' : '1v1'} PK for ${_n(raw['minutes'])} min. Take a PK seat: red (left) or blue (right)!');
      } else if (type == 'STARTED' && raw != null) {
        session.addSystem(key, '$by has started a PK. The rule for this round is ${_ruleText[raw['rule'] == 'votes' ? 'votes' : 'gifts']}.');
      } else if (type == 'CLOSED') {
        session.addSystem(key, '$by closed the PK.');
      } else if (type == 'ENDED' && raw != null) {
        final red = _n(raw['red']), blue = _n(raw['blue']);
        final w = raw['winner'];
        session.addSystem(
          key,
          w == 'draw' ? "PK over: it's a draw at ${fmtIn(red)} each!" : 'PK over: ${w == 'red' ? 'Red' : 'Blue'} team wins ${fmtIn(max(red, blue))} to ${fmtIn(min(red, blue))}! 🏆',
        );
      } else if (type == 'FORFEITED' && raw != null) {
        session.addSystem(key, '$by left the PK seat. ${raw['winner'] == 'red' ? 'Red' : 'Blue'} wins by forfeit! 🏆');
      }
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _ticking() {
    final live = pk?.phase == 'live';
    if (live && _tick == null) {
      _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
        now = DateTime.now().millisecondsSinceEpoch;
        _notify();
      });
    } else if (!live) {
      _tick?.cancel();
      _tick = null;
    }
  }

  Pk? get pk {
    final p = _pk;
    if (p == null) return null;
    final phase = p['phase'] == 'live' || p['phase'] == 'done' ? p['phase'] as String : 'ready';
    if (phase == 'done' && _hidden[_id] == _version) return null;
    final b = p['backers'] is Map ? p['backers'] as Map : const {};
    final votes = p['votes'] is Map ? p['votes'] as Map : const {};
    final mine = votes[session.myId];
    final w = p['winner'];
    final endsAt = _n(p['endsAt']);
    return Pk(
      mode: p['mode'] == 'team' ? 'team' : '1v1',
      rule: p['rule'] == 'votes' ? 'votes' : 'gifts',
      phase: phase,
      minutes: p['minutes'] is num ? _n(p['minutes']) : 5,
      red: _n(p['red']),
      blue: _n(p['blue']),
      endsAt: endsAt == 0 ? 0 : endsAt - _offset,
      backers: {'red': _side(b['red']), 'blue': _side(b['blue'])},
      myVote: mine == 'red' || mine == 'blue' ? mine as String : null,
      winner: w == 'red' || w == 'blue' || w == 'draw' ? w as String : null,
    );
  }

  Future<String?> _call(String path, String method, [Map<String, dynamic>? body]) async {
    try {
      _apply(await Api.instance.call('$_path$path', method: method, auth: true, forbiddenIsAccess: true, body: body), false);
      return null;
    } on ApiError catch (e) {
      return e.message.isNotEmpty ? e.message : "That didn't work. Try again.";
    } catch (_) {
      return "That didn't work. Try again.";
    }
  }

  Future<String?> setup(String mode, String rule, int minutes) => _call('', 'PUT', {'mode': mode, 'rule': rule, 'minutes': minutes});
  Future<String?> begin() => _call('/start', 'POST');

  /// PK support: your one vote this round.
  Future<String?> vote(String side) async {
    final p = pk;
    if (p == null || p.phase != 'live' || p.rule != 'votes' || p.myVote != null) return null;
    return _call('/vote', 'POST', {'side': side});
  }

  /// Hide it here at once; the owner or an admin also closes it on the server for everyone.
  Future<String?> close() async {
    _hidden[_id] = _version;
    _notify();
    if (session.isStaff) return _call('', 'DELETE');
    return null;
  }

  void dismiss() {
    _hidden[_id] = _version;
    _notify();
  }
}

/* ---------------- Create PK ---------------- */

Future<void> openCreatePk(BuildContext context, PkController c) => openSheet<void>(
  context,
  title: '⚔️ Create PK',
  tall: true,
  builder: (ctx) => _CreatePk(c: c),
);

class _CreatePk extends StatefulWidget {
  final PkController c;
  const _CreatePk({required this.c});
  @override
  State<_CreatePk> createState() => _CreatePkState();
}

class _CreatePkState extends State<_CreatePk> {
  String mode = '1v1', rule = 'gifts';
  int minutes = 3;
  bool busy = false;

  Widget _option(bool on, VoidCallback onTap, Widget child) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: on ? pkRed.withValues(alpha: .12) : P.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: on ? pkRed : P.line),
      ),
      child: DefaultTextStyle.merge(style: TextStyle(color: on ? P.cream : P.cream.withValues(alpha: .7)), child: child),
    ),
  );

  Widget _label(String t) => Text(t.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5));

  Widget _modeCard(String m, IconData icon, Color color, String title, String sub) => _option(
    mode == m,
    () => setState(() => mode = m),
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      child: Column(children: [
        Icon(icon, size: 28, color: color),
        const SizedBox(height: 4),
        Text(title, style: body(13.5, weight: FontWeight.w800, color: mode == m ? P.cream : P.cream.withValues(alpha: .7))),
        const SizedBox(height: 2),
        Text(sub, textAlign: TextAlign.center, style: body(10.5, color: P.muted)),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('PK mode'),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _modeCard('1v1', LucideIcons.swords, pkRed, '1v1', 'Host on top, two fighters on the PK seats')),
          const SizedBox(width: 10),
          Expanded(child: _modeCard('team', LucideIcons.users, pkBlue, 'Multiplayer PK', 'Red half vs blue half')),
        ]),
        const SizedBox(height: 20),
        _label('PK rules'),
        const SizedBox(height: 2),
        Text(
          rule == 'gifts' ? 'Scoring based on charm from gifts: 1 charm = 1 score.' : 'PK support: everyone in the room gets one vote. Most votes wins.',
          style: body(11.5, color: P.muted),
        ),
        const SizedBox(height: 8),
        Row(children: [
          for (final (r, t) in [('gifts', '🎁 Based on gifts'), ('votes', '🙋 Based on votes')]) ...[
            if (r == 'votes') const SizedBox(width: 10),
            Expanded(
              child: _option(
                rule == r,
                () => setState(() => rule = r),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: Text(t, style: body(13, weight: FontWeight.w700, color: rule == r ? P.cream : P.cream.withValues(alpha: .7)))),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 20),
        _label('PK duration'),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.9,
          children: [
            for (final m in pkMinutes)
              _option(
                minutes == m,
                () => setState(() => minutes = m),
                Center(child: Text('$m min', style: body(13, weight: FontWeight.w700, color: minutes == m ? P.cream : P.cream.withValues(alpha: .7)))),
              ),
          ],
        ),
        const SizedBox(height: 24),
        GestureDetector(
          onTap: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  final err = await widget.c.setup(mode, rule, minutes);
                  if (!context.mounted) return;
                  if (err != null) showToast(context, err);
                  Navigator.pop(context);
                },
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [pkRed, pkBlue])),
            child: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text('Initiate PK', style: body(15, weight: FontWeight.w800, color: Colors.white)),
          ),
        ),
      ],
    ),
  );
}

/* ---------------- the PK bar ---------------- */

class _Trapezoid extends CustomClipper<Path> {
  const _Trapezoid();
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width * .88, s.height)
    ..lineTo(s.width * .12, s.height)
    ..close();
  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// The PK bar above the seats: scores, top supporters, the clock and the host's controls.
class PkPanel extends StatelessWidget {
  final PkController c;
  final void Function(String?) toast;
  const PkPanel({super.key, required this.c, required this.toast});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final pk = c.pk;
      if (pk == null) return const SizedBox.shrink();
      final s = c.session;
      final total = pk.red + pk.blue;
      final share = total == 0 ? .5 : pk.red / total;
      final left = max(0, ((pk.endsAt - c.now) / 1000).ceil());
      final clock = '${(left ~/ 60).toString().padLeft(2, '0')}:${(left % 60).toString().padLeft(2, '0')}';
      Widget tab(Widget child, {Color? color, Gradient? gradient, VoidCallback? onTap, double minWidth = 104}) => GestureDetector(
        onTap: onTap,
        child: ClipPath(
          clipper: const _Trapezoid(),
          child: Container(
            height: 32,
            constraints: BoxConstraints(minWidth: minWidth),
            padding: const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(color: color, gradient: gradient),
            child: Center(widthFactor: 1, child: child),
          ),
        ),
      );
      const blueTab = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3AA0C8), Color(0xFF1F6F96)]);
      final Widget middle = switch (pk.phase) {
        'ready' when s.isStaff => tab(
          Text('Start', style: body(14, weight: FontWeight.w800, color: Colors.white)),
          gradient: blueTab,
          onTap: () async => toast(await c.begin()),
        ),
        'ready' => tab(Text('Waiting…', style: body(11, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .8))), color: const Color(0xFF2A5A74)),
        'live' => tab(
          Text(clock, style: display(14, weight: FontWeight.w800, color: Colors.white).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          gradient: blueTab,
        ),
        _ => tab(
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(LucideIcons.trophy, size: 14, color: P.ink),
            const SizedBox(width: 4),
            Text(pk.winner == 'draw' ? 'Draw!' : '${pkSideName(pk.winner ?? 'red')} wins!', style: body(12, weight: FontWeight.w800, color: P.ink)),
          ]),
          color: P.gold,
          onTap: c.dismiss,
          minWidth: 120,
        ),
      };
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Score bar
            SizedBox(
              height: 28,
              child: LayoutBuilder(
                builder: (context, box) => TweenAnimationBuilder<double>(
                  tween: Tween(end: share.clamp(.08, .92)),
                  duration: const Duration(milliseconds: 650),
                  curve: Curves.easeOutBack,
                  builder: (context, f, _) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: P.fg(.1),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: P.fg(.1)),
                        ),
                        child: Row(children: [
                          Container(
                            width: box.maxWidth * f,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.only(left: 8),
                            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF2D6A), pkRed])),
                            child: Text(fmtIn(pk.red), maxLines: 1, style: body(13, weight: FontWeight.w800, color: Colors.white)),
                          ),
                          Expanded(
                            child: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 8),
                              decoration: const BoxDecoration(gradient: LinearGradient(colors: [pkBlue, Color(0xFF1F6FE0)])),
                              child: Text(fmtIn(pk.blue), maxLines: 1, style: body(13, weight: FontWeight.w800, color: Colors.white)),
                            ),
                          ),
                        ]),
                      ),
                      Positioned(
                        left: box.maxWidth * f - 10,
                        top: 4,
                        child: const Icon(LucideIcons.zap, size: 20, color: Color(0xFFFFD36E), shadows: [Shadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1))]),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // The grey panel under the bar: top supporters on each side, the Start / clock tab in the middle
            Transform.translate(
              offset: const Offset(0, -14),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 20, 12, 10),
                decoration: BoxDecoration(
                  color: P.fg(.13),
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
                  border: Border.all(color: P.fg(.05)),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [_Backers(pk: pk, side: 'red', s: s), _Backers(pk: pk, side: 'blue', s: s)],
                        ),
                        if (s.isStaff)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: GestureDetector(
                              onTap: () async => toast(await c.close()),
                              child: Container(
                                width: 32,
                                height: 24,
                                decoration: BoxDecoration(color: P.fg(.1), borderRadius: BorderRadius.circular(8)),
                                child: Icon(LucideIcons.power, size: 14, color: P.cream.withValues(alpha: .8)),
                              ),
                            ),
                          ),
                        // PK support: one vote each
                        if (pk.rule == 'votes' && pk.phase == 'live')
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(children: [
                              for (final side in const ['red', 'blue']) ...[
                                if (side == 'blue') const SizedBox(width: 8),
                                Expanded(
                                  child: Opacity(
                                    opacity: pk.myVote != null ? .6 : 1,
                                    child: GestureDetector(
                                      onTap: pk.myVote != null ? null : () async => toast(await c.vote(side)),
                                      child: Container(
                                        height: 32,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: pkSolid(side),
                                          borderRadius: BorderRadius.circular(99),
                                          border: pk.myVote == side ? Border.all(color: Colors.white, width: 2) : null,
                                        ),
                                        child: Text(
                                          pk.myVote == side ? '✓ You support ${pkSideName(side)}' : 'Support ${pkSideName(side)}',
                                          style: body(12.5, weight: FontWeight.w800, color: Colors.white),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ]),
                          ),
                      ],
                    ),
                    Positioned(left: 0, right: 0, top: -8, child: Center(child: middle)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Backers extends StatelessWidget {
  final Pk pk;
  final String side;
  final RoomSession s;
  const _Backers({required this.pk, required this.side, required this.s});

  @override
  Widget build(BuildContext context) {
    final top = pk.backers[side]!.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final color = pkSolid(side);
    final dots = [
      for (var i = 0; i < 3; i++)
        i < top.length
            ? Container(
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Avatar(url: s.person(top[i].key)?.avatarUrl, size: 20),
              )
            : Container(
                width: 23,
                height: 23,
                decoration: BoxDecoration(color: pkSoft(side), shape: BoxShape.circle, border: Border.all(color: color, width: 1.5)),
                child: Icon(LucideIcons.armchair, size: 12, color: Colors.white.withValues(alpha: .85)),
              ),
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, d) in (side == 'blue' ? dots.reversed.toList() : dots).indexed) ...[if (i > 0) const SizedBox(width: 4), d],
      ],
    );
  }
}

/// The little PK tag under a seat on a team.
class PkSeatTag extends StatelessWidget {
  final String side;
  const PkSeatTag({super.key, required this.side});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    decoration: BoxDecoration(color: pkSolid(side), borderRadius: BorderRadius.circular(99)),
    child: Text('PK', style: body(9, weight: FontWeight.w800, color: Colors.white, height: 14 / 9)),
  );
}

/// The take-a-PK-seat button beside the host in the 1v1 arena.
class PkJoinButton extends StatelessWidget {
  final String side;
  final bool disabled;
  final VoidCallback onTap;
  const PkJoinButton({super.key, required this.side, required this.disabled, required this.onTap});
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: disabled ? .45 : 1,
    child: GestureDetector(
      onTap: disabled ? null : onTap,
      child: Container(
        width: 58,
        height: 32,
        decoration: BoxDecoration(
          color: pkSolid(side),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: const Icon(LucideIcons.armchair, size: 16, color: Colors.white),
      ),
    ),
  );
}

/* ---------------- RED VS BLUE ---------------- */

/// The moment a PK starts: the two sides sweep in, VS slams down, a 3 · 2 · 1 countdown runs, then "PK START!" and it
/// clears by itself (about 5 s). Put it over the whole room screen.
class PkStartSplash extends StatefulWidget {
  final PkController c;
  const PkStartSplash({super.key, required this.c});
  @override
  State<PkStartSplash> createState() => _PkStartSplashState();
}

class _PkStartSplashState extends State<PkStartSplash> with SingleTickerProviderStateMixin {
  // 4.9 s of show plus 0.35 s to fade away
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 5250));
  late int _seen = widget.c.splash;

  @override
  void initState() {
    super.initState();
    widget.c.addListener(_changed);
  }

  void _changed() {
    if (widget.c.pk?.phase != 'live' && _a.isAnimating) {
      _a.stop();
      _a.value = 0;
      setState(() {});
    }
    if (widget.c.splash != _seen) {
      _seen = widget.c.splash;
      _a.forward(from: 0);
    }
  }

  @override
  void dispose() {
    widget.c.removeListener(_changed);
    _a.dispose();
    super.dispose();
  }

  static double _seg(double ms, double from, double dur) => ((ms - from) / dur).clamp(0.0, 1.0);

  /// x keyframes [-110%, 0, -3%, 0] at times [0, .7, .85, 1] over 550 ms, eased out.
  static double _sweep(double ms) {
    final t = Curves.easeOut.transform(_seg(ms, 0, 550));
    if (t < .7) return -1.1 + 1.1 * (t / .7);
    if (t < .85) return -.03 * ((t - .7) / .15);
    return -.03 + .03 * ((t - .85) / .15);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _a,
    builder: (context, _) {
      if (!_a.isAnimating) return const SizedBox.shrink();
      final ms = _a.value * 5250;
      final fade = ms < 4900 ? 1.0 : 1 - _seg(ms, 4900, 350);
      final size = MediaQuery.sizeOf(context);
      final w = size.width, h = size.height;
      final sx = _sweep(ms);
      final textIn = Curves.easeOut.transform(_seg(ms, 350, 300));
      final flash = ms < 500 ? 0.0 : (ms < 675 ? .85 * _seg(ms, 500, 175) : .85 * (1 - _seg(ms, 675, 175)));
      final ringT = Curves.easeOut.transform(_seg(ms, 550, 600));
      final ringO = ringT < .5 ? ringT * 2 : 2 - ringT * 2;
      // VS: scale [4, .85, 1.1, 1], rotate [-20, 6, -3, 0] at [0, .5, .75, 1] over 500 ms from 450 ms
      final vt = _seg(ms, 450, 500);
      double key(List<double> v) => vt < .5 ? v[0] + (v[1] - v[0]) * (vt / .5) : (vt < .75 ? v[1] + (v[2] - v[1]) * ((vt - .5) / .25) : v[2] + (v[3] - v[2]) * ((vt - .75) / .25));
      var vsScale = key([4, .85, 1.1, 1]);
      final vsRot = key([-20, 6, -3, 0]);
      final vsO = vt < .5 ? vt / .5 : 1.0;
      // then it throbs three times
      if (ms > 1000 && ms < 2500) vsScale *= 1 + .08 * sin(((ms - 1000) % 500) / 500 * pi);
      final sparkT = Curves.easeOut.transform(_seg(ms, 550, 600));
      final sparkO = sparkT < .5 ? sparkT * 2 : 2 - sparkT * 2;
      final count = ms < 1900 ? 3 : (ms < 2900 ? 2 : (ms < 3900 ? 1 : 0));
      final countStart = count == 3 ? 900.0 : (count == 2 ? 1900.0 : 2900.0);
      final ct = Curves.easeOut.transform(_seg(ms, countStart, 300));
      final goT = _seg(ms, 3900, 400);
      final goScale = goT < .5 ? .6 + .55 * (goT / .5) : 1.15 - .15 * ((goT - .5) / .5);
      final band = h * .4;
      final sideText = TextStyle(
        fontSize: 44,
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
        letterSpacing: -1,
        color: Colors.white,
        shadows: const [Shadow(color: Color(0x59000000), offset: Offset(0, 4))],
      );
      return IgnorePointer(
        child: Opacity(
          opacity: fade,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: .55 * _seg(ms, 0, 200)))),
              // red sweeps in from the left, blue from the right, meeting on a diagonal
              Positioned(
                top: h * .3,
                height: band,
                left: sx * w * .62,
                width: w * .62,
                child: ClipPath(
                  clipper: const _Slant(left: true),
                  child: Container(
                    decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFB0123F), pkRed])),
                    alignment: Alignment.centerLeft,
                    padding: EdgeInsets.only(left: w * .08),
                    child: Opacity(opacity: textIn, child: Transform.translate(offset: Offset(-30 * (1 - textIn), 0), child: Text('RED', style: sideText))),
                  ),
                ),
              ),
              Positioned(
                top: h * .3,
                height: band,
                right: sx * w * .62,
                width: w * .62,
                child: ClipPath(
                  clipper: const _Slant(left: false),
                  child: Container(
                    decoration: const BoxDecoration(gradient: LinearGradient(colors: [pkBlue, Color(0xFF0D4FC4)])),
                    alignment: Alignment.centerRight,
                    padding: EdgeInsets.only(right: w * .08),
                    child: Opacity(opacity: textIn, child: Transform.translate(offset: Offset(30 * (1 - textIn), 0), child: Text('BLUE', style: sideText))),
                  ),
                ),
              ),
              // impact flash
              Positioned.fill(child: ColoredBox(color: Colors.white.withValues(alpha: flash))),
              // shock ring
              Center(
                child: Opacity(
                  opacity: ringO.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: .2 + 2.2 * ringT,
                    child: Container(
                      width: 160,
                      height: 160,
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFFFFD36E), width: 4)),
                    ),
                  ),
                ),
              ),
              // sparks
              for (var i = 0; i < 14; i++)
                Center(
                  child: Transform.translate(
                    offset: Offset(cos(i / 14 * pi * 2) * 170 * sparkT, sin(i / 14 * pi * 2) * 170 * sparkT),
                    child: Transform.rotate(
                      angle: i / 14 * pi * 2,
                      child: Opacity(
                        opacity: sparkO.clamp(0.0, 1.0),
                        child: Container(width: 24, height: 6, decoration: BoxDecoration(color: const Color(0xFFFFE9A8), borderRadius: BorderRadius.circular(3))),
                      ),
                    ),
                  ),
                ),
              // VS slams down
              Center(
                child: Opacity(
                  opacity: vsO,
                  child: Transform.rotate(
                    angle: vsRot * pi / 180,
                    child: Transform.scale(
                      scale: vsScale,
                      child: Stack(alignment: Alignment.center, children: [
                        Icon(LucideIcons.zap, size: 112, color: const Color(0xFFFFD36E).withValues(alpha: .9), shadows: const [Shadow(color: Color(0xFFFFD36E), blurRadius: 18)]),
                        Text(
                          'VS',
                          style: TextStyle(
                            fontSize: 64,
                            height: 1,
                            fontWeight: FontWeight.w900,
                            fontStyle: FontStyle.italic,
                            color: Colors.white,
                            shadows: [Shadow(color: Color(0xF2FFD36E), blurRadius: 14), Shadow(color: P.goldShadow, offset: Offset(0, 5))],
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              // 3 · 2 · 1, then PK START!
              Positioned(
                left: 0,
                right: 0,
                top: h * .72,
                child: Center(
                  child: count > 0
                      ? Opacity(
                          opacity: ct,
                          child: Transform.scale(
                            scale: 1.8 - .8 * ct,
                            child: Container(
                              width: 64,
                              height: 64,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withValues(alpha: .45),
                                border: Border.all(color: const Color(0xFFFFD36E), width: 2),
                              ),
                              child: Text(
                                '$count',
                                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: Colors.white, shadows: [Shadow(color: Color(0xE6FFD36E), blurRadius: 12)]),
                              ),
                            ),
                          ),
                        )
                      : Opacity(
                          opacity: goT,
                          child: Transform.translate(
                            offset: Offset(0, 20 * (1 - goT)),
                            child: Transform.scale(
                              scale: goScale,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.cream, Color(0xFFF0B43A)]),
                                  boxShadow: const [BoxShadow(color: Color(0x99FFBE3C), blurRadius: 24, offset: Offset(0, 6))],
                                ),
                                child: const Text('PK START!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: .5, color: Color(0xFF5A1A00))),
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Slant extends CustomClipper<Path> {
  final bool left;
  const _Slant({required this.left});
  @override
  Path getClip(Size s) => left
      ? (Path()
          ..moveTo(0, 0)
          ..lineTo(s.width, 0)
          ..lineTo(s.width * .84, s.height)
          ..lineTo(0, s.height)
          ..close())
      : (Path()
          ..moveTo(s.width * .16, 0)
          ..lineTo(s.width, 0)
          ..lineTo(s.width, s.height)
          ..lineTo(0, s.height)
          ..close());
  @override
  bool shouldReclip(covariant _Slant old) => old.left != left;
}
