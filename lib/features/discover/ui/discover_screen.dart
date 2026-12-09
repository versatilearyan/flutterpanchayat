/// The Discover tab (components/discover/DiscoverScreen.tsx): Notice, Billboard, Moments and Parivar.
library;

import 'dart:async';
import 'dart:typed_data';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:panchayat/shared/widgets/vip_name.dart';
import 'package:panchayat/shared/open_action.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/discover/data/discover_api.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/smooth_video.dart';
import 'package:panchayat/shared/widgets/person_sheet.dart';
import 'package:panchayat/features/parivar/ui/parivar_home_screen.dart' show openParivar, openParivarChat;
import 'package:panchayat/features/parivar/ui/parivar_extras.dart' show ParivarCreateScreen;
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/shared/widgets/net_image.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/shared/widgets/badges.dart' show CharmBadge;

const _momentsSeenKey = 'panchayat-moments-seen';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

/// Picks a Discover tab from anywhere (link routes: /moments). Null while Discover isn't built.
void Function(int tab)? discoverPickTab;

class _DiscoverScreenState extends State<DiscoverScreen> {
  static const _tabs = ['Notice', 'Billboard', 'Moments', 'Parivar'];
  int _tab = 0;
  bool _momentsDot = false;

  @override
  void initState() {
    super.initState();
    _checkMoments();
    discoverPickTab = (i) {
      if (mounted) _pick(i);
    };
  }

  @override
  void dispose() {
    discoverPickTab = null;
    super.dispose();
  }

  Future<void> _checkMoments() async {
    try {
      final (items, _) = await getMoments(limit: 1);
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getInt(_momentsSeenKey) ?? 0;
      if (mounted && items.isNotEmpty && items.first.at > seen) setState(() => _momentsDot = true);
    } catch (_) {}
  }

  Future<void> _pick(int i) async {
    setState(() => _tab = i);
    if (i == 2) {
      setState(() => _momentsDot = false);
      (await SharedPreferences.getInstance()).setInt(_momentsSeenKey, DateTime.now().millisecondsSinceEpoch);
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    const headerHeight = 104.0;
    return Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.only(top: top + headerHeight),
            child: IndexedStack(index: _tab, children: const [_NoticeFeed(), _BillboardFeed(), _MomentsFeed(), _ParivarTab()]),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                height: top + headerHeight,
                padding: EdgeInsets.fromLTRB(16, top + 6, 16, 0),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [P.surface.withValues(alpha: .85), P.surface.withValues(alpha: .45)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 50,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ShaderMask(
                          shaderCallback: (r) => LinearGradient(colors: [P.cream, P.cream.withValues(alpha: .72)]).createShader(r),
                          child: Text('Discover', style: display(26, color: Colors.white)),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 40,
                      // Scrolls sideways on narrow phones / large text instead of overflowing.
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        child: Row(
                        children: [
                          for (var i = 0; i < _tabs.length; i++) ...[
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _pick(i),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      AnimatedDefaultTextStyle(
                                        duration: const Duration(milliseconds: 180),
                                        style: display(16, color: i == _tab ? P.cream : P.cream.withValues(alpha: .45)),
                                        child: Text(_tabs[i]),
                                      ),
                                      if (i == 2 && _momentsDot)
                                        Positioned(
                                          right: -10,
                                          top: 3,
                                          child: Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOut,
                                    height: 3,
                                    width: i == _tab ? 28 : 0,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(99),
                                      gradient: LinearGradient(colors: [P.goldLight, P.coral]),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 22),
                          ],
                        ],
                      ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/* ======================= Notice ======================= */

const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

class _NoticeFeed extends StatefulWidget {
  const _NoticeFeed();

  @override
  State<_NoticeFeed> createState() => _NoticeFeedState();
}

class _NoticeFeedState extends State<_NoticeFeed> {
  List<Notice>? _list;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final l = await getNotices();
      if (mounted) setState(() => _list = l);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed && _list == null) {
      return _Retry(text: 'Notices load nahi hue. Tap karke dobara try karo.', onTap: _load);
    }
    final list = _list;
    if (list == null) return const _Skeleton(heights: [160, 160]);
    if (list.isEmpty) {
      return _Empty(icon: LucideIcons.megaphone, title: 'Abhi koi notice nahi', text: 'Sarpanch ki nayi khabar yahan aayegi.');
    }
    return RefreshIndicator(
      color: P.gold,
      backgroundColor: P.surface,
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 130),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (context, i) => _FadeIn(
          index: i,
          child: _NoticeCard(n: list[i], number: list.length - i),
        ),
      ),
    );
  }
}


class _NoticeCard extends StatefulWidget {
  final Notice n;
  final int number;
  const _NoticeCard({required this.n, required this.number});

  @override
  State<_NoticeCard> createState() => _NoticeCardState();
}

class _NoticeCardState extends State<_NoticeCard> {
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    final n = widget.n;
    final d = n.at == null ? null : DateTime.tryParse(n.at!)?.toLocal();
    final text = n.body ?? '';
    final long = text.length > 220 || '\n'.allMatches(text).length > 3;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [P.surface2.withValues(alpha: .95), P.surface.withValues(alpha: .95)],
        ),
        border: Border.all(color: P.gold.withValues(alpha: .2)),
        boxShadow: const [BoxShadow(color: Color(0xF2000000), blurRadius: 34, offset: Offset(0, 14), spreadRadius: -18)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.transparent, P.gold.withValues(alpha: .6), Colors.transparent])),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    (n.category ?? 'Update').replaceAll('_', ' ').toUpperCase(),
                    style: body(10.5, weight: FontWeight.w900, color: P.onGold, letterSpacing: .4),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 1,
                    decoration: BoxDecoration(gradient: LinearGradient(colors: [P.gold.withValues(alpha: .3), Colors.transparent])),
                  ),
                ),
                if (d != null) ...[
                  const SizedBox(width: 8),
                  Icon(LucideIcons.calendarDays, size: 12, color: P.cream.withValues(alpha: .55)),
                  const SizedBox(width: 4),
                  Text(
                    '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]}',
                    style: body(10.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .55)),
                  ),
                ],
                const SizedBox(width: 8),
                Text(
                  '#${widget.number.toString().padLeft(2, '0')}',
                  style: body(10.5, weight: FontWeight.w800, color: P.gold.withValues(alpha: .7)),
                ),
              ],
            ),
          ),
          if (n.title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Text(n.title!, style: display(17, height: 1.3)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 3, 16, 0),
            child: Row(
              children: [
                Text(
                  'SARPANCH TEAM',
                  style: body(10.5, weight: FontWeight.w800, color: P.gold.withValues(alpha: .75), letterSpacing: 1.4),
                ),
                const SizedBox(width: 4),
                Icon(Icons.verified, size: 14, color: P.gold),
              ],
            ),
          ),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _NoticeText(text: text, maxLines: _more ? null : 4),
                  if (long)
                    GestureDetector(
                      onTap: () => setState(() => _more = !_more),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          _more ? 'Show less' : 'Read more',
                          style: body(12, weight: FontWeight.w800, color: P.gold),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (n.imageUrl != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: netImage(cacheWidth: 1080, n.imageUrl!, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: n.actionLabel != null && n.actionUrl != null
                ? _SmallGold(label: n.actionLabel!, onTap: () => openAction(context, n.actionUrl))
                : const SizedBox(),
          ),
        ],
      ),
    );
  }
}

