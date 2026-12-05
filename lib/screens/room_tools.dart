/// Room game tools (components/rooms/RoomTools.tsx), live for everyone in the room:
///  - Scoreboard: a small board on the room; the owner / admins add or take points (+/-) for anyone.
///  - Lottery: the owner / an admin draws 1 to 5 random winners from the whole room or only the seats; everyone sees
///    the names spin and land on the same winners (the server picks).
///  - Drawing: draw and guess. The drawer gets a secret word and draws; everyone else guesses. A right guess scores
///    on the scoreboard when it is on (guesser +10, drawer +5). The owner / an admin picks the round time (30 s to
///    5 min, 90 s at first) and can change it while a round runs.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/client.dart';
import '../realtime/stomp.dart';
import '../state/room_session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/kit.dart';
import 'chat_screen.dart' show showToast;

/* ---------------- data ---------------- */

class Stroke {
  final List<Offset> p;
  final Color c;
  final double w;
  final bool e;
  const Stroke(this.p, this.c, this.w, {this.e = false});

  static Stroke? read(dynamic raw) {
    if (raw is! Map) return null;
    final pts = <Offset>[
      for (final x in (raw['p'] ?? raw['points'] ?? const []) as List)
        if (x is List && x.length >= 2 && x[0] is num && x[1] is num) Offset((x[0] as num).toDouble(), (x[1] as num).toDouble()),
    ];
    return Stroke(pts, _hex(raw['c'] ?? raw['color']), ((raw['w'] ?? raw['width']) as num?)?.toDouble() ?? 5, e: raw['e'] == true || raw['eraser'] == true);
  }
}

Color _hex(dynamic v) {
  final s = (v is String ? v : '#ffffff').replaceFirst('#', '');
  final n = int.tryParse(s.length == 3 ? s.split('').map((c) => '$c$c').join() : s, radix: 16) ?? 0xffffff;
  return Color(0xFF000000 | n);
}

String _hexOf(Color c) => '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

String _id(dynamic v) => v == null ? '' : '$v';

class Lottery {
  final String id, pool;
  final List<String> candidates, winners;
  const Lottery(this.id, this.pool, this.candidates, this.winners);
  static Lottery? read(dynamic raw) {
    if (raw is! Map) return null;
    return Lottery(_id(raw['id']), '${raw['pool'] ?? 'ROOM'}', [for (final x in (raw['candidates'] ?? const []) as List) _id(x)], [for (final x in (raw['winners'] ?? const []) as List) _id(x)]);
  }
}

class Drawing {
  final int round, endsAt, letters;
  final int? seconds;
  final String drawerId, hint;
  final bool over;
  final List<String> guessed;
  final String? word;
  final List<Stroke> strokes;
  const Drawing({required this.round, required this.drawerId, required this.over, required this.endsAt, this.seconds, required this.hint, required this.letters, required this.guessed, this.word, required this.strokes});

  Drawing withWord(String? w) => Drawing(round: round, drawerId: drawerId, over: over, endsAt: endsAt, seconds: seconds, hint: hint, letters: letters, guessed: guessed, word: w, strokes: strokes);

  static Drawing? read(dynamic raw) {
    if (raw is! Map) return null;
    return Drawing(
      round: (raw['round'] as num?)?.toInt() ?? 0,
      drawerId: _id(raw['drawerId']),
      over: raw['over'] == true,
      endsAt: (raw['endsAt'] as num?)?.toInt() ?? 0,
      seconds: (raw['seconds'] as num?)?.toInt(),
      hint: '${raw['hint'] ?? ''}',
      letters: (raw['letters'] as num?)?.toInt() ?? 0,
      guessed: [for (final x in (raw['guessed'] ?? const []) as List) _id(x)],
      word: raw['word'] is String ? raw['word'] as String : null,
      strokes: [for (final x in (raw['strokes'] ?? const []) as List) ?Stroke.read(x)],
    );
  }
}

class Tools {
  final bool scoreOn;
  final String scoreTitle;
  final List<(String, int)> rows;
  final Drawing? drawing;
  final int roundSeconds;
  const Tools({required this.scoreOn, required this.scoreTitle, required this.rows, this.drawing, required this.roundSeconds});

