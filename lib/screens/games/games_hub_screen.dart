/// "Play together" (components/games/GamesHub.tsx, GameCards.tsx, GameLobby.tsx and the game sheet in GlobalSheets.tsx):
/// the games hub with its Games / Shop / How to play tabs, the game sheet, and the lobby for board games
/// (create a table in a temporary room, or join with a code).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/client.dart';
import '../../api/games_api.dart';
import '../../api/voice_rooms_api.dart' show getRoomById, joinRoom;
import '../../main.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/kit.dart';
import '../chat_screen.dart' show showToast;
import '../market/shop_screen.dart' show ShopScreen;
import '../voice_room_screen.dart' show openRoom;
import 'ludo_screen.dart';
import 'jackaroo_screen.dart';
import 'chess_screen.dart';
import 'hill_screen.dart';
import 'duo_screen.dart';
import 'rmcs_screen.dart';
import 'web_game_screen.dart';

typedef GameInfo = ({String id, String name, String players, String tag, String blurb});

/// The games that can be played (lib/app/data.ts GAMES without the "soon" ones).
const playableGames = <GameInfo>[
  (id: 'coop', name: 'Duo Dash', players: '2 players · couple', tag: 'NEW', blurb: 'Do dil, ek mission. 3D duniya me saath bhaago, ek doosre ko upar uthao, missions poore karo aur finish par sawaal ka jawab saath do. Voice chat, hug, photo aur couple ranking!'),
  (id: 'gaddar', name: 'Gaddaar', players: '4 to 10 players', tag: 'NEW', blurb: 'Gaon ka Gaddaar: ek gaddaar gaon me chhupa hai. Kaam poore karo, sabotage aur surang se bacho, aur Sarpanch ki baithak me gaddaar ko pehchano. Sirf text, bina mic. Bina room ke seedha khelo.'),
  (id: 'hill', name: 'Pahadi Daud', players: 'Solo', tag: 'NEW', blurb: 'Akele khelo: jeep ko pahadi par chadhao, sadak ke coins (10, 5, 10, 5) uthao aur ulat mat jana. Jitne coins uthaoge sab seedha aapke wallet me jayenge.'),
  (id: 'rmcs', name: 'Raja Mantri Chor Sipahi', players: '4 ya 5 players', tag: 'NEW', blurb: 'Raja, Mantri, Sipahi, Chor: chhupe patte, bluff aur point. 4-5 chair ki 3D table par khelo, chat aur emotes ke saath. Code se dost ko bulao.'),
  (id: 'jackaroo', name: 'Jackaroo', players: '2 or 4 players', tag: 'NEW', blurb: 'Ludo with cards instead of dice. Play in teams of two, swap marbles with a Jack and race home together.'),
  (id: 'ludo', name: 'Ludo', players: '2–4 players', tag: 'HOT', blurb: "Roll, race and cut your friends' pieces while you chat."),
  (id: 'chess', name: 'Chess', players: '2 players', tag: '', blurb: 'Classic chess with voice. Challenge a friend or someone in your room.'),
];

GameInfo? gameById(String id) => playableGames.where((g) => g.id == id).firstOrNull;

const gameTagline = {
  'gaddar': 'Gaddaar ko pehchano · 4 se 10',
  'rmcs': 'Chor ko pakdo · 4 ya 5',
  'hill': 'Akele · coins wallet me',
  'jackaroo': 'Patte aur goti · teams',
  'ludo': 'Paansa phenko, ghar pahucho',
  'chess': 'Shatranj · 2 players',
};

/// The square art of a game.
class GameArt extends StatelessWidget {
  final String id;
  final BoxFit fit;
  const GameArt(this.id, {super.key, this.fit = BoxFit.cover});
  @override
  Widget build(BuildContext context) => SvgPicture.asset('assets/art/games/tile-$id.svg', fit: fit);
}

/* ---------------- recently played ---------------- */

const _recentKey = 'panchayat.games.recent.v1';
const _seenKey = 'panchayat.games.seen.v1';

Future<List<String>> readRecentGames() async => (await SharedPreferences.getInstance()).getStringList(_recentKey) ?? const [];
Future<Set<String>> readSeenGames() async {
  final p = await SharedPreferences.getInstance();
  return {...?p.getStringList(_seenKey), ...?p.getStringList(_recentKey)};
}

