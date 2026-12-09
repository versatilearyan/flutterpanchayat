/// Duo Dash (the web's components/games/coop/CoopScreen.tsx and lib/games/duo.ts, coop.ts).
///  - Start: slideshow, Play (new code, matchmaking, join with a code), the couple Ranking and a Guide.
///  - The game: the same Godot build the website serves (/games/coop/), full screen and sideways, with its own
///    private voice channel for the two of you (LiveKit), a mic button and the code to share.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/shared/widgets/net_image.dart';

/* ---------------- API ---------------- */

final _api = Api.instance;
String? _s(dynamic v) => v is String ? v : (v is num ? v.toString() : null);
int _i(dynamic v) => (numOf(v) ?? 0).toInt();

typedef DuoPerson = ({String id, String name, String? avatarUrl});
DuoPerson _person(dynamic raw) {
  final o = obj(raw) ?? const {};
  return (id: _s(o['id']) ?? '', name: _s(o['name']) ?? 'Player', avatarUrl: _s(o['avatarUrl']));
}

class DuoSession {
  final String code, ticket;
  final String? gameServer, voiceUrl, voiceToken;
  final List<Map<String, dynamic>> rings;
  DuoSession(this.code, this.ticket, this.gameServer, this.voiceUrl, this.voiceToken, this.rings);
  static DuoSession read(dynamic raw) {
    final o = obj(raw) ?? const {};
    final v = obj(o['voice']) ?? const {};
    return DuoSession(
      _s(o['code']) ?? '',
      _s(o['ticket']) ?? '',
      _s(o['gameServer']),
      _s(v['url']),
      _s(v['token']),
      [
        for (final r in (o['rings'] is List ? o['rings'] as List : const []))
          if (obj(r) != null) {'id': _s(obj(r)!['id']) ?? '', 'name': _s(obj(r)!['name']) ?? '', 'rarity': _s(obj(r)!['rarity']) ?? '', 'qty': _i(obj(r)!['qty'])},
      ],
    );
  }
}

typedef DuoCouple = ({int rank, DuoPerson a, DuoPerson b, int bestLevel, int stars, int coins, int coupleMoments, bool engaged});
typedef DuoMatch = ({String state, String? code, DuoPerson? partner, int waitingSeconds, int lookingNow});

DuoMatch _match(dynamic raw) {
  final o = obj(raw) ?? const {};
  return (
    state: _s(o['state']) ?? 'idle',
    code: _s(o['code']),
    partner: o['partner'] == null ? null : _person(o['partner']),
    waitingSeconds: _i(o['waitingSeconds']),
    lookingNow: _i(o['lookingNow']),
  );
}

Future<DuoSession> duoSession(String code) async =>
    DuoSession.read(await _api.call('/api/v1/duo/session', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'code': code}));
Future<List<DuoCouple>> duoLeaderboard(String period) async {
  final d = obj(await _api.call('/api/v1/duo/leaderboard?period=$period', auth: true, forbiddenIsAccess: true)) ?? const {};
  return [
    for (final x in (d['couples'] is List ? d['couples'] as List : const []))
      () {
        final o = obj(x) ?? const {};
        return (
          rank: _i(o['rank']),
          a: _person(o['a']),
          b: _person(o['b']),
          bestLevel: _i(o['bestLevel']),
          stars: _i(o['stars']),
          coins: _i(o['coins']),
          coupleMoments: _i(o['coupleMoments']),
          engaged: o['engaged'] == true,
        );
      }(),
  ];
}

Future<DuoMatch> duoMatchJoin([String? gender]) async =>
    _match(await _api.call('/api/v1/duo/match', method: 'POST', auth: true, forbiddenIsAccess: true, body: gender == null ? const {} : {'gender': gender}));
Future<DuoMatch> duoMatchStatus() async => _match(await _api.call('/api/v1/duo/match', auth: true, forbiddenIsAccess: true));
Future<DuoMatch> duoMatchLeave() async => _match(await _api.call('/api/v1/duo/match', method: 'DELETE', auth: true, forbiddenIsAccess: true));