/// Notice text with @1234567 turned into a tappable gold name chip.
class _NoticeText extends StatelessWidget {
  final String text;
  final int? maxLines;
  const _NoticeText({required this.text, this.maxLines});

  @override
  Widget build(BuildContext context) {
    final style = body(13.5, color: P.cream.withValues(alpha: .8), height: 1.5);
    final spans = <InlineSpan>[];
    text.splitMapJoin(
      RegExp(r'@\d{6,10}'),
      onMatch: (m) {
        final id = m[0]!.substring(1);
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: GestureDetector(
              onTap: () => showPersonSheet(context, publicId: id),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(6)),
                child: Text(
                  '@$id',
                  style: body(13.5, weight: FontWeight.w800, color: P.gold),
                ),
              ),
            ),
          ),
        );
        return '';
      },
      onNonMatch: (s) {
        spans.add(TextSpan(text: s));
        return '';
      },
    );
    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

/* ======================= Billboard ======================= */

final _neon = [
  (ring: Color(0xFFFF3D9A), glow: Color(0x8CFF3D9A), from: P.surface2, to: P.surface),
  (ring: Color(0xFF29E7FF), glow: Color(0x8029E7FF), from: P.surface2, to: P.surface),
  (ring: Color(0xFFFFD23D), glow: Color(0x8CFFD23D), from: Color(0xFF3A2A06), to: P.surface),
  (ring: Color(0xFF7DFF6B), glow: Color(0x737DFF6B), from: Color(0xFF0D3A12), to: P.surface),
  (ring: Color(0xFFB47DFF), glow: Color(0x8CB47DFF), from: P.surface2, to: P.surface),
];

String _hiAgo(String at) {
  final t = DateTime.tryParse(at);
  if (t == null) return '';
  final m = DateTime.now().difference(t).inMinutes.clamp(0, 1 << 30);
  if (m < 1) return 'abhi abhi';
  if (m < 60) return '$m min pehle';
  return '${(m / 60).round()} ghante pehle';
}

class _BillboardFeed extends StatefulWidget {
  const _BillboardFeed();

  @override
  State<_BillboardFeed> createState() => _BillboardFeedState();
}

class _BillboardFeedState extends State<_BillboardFeed> {
  List<BillboardEntry>? _list;
  bool _off = false;
  bool _failed = false;
  int _spot = 0;
  Timer? _reload, _rotate;

  @override
  void initState() {
    super.initState();
    _load();
    _reload = Timer.periodic(const Duration(seconds: 60), (_) => _load());
    _rotate = Timer.periodic(const Duration(seconds: 5), (_) {
      final n = min(5, _list?.length ?? 0);
      if (n > 1 && mounted) setState(() => _spot = (_spot + 1) % n);
    });
  }

  @override
  void dispose() {
    _reload?.cancel();
    _rotate?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (on, list) = await getBillboard();
      if (mounted) {
        setState(() {
          _off = !on;
          _list = list;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _open(BillboardEntry e) =>
      showPersonSheet(context, userId: e.userId.isEmpty ? null : e.userId, publicId: e.publicId, name: e.name, avatarUrl: e.avatarUrl);

  @override
  Widget build(BuildContext context) {
    final list = _list;
    if (_failed && list == null) return _Retry(text: 'Billboard abhi load nahi hua. Thodi der baad dekho.', onTap: _load);
    if (list == null) return const _Skeleton(heights: [32, 290]);
    final top = list.take(5).toList();
    final featured = top.isEmpty ? null : top[_spot % top.length];
    return RefreshIndicator(
      color: P.gold,
      backgroundColor: P.surface,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 130),
        children: [
          if (list.isNotEmpty) _Ticker(list: list.take(12).toList()),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 450),
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(a), child: c),
            ),
            child: featured != null ? _Featured(key: ValueKey(featured.id), e: featured, onTap: () => _open(featured)) : _EmptyBoard(off: _off),
          ),
          if (top.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < top.length; i++)
                    GestureDetector(
                      onTap: () => setState(() => _spot = i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        height: 6,
                        width: i == _spot % top.length ? 20 : 6,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          color: i == _spot % top.length ? const Color(0xFFFFD36B) : Colors.white24,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (list.length > 1) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                const Icon(LucideIcons.sparkles, size: 16, color: Color(0xFFFFD36B)),
                const SizedBox(width: 8),
                Text('Aaj ke precious members', style: display(17, weight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 10, mainAxisExtent: 196),
              itemCount: list.length,
              itemBuilder: (context, i) => _FadeIn(
                index: i,
                child: _Board(e: list[i], i: i, onTap: () => _open(list[i])),
              ),
            ),
          ],
          if (list.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Text(
                'Har top-up karne wala billboard par chamakta hai ✨',
                textAlign: TextAlign.center,
                style: body(11.5, color: P.cream.withValues(alpha: .45)),
              ),
            ),
        ],
      ),
    );
  }
}

