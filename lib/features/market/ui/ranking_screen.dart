/// Ranking (components/market/RankingScreen.tsx): Popularity, VIP, Couple, Room, BFF and Family leaderboards,
/// the top 3 in their frames, your own row at the bottom. PK opens its own board.
library;

import 'package:panchayat/shared/widgets/vip_name.dart';
import 'package:panchayat/features/cp/ui/love_home_screen.dart' show openLoveHome;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/discover/data/discover_api.dart';
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/person_sheet.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart';
import 'package:panchayat/features/market/ui/pk_coins_screen.dart';
import 'package:panchayat/features/market/ui/wallet_sheet.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

const _tabs = [('popularity', 'Popularity', 'Charm'), ('vip', 'VIP', 'Coins spent'), ('couple', 'Couple', 'Love'), ('room', 'Room', 'Room points'), ('bff', 'BFF', 'Intimacy'), ('family', 'Family', 'Activeness')];
const _periods = [('today', 'Today'), ('yesterday', 'Yesterday'), ('week', 'This week')];

// Left to right: 2nd, 1st, 3rd.
const _podium = [
  (place: 2, frame: 'assets/art/rank-2.png', size: 116.0, cy: .471, hole: .43, ring: Color(0xFFC9D6FF), lift: 28.0),
  (place: 1, frame: 'assets/art/rank-1.png', size: 136.0, cy: .484, hole: .44, ring: Color(0xFFFFD36E), lift: 0.0),
  (place: 3, frame: 'assets/art/rank-3.png', size: 116.0, cy: .453, hole: .40, ring: Color(0xFFFFB59A), lift: 36.0),
];

final _backdrop = BoxDecoration(
  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface2, P.surface, P.surface, P.ink], stops: [0, .2, .55, 1]),
);

class RankingScreen extends StatefulWidget {
  const RankingScreen({super.key});

  @override
  State<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends State<RankingScreen> {
  String _tab = 'popularity';
  String _period = 'today';
  bool _celeb = false;
  List<RankRow>? _rows;
  ({int? rank, int value})? _me;
  String? _error;
  CpCouple? _myCp;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    getMyCp().then((c) => mounted ? setState(() => _myCp = c) : null, onError: (_) {});
    _load();
  }

  Future<void> _load() async {
    if (_tab == 'bff' || _tab == 'family') return;
    final t = ++_ticket;
    setState(() => (_rows = null, _error = null, _me = null));
    try {
      if (_tab == 'couple') {
        final rows = await getCpRanking(_period);
        if (mounted && t == _ticket) setState(() => _rows = rows);
      } else {
        final (rows, rank, value) = await getRanking(_tab == 'popularity' ? 'charm' : _tab == 'vip' ? 'wealth' : 'room', _period);
        if (mounted && t == _ticket) setState(() => (_rows = rows, _me = (rank: rank, value: value)));
      }
    } catch (e) {
      if (mounted && t == _ticket) setState(() => _error = errText(e));
    }
  }

  void _pickTab(String id) {
    setState(() => _tab = id);
    _load();
  }

  String get _unit => _tabs.firstWhere((t) => t.$1 == _tab).$3;