/// A fresh 6-digit game code.
String newDuoCode() => '${100000 + math.Random.secure().nextInt(900000)}';

/// Where the game itself is served (the website's /games/coop/), and its game server.
const String coopBase = String.fromEnvironment('COOP_BASE', defaultValue: 'https://panchayat.world/games/coop/');
const String coopServer = String.fromEnvironment('COOP_WS_URL', defaultValue: 'wss://api.panchayat.world/coop-ws');

/* ---------------- look ---------------- */

const _neon = BoxDecoration(
  gradient: RadialGradient(center: Alignment(-.6, -1), radius: 1.5, colors: [Color(0xFF5B16B8), Color(0xFF1B0738), Color(0xFF07020F)], stops: [0, .45, 1]),
);
const _pink = Color(0xFFFF3D8B);
const _violet = Color(0xFF8B5CF6);
const _lime = Color(0xFFC6FF3D);
const _slides = [
  ('slide-hug.jpg', 'Romantic spots pe saath ruko. Hug & kiss (dono ki marzi se)'),
  ('slide-map.jpg', '10 duniya, 150 levels. Saath me aage badho'),
  ('slide-climb.jpg', 'Ek doosre ke sir pe chadho, partner ko upar phenko'),
  ('slide-love.jpg', 'Couple moments, hearts aur photo'),
  ('slide-level.jpg', 'Missions poore karo. Finish par sawaal ka jawab saath me'),
  ('slide-kiss.jpg', 'Voice chat poore game me ON'),
];
String _msg(Object e, [String d = 'Nahi hua.']) => e is ApiError && e.message.isNotEmpty ? e.message : d;

TextStyle _bold(double size, {Color color = Colors.white, FontWeight w = FontWeight.w900, bool italic = false, double? ls}) =>
    body(size, weight: w, color: color).copyWith(fontStyle: italic ? FontStyle.italic : null, letterSpacing: ls);

class _Pic extends StatelessWidget {
  final String name;
  final String? url;
  final double size;
  final Color ring;
  const _Pic({required this.name, this.url, required this.size, required this.ring});
  @override
  Widget build(BuildContext context) {
    final letter = Center(child: Text(name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(), style: _bold(size * .4)));
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: [_pink, _violet]), boxShadow: [BoxShadow(color: ring, spreadRadius: 2)]),
      clipBehavior: Clip.antiAlias,
      child: url == null || url!.isEmpty ? letter : netImage(cacheWidth: 360, mediaSrc(url!) ?? url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => letter),
    );
  }
}

/* ---------------- start ---------------- */

class DuoStartScreen extends StatefulWidget {
  const DuoStartScreen({super.key});
  @override
  State<DuoStartScreen> createState() => _DuoStartScreenState();
}