  static Tools? read(dynamic raw) {
    if (raw is! Map || raw['scoreboard'] is! Map) return null;
    final sb = raw['scoreboard'] as Map;
    return Tools(
      scoreOn: sb['on'] == true,
      scoreTitle: '${sb['title'] ?? 'Scoreboard'}',
      rows: [
        for (final r in (sb['rows'] ?? const []) as List)
          if (r is Map) (_id(r['userId']), (r['points'] as num?)?.toInt() ?? 0),
      ],
      drawing: Drawing.read(raw['drawing']),
      roundSeconds: (raw['roundSeconds'] as num?)?.toInt() ?? 90,
    );
  }
}

class Guess {
  final int id;
  final String userId, text;
  final bool close, right;
  const Guess(this.id, this.userId, this.text, {this.close = false, this.right = false});
}

const drawTimes = [30, 60, 90, 120, 180, 300];
String timeText(int s) => s < 60 ? '${s}s' : (s % 60 != 0 ? '${s ~/ 60}m ${s % 60}s' : '${s ~/ 60} min');

/* ---------------- the controller: live state for the room ---------------- */

/// Opens a tool's sheet from the room menu.
class RoomToolsController extends ChangeNotifier {
  final RoomSession session;
  RoomToolsController(this.session);

  Tools? tools;
  Lottery? draw;
  final List<Guess> guesses = [];
  (int, Stroke)? incoming;
  int _seq = 0;
  VoidCallback? _unsub;
  BuildContext? _ctx;
  bool _disposed = false;

  String get roomId => session.room.id;
  String get me => session.myId;
  String _base() => '/api/v1/voice-rooms/${Uri.encodeComponent(roomId)}/tools';
  Future<dynamic> call(String path, {String method = 'POST', Object? body}) => Api.instance.call('${_base()}$path', method: method, auth: true, body: body);

  void start(BuildContext context) {
    _ctx = context;
    load();
    _unsub = Realtime.instance.subscribe('/topic/voice-rooms/${Uri.encodeComponent(roomId)}/tools', _onEvent);
  }

  Future<void> load() async {
    try {
      final t = Tools.read(await call('', method: 'GET'));
      if (t != null) _set(t);
    } catch (_) {}
  }

  void _set(Tools t) {
    // The secret word only comes to the drawer: keep it while the round is the same
    final old = tools?.drawing;
    final d = t.drawing;
    tools = d != null && d.word == null && old?.round == d.round
        ? Tools(scoreOn: t.scoreOn, scoreTitle: t.scoreTitle, rows: t.rows, drawing: d.withWord(old?.word), roundSeconds: t.roundSeconds)
        : t;
    _notify();
  }

  void _toast(String s) {
    final c = _ctx;
    if (c != null && c.mounted) showToast(c, s);
  }

  void _onEvent(dynamic body) {
    if (body is! Map) return;
    final type = body['type'];
    if (type == 'STROKE') {
      final st = Stroke.read(body['stroke']);
      if (st != null) {
        incoming = ((body['round'] as num?)?.toInt() ?? 0, st);
        _notify();
      }
      return;
    }
    if (Tools.read(body['state']) case final t?) _set(t);
    if (type == 'LOTTERY') {
      draw = Lottery.read(body['lottery']);
      _notify();
    }
    if (type == 'DRAW_START') {
      guesses.clear();
      // The drawer fetches the secret word
      if (_id(body['drawerId']) == me) load();
      _notify();
    }
    if (type == 'DRAW_WORD' && tools?.drawing?.drawerId == me) load();
    if (type == 'GUESS' && body['userId'] != null && body['text'] != null) {
      guesses.add(Guess(++_seq, _id(body['userId']), '${body['text']}', close: body['close'] == true));
      _trim();
    }
    if (type == 'GUESSED' && body['userId'] != null) {
      guesses.add(Guess(++_seq, _id(body['userId']), '', right: true));
      _trim();
    }
    if (type == 'DRAW_TIME' && body['seconds'] is num && _id(body['by']) != me) _toast('⏱️ Drawing round ka time ab ${timeText((body['seconds'] as num).toInt())}');
    if (type == 'DRAW_END' && body['word'] != null) {
      final w = body['word'];
      _toast(body['why'] == 'TIME_UP' ? '⏰ Time up! Word tha: $w' : body['why'] == 'ALL_GUESSED' ? '🎉 Sabne guess kar liya: $w' : 'Round khatam: $w');
    }
  }

  void _trim() {
    while (guesses.length > 30) {
      guesses.removeAt(0);
    }
    _notify();
  }

