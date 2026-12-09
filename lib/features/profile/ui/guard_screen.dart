/// The Guard page (components/profile/UserProfile.tsx GuardScreen, GuardRemoval.tsx, useServerGuard.ts,
/// lib/api/guard-removal.ts): total guard, daily protect, the guardians list, and removing the Guard between two
/// people (ask them for free, or remove it right away for coins). Asks that came to you wait at the top.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';

class Guardian {
  final String userId, name;
  final String? avatarUrl;
  final int giftCharm, ringCharm, protects, guard;
  const Guardian(this.userId, this.name, this.avatarUrl, this.giftCharm, this.ringCharm, this.protects, this.guard);
}

class GuardData {
  final int total, protectGuard;
  final bool protectedToday;
  final List<Guardian> guards;
  const GuardData(this.total, this.protectedToday, this.protectGuard, this.guards);

  static GuardData read(dynamic raw) {
    final d = obj(raw) ?? const {};
    int n(dynamic v) => numOf(v)?.toInt() ?? 0;
    return GuardData(n(d['total']), d['protectedToday'] == true, n(d['protectGuard']) == 0 ? 30 : n(d['protectGuard']), [
      for (final x in listOf(d['guards']))
        if (obj(x) case final g?) Guardian(str(g['userId']) ?? '', str(g['name']) ?? 'Someone', httpsUrl(g['avatarUrl']), n(g['giftCharm']), n(g['ringCharm']), n(g['protects']), n(g['guard'])),
    ]);
  }
}

class RemovalRow {
  final String id, userId, name, status; // PENDING | REFUSED
  final String? avatarUrl;
  const RemovalRow(this.id, this.userId, this.name, this.avatarUrl, this.status);
}

class RemovalState {
  final int forceCost;
  final List<RemovalRow> incoming, outgoing;
  const RemovalState(this.forceCost, this.incoming, this.outgoing);

  static RemovalState read(dynamic raw) {
    final o = obj(raw) ?? const {};
    List<RemovalRow> rows(dynamic v) => [
          for (final x in listOf(v))
            if (obj(x) case final r? when (str(r['id']) ?? '').isNotEmpty)
              RemovalRow(str(r['id'])!, str(r['userId']) ?? '', (str(r['name']) ?? '').isEmpty ? 'Someone' : str(r['name'])!, str(r['avatarUrl']), r['status'] == 'REFUSED' ? 'REFUSED' : 'PENDING'),
        ];
    return RemovalState(numOf(o['forceCost'])?.toInt() ?? 1000000, rows(o['incoming']), rows(o['outgoing']));
  }
}

const _rm = '/api/v1/guard-removal';
Future<RemovalState> _rmCall(String path, {String method = 'POST'}) async => RemovalState.read(await Api.instance.call(path, method: method, auth: true, forbiddenIsAccess: true));

const _rankTint = [Color(0xFFE7BC72), Color(0xFFC9CFDB), Color(0xFFD9946B)];
const _teal = Color(0xFF4FD1C5);

/// [userId] null = your own Guard.
Future<void> openGuard(BuildContext context, {String? userId, String? name, String? avatarUrl}) =>
    pushPage(context, GuardScreen(userId: userId, name: name, avatarUrl: avatarUrl));

class GuardScreen extends StatefulWidget {
  final String? userId, name, avatarUrl;
  const GuardScreen({super.key, this.userId, this.name, this.avatarUrl});

  @override
  State<GuardScreen> createState() => _GuardScreenState();
}

class _GuardScreenState extends State<GuardScreen> {
  GuardData? _data;
  RemovalState? _rmState;
  bool _busy = false, _rmBusy = false;
  String _error = '';

  bool get _mine => widget.userId == null || widget.userId == SessionScope.read(context).profile?.id;
  String get _who => widget.userId ?? 'me';

  @override
  void initState() {
    super.initState();
    _load();
    _loadRm();
  }