class _DuoStartScreenState extends State<DuoStartScreen> with AlwaysDark {
  String _tab = 'play';
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _open(String code) => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => DuoGameScreen(code: code)));

  void _join() {
    final c = _code.text.replaceAll(RegExp(r'\D'), '');
    if (c.length < 6) return showToast(context, 'Partner ka 6-digit code daalo.');
    _open(c);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: const Color(0xFF07020F),
      body: Container(
        decoration: _neon,
        child: ListView(padding: EdgeInsets.fromLTRB(0, top + 8, 0, 40), children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1), border: Border.all(color: Colors.white.withValues(alpha: .2))),
                  child: const Icon(LucideIcons.chevronLeft, color: Colors.white),
                ),
              ),
              const SizedBox(width: 8),
              ShaderMask(
                shaderCallback: (r) => const LinearGradient(colors: [_pink, Color(0xFFFFB347), _lime]).createShader(r),
                child: Text('DUO DASH', style: display(26, weight: FontWeight.w900, color: Colors.white).copyWith(fontStyle: FontStyle.italic)),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.favorite, color: _pink, size: 20),
              const Spacer(),
              Text('DO DIL · EK MISSION', style: _bold(10.5, color: Colors.white.withValues(alpha: .6), ls: 1.5)),
            ]),
          ),
          const _Slideshow(),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .1))),
            child: Row(children: [
              for (final (k, label) in const [('play', 'Play'), ('rank', 'Ranking'), ('guide', 'Guide')])
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _tab = k),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: _tab == k ? const LinearGradient(colors: [_pink, _violet]) : null,
                        boxShadow: _tab == k ? const [BoxShadow(color: Color(0x99FF3D8B), blurRadius: 18, spreadRadius: -4)] : null,
                      ),
                      child: Text(label.toUpperCase(), style: _bold(14, color: _tab == k ? Colors.white : Colors.white60, ls: .6)),
                    ),
                  ),
                ),
            ]),
          ),
          if (_tab == 'play') _play() else if (_tab == 'rank') const _Ranking() else const _Guide(),
        ]),
      ),
    );
  }

  Widget _play() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GestureDetector(
            onTap: () => _open(newDuoCode()),
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(colors: [_pink, Color(0xFFFF6A3D), Color(0xFFFFB347)]),
                boxShadow: const [BoxShadow(color: Color(0xFF8A1846), offset: Offset(0, 6)), BoxShadow(color: Color(0x88FF3D8B), blurRadius: 30, spreadRadius: -6)],
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
                const SizedBox(width: 6),
                Text('START A DUO', style: _bold(19, italic: true, ls: .6)),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Text('Tumhe ek 6-digit code milega. Partner usse judega. Voice chat game me hi chalega.',
              textAlign: TextAlign.center, style: _bold(12.5, color: Colors.white70, w: FontWeight.w700)),
          const SizedBox(height: 12),
          _Matchmaking(onMatched: _open),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(18), border: Border.all(color: _violet.withValues(alpha: .5))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(LucideIcons.users, size: 16, color: _lime),
                const SizedBox(width: 6),
                Text('PARTNER KA CODE', style: _bold(14, ls: .6)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _join(),
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 7, color: _lime),
                    decoration: InputDecoration(
                      hintText: '482193',
                      hintStyle: TextStyle(fontFamily: 'monospace', fontSize: 22, letterSpacing: 4, color: Colors.white.withValues(alpha: .25)),
                      filled: true,
                      fillColor: Colors.black.withValues(alpha: .5),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Opacity(
                  opacity: _code.text.length < 6 ? .4 : 1,
                  child: GestureDetector(
                    onTap: _code.text.length < 6 ? null : _join,
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _violet, borderRadius: BorderRadius.circular(12)),
                      child: Text('JOIN', style: _bold(15)),
                    ),
                  ),
                ),
              ]),
            ]),
          ),
        ]),
      );
}

class _Slideshow extends StatefulWidget {
  const _Slideshow();
  @override
  State<_Slideshow> createState() => _SlideshowState();
}

class _SlideshowState extends State<_Slideshow> {
  int _i = 0;
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 3600), (_) => setState(() => _i = (_i + 1) % _slides.length));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: _pink.withValues(alpha: .6), width: 2),
          boxShadow: const [BoxShadow(color: _pink, blurRadius: 40, spreadRadius: -8)],
        ),
        clipBehavior: Clip.antiAlias,
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: Stack(fit: StackFit.expand, children: [
            for (var k = 0; k < _slides.length; k++)
              AnimatedOpacity(
                opacity: k == _i ? 1 : 0,
                duration: const Duration(milliseconds: 1400),
                curve: Curves.easeOut,
                child: AnimatedScale(
                  scale: k == _i ? 1.08 : 1,
                  duration: const Duration(milliseconds: 1400),
                  curve: Curves.easeOut,
                  child: Image.asset('assets/art/coop/${_slides[k].$1}', fit: BoxFit.cover),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xD9000000), Color(0x1A000000), Colors.transparent])),
            ),
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(99), border: Border.all(color: _lime.withValues(alpha: .4))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(LucideIcons.sparkles, size: 14, color: _lime),
                  const SizedBox(width: 6),
                  Text('NEW · COUPLE GAME', style: _bold(11, color: _lime, ls: 1)),
                ]),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 30,
              child: Text(_slides[_i].$2, style: _bold(15, w: FontWeight.w800).copyWith(shadows: const [Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 2))])),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 12,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var k = 0; k < _slides.length; k++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: k == _i ? 24 : 6,
                    height: 6,
                    decoration: BoxDecoration(color: k == _i ? _pink : Colors.white54, borderRadius: BorderRadius.circular(99)),
                  ),
              ]),
            ),
          ]),
        ),
      );
}