Future<void> rememberPlayed(String id) async {
  final p = await SharedPreferences.getInstance();
  final recent = [id, ...(p.getStringList(_recentKey) ?? const []).where((x) => x != id)].take(6).toList();
  await p.setStringList(_recentKey, recent);
  await p.setStringList(_seenKey, {...?p.getStringList(_seenKey), id}.toList());
}

/* ---------------- opening a game ---------------- */

/// The game sheet: picture, blurb and the way in.
Future<void> openGameSheet(BuildContext context, String id) async {
  final g = gameById(id);
  if (g == null) return;
  unawaited(rememberPlayed(id));
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: P.ink2,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (sheet) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)))),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                GameArt(g.id),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xCC000000), Colors.transparent]))),
                Positioned(left: 16, right: 16, bottom: 12, child: Text(g.name.toUpperCase(), maxLines: 2, style: display(26, weight: FontWeight.w800, color: Colors.white, height: 1.05))),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Text(g.blurb, style: body(14, color: P.cream.withValues(alpha: .85), height: 1.5)),
          const SizedBox(height: 8),
          Row(children: [
            Text(g.players, style: body(12, color: P.muted)),
            const SizedBox(width: 12),
            Container(width: 6, height: 6, decoration: const BoxDecoration(shape: BoxShape.circle, color: P.speak)),
            const SizedBox(width: 4),
            Text(g.players, style: body(12, color: P.muted)),
          ]),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: () {
              Navigator.of(sheet).pop();
              _play(context, g.id);
            },
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(99)),
              child: Text(
                g.id == 'chess' ? 'Play chess' : (const {'gaddar', 'rmcs', 'coop', 'hill'}.contains(g.id) ? 'Khelo' : 'Play with friends'),
                style: display(16, weight: FontWeight.w800, color: P.onGold),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            switch (g.id) {
              'chess' => 'Watch live chess rooms, join the queue, or play a quick match.',
              'hill' => 'Akele khelo. Jo coins uthaoge wo wallet me jayenge.',
              'coop' => 'Partner ke saath 3D couple game. Voice chat game ke andar hi.',
              'rmcs' => 'Voice room ke table par chalta hai: mic, chat aur emotes ke saath.',
              'gaddar' => 'Koi voice room nahi chahiye. Apna game kholo aur code dost ko do, ya khule game me jud jao.',
              _ => 'Real multiplayer board game. Share the game code with friends. Wins earn 20 EXP.',
            },
            textAlign: TextAlign.center,
            style: body(11, color: P.muted),
          ),
        ]),
      ),
    ),
  );
}

void _play(BuildContext context, String id) {
  switch (id) {
    case 'ludo':
      pushPage(context, const GameLobbyScreen(game: 'ludo'));
    case 'jackaroo':
      pushPage(context, const GameLobbyScreen(game: 'jackaroo'));
    case 'chess':
      pushPage(context, const ChessHubScreen());
    case 'hill':
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const HillScreen()));
    case 'coop':
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const DuoStartScreen()));
    case 'gaddar':
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const WebGameScreen(title: 'Gaddaar')));
    case 'rmcs':
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const RmcsEntranceScreen()));
    default:
      openOtherGame(context, id);
  }
}

/// Games that open their own screen (filled in by games_more.dart).
void Function(BuildContext context, String id) openOtherGame = (context, id) => showToast(context, '${gameById(id)?.name ?? 'This game'} opens on the Panchayat website for now.');

/// Joins a game table by its code: goes into its room, then opens the game.
Future<bool> joinGameByCode(BuildContext context, String code) async {
  try {
    final g = await gameByCode(code);
    if (!context.mounted) return false;
    final room = await getRoomById(g.roomId);
    if (!context.mounted) return false;
    await openRoom(context, room);
    if (!context.mounted) return true;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!context.mounted) return true;
    pushPage(context, g.game == 'JACKAROO' ? JackarooScreen(roomId: g.roomId) : LudoScreen(roomId: g.roomId));
    return true;
  } catch (e) {
    if (context.mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : 'No game with that code.');
    return false;
  }
}