  void _open(RankRow r) async {
    if (_tab == 'room') {
      if (!r.live || r.roomId == null) return showToast(context, 'This room is not live right now.');
      try {
        final room = await getRoomById(r.roomId!);
        if (mounted) openRoom(context, room);
      } catch (e) {
        if (mounted) showToast(context, errText(e));
      }
      return;
    }
    final myId = SessionScope.read(context).profile?.id;
    final id = r.userId == myId && r.userB != null ? r.userB : r.userId;
    // A couple opens their CP space (Love Home), like the web
    if (_tab == 'couple') {
      if (id != null) openLoveHome(context, id == myId ? null : id);
      return;
    }
    if (id == null || id == myId) return;
    showPersonSheet(context, userId: id, name: id == r.userB ? r.nameB : r.name, avatarUrl: id == r.userB ? r.avatarB : r.avatarUrl);
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final myId = session.profile?.id;
    final celeb = (_tab == 'popularity' || _tab == 'vip') && _celeb;
    return Scaffold(
      backgroundColor: P.ink,
      body: DecoratedBox(
        decoration: _backdrop,
        child: Column(children: [
          Container(
            color: P.surface2.withValues(alpha: 0.8),
            child: SafeArea(
              bottom: false,
              child: Column(children: [
                SizedBox(
                  height: 48,
                  child: Row(children: [
                    IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(LucideIcons.chevronLeft, size: 26, color: P.cream)),
                    Expanded(child: Text('Ranking', textAlign: TextAlign.center, style: display(18))),
                    const SizedBox(width: 48),
                  ]),
                ),
                SizedBox(
                  height: 34,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                    for (final t in _tabs) _TabText(label: t.$2, on: _tab == t.$1, onTap: () => _pickTab(t.$1)),
                    _TabText(label: 'PK', on: false, onTap: () => pushPage(context, const PkCoinsScreen())),
                  ]),
                ),
                if (_tab == 'family')
                  const SizedBox(height: 4)
                else if (_tab != 'bff')
                  _Switch(
                    items: [for (final p in _periods) (p.$1, p.$2), if (_tab == 'popularity' || _tab == 'vip') ('celeb', 'Celebrity')],
                    value: celeb ? 'celeb' : _period,
                    onPick: (v) {
                      if (v == 'celeb') return setState(() => _celeb = true);
                      setState(() => (_celeb = false, _period = v));
                      _load();
                    },
                  ),
              ]),
            ),
          ),
          Expanded(
            child: switch (_tab) {
              'bff' => const _BffBoard(),
              'family' => const _FamilyBoard(),
              _ when celeb => _CelebrityBoard(key: ValueKey(_tab), type: _tab == 'vip' ? 'wealth' : 'charm'),
              _ => _board(myId),
            },
          ),
          if (_tab != 'bff' && _tab != 'family' && !celeb) _myBar(session),
        ]),
      ),
    );
  }

  Widget _board(String? myId) {
    final rows = _rows ?? const <RankRow>[];
    final top = [rows.elementAtOrNull(1), rows.elementAtOrNull(0), rows.elementAtOrNull(2)];
    return RefreshIndicator(
      color: P.gold,
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, r) in top.indexed)
              Expanded(
                flex: i == 1 ? 115 : 100,
                child: r == null
                    ? const SizedBox()
                    : GestureDetector(
                        onTap: () => _open(r),
                        child: Padding(
                          padding: EdgeInsets.only(top: _podium[i].lift),
                          child: Column(children: [
                            _RankFrame(r: r, room: _tab == 'room', pd: _podium[i]),
                            Transform.translate(
                              offset: const Offset(0, -4),
                              child: VipName(vip: r.vipLevel, align: Alignment.center, child: Text(_title(r), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: display(13, weight: FontWeight.w700, color: vipNameColor(r.vipLevel)))),
                            ),
                            Text(inr(r.value), style: body(12.5, weight: FontWeight.w800, color: _podium[i].ring)),
                          ]),
                        ),
                      ),
              ),
          ]),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(12, 16, 12, 0),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(24), border: Border.all(color: P.fg(.1))),
          child: Column(children: [
            for (final (i, r) in rows.skip(3).take(27).indexed)
              InkWell(
                onTap: () => _open(r),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _mine(r, myId) ? P.gold.withValues(alpha: .1) : null,
                    border: Border(bottom: BorderSide(color: P.fg(.06))),
                  ),
                  child: Row(children: [
                    SizedBox(width: 24, child: Text('${i + 4}', textAlign: TextAlign.center, style: display(15, color: P.cream.withValues(alpha: .7)))),
                    const SizedBox(width: 12),
                    _Pics(r: r, room: _tab == 'room', size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: VipName(vip: r.vipLevel, child: Text(_mine(r, myId) && _tab != 'room' ? '${_title(r)} (you)' : _title(r),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14.5, weight: FontWeight.w600, color: vipNameColor(r.vipLevel)))),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(inr(r.value), style: body(14, weight: FontWeight.w800, color: P.gold)),
                      Text(_unit, style: body(10.5, color: P.cream.withValues(alpha: .5))),
                    ]),
                  ]),
                ),
              ),
            if (_error != null)
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), child: Text(_error!, textAlign: TextAlign.center, style: body(13, color: P.coral)))
            else if (_rows == null)
              Padding(padding: const EdgeInsets.all(24), child: Text('Loading…', style: body(13, color: P.muted)))
            else if (rows.length <= 3)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                child: Text(
                  rows.isNotEmpty ? 'Nobody else here yet.' : _tab == 'couple' ? 'No couples here yet. Gifts between partners count.' : 'Nobody here yet. Gifts sent in rooms count.',
                  textAlign: TextAlign.center,
                  style: body(13, color: P.muted),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  String _title(RankRow r) => r.nameB != null ? '${r.name} & ${r.nameB}' : r.name;
  bool _mine(RankRow r, String? myId) => myId != null && (r.userId == myId || r.userB == myId);

  Widget _myBar(Session session) {
    final profile = session.profile;
    final myId = profile?.id;
    final rows = _rows ?? const <RankRow>[];
    final idx = rows.indexWhere((r) => _mine(r, myId));
    final row = idx >= 0 ? rows[idx] : null;
    final value = row?.value ?? (_tab == 'couple' || _tab == 'room' ? 0 : _me?.value ?? 0);
    final rank = row != null ? idx + 1 : (_me?.rank != null && value > 0 ? _me!.rank : null);
    final cp = _myCp;
    final String title;
    Widget pic;
    if (_tab == 'couple') {
      title = cp != null ? '${cp.people[cp.a]?.name ?? 'Someone'} & ${cp.people[cp.b]?.name ?? 'Someone'}' : 'No CP yet';
      pic = cp != null ? _Pair(a: cp.people[cp.a]?.avatarUrl, b: cp.people[cp.b]?.avatarUrl, size: 40) : Avatar(url: profile?.avatarUrl, size: 40);
    } else if (_tab == 'room') {
      title = row?.name ?? 'Your room';
      pic = Avatar(url: profile?.avatarUrl, size: 40);
    } else {
      title = profile?.fullName ?? 'You';
      pic = Avatar(url: profile?.avatarUrl, size: 40);
    }
    final (label, go) = switch (_tab) {
      'popularity' => ('Get gifts', () => Navigator.of(context).maybePop()),
      'vip' => ('Add coins', () => openWallet(context)),
      'couple' => (cp != null ? 'Love Home' : 'Find a CP', () => openLoveHome(context)),
      _ => ('Create room', () => Navigator.of(context).maybePop()),
    };
    return Container(
      padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(color: P.ink2, border: Border(top: BorderSide(color: P.fg(.1)))),
      child: Row(children: [
        SizedBox(width: 24, child: Text(rank != null ? '$rank' : '–', textAlign: TextAlign.center, style: display(15, color: P.cream.withValues(alpha: .7)))),
        const SizedBox(width: 12),
        pic,
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700)),
            Text('$_unit ${inr(value)}', style: body(11.5, color: P.cream.withValues(alpha: .55))),
          ]),
        ),
        GestureDetector(
          onTap: go,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
            child: Text(label, style: body(12.5, weight: FontWeight.w700, color: P.ink)),
          ),
        ),
      ]),
    );
  }
}