  Future<void> _load() async {
    try {
      final d = GuardData.read(await Api.instance.call('/api/v1/guard/${Uri.encodeComponent(_who)}', auth: true, forbiddenIsAccess: true));
      if (mounted) setState(() => _data = d);
    } catch (_) {
      if (mounted && _data == null) setState(() => _data = const GuardData(0, false, 30, []));
    }
  }

  Future<void> _loadRm() async {
    try {
      final s = await _rmCall(_rm, method: 'GET');
      if (mounted) setState(() => _rmState = s);
    } catch (_) {}
  }

  Future<void> _protect() async {
    if (_mine || _busy) return;
    setState(() => (_busy = true, _error = ''));
    try {
      final d = GuardData.read(await Api.instance.call('/api/v1/guard/${Uri.encodeComponent(_who)}/protect', method: 'POST', auth: true, forbiddenIsAccess: true));
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = errOr(e, "Couldn't protect."));
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Runs a removal call; true when it worked.
  Future<bool> _run(Future<RemovalState> Function() f, String done, bool changesGuard) async {
    if (_rmBusy) return false;
    setState(() => _rmBusy = true);
    try {
      final s = await f();
      if (!mounted) return true;
      setState(() => _rmState = s);
      showToast(context, done);
      if (changesGuard) {
        _load();
        SessionScope.read(context).refreshCoins();
      }
      return true;
    } catch (e) {
      if (mounted) showToast(context, errOr(e, "That didn't work. Try again."));
      _loadRm();
      return false;
    } finally {
      if (mounted) setState(() => _rmBusy = false);
    }
  }

  Future<bool> _accept(String id) => _run(() => _rmCall('$_rm/${Uri.encodeComponent(id)}/accept'), 'The Guard was removed', true);
  Future<bool> _refuse(String id) => _run(() => _rmCall('$_rm/${Uri.encodeComponent(id)}/refuse'), 'You refused. The Guard stays', false);
  Future<bool> _ask(String uid) => _run(() => _rmCall('$_rm/request/${Uri.encodeComponent(uid)}'), 'Request sent', false);
  Future<bool> _cancel(String id) => _run(() => _rmCall('$_rm/${Uri.encodeComponent(id)}', method: 'DELETE'), 'Request taken back', false);
  Future<bool> _force(String uid) => _run(() => _rmCall('$_rm/force/${Uri.encodeComponent(uid)}'), 'The Guard was removed', true);

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final me = SessionScope.of(context).profile;
    final myId = me?.id;
    final mine = _mine;
    final myGuard = d?.guards.where((g) => g.userId == myId).fold<int>(0, (a, g) => a + g.guard) ?? 0;
    return SubPage(
      title: 'Guard',
      child: d == null
          ? const Center(child: Spinner())
          : RefreshIndicator(
              onRefresh: () async {
                await Future.wait([_load(), _loadRm()]);
              },
              child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                if (mine)
                  for (final r in _rmState?.incoming ?? const <RemovalRow>[]) _incoming(r),
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: P.lineStrong)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Avatar(url: mine ? me?.avatarUrl : widget.avatarUrl, size: 56),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(mine ? 'Your guard' : (widget.name ?? 'Guard'), maxLines: 1, overflow: TextOverflow.ellipsis, style: display(17, color: P.cream)),
                          Row(children: [
                            const Icon(LucideIcons.shield, size: 16, color: _teal),
                            const SizedBox(width: 4),
                            Text('${inr(d.total)} total guard', style: body(13, weight: FontWeight.w700, color: _teal)),
                          ]),
                        ]),
                      ),
                    ]),
                    if (!mine) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16)),
                        child: Row(children: [
                          Expanded(
                            child: Text.rich(
                              TextSpan(children: [
                                const TextSpan(text: "You've given "),
                                TextSpan(text: inr(myGuard), style: body(12.5, weight: FontWeight.w800, color: P.cream)),
                              ]),
                              style: body(12.5, color: P.cream.withValues(alpha: .8)),
                            ),
                          ),
                          GestureDetector(
                            onTap: d.protectedToday || _busy ? null : _protect,
                            child: Container(
                              height: 36,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              decoration: BoxDecoration(color: d.protectedToday ? P.fg(.08) : P.cream, borderRadius: BorderRadius.circular(99)),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(d.protectedToday ? LucideIcons.shieldCheck : LucideIcons.shield, size: 16, color: d.protectedToday ? P.muted : P.ink),
                                const SizedBox(width: 6),
                                Text(d.protectedToday ? 'Protected today' : 'Protect +${d.protectGuard}', style: body(13, weight: FontWeight.w700, color: d.protectedToday ? P.muted : P.ink)),
                              ]),
                            ),
                          ),
                        ]),
                      ),
                    ],
                    if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: body(12, weight: FontWeight.w600, color: P.coral))),
                    const SizedBox(height: 10),
                    Text(
                      'Guard = the charm someone gave with gifts and rings, plus ${d.protectGuard} for each daily protect. Friends protect each other for free, once a day.',
                      style: body(11.5, color: P.cream.withValues(alpha: .6), height: 1.4),
                    ),
                  ]),
                ),
                Padding(padding: const EdgeInsets.fromLTRB(16, 24, 16, 8), child: Text('Guardians', style: display(17, color: P.cream))),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                  child: d.guards.isEmpty
                      ? Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text('No guardians yet.', textAlign: TextAlign.center, style: body(13, color: P.muted)))
                      : Column(children: [for (final (i, g) in d.guards.indexed) _row(i, g, mine, myId, d.guards.length)]),
                ),
              ]),
            ),
    );
  }

  Widget _row(int i, Guardian g, bool mine, String? myId, int count) {
    final isMe = g.userId == myId;
    // Your own page: remove the Guard of someone who guards you. Someone else's: remove your own Guard of them.
    final other = mine ? (isMe ? null : g.userId) : (isMe ? widget.userId : null);
    final otherName = mine ? g.name : (widget.name ?? 'them');
    final asked = other != null && (_rmState?.outgoing.any((o) => o.userId == other && o.status == 'PENDING') ?? false);
    final parts = [
      '💝 ${inr(g.giftCharm)} gifts',
      if (g.ringCharm > 0) '💍 ${inr(g.ringCharm)} rings',
      if (g.protects > 0) '🛡 ${g.protects}× protected',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(border: i < count - 1 ? Border(bottom: BorderSide(color: P.line)) : null),
      child: Row(children: [
        SizedBox(width: 24, child: Text('${i + 1}', textAlign: TextAlign.center, style: display(15, color: i < 3 ? _rankTint[i] : P.muted))),
        const SizedBox(width: 10),
        Avatar(url: g.avatarUrl, size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isMe ? 'You' : g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600, color: P.cream)),
            Text(parts.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, color: P.muted)),
          ]),
        ),
        const Icon(LucideIcons.shield, size: 14, color: _teal),
        const SizedBox(width: 4),
        Text(inr(g.guard), style: body(13, weight: FontWeight.w700, color: _teal)),
        if (other != null) ...[
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _removeSheet(other, otherName),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(shape: BoxShape.circle, color: asked ? P.fg(.15) : P.fg(.06)),
              child: Icon(LucideIcons.shieldOff, size: 16, color: asked ? P.cream : P.cream.withValues(alpha: .6)),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _incoming(RemovalRow r) => Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: P.coral.withValues(alpha: .06), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.coral.withValues(alpha: .35))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: Icon(LucideIcons.shieldOff, size: 16, color: P.coral)),
            const SizedBox(width: 8),
            Expanded(child: Text('${r.name} wants to remove the Guard between you two', style: body(13.5, weight: FontWeight.w700, color: P.cream))),
          ]),
          const SizedBox(height: 4),
          Text('If you accept, the Guard is deleted both ways for good. If you refuse, nothing changes.', style: body(12, color: P.cream.withValues(alpha: .65))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _btn('Refuse', onTap: _rmBusy ? null : () => _refuse(r.id))),
            const SizedBox(width: 8),
            Expanded(child: _btn('Accept', danger: true, onTap: _rmBusy ? null : () => _accept(r.id))),
          ]),
        ]),
      );

  Widget _btn(String label, {bool danger = false, bool filled = false, VoidCallback? onTap, Widget? lead}) => Opacity(
        opacity: onTap == null ? .5 : 1,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 40,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: danger ? P.coral : filled ? P.cream : P.fg(.08), borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ?lead,
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, weight: FontWeight.w800, color: danger ? Colors.white : filled ? P.ink : P.cream))),
            ]),
          ),
        ),
      );

  void _removeSheet(String uid, String name) {
    var sure = false;
    openSheet<void>(
      context,
      title: 'Remove Guard with $name',
      builder: (sheet) => StatefulBuilder(builder: (sheet, set) {
        final st = _rmState;
        final cost = st?.forceCost ?? 1000000;
        RemovalRow? mine, theirs;
        for (final o in st?.outgoing ?? const <RemovalRow>[]) {
          if (o.userId == uid) mine = o;
        }
        for (final o in st?.incoming ?? const <RemovalRow>[]) {
          if (o.userId == uid) theirs = o;
        }
        Future<void> done(Future<bool> Function() f) async {
          if (await f() && sheet.mounted) Navigator.pop(sheet);
          if (sheet.mounted) set(() {});
        }

        Widget box(List<Widget> c) => Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: c),
            );
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              "This removes the Guard between you two, both ways, for good: the daily protects, the ring charm and the gifts that counted for it. It can't be brought back.",
              style: body(13, color: P.cream.withValues(alpha: .75), height: 1.5),
            ),
            if (theirs != null)
              box([
                Text('$name already asked you to remove it.', style: body(13, weight: FontWeight.w600, color: P.cream)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _btn('Refuse', onTap: _rmBusy ? null : () => done(() => _refuse(theirs!.id)))),
                  const SizedBox(width: 8),
                  Expanded(child: _btn('Accept', danger: true, onTap: _rmBusy ? null : () => done(() => _accept(theirs!.id)))),
                ]),
              ])
            else ...[
              box([
                Text('Ask $name', style: body(13.5, weight: FontWeight.w700, color: P.cream)),
                const SizedBox(height: 2),
                Text('Free. If they accept, the Guard is removed. If they refuse, nothing changes.', style: body(12, color: P.cream.withValues(alpha: .6))),
                const SizedBox(height: 10),
                if (mine?.status == 'PENDING')
                  _btn('Request sent. Waiting for $name. Tap to take it back', onTap: _rmBusy ? null : () => done(() => _cancel(mine!.id)))
                else if (mine?.status == 'REFUSED')
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(color: P.fg(.08), borderRadius: BorderRadius.circular(99)),
                    child: Text('$name refused. You can ask again tomorrow.', textAlign: TextAlign.center, style: body(12.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
                  )
                else
                  _btn('Send request', filled: true, onTap: _rmBusy ? null : () => done(() => _ask(uid))),
              ]),
              box([
                Text('Remove right away', style: body(13.5, weight: FontWeight.w700, color: P.cream)),
                const SizedBox(height: 2),
                Text("$name doesn't have to agree. It costs coins and they get a message.", style: body(12, color: P.cream.withValues(alpha: .6))),
                const SizedBox(height: 10),
                if (sure)
                  Row(children: [
                    Expanded(child: _btn('Cancel', onTap: _rmBusy ? null : () => set(() => sure = false))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _btn('Pay ${inr(cost)}', danger: true, lead: const Padding(padding: EdgeInsets.only(right: 6), child: CoinIcon(size: 16)), onTap: _rmBusy ? null : () => done(() => _force(uid))),
                    ),
                  ])
                else
                  _btn('Remove for ${inr(cost)}', danger: true, lead: const Padding(padding: EdgeInsets.only(right: 6), child: Icon(LucideIcons.shield, size: 16, color: Colors.white)), onTap: _rmBusy ? null : () => set(() => sure = true)),
              ]),
            ],
            GestureDetector(
              onTap: () => Navigator.pop(sheet),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Close', textAlign: TextAlign.center, style: body(14, weight: FontWeight.w600, color: P.muted))),
            ),
          ]),
        );
      }),
    );
  }
}
