/// Home, section for section the same as the website's components/home/HomeScreen.tsx:
/// TopBar (logo, coins, bell, avatar) + download ribbon, Greeting with the two tiles, Newbie welcome rooms,
/// Official rooms, Shortcuts, Game Modes, Popular rooms and Trending voice rooms.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/market/ui/ranking_screen.dart';
import 'package:panchayat/features/social/ui/friends_screen.dart';
import 'package:panchayat/features/social/ui/notifications_sheet.dart';
import 'package:panchayat/features/social/ui/tasks_sheet.dart';
import 'package:panchayat/features/market/ui/wallet_sheet.dart';
import 'package:panchayat/features/home/ui/duo_promo.dart';
import 'package:panchayat/features/home/ui/spy_promo.dart';
import 'package:panchayat/features/newbie/ui/newbie_rooms.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_cards.dart';
import 'package:panchayat/features/voice_rooms/ui/room_placeholder.dart';
import 'package:panchayat/features/festival/festival.dart' show FestivalBanner, FestivalLogo;
import 'package:panchayat/features/shell/ui/shell.dart';
import 'package:panchayat/features/voice_rooms/ui/create_room_screen.dart';
import 'package:panchayat/features/discover/ui/event_center_screen.dart';
import 'package:panchayat/features/games/ui/games_hub_screen.dart';


class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final rooms = RoomsScope.of(context);
    final top = MediaQuery.paddingOf(context).top;
    // The web hides its "download the app" ribbon inside the app (AppDownloadBanner: isNativeApp); this is the app.
    const banner = false;
    final headerH = top + 60;
    return Stack(children: [
      RefreshIndicator(
        color: P.gold,
        edgeOffset: headerH,
        onRefresh: () => Future.wait([rooms.refreshAll(), session.refresh()]),
        child: ListView(
          padding: EdgeInsets.only(top: headerH, bottom: 100 + MediaQuery.paddingOf(context).bottom),
          children: [
            const _Greeting(),
            const SpyPromo(),
            const DuoPromo(),
            FestivalBanner(onOpen: () => TabScope.of(context).setTab(1)),
            const NewbieRoomsSection(),
            if (rooms.official.isNotEmpty) ...[
              const SizedBox(height: 32),
              const SectionTitle('Official rooms'),
              _CardRow(rooms.official),
            ],
            const _Shortcuts(),
            const _GameModes(),
            const SizedBox(height: 32),
            SectionTitle('Popular rooms', action: 'See all', onAction: () => TabScope.of(context).setTab(1)),
            if (rooms.popular.isEmpty)
              EmptyNote(icon: Icons.podcasts_rounded, text: 'Nobody is in a room right now. Start one and call your friends.', action: 'Start a room', onAction: () => pushPage(context, const CreateRoomScreen()))
            else
              for (final r in rooms.popular) RoomRow(room: r, onTap: () => openRoom(context, r)),
            if (rooms.trending.isNotEmpty) ...[
              const SizedBox(height: 32),
              const SectionTitle('Trending voice rooms'),
              _CardRow(rooms.trending),
            ],
          ],
        ),
      ),
      Positioned(left: 0, right: 0, top: 0, child: _TopBar(height: headerH, top: top, banner: banner)),
    ]);
  }
}

/// The sticky header: a dark fade so the page scrolls under it.
class _TopBar extends StatelessWidget {
  final double height, top;
  final bool banner;
  const _TopBar({required this.height, required this.top, required this.banner});

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final rooms = RoomsScope.of(context);
    return Container(
      height: height,
      padding: EdgeInsets.only(top: top),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface.withValues(alpha: 0.95), P.surface.withValues(alpha: 0.85), Color(0x66160B1E)]),
      ),
      child: Column(children: [
        SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Padding(padding: const EdgeInsets.only(top: 6), child: Transform.translate(offset: const Offset(-4, 0), child: FestivalLogo(height: 38, child: Image.asset('assets/brand/logo.png', width: 114)))),
              const Spacer(),
              CoinPill(coins: s.coins, onTap: () => openWallet(context)),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => openNotifications(context),
                child: Container(width: 40, height: 40, decoration: pnGlass(), child: Icon(Icons.notifications_none_rounded, size: 21, color: P.cream)),
              ),
              const SizedBox(width: 8),
              GestureDetector(onTap: () => TabScope.of(context).setTab(4), child: Avatar(url: s.profile?.avatarUrl, size: 34)),
            ]),
          ),
        ),
        if (banner) _DownloadRibbon(text: rooms.status!.apkBannerText.trim(), soon: rooms.status!.apkBannerSoon.trim()),
      ]),
    );
  }
}