class _Ticker extends StatefulWidget {
  final List<BillboardEntry> list;
  const _Ticker({required this.list});

  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(seconds: max(14, widget.list.length * 6)),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.list
        .map((e) => '★ CONGRATULATIONS ${e.name.toUpperCase()} · ${e.what.toUpperCase()}${e.title != null ? ' · ${e.title!.toUpperCase()}' : ''} ')
        .join('   ');
    final style = TextStyle(
      fontFamily: 'Courier',
      fontSize: 12.5,
      fontWeight: FontWeight.w800,
      letterSpacing: 2.2,
      color: const Color(0xFFFFB13D),
      shadows: const [Shadow(color: Color(0xE6FFAA28), blurRadius: 6)],
    );
    final painter = TextPainter(
      text: TextSpan(text: '$text     ', style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final w = painter.width;
    return Container(
      height: 30,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x66FF9D2E)),
        boxShadow: const [BoxShadow(color: Color(0x40FF8C00), blurRadius: 18)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => OverflowBox(
            alignment: Alignment.centerLeft,
            maxWidth: double.infinity,
            child: Transform.translate(
              offset: Offset(-_c.value * w, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$text     ', style: style, maxLines: 1),
                  Text('$text     ', style: style, maxLines: 1),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Bulbs extends StatefulWidget {
  final int count;
  const _Bulbs({required this.count});

  @override
  State<_Bulbs> createState() => _BulbsState();
}

class _BulbsState extends State<_Bulbs> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < widget.count; i++)
          Builder(
            builder: (_) {
              final t = (_c.value + (i % 4) * .25) % 1;
              final o = .25 + .75 * (1 - (t * 2 - 1).abs());
              return Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFFFE7A3).withValues(alpha: o),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFFD36B).withValues(alpha: o),
                      blurRadius: 8 * o,
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    ),
  );
}

class _Featured extends StatefulWidget {
  final BillboardEntry e;
  final VoidCallback onTap;
  const _Featured({super.key, required this.e, required this.onTap});

  @override
  State<_Featured> createState() => _FeaturedState();
}

class _FeaturedState extends State<_Featured> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [P.surface2, P.surface, P.surface],
          ),
          border: Border.all(color: const Color(0xB3FFD36B), width: 2),
          boxShadow: const [BoxShadow(color: Color(0x8CFFBE50), blurRadius: 40, spreadRadius: -6)],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              // spotlights
              Positioned(
                left: -60,
                top: -40,
                child: Transform.rotate(
                  angle: .45,
                  child: Container(
                    width: 140,
                    height: 280,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [P.fg(.18), Colors.transparent],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: -60,
                top: -40,
                child: Transform.rotate(
                  angle: -.45,
                  child: Container(
                    width: 140,
                    height: 280,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [const Color(0xFFFF7AD1).withValues(alpha: .22), Colors.transparent],
                      ),
                    ),
                  ),
                ),
              ),
              const Positioned(left: 12, right: 12, top: 6, child: _Bulbs(count: 16)),
              const Positioned(left: 12, right: 12, bottom: 6, child: _Bulbs(count: 16)),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: const LinearGradient(colors: [Color(0xFFFFD36B), Color(0xFFFF9D2E)]),
                      ),
                      child: Text('PRECIOUS MEMBER', style: display(10.5, color: P.ink, letterSpacing: 2)),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: 108,
                      height: 108,
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          RotationTransition(
                            turns: _spin,
                            child: Container(
                              width: 108,
                              height: 108,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: SweepGradient(colors: [Color(0xFFFFD36B), Color(0xFFFF3D9A), Color(0xFF29E7FF), Color(0xFFFFD36B)]),
                              ),
                            ),
                          ),
                          Container(
                            width: 100,
                            height: 100,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface),
                          ),
                          _Initials(name: e.name, url: e.avatarUrl, size: 96),
                          const Positioned(
                            top: -18,
                            child: Icon(
                              LucideIcons.crown,
                              size: 26,
                              color: Color(0xFFFFD36B),
                              shadows: [Shadow(color: Color(0xE6FFD264), blurRadius: 8)],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(LucideIcons.partyPopper, size: 16, color: Color(0xFFFFD36B)),
                        const SizedBox(width: 6),
                        Text(
                          'CONGRATULATIONS',
                          style: body(12, weight: FontWeight.w800, color: const Color(0xFFFFD36B), letterSpacing: 3),
                        ),
                        const SizedBox(width: 6),
                        Transform.flip(flipX: true, child: const Icon(LucideIcons.partyPopper, size: 16, color: Color(0xFFFFD36B))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ShaderMask(
                      shaderCallback: (r) => LinearGradient(colors: [P.cream, Color(0xFFFFD36B), Color(0xFFFF9DD1)]).createShader(r),
                      child: Text(
                        e.name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: display(28, color: Colors.white, height: 1.15),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: P.fg(.1),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: P.fg(.15)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(LucideIcons.sparkles, size: 15, color: Color(0xFFFFD36B)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(e.what, style: body(13, weight: FontWeight.w800)),
                          ),
                        ],
                      ),
                    ),
                    if (e.title != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: const LinearGradient(colors: [Color(0xFFFF3D9A), Color(0xFFB47DFF)]),
                          boxShadow: const [BoxShadow(color: Color(0x99FF3D9A), blurRadius: 14)],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(LucideIcons.crown, size: 13, color: Colors.white),
                            const SizedBox(width: 4),
                            Text(
                              e.title!,
                              style: body(12, weight: FontWeight.w900, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      e.message ?? 'Panchayat ki taraf se dil se shukriya! Aap hamare precious member ho 💛',
                      textAlign: TextAlign.center,
                      style: body(12.5, color: P.cream.withValues(alpha: .75), height: 1.35),
                    ),
                    const SizedBox(height: 8),
                    Text(_hiAgo(e.at), style: body(11, color: P.cream.withValues(alpha: .45))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyBoard extends StatelessWidget {
  final bool off;
  const _EmptyBoard({required this.off});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(24, 36, 24, 120),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface, P.surface]),
      border: Border.all(color: const Color(0x4DFFD36B)),
    ),
    child: Column(
      children: [
        Text(
          'Billboard abhi khali hai',
          style: display(20, color: const Color(0xFFFFD36B)).copyWith(shadows: const [Shadow(color: Color(0x99FFD264), blurRadius: 10)]),
        ),
        const SizedBox(height: 6),
        Text(
          off ? 'Billboard abhi band hai.' : 'Top-up karo aur yahan sabke saamne chamko! ✨',
          textAlign: TextAlign.center,
          style: body(13, color: P.cream.withValues(alpha: .7)),
        ),
      ],
    ),
  );
}

class _Board extends StatelessWidget {
  final BillboardEntry e;
  final int i;
  final VoidCallback onTap;
  const _Board({required this.e, required this.i, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = _neon[i % _neon.length];
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.from, c.to]),
                border: Border.all(color: c.ring, width: 1.5),
                boxShadow: [BoxShadow(color: c.glow, blurRadius: 22, spreadRadius: -4)],
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: c.ring),
                    child: _Initials(name: e.name, url: e.avatarUrl, size: 42),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: display(15).copyWith(shadows: [Shadow(color: c.glow, blurRadius: 10)]),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    e.what,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: body(11.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8)),
                  ),
                  const Spacer(),
                  if (e.title != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: c.ring, borderRadius: BorderRadius.circular(99)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.crown, size: 11, color: P.ink),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              e.title!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: body(10.5, weight: FontWeight.w900, color: P.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Text(
                    'CONGRATULATIONS 🎉',
                    style: body(10, weight: FontWeight.w800, color: c.ring, letterSpacing: 1.4),
                  ),
                ],
              ),
            ),
          ),
        ),
        // the board's two poles
        SizedBox(
          width: 80,
          height: 10,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var k = 0; k < 2; k++)
                Container(
                  width: 4,
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(2)),
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A3348), Colors.transparent]),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Initials extends StatelessWidget {
  final String name;
  final String? url;
  final double size;
  const _Initials({required this.name, this.url, required this.size});

  @override
  Widget build(BuildContext context) {
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [Color(0xFF7B5CFF), P.coral]),
      ),
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: display(size * .4, color: Colors.white)),
    );
    if (url == null) return letter;
    return ClipOval(
      child: netImage(cacheWidth: 360, url!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => letter),
    );
  }
}