class _TabText extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _TabText({required this.label, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.only(right: 20),
          child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
            Text(label, style: display(16, weight: FontWeight.w700, color: on ? P.cream : P.cream.withValues(alpha: .45))),
            const SizedBox(height: 5),
            AnimatedContainer(duration: const Duration(milliseconds: 200), height: 3, width: on ? 28 : 0, decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99))),
          ]),
        ),
      );
}

/// The web's rounded black/30 period switch.
class _Switch extends StatelessWidget {
  final List<(String, String)> items;
  final String value;
  final ValueChanged<String> onPick;
  const _Switch({required this.items, required this.value, required this.onPick});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.fg(.1))),
        child: Row(children: [
          for (final (id, label) in items)
            Expanded(
              child: GestureDetector(
                onTap: () => onPick(id),
                child: Container(
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: value == id && id != 'celeb' ? P.cream : null,
                    gradient: value == id && id == 'celeb' ? const LinearGradient(colors: [Color(0xFFF6D27A), Color(0xFFFFB84D)]) : null,
                  ),
                  child: Text(label, style: body(12.5, weight: FontWeight.w700, color: value == id ? (id == 'celeb' ? P.surface2 : P.ink) : P.cream.withValues(alpha: .65))),
                ),
              ),
            ),
        ]),
      );
}