/* ---------------- the hub ---------------- */

class GamesHubScreen extends StatefulWidget {
  const GamesHubScreen({super.key});
  @override
  State<GamesHubScreen> createState() => _GamesHubScreenState();
}

class _GamesHubScreenState extends State<GamesHubScreen> {
  String _tab = 'Games';
  Map<String, int>? _live;
  List<String> _recent = const [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _load());
    readRecentGames().then((r) => mounted ? setState(() => _recent = r) : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await gamesLive();
      if (mounted) setState(() => _live = l);
    } catch (_) {
      if (mounted && _live == null) setState(() => _live = const {});
    }
  }

  Future<void> _open(String id) async {
    await openGameSheet(context, id);
    final r = await readRecentGames();
    if (mounted) setState(() => _recent = r);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final live = _live ?? const <String, int>{};
    final trending = playableGames.where((g) => (live[g.id] ?? 0) > 0).toList()..sort((a, b) => (live[b.id] ?? 0).compareTo(live[a.id] ?? 0));
    final rows = <(String, String, List<GameInfo>)>[
      ('Trending now', 'Abhi sabse zyada khele ja rahe', trending),
      ('Recently played', 'Jo aapne pichli baar khele', [for (final id in _recent) ?gameById(id)]),
      ('New games', 'Naye aaye hain', playableGames.where((g) => g.tag == 'NEW').toList()),
      ('Multiplayer', 'Dosto ke saath khelo', playableGames.where((g) => const ['coop', 'gaddar', 'rmcs', 'ludo', 'jackaroo'].contains(g.id)).toList()),
      ('Quick games', 'Jaldi shuru, jaldi khatam', playableGames.where((g) => const ['chess', 'ludo', 'hill'].contains(g.id)).toList()),
    ].where((r) => r.$3.isNotEmpty).toList();
    return Scaffold(
      backgroundColor: P.ink,
      body: Container(
        decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -1.1), radius: 1.4, colors: [Color(0xFF3A1D5C), Color(0xFF16101F), P.ink], stops: [0, .55, 1])),
        child: ListView(padding: EdgeInsets.fromLTRB(0, top + 8, 0, 40), children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .08), border: Border.all(color: Colors.white12)),
                  child: const Icon(LucideIcons.chevronLeft, color: P.cream),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Play together', style: display(22, weight: FontWeight.w900)),
                  Text('Games jo Panchayat ko zinda rakhte hain', style: body(11.5, color: P.cream.withValues(alpha: .6))),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white10))),
            child: Row(children: [
              for (final t in const ['Games', 'Shop', 'How to play'])
                GestureDetector(
                  onTap: () => setState(() => _tab = t),
                  child: Container(
                    margin: const EdgeInsets.only(right: 20),
                    padding: const EdgeInsets.only(top: 8, bottom: 10),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _tab == t ? const Color(0xFFC9A7FF) : Colors.transparent, width: 3))),
                    child: Text(t.toUpperCase(), style: display(13, weight: FontWeight.w800, color: _tab == t ? const Color(0xFFC9A7FF) : P.cream.withValues(alpha: .55)).copyWith(letterSpacing: .6)),
                  ),
                ),
            ]),
          ),
          if (_tab == 'Games') ...[
            const SizedBox(height: 16),
            _HeroCard(game: gameById('gaddar')!, hero: 'gaddar', live: live['gaddar'], onOpen: () => _open('gaddar')),
            const SizedBox(height: 12),
            _HeroCard(game: gameById('rmcs')!, hero: 'rmcs', live: live['rmcs'], onOpen: () => _open('rmcs')),
            if (_live == null && rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Spinner())),
            for (final (title, sub, list) in rows) ...[
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: display(17, weight: FontWeight.w800)),
                  Text(sub, style: body(11.5, color: P.muted)),
                ]),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 236,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => SizedBox(width: 168, child: _GameTile(game: list[i], live: live[list[i].id], onOpen: () => _open(list[i].id))),
                ),
              ),
            ],
          ],
          if (_tab == 'Shop')
            Container(
              margin: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4A2A14), Color(0xFF241812)]),
                border: Border.all(color: P.gold.withValues(alpha: .25)),
              ),
              child: Column(children: [
                const Text('🛍️', style: TextStyle(fontSize: 40)),
                const SizedBox(height: 8),
                Text('Gaon ki dukaan', style: display(18, weight: FontWeight.w800, color: P.gold)),
                const SizedBox(height: 4),
                Text('Gaddaar ke liye naye turban, kurte aur nishaan jald aa rahe hain. Tab tak app ki dukaan me frame, entry aur badge dekho.',
                    textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .75))),
                const SizedBox(height: 16),
                GestureDetector(
                  onTap: () => pushPage(context, const ShopScreen()),
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(gradient: const LinearGradient(colors: [P.goldLight, P.goldDeep]), borderRadius: BorderRadius.circular(99)),
                    child: Text('Dukaan kholo', style: display(14, weight: FontWeight.w800, color: P.onGold)),
                  ),
                ),
              ]),
            ),
          if (_tab == 'How to play')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: Column(children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white10)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('🛖 Gaon ka Gaddaar', style: display(16, weight: FontWeight.w800, color: P.gold)),
                    const SizedBox(height: 4),
                    Text('Kaam poore karo, gaddaar ko pehchano. Mic band, sirf text. Roles, sabotage, surang, maps aur tips ka poora guide:',
                        style: body(13, color: P.cream.withValues(alpha: .8), height: 1.5)),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: () => pushPage(context, const GaddarGuideScreen()),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                        child: Text('📖 Poora guide kholo', style: display(14, weight: FontWeight.w800, color: P.ink)),
                      ),
                    ),
                  ]),
                ),
                for (final (icon, name, text) in const [
                  ('👑', 'Raja Mantri Chor Sipahi', 'Chhupe patte: Raja 1000, Mantri 800, Sipahi 500, Chor 0. Mantri ko Chor pehchanna hai, warna Chor uske 800 le jata hai. 4-5 chair ki 3D table, mic, chat aur emotes.'),
                  ('🎲', 'Ludo', 'Paansa phenko, 6 aaye to goti nikalo, doosre ki goti kaato aur sabse pehle ghar pahucho. 2 se 4 players.'),
                  ('🃏', 'Jackaroo', 'Ludo jaisa, par paanse ki jagah patte. Do-do ki team, Jack se goti badlo. 2 ya 4 players.'),
                  ('♟️', 'Chess', 'Dost ya room ke kisi aur se shatranj khelo, voice ke saath.'),
                ])
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .04), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withValues(alpha: .05))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('$icon $name', style: display(14, weight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(text, style: body(12.5, color: P.cream.withValues(alpha: .7), height: 1.5)),
                    ]),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  final GameInfo game;
  final int? live;
  const _Status({required this.game, this.live});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 4, runSpacing: 4, children: [
        if (game.tag == 'NEW') _pill('NEW', const Color(0xFF3FBF7F), Colors.white),
        if (game.tag == 'HOT') _pill('🔥 HOT', P.coral, Colors.white),
        if ((live ?? 0) > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 6, height: 6, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF7DFF9A))),
              const SizedBox(width: 4),
              Text('$live khel rahe', style: body(9, weight: FontWeight.w900, color: Colors.white)),
            ]),
          ),
      ]);

  Widget _pill(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: body(9, weight: FontWeight.w900, color: fg)),
      );
}

