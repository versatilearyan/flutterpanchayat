/// Chess (components/games/ChessHub.tsx, ChessScreen.tsx and useChessSocket.ts): "Chess Chaupal", a lobby of live
/// chess rooms (watch, queue, winner stays on), create a room, join with a code, and a quick 1-on-1 match.
/// Moves are checked on the chess server; the board here only shows the legal squares.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:chess/chess.dart' as ch;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:panchayat/core/config/config.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast, confirmDialog;

const _bg = BoxDecoration(
  gradient: RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [Color(0xFF4A1626), Color(0xFF2A1430), Color(0xFF141018)], stops: [0, .42, 1]),
);

/* ---------------- the socket ---------------- */

/// One WebSocket to the chess server while a chess screen is open. Reconnects after 1 s, 2 s, 4 s, 8 s, then every
/// 10 s. [restart] drops the connection and opens a new one; closing the screen closes it (the server counts that as
/// leaving the game).
class ChessSocket extends ChangeNotifier {
  WebSocketChannel? _ch;
  StreamSubscription<dynamic>? _sub;
  Timer? _retry;
  int _attempt = 0, failed = 0;
  bool connected = false, _stopped = false;
  void Function(String type, dynamic payload)? onMessage;
  VoidCallback? onOpen;

  ChessSocket() {
    _connect();
  }

  Future<void> _connect() async {
    if (_stopped) return;
    final WebSocketChannel c;
    try {
      c = WebSocketChannel.connect(Uri.parse(chessWsUrl));
      _ch = c;
      await c.ready;
    } catch (_) {
      _closed(null);
      return;
    }
    if (_stopped || _ch != c) {
      c.sink.close();
      return;
    }
    _attempt = 0;
    failed = 0;
    connected = true;
    _sub = c.stream.listen((data) {
      try {
        final m = jsonDecode('$data');
        if (m is Map && m['type'] is String) onMessage?.call(m['type'] as String, m['payload']);
      } catch (_) {}
    }, onDone: () => _closed(c), onError: (_) => _closed(c));
    notifyListeners();
    onOpen?.call();
  }

  void _closed(WebSocketChannel? c) {
    if (c != null && c != _ch) return;
    connected = false;
    _sub?.cancel();
    _sub = null;
    _ch = null;
    if (_stopped) return;
    failed++;
    notifyListeners();
    final delay = math.min(1000 * math.pow(2, _attempt).toInt(), 10000);
    _attempt++;
    _retry?.cancel();
    _retry = Timer(Duration(milliseconds: delay), _connect);
  }

  void send(Map<String, dynamic> m) {
    if (connected) _ch?.sink.add(jsonEncode(m));
  }

  /// Drops the connection and opens a new one.
  void restart() {
    _retry?.cancel();
    final c = _ch;
    _ch = null;
    _sub?.cancel();
    _sub = null;
    c?.sink.close();
    connected = false;
    _attempt = 0;
    notifyListeners();
    _connect();
  }

  @override
  void dispose() {
    _stopped = true;
    _retry?.cancel();
    _sub?.cancel();
    _ch?.sink.close();
    super.dispose();
  }
}

/* ---------------- the board ---------------- */

String _sq(int file, int rank) => '${String.fromCharCode(97 + file)}$rank';

List<String> _targetsOf(ch.Chess c, String sq) => [for (final m in c.generate_moves()) if (m.fromAlgebraic == sq) m.toAlgebraic];

String? _checkSquare(ch.Chess c) {
  if (!c.in_check) return null;
  for (var r = 1; r <= 8; r++) {
    for (var f = 0; f < 8; f++) {
      final p = c.get(_sq(f, r));
      if (p != null && p.type == ch.PieceType.KING && p.color == c.turn) return _sq(f, r);
    }
  }
  return null;
}

class ChessBoardView extends StatelessWidget {
  final ch.Chess game;
  final bool flip;
  final String? from, lastFrom, lastTo;
  final List<String> targets;
  final ValueChanged<String> onTap;
  final Widget? overlay;
  final bool coords;
  const ChessBoardView({super.key, required this.game, required this.flip, required this.from, required this.targets, required this.onTap, this.lastFrom, this.lastTo, this.overlay, this.coords = true});