/// Singles: find someone of the other gender who is looking right now; on a match the game opens for both.
class _Matchmaking extends StatefulWidget {
  final void Function(String code) onMatched;
  const _Matchmaking({required this.onMatched});
  @override
  State<_Matchmaking> createState() => _MatchmakingState();
}

class _MatchmakingState extends State<_Matchmaking> {
  DuoMatch? _m;
  bool _askGender = false;
  Timer? _poll, _go;

  @override
  void dispose() {
    _poll?.cancel();
    _go?.cancel();
    if (_m != null) duoMatchLeave().then((_) {}, onError: (_) {});
    super.dispose();
  }

  void _set(DuoMatch m) {
    if (!mounted) return;
    setState(() => _m = m);
    _poll?.cancel();
    if (m.state == 'waiting') {
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => duoMatchStatus().then(_set, onError: (_) {}));
    } else if (m.state == 'matched' && m.code != null) {
      _go ??= Timer(const Duration(milliseconds: 2200), () {
        if (mounted) {
          final c = m.code!;
          _m = null; // matched: don't leave the queue on the way out
          widget.onMatched(c);
        }
      });
    }
  }

  Future<void> _start([String? gender]) async {
    try {
      setState(() => _askGender = false);
      final g = gender ?? SessionScope.read(context).profile?.gender;
      _set(await duoMatchJoin(g == 'male' || g == 'female' ? g : null));
    } catch (e) {
      final t = _msg(e);
      if (RegExp('boy or girl', caseSensitive: false).hasMatch(t)) {
        if (mounted) setState(() => _askGender = true);
      } else if (mounted) {
        showToast(context, t);
      }
    }
  }

  void _stop() {
    _poll?.cancel();
    duoMatchLeave().then((_) {}, onError: (_) {});
    setState(() => _m = null);
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    if (m != null && m.state == 'matched' && m.partner != null) {
      final me = SessionScope.read(context).profile;
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(colors: [_pink.withValues(alpha: .4), _violet.withValues(alpha: .4)]),
          border: Border.all(color: _pink, width: 2),
        ),
        child: Column(children: [
          Text("IT'S A MATCH! 💘", style: display(20, weight: FontWeight.w900, color: _lime).copyWith(fontStyle: FontStyle.italic)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _Pic(name: me?.fullName ?? 'You', url: me?.avatarUrl, size: 54, ring: const Color(0xFFFF7A2F)),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Icon(Icons.favorite, color: _pink, size: 28)),
            _Pic(name: m.partner!.name, url: m.partner!.avatarUrl, size: 54, ring: const Color(0xFF3DA5FF)),
          ]),
          const SizedBox(height: 8),
          Text(m.partner!.name, style: _bold(15, w: FontWeight.w800)),
          Text('Game khul raha hai...', style: _bold(12, color: Colors.white70, w: FontWeight.w500)),
        ]),
      );
    }
    final looking = m != null && (m.state == 'waiting' || m.state == 'matched');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(18), border: Border.all(color: _pink.withValues(alpha: .5))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('💘 SINGLE HO? PARTNER DHOONDO', style: _bold(14, ls: .6)),
        const SizedBox(height: 4),
        Text('Ladke ka match ladki se (aur ladki ka ladke se) jo abhi dhoondh rahe hain. Saath me duniya explore karo!',
            style: _bold(12, color: Colors.white70, w: FontWeight.w500)),
        const SizedBox(height: 12),
        if (_askGender)
          Row(children: [
            Expanded(child: _flat('Main ladka hoon', const Color(0xFFFF7A2F), () => _start('male'))),
            const SizedBox(width: 8),
            Expanded(child: _flat('Main ladki hoon', const Color(0xFF3DA5FF), () => _start('female'))),
          ])
        else if (looking)
          Row(children: [
            const _Ping(),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Dhoondh rahe hain... ${m.waitingSeconds}s', style: _bold(13, w: FontWeight.w700)),
                Text(m.lookingNow > 0 ? '${m.lookingNow} log abhi dhoondh rahe hain' : 'Thoda ruko, koi aata hi hoga', style: _bold(11.5, color: Colors.white60, w: FontWeight.w600)),
              ]),
            ),
            SizedBox(width: 80, child: _flat('Stop', Colors.white.withValues(alpha: .15), _stop, h: 40)),
          ])
        else
          GestureDetector(
            onTap: _start,
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: const LinearGradient(colors: [_pink, _violet])),
              child: Text('FIND A PARTNER', style: _bold(15, italic: true)),
            ),
          ),
      ]),
    );
  }

  Widget _flat(String label, Color c, VoidCallback onTap, {double h = 44}) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: h,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12)),
          child: Text(label.toUpperCase(), style: _bold(13)),
        ),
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
        width: 44,
        height: 44,
        child: Stack(alignment: Alignment.center, children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Transform.scale(
              scale: 1 + _c.value,
              child: Opacity(opacity: (1 - _c.value) * .6, child: Container(decoration: const BoxDecoration(shape: BoxShape.circle, color: _pink))),
            ),
          ),
          const Icon(Icons.favorite, color: _pink, size: 24),
        ]),
      );
}