/// The running ribbon under the header (components/system/AppDownloadBanner.tsx), scrolling every 16 s.
class _DownloadRibbon extends StatefulWidget {
  final String text, soon;
  const _DownloadRibbon({required this.text, required this.soon});

  @override
  State<_DownloadRibbon> createState() => _DownloadRibbonState();
}

class _DownloadRibbonState extends State<_DownloadRibbon> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 16))..repeat();
  bool _closed = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _run() => Padding(
        padding: const EdgeInsets.only(right: 24),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(widget.text),
          if (widget.soon.isNotEmpty) ...[const SizedBox(width: 24), Text(widget.soon, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFFFD98A)))],
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (_closed) return const SizedBox(height: 42);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Container(
        height: 34,
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xF54C188C), Color(0xEB8428A0), Color(0xE0BE3C8C)], stops: [0, .55, 1]),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: P.goldLight.withValues(alpha: .55)),
          boxShadow: const [BoxShadow(color: Color(0xB3963CDC), blurRadius: 16, offset: Offset(0, 4), spreadRadius: -4)],
        ),
        child: Row(children: [
          Expanded(
            child: ClipRect(
              child: DefaultTextStyle(
                style: body(11.5, weight: FontWeight.w700, color: Colors.white).copyWith(shadows: [Shadow(color: P.surface.withValues(alpha: 0.6), offset: Offset(0, 1), blurRadius: 1)]),
                child: LayoutBuilder(builder: (context, box) {
                  return AnimatedBuilder(
                    animation: _c,
                    builder: (_, child) => OverflowBox(
                      alignment: Alignment.centerLeft,
                      maxWidth: double.infinity,
                      child: _Marquee(progress: _c.value, child: child!),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [_run(), _run()]),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.cream, Color(0xFFF0C66A)]),
              borderRadius: BorderRadius.circular(99),
              boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.download_rounded, size: 12, color: Color(0xFF5B1FA8)),
              const SizedBox(width: 4),
              Text('Download', style: body(11, weight: FontWeight.w800, color: const Color(0xFF5B1FA8))),
            ]),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: () => setState(() => _closed = true),
            child: SizedBox(width: 24, height: 24, child: Icon(Icons.close_rounded, size: 14, color: P.cream.withValues(alpha: .7))),
          ),
        ]),
      ),
    );
  }
}

