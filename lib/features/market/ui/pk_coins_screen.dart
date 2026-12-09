/// PK Coins (components/market/PkCoinsScreen.tsx): your balance, the PK ranking and your PK Coin history.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/shared/widgets/vip_name.dart';
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/person_sheet.dart';
import 'package:panchayat/features/market/ui/shop_screen.dart';
import 'package:panchayat/features/market/ui/wallet_sheet.dart';

const _periods = [('week', 'Weekly'), ('month', 'Monthly'), ('all', 'Overall')];
const _kind = {'EARN': 'PK gift', 'SPEND': 'PK Shop', 'GRANT': 'From Panchayat', 'DEDUCT': 'Taken back'};

class PkCoinsScreen extends StatefulWidget {
  const PkCoinsScreen({super.key});

  @override
  State<PkCoinsScreen> createState() => _PkCoinsScreenState();
}

class _PkCoinsScreenState extends State<PkCoinsScreen> {
  String _view = 'ranking';
  String _period = 'week';
  PkMe? _me;
  (List<RankRow>, ({int score, int? rank}))? _board;
  String? _error;
  List<PkTx>? _history;

  @override
  void initState() {
    super.initState();
    getPkMe().then((m) => mounted ? setState(() => _me = m) : null, onError: (_) {});
    _load();
  }