  /// Runs a tools call: new state from the answer, a toast on success or with the server's reason.
  Future<bool> run(Future<dynamic> f, [String? ok]) async {
    try {
      final r = await f;
      if (Tools.read(r) case final t?) _set(t);
      if (ok != null) _toast(ok);
      return true;
    } catch (e) {
      _toast(e is ApiError && e.message.isNotEmpty ? e.message : "That didn't work.");
      return false;
    }
  }

  void clearDraw() {
    draw = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _unsub?.call();
    super.dispose();
  }

  /* ---- sheets opened from the room menu ---- */

  void openScoreboard(BuildContext context) => openSheet<void>(context, title: tools?.scoreTitle ?? 'Scoreboard', tall: true, builder: (_) => _ScoreSheet(c: this));
  void openLottery(BuildContext context) => openSheet<void>(context, title: '🎰 Lottery', builder: (_) => _LotterySheet(c: this));
  void openDrawing(BuildContext context) => openSheet<void>(context, title: '✏️ Drawing: kaun banayega?', tall: true, builder: (_) => _DrawStartSheet(c: this));

  /// Everyone in the room now, you included.
  List<String> get members => {...session.online, me}.toList();
}

Widget _face(RoomSession s, String uid, double size) => Avatar(url: s.person(uid)?.avatarUrl, size: size);

/* ---------------- what shows on the room ---------------- */

/// Mounted once in the room screen's stack.
class RoomToolsLayer extends StatelessWidget {
  final RoomToolsController c;
  const RoomToolsLayer({super.key, required this.c});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final t = c.tools;
          return Stack(children: [
            if (t != null && t.scoreOn) _ScoreWidget(c: c),
            if (t?.drawing case final d?) _DrawingBoard(key: ValueKey('draw${d.round}'), c: c),
            if (c.draw case final l?) Positioned.fill(child: _LotteryDraw(key: ValueKey(l.id), c: c, l: l)),
          ]);
        },
      );
}

/* ---------------- scoreboard ---------------- */

class _ScoreWidget extends StatefulWidget {
  final RoomToolsController c;
  const _ScoreWidget({required this.c});
  @override
  State<_ScoreWidget> createState() => _ScoreWidgetState();
}

class _ScoreWidgetState extends State<_ScoreWidget> {
  bool _small = false;
  Offset _at = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final t = c.tools!;
    final rows = t.rows.take(_small ? 1 : 3).toList();
    return Positioned(
      left: 8 + _at.dx,
      top: MediaQuery.paddingOf(context).top + 108 + _at.dy,
      width: 148,
      child: GestureDetector(
        onPanUpdate: (d) => setState(() => _at += d.delta),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .4))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            GestureDetector(
              onTap: () => setState(() => _small = !_small),
              child: Row(children: [
                const Icon(LucideIcons.trophy, size: 14, color: P.gold),
                const SizedBox(width: 4),
                Expanded(child: Text(t.scoreTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w800, color: P.gold))),
              ]),
            ),
            const SizedBox(height: 4),
            if (rows.isEmpty)
              Text('Abhi koi points nahi', style: body(10.5, color: P.cream.withValues(alpha: .6)))
            else
              for (final (i, r) in rows.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(children: [
                    SizedBox(width: 12, child: Text('${i + 1}', style: body(11, color: P.cream.withValues(alpha: .6)))),
                    _face(c.session, r.$1, 16),
                    const SizedBox(width: 6),
                    Expanded(child: Text(c.session.nameOf(r.$1), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11))),
                    Text('${r.$2}', style: body(11, weight: FontWeight.w800, color: r.$2 < 0 ? P.coral : P.gold)),
                  ]),
                ),
            const SizedBox(height: 4),
            GestureDetector(
              onTap: () => c.openScoreboard(context),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 2),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                child: Text('Poora board', style: body(10.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .85))),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ScoreSheet extends StatefulWidget {
  final RoomToolsController c;
  const _ScoreSheet({required this.c});
  @override
  State<_ScoreSheet> createState() => _ScoreSheetState();
}