class _Ranking extends StatefulWidget {
  const _Ranking();
  @override
  State<_Ranking> createState() => _RankingState();
}

class _RankingState extends State<_Ranking> {
  String _period = 'week';
  List<DuoCouple>? _rows;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _rows = null);
    final p = _period;
    try {
      final r = await duoLeaderboard(p);
      if (mounted && p == _period) setState(() => _rows = r);
    } catch (_) {
      if (mounted && p == _period) setState(() => _rows = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget note(String t) => Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .4), borderRadius: BorderRadius.circular(18)),
          child: Text(t, textAlign: TextAlign.center, style: _bold(13, color: Colors.white60, w: FontWeight.w500)),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(LucideIcons.trophy, size: 20, color: Color(0xFFFFD34D)),
          const SizedBox(width: 8),
          Expanded(child: Text('TOP COUPLES', style: _bold(15))),
          for (final p in const ['week', 'all'])
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: GestureDetector(
                onTap: () {
                  if (_period == p) return;
                  _period = p;
                  _load();
                },
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: _period == p ? _lime : Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                  child: Text(p == 'week' ? 'IS HAFTE' : 'ALL TIME', style: _bold(12, color: _period == p ? const Color(0xFF120624) : Colors.white70)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 4),
        Text('Sabse aage wale level se rank, phir stars, phir coins.', style: _bold(11.5, color: Colors.white54, w: FontWeight.w500)),
        const SizedBox(height: 12),
        if (_rows == null) note('Loading...'),
        if (_rows != null && _rows!.isEmpty) note('Abhi koi couple nahi. Sabse pehle tum dono aao!'),
        for (final r in _rows ?? const <DuoCouple>[])
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: r.rank <= 3 ? LinearGradient(colors: [_pink.withValues(alpha: .25), _violet.withValues(alpha: .2)]) : null,
              color: r.rank <= 3 ? null : Colors.white.withValues(alpha: .06),
              border: Border.all(color: r.rank <= 3 ? _pink.withValues(alpha: .5) : Colors.white.withValues(alpha: .1)),
            ),
            child: Row(children: [
              SizedBox(
                width: 28,
                child: Text('${r.rank}',
                    textAlign: TextAlign.center,
                    style: display(20, weight: FontWeight.w900, color: r.rank == 1 ? const Color(0xFFFFD34D) : r.rank <= 3 ? const Color(0xFFFF9AC4) : Colors.white54).copyWith(fontStyle: FontStyle.italic)),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 68,
                height: 40,
                child: Stack(children: [
                  _Pic(name: r.a.name, url: r.a.avatarUrl, size: 40, ring: const Color(0xFFFF7A2F)),
                  Positioned(left: 28, child: _Pic(name: r.b.name, url: r.b.avatarUrl, size: 40, ring: const Color(0xFF3DA5FF))),
                ]),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '${r.a.name} '),
                      const TextSpan(text: '♥', style: TextStyle(color: _pink)),
                      TextSpan(text: ' ${r.b.name}${r.engaged ? ' 💍' : ''}'),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _bold(14.5, w: FontWeight.w800),
                  ),
                  Text('${r.stars} stars · ${r.coins} coins · ${r.coupleMoments} moments', style: _bold(11.5, color: Colors.white60, w: FontWeight.w700)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('L${r.bestLevel}', style: display(18, weight: FontWeight.w900, color: _lime)),
                Text('LEVEL', style: _bold(10, color: Colors.white54, w: FontWeight.w500)),
              ]),
            ]),
          ),
      ]),
    );
  }
}