class _RankFrame extends StatelessWidget {
  final RankRow r;
  final bool room;
  final ({int place, String frame, double size, double cy, double hole, Color ring, double lift}) pd;
  const _RankFrame({required this.r, required this.room, required this.pd});

  @override
  Widget build(BuildContext context) {
    final hole = (pd.size * pd.hole).roundToDouble();
    return SizedBox(
      width: pd.size,
      height: pd.size,
      child: Stack(children: [
        Positioned(
          left: (pd.size - hole) / 2,
          top: pd.size * pd.cy - hole / 2,
          width: hole,
          height: hole,
          child: ClipOval(
            child: ColoredBox(
              color: P.ink,
              child: Center(
                child: room
                    ? _RoomPic(name: r.name, size: hole)
                    : r.userB != null
                        ? _Pair(a: r.avatarUrl, b: r.avatarB, size: hole * .56 / .8)
                        : Avatar(url: r.avatarUrl, size: hole),
              ),
            ),
          ),
        ),
        Positioned.fill(child: IgnorePointer(child: Image.asset(pd.frame, fit: BoxFit.fill))),
      ]),
    );
  }
}

class _Pics extends StatelessWidget {
  final RankRow r;
  final bool room;
  final double size;
  const _Pics({required this.r, required this.room, required this.size});

  @override
  Widget build(BuildContext context) => room
      ? ClipRRect(borderRadius: BorderRadius.circular(12), child: _RoomPic(name: r.name, size: size))
      : r.userB != null
          ? _Pair(a: r.avatarUrl, b: r.avatarB, size: size)
          : Avatar(url: r.avatarUrl, size: size);
}

/// Two faces overlapping with a heart under them (a couple).
class _Pair extends StatelessWidget {
  final String? a, b;
  final double size;
  const _Pair({this.a, this.b, required this.size});

  @override
  Widget build(BuildContext context) {
    final s = (size * .8).roundToDouble();
    return SizedBox(
      width: s * 2 - 10,
      height: s + 6,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(left: 0, top: 0, child: Avatar(url: a, size: s)),
        Positioned(left: s - 10, top: 0, child: Avatar(url: b, size: s)),
        Positioned(left: 0, right: 0, bottom: -2, child: Icon(Icons.favorite, size: 16, color: P.pink)),
      ]),
    );
  }
}

class _RoomPic extends StatelessWidget {
  final String name;
  final double size;
  const _RoomPic({required this.name, required this.size});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A1A2E), P.surface2])),
        child: Text(name.isEmpty ? '★' : name.characters.first.toUpperCase(), style: display(size * .42, color: P.gold)),
      );
}

/* ---------------- BFF ---------------- */

const bffRelations = {
  'brosis': ('Bro/Sis', '🍀', Color(0xFF5FE0C6)),
  'besties': ('Bestie', '🎀', Color(0xFFFF7FA8)),
  'bro': ('Bro', '✊🏻', Color(0xFF7FB6FF)),
  'confidant': ('Confidant', '🧩', Color(0xFFB48BFF)),
  'apprentice': ('Apprentice', '🛡️', Color(0xFFF2C063)),
  'sibling': ('Sibling', '☘️', Color(0xFF6FE3A2)),
};
const bffTagThresholds = [0, 13140, 33440, 83600, 131400, 250000, 333000, 520000, 1314000, 2500000];
int bffTagLevel(int intimacy) {
  var lv = 0;
  for (var i = 0; i < bffTagThresholds.length; i++) {
    if (intimacy >= bffTagThresholds[i]) lv = i + 1;
  }
  return lv;
}

typedef _BP = ({String userId, String name, String? avatarUrl, int? vipLevel});
_BP _readBP(dynamic v) {
  final o = obj(v) ?? const {};
  return (userId: str(o['userId']) ?? '', name: str(o['name']) ?? 'Panchayat member', avatarUrl: mediaSrc(o['avatarUrl']), vipLevel: o['vipLevel'] is num ? (o['vipLevel'] as num).toInt() : null);
}

class _BffBoard extends StatefulWidget {
  const _BffBoard();