class _ScoreSheetState extends State<_ScoreSheet> {
  int _step = 1;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.c,
        builder: (context, _) {
          final c = widget.c;
          final canEdit = c.session.isStaff;
          final score = {for (final r in c.tools?.rows ?? const <(String, int)>[]) r.$1: r.$2};
          final ids = {...c.members, ...score.keys}.toList()..sort((a, b) => (score[b] ?? 0).compareTo(score[a] ?? 0));
          final on = c.tools?.scoreOn ?? false;
          void add(String uid, int d) => c.run(c.call('/scoreboard/points', body: {'userId': int.tryParse(uid) ?? uid, 'delta': d}));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), shrinkWrap: true, children: [
            if (canEdit)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  _Chip(label: on ? 'Hide board' : 'Show board', active: !on, onTap: () => c.run(c.call('/scoreboard', method: 'PUT', body: {'on': !on}), on ? 'Scoreboard hidden' : 'Scoreboard on')),
                  Text('Step:', style: body(12, color: P.cream.withValues(alpha: .7))),
                  for (final n in const [1, 5, 10, 50]) _Chip(label: '$n', active: _step == n, onTap: () => setState(() => _step = n)),
                  GestureDetector(
                    onTap: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (d) => AlertDialog(
                          backgroundColor: P.surface,
                          content: Text('Sabke points 0 kar dein?', style: body(14)),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Nahi')),
                            TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Haan')),
                          ],
                        ),
                      );
                      if (ok == true) c.run(c.call('/scoreboard/reset'), 'Points reset');
                    },
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: P.coral.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(LucideIcons.refreshCw, size: 14, color: P.coral),
                        const SizedBox(width: 4),
                        Text('Reset', style: body(12, weight: FontWeight.w700, color: P.coral)),
                      ]),
                    ),
                  ),
                ]),
              ),
            if (ids.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text('Room mein abhi koi nahi.', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .6)))),
            for (final (i, uid) in ids.indexed)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  SizedBox(width: 20, child: Text('${i + 1}', textAlign: TextAlign.center, style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .5)))),
                  const SizedBox(width: 8),
                  _face(c.session, uid, 34),
                  const SizedBox(width: 10),
                  Expanded(child: Text(c.session.nameOf(uid), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, weight: FontWeight.w600))),
                  if (canEdit) _Round(icon: LucideIcons.minus, bg: P.coral.withValues(alpha: .2), fg: P.coral, onTap: () => add(uid, -_step)),
                  SizedBox(width: 48, child: Text('${score[uid] ?? 0}', textAlign: TextAlign.center, style: display(16, color: (score[uid] ?? 0) < 0 ? P.coral : P.gold))),
                  if (canEdit) _Round(icon: LucideIcons.plus, bg: const Color(0x402EA44F), fg: const Color(0xFF7DFF9A), onTap: () => add(uid, _step)),
                ]),
              ),
          ]);
        },
      );
}

class _Chip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _Chip({required this.label, required this.active, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 32,
          constraints: const BoxConstraints(minWidth: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: active ? P.gold : Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
          child: Text(label, style: body(12, weight: FontWeight.w800, color: active ? P.ink : P.cream)),
        ),
      );
}

class _Round extends StatelessWidget {
  final IconData icon;
  final Color bg, fg;
  final VoidCallback onTap;
  const _Round({required this.icon, required this.bg, required this.fg, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(width: 32, height: 32, decoration: BoxDecoration(color: bg, shape: BoxShape.circle), child: Icon(icon, size: 16, color: fg)),
      );
}

/* ---------------- lottery ---------------- */

class _LotterySheet extends StatefulWidget {
  final RoomToolsController c;
  const _LotterySheet({required this.c});
  @override
  State<_LotterySheet> createState() => _LotterySheetState();
}

class _LotterySheetState extends State<_LotterySheet> {
  String _pool = 'ROOM';
  int _count = 1;
  bool _me = false, _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    final ok = await widget.c.run(widget.c.call('/lottery', body: {'pool': _pool, 'count': _count, 'includeMe': _me}));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('Kisme se chunna hai?', style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7))),
          const SizedBox(height: 6),
          Row(children: [
            for (final p in const ['ROOM', 'SEATS']) ...[
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _pool = p),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _pool == p ? P.gold.withValues(alpha: .15) : Colors.white.withValues(alpha: .05),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _pool == p ? P.gold : Colors.white.withValues(alpha: .1), width: 2),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p == 'ROOM' ? '🏠' : '🪑', style: const TextStyle(fontSize: 20)),
                      Text(p == 'ROOM' ? 'Poora room' : 'Sirf seats', style: body(13.5, weight: FontWeight.w800)),
                      Text(p == 'ROOM' ? 'Room mein sab log' : 'Jo mic seat pe baithe hain', style: body(11, color: P.cream.withValues(alpha: .6))),
                    ]),
                  ),
                ),
              ),
              if (p == 'ROOM') const SizedBox(width: 8),
            ],
          ]),
          const SizedBox(height: 16),
          Text('Kitne winners?', style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7))),
          const SizedBox(height: 6),
          Row(children: [
            for (final n in const [1, 2, 3, 4, 5]) ...[
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _count = n),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _count == n ? P.gold : Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                    child: Text('$n', style: body(14, weight: FontWeight.w800, color: _count == n ? P.ink : P.cream)),
                  ),
                ),
              ),
              if (n < 5) const SizedBox(width: 8),
            ],
          ]),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => setState(() => _me = !_me),
            child: Row(children: [
              Icon(_me ? LucideIcons.squareCheck : LucideIcons.square, size: 18, color: P.gold),
              const SizedBox(width: 8),
              Text('Mujhe bhi shaamil karo', style: body(12.5, color: P.cream.withValues(alpha: .8))),
            ]),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _busy ? null : _go,
            child: Opacity(
              opacity: _busy ? .6 : 1,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A8), Color(0xFFE7A93A)])),
                child: Text(_busy ? 'Chun rahe hain…' : '🎰 Lottery chalao', style: display(15, weight: FontWeight.w900, color: const Color(0xFF5A1A00))),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(child: Text('Server random chunta hai. Room mein sabko same winner dikhega.', textAlign: TextAlign.center, style: body(11, color: P.cream.withValues(alpha: .55)))),
        ]),
      );
}