class _Guide extends StatelessWidget {
  const _Guide();
  static const _items = [
    ('🎯', 'Goal', 'Do log, ek team. Har level ke finish tak dono ko pahunchna hai. Akele koi level khatam nahi hota.'),
    ('🕹️', 'Controls', 'Left: joystick. JUMP, hawa me dobara JUMP (ya x2) = double jump. USE: lever, crate pakadna, partner ko phenkna. Right side drag = camera.'),
    ('🤝', 'Teamwork', 'Partner ke sir pe chadh kar oonchi jagah pahuncho. Partner sir pe ho to USE se upar phenko. Plate pe khade raho, lever khincho, crate dhakelo.'),
    ('💞', 'Couple moments', 'Har level me ek romantic spot hai: dono saath khade ho to hearts! Love button: Wave, Heart, Hug, Kiss. Hug/Kiss sirf tab jab partner Accept kare.'),
    ('📝', 'Missions', 'Har level me 3 missions screen par dikhte hain (coins, no fall, time, hug...). Har mission +5 coins.'),
    ('❓', 'Final question', 'Finish par ek sawaal aata hai. Dono ka sahi jawab = level complete!'),
    ('💍', 'Propose with a ring', 'Love → Propose: apni Bag ki CP ring chuno (Shop se khareedi hui). Partner YES bole to tum Panchayat me CP ban jaate ho, aur game me dono ke haath me wahi ring dikhti hai.'),
    ('💘', 'Single ho?', 'Find a partner: ladka-ladki ka match hota hai jo abhi dhoondh rahe hain. Match hote hi game shuru. Hug, kiss aur propose sirf dono ki marzi se.'),
    ('🎙️', 'Voice & chat', 'Game me voice chat ON rehta hai (sirf tum dono). Chat button se jaldi messages bhejo.'),
    ('📸', 'Photo', 'Photo button se couple photo, seedha downloads me.'),
    ('🏆', 'Ranking', 'Jo couple sabse aage level tak gaya, wo upar. Barabar ho to stars, phir coins.'),
  ];
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(children: [
          for (final (icon, title, text) in _items)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .1))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: LinearGradient(colors: [_pink.withValues(alpha: .4), _violet.withValues(alpha: .4)])),
                  child: Text(icon, style: const TextStyle(fontSize: 22)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title.toUpperCase(), style: _bold(15, color: _lime, ls: .6)),
                    const SizedBox(height: 2),
                    Text(text, style: _bold(13, color: Colors.white.withValues(alpha: .85), w: FontWeight.w600)),
                  ]),
                ),
              ]),
            ),
        ]),
      );
}

/* ---------------- the game ---------------- */

class DuoGameScreen extends StatefulWidget {
  final String code;
  const DuoGameScreen({super.key, required this.code});
  @override
  State<DuoGameScreen> createState() => _DuoGameScreenState();
}

