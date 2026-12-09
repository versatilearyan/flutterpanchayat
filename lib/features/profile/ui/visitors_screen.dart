/// Visitors (components/profile/ServerVisitors.tsx): who opened your profile (names show while your visitor log is on)
/// and whose profiles you opened. Plans and prices come from the admin panel; buying takes coins from your balance.
library;

import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/market/ui/wallet_sheet.dart';
import 'package:panchayat/features/profile/ui/user_profile_screen.dart';

typedef _Person = ({String? userId, String name, String? avatarUrl, int visits, DateTime lastAt, bool isNew});
typedef _Stats = ({int visitors, int totalVisits, int today, int newCount});

class _VisitList {
  final _Stats stats;
  final bool logOn;
  final DateTime? logUntil;
  final List<_Person> people;
  const _VisitList(this.stats, this.logOn, this.logUntil, this.people);
}

typedef _Plan = ({String id, String label, int days, int price, String? badge});

Future<_VisitList> _loadVisits(String kind) async {
  final d = obj(await Api.instance.call('/api/v1/visitors/me?kind=$kind', auth: true, forbiddenIsAccess: true)) ?? const {};
  final s = obj(d['stats']) ?? const {};
  int n(dynamic v) => (numOf(v) ?? 0).toInt();
  return _VisitList(
    (visitors: n(s['visitors']), totalVisits: n(s['totalVisits']), today: n(s['today']), newCount: n(s['newCount'])),
    d['logOn'] == true,
    DateTime.tryParse(str(d['logUntil']) ?? ''),
    [
      for (final x in listOf(d['people']))
        if (obj(x) case final o?)
          (
            userId: o['userId'] == null ? null : '${o['userId']}',
            name: str(o['name']) ?? 'Someone',
            avatarUrl: httpsUrl(o['avatarUrl']),
            visits: max(1, n(o['visits'])),
            lastAt: DateTime.tryParse(str(o['lastAt']) ?? '') ?? DateTime.now(),
            isNew: o['isNew'] == true,
          ),
    ],
  );
}

/// Your visitor numbers for the profile shortcut: total visitors and how many are new.
Future<({int visitors, int newCount})> getVisitorStats() async {
  final v = await _loadVisits('in');
  return (visitors: v.stats.visitors, newCount: v.stats.newCount);
}

String _ago(DateTime t) {
  final m = max(0, DateTime.now().difference(t).inMinutes);
  if (m < 1) return 'just now';
  if (m < 60) return '${m}m ago';
  final h = (m / 60).round();
  if (h < 24) return '${h}h ago';
  final d = (h / 24).round();
  return d == 1 ? 'yesterday' : '$d days ago';
}

String _left(DateTime until) {
  final ms = max(0, until.difference(DateTime.now()).inMilliseconds);
  final d = ms ~/ 86400000, h = (ms % 86400000) ~/ 3600000;
  return d > 0 ? '${d}d ${h}h' : '${h}h ${(ms % 3600000) ~/ 60000}m';
}

String _newId() => '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32).toRadixString(36)}';

class VisitorsScreen extends StatefulWidget {
  const VisitorsScreen({super.key});

  @override
  State<VisitorsScreen> createState() => _VisitorsScreenState();
}