/// Everyone: names spin on a reel, slow down, and land on the winners.
class _LotteryDraw extends StatefulWidget {
  final RoomToolsController c;
  final Lottery l;
  const _LotteryDraw({super.key, required this.c, required this.l});
  @override
  State<_LotteryDraw> createState() => _LotteryDrawState();
}

class _LotteryDrawState extends State<_LotteryDraw> {
  int _i = 0;
  bool _done = false;
  Timer? _t;
  double _delay = 60;

  @override
  void initState() {
    super.initState();
    _t = Timer(Duration(milliseconds: _delay.round()), _tick);
  }

  void _tick() {
    if (!mounted) return;
    setState(() => _i++);
    _delay *= 1.12;
    if (_delay < 420) {
      _t = Timer(Duration(milliseconds: _delay.round()), _tick);
    } else {
      setState(() => _done = true);
      HapticFeedback.mediumImpact();
      _t = Timer(const Duration(seconds: 6), widget.c.clearDraw);
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final s = widget.c.session;
    final pool = l.candidates.isNotEmpty ? l.candidates : l.winners;
    final spinning = pool.isEmpty ? '' : pool[_i % pool.length];
    return ColoredBox(
      color: Colors.black.withValues(alpha: .65),
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .8, end: 1),
          duration: const Duration(milliseconds: 300),
          builder: (context, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            width: 300,
            margin: const EdgeInsets.symmetric(horizontal: 24),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A1D5C), Color(0xFF140B22)]),
              border: Border.all(color: P.gold.withValues(alpha: .6), width: 2),
            ),
            child: Stack(children: [
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text('🎰 Lottery', style: display(18, weight: FontWeight.w900, color: P.gold)),
                Text('${l.pool == 'SEATS' ? 'Seats' : 'Poora room'} · ${pool.length} log', style: body(11.5, color: P.cream.withValues(alpha: .6))),
                const SizedBox(height: 14),
                if (!_done) ...[
                  _face(s, spinning, 72),
                  const SizedBox(height: 8),
                  Text(s.nameOf(spinning), style: display(17, color: Colors.white)),
                ] else ...[
                  Text(l.winners.length > 1 ? 'Winners 🎉' : 'Winner 🎉', style: body(13, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8))),
                  const SizedBox(height: 8),
                  Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 8, children: [
                    for (final (k, w) in l.winners.indexed)
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: Duration(milliseconds: 500 + k * 150),
                        curve: Curves.elasticOut,
                        builder: (context, v, child) => Transform.rotate(angle: (1 - v) * -20 * pi / 180, child: Transform.scale(scale: v, child: child)),
                        child: SizedBox(
                          width: 80,
                          child: Column(children: [
                            Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.gold, width: 2), boxShadow: [BoxShadow(color: P.gold.withValues(alpha: .7), blurRadius: 20)]),
                              child: _face(s, w, 56),
                            ),
                            const SizedBox(height: 4),
                            Text(s.nameOf(w), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w800, color: P.gold)),
                          ]),
                        ),
                      ),
                  ]),
                ],
              ]),
              Positioned(
                right: -8,
                top: -8,
                child: GestureDetector(
                  onTap: widget.c.clearDraw,
                  child: Container(width: 32, height: 32, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), shape: BoxShape.circle), child: const Icon(LucideIcons.x, size: 16, color: P.cream)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/* ---------------- drawing ---------------- */

class _DrawStartSheet extends StatefulWidget {
  final RoomToolsController c;
  const _DrawStartSheet({required this.c});
  @override
  State<_DrawStartSheet> createState() => _DrawStartSheetState();
}

class _DrawStartSheetState extends State<_DrawStartSheet> {
  late int _seconds = widget.c.tools?.roundSeconds ?? 90;

  Future<void> _start(String uid) async {
    if (await widget.c.run(widget.c.call('/drawing/start', body: {'drawerId': int.tryParse(uid) ?? uid, 'seconds': _seconds}), '✏️ Drawing round shuru')) {
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), shrinkWrap: true, children: [
      Text('Jise chunoge use ek secret word milega. Woh draw karega, baaki ${timeText(_seconds)} mein guess karenge. Scoreboard on ho to sahi guess pe +10, drawer ko +5.',
          style: body(12, color: P.cream.withValues(alpha: .65), height: 1.35)),
      const SizedBox(height: 12),
      Text('⏱️ Round ka time', style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8))),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [for (final s in drawTimes) _Chip(label: timeText(s), active: _seconds == s, onTap: () => setState(() => _seconds = s))]),
      const SizedBox(height: 12),
      for (final uid in c.members)
        GestureDetector(
          onTap: () => _start(uid),
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              _face(c.session, uid, 34),
              const SizedBox(width: 10),
              Expanded(child: Text(c.session.nameOf(uid), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, weight: FontWeight.w600))),
              const Icon(LucideIcons.paintbrush, size: 16, color: P.gold),
            ]),
          ),
        ),
    ]);
  }
}