/* ======================= Moments ======================= */

String _momentAgo(int at) {
  final m = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)).inMinutes.clamp(0, 1 << 30);
  if (m < 1) return 'now';
  if (m < 60) return '${m}m';
  final h = (m / 60).round();
  if (h < 24) return '${h}h';
  final d = (h / 24).round();
  if (d < 7) return '${d}d';
  final t = DateTime.fromMillisecondsSinceEpoch(at);
  return '${t.day} ${_months[t.month - 1][0]}${_months[t.month - 1].substring(1).toLowerCase()}';
}

/// One person's Moments (the web's "moments" page for a profile), opened from the Moments card on a profile.
Future<void> openUserMoments(BuildContext context, {required String userId, bool mine = false}) =>
    pushPage(context, SubPage(title: mine ? 'My Moments' : 'Moments', child: _MomentsFeed(userId: userId, canPost: mine)));

class _MomentsFeed extends StatefulWidget {
  /// Only this person's posts (no For you / Friends switch).
  final String? userId;
  final bool canPost;
  const _MomentsFeed({this.userId, this.canPost = true});

  @override
  State<_MomentsFeed> createState() => _MomentsFeedState();
}

class _MomentsFeedState extends State<_MomentsFeed> {
  late String _scope = widget.userId != null ? 'user' : 'all';
  List<Moment>? _items;
  String? _next;
  bool _loading = false;
  String? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load(reset: true);
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _load();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading || (!reset && (_next == null || _items == null))) return;
    _loading = true;
    try {
      final (items, next) = await getMoments(scope: _scope, userId: widget.userId, before: reset ? null : _next);
      if (!mounted) return;
      setState(() {
        _items = reset ? items : [...?_items, ...items];
        _next = next;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiError ? e.message : "Moments didn't load.");
    } finally {
      _loading = false;
    }
  }

  void _setScope(String s) {
    if (s == _scope) return;
    setState(() {
      _scope = s;
      _items = null;
      _next = null;
    });
    _load(reset: true);
  }

  Future<void> _compose() async {
    final posted = await showModalBottomSheet<Moment>(
      context: context,
      isScrollControlled: true,
      backgroundColor: P.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => const _ComposeMoment(),
    );
    if (posted != null && mounted) setState(() => _items = [posted, ...?_items]);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Stack(
      children: [
        RefreshIndicator(
          color: P.gold,
          backgroundColor: P.surface,
          onRefresh: () => _load(reset: true),
          child: ListView(
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(16, 10, 16, widget.userId != null ? 110 : 150),
            children: [
              if (widget.userId == null) ...[
                Row(
                  children: [
                    _ScopeChip(label: 'For you', on: _scope == 'all', onTap: () => _setScope('all')),
                    const SizedBox(width: 8),
                    _ScopeChip(label: 'Friends', on: _scope == 'friends', onTap: () => _setScope('friends')),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (_error != null && items == null) _Retry(text: _error!, onTap: () => _load(reset: true)),
              if (items == null && _error == null) const _Skeleton(heights: [220, 220], padded: false),
              if (items != null && items.isEmpty)
                _Empty(
                  icon: LucideIcons.camera,
                  title: _scope == 'friends' ? 'No Moments from friends yet' : 'No Moments yet',
                  text: 'Share a photo or a thought with the village.',
                ),
              if (items != null)
                for (var i = 0; i < items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _FadeIn(
                      index: i,
                      child: _MomentCard(m: items[i], onDeleted: () => setState(() => items.removeAt(i)), onChanged: () => setState(() {})),
                    ),
                  ),
              if (_next != null)
                Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)),
                  ),
                ),
            ],
          ),
        ),
        if (widget.canPost)
        Positioned(
          right: 18,
          bottom: (widget.userId != null ? 24 : 104) + MediaQuery.paddingOf(context).bottom,
          child: GestureDetector(
            onTap: _compose,
            child: Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: LinearGradient(colors: [P.pink, P.coral]),
                boxShadow: [BoxShadow(color: P.coral.withValues(alpha: 0.5), blurRadius: 20, offset: Offset(0, 8))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.plus, color: Colors.white, size: 20),
                  const SizedBox(width: 6),
                  Text(
                    'Post',
                    style: body(14.5, weight: FontWeight.w800, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ScopeChip extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _ScopeChip({required this.label, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: on ? P.goldGradient : null,
        color: on ? null : P.surface,
        border: Border.all(color: on ? Colors.transparent : P.line),
      ),
      child: Text(
        label,
        style: body(13, weight: FontWeight.w800, color: on ? P.onGold : P.cream.withValues(alpha: .8)),
      ),
    ),
  );
}

class _MomentCard extends StatefulWidget {
  final Moment m;
  final VoidCallback onDeleted, onChanged;
  const _MomentCard({required this.m, required this.onDeleted, required this.onChanged});

  @override
  State<_MomentCard> createState() => _MomentCardState();
}

class _MomentCardState extends State<_MomentCard> {
  bool _liking = false;
  bool _burst = false;

  Future<void> _like() async {
    if (_liking) return;
    final m = widget.m;
    final on = !m.liked;
    setState(() {
      _liking = true;
      m.liked = on;
      m.likeCount += on ? 1 : -1;
      if (on) _burst = true;
    });
    if (on) Future.delayed(const Duration(milliseconds: 600), () => mounted ? setState(() => _burst = false) : null);
    try {
      final (liked, count) = await likeMoment(m.id, on);
      m
        ..liked = liked
        ..likeCount = count;
    } catch (e) {
      m
        ..liked = !on
        ..likeCount += on ? -1 : 1;
      if (mounted) showToast(context, e is ApiError ? e.message : "That didn't work.");
    } finally {
      if (mounted) setState(() => _liking = false);
      widget.onChanged();
    }
  }

  void _menu() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: P.surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetRow(
              icon: LucideIcons.trash2,
              label: 'Delete this Moment',
              danger: true,
              onTap: () async {
                final ok = await confirmDialog(sheet, 'Delete this Moment?', "It's removed for everyone. This can't be undone.", 'Delete');
                if (!ok || !sheet.mounted) return;
                Navigator.pop(sheet);
                try {
                  await deleteMoment(widget.m.id);
                  widget.onDeleted();
                  if (mounted) showToast(context, 'Moment deleted');
                } catch (e) {
                  if (mounted) showToast(context, e is ApiError ? e.message : "That didn't work.");
                }
              },
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return Container(
      decoration: BoxDecoration(
        color: P.surface.withValues(alpha: .92),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: P.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => showPersonSheet(
                    context,
                    userId: m.authorId.isEmpty ? null : m.authorId,
                    publicId: m.authorPublicId,
                    name: m.authorName,
                    avatarUrl: m.authorAvatar,
                  ),
                  child: Row(
                    children: [
                      // Their VIP or worn frame round the photo, like everywhere else (web MomentAuthor)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: m.authorFx.frame == null ? 0 : (frameFit(m.authorFx.frame!.layout, 42).side - 6).clamp(0.0, 99.0)),
                        child: VipAvatar(frame: m.authorFx.frame, size: 42, avatar: (sz) => Avatar(url: m.authorAvatar, size: sz, ring: m.authorFx.frame == null && m.authorVip != null ? P.gold : null)),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .45),
                                child: VipName(
                                  vip: m.authorVip,
                                  child: Text(
                                    m.authorName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: body(14.5, weight: FontWeight.w800, color: vipNameColor(m.authorVip)),
                                  ),
                                ),
                              ),
                              // Their VIP badge art (not a "VIP4" text pill)
                              if (m.authorFx.badge != null) ...[
                                const SizedBox(width: 5),
                                VipBadge(badge: m.authorFx.badge!, size: 18),
                              ] else if (m.authorVip != null) ...[
                                const SizedBox(width: 6),
                                Pill(tone: PillTone.vip, children: [Text('VIP${m.authorVip}')]),
                              ],
                            ],
                          ),
                          Row(
                            children: [
                              if ((m.authorCharm ?? 0) > 0) ...[CharmBadge(points: m.authorCharm!, legacy: m.authorCharmLegacy), const SizedBox(width: 6)],
                              Text(_momentAgo(m.at), style: body(11.5, color: P.muted)),
                              if (m.friendsOnly) ...[const SizedBox(width: 6), Icon(LucideIcons.users, size: 11, color: P.muted)],
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (m.mine)
                  IconButton(
                    onPressed: _menu,
                    icon: Icon(LucideIcons.ellipsis, size: 18, color: P.muted),
                  ),
              ],
            ),
          ),
          if ((m.body ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Text(m.body!, style: body(14, height: 1.4)),
            ),
          if (m.media.isNotEmpty)
            GestureDetector(
              onDoubleTap: m.liked ? null : _like,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _MediaGrid(media: m.media),
                  // Only there while it pops: a heart kept at scale 0 can't be drawn and broke every frame
                  if (_burst)
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: .2, end: 1),
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutBack,
                      builder: (_, v, child) => Transform.scale(scale: v, child: child),
                      child: const Icon(
                        Icons.favorite,
                        size: 90,
                        color: Colors.white,
                        shadows: [Shadow(color: Color(0x80000000), blurRadius: 20)],
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _like,
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                    child: Icon(
                      m.liked ? Icons.favorite : Icons.favorite_border,
                      key: ValueKey(m.liked),
                      size: 20,
                      color: m.liked ? P.coral : P.cream.withValues(alpha: .75),
                    ),
                  ),
                  label: Text(
                    m.likeCount > 0 ? formatCount(m.likeCount) : 'Like',
                    style: body(13, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8)),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => showMomentComments(context, m.id, mine: m.mine),
                  icon: Icon(LucideIcons.messageCircle, size: 19, color: P.cream.withValues(alpha: .75)),
                  label: Text(
                    m.commentCount > 0 ? formatCount(m.commentCount) : 'Comment',
                    style: body(13, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaGrid extends StatelessWidget {
  final List<MomentMedia> media;
  const _MediaGrid({required this.media});

  Widget _tile(BuildContext context, MomentMedia m, {double? height}) => m.video
      // Plays right here, like the web's SmoothVideo: muted and looping while on screen, tap to pause.
      ? SizedBox(height: height, width: double.infinity, child: SmoothVideo(url: m.url))
      : GestureDetector(
    onTap: () => _viewImage(context, m.url),
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        Container(
          height: height,
          color: Colors.black26,
          child: m.video
              ? Center(child: Icon(LucideIcons.film, color: P.muted, size: 32))
              : netImage(cacheWidth: 1080, 
                  m.url,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: height,
                  errorBuilder: (_, _, _) => Center(child: Icon(LucideIcons.imageOff, color: P.muted)),
                ),
        ),
        if (m.video)
          const Positioned.fill(
            child: Center(
              child: CircleAvatar(
                radius: 26,
                backgroundColor: Colors.black54,
                child: Icon(LucideIcons.play, color: Colors.white),
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width - 32;
    if (media.length == 1) {
      return ClipRRect(
        borderRadius: BorderRadius.zero,
        child: _tile(context, media.first, height: min(w * 1.1, 420)),
      );
    }
    final cols = media.length == 2 || media.length == 4 ? 2 : 3;
    final size = (w - (cols - 1) * 3) / cols;
    return Wrap(
      spacing: 3,
      runSpacing: 3,
      children: [
        for (final m in media.take(9))
          SizedBox(
            width: size,
            height: size,
            child: _tile(context, m, height: size),
          ),
      ],
    );
  }
}

void _viewImage(BuildContext context, String url) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.black,
    pageBuilder: (context, _, _) => Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(maxScale: 5, child: Center(child: netImage(url))),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            right: 12,
            child: IconButton(
              icon: const Icon(LucideIcons.x, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    ),
  ),
);

/// A Moment's comments in a sheet, by its id (the Moment's own button, and a notification about it).
Future<void> showMomentComments(BuildContext context, String momentId, {bool mine = false}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: P.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => _Comments(momentId: momentId, mine: mine),
    );

class _Comments extends StatefulWidget {
  final String momentId;

  /// Your own Moment: you can delete anyone's comment on it.
  final bool mine;
  const _Comments({required this.momentId, required this.mine});

  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  List<MomentComment>? _list;
  String? _error;
  final _text = TextEditingController();
  MomentComment? _replyTo;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await getMomentComments(widget.momentId);
      if (mounted) setState(() => _list = l);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiError ? e.message : "Comments didn't load.");
    }
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final c = await addMomentComment(widget.momentId, t, replyTo: _replyTo?.id);
      if (!mounted) return;
      setState(() {
        _list = [...?_list, c];
        _text.clear();
        _replyTo = null;
      });
    } catch (e) {
      if (mounted) showToast(context, e is ApiError ? e.message : "Couldn't post the comment.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final me = ChatScope.of(context).myId;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                children: [
                  Text('Comments', style: display(18)),
                  const Spacer(),
                ],
              ),
            ),
            Expanded(
              child: _error != null
                  ? Center(
                      child: Text(_error!, style: body(13, color: P.muted)),
                    )
                  : list == null
                  ? Center(
                      child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)),
                    )
                  : list.isEmpty
                  ? Center(
                      child: Text('No comments yet. Say something nice!', style: body(13.5, color: P.muted)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final c = list[i];
                        final canDelete = c.userId == me || widget.mine;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GestureDetector(
                                onTap: () => showPersonSheet(context, userId: c.userId, name: c.name, avatarUrl: c.avatarUrl),
                                child: Avatar(url: c.avatarUrl, size: 34),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            c.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: body(13, weight: FontWeight.w800),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(_momentAgo(c.at), style: body(11, color: P.muted)),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text.rich(
                                      TextSpan(
                                        children: [
                                          if (c.replyToName != null)
                                            TextSpan(
                                              text: '@${c.replyToName} ',
                                              style: body(13.5, weight: FontWeight.w800, color: P.gold),
                                            ),
                                          TextSpan(text: c.body),
                                        ],
                                      ),
                                      style: body(13.5, height: 1.35),
                                    ),
                                    Row(
                                      children: [
                                        GestureDetector(
                                          onTap: () => setState(() => _replyTo = c),
                                          child: Padding(
                                            padding: const EdgeInsets.only(top: 4, right: 14),
                                            child: Text(
                                              'Reply',
                                              style: body(11.5, weight: FontWeight.w800, color: P.muted),
                                            ),
                                          ),
                                        ),
                                        if (canDelete)
                                          GestureDetector(
                                            onTap: () async {
                                              try {
                                                await deleteMomentComment(widget.momentId, c.id);
                                                if (mounted) setState(() => list.removeAt(i));
                                              } catch (e) {
                                                if (context.mounted) showToast(context, e is ApiError ? e.message : "That didn't work.");
                                              }
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.only(top: 4),
                                              child: Text(
                                                'Delete',
                                                style: body(11.5, weight: FontWeight.w800, color: P.coral.withValues(alpha: .8)),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            if (_replyTo != null)
              Container(
                color: P.surface2,
                padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Replying to ${_replyTo!.name}', style: body(12, color: P.muted)),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _replyTo = null),
                      icon: Icon(LucideIcons.x, size: 16, color: P.muted),
                    ),
                  ],
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 500,
                        style: body(14),
                        decoration: InputDecoration(counterText: '', hintText: _replyTo != null ? 'Reply…' : 'Add a comment…', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GoldButton('Send', busy: _busy, onPressed: _text.text.trim().isEmpty ? null : _send),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposeMoment extends StatefulWidget {
  const _ComposeMoment();

  @override
  State<_ComposeMoment> createState() => _ComposeMomentState();
}

class _ComposeMomentState extends State<_ComposeMoment> {
  final _text = TextEditingController();
  final List<({Uint8List bytes, String name})> _files = [];
  bool _friendsOnly = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _addPhotos() async {
    try {
      final picked = await ImagePicker().pickMultiImage(maxWidth: 2048, imageQuality: 88, limit: 9 - _files.length);
      for (final f in picked.take(9 - _files.length)) {
        _files.add((bytes: await f.readAsBytes(), name: f.name));
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't open your photos. Allow photo access in Settings.");
    }
  }

  Future<void> _post() async {
    if (_busy || (_text.text.trim().isEmpty && _files.isEmpty)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final (m, checking) = await postMoment(_text.text, _files, friendsOnly: _friendsOnly);
      if (!mounted) return;
      if (checking) showToast(context, 'Posted! It shows for everyone once the photos are checked.');
      Navigator.pop(context, m);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiError ? e.message : 'Upload failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('New Moment', style: display(20)),
        const SizedBox(height: 12),
        TextField(
          controller: _text,
          minLines: 3,
          maxLines: 6,
          maxLength: 1000,
          style: body(15),
          decoration: const InputDecoration(hintText: "What's happening in the village?"),
        ),
        const SizedBox(height: 8),
        if (_files.isNotEmpty)
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _files.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(_files[i].bytes, width: 84, height: 84, fit: BoxFit.cover),
                  ),
                  Positioned(
                    right: 2,
                    top: 2,
                    child: GestureDetector(
                      onTap: () => setState(() => _files.removeAt(i)),
                      child: const CircleAvatar(
                        radius: 11,
                        backgroundColor: Colors.black54,
                        child: Icon(LucideIcons.x, size: 13, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _files.length >= 9 ? null : _addPhotos,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: P.lineStrong),
                shape: const StadiumBorder(),
              ),
              icon: Icon(LucideIcons.imagePlus, size: 16, color: P.gold),
              label: Text(
                'Photos',
                style: body(13, weight: FontWeight.w800, color: P.gold),
              ),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(_friendsOnly ? 'Friends only' : 'Everyone', style: body(12.5, weight: FontWeight.w800)),
              avatar: Icon(_friendsOnly ? LucideIcons.users : LucideIcons.globe, size: 14, color: P.cream),
              selected: _friendsOnly,
              onSelected: (v) => setState(() => _friendsOnly = v),
              selectedColor: P.wine,
              backgroundColor: P.surface2,
              showCheckmark: false,
              shape: const StadiumBorder(),
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: body(12.5, color: P.coral)),
          ),
        const SizedBox(height: 14),
        GoldButton(_busy ? 'Posting…' : 'Post', expand: true, busy: _busy, onPressed: _text.text.trim().isEmpty && _files.isEmpty ? null : _post),
      ],
    ),
  );
}

/* ======================= Parivar ======================= */

Color _hex(String s) {
  final h = s.replaceFirst('#', '');
  final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
  return v == null ? P.gold : Color(v);
}

class _ParivarTab extends StatefulWidget {
  const _ParivarTab();

  @override
  State<_ParivarTab> createState() => _ParivarTabState();
}

class _ParivarTabState extends State<_ParivarTab> {
  ParivarMe? _me;
  List<ParivarCard>? _cards;
  String _sort = 'popular';
  String _view = 'list';
  (List<ParivarRank>, ParivarRank?)? _rank;
  final _q = TextEditingController();
  bool _searching = false;
  Timer? _debounce;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _q.addListener(() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 250), _loadList);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final me = await getMyParivar();
      if (mounted) setState(() => _me = me);
    } catch (_) {}
    await _loadList();
  }

  Future<void> _loadList() async {
    try {
      final l = await listParivars(q: _q.text.trim(), sort: _sort);
      if (mounted) {
        setState(() {
          _cards = l;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiError ? e.message : "Parivar list didn't load.");
    }
  }

  Future<void> _loadRank(String period) async {
    setState(() {
      _view = period;
      _rank = null;
    });
    try {
      final r = await parivarRanking(period);
      if (mounted) setState(() => _rank = r);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiError ? e.message : "Rankings didn't load.");
    }
  }

  Future<void> _join(ParivarCard c) async {
    try {
      if (c.myApplication != null || _me?.appliedTo == c.id) {
        await withdrawParivar(c.id);
        if (mounted) showToast(context, 'Request withdrawn');
      } else {
        await joinParivar(c.id);
        if (mounted) showToast(context, c.open ? 'Welcome to ${c.name}!' : 'Request sent to ${c.name}');
      }
      await _load();
    } catch (e) {
      if (mounted) showToast(context, e is ApiError ? e.message : "That didn't work.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    if (me != null && !me.enabled) {
      return _Empty(icon: LucideIcons.usersRound, title: 'Parivar is coming soon', text: 'Get your people ready!');
    }
    final mine = me?.parivarId;
    final myCard = mine == null ? null : _cards?.where((c) => c.id == mine).firstOrNull;
    return RefreshIndicator(
      color: P.gold,
      backgroundColor: P.surface,
      onRefresh: () => _view == 'list' ? _load() : _loadRank(_view),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 130),
        children: [
          Row(
            children: [
              _ActionTile(
                icon: LucideIcons.trophy,
                label: 'Rankings',
                on: _view != 'list',
                onTap: () => _view == 'list' ? _loadRank('weekly') : setState(() => _view = 'list'),
              ),
              const SizedBox(width: 8),
              _ActionTile(
                icon: LucideIcons.search,
                label: 'Search',
                on: _searching,
                onTap: () => setState(() {
                  _view = 'list';
                  _searching = !_searching;
                }),
              ),
              const SizedBox(width: 8),
              _ActionTile(
                icon: LucideIcons.plus,
                label: 'Create',
                onTap: () => mine != null ? showToast(context, 'You are already in a Parivar.') : pushPage(context, const ParivarCreateScreen()).then((_) => _load()),
              ),
              const SizedBox(width: 8),
              _ActionTile(
                icon: LucideIcons.usersRound,
                label: 'My Parivar',
                onTap: () => mine == null ? showToast(context, 'Join a Parivar first.') : openParivarChat(context, mine).then((_) => _load()),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (myCard != null) ...[_ParivarRow(c: myCard, mine: true, onTap: () {}, onOpen: () => openParivarChat(context, myCard.id)), const SizedBox(height: 12)],
          if (_searching && _view == 'list') ...[SearchBox(controller: _q, hint: 'Search Parivar by name or ID'), const SizedBox(height: 12)],
          if (_view == 'list') ...[
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final s in const [('popular', 'Popular'), ('top', 'Top level'), ('weekly', 'This week'), ('new', 'New')]) ...[
                    _ScopeChip(
                      label: s.$2,
                      on: _sort == s.$1,
                      onTap: () {
                        setState(() => _sort = s.$1);
                        _loadList();
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_error != null && _cards == null) _Retry(text: _error!, onTap: _load),
            if (_cards == null && _error == null) const _Skeleton(heights: [86, 86, 86], padded: false),
            if (_cards != null && _cards!.isEmpty) _Empty(icon: LucideIcons.usersRound, title: 'No Parivar found', text: 'Try another name, or create one.'),
            for (var i = 0; i < (_cards?.length ?? 0); i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _FadeIn(
                  index: i,
                  child: _ParivarRow(
                    c: _cards![i],
                    onOpen: () => (_cards![i].id == mine ? openParivarChat : openParivar)(context, _cards![i].id).then((_) => _load()),
                    mine: _cards![i].id == mine,
                    applied: _cards![i].myApplication != null || me?.appliedTo == _cards![i].id,
                    canJoin: mine == null,
                    onTap: () => _join(_cards![i]),
                  ),
                ),
              ),
          ] else ...[
            Row(
              children: [
                _ScopeChip(label: 'This week', on: _view == 'weekly', onTap: () => _loadRank('weekly')),
                const SizedBox(width: 8),
                _ScopeChip(label: 'All time', on: _view == 'total', onTap: () => _loadRank('total')),
              ],
            ),
            const SizedBox(height: 12),
            if (_rank == null) const _Skeleton(heights: [60, 60, 60, 60], padded: false),
            if (_rank != null && _rank!.$1.isEmpty) _Empty(icon: LucideIcons.trophy, title: 'No rankings yet', text: 'Earn EXP together to climb.'),
            if (_rank != null)
              for (final r in _rank!.$1) _RankRow(r: r, mine: r.id == mine),
            if (_rank?.$2 != null && !_rank!.$1.any((r) => r.id == _rank!.$2!.id)) ...[Divider(color: P.line), _RankRow(r: _rank!.$2!, mine: true)],
          ],
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _ActionTile({required this.icon, required this.label, this.on = false, required this.onTap});

  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: on ? P.maroonGradient : null,
          color: on ? null : P.surface,
          border: Border.all(color: on ? P.gold.withValues(alpha: .5) : P.line),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: P.gold),
            const SizedBox(height: 4),
            Text(label, maxLines: 1, style: body(11, weight: FontWeight.w800)),
          ],
        ),
      ),
    ),
  );
}

class _Emblem extends StatelessWidget {
  final String color, emblem, sign;
  final String? logoUrl;
  final double size;
  const _Emblem({required this.color, required this.emblem, required this.sign, this.logoUrl, this.size = 52});

  @override
  Widget build(BuildContext context) {
    final c = _hex(color);
    final inner = logoUrl != null
        ? ClipRRect(
            borderRadius: BorderRadius.circular(size * .28),
            child: netImage(cacheWidth: 360, logoUrl!, width: size, height: size, fit: BoxFit.cover),
          )
        : Center(
            child: Text(emblem.isNotEmpty ? emblem : (sign.isNotEmpty ? sign.characters.first : '★'), style: TextStyle(fontSize: size * .45)),
          );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .3),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: .9), Color.lerp(c, Colors.black, .55)!]),
        border: Border.all(color: P.fg(.25)),
        boxShadow: [BoxShadow(color: c.withValues(alpha: .4), blurRadius: 14, spreadRadius: -4)],
      ),
      child: inner,
    );
  }
}

class _ParivarRow extends StatelessWidget {
  final ParivarCard c;
  final bool mine, applied, canJoin;
  final VoidCallback onTap;
  final VoidCallback? onOpen;
  const _ParivarRow({required this.c, this.mine = false, this.applied = false, this.canJoin = false, required this.onTap, this.onOpen});

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onOpen,
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: mine ? null : P.surface.withValues(alpha: .92),
        gradient: mine ? P.maroonGradient : null,
        border: Border.all(color: mine ? P.gold.withValues(alpha: .5) : P.line),
      ),
      child: Row(
        children: [
          _Emblem(color: c.color, emblem: c.emblem, sign: c.sign, logoUrl: c.logoUrl),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(15.5)),
                    ),
                    if (c.sign.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: _hex(c.color).withValues(alpha: .25), borderRadius: BorderRadius.circular(6)),
                        child: Text(
                          c.sign,
                          style: body(10.5, weight: FontWeight.w900, color: _hex(c.color)),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text('Lv ${c.level} · ${c.members}/${c.capacity} members${mine ? ' · Your Parivar' : ''}', style: body(11.5, color: P.muted)),
                if ((c.intro ?? '').isNotEmpty)
                  Text(
                    c.intro!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body(12, color: P.cream.withValues(alpha: .7)),
                  ),
              ],
            ),
          ),
          if (!mine && canJoin)
            GestureDetector(
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  gradient: applied ? null : P.goldGradient,
                  color: applied ? P.surface2 : null,
                  border: applied ? Border.all(color: P.lineStrong) : null,
                ),
                child: Text(
                  applied ? 'Requested' : (c.open ? 'Join' : 'Apply'),
                  style: body(12, weight: FontWeight.w900, color: applied ? P.muted : P.onGold),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _RankRow extends StatelessWidget {
  final ParivarRank r;
  final bool mine;
  const _RankRow({required this.r, this.mine = false});

  @override
  Widget build(BuildContext context) {
    final medal = switch (r.rank) {
      1 => const Color(0xFFFFD36B),
      2 => const Color(0xFFD7DCE6),
      3 => const Color(0xFFE0A36B),
      _ => null,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: mine ? P.wine2 : P.surface.withValues(alpha: .92),
        border: Border.all(color: mine ? P.gold.withValues(alpha: .4) : P.line),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: medal != null
                ? Icon(LucideIcons.medal, color: medal, size: 24)
                : Text(
                    '${r.rank}',
                    textAlign: TextAlign.center,
                    style: display(15, color: P.muted),
                  ),
          ),
          const SizedBox(width: 8),
          _Emblem(color: r.color, emblem: r.emblem, sign: r.sign, logoUrl: r.logoUrl, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: body(14, weight: FontWeight.w800),
                ),
                Text('Lv ${r.level} · ${r.members} members', style: body(11.5, color: P.muted)),
              ],
            ),
          ),
          Text(formatCoins(r.score), style: display(15, color: P.gold)),
        ],
      ),
    );
  }
}