class _HeroCard extends StatelessWidget {
  final GameInfo game;
  final String hero;
  final int? live;
  final VoidCallback onOpen;
  const _HeroCard({required this.game, required this.hero, required this.live, required this.onOpen});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onOpen,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Colors.white.withValues(alpha: .25)),
            boxShadow: const [BoxShadow(color: Color(0xB3FF3D8B), blurRadius: 40, offset: Offset(0, 18), spreadRadius: -18)],
          ),
          child: AspectRatio(
            aspectRatio: 16 / 8.2,
            child: Stack(fit: StackFit.expand, children: [
              SvgPicture.asset('assets/art/games/hero-$hero.svg', fit: BoxFit.cover),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xBF000000), Colors.transparent], stops: [0, .6]))),
              Positioned(left: 8, top: 8, child: _Status(game: game, live: live)),
              Positioned(
                left: 16,
                right: 12,
                bottom: 12,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(game.id == 'gaddar' ? 'Gaon ka Gaddaar' : game.name, style: display(22, weight: FontWeight.w900, color: Colors.white)),
                      Text(gameTagline[game.id] ?? game.players, style: body(12, color: Colors.white.withValues(alpha: .85))),
                    ]),
                  ),
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(99)),
                    child: Row(children: [
                      const Icon(Icons.play_arrow_rounded, size: 18, color: P.onGold),
                      const SizedBox(width: 4),
                      Text('Play now', style: display(14, weight: FontWeight.w900, color: P.onGold)),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      );
}