class _VisitorsScreenState extends State<VisitorsScreen> {
  String _tab = 'in';
  final Map<String, _VisitList> _data = {};
  List<_Plan> _plans = [];
  String? _plan;
  bool _showPlans = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _load('in').then((v) {
      // Visitors count as seen once you can see who they are
      if (v?.logOn == true) _seen();
    });
    _load('out');
    Api.instance.call('/api/v1/visitors/plans', auth: true, forbiddenIsAccess: true).then((l) {
      final list = <_Plan>[
        for (final x in listOf(l))
          if (obj(x) case final o?)
            (id: '${o['id']}', label: '${o['label']}', days: max(1, (numOf(o['days']) ?? 1).toInt()), price: (numOf(o['price']) ?? 0).toInt(), badge: (str(o['badge']) ?? '').isEmpty ? null : str(o['badge'])),
      ];
      if (mounted) setState(() => (_plans = list, _plan ??= (list.where((p) => p.badge == 'POPULAR').firstOrNull ?? list.firstOrNull)?.id));
    }).catchError((_) {});
  }

  void _seen() => Api.instance.call('/api/v1/visitors/me/seen', method: 'POST', auth: true, forbiddenIsAccess: true).catchError((_) => null);

  Future<_VisitList?> _load(String k) async {
    try {
      final v = await _loadVisits(k);
      if (mounted) setState(() => _data[k] = v);
      return v;
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't load visitors.");
      return null;
    }
  }

  _Plan? get _chosen => _plans.where((p) => p.id == _plan).firstOrNull;

  Future<void> _buy() async {
    final c = _chosen;
    if (c == null) return;
    final session = SessionScope.read(context);
    if ((session.coins ?? 0) < c.price) {
      showToast(context, 'Not enough coins.');
      openWallet(context);
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.instance.call('/api/v1/visitors/plans/${c.id}/buy', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'requestId': _newId()});
      if (!mounted) return;
      showToast(context, 'Visitor log on for ${c.label} 👀');
      setState(() => _showPlans = false);
      session.refreshCoins();
      await _load('in');
      _seen();
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't buy the plan.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = _data['in'];
    final list = _data[_tab];
    final locked = _tab == 'in' && mine != null && !mine.logOn;
    final stats = _tab == 'in' ? mine?.stats : _data['out']?.stats;
    final coins = SessionScope.of(context).coins ?? 0;
    return SubPage(
      title: 'Visitors',
      child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: P.line)),
          child: Row(children: [
            for (final (n, label) in [(stats?.visitors, _tab == 'in' ? 'Visitors' : 'People'), (stats?.totalVisits, 'Total visits'), (stats?.today, 'Today')])
              Expanded(
                child: Column(children: [
                  Text(n == null ? '–' : '$n', style: display(22, weight: FontWeight.w800)),
                  Text(label, style: body(12, color: P.muted)),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          height: 52,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
          child: Row(children: [
            for (final (k, label) in [('in', 'Who visited me (${mine?.stats.visitors ?? 0})'), ('out', 'I visited (${_data['out']?.stats.visitors ?? 0})')])
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _tab = k),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _tab == k ? P.coral : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                    child: Text(label, style: body(14, weight: FontWeight.w700, color: _tab == k ? Colors.white : P.cream.withValues(alpha: .7))),
                  ),
                ),
              ),
          ]),
        ),
        if (_tab == 'in' && mine != null)
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: _showPlans || locked ? _plansCard(mine, coins) : _logOnBar(mine),
          ),
        const SizedBox(height: 12),
        if (list == null)
          const Padding(padding: EdgeInsets.all(40), child: Spinner())
        else if (list.people.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Column(children: [
              Icon(LucideIcons.footprints, size: 32, color: P.muted.withValues(alpha: .6)),
              const SizedBox(height: 8),
              Text(_tab == 'in' ? 'No visitors yet.' : "You haven't opened anyone's profile yet.", style: body(13, color: P.muted)),
            ]),
          )
        else
          for (final (i, p) in list.people.indexed) _row(p, i, _tab == 'in' && mine?.logOn != true),
      ]),
    );
  }

  Widget _logOnBar(_VisitList mine) => Container(
        key: const ValueKey('on'),
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: P.gold.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .3))),
        child: Row(children: [
          Icon(LucideIcons.eye, size: 16, color: P.gold),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: 'Visitor log on · ', style: body(13.5)),
              TextSpan(text: '${mine.logUntil != null ? _left(mine.logUntil!) : ''} left', style: body(13.5, weight: FontWeight.w700, color: P.gold)),
            ])),
          ),
          GestureDetector(
            onTap: () => setState(() => _showPlans = true),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
              child: Text('Extend', style: body(12.5, weight: FontWeight.w700, color: P.ink)),
            ),
          ),
        ]),
      );

  Widget _plansCard(_VisitList mine, int coins) {
    final c = _chosen;
    return Container(
      key: const ValueKey('plans'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A1F5C), P.surface2]),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: P.gold.withValues(alpha: .3)),
      ),
      child: Column(children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: P.fg(.1), borderRadius: BorderRadius.circular(16)),
            child: Icon(LucideIcons.eye, size: 20, color: P.gold),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(mine.logOn ? 'Extend your visitor log' : 'See who visited you', style: display(17, weight: FontWeight.w800)),
              Text(mine.logOn ? 'More days are added to the time you have left.' : '${mine.stats.visitors} people visited your profile. Unlock the log to see who.',
                  style: body(12, color: P.cream.withValues(alpha: .65))),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          for (final (i, p) in _plans.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _plan = p.id),
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
                    decoration: BoxDecoration(
                      color: _plan == p.id ? P.fg(.1) : Colors.black.withValues(alpha: .25),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _plan == p.id ? P.gold : P.fg(.1)),
                    ),
                    child: Column(children: [
                      FittedBox(fit: BoxFit.scaleDown, child: Text(p.label, style: display(16, weight: FontWeight.w800))),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const CoinIcon(size: 14),
                          const SizedBox(width: 4),
                          Text(inr(p.price), style: body(13, weight: FontWeight.w700, color: P.gold)),
                        ]),
                      ),
                    ]),
                  ),
                  if (p.badge != null)
                    Positioned(
                      top: -8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
                        child: Text(p.badge!, style: body(9.5, weight: FontWeight.w800, color: Colors.white)),
                      ),
                    ),
                ]),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: c == null || _busy ? null : _buy,
          child: Opacity(
            opacity: c == null || _busy ? .5 : 1,
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
              child: _busy
                  ? Text('Buying…', style: body(15, weight: FontWeight.w800, color: P.ink))
                  : c == null
                      ? Text('No plans yet', style: body(15, weight: FontWeight.w800, color: P.ink))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${mine.logOn ? 'Extend' : 'Unlock'} for ${c.label} · ', style: body(15, weight: FontWeight.w800, color: P.ink)),
                          const CoinIcon(size: 16),
                          const SizedBox(width: 4),
                          Text(inr(c.price), style: body(15, weight: FontWeight.w800, color: P.ink)),
                        ]),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Text('Balance ', style: body(11.5, color: P.cream.withValues(alpha: .55))),
          const CoinIcon(size: 12),
          const SizedBox(width: 3),
          Text(inr(coins), style: body(11.5, color: P.cream.withValues(alpha: .55))),
          const Spacer(),
          if (mine.logOn) GestureDetector(onTap: () => setState(() => _showPlans = false), child: Text('Not now', style: body(11.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .55)))),
        ]),
      ]),
    );
  }

  Widget _row(_Person p, int i, bool hidden) {
    final fresh = p.isNew && !hidden;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: GestureDetector(
        onTap: p.userId == null || hidden ? null : () => openUserProfile(context, p.userId!),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: fresh ? P.surface2 : P.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: fresh ? P.coral.withValues(alpha: .3) : P.line),
          ),
          child: Row(children: [
            hidden
                ? Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A3348), P.surface2]),
                      border: Border.all(color: P.fg(.1)),
                    ),
                    child: Icon(LucideIcons.lock, size: 18, color: P.cream.withValues(alpha: .5)),
                  )
                : p.avatarUrl != null
                    ? Avatar(url: p.avatarUrl, size: 48)
                    : Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7B5CFF), Color(0xFFFF7FA8)])),
                        child: Text(p.name.isEmpty ? '?' : p.name.substring(0, 1).toUpperCase(), style: display(18, weight: FontWeight.w800, color: Colors.white)),
                      ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                hidden
                    ? ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                        child: Text('Hidden visitor', style: body(15, weight: FontWeight.w700, color: P.cream.withValues(alpha: .6))),
                      )
                    : Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w700)),
                Text('${_tab == 'in' ? 'Visited your profile' : 'You visited'}${p.visits > 1 ? ' · ${p.visits} times' : ''}', style: body(12, color: P.muted)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (fresh)
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
                  child: Text('NEW', style: body(10, weight: FontWeight.w800, color: Colors.white)),
                ),
              Text(_ago(p.lastAt), style: body(11.5, color: P.muted)),
            ]),
          ]),
        ),
      ),
    );
  }
}