  @override
  Widget build(BuildContext context) {
    final check = _checkSquare(game);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: P.gold.withValues(alpha: .25), width: 2),
        boxShadow: const [BoxShadow(color: Color(0xCC000000), blurRadius: 40, offset: Offset(0, 10), spreadRadius: -12)],
      ),
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(
        aspectRatio: 1,
        child: Stack(children: [
          Column(children: [
            for (var i = 0; i < 8; i++)
              Expanded(
                child: Row(children: [
                  for (var j = 0; j < 8; j++)
                    Expanded(
                      child: Builder(builder: (_) {
                        final file = flip ? 7 - j : j;
                        final rank = flip ? i + 1 : 8 - i;
                        final sq = _sq(file, rank);
                        final dark = (i + j).isOdd;
                        final p = game.get(sq);
                        final hl = from == sq
                            ? const Color(0xB3F6D899)
                            : (lastFrom == sq || lastTo == sq)
                                ? const Color(0x66F6D899)
                                : Colors.transparent;
                        final light = const Color(0xFFF0D9B5), brown = const Color(0xFF8B5A3C);
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onTap(sq),
                          child: Container(
                            decoration: BoxDecoration(
                              color: dark ? brown : light,
                              gradient: check == sq ? const RadialGradient(colors: [Color(0xFFFF2020), Color(0x73EF4444)], stops: [0, 1]) : null,
                            ),
                            child: Stack(fit: StackFit.expand, children: [
                              ColoredBox(color: hl),
                              if (p != null)
                                Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: TweenAnimationBuilder<double>(
                                    key: ValueKey('$sq-${p.color.name}${p.type.name}'),
                                    tween: Tween(begin: .7, end: 1),
                                    duration: const Duration(milliseconds: 200),
                                    builder: (_, v, child) => Opacity(opacity: ((v - .7) / .3).clamp(0, 1), child: Transform.scale(scale: v, child: child)),
                                    child: SvgPicture.asset('assets/art/chess/${p.color == ch.Color.WHITE ? 'w' : 'b'}${p.type.name}.svg'),
                                  ),
                                ),
                              if (targets.contains(sq))
                                Center(
                                  child: p != null
                                      ? FractionallySizedBox(
                                          widthFactor: .86,
                                          heightFactor: .86,
                                          child: Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.black.withValues(alpha: .3), width: 4))),
                                        )
                                      : FractionallySizedBox(
                                          widthFactor: .26,
                                          heightFactor: .26,
                                          child: Container(decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .35))),
                                        ),
                                ),
                              if (coords && j == 0)
                                Positioned(left: 2, top: 0, child: Text('$rank', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: dark ? light : brown))),
                              if (coords && i == 7)
                                Positioned(right: 2, bottom: 0, child: Text(String.fromCharCode(97 + file), style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: dark ? light : brown))),
                            ]),
                          ),
                        );
                      }),
                    ),
                ]),
              ),
          ]),
          ?overlay,
        ]),
      ),
    );
  }
}

/* ---------------- shared bits ---------------- */

typedef ChessSeat = ({String name, String? avatar})?;

ChessSeat _seat(dynamic v) {
  if (v is! Map) return null;
  return (name: '${v['name'] ?? 'Player'}', avatar: v['avatar'] is String ? v['avatar'] as String : null);
}

class _SeatAvatar extends StatelessWidget {
  final ChessSeat seat;
  final double size;
  const _SeatAvatar(this.seat, {this.size = 36});
  @override
  Widget build(BuildContext context) {
    final s = seat;
    if (s?.avatar != null) {
      return Container(
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white10, width: 2)),
        child: Avatar(url: s!.avatar, size: size),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7B5CFF), P.coral])),
      child: Text(s == null ? '?' : (s.name.isEmpty ? '?' : s.name.substring(0, 1).toUpperCase()), style: body(size * .4, weight: FontWeight.w700, color: Colors.white)),
    );
  }
}

Widget _sideChip(String color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color == 'white' ? const Color(0xFFF0D9B5) : const Color(0xFF1C1B22),
        borderRadius: BorderRadius.circular(99),
        border: color == 'white' ? null : Border.all(color: Colors.white.withValues(alpha: .15)),
      ),
      child: Text(color == 'white' ? 'White' : 'Black', style: body(11, weight: FontWeight.w600, color: color == 'white' ? const Color(0xFF3B2414) : P.cream)),
    );

Widget _pillButton(String text, VoidCallback? onTap, {IconData? icon, Gradient? gradient, Color? color, Color fg = Colors.white, double h = 36}) => GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: Container(
          height: h,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(gradient: gradient, color: color, borderRadius: BorderRadius.circular(99)),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)],
            Text(text, style: body(13, weight: FontWeight.w800, color: fg)),
          ]),
        ),
      ),
    );

/* ---------------- the hub ---------------- */

class ChessHubScreen extends StatefulWidget {
  const ChessHubScreen({super.key});
  @override
  State<ChessHubScreen> createState() => _ChessHubScreenState();
}