/* ======================= shared ======================= */

class _SmallGold extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _SmallGold({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]),
      ),
      child: Text(
        label,
        style: body(12.5, weight: FontWeight.w900, color: P.onGold),
      ),
    ),
  );
}

class _FadeIn extends StatelessWidget {
  final int index;
  final Widget child;
  const _FadeIn({required this.index, required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: 300 + min(index, 6) * 60),
    curve: Curves.easeOut,
    builder: (_, v, c) => Opacity(
      opacity: v,
      child: Transform.translate(offset: Offset(0, (1 - v) * 10), child: c),
    ),
    child: child,
  );
}

class _Skeleton extends StatefulWidget {
  final List<double> heights;
  final bool padded;
  const _Skeleton({required this.heights, this.padded = true});

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: .45, end: 1.0).animate(_c),
    child: Padding(
      padding: widget.padded ? const EdgeInsets.fromLTRB(16, 12, 16, 0) : EdgeInsets.zero,
      child: Column(
        children: [
          for (final h in widget.heights)
            Container(
              height: h,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: P.fg(.05),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: P.gold.withValues(alpha: .08)),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title, text;
  const _Empty({required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
    child: Column(
      children: [
        Icon(icon, size: 40, color: P.gold.withValues(alpha: .7)),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: display(16, weight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          textAlign: TextAlign.center,
          style: body(12.5, color: P.muted),
        ),
      ],
    ),
  );
}

class _Retry extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  const _Retry({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(18)),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: body(13, color: P.coral),
      ),
    ),
  );
}

/// The Parivar list and rankings on a page of its own (opened from a Parivar's page).
class ParivarListPage extends StatelessWidget {
  const ParivarListPage({super.key});

  @override
  Widget build(BuildContext context) => const SubPage(title: 'Parivar', child: _ParivarTab());
}