  @override
  State<_BffBoard> createState() => _BffBoardState();
}

class _BffBoardState extends State<_BffBoard> {
  String _period = 'week';
  List<({int rank, String relation, int intimacy, int value, _BP a, _BP b})>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = _period;
    setState(() => (_rows = null, _error = null));
    try {
      final d = obj(await Api.instance.call('/api/v1/rankings/bff?period=$p', auth: true, forbiddenIsAccess: true)) ?? const {};
      final list = d['rows'] is List ? d['rows'] as List : const [];
      final rows = [
        for (final x in list)
          if (obj(x) case final o?)
            (rank: numOf(o['rank'])?.toInt() ?? 0, relation: str(o['relation']) ?? 'besties', intimacy: numOf(o['intimacy'])?.toInt() ?? 0, value: numOf(o['value'])?.toInt() ?? 0, a: _readBP(o['a']), b: _readBP(o['b'])),
      ];
      if (mounted && p == _period) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  void _open(_BP p) => showPersonSheet(context, userId: p.userId, name: p.name, avatarUrl: p.avatarUrl);

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        _Switch(
            items: const [('week', 'Weekly'), ('total', 'Total')],
            value: _period,
            onPick: (v) {
              _period = v;
              _load();
            }),
        if (_error != null)
          _ErrorCard(_error!)
        else if (_rows == null)
          const Padding(padding: EdgeInsets.symmetric(vertical: 56), child: Spinner())
        else if (_rows!.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
            child: Text('No tag pairs yet ${_period == 'week' ? 'this week' : ''}. Gifts between two people with a tag (Bestie, BFF and more) raise their Intimacy.', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .55))),
          )
        else
          for (final r in _rows!) _bffRow(r),
      ]);

  Widget _bffRow(({int rank, String relation, int intimacy, int value, _BP a, _BP b}) r) {
    final rel = bffRelations[r.relation] ?? bffRelations['besties']!;
    final lv = bffTagLevel(r.intimacy);
    const crown = [Color(0xFFF6C64A), Color(0xFFC9D3FF), Color(0xFFF0A56A)];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(colors: [Color(0xFF4A1D6E), Color(0xFF5A2585), Color(0xFF4A1D6E)]),
        border: Border.all(color: P.gold.withValues(alpha: .4)),
      ),
      child: Row(children: [
        SizedBox(
          width: 36,
          child: r.rank <= 3
              ? Stack(alignment: Alignment.center, children: [
                  Text('👑', style: TextStyle(fontSize: 22, color: crown[r.rank - 1])),
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text('${r.rank}', style: display(11, weight: FontWeight.w900, color: P.surface2))),
                ])
              : Text('${r.rank}', textAlign: TextAlign.center, style: display(18, weight: FontWeight.w900)),
        ),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: () => _open(r.a),
          child: SizedBox(
            width: 104,
            height: 62,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned(left: 0, top: 2, child: _ring(r.a)),
              Positioned(left: 46, top: 2, child: _ring(r.b)),
              Positioned(left: 0, right: 0, top: 4, child: Text(rel.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22))),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D27A), Color(0xFFD99A2B)]), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white70)),
                    child: Text('Lv$lv', style: body(10, weight: FontWeight.w900, color: P.surface2)),
                  ),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final p in [r.a, r.b])
              GestureDetector(
                onTap: () => _open(p),
                child: VipName(vip: p.vipLevel, child: Text('${rel.$2} ${p.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: display(14, weight: FontWeight.w700, color: vipNameColor(p.vipLevel)))),
              ),
            Text('${rel.$1} · Lv $lv', style: body(11.5, weight: FontWeight.w700, color: rel.$3)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(inr(r.value), style: display(16, weight: FontWeight.w900)),
          Text('Intimacy', style: body(11, color: P.cream.withValues(alpha: .55))),
        ]),
      ]),
    );
  }

  Widget _ring(_BP p) => Container(
        decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white70),
        padding: const EdgeInsets.all(2),
        child: Avatar(url: p.avatarUrl, size: 54),
      );
}

class _ErrorCard extends StatelessWidget {
  final String text;
  const _ErrorCard(this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        decoration: BoxDecoration(color: P.wine, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.coral.withValues(alpha: .25))),
        child: Text(text, textAlign: TextAlign.center, style: body(13, color: const Color(0xFFFFB0B4))),
      );
}