class _GameTile extends StatelessWidget {
  final GameInfo game;
  final int? live;
  final VoidCallback onOpen;
  const _GameTile({required this.game, required this.live, required this.onOpen});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onOpen,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: pnCard(radius: 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(
              aspectRatio: 1.25,
              child: Stack(fit: StackFit.expand, children: [
                GameArt(game.id),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xB3000000), Colors.transparent], stops: [0, .6]))),
                Positioned(left: 8, top: 8, right: 8, child: _Status(game: game, live: live)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(game.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(15, weight: FontWeight.w900)),
                Text(gameTagline[game.id] ?? game.players, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, color: P.cream.withValues(alpha: .55))),
                const SizedBox(height: 8),
                Container(
                  height: 32,
                  decoration: BoxDecoration(gradient: const LinearGradient(colors: [P.coral, Color(0xFFFF7FA8)]), borderRadius: BorderRadius.circular(99)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.play_arrow_rounded, size: 16, color: Colors.white),
                    const SizedBox(width: 2),
                    Text('Play now', style: display(12, weight: FontWeight.w900, color: Colors.white)),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      );
}

/* ---------------- the lobby for Ludo and Jackaroo ---------------- */

class GameLobbyScreen extends StatefulWidget {
  final String game; // ludo | jackaroo
  const GameLobbyScreen({super.key, required this.game});
  @override
  State<GameLobbyScreen> createState() => _GameLobbyScreenState();
}