  Future<void> _load() async {
    setState(() => (_board = null, _error = null));
    final p = _period;
    try {
      final b = await getPkRanking(p);
      if (mounted && p == _period) setState(() => _board = b);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  ({int score, int? rank})? _standing(String p) => switch (p) { 'week' => _me?.week, 'month' => _me?.month, _ => _me?.all };

  @override
  Widget build(BuildContext context) {
    final me = _me;
    final myId = SessionScope.of(context).profile?.id;
    return SubPage(
      title: 'PK Coins',
      right: GestureDetector(
        onTap: () => pushPage(context, const ShopScreen()),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(LucideIcons.shoppingBag, size: 15), const SizedBox(width: 4), Text('PK Shop', style: body(12, weight: FontWeight.w700))]),
        ),
      ),
      child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.surface2, P.surface2, P.surface2]),
            border: Border.all(color: P.fg(.1)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const PkCoinIcon(size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Your PK Coins', style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
                  Text(inr(me?.balance ?? 0), style: display(28, weight: FontWeight.w700)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('Earned in total', style: body(11, color: P.cream.withValues(alpha: .6))),
                Text(inr(me?.earned ?? 0), style: display(16, weight: FontWeight.w700, color: P.gold)),
              ]),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              for (final (i, (id, label)) in _periods.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(16)),
                    child: Column(children: [
                      Text(label.toUpperCase(), style: body(10, weight: FontWeight.w600, color: P.cream.withValues(alpha: .55), letterSpacing: 1)),
                      Text(_standing(id)?.rank != null ? '#${_standing(id)!.rank}' : '–', style: display(15, weight: FontWeight.w700)),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const PkCoinIcon(size: 11),
                        const SizedBox(width: 3),
                        Text(inr(_standing(id)?.score ?? 0), style: body(11, color: P.cream.withValues(alpha: .7))),
                      ]),
                    ]),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: EdgeInsets.only(top: 2), child: Icon(LucideIcons.swords, size: 14, color: P.gold)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  me != null && !me.enabled
                      ? 'PK Coins are paused right now.'
                      : "Send gifts while a PK is live to earn PK Coins (${me?.percent ?? 10} for every 100 coins of gifts${(me?.officialBonus ?? 0) > 0 ? ', +${me!.officialBonus}% in Official PK rooms' : ''}). Spend them in the Shop's PK section; PK items last ${me?.itemDays ?? 7} days unless the item says otherwise.",
                  style: body(11.5, color: P.cream.withValues(alpha: .7), height: 1.35),
                ),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        PillTabs(tabs: const [('ranking', 'PK Ranking'), ('history', 'My history')], value: _view, onPick: (v) {
          setState(() => _view = v);
          if (v == 'history' && _history == null) getPkHistory(100).then((h) => mounted ? setState(() => _history = h) : null, onError: (_) => mounted ? setState(() => _history = []) : null);
        }),
        if (_view == 'ranking') ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(children: [
              for (final (i, (id, label)) in _periods.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      _period = id;
                      _load();
                    },
                    child: Container(
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _period == id ? P.gold : P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: _period == id ? P.gold : P.line)),
                      child: Text(label, style: body(12.5, weight: FontWeight.w700, color: _period == id ? P.ink : P.cream.withValues(alpha: .7))),
                    ),
                  ),
                ),
              ],
            ]),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: body(13, color: P.muted)))
          else if (_board == null)
            Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Column(children: List.generate(5, (_) => const Padding(padding: EdgeInsets.only(bottom: 8), child: Skeleton(height: 56)))))
          else if (_board!.$1.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
              child: Text('No one has earned PK Coins ${_period == 'week' ? 'this week' : _period == 'month' ? 'this month' : ''} yet. Send a gift in a live PK to be first.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(children: [
                for (final r in _board!.$1)
                  GestureDetector(
                    onTap: r.userId == null || r.userId == myId ? null : () => showPersonSheet(context, userId: r.userId, name: r.name, avatarUrl: r.avatarUrl),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: r.userId == myId ? P.gold.withValues(alpha: .1) : P.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: r.rank <= 3 ? const [Color(0xFFFFD36E), Color(0xFFC9D6FF), Color(0xFFFFB59A)][r.rank - 1].withValues(alpha: .5) : P.line),
                      ),
                      child: Row(children: [
                        SizedBox(width: 28, child: Text('${r.rank}', textAlign: TextAlign.center, style: display(15, color: r.rank <= 3 ? const [Color(0xFFFFD36E), Color(0xFFC9D6FF), Color(0xFFFFB59A)][r.rank - 1] : P.cream.withValues(alpha: .7)))),
                        const SizedBox(width: 8),
                        Avatar(url: r.avatarUrl, size: 40),
                        const SizedBox(width: 10),
                        Expanded(child: VipName(vip: r.vipLevel, child: Text(r.userId == myId ? '${r.name} (you)' : r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700, color: vipNameColor(r.vipLevel))))),
                        const PkCoinIcon(size: 14),
                        const SizedBox(width: 4),
                        Text(inr(r.value), style: body(14, weight: FontWeight.w800, color: P.gold)),
                      ]),
                    ),
                  ),
                if (_board!.$2.rank == null || _board!.$2.rank! > _board!.$1.length)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text('You: ${_board!.$2.rank != null ? '#${_board!.$2.rank}' : 'not ranked yet'} · ${inr(_board!.$2.score)} PK Coins', style: body(12, color: P.muted))),
              ]),
            ),
        ] else if (_history == null)
          const Spinner()
        else if (_history!.isEmpty)
          Padding(padding: const EdgeInsets.all(32), child: Text('No PK Coins yet. Send a gift in a live PK to earn some.', textAlign: TextAlign.center, style: body(13, color: P.muted)))
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(children: [
              for (final t in _history!)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t.reason ?? _kind[t.kind] ?? t.kind, style: body(13, weight: FontWeight.w700)),
                        if (t.at != null) Text(_when(t.at!), style: body(11, color: P.muted)),
                      ]),
                    ),
                    Text('${t.amount >= 0 && (t.kind == 'EARN' || t.kind == 'GRANT') ? '+' : '-'}${inr(t.amount.abs())}', style: body(14, weight: FontWeight.w800, color: t.kind == 'EARN' || t.kind == 'GRANT' ? P.live : P.coral)),
                  ]),
                ),
            ]),
          ),
      ]),
    );
  }
}

String _when(DateTime t) {
  final l = t.toLocal();
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${l.day} ${m[l.month - 1]}, ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}