/* ---------------- Celebrity ---------------- */

String _monthKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
String _shift(String key, int by) {
  final p = key.split('-').map(int.parse).toList();
  return _monthKey(DateTime(p[0], p[1] + by, 1));
}

const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
String _monthLabel(String key) {
  if (key == _monthKey(DateTime.now())) return 'This Month';
  final p = key.split('-').map(int.parse).toList();
  return '${_monthNames[p[1] - 1]} ${p[0]}';
}

class _CelebrityBoard extends StatefulWidget {
  final String type;
  const _CelebrityBoard({super.key, required this.type});

  @override
  State<_CelebrityBoard> createState() => _CelebrityBoardState();
}

class _CelebrityBoardState extends State<_CelebrityBoard> {
  String _month = _monthKey(DateTime.now());
  List<({String day, String userId, String name, String? avatarUrl, int? vipLevel})>? _days;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = _month;
    setState(() => (_days = null, _error = null));
    try {
      final d = obj(await Api.instance.call('/api/v1/rankings/celebrity?month=$m&type=${widget.type}', auth: true, forbiddenIsAccess: true)) ?? const {};
      final list = d['days'] is List ? d['days'] as List : const [];
      final days = [
        for (final x in list)
          if (obj(x) case final o? when o['day'] is String)
            (day: o['day'] as String, userId: str(o['userId']) ?? '', name: str(o['name']) ?? 'Panchayat member', avatarUrl: mediaSrc(o['avatarUrl']), vipLevel: o['vipLevel'] is num ? (o['vipLevel'] as num).toInt() : null),
      ];
      if (mounted && m == _month) setState(() => _days = days);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  void _go(int by) {
    _month = _shift(_month, by);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final atNow = _month.compareTo(_monthKey(DateTime.now())) >= 0;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
      Row(children: [
        Expanded(child: Container(height: 1, decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.transparent, P.gold.withValues(alpha: .5)])))),
        const SizedBox(width: 12),
        Container(
          height: 44,
          width: 220,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(colors: [Color(0xFF5A1A2E), Color(0xFF7A2440), Color(0xFF5A1A2E)]),
            border: Border.all(color: P.gold.withValues(alpha: .5)),
            boxShadow: [BoxShadow(color: const Color(0x1F000000), blurRadius: 20, offset: const Offset(0, 6), spreadRadius: -8)],
          ),
          child: Row(children: [
            IconButton(onPressed: () => _go(-1), icon: Icon(LucideIcons.chevronLeft, size: 20, color: P.cream)),
            Expanded(child: Text(_monthLabel(_month), textAlign: TextAlign.center, style: display(16))),
            IconButton(onPressed: atNow ? null : () => _go(1), icon: Icon(LucideIcons.chevronRight, size: 20, color: P.cream.withValues(alpha: atNow ? .3 : 1))),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(child: Container(height: 1, decoration: BoxDecoration(gradient: LinearGradient(colors: [P.gold.withValues(alpha: .5), Colors.transparent])))),
      ]),
      const SizedBox(height: 12),
      if (_error != null)
        _ErrorCard(_error!)
      else if (_days == null)
        const Padding(padding: EdgeInsets.symmetric(vertical: 56), child: Spinner())
      else if (_days!.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
          child: Text(
            'No celebrity yet this month. ${widget.type == 'wealth' ? "The person who spends the most coins on gifts in a day becomes that day's VIP celebrity." : "The person who receives the most Charm in a day becomes that day's celebrity."}',
            textAlign: TextAlign.center,
            style: body(13, color: P.cream.withValues(alpha: .55)),
          ),
        )
      else
        GridView.count(
          padding: EdgeInsets.zero,
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 16,
          childAspectRatio: .68,
          children: [
            for (final d in _days!)
              GestureDetector(
                onTap: () => showPersonSheet(context, userId: d.userId, name: d.name, avatarUrl: d.avatarUrl),
                child: Column(children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D27A), Color(0xFFB8862F)]),
                        boxShadow: [BoxShadow(color: const Color(0x1F000000), blurRadius: 20, offset: const Offset(0, 8), spreadRadius: -10)],
                      ),
                      child: Stack(children: [
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(15),
                            child: ColoredBox(
                              color: P.surface2,
                              child: d.avatarUrl != null
                                  ? netImage(cacheWidth: 360, d.avatarUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())
                                  : Center(child: Text(d.name.isEmpty ? '?' : d.name.characters.first, style: display(30, weight: FontWeight.w900, color: P.gold.withValues(alpha: .8)))),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 20,
                          child: ClipRRect(
                            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15)),
                            child: const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xFFB8862F), Colors.transparent]))),
                          ),
                        ),
                        Positioned(left: 0, right: 0, bottom: 2, child: Icon(LucideIcons.crown, size: 14, color: P.cream)),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 6),
                  VipName(vip: d.vipLevel, align: Alignment.center, child: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(14, color: vipNameColor(d.vipLevel)))),
                  Text('${d.day.split('-')[2]}/${d.day.split('-')[1]}', style: body(13, weight: FontWeight.w600, color: P.cream.withValues(alpha: .55))),
                ]),
              ),
          ],
        ),
    ]);
  }
}