class _GameLobbyScreenState extends State<GameLobbyScreen> with SingleTickerProviderStateMixin {
  final _code = TextEditingController();
  String? _busy;
  int _stake = 0;
  late final _shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 4000))..repeat();

  bool get _ludo => widget.game == 'ludo';
  String get _title => _ludo ? 'Ludo' : 'Jackaroo';
  String get _blurb => _ludo
      ? 'Classic Ludo with friends. Roll a 6 to start, cut their tokens, race home. Talk on voice while you play.'
      : 'Ludo with cards instead of dice. Play in teams of two, swap marbles with a Jack and race home together.';

  @override
  void dispose() {
    _code.dispose();
    _shine.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy != null) return;
    setState(() => _busy = 'create');
    final name = SessionScope.read(context).profile?.fullName;
    try {
      final room = await createTableRoom("${name?.isNotEmpty == true ? name : 'My'}'s $_title table");
      try {
        await joinRoom(room.id);
      } catch (_) {
        // A failed join is retried when the room opens.
      }
      if (_ludo) {
        await ludoOpen(room.id, _stake);
      } else {
        await jackarooOpen(room.id);
      }
      if (!mounted) return;
      final nav = Navigator.of(context, rootNavigator: true);
      final outer = nav.context;
      nav.pop();
      if (!outer.mounted) return;
      await openRoom(outer, room);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!outer.mounted) return;
      pushPage(outer, _ludo ? LudoScreen(roomId: room.id) : JackarooScreen(roomId: room.id));
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't make a table.");
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _join() async {
    final c = _code.text.trim().toUpperCase();
    if (c.length < 4) return showToast(context, 'Enter the table code your friend shared.');
    setState(() => _busy = 'join');
    final nav = Navigator.of(context, rootNavigator: true);
    final ok = await joinGameByCode(nav.context, c);
    if (mounted) setState(() => _busy = null);
    if (ok && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: const Color(0xFF16101F),
      body: Container(
        decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [Color(0xFF3A1D5C), Color(0xFF16101F)], stops: [0, .6])),
        child: ListView(padding: EdgeInsets.fromLTRB(16, top + 8, 16, 40), children: [
          Row(children: [
            GestureDetector(
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .4)),
                child: const Icon(LucideIcons.chevronLeft, color: P.cream),
              ),
            ),
            const SizedBox(width: 8),
            Text(_title, style: display(20, weight: FontWeight.w800)),
          ]),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: P.gold.withValues(alpha: .25)), borderRadius: BorderRadius.circular(28)),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(fit: StackFit.expand, children: [
                  GameArt(widget.game),
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xD9000000), Color(0x1A000000), Colors.transparent]))),
                  AnimatedBuilder(
                    animation: _shine,
                    builder: (_, _) => FractionalTranslation(
                      translation: Offset(-.3 + (_shine.value * 1.6).clamp(0.0, 1.0) * 1.6, 0),
                      child: Transform.rotate(
                        angle: .2,
                        child: FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: .14, child: Container(color: Colors.white.withValues(alpha: .15))),
                      ),
                    ),
                  ),
                  Positioned(left: 16, right: 16, bottom: 12, child: Text(_blurb, style: body(13, color: P.cream.withValues(alpha: .9), height: 1.35))),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (_ludo) ...[
            Text('STAKE · WINNER TAKES THE POT', style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .6)).copyWith(letterSpacing: 1.4)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final v in ludoStakes)
                GestureDetector(
                  onTap: () => setState(() => _stake = v),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: _stake == v ? P.gold : Colors.black.withValues(alpha: .3),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: _stake == v ? P.gold : Colors.white10),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (v > 0) ...[const CoinIcon(size: 14), const SizedBox(width: 4)],
                      Text(v == 0 ? 'Free' : inr(v), style: body(12.5, weight: FontWeight.w700, color: _stake == v ? P.ink : P.cream)),
                    ]),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
          ],
          GestureDetector(
            onTap: _busy != null ? null : _create,
            child: Opacity(
              opacity: _busy != null ? .6 : 1,
              child: Container(
                height: 56,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [P.coral, P.gold]),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [BoxShadow(color: Color(0xB3F4515B), blurRadius: 30, offset: Offset(0, 8), spreadRadius: -8)],
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (_busy == 'create')
                    const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  else
                    const Icon(LucideIcons.plus, color: Colors.white),
                  const SizedBox(width: 8),
                  Text('Create a table', style: body(16, weight: FontWeight.w800, color: Colors.white)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('You get a code to share. Invite friends from chat, or they join with the code.', textAlign: TextAlign.center, style: body(11.5, color: P.muted)),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: P.surface.withValues(alpha: .8), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(LucideIcons.hash, size: 16, color: P.gold),
                const SizedBox(width: 6),
                Text('Join with a code', style: body(13, weight: FontWeight.w700)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _code,
                    onChanged: (_) => setState(() {}),
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                      LengthLimitingTextInputFormatter(8),
                      TextInputFormatter.withFunction((o, n) => n.copyWith(text: n.text.toUpperCase())),
                    ],
                    style: const TextStyle(fontFamily: 'Courier', fontSize: 18, letterSpacing: 5, color: P.cream),
                    decoration: InputDecoration(
                      hintText: 'e.g. K7Q2MX',
                      hintStyle: body(16, color: P.muted.withValues(alpha: .6)),
                      filled: true,
                      fillColor: Colors.black.withValues(alpha: .3),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white10)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: _busy != null || _code.text.length < 4 ? null : _join,
                  child: Opacity(
                    opacity: _busy != null || _code.text.length < 4 ? .5 : 1,
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: const Color(0xFF7B5CFF), borderRadius: BorderRadius.circular(12)),
                      child: _busy == 'join'
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : Text('Join', style: body(14, weight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
                ),
              ]),
            ]),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .04), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withValues(alpha: .05))),
            child: Row(children: [
              const Icon(LucideIcons.users, size: 20, color: P.speak),
              const SizedBox(width: 12),
              Expanded(child: Text('2 to 4 players. Everyone at the table can talk on voice while you play. Wins earn EXP.', style: body(12, color: P.cream.withValues(alpha: .75), height: 1.35))),
            ]),
          ),
        ]),
      ),
    );
  }
}