/// Moves its child left by half its own width over one loop (the two copies make it seamless).
class _Marquee extends SingleChildRenderObjectWidget {
  final double progress;
  const _Marquee({required this.progress, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMarquee(progress);

  @override
  void updateRenderObject(BuildContext context, _RenderMarquee r) => r.progress = progress;
}

class _RenderMarquee extends RenderProxyBox {
  double _progress;
  _RenderMarquee(this._progress);
  set progress(double v) {
    _progress = v;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    context.paintChild(child!, offset.translate(-child!.size.width / 2 * _progress, 0));
  }
}

/// "Suprabhat, Aryan 🙏", the line under it, and the two tiles.
class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) {
    final p = SessionScope.of(context).profile;
    final first = (p?.fullName ?? '').trim().split(RegExp(r'\s+')).first;
    final hour = DateTime.now().hour;
    final when = hour < 12
        ? 'Suprabhat'
        : hour < 17
            ? 'Namaste'
            : hour < 21
                ? 'Shubh sandhya'
                : 'Shubh ratri';
    final h1 = display(26, weight: FontWeight.w900, letterSpacing: -.6, height: 1.25);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(TextSpan(style: h1, children: [
          TextSpan(text: '$when, '),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (r) => LinearGradient(colors: [P.goldLight, P.goldDeep]).createShader(r),
              child: Text(first.isEmpty ? 'dost' : first, style: h1.copyWith(color: Colors.white)),
            ),
          ),
          const TextSpan(text: ' 🙏'),
        ])),
        const SizedBox(height: 4),
        Text('Aaj kya karein? Gaddaar pakdo ya kisi room me baat karo.', style: body(13, color: P.cream.withValues(alpha: .65))),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: _QuickTile(
              title: 'Gaddaar khelo',
              sub: 'Bina room, seedha game',
              tag: 'Game',
              art: 'assets/art/hut3d.svg',
              colors: [Color(0xFFFF6A3D), Color(0xFFD9264F), P.surface2],
              glow: const Color(0x8CFF6A3D),
              onTap: () => openGameSheet(context, 'gaddar'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _QuickTile(
              title: 'Rooms me jao',
              sub: 'Live baat-cheet',
              tag: 'Live',
              live: true,
              art: 'assets/art/mic3d.svg',
              colors: [Color(0xFF8B5CF6), Color(0xFF5B2BD6), P.surface2],
              glow: const Color(0x8C8B5CF6),
              onTap: () => TabScope.of(context).setTab(1),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _QuickTile extends StatefulWidget {
  final String title, sub, tag, art;
  final bool live;
  final List<Color> colors;
  final Color glow;
  final VoidCallback onTap;
  const _QuickTile({required this.title, required this.sub, required this.tag, required this.art, this.live = false, required this.colors, required this.glow, required this.onTap});

  @override
  State<_QuickTile> createState() => _QuickTileState();
}

class _QuickTileState extends State<_QuickTile> with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat(reverse: true);

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 132,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: widget.colors),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: P.fg(.2)),
            boxShadow: [BoxShadow(color: widget.glow, blurRadius: 28, offset: const Offset(0, 14), spreadRadius: -14)],
          ),
          child: Stack(children: [
            // soft light
            Positioned(
              top: -40,
              right: -32,
              child: Container(
                width: 128,
                height: 128,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [P.fg(.25), P.fg(0)])),
              ),
            ),
            // dotted texture, fading out downwards
            Positioned.fill(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black, Colors.transparent], stops: [0, .7]).createShader(r),
                child: Opacity(opacity: .18, child: CustomPaint(painter: _Dots())),
              ),
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 88,
              child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0x73000000), Colors.transparent]))),
            ),
            // the 3D icon, tilted and floating
            Positioned(
              top: -4,
              right: -8,
              child: AnimatedBuilder(
                animation: _float,
                builder: (_, child) {
                  final t = Curves.easeInOut.transform(_float.value);
                  return Transform.translate(offset: Offset(0, -4 * t), child: Transform.rotate(angle: (8 - 4 * t) * pi / 180, child: child));
                },
                child: SvgPicture.asset(widget.art, width: 74, height: 74),
              ),
            ),
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.fg(.25))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.live) ...[const LiveDot(color: Color(0xFF4ADE80)), const SizedBox(width: 4)],
                  Text(widget.tag.toUpperCase(), style: body(9.5, weight: FontWeight.w900, color: Colors.white, letterSpacing: 1.33)),
                ]),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 14,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.title,
                    maxLines: 1,
                    softWrap: false,
                    style: display(16.5, weight: FontWeight.w900, color: Colors.white, height: 1.25).copyWith(shadows: const [Shadow(color: Color(0x59000000), blurRadius: 6, offset: Offset(0, 2))])),
                const SizedBox(height: 4),
                Text(widget.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w600, color: P.cream.withValues(alpha: .85))),
              ]),
            ),
          ]),
        ),
      );
}

class _Dots extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xE6FFFFFF);
    for (var y = 6.0; y < size.height; y += 12) {
      for (var x = 6.0; x < size.width; x += 12) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots old) => false;
}

/// Ranking, Tasks and Friends: gem icons in glass cards.
class _Shortcuts extends StatefulWidget {
  const _Shortcuts();

  @override
  State<_Shortcuts> createState() => _ShortcutsState();
}

class _ShortcutsState extends State<_Shortcuts> {
  bool _events = false;

  @override
  void initState() {
    super.initState();
    eventCenterOn().then((on) => mounted && on ? setState(() => _events = true) : null);
  }

  void _openEvents() {
    final tabs = TabScope.of(context);
    pushPage(context, EventCenterScreen(onGoRooms: () => tabs.setTab(1)));
  }