/* ---------------- Family (Parivar) ---------------- */

Color _hex(String s) {
  final h = s.replaceFirst('#', '');
  return Color(int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16) ?? 0xFFE7BC72);
}

class _FamilyBoard extends StatefulWidget {
  const _FamilyBoard();

  @override
  State<_FamilyBoard> createState() => _FamilyBoardState();
}

class _FamilyBoardState extends State<_FamilyBoard> {
  String _period = 'weekly';
  (List<ParivarRank>, ParivarRank?)? _data;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = _period;
    setState(() => _data = null);
    try {
      final d = await parivarRanking(p);
      if (mounted && p == _period) setState(() => _data = d);
    } catch (_) {
      if (mounted) setState(() => _data = (const <ParivarRank>[], null));
    }
  }

  void _open(ParivarRank r) => showToast(context, r.name);

  @override
  Widget build(BuildContext context) {
    final d = _data;
    const banner = [
      (colors: [Color(0xFF3F7FE0), Color(0xFF1C4A9A)], edge: Color(0xFFC9D6FF), logo: 62.0, lift: 24.0),
      (colors: [Color(0xFF2FA57E), Color(0xFF0F5A44)], edge: Color(0xFFFFD36E), logo: 76.0, lift: 0.0),
      (colors: [Color(0xFFC98A6A), Color(0xFF7C4A33)], edge: Color(0xFFFFB59A), logo: 62.0, lift: 24.0),
    ];
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
          _Switch(
              items: const [('weekly', 'Weekly'), ('total', 'Total')],
              value: _period,
              onPick: (v) {
                _period = v;
                _load();
              }),
          if (d == null)
            const Padding(padding: EdgeInsets.all(16), child: Skeleton(height: 288))
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final (i, r) in [d.$1.elementAtOrNull(1), d.$1.elementAtOrNull(0), d.$1.elementAtOrNull(2)].indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    flex: i == 1 ? 112 : 100,
                    child: r == null
                        ? const SizedBox()
                        : GestureDetector(
                            onTap: () => _open(r),
                            child: Padding(
                              padding: EdgeInsets.only(top: banner[i].lift),
                              child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                                Padding(
                                  padding: EdgeInsets.only(top: banner[i].logo - 36),
                                  child: ClipPath(
                                    clipper: _BannerClip(),
                                    child: Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.fromLTRB(6, 48, 6, 36),
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: banner[i].colors),
                                        border: Border(top: BorderSide(color: banner[i].edge, width: 2)),
                                        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                                      ),
                                      child: Column(children: [
                                        Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w800, color: Colors.white)),
                                        const SizedBox(height: 4),
                                        _Lv(r.level),
                                        const SizedBox(height: 6),
                                        Text(inr(r.score), style: body(14, weight: FontWeight.w800, color: Colors.white)),
                                      ]),
                                    ),
                                  ),
                                ),
                                Column(children: [
                                  Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                                    _Logo(r: r, size: banner[i].logo),
                                    Positioned(
                                      top: -8,
                                      child: Container(
                                        width: 24,
                                        height: 24,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(color: banner[i].edge, shape: BoxShape.circle),
                                        child: Text('${r.rank}', style: body(12, weight: FontWeight.w800, color: P.onGold)),
                                      ),
                                    ),
                                  ]),
                                ]),
                              ]),
                            ),
                          ),
                  ),
                ],
              ]),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(12, 16, 12, 0),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(24), border: Border.all(color: P.fg(.1))),
              child: Column(children: [
                for (final r in d.$1.skip(3).take(47))
                  InkWell(
                    onTap: () => _open(r),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(color: d.$2?.id == r.id ? P.gold.withValues(alpha: .1) : null, border: Border(bottom: BorderSide(color: P.fg(.06)))),
                      child: Row(children: [
                        SizedBox(width: 28, child: Text('${r.rank}', textAlign: TextAlign.center, style: display(16, color: P.cream.withValues(alpha: .7)))),
                        const SizedBox(width: 12),
                        _Logo(r: r, size: 48),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(16)),
                            const SizedBox(height: 2),
                            _Lv(r.level),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(inr(r.score), style: body(15, weight: FontWeight.w800, color: P.gold)),
                          Text('Activeness', style: body(10.5, color: P.cream.withValues(alpha: .5))),
                        ]),
                      ]),
                    ),
                  ),
                if (d.$1.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Text('No Parivar has any activeness yet.', style: body(13, color: P.muted))),
                if (d.$1.isNotEmpty && d.$1.length <= 3) Padding(padding: const EdgeInsets.all(24), child: Text('Nobody else here yet.', style: body(13, color: P.muted))),
              ]),
            ),
          ],
        ]),
      ),
      _bar(d?.$2),
    ]);
  }

  Widget _bar(ParivarRank? m) => Container(
        padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(color: P.ink2, border: Border(top: BorderSide(color: P.fg(.1)))),
        child: Row(children: [
          SizedBox(width: 36, child: Text(m == null ? '–' : (m.rank > 999 ? '999+' : '${m.rank}'), textAlign: TextAlign.center, style: display(15, color: P.cream.withValues(alpha: .7)))),
          const SizedBox(width: 12),
          m != null ? _Logo(r: m, size: 40) : Container(width: 44, height: 44, decoration: BoxDecoration(shape: BoxShape.circle, color: P.fg(.1))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m?.name ?? 'No Parivar yet', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700)),
              m != null
                  ? Row(children: [_Lv(m.level), const SizedBox(width: 6), Text(inr(m.score), style: body(11.5, color: P.cream.withValues(alpha: .55)))])
                  : Text('Join or start one', style: body(11.5, color: P.cream.withValues(alpha: .55))),
            ]),
          ),
          GestureDetector(
            onTap: () => showToast(context, m != null ? 'Open your Parivar from the Discover tab.' : 'Find a Parivar in the Discover tab.'),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
              child: Text(m != null ? 'Enter' : 'Find', style: body(12.5, weight: FontWeight.w700, color: P.ink)),
            ),
          ),
        ]),
      );
}

class _BannerClip extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width, s.height * .86)
    ..lineTo(s.width / 2, s.height)
    ..lineTo(0, s.height * .86)
    ..close();

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _Lv extends StatelessWidget {
  final int level;
  const _Lv(this.level);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF2D6F9E), Color(0xFF3FA7FF)]), borderRadius: BorderRadius.circular(6)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(LucideIcons.shield, size: 12, color: Colors.white),
          const SizedBox(width: 2),
          Text('$level', style: body(10.5, weight: FontWeight.w800, color: Colors.white)),
        ]),
      );
}

class _Logo extends StatelessWidget {
  final ParivarRank r;
  final double size;
  const _Logo({required this.r, required this.size});

  @override
  Widget build(BuildContext context) {
    final c = _hex(r.color);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: P.gold, width: 2),
        gradient: RadialGradient(center: const Alignment(-.4, -.5), colors: [c.withValues(alpha: .67), c.withValues(alpha: .2)]),
        color: P.surface,
      ),
      child: r.logoUrl != null
          ? netImage(cacheWidth: 360, r.logoUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())
          : Center(child: Text(r.emblem.isNotEmpty ? r.emblem : '★', style: TextStyle(fontSize: size * .5))),
    );
  }
}