class _DuoGameScreenState extends State<DuoGameScreen> with AlwaysDark {
  DuoSession? _session;
  bool _tried = false;
  WebViewController? _web;
  int _progress = 0;

  // voice
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _ev;
  String _voice = 'off'; // off connecting on error
  bool _micOn = false, _partnerHere = false, _partnerTalking = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    duoSession(widget.code).then((s) {
      if (!mounted) return;
      _session = s;
      unawaited(_connectVoice(s));
    }, onError: (Object e) {
      if (mounted) showToast(context, _msg(e, 'Voice aur ranking abhi band hain. Game khel sakte ho.'));
    }).whenComplete(() {
      if (!mounted) return;
      setState(() => _tried = true);
      _openGame();
    });
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final r = _room, ev = _ev;
    _room = null;
    if (r != null) {
      unawaited(() async {
        await r.disconnect();
        await ev?.dispose();
        await r.dispose();
      }());
    }
    super.dispose();
  }

  void _openGame() {
    final p = SessionScope.read(context).profile;
    final s = _session;
    final q = <String, String>{
      'embed': '1',
      'room': widget.code,
      'name': ((p?.fullName?.isNotEmpty ?? false) ? p!.fullName! : 'Player').characters.take(16).toString(),
      'server': (s?.gameServer?.isNotEmpty ?? false) ? s!.gameServer! : coopServer,
      if (p?.gender == 'female') 'character': 'girl',
      if (p?.gender == 'male') 'character': 'boy',
      if (s != null && s.ticket.isNotEmpty) 'ticket': s.ticket,
      if (s != null && s.rings.isNotEmpty) 'rings': jsonEncode(s.rings),
    };
    final url = Uri.parse('${coopBase}index.html').replace(queryParameters: q);
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('PanchayatApp', onMessageReceived: (m) => _onGameMessage(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
        onPageFinished: (_) {
          // The game talks to its parent page with postMessage; here there is no parent, so pass them to the app.
          _web?.runJavaScript('''
            (function(){
              if (window.__pnBridge) return; window.__pnBridge = true;
              var send = function(d){ try { if (d && d.source === 'panchayat-coop') PanchayatApp.postMessage(JSON.stringify(d)); } catch(e){} };
              window.addEventListener('message', function(e){ send(e.data); });
              try { var pp = window.parent.postMessage.bind(window.parent); window.parent.postMessage = function(d,o){ send(d); try { pp(d,o); } catch(e){} }; } catch(e){}
            })();
          ''');
          if (mounted) setState(() => _progress = 100);
        },
      ))
      ..loadRequest(url);
    setState(() => _web = c);
  }

  void _onGameMessage(String raw) {
    try {
      final d = jsonDecode(raw);
      final type = obj(d)?['type'];
      if (type == 'exit') {
        Navigator.of(context).maybePop();
      } else if (type == 'invite') {
        _share();
      } else if (type == 'photo') {
        showToast(context, 'Photo downloads me save ho gayi.');
      }
    } catch (_) {}
  }

  void _share() => SharePlus.instance.share(ShareParams(title: 'Duo Dash', text: 'Duo Dash khelo mere saath on Panchayat! Code: ${widget.code}'));

  Future<void> _connectVoice(DuoSession s) async {
    if ((s.voiceToken ?? '').isEmpty || (s.voiceUrl ?? '').isEmpty) return;
    setState(() => _voice = 'connecting');
    final r = lk.Room(
      roomOptions: const lk.RoomOptions(
        adaptiveStream: false,
        dynacast: false,
        defaultAudioCaptureOptions: lk.AudioCaptureOptions(echoCancellation: true, noiseSuppression: true, autoGainControl: true),
      ),
    );
    final ev = r.createListener();
    void sync() {
      if (!mounted || _room != r) return;
      final others = r.remoteParticipants.values;
      setState(() {
        _partnerHere = others.isNotEmpty;
        _partnerTalking = others.any((p) => p.isSpeaking);
        _micOn = r.localParticipant?.isMicrophoneEnabled() ?? false;
      });
    }

    ev
      ..on<lk.ParticipantConnectedEvent>((_) => sync())
      ..on<lk.ParticipantDisconnectedEvent>((_) => sync())
      ..on<lk.ActiveSpeakersChangedEvent>((_) => sync())
      ..on<lk.LocalTrackPublishedEvent>((_) => sync())
      ..on<lk.TrackSubscribedEvent>((_) => sync())
      ..on<lk.RoomReconnectedEvent>((_) {
        if (mounted) setState(() => _voice = 'on');
      })
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (mounted && _room == r) setState(() => _voice = 'off');
      });
    _room = r;
    _ev = ev;
    try {
      await r.connect(s.voiceUrl!, s.voiceToken!, connectOptions: const lk.ConnectOptions(autoSubscribe: true));
      if (!mounted || _room != r) {
        await r.disconnect();
        return;
      }
      setState(() => _voice = 'on');
      try {
        await r.localParticipant?.setMicrophoneEnabled(true);
      } catch (_) {}
      sync();
    } catch (_) {
      if (mounted) setState(() => _voice = 'error');
    }
  }

  Future<void> _toggleMic() async {
    final lp = _room?.localParticipant;
    if (lp == null) return;
    final next = !lp.isMicrophoneEnabled();
    try {
      await lp.setMicrophoneEnabled(next);
      if (mounted) setState(() => _micOn = next);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    final ready = _tried && _web != null;
    Widget chip(Widget child, VoidCallback onTap, {Color ring = Colors.white24}) => GestureDetector(
          onTap: onTap,
          child: Container(
            height: 40,
            constraints: const BoxConstraints(minWidth: 40),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(99), border: Border.all(color: ring)),
            child: child,
          ),
        );
    final label = switch (_voice) {
      'on' => _micOn ? 'MIC ON' : 'MIC OFF',
      'connecting' => 'VOICE...',
      'error' => 'VOICE OFFLINE',
      _ => 'VOICE',
    };
    final live = _voice == 'on' && _micOn;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        if (ready) Positioned.fill(child: WebViewWidget(controller: _web!)),
        Positioned(
          left: 8 + pad.left,
          top: 0,
          bottom: 0,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            chip(const Icon(LucideIcons.chevronLeft, color: Colors.white), () => Navigator.of(context).maybePop()),
            const SizedBox(height: 8),
            chip(
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(LucideIcons.copy, size: 16, color: _lime),
                const SizedBox(width: 6),
                Text(widget.code, style: _bold(13, color: _lime, ls: 1.5)),
              ]),
              _share,
              ring: _lime.withValues(alpha: .4),
            ),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 10 + pad.bottom,
          child: Center(
            child: Opacity(
              opacity: _voice == 'on' ? 1 : .7,
              child: GestureDetector(
                onTap: _voice == 'on' ? _toggleMic : null,
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: live ? const Color(0xFF16A34A) : Colors.black.withValues(alpha: .65),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: live ? _lime : Colors.white24, width: 2),
                    boxShadow: live ? const [BoxShadow(color: _lime, blurRadius: 20)] : null,
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (_voice == 'connecting')
                      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    else
                      Icon(_micOn ? LucideIcons.mic : LucideIcons.micOff, size: 20, color: Colors.white),
                    const SizedBox(width: 8),
                    Text(label, style: _bold(13)),
                    if (_voice == 'on') ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: _partnerHere ? _pink : Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                        child: Text(_partnerHere ? (_partnerTalking ? 'Partner bol raha' : 'Partner on') : 'Partner ka wait', style: _bold(10)),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (!ready || _progress < 100)
          IgnorePointer(
            child: Center(
              child: SizedBox(
                width: 320,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('DUO DASH', style: display(26, weight: FontWeight.w900, color: _pink).copyWith(fontStyle: FontStyle.italic)),
                  const SizedBox(height: 4),
                  Text('Loading... $_progress%', style: _bold(13, color: Colors.white.withValues(alpha: .85), w: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      height: 10,
                      color: Colors.white.withValues(alpha: .1),
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: math.max(.04, _progress / 100),
                        child: Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [_lime, _pink]))),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