/* ---------------- Gaddaar guide ---------------- */

class GaddarGuideScreen extends StatefulWidget {
  const GaddarGuideScreen({super.key});
  @override
  State<GaddarGuideScreen> createState() => _GaddarGuideScreenState();
}

class _GaddarGuideScreenState extends State<GaddarGuideScreen> {
  String _tab = 'Basics';

  static const _content = <String, List<(String, String, String)>>{
    'Basics': [
      ('🛖', 'Khel kya hai', 'Gaon me 4 se 10 log. Sab gaonwale hain, par ek (ya do) chhupa Gaddaar hai. Gaonwale kaam poore karte hain, Gaddaar unhe rokta hai.'),
      ('✅', 'Gaonwale kaise jeetein', 'Saare kaam poore karo, ya Sarpanch ki baithak me vote karke Gaddaar ko gaon se nikaalo.'),
      ('😈', 'Gaddaar kaise jeete', 'Gaonwalon ko pakdo, sabotage karo, surang se bhaago, aur itne log kam karo ki Gaddaar barabar ho jaaye.'),
      ('🔔', 'Baithak', 'Koi gira hua mile to report karo, ya ghanti bajao. Sab milke baat karte hain (sirf text) aur vote dete hain.'),
    ],
    'Roles': [
      ('🧑‍🌾', 'Gaonwala', 'Kaam karo, dhyan rakho kaun kahan tha, baithak me sach bolo.'),
      ('🦹', 'Gaddaar', 'Kaam ka naatak karo, chhupke pakdo, sabotage aur surang se dhokha do.'),
      ('👮', 'Chaukidar', 'Kuch modes me: ek baar kisi ko jaanch sakta hai.'),
    ],
    'Controls': [
      ('🕹️', 'Chalna', 'Baayein taraf ka joystick ghumao.'),
      ('✋', 'Kaam / Use', 'Kaam ke paas jao aur Use dabao.'),
      ('📣', 'Report', 'Gira hua gaonwala dikhe to Report dabao.'),
      ('🗺️', 'Naksha', 'Upar naksha dabake dekho kaun sa kaam kahan hai.'),
    ],
    'Maps': [
      ('🌾', 'Khet', 'Khule khet, kuan aur bail-gaadi. Dekhna aasaan, chhupna mushkil.'),
      ('🏘️', 'Basti', 'Tang galiyan, ghar aur chaupal. Gaddaar ke liye achhi jagah.'),
    ],
    'Tips': [
      ('👀', 'Saath raho', 'Akele mat ghoomo. Do-teen log saath ho to Gaddaar darta hai.'),
      ('🧠', 'Yaad rakho', 'Kaun kis kaam par tha, ye yaad rakho. Baithak me kaam aata hai.'),
      ('🤐', 'Jaldi vote mat do', 'Pehle sab ki suno, phir vote do. Galat aadmi nikla to Gaddaar khush.'),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: const Color(0xFF120D0A),
      body: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A2412), Color(0xFF120D0A)])),
        child: Column(children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, top + 12, 16, 4),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('📖 Kaise khelte hain', style: display(20, weight: FontWeight.w800, color: P.gold)),
                  Text('Gaon ka Gaddaar: 4 se 10 dost, ek gaddaar, ek gaon.', style: body(12, color: P.cream.withValues(alpha: .65))),
                ]),
              ),
              GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .4)),
                  child: const Icon(LucideIcons.x, color: P.cream, size: 20),
                ),
              ),
            ]),
          ),
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), children: [
              for (final t in _content.keys)
                GestureDetector(
                  onTap: () => setState(() => _tab = t),
                  child: Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _tab == t ? P.gold : Colors.white10, borderRadius: BorderRadius.circular(99)),
                    child: Text(t, style: body(13, weight: FontWeight.w700, color: _tab == t ? P.ink : P.cream.withValues(alpha: .8))),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
              for (final (icon, title, text) in _content[_tab]!)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Text(icon, style: const TextStyle(fontSize: 20)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(title, style: display(15, weight: FontWeight.w800, color: P.gold))),
                    ]),
                    const SizedBox(height: 6),
                    Text(text, style: body(13, color: P.cream.withValues(alpha: .85), height: 1.5)),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