const _colors = [Color(0xFFFFFFFF), Color(0xFF111111), Color(0xFFFF4D5E), Color(0xFFFFB020), Color(0xFFFFE14D), Color(0xFF3DDC97), Color(0xFF3D9BFF), Color(0xFFA46BFF), Color(0xFFFF7AB8), Color(0xFF8B5A2B)];

class _DrawingBoard extends StatefulWidget {
  final RoomToolsController c;
  const _DrawingBoard({super.key, required this.c});
  @override
  State<_DrawingBoard> createState() => _DrawingBoardState();
}

class _DrawingBoardState extends State<_DrawingBoard> {
  Color _color = Colors.white;
  double _width = 5;
  bool _eraser = false, _min = false, _timeOpen = false;
  final _guess = TextEditingController();
  final List<Stroke> _strokes = [];
  List<Offset>? _cur;
  Timer? _tick;
  int _serverStrokes = -1;
  Object? _lastIncoming;
  Offset _at = Offset.zero;

  RoomToolsController get c => widget.c;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !(c.tools?.drawing?.over ?? true)) setState(() {});
    });
    c.addListener(_sync);
    _sync();
  }

  /// The board from the server (a new round, a clear, or joining late), and live strokes from the drawer.
  void _sync() {
    final d = c.tools?.drawing;
    if (d == null) return;
    if (d.strokes.length != _serverStrokes) {
      _serverStrokes = d.strokes.length;
      _strokes
        ..clear()
        ..addAll(d.strokes);
    }
    final inc = c.incoming;
    if (inc != null && !identical(inc, _lastIncoming) && inc.$1 == d.round && d.drawerId != c.me) {
      _lastIncoming = inc;
      _strokes.add(inc.$2);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    c.removeListener(_sync);
    _guess.dispose();
    super.dispose();
  }

  Offset _norm(Offset local, Size size) => Offset((local.dx / size.width).clamp(0, 1), (local.dy / size.height).clamp(0, 1));

  void _up() {
    final pts = _cur;
    _cur = null;
    if (pts == null || pts.isEmpty) return;
    final st = Stroke(pts.take(400).toList(), _color, _width, e: _eraser);
    setState(() => _strokes.add(st));
    c.call('/drawing/stroke', body: {
      'points': [for (final p in st.p) [p.dx, p.dy]],
      'color': _hexOf(st.c),
      'width': st.w,
      'eraser': _eraser,
    }).catchError((_) => null);
  }

  Future<void> _sendGuess() async {
    final g = _guess.text.trim();
    if (g.isEmpty) return;
    _guess.clear();
    try {
      final r = await c.call('/drawing/guess', body: {'text': g});
      if (r is Map && r['correct'] == true) HapticFeedback.lightImpact();
    } catch (e) {
      _guess.text = g;
      c.run(Future<dynamic>.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = c.tools?.drawing;
    if (d == null) return const SizedBox.shrink();
    final drawer = d.drawerId == c.me;
    final mod = c.session.isStaff;
    final iGuessed = d.guessed.contains(c.me);
    final left = max(0, ((d.endsAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil());
    final top = MediaQuery.paddingOf(context).top + 60;
    final head = Row(children: [
      const Icon(LucideIcons.paintbrush, size: 16, color: P.gold),
      const SizedBox(width: 8),
      Expanded(
        child: Text.rich(
          d.over
              ? TextSpan(children: [const TextSpan(text: 'Word tha: '), TextSpan(text: d.word ?? '', style: const TextStyle(color: P.gold, fontWeight: FontWeight.w800))])
              : drawer
                  ? TextSpan(children: [const TextSpan(text: 'Draw karo: '), TextSpan(text: d.word ?? '…', style: const TextStyle(color: P.gold, fontWeight: FontWeight.w800))])
                  : TextSpan(children: [
                      TextSpan(text: '${c.session.nameOf(d.drawerId)} draw kar rahe hain · '),
                      TextSpan(text: d.hint, style: const TextStyle(color: P.gold, fontFamily: 'monospace', letterSpacing: 3)),
                    ]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: body(12, weight: FontWeight.w700),
        ),
      ),
      if (!d.over)
        GestureDetector(
          onTap: mod ? () => setState(() => _timeOpen = !_timeOpen) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: left <= 10 ? P.coral : Colors.white.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(99),
              border: mod ? Border.all(color: P.gold.withValues(alpha: .5)) : null,
            ),
            child: Text('${mod ? '⏱️ ' : ''}${left}s', style: body(11, weight: FontWeight.w700, color: left <= 10 ? Colors.white : P.cream)),
          ),
        ),
      const SizedBox(width: 6),
      GestureDetector(
        onTap: () => setState(() => _min = !_min),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
          child: Text(_min ? '▢' : '–', style: body(11, weight: FontWeight.w700)),
        ),
      ),
    ]);

    final panel = Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xF216101F),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: P.gold.withValues(alpha: .4)),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 30)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _min ? GestureDetector(onPanUpdate: (e) => setState(() => _at += e.delta), child: head) : head,
        if (_timeOpen && mod && !d.over)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Ab se kitna time? (agle rounds bhi itne ke)', style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7))),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final s in drawTimes)
                  _Chip(
                    label: timeText(s),
                    active: d.seconds == s,
                    onTap: () {
                      setState(() => _timeOpen = false);
                      c.run(c.call('/drawing/time', body: {'seconds': s}), '⏱️ Time ${timeText(s)} set');
                    },
                  ),
              ]),
            ]),
          ),
        if (!_min) ...[
          const SizedBox(height: 8),
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: LayoutBuilder(builder: (context, box) {
                final size = box.biggest;
                final canDraw = drawer && !d.over;
                return GestureDetector(
                  onPanStart: canDraw ? (e) => setState(() => _cur = [_norm(e.localPosition, size)]) : null,
                  onPanUpdate: canDraw
                      ? (e) {
                          final cur = _cur;
                          if (cur == null) return;
                          final p = _norm(e.localPosition, size);
                          if ((p - cur.last).distance < .004) return;
                          setState(() => cur.add(p));
                        }
                      : null,
                  onPanEnd: canDraw ? (_) => _up() : null,
                  onPanCancel: canDraw ? _up : null,
                  child: Stack(children: [
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(color: const Color(0xFF241A33), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                        child: CustomPaint(painter: _Board([..._strokes, if (_cur case final p?) Stroke(p, _color, _width, e: _eraser)])),
                      ),
                    ),
                    if (d.guessed.isNotEmpty)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xCC2EA44F), borderRadius: BorderRadius.circular(99)),
                          child: Text('✓ ${d.guessed.length} ne guess kiya', style: body(10.5, weight: FontWeight.w700, color: Colors.white)),
                        ),
                      ),
                  ]),
                );
              }),
            ),
          ),
          if (drawer && !d.over) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final col in _colors)
                GestureDetector(
                  onTap: () => setState(() {
                    _color = col;
                    _eraser = false;
                  }),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(color: col, shape: BoxShape.circle, border: Border.all(color: _color == col && !_eraser ? P.gold : Colors.white24, width: 2)),
                  ),
                ),
              _Round(icon: LucideIcons.eraser, bg: _eraser ? P.gold : Colors.white.withValues(alpha: .1), fg: _eraser ? P.ink : P.cream, onTap: () => setState(() => _eraser = !_eraser)),
              SizedBox(
                width: 100,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7), overlayShape: SliderComponentShape.noOverlay),
                  child: Slider(value: _width, min: 2, max: 24, activeColor: P.gold, onChanged: (v) => setState(() => _width = v)),
                ),
              ),
              _Round(icon: LucideIcons.trash2, bg: Colors.white.withValues(alpha: .1), fg: P.cream, onTap: () => c.run(c.call('/drawing/clear'))),
              if (_strokes.isEmpty) _Chip(label: 'Naya word', active: false, onTap: () => c.run(c.call('/drawing/word'))),
            ]),
          ],
          if (!drawer && !d.over) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: TextField(
                    controller: _guess,
                    enabled: !iGuessed,
                    maxLength: 40,
                    onSubmitted: (_) => _sendGuess(),
                    style: body(13),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: iGuessed ? '✓ Aapne sahi guess kiya!' : 'Guess likho…',
                      hintStyle: body(13, color: P.cream.withValues(alpha: .45)),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: .1),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide.none),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: iGuessed ? null : _sendGuess,
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: P.gold.withValues(alpha: iGuessed ? .5 : 1), borderRadius: BorderRadius.circular(99)),
                  child: Text('Guess', style: body(13, weight: FontWeight.w800, color: P.ink)),
                ),
              ),
            ]),
          ],
          if (c.guesses.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 64),
              child: ListView(
                reverse: true,
                padding: const EdgeInsets.only(top: 8),
                shrinkWrap: true,
                children: [
                  for (final g in c.guesses.reversed)
                    Text(
                      g.right ? '✓ ${c.session.nameOf(g.userId)} ne sahi guess kiya!' : '${c.session.nameOf(g.userId)}: ${g.text}${g.close ? ' (bahut paas!)' : ''}',
                      style: body(11.5, weight: g.right ? FontWeight.w700 : FontWeight.w400, color: g.right ? const Color(0xFF7DFF9A) : P.cream.withValues(alpha: .75)),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
            if (!d.over && (drawer || mod)) _Chip(label: 'Round khatam', active: false, onTap: () => c.run(c.call('/drawing/end'))),
            if (d.over && mod) _Chip(label: 'Agla round', active: true, onTap: () => c.openDrawing(context)),
            if (mod)
              GestureDetector(
                onTap: () => c.run(c.call('/drawing/close')),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: P.coral.withValues(alpha: .2), borderRadius: BorderRadius.circular(99)),
                  child: Text('Band karo', style: body(11.5, weight: FontWeight.w700, color: P.coral)),
                ),
              ),
          ]),
        ],
      ]),
    );

    return Positioned(
      left: 8 + (_min ? _at.dx : 0),
      right: _min ? null : 8,
      width: _min ? 180 : null,
      top: top + (_min ? _at.dy : 0),
      child: Material(type: MaterialType.transparency, child: panel),
    );
  }
}

class _Board extends CustomPainter {
  final List<Stroke> strokes;
  _Board(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(Offset.zero & size, Paint());
    for (final st in strokes) {
      if (st.p.isEmpty) continue;
      final paint = Paint()
        ..color = st.e ? Colors.transparent : st.c
        ..blendMode = st.e ? BlendMode.clear : BlendMode.srcOver
        ..strokeWidth = st.w * size.width / 320
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(st.p.first.dx * size.width, st.p.first.dy * size.height);
      for (final p in st.p.skip(1)) {
        path.lineTo(p.dx * size.width, p.dy * size.height);
      }
      if (st.p.length == 1) path.lineTo(st.p.first.dx * size.width + .1, st.p.first.dy * size.height);
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Board old) => true;
}
