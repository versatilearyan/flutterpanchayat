/// Daily tasks (components/sheets/ServerTasks.tsx): set in the admin panel, counted by the server, claiming adds
/// real coins (POST /api/v1/tasks/daily/{id}/claim).
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/features/social/data/social_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';

Future<void> openTasks(BuildContext context) => openSheet<void>(
      context,
      title: 'Daily tasks',
      gradient: RadialGradient(center: Alignment(0, -1.1), radius: 1.1, colors: [Color(0x293DDC97), P.surface2, P.surface], stops: [0, .45, 1]),
      builder: (_) => const _Tasks(),
    );

const _icons = {
  'CHECK_IN': LucideIcons.calendarCheck,
  'VOICE_MINUTES': LucideIcons.mic,
  'SEND_GIFT': LucideIcons.gift,
  'PLAY_GAME': LucideIcons.gamepad2,
  'INVITE_FRIEND': LucideIcons.userPlus,
  'SEND_MESSAGE': LucideIcons.messageCircle,
  'POST_MOMENT': LucideIcons.camera,
};

class _Tasks extends StatefulWidget {
  const _Tasks();

  @override
  State<_Tasks> createState() => _TasksState();
}

class _TasksState extends State<_Tasks> {
  List<DailyTask>? _tasks;
  String? _error;
  String? _busy;
  ({int coins, int exp})? _won;
  final _striking = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final t = await getDailyTasks();
      if (mounted) setState(() => _tasks = t);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  Future<void> _claim(DailyTask t) async {
    setState(() => (_busy = t.id, _error = null));
    try {
      final r = await claimDailyTask(t.id);
      if (!mounted) return;
      setState(() {
        _striking.add(t.id);
        _tasks = [for (final x in _tasks ?? const <DailyTask>[]) x.id == t.id ? x.asClaimed() : x];
        _won = r;
      });
      SessionScope.read(context).refreshCoins();
      Future.delayed(const Duration(milliseconds: 1300), () => mounted ? setState(() => _striking.remove(t.id)) : null);
      Future.delayed(const Duration(milliseconds: 1800), () => mounted ? setState(() => _won = null) : null);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
      _load();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _tasks;
    final shown = (tasks ?? const <DailyTask>[]).where((t) => !t.claimed || _striking.contains(t.id)).toList();
    return Stack(children: [
      ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
        if (tasks != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [P.coral.withValues(alpha: .2), P.gold.withValues(alpha: .2)]),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: P.gold.withValues(alpha: .2)),
            ),
            child: Row(children: [
              Expanded(child: Text('${tasks.where((t) => t.claimed).length}/${tasks.length} claimed today', style: body(12.5, weight: FontWeight.w600))),
              const CoinIcon(size: 14),
              const SizedBox(width: 4),
              Text('${inr(tasks.fold<int>(0, (a, t) => a + t.rewardCoins))} total', style: body(12.5, weight: FontWeight.w700, color: P.gold)),
            ]),
          ),
        if (tasks == null && _error == null) const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Spinner()),
        if (_error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
            child: Text(_error!, style: body(12, weight: FontWeight.w600, color: P.coral)),
          ),
        if (tasks != null && tasks.isNotEmpty && shown.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            decoration: BoxDecoration(color: P.speak.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.speak.withValues(alpha: .25))),
            child: Column(children: [
              const Text('🎉', style: TextStyle(fontSize: 28)),
              const SizedBox(height: 4),
              Text('Aaj ke saare tasks ho gaye!', style: display(16, weight: FontWeight.w700)),
              Text('Kal naye tasks milenge.', style: body(12, color: P.muted)),
            ]),
          ),
        for (final t in shown) _row(t),
        const SizedBox(height: 4),
        Text('Tasks reset every day at midnight. Coins go straight to your balance.', textAlign: TextAlign.center, style: body(11, color: P.muted)),
      ]),
      if (_won != null)
        Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
                decoration: BoxDecoration(color: P.ink.withValues(alpha: .95), borderRadius: BorderRadius.circular(24), border: Border.all(color: P.gold.withValues(alpha: .4))),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CoinIcon(size: 40),
                  const SizedBox(height: 4),
                  Text('+${inr(_won!.coins)}', style: display(22, weight: FontWeight.w700, color: P.gold)),
                  if (_won!.exp > 0) Text('+${_won!.exp} EXP', style: body(12, color: P.cream.withValues(alpha: .8))),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }

  Widget _row(DailyTask t) {
    final struck = t.claimed && _striking.contains(t.id);
    final ready = t.done && !t.claimed;
    final pct = (t.progress.clamp(0, t.goal)) / t.goal;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ready ? P.gold.withValues(alpha: .07) : P.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ready ? P.gold.withValues(alpha: .3) : P.line),
      ),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: t.claimed ? P.speak.withValues(alpha: .15) : P.cream.withValues(alpha: .06), borderRadius: BorderRadius.circular(12)),
          child: Icon(t.claimed ? LucideIcons.check : _icons[t.kind] ?? LucideIcons.gift, size: 20, color: t.claimed ? P.speak : P.gold),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(alignment: Alignment.centerLeft, children: [
              Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600, color: struck ? P.cream.withValues(alpha: .5) : P.cream)),
              if (struck)
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 450),
                    builder: (_, v, _) => Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: v,
                        child: Container(height: 2.5, decoration: BoxDecoration(color: const Color(0xFFFF4D5E), borderRadius: BorderRadius.circular(2), boxShadow: const [BoxShadow(color: Color(0xB3FF4D5E), blurRadius: 6)])),
                      ),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    height: 6,
                    color: P.cream.withValues(alpha: .1),
                    alignment: Alignment.centerLeft,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: pct),
                      duration: const Duration(milliseconds: 500),
                      builder: (_, v, _) => FractionallySizedBox(widthFactor: v, child: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: [P.coral, P.gold])))),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('${t.progress.clamp(0, t.goal)}/${t.goal}', style: body(11, color: P.muted)),
            ]),
            if (t.rewardExp > 0) Padding(padding: const EdgeInsets.only(top: 2), child: Text('+${t.rewardExp} EXP', style: body(10.5, color: P.muted))),
          ]),
        ),
        const SizedBox(width: 12),
        GestureDetector(
          onTap: !t.done || t.claimed || _busy != null ? null : () => _claim(t),
          child: Container(
            height: 36,
            constraints: const BoxConstraints(minWidth: 80),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.claimed ? P.cream.withValues(alpha: .1) : ready ? P.gold : P.cream.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(99),
              boxShadow: ready ? [BoxShadow(color: const Color(0x1F000000), blurRadius: 14)] : null,
            ),
            child: _busy == t.id
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: P.ink))
                : t.claimed
                    ? Text('Claimed', style: body(12, weight: FontWeight.w700, color: P.muted))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        const CoinIcon(size: 14),
                        const SizedBox(width: 4),
                        Text('+${inr(t.rewardCoins)}', style: body(12, weight: FontWeight.w700, color: ready ? P.ink : P.cream.withValues(alpha: .6))),
                      ]),
          ),
        ),
      ]),
    );
  }
}