class _ChessHubScreenState extends State<ChessHubScreen> with AlwaysDark {
  final _socket = ChessSocket();
  List<Map<String, dynamic>>? _rooms;
  Map<String, dynamic>? _room;
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _socket.addListener(_changed);
    _socket.onMessage = _onMessage;
    _socket.onOpen = _hello;
  }

  @override
  void dispose() {
    _socket.removeListener(_changed);
    _socket.dispose();
    _code.dispose();
    super.dispose();
  }

  void _changed() => mounted ? setState(() {}) : null;

  void _hello() {
    final p = SessionScope.read(context).profile;
    final photo = p?.avatarUrl;
    final name = (p?.fullName ?? '').isEmpty ? 'Player' : p!.fullName!;
    _socket.send({'type': 'hello', 'name': name.length > 40 ? name.substring(0, 40) : name, if (photo != null && photo.startsWith('https://')) 'avatar': photo});
    _socket.send({'type': 'list_rooms'});
    // Back in the room after a reconnect
    final r = _room;
    if (r != null) _socket.send({'type': 'join_room', 'code': r['code']});
  }

  void _onMessage(String type, dynamic payload) {
    if (!mounted) return;
    switch (type) {
      case 'rooms':
        setState(() => _rooms = [for (final x in (payload is List ? payload : const [])) if (x is Map) Map<String, dynamic>.from(x)]);
      case 'room_state':
        if (payload is Map) {
          setState(() {
            _room = Map<String, dynamic>.from(payload);
            _busy = false;
          });
        }
      case 'room_error':
        showToast(context, payload is Map && payload['message'] is String ? payload['message'] as String : "That didn't work");
        setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    if (room != null) {
      return _ChessRoomView(
        room: room,
        send: _socket.send,
        connected: _socket.connected,
        onLeave: () {
          _socket.send({'type': 'leave_room'});
          setState(() => _room = null);
          _socket.send({'type': 'list_rooms'});
        },
      );
    }
    final top = MediaQuery.paddingOf(context).top;
    final s = _socket;
    return Scaffold(
      body: Container(
        decoration: _bg,
        child: ListView(padding: EdgeInsets.fromLTRB(0, top, 0, 40), children: [
          SizedBox(
            height: 64,
            child: Row(children: [
              const SizedBox(width: 12),
              GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .3)),
                  child: Icon(LucideIcons.chevronLeft, color: P.cream),
                ),
              ),
              const SizedBox(width: 8),
              Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                ShaderMask(
                  shaderCallback: (r) => LinearGradient(colors: [Color(0xFFFFF1C9), P.gold, Color(0xFFFFB37A)]).createShader(r),
                  child: Text('Chess Chaupal', style: display(22, weight: FontWeight.w800, color: Colors.white)),
                ),
                Text('Play, watch and wait your turn', style: body(11, color: P.cream.withValues(alpha: .6))),
              ]),
            ]),
          ),
          // Hero
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A1A28), Color(0xFF3A1420), Color(0xFF1C1B22)]),
              border: Border.all(color: P.gold.withValues(alpha: .3)),
            ),
            child: Stack(children: [
              Positioned(right: 0, top: -6, child: Row(children: [for (var i = 0; i < 3; i++) _FloatingPiece(const ['wk', 'bq', 'wn'][i], delay: i * 350)])),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SizedBox(height: 40),
                FractionallySizedBox(widthFactor: .7, child: Text('The whole chaupal is watching', style: display(18, weight: FontWeight.w800, height: 1.15))),
                const SizedBox(height: 4),
                FractionallySizedBox(widthFactor: .75, child: Text('Winner stays on. Join the queue and take your number.', style: body(12, color: P.cream.withValues(alpha: .7)))),
              ]),
            ]),
          ),
          if (!s.connected)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .15))),
              child: Row(children: [
                Icon(LucideIcons.wifiOff, size: 20, color: P.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(s.failed > 1 ? 'Chess server abhi jawab nahi de raha. Hum dobara try kar rahe hain…' : 'Chess server se jud rahe hain…',
                      style: body(13, color: P.cream.withValues(alpha: .8))),
                ),
                if (s.failed > 1) ...[const SizedBox(width: 8), _pillButton('Dobara try', s.restart, color: P.gold, fg: P.ink, h: 30)],
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(children: [
              Expanded(
                child: _BigTile(
                  icon: _busy ? null : LucideIcons.plus,
                  label: 'Create a room',
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.coral, P.gold]),
                  fg: Colors.white,
                  onTap: !s.connected || _busy
                      ? null
                      : () {
                          setState(() => _busy = true);
                          s.send({'type': 'create_room'});
                        },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _BigTile(
                  icon: LucideIcons.zap,
                  label: 'Quick match',
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A1A36), Color(0xFF2A1430)]),
                  fg: P.cream,
                  border: P.gold.withValues(alpha: .35),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const QuickChessScreen())),
                ),
              ),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .2))),
            child: Row(children: [
              SizedBox(width: 36, child: Icon(LucideIcons.hash, color: P.gold, size: 20)),
              Expanded(
                child: TextField(
                  controller: _code,
                  onChanged: (_) => setState(() {}),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                    LengthLimitingTextInputFormatter(8),
                    TextInputFormatter.withFunction((o, n) => n.copyWith(text: n.text.toUpperCase())),
                  ],
                  style: TextStyle(fontFamily: 'Courier', fontSize: 16, letterSpacing: 4, color: P.cream),
                  decoration: InputDecoration(border: InputBorder.none, hintText: 'Room code', hintStyle: body(16, color: P.muted.withValues(alpha: .6))),
                ),
              ),
              _pillButton(
                'Join',
                !s.connected || _code.text.length < 4
                    ? null
                    : () {
                        setState(() => _busy = true);
                        s.send({'type': 'join_room', 'code': _code.text});
                      },
                color: P.gold,
                fg: P.ink,
                h: 44,
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
            child: Row(children: [
              const _Ping(),
              const SizedBox(width: 8),
              Text('Live chess rooms', style: display(17, weight: FontWeight.w700)),
            ]),
          ),
          if (_rooms == null && s.connected)
            Container(margin: const EdgeInsets.symmetric(horizontal: 16), height: 80, decoration: BoxDecoration(color: const Color(0xCC2C1622), borderRadius: BorderRadius.circular(16))),
          if (_rooms?.isEmpty == true)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xE62C1622), Color(0xE61B1622)]),
                border: Border.all(color: P.gold.withValues(alpha: .15)),
              ),
              child: Column(children: [
                Opacity(opacity: .8, child: SvgPicture.asset('assets/art/chess/wn.svg', width: 48, height: 48)),
                const SizedBox(height: 8),
                Text('The chaupal is quiet', style: body(13.5, weight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('Create a room and share the code with friends.', style: body(12, color: P.cream.withValues(alpha: .6))),
              ]),
            ),
          for (final r in _rooms ?? const <Map<String, dynamic>>[])
            GestureDetector(
              onTap: () => s.send({'type': 'join_room', 'code': r['code']}),
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(colors: [Color(0xF22C1622), Color(0xF21B1622)]),
                  border: Border.all(color: P.gold.withValues(alpha: .15)),
                ),
                child: Row(children: [
                  SizedBox(
                    width: 60,
                    height: 34,
                    child: Stack(children: [
                      _SeatAvatar(_seat(r['white']), size: 34),
                      Positioned(left: 26, child: _SeatAvatar(_seat(r['black']), size: 34)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${r['title'] ?? 'Chess room'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700)),
                      Text('${_seat(r['white'])?.name ?? '—'} vs ${_seat(r['black'])?.name ?? 'waiting…'}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, color: P.muted)),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: (r['status'] == 'playing' ? P.speak : P.gold).withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                      child: Text(r['status'] == 'playing' ? 'LIVE' : 'OPEN', style: body(10, weight: FontWeight.w800, color: r['status'] == 'playing' ? P.speak : P.gold)),
                    ),
                    const SizedBox(height: 4),
                    Row(children: [
                      Icon(LucideIcons.eye, size: 12, color: P.muted),
                      Text(' ${r['watchers'] ?? 0}  ', style: body(10.5, color: P.muted)),
                      Icon(LucideIcons.users, size: 12, color: P.muted),
                      Text(' ${r['queue'] ?? 0}', style: body(10.5, color: P.muted)),
                    ]),
                  ]),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

class _BigTile extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Gradient gradient;
  final Color fg;
  final Color? border;
  final VoidCallback? onTap;
  const _BigTile({required this.icon, required this.label, required this.gradient, required this.fg, required this.onTap, this.border});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .6 : 1,
          child: Container(
            height: 88,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: gradient,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border ?? Colors.white.withValues(alpha: .15)),
              boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 26, offset: Offset(0, 8), spreadRadius: -10)],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              icon == null ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: fg)) : Icon(icon, size: 20, color: fg),
              Text(label, style: display(15, weight: FontWeight.w800, color: fg)),
            ]),
          ),
        ),
      );
}