  @override
  Widget build(BuildContext context) {
    final items = [
      // No Daily shortcut (the web removed it, e6497a3): the daily login opens by itself once a day
      if (_events) ('Events', 'assets/art/shortcut-events.svg', true),
      ('Ranking', 'assets/art/shortcut-ranking.svg', false),
      ('Tasks', 'assets/art/shortcut-tasks.svg', true),
      ('Friends', 'assets/art/shortcut-friends.svg', false),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(children: [
        for (final (i, (label, art, dot)) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: () => switch (label) {
                'Events' => _openEvents(),
                'Ranking' => pushPage(context, const RankingScreen()),
                'Tasks' => openTasks(context),
                _ => pushPage(context, const FriendsScreen()),
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                clipBehavior: Clip.antiAlias,
                decoration: pnCard(),
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                  Positioned(
                    top: -46,
                    child: Container(width: 64, height: 64, decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [P.gold.withValues(alpha: .15), P.gold.withValues(alpha: 0)]))),
                  ),
                  Column(children: [
                    SizedBox(
                      width: 54,
                      height: 54,
                      child: Stack(clipBehavior: Clip.none, children: [
                        if (art.isEmpty) const SizedBox(width: 54, height: 54, child: Center(child: Text('🎁', style: TextStyle(fontSize: 34)))) else SvgPicture.asset(art, width: 54, height: 54),
                        if (label == 'Friends')
                          Positioned.fill(
                            child: Center(
                              child: SizedBox(
                                width: 40,
                                height: 22,
                                child: Stack(children: [
                                  for (final x in const [0.0, 18.0]) Positioned(left: x, child: Avatar(size: 22, ring: P.gold, key: ValueKey(x))),
                                ]),
                              ),
                            ),
                          ),
                        if (dot)
                          Positioned(
                            top: 0,
                            right: 0,
                            child: Container(width: 10, height: 10, decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle, border: Border.all(color: P.ink2, width: 2))),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    Text(label, style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .9), letterSpacing: .3)),
                  ]),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

/// The game cards row (components/games/GameCards.tsx GameMini) and "Sab games".
class _GameModes extends StatelessWidget {
  const _GameModes();

  static const _games = [
    ('Gaddaar', 'game-gaddaar', 'NEW', 'gaddar'),
    ('Pahadi Daud', 'game-pahadi-daud', 'NEW', 'hill'),
    ('Raja Mantri Chor Sipahi', 'game-raja-mantri-chor-sipahi', 'NEW', 'rmcs'),
    ('Jackaroo', 'game-jackaroo', 'NEW', 'jackaroo'),
    ('Ludo', 'game-ludo', 'HOT', 'ludo'),
    ('Chess', 'game-chess', '', 'chess'),
  ];

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionHeader('Game Modes', icon: Icon(Icons.local_fire_department_outlined, size: 18, color: P.gold)),
          SizedBox(
            height: 136,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              itemCount: _games.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                if (i == _games.length) {
                  return GestureDetector(
                    onTap: () => pushPage(context, const GamesHubScreen()),
                    child: Container(
                      width: 100,
                      height: 132,
                      decoration: pnCard(radius: 20),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: P.gold.withValues(alpha: .2)),
                          child: Text('›', style: body(20, color: P.gold, height: 1)),
                        ),
                        const SizedBox(height: 6),
                        Text('Sab games', style: display(13, weight: FontWeight.w900)),
                      ]),
                    ),
                  );
                }
                final (name, art, tag, id) = _games[i];
                return GestureDetector(
                  onTap: () => openGameSheet(context, id),
                  child: Container(
                    width: 116,
                    height: 132,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: P.fg(.2)),
                      boxShadow: const [BoxShadow(color: Color(0xE6000000), blurRadius: 22, offset: Offset(0, 10), spreadRadius: -12)],
                    ),
                    child: Stack(fit: StackFit.expand, children: [
                      SvgPicture.asset('assets/art/$art.svg', fit: BoxFit.cover),
                      const DecoratedBox(
                        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xCC000000), Colors.transparent], stops: [0, .5])),
                      ),
                      if (tag.isNotEmpty)
                        Positioned(
                          left: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: tag == 'NEW' ? const Color(0xFF3FBF7F) : P.coral, borderRadius: BorderRadius.circular(99)),
                            child: Text(tag == 'NEW' ? 'NEW' : '🔥', style: body(8.5, weight: FontWeight.w900, color: Colors.white)),
                          ),
                        ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 6,
                        child: Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: display(13, weight: FontWeight.w900, color: Colors.white, height: 1.25).copyWith(shadows: const [Shadow(color: Color(0x80000000), blurRadius: 3, offset: Offset(0, 1))])),
                      ),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]),
      );
}

class _CardRow extends StatelessWidget {
  final List<VoiceRoom> rooms;
  const _CardRow(this.rooms);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 214,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          itemCount: rooms.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, i) => RoomCard(room: rooms[i], onTap: () => openRoom(context, rooms[i])),
        ),
      );
}