class _FloatingPiece extends StatefulWidget {
  final String piece;
  final int delay;
  const _FloatingPiece(this.piece, {required this.delay});
  @override
  State<_FloatingPiece> createState() => _FloatingPieceState();
}

class _FloatingPieceState extends State<_FloatingPiece> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delay), () => mounted ? _c.repeat() : null);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.translate(offset: Offset(0, -6 * math.sin(_c.value * math.pi)), child: child),
        child: SvgPicture.asset('assets/art/chess/${widget.piece}.svg', width: 48, height: 48),
      );
}

class _Ping extends StatefulWidget {
  const _Ping();
  @override
  State<_Ping> createState() => _PingState();
}

class _PingState extends State<_Ping> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 8,
        height: 8,
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Transform.scale(
              scale: 1 + _c.value,
              child: Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: P.coral.withValues(alpha: .7 * (1 - _c.value)))),
            ),
          ),
          Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: P.coral)),
        ]),
      );
}

/* ---------------- a chess room ---------------- */

const _reason = {
  'checkmate': 'Checkmate',
  'resign': 'Resigned',
  'opponent_left': 'Opponent left',
  'stalemate': 'Stalemate',
  'repetition': 'Repetition',
  'insufficient_material': 'No mating material',
  'fifty_moves': '50-move rule',
};

class _ChessRoomView extends StatefulWidget {
  final Map<String, dynamic> room;
  final void Function(Map<String, dynamic>) send;
  final bool connected;
  final VoidCallback onLeave;
  const _ChessRoomView({required this.room, required this.send, required this.connected, required this.onLeave});
  @override
  State<_ChessRoomView> createState() => _ChessRoomViewState();
}

class _ChessRoomViewState extends State<_ChessRoomView> {
  String? _from;
  List<String> _targets = const [];
  String _fen = '';
  ch.Chess _board = ch.Chess();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_ChessRoomView old) {
    super.didUpdateWidget(old);
    if ('${widget.room['fen']}' != _fen) {
      _load();
      _from = null;
      _targets = const [];
    }
  }

  void _load() {
    _fen = '${widget.room['fen'] ?? ''}';
    final c = ch.Chess();
    try {
      if (_fen.isNotEmpty) c.load(_fen, check_validity: false);
    } catch (_) {
      c.reset();
    }
    _board = c;
  }

  Map<String, dynamic> get r => widget.room;
  String? get _myColor {
    final role = (r['you'] is Map ? r['you']['role'] : null) as String?;
    return role == 'white' || role == 'black' ? role : null;
  }

  void _tap(String sq) {
    final playing = r['status'] == 'playing';
    final myColor = _myColor;
    if (!(playing && myColor != null && myColor == r['turn'])) return;
    final mine = myColor == 'white' ? ch.Color.WHITE : ch.Color.BLACK;
    final piece = _board.get(sq);
    if (piece != null && piece.color == mine) {
      setState(() {
        if (_from == sq) {
          _from = null;
          _targets = const [];
        } else {
          _from = sq;
          _targets = _targetsOf(_board, sq);
        }
      });
      return;
    }
    final from = _from;
    if (from == null || !_targets.contains(sq)) {
      setState(() {
        _from = null;
        _targets = const [];
      });
      return;
    }
    final moving = _board.get(from);
    final promo = moving?.type == ch.PieceType.PAWN && (sq[1] == '8' || sq[1] == '1');
    widget.send({
      'type': 'room_move',
      'move': {'from': from, 'to': sq, if (promo) 'promotion': 'q'},
    });
    setState(() {
      _from = null;
      _targets = const [];
    });
  }

  Future<void> _share() async {
    await SharePlus.instance.share(ShareParams(text: '♟️ Come play chess with me on Panchayat! Room code: ${r['code']}'));
  }

  Widget _seatBar(ChessSeat seat, String color) {
    final active = r['status'] == 'playing' && r['turn'] == color;
    final wins = seat == null ? 0 : ((r['wins'] is Map ? r['wins'][seat.name] : null) as num? ?? 0).toInt();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: active ? P.gold.withValues(alpha: .1) : Colors.black.withValues(alpha: .25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: active ? P.gold.withValues(alpha: .5) : Colors.white.withValues(alpha: .05)),
      ),
      child: Row(children: [
        _SeatAvatar(seat),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(seat?.name ?? 'Empty seat', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700)),
            if (wins > 0)
              Row(children: [
                Icon(LucideIcons.crown, size: 12, color: P.gold),
                const SizedBox(width: 4),
                Text('$wins ${wins == 1 ? 'win' : 'wins'} streak', style: body(10.5, weight: FontWeight.w700, color: P.gold)),
              ]),
          ]),
        ),
        _sideChip(color),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final myColor = _myColor;
    final role = (r['you'] is Map ? r['you']['role'] : null) as String?;
    final position = (r['you'] is Map ? r['you']['position'] : null) as num?;
    final playing = r['status'] == 'playing';
    final myTurn = playing && myColor != null && myColor == r['turn'];
    final flip = myColor == 'black';
    final white = _seat(r['white']), black = _seat(r['black']);
    final queue = [for (final q in (r['queue'] is List ? r['queue'] as List : const [])) _seat(q)];
    final lm = r['lastMove'] is Map ? r['lastMove'] as Map : null;
    final result = r['result'] is Map ? r['result'] as Map : null;
    final winnerName = result?['winner'] == 'white' ? white?.name : result?['winner'] == 'black' ? black?.name : null;

    return Scaffold(
      body: Container(
        decoration: _bg,
        child: Column(children: [
          Container(
            padding: EdgeInsets.only(top: top),
            decoration: BoxDecoration(color: const Color(0xD92A1420), border: Border(bottom: BorderSide(color: P.gold.withValues(alpha: .1)))),
            child: SizedBox(
              height: 56,
              child: Row(children: [
                const SizedBox(width: 12),
                _circleBtn(LucideIcons.logOut, widget.onLeave, bg: Colors.black.withValues(alpha: .4)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['title'] ?? 'Chess room'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: display(17, weight: FontWeight.w700)),
                    Row(children: [
                      Text('#${r['code']}', style: TextStyle(fontFamily: 'Courier', fontSize: 11, letterSpacing: 1.5, color: P.gold)),
                      const SizedBox(width: 8),
                      Icon(LucideIcons.eye, size: 12, color: P.muted),
                      Text(' ${r['watchers'] ?? 0} here', style: body(11, color: P.muted)),
                      if (!widget.connected) Text('  reconnecting…', style: body(11, color: P.coral)),
                    ]),
                  ]),
                ),
                _circleBtn(LucideIcons.copy, () {
                  Clipboard.setData(ClipboardData(text: '${r['code']}'));
                  showToast(context, 'Code ${r['code']} copied');
                }, bg: Colors.white.withValues(alpha: .1)),
                const SizedBox(width: 6),
                _circleBtn(LucideIcons.share2, _share, bg: P.gold, fg: P.ink),
                const SizedBox(width: 12),
              ]),
            ),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 40), children: [
              _seatBar(flip ? white : black, flip ? 'white' : 'black'),
              const SizedBox(height: 8),
              ChessBoardView(
                game: _board,
                flip: flip,
                from: _from,
                targets: _targets,
                lastFrom: lm?['from'] as String?,
                lastTo: lm?['to'] as String?,
                coords: false,
                onTap: _tap,
                overlay: r['status'] == 'over' && result != null
                    ? Positioned.fill(
                        child: Container(
                          color: Colors.black.withValues(alpha: .55),
                          alignment: Alignment.center,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                            decoration: BoxDecoration(color: const Color(0xF22A1420), borderRadius: BorderRadius.circular(24), border: Border.all(color: P.gold.withValues(alpha: .4))),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Icon(LucideIcons.crown, size: 32, color: P.gold),
                              const SizedBox(height: 4),
                              Text(winnerName != null ? '$winnerName wins!' : 'Draw', style: display(20, weight: FontWeight.w800)),
                              Text('${_reason[result['reason']] ?? result['reason']} · next game in a few seconds', style: body(12, color: P.muted)),
                            ]),
                          ),
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 8),
              _seatBar(flip ? black : white, flip ? 'black' : 'white'),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(colors: [Color(0xF22C1622), Color(0xF21B1622)]),
                  border: Border.all(color: P.gold.withValues(alpha: .2)),
                ),
                child: myColor != null
                    ? Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                                playing
                                    ? (myTurn ? 'Your move' : "Opponent's move")
                                    : r['status'] == 'waiting'
                                        ? 'Waiting for an opponent…'
                                        : 'Game over',
                                style: body(14, weight: FontWeight.w700)),
                            Text('You play $myColor · move ${r['moveNumber'] ?? 1}${r['check'] == true ? ' · check!' : ''}', style: body(11.5, color: P.muted)),
                          ]),
                        ),
                        if (playing)
                          _pillButton('Resign', () async {
                            if (await confirmDialog(context, 'Resign this game?', 'Your opponent wins.', 'Resign')) widget.send({'type': 'resign'});
                          }, icon: LucideIcons.flag, color: Colors.white.withValues(alpha: .1), fg: P.cream, h: 32),
                      ])
                    : role == 'queue'
                        ? Row(children: [
                            Container(
                              width: 48,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.gold, Color(0xFFFF9B5B)])),
                              child: Text('#${position ?? 1}', style: display(22, weight: FontWeight.w800, color: P.ink)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text("You're in the queue", style: body(14, weight: FontWeight.w700)),
                                Text(position == 1 ? 'You play the winner of this game!' : '${(position ?? 1) - 1} ahead of you', style: body(11.5, color: P.muted)),
                              ]),
                            ),
                            _pillButton('Leave queue', () => widget.send({'type': 'queue_leave'}), color: Colors.white.withValues(alpha: .1), fg: P.cream, h: 32),
                          ])
                        : Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Icon(LucideIcons.eye, size: 16, color: P.gold),
                                  const SizedBox(width: 6),
                                  Text('Watching', style: body(14, weight: FontWeight.w700)),
                                ]),
                                Text('Join the queue to play the winner.', style: body(11.5, color: P.muted)),
                              ]),
                            ),
                            _pillButton('Join queue', () => widget.send({'type': 'queue_join'}),
                                icon: LucideIcons.swords, gradient: LinearGradient(colors: [P.coral, P.gold]), h: 36),
                          ]),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .1))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(LucideIcons.users, size: 14, color: P.muted),
                    const SizedBox(width: 6),
                    Text('WAITING TO PLAY · ${queue.length}', style: body(12, weight: FontWeight.w700, color: P.muted).copyWith(letterSpacing: 1.4)),
                  ]),
                  const SizedBox(height: 8),
                  if (queue.isEmpty)
                    Text('Nobody yet. Share the code #${r['code']} with friends.', style: body(12, color: P.muted))
                  else
                    for (var i = 0; i < queue.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(children: [
                          SizedBox(width: 24, child: Text('#${i + 1}', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Courier', fontSize: 12, fontWeight: FontWeight.w700, color: P.gold))),
                          const SizedBox(width: 10),
                          _SeatAvatar(queue[i], size: 26),
                          const SizedBox(width: 10),
                          Expanded(child: Text(queue[i]?.name ?? 'Player', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, color: P.cream.withValues(alpha: .9)))),
                        ]),
                      ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

Widget _circleBtn(IconData icon, VoidCallback onTap, {required Color bg, Color? fg}) => GestureDetector(
      onTap: onTap,
      child: Container(width: 40, height: 40, decoration: BoxDecoration(shape: BoxShape.circle, color: bg), child: Icon(icon, size: 18, color: fg ?? P.cream)),
    );

/* ---------------- quick match ---------------- */

const _drawText = {
  'stalemate': 'Stalemate.',
  'repetition': 'The same position came up three times.',
  'insufficient_material': 'Neither side can checkmate.',
  'fifty_moves': '50 moves without a capture or pawn move.',
};

/// Find a match pairs you with the next player who presses it; the first one waiting plays white. Leaving the
/// screen mid-game counts as resigning.
class QuickChessScreen extends StatefulWidget {
  const QuickChessScreen({super.key});
  @override
  State<QuickChessScreen> createState() => _QuickChessScreenState();
}

class _QuickChessScreenState extends State<QuickChessScreen> with AlwaysDark {
  ChessSocket _socket = ChessSocket();
  ch.Chess _c = ch.Chess();
  String? _color, _from, _lastFrom, _lastTo;
  bool _waiting = false, _confirmLeave = false;
  ({String? winner, String reason})? _result;
  List<String> _targets = const [];

  bool get _playing => _color != null && _result == null;

  @override
  void initState() {
    super.initState();
    _wire();
  }

  void _wire() {
    _socket.addListener(_changed);
    _socket.onMessage = _onMessage;
  }

  @override
  void dispose() {
    _socket.removeListener(_changed);
    _socket.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // The socket dropped: a search is over, a game in progress is lost
    if (!_socket.connected) {
      _waiting = false;
      if (_color != null) _result ??= (winner: null, reason: 'connection_lost');
    }
    setState(() {});
  }

  void _onMessage(String type, dynamic payload) {
    if (!mounted) return;
    if (type == 'init_game') {
      final c = payload is Map ? payload['color'] : null;
      if (c != 'white' && c != 'black') return;
      setState(() {
        _c = ch.Chess();
        _color = c as String;
        _waiting = false;
        _result = null;
        _from = null;
        _targets = const [];
        _lastFrom = _lastTo = null;
      });
    } else if (type == 'move' && payload is Map) {
      final ok = _c.move({'from': payload['from'], 'to': payload['to'], if (payload['promotion'] != null) 'promotion': payload['promotion']});
      if (!ok) return; // The server already checked it, so this only happens if we fell out of sync
      setState(() {
        _lastFrom = '${payload['from']}';
        _lastTo = '${payload['to']}';
      });
    } else if (type == 'game_over' && payload is Map) {
      setState(() => _result = (winner: payload['winner'] as String?, reason: '${payload['reason'] ?? ''}'));
    }
  }

  void _findMatch() {
    if (!_socket.connected) return;
    setState(() {
      _c = ch.Chess();
      _color = null;
      _result = null;
      _from = null;
      _targets = const [];
      _lastFrom = _lastTo = null;
      _waiting = true;
    });
    _socket.send({'type': 'init_game'});
  }

  // The server only drops you from the queue when the connection closes
  void _cancelSearch() {
    setState(() => _waiting = false);
    _socket.removeListener(_changed);
    _socket.dispose();
    _socket = ChessSocket();
    _wire();
  }

  void _back() {
    if (_playing && !_confirmLeave) return setState(() => _confirmLeave = true);
    Navigator.of(context).maybePop();
  }

  void _tap(String sq) {
    final mine = _color == null ? null : (_color == 'white' ? ch.Color.WHITE : ch.Color.BLACK);
    if (!_socket.connected || !_playing || _c.turn != mine) return;
    final piece = _c.get(sq);
    if (piece != null && piece.color == mine) {
      setState(() {
        if (_from == sq) {
          _from = null;
          _targets = const [];
        } else {
          _from = sq;
          _targets = _targetsOf(_c, sq);
        }
      });
      return;
    }
    final from = _from;
    if (from == null) return;
    if (!_targets.contains(sq)) {
      setState(() {
        _from = null;
        _targets = const [];
      });
      return;
    }
    final moving = _c.get(from);
    // Auto-queen, like DevChess
    final move = <String, dynamic>{'from': from, 'to': sq, if (moving?.type == ch.PieceType.PAWN && (sq[1] == '8' || sq[1] == '1')) 'promotion': 'q'};
    if (!_c.move(move)) return;
    _socket.send({'type': 'move', 'move': move});
    setState(() {
      _lastFrom = from;
      _lastTo = sq;
      _from = null;
      _targets = const [];
    });
  }

  ({String title, String sub}) _resultText(({String? winner, String reason}) r) {
    if (r.reason == 'connection_lost') return (title: 'Connection lost', sub: 'The chess server dropped the game.');
    if (r.reason == 'opponent_left') return (title: 'You win!', sub: 'Your opponent left the game.');
    if (r.winner == null) return (title: 'Draw', sub: _drawText[r.reason] ?? 'The game is a draw.');
    return r.winner == _color ? (title: 'You win!', sub: 'Checkmate.') : (title: 'You lost', sub: 'Checkmate.');
  }

  Widget _playerBar(Widget avatar, String name, String? side, bool active) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: active ? P.speak.withValues(alpha: .1) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: active ? P.speak.withValues(alpha: .4) : Colors.transparent),
        ),
        child: Row(children: [
          avatar,
          const SizedBox(width: 10),
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600))),
          if (side != null) _sideChip(side),
        ]),
      );

  Widget _bigButton(String text, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(99)),
          child: Text(text, style: display(15, weight: FontWeight.w800, color: P.onGold)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final p = SessionScope.of(context).profile;
    final mine = _color == null ? null : (_color == 'white' ? ch.Color.WHITE : ch.Color.BLACK);
    final myTurn = _playing && _c.turn == mine;
    final opp = _color == null ? null : (_color == 'white' ? 'black' : 'white');
    final done = _result == null ? null : _resultText(_result!);
    return PopScope(
      canPop: !_playing || _confirmLeave,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: Container(
          decoration: _bg,
          child: ListView(padding: EdgeInsets.fromLTRB(16, top + 8, 16, 32), children: [
            Row(children: [
              _circleBtn(LucideIcons.chevronLeft, _back, bg: Colors.black.withValues(alpha: .3)),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Chess', style: display(20, weight: FontWeight.w800)),
                Text('Online match', style: body(11.5, color: P.muted)),
              ]),
            ]),
            const SizedBox(height: 12),
            if (_confirmLeave)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFF3A1418), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x4DFF8A8F))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Leave this game? Your opponent wins.', style: body(13)),
                  const SizedBox(height: 8),
                  Row(children: [
                    _pillButton('Leave game', () => Navigator.of(context).maybePop(), color: P.coral, h: 32),
                    const SizedBox(width: 8),
                    _pillButton('Keep playing', () => setState(() => _confirmLeave = false), color: Colors.white.withValues(alpha: .1), fg: P.cream, h: 32),
                  ]),
                ]),
              ),
            _playerBar(
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface2),
                child: Icon(LucideIcons.swords, size: 16, color: P.muted),
              ),
              _color != null ? 'Opponent' : (_waiting ? 'Looking for a player…' : 'Opponent'),
              opp,
              _playing && !myTurn,
            ),
            const SizedBox(height: 8),
            ChessBoardView(game: _c, flip: _color == 'black', from: _from, targets: _targets, lastFrom: _lastFrom, lastTo: _lastTo, onTap: _tap),
            const SizedBox(height: 8),
            _playerBar(Avatar(url: p?.avatarUrl, size: 36), p?.fullName ?? 'You', _color, myTurn),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(colors: [Color(0xF22C1622), Color(0xF21B1622)]),
                border: Border.all(color: P.gold.withValues(alpha: .2)),
              ),
              child: !_socket.connected
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(padding: EdgeInsets.only(top: 2), child: Icon(LucideIcons.wifiOff, size: 20, color: P.muted)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(done?.title ?? 'Connecting to the chess server…', style: body(14, weight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(done?.sub ?? (_socket.failed > 2 ? 'Still trying. The chess server may be off or waking up.' : 'This can take a moment.'), style: body(12, color: P.muted)),
                        ]),
                      ),
                    ])
                  : done != null
                      ? Column(children: [
                          Text(done.title, style: display(22, weight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(done.sub, style: body(12.5, color: P.muted)),
                          const SizedBox(height: 16),
                          _bigButton('Play again', _findMatch),
                        ])
                      : _playing
                          ? Row(children: [
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(myTurn ? 'Your move' : "Opponent's move", style: body(14, weight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text('You play $_color · move ${_c.move_number}${_c.in_check ? ' · check!' : ''}', style: body(12, color: P.muted)),
                                ]),
                              ),
                              Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: myTurn ? P.speak : P.muted.withValues(alpha: .5))),
                            ])
                          : _waiting
                              ? Column(children: [
                                  Text('Looking for an opponent…', style: body(14, weight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text("You'll be paired with the next player who taps Find a match.", textAlign: TextAlign.center, style: body(12, color: P.muted)),
                                  const SizedBox(height: 12),
                                  _pillButton('Cancel', _cancelSearch, color: Colors.white.withValues(alpha: .1), fg: P.cream),
                                ])
                              : Column(children: [
                                  Text('Play a real game against another Panchayat player.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
                                  const SizedBox(height: 12),
                                  _bigButton('Find a match', _findMatch),
                                ]),
            ),
          ]),
        ),
      ),
    );
  }
}
