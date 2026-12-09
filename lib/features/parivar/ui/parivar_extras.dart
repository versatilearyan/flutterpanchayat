/// Parivar tabs (ParivarExtras.tsx TasksTab / NewsTab), the Mukhiya's name, title and logo editor and the Create
/// Parivar screen (ParivarServer.tsx). The feature sheets live in parivar_sheets.dart.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/features/parivar/data/parivar_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/kit.dart' hide errText;
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast, confirmDialog;
import 'package:panchayat/features/discover/ui/discover_screen.dart' show ParivarListPage;
import 'package:panchayat/features/parivar/ui/parivar_home_screen.dart' show errText, openParivar;
import 'package:panchayat/features/parivar/ui/parivar_ui.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

export 'package:panchayat/features/parivar/ui/parivar_sheets.dart' show openFeatureTiles, openParivarFeature, openParivarGift;

String _countdown(String iso) {
  final until = DateTime.tryParse(iso)?.toLocal();
  if (until == null) return '';
  final s = until.difference(DateTime.now()).inSeconds.clamp(0, 1 << 31);
  final h = s ~/ 3600, m = (s % 3600) ~/ 60;
  return h > 0 ? '${h}h ${m}m' : '${m}m ${s % 60}s';
}

Widget _spin() => Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: P.gold, strokeWidth: 2)));

/// A round reward icon: EXP, Parivar funds, coins or Charm.
class RewardIcon extends StatelessWidget {
  final String kind;
  final double size;
  const RewardIcon(this.kind, {super.key, this.size = 26});

  static final _m = {
    'EXP': (Icons.star_rounded, Color(0xFFFFB347), Color(0xFFFF7A2F)),
    'FUNDS': (LucideIcons.landmark, P.goldLight, P.goldDeep),
    'COINS': (LucideIcons.coins, Color(0xFFFFE27A), Color(0xFFE0A31C)),
    'CHARM': (Icons.favorite_rounded, Color(0xFFFF9DB8), Color(0xFFE5456F)),
  };

  @override
  Widget build(BuildContext context) {
    final m = _m[kind] ?? _m['EXP']!;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [m.$2, m.$3]), border: Border.all(color: Colors.white24)),
      child: Icon(m.$1, size: size * .55, color: Colors.white),
    );
  }
}

const _taskNote = {
  'CHECKINS': 'Check in once a day.',
  'GIFT_EXP': 'Send gifts to people in your Parivar.',
  'CHEERS': 'Cheer for your Parivar.',
  'DONATED_COINS': 'Donate coins to the Parivar fund.',
  'ACTIVITY_EXP': 'Earn activity for your Parivar.',
};

class TasksTab extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  final void Function(String metric)? onGo;
  const TasksTab({super.key, required this.p, required this.onChanged, this.onGo});

  @override
  State<TasksTab> createState() => _TasksTabState();
}

class _TasksTabState extends State<TasksTab> {
  PvTasks? _t;
  String _err = '';
  String? _busy;
  Timer? _poll, _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _load());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final t = await parivarTasks(widget.p.id);
      if (mounted) setState(() { _t = t; _err = ''; });
    } catch (e) {
      if (mounted) setState(() => _err = errText(e, "Couldn't load."));
    }
  }

  Future<void> _act(String key, Future<void> Function() f, String ok) async {
    setState(() => _busy = key);
    try {
      await f();
      if (!mounted) return;
      showToast(context, ok);
      SessionScope.read(context).refreshCoins();
      await _load();
      widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    if (t == null) {
      return _err.isEmpty ? _spin() : GestureDetector(onTap: _load, child: Padding(padding: const EdgeInsets.all(24), child: Text('$_err Tap to retry.', textAlign: TextAlign.center, style: body(13, color: P.coral))));
    }
    Widget pill(String label, VoidCallback? onTap, {bool gold = true, bool done = false}) => Opacity(
          opacity: onTap == null && !done ? .5 : 1,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: gold && !done ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]) : null,
                color: done || !gold ? P.fg(.1) : null,
                border: !gold && !done ? Border.all(color: P.gold.withValues(alpha: .4)) : null,
              ),
              child: Text(label, style: body(13, weight: FontWeight.w800, color: done ? P.cream.withValues(alpha: .5) : gold ? P.onGold : P.gold)),
            ),
          ),
        );
    Widget stat(String kind, String label, String v) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
            child: Row(children: [
              RewardIcon(kind),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: body(12.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8)))),
              Text(v, style: display(15)),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [stat('FUNDS', 'Parivar Fund', pvN(widget.p.funds)), const SizedBox(width: 8), stat('EXP', 'This week', pvN(t.weekExp))]),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white10)),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text.rich(TextSpan(style: display(18), children: [const TextSpan(text: 'Activity Today: '), TextSpan(text: pvN(t.todayExp), style: display(18, color: P.gold))]))),
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('Refreshes in ${_countdown(t.dayResetsAt)}', style: body(11, color: P.cream.withValues(alpha: .5)))),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .3))), alignment: Alignment.center, child: const Text('📅', style: TextStyle(fontSize: 20))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Daily check-in', style: body(13.5, weight: FontWeight.w800)),
                Text('+${pvN(t.checkinExp)} activity for your Parivar', style: body(11.5, color: P.cream.withValues(alpha: .55))),
              ]),
            ),
            pill(t.checkedIn ? 'Done' : 'Check in', t.checkedIn || _busy != null ? null : () => _act('ci', () => parivarCheckin(widget.p.id), 'Checked in ✅'), done: t.checkedIn),
          ]),
        ]),
      ),
      for (final per in const ['DAILY', 'WEEKLY'])
        if (t.tasks.any((x) => x.period == per)) ...[
          Padding(padding: const EdgeInsets.only(top: 16, bottom: 4), child: Text(per == 'DAILY' ? 'DAILY TASKS' : 'WEEKLY TASKS', style: body(11, weight: FontWeight.w800, color: P.cream.withValues(alpha: .45)))),
          for (final x in t.tasks.where((x) => x.period == per))
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: P.fg(.07)))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text.rich(TextSpan(style: body(14.5, weight: FontWeight.w800), children: [
                      TextSpan(text: x.title),
                      if (x.target > 1) TextSpan(text: ' (${pvN(x.progress.clamp(0, x.target))}/${pvN(x.target)})', style: body(14.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .5))),
                    ])),
                    if (_taskNote[x.metric] != null) Text(_taskNote[x.metric]!, style: body(12, color: P.cream.withValues(alpha: .5))),
                    const SizedBox(height: 6),
                    Row(children: [
                      RewardIcon(x.rewardKind),
                      const SizedBox(width: 6),
                      Text('×${pvN(x.rewardAmount)}', style: body(12, weight: FontWeight.w800, color: P.cream.withValues(alpha: .85))),
                      const SizedBox(width: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          width: 64,
                          height: 6,
                          color: Colors.white10,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(widthFactor: (x.progress / (x.target < 1 ? 1 : x.target)).clamp(0, 1).toDouble(), child: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: [P.coral, P.gold])))),
                        ),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(width: 8),
                x.claimed
                    ? pill('Done', null, done: true)
                    : x.claimable
                        ? pill('Claim', _busy != null ? null : () => _act(x.id, () => parivarClaimTask(widget.p.id, x.id), 'Reward claimed 🎉'))
                        : pill('Go', () => widget.onGo?.call(x.metric), gold: false),
              ]),
            ),
        ],
    ]);
  }
}

/* ------------------------------ News tab ------------------------------ */

class NewsTab extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  const NewsTab({super.key, required this.p, required this.onChanged});

  @override
  State<NewsTab> createState() => _NewsTabState();
}

class _NewsTabState extends State<NewsTab> {
  String _view = 'world';

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final (k, label) in const [('world', 'World news'), ('family', 'Family notices'), ('activity', 'Family activity')])
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: k == 'activity' ? 0 : 8),
              child: GestureDetector(
                onTap: () => setState(() => _view = k),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: _view == k ? P.gold.withValues(alpha: .15) : null, border: Border.all(color: _view == k ? P.gold.withValues(alpha: .5) : P.line)),
                  child: Text(label, maxLines: 1, style: body(12.5, weight: FontWeight.w800, color: _view == k ? P.gold : P.cream.withValues(alpha: .7))),
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 12),
      switch (_view) {
        'world' => const _WorldNews(),
        'family' => _FamilyNotices(p: widget.p, onChanged: widget.onChanged),
        _ => _FamilyActivity(p: widget.p),
      },
    ]);
  }
}

const _worldIcon = {'LEVEL_UP': '🎉', 'CHEST': '🎁', 'ATTACK': '🥷'};

class _WorldNews extends StatefulWidget {
  const _WorldNews();

  @override
  State<_WorldNews> createState() => _WorldNewsState();
}

class _WorldNewsState extends State<_WorldNews> {
  List<PvWorldNews>? _w;
  String _err = '';
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final w = await parivarWorldNews();
      if (mounted) setState(() => _w = w);
    } catch (e) {
      if (mounted) setState(() => _err = errText(e, "Couldn't load."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _w;
    if (w == null) return _err.isNotEmpty ? Padding(padding: const EdgeInsets.all(32), child: Text(_err, textAlign: TextAlign.center, style: body(13, color: P.muted))) : _spin();
    if (w.isEmpty) return Padding(padding: const EdgeInsets.all(32), child: Text('Nothing yet. Level ups, chests and attacks will show up here.', textAlign: TextAlign.center, style: body(13, color: P.muted)));
    return Column(children: [
      for (final x in w)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface2),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: x.logoUrl != null ? netImage(cacheWidth: 360, x.logoUrl!, fit: BoxFit.cover, width: 40, height: 40, errorBuilder: (_, _, _) => Text(_worldIcon[x.kind] ?? '📌')) : Text(_worldIcon[x.kind] ?? '📌', style: const TextStyle(fontSize: 20)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.text, style: body(13, height: 1.35, color: P.cream.withValues(alpha: .9))),
                const SizedBox(height: 2),
                Text(pvAgo(x.at), style: body(11, color: P.cream.withValues(alpha: .45))),
              ]),
            ),
          ]),
        ),
    ]);
  }
}

const _activityIcon = {
  'CREATED': '🏰', 'JOINED': '👋', 'REMOVED': '🚪', 'ROLE': '🎖️', 'EDIT': '✏️', 'DONATION': '💰', 'LEVEL': '🆙', 'RANKPRIZE': '🏆', //
  'KAVACH': '🛡️', 'STEAL': '🕵️', 'GACHA': '🎰', 'GACHA_WIN': '🎰', 'CHEST_WIN': '🗝️',
};

class _FamilyActivity extends StatefulWidget {
  final ParivarProfile p;
  const _FamilyActivity({required this.p});

  @override
  State<_FamilyActivity> createState() => _FamilyActivityState();
}

class _FamilyActivityState extends State<_FamilyActivity> {
  List<PvFeed>? _d;
  String _err = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await parivarActivity(widget.p.id);
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted) setState(() => _err = errText(e, "Couldn't load."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) return _err.isNotEmpty ? GestureDetector(onTap: _load, child: Padding(padding: const EdgeInsets.all(24), child: Text('$_err Tap to retry.', textAlign: TextAlign.center, style: body(13, color: P.coral)))) : _spin();
    if (d.isEmpty) return Padding(padding: const EdgeInsets.all(32), child: Text('Nothing yet. Joins, donations, Gacha and chest wins show up here.', textAlign: TextAlign.center, style: body(12.5, color: P.muted)));
    return Column(children: [
      for (final x in d)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: pnCard(radius: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black26),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: x.whoAvatar != null ? netImage(cacheWidth: 360, x.whoAvatar!, fit: BoxFit.cover, width: 36, height: 36, errorBuilder: (_, _, _) => Text(_activityIcon[x.kind] ?? '📌')) : Text(_activityIcon[x.kind] ?? '📌', style: const TextStyle(fontSize: 17)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(style: body(13, height: 1.35, color: P.cream.withValues(alpha: .9)), children: [
                  TextSpan(text: x.who ?? 'Someone', style: body(13, weight: FontWeight.w800)),
                  TextSpan(text: ' ${x.text}'),
                  if (x.other != null) TextSpan(text: ' · ${x.other}', style: body(13, weight: FontWeight.w700)),
                ])),
                const SizedBox(height: 2),
                Row(children: [
                  Text(pvAgo(x.at), style: body(11, color: P.cream.withValues(alpha: .45))),
                  if (x.exp > 0) Text('   +${pvN(x.exp)} activity', style: body(11, weight: FontWeight.w700, color: P.gold)),
                  if (x.coins > 0) ...[const SizedBox(width: 8), const RewardArt('COINS', size: 12), Text(' ${pvN(x.coins)}', style: body(11, weight: FontWeight.w700, color: P.gold))],
                ]),
              ]),
            ),
          ]),
        ),
    ]);
  }
}

const _newsIcon = {'NOTICE': '📢', 'RULE': '📜', 'EVENT': '🎉'};
const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

class _FamilyNotices extends StatefulWidget {
  final ParivarProfile p;
  final VoidCallback onChanged;
  const _FamilyNotices({required this.p, required this.onChanged});

  @override
  State<_FamilyNotices> createState() => _FamilyNoticesState();
}

class _FamilyNoticesState extends State<_FamilyNotices> {
  List<PvNews>? _d;
  String _err = '';
  bool _form = false, _pin = false, _busy = false;
  String _kind = 'NOTICE';
  final _title = TextEditingController(), _body = TextEditingController();

  bool get _canPost => widget.p.can('EDIT_ANNOUNCEMENT');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await parivarNews(widget.p.id);
      if (!mounted) return;
      setState(() => _d = d);
      // Reading the news marks it as read
      if (d.any((x) => x.unread)) parivarMarkRead(widget.p.id).then((_) => widget.onChanged()).catchError((_) {});
    } catch (e) {
      if (mounted) setState(() => _err = errText(e, "Couldn't load."));
    }
  }

  Future<void> _run(Future<void> Function() f, [String? ok]) async {
    setState(() => _busy = true);
    try {
      await f();
      if (mounted && ok != null) showToast(context, ok);
      await _load();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: body(14, color: P.cream.withValues(alpha: .35)),
        filled: true,
        fillColor: P.ink,
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.gold.withValues(alpha: .5))),
      );

  @override
  Widget build(BuildContext context) {
    final d = _d;
    Widget btn(String label, VoidCallback? onTap, {bool soft = false}) => Opacity(
          opacity: onTap == null ? .45 : 1,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: soft ? null : LinearGradient(colors: [P.goldLight, P.gold, P.goldDeep]), color: soft ? P.cream.withValues(alpha: .1) : null),
              child: Text(label, style: body(13, weight: FontWeight.w800, color: soft ? P.cream : P.onGold)),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if ((widget.p.announcement ?? '').isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: pnCard(radius: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ANNOUNCEMENT', style: body(11, weight: FontWeight.w800, color: P.muted)),
            const SizedBox(height: 4),
            Text(widget.p.announcement!, style: body(13, color: P.cream.withValues(alpha: .9))),
          ]),
        ),
      if (_canPost)
        _form
            ? Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: pnCard(radius: 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    for (final k in const ['NOTICE', 'RULE', 'EVENT'])
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: k == 'EVENT' ? 0 : 6),
                          child: GestureDetector(
                            onTap: () => setState(() => _kind = k),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: _kind == k ? P.gold.withValues(alpha: .2) : null, border: Border.all(color: _kind == k ? P.gold.withValues(alpha: .5) : P.line)),
                              child: Text('${_newsIcon[k]} ${k[0]}${k.substring(1).toLowerCase()}', style: body(12, weight: FontWeight.w800, color: _kind == k ? P.gold : P.cream.withValues(alpha: .7))),
                            ),
                          ),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  TextField(controller: _title, maxLength: 80, style: body(14), onChanged: (_) => setState(() {}), decoration: _dec('Title')),
                  const SizedBox(height: 8),
                  TextField(controller: _body, maxLength: 1000, maxLines: 4, minLines: 4, style: body(14), onChanged: (_) => setState(() {}), decoration: _dec('Write it for the whole Parivar')),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () => setState(() => _pin = !_pin),
                    child: Row(children: [
                      Icon(_pin ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: _pin ? P.gold : P.cream.withValues(alpha: .6)),
                      const SizedBox(width: 6),
                      Text('Pin to the top', style: body(12.5, color: P.cream.withValues(alpha: .8))),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: btn('Cancel', () => setState(() => _form = false), soft: true)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: btn(
                        'Publish',
                        _busy || _title.text.trim().length < 2 || _body.text.trim().isEmpty
                            ? null
                            : () => _run(() async {
                                  await parivarPostNews(widget.p.id, {'kind': _kind, 'title': _title.text.trim(), 'body': _body.text.trim(), 'pinned': _pin});
                                  _title.clear();
                                  _body.clear();
                                  if (mounted) setState(() { _pin = false; _form = false; });
                                }, 'Published'),
                      ),
                    ),
                  ]),
                ]),
              )
            : Padding(padding: const EdgeInsets.only(bottom: 12), child: btn('Write a post', () => setState(() => _form = true))),
      if (d == null)
        (_err.isNotEmpty ? GestureDetector(onTap: _load, child: Padding(padding: const EdgeInsets.all(24), child: Text('$_err Tap to retry.', textAlign: TextAlign.center, style: body(13, color: P.coral)))) : _spin())
      else if (d.isEmpty)
        Padding(padding: const EdgeInsets.all(32), child: Text('No posts yet.', textAlign: TextAlign.center, style: body(12.5, color: P.muted)))
      else
        for (final x in d)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: pnCard(radius: 16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_newsIcon[x.kind] ?? '📢', style: const TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(x.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, weight: FontWeight.w800))),
                    if (x.pinned) Padding(padding: EdgeInsets.only(left: 6), child: Icon(LucideIcons.pin, size: 14, color: P.gold)),
                    if (x.unread) Container(margin: const EdgeInsets.only(left: 6), width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: P.coral)),
                  ]),
                  const SizedBox(height: 2),
                  Text(x.body, style: body(12.5, color: P.cream.withValues(alpha: .85))),
                  const SizedBox(height: 4),
                  Text('${x.author ?? 'Someone'} · ${() {
                    final t = DateTime.tryParse(x.at)?.toLocal();
                    return t == null ? '' : '${t.day} ${_mon[t.month - 1]}';
                  }()}', style: body(10.5, color: P.muted)),
                ]),
              ),
              if (_canPost) ...[
                const SizedBox(width: 6),
                _iconBtn(LucideIcons.pin, P.cream.withValues(alpha: .1), P.cream, _busy ? null : () => _run(() => parivarPinNews(widget.p.id, x.id, !x.pinned))),
                const SizedBox(width: 4),
                _iconBtn(LucideIcons.trash2, P.coral.withValues(alpha: .15), P.coral, _busy
                    ? null
                    : () async {
                        if (await confirmDialog(context, 'Delete', 'Delete this post?', 'Delete')) _run(() => parivarDeleteNews(widget.p.id, x.id));
                      }),
              ],
            ]),
          ),
    ]);
  }

  Widget _iconBtn(IconData i, Color bg, Color fg, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(width: 32, height: 32, decoration: BoxDecoration(shape: BoxShape.circle, color: bg), child: Icon(i, size: 14, color: fg)),
      );
}

/* ------------------------------ identity editor (Mukhiya) ------------------------------ */

Future<(String, Uint8List)?> _pickLogo(BuildContext context) async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 88);
  if (x == null) return null;
  final name = x.name.toLowerCase();
  if (!(name.endsWith('.png') || name.endsWith('.jpg') || name.endsWith('.jpeg') || name.endsWith('.heic'))) {
    if (context.mounted) showToast(context, 'Use a PNG or JPG picture.');
    return null;
  }
  final bytes = await x.readAsBytes();
  final path = await parivarUploadLogo(bytes);
  return (path, bytes);
}

InputDecoration _field({String? hint}) => InputDecoration(
      hintText: hint,
      hintStyle: body(15, color: P.cream.withValues(alpha: .3)),
      filled: true,
      fillColor: P.ink,
      counterText: '',
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: P.gold.withValues(alpha: .5))),
    );

class IdentityEditor extends StatefulWidget {
  final ParivarProfile p;
  final Future<void> Function(Future<void> Function(), [String?]) run;
  final bool busy;
  const IdentityEditor({super.key, required this.p, required this.run, required this.busy});

  @override
  State<IdentityEditor> createState() => _IdentityEditorState();
}

class _IdentityEditorState extends State<IdentityEditor> {
  late final _name = TextEditingController(text: widget.p.name);
  late final _sign = TextEditingController(text: widget.p.sign);
  String _logoPath = '';
  Uint8List? _logoBytes;
  bool _logoBusy = false;
  String _idem = newKey();

  @override
  void didUpdateWidget(IdentityEditor old) {
    super.didUpdateWidget(old);
    if (old.p.name != widget.p.name) _name.text = widget.p.name;
    if (old.p.sign != widget.p.sign) _sign.text = widget.p.sign;
  }

  @override
  void dispose() {
    _name.dispose();
    _sign.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() => _logoBusy = true);
    try {
      final r = await _pickLogo(context);
      if (r != null && mounted) setState(() { _logoPath = r.$1; _logoBytes = r.$2; });
    } catch (e) {
      if (mounted) showToast(context, errText(e, "The picture didn't upload. Try again."));
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final prices = p.identityPrices;
    final coins = SessionScope.of(context).coins ?? 0;
    final name = _name.text.trim(), sign = _sign.text.trim().toUpperCase();
    final newName = name != p.name && name.isNotEmpty;
    final newSign = sign != p.sign && sign.isNotEmpty;
    final newLogo = _logoPath.isNotEmpty;
    final cost = (newName ? prices['name'] ?? 0 : 0) + (newSign ? prices['sign'] ?? 0 : 0) + (newLogo ? prices['logo'] ?? 0 : 0);
    final valid = (!newName || name.length >= 3) && (!newSign || RegExp(r'^[A-Za-z0-9]{2,8}$').hasMatch(sign));
    final nothing = !(newName || newSign || newLogo);
    String tag(int? n) => (n ?? 0) > 0 ? '${pvN(n!)} coins' : 'Free';
    Widget head(String l, int? price) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [Expanded(child: Text(l, style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7)))), Text(tag(price), style: body(12, weight: FontWeight.w700, color: P.gold))]),
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: pnCard(radius: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Change name, title or logo', style: display(15)),
        const SizedBox(height: 12),
        head('Name', prices['name']),
        TextField(controller: _name, maxLength: 30, style: body(14), onChanged: (_) => setState(() {}), decoration: _field()),
        const SizedBox(height: 12),
        head('Title (2 to 8 letters or numbers)', prices['sign']),
        TextField(controller: _sign, maxLength: 8, textCapitalization: TextCapitalization.characters, style: body(14), onChanged: (_) => setState(() {}), decoration: _field()),
        const SizedBox(height: 12),
        head('Logo', prices['logo']),
        Row(children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface2),
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            child: _logoBytes != null
                ? Image.memory(_logoBytes!, fit: BoxFit.cover, width: 56, height: 56)
                : p.logoUrl != null
                    ? netImage(cacheWidth: 360, p.logoUrl!, fit: BoxFit.cover, width: 56, height: 56)
                    : Text(p.emblem, style: const TextStyle(fontSize: 24)),
          ),
          const SizedBox(width: 12),
          GestureDetector(
            onTap: _logoBusy || widget.busy ? null : _pick,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white24)),
              child: Text(_logoBusy ? 'Uploading…' : 'Choose a picture', style: body(12.5, weight: FontWeight.w700)),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        PvGoldButton(
          nothing ? 'Change something first' : coins < cost ? 'Not enough coins' : cost > 0 ? 'Save · ${pvN(cost)} coins' : 'Save',
          height: 44,
          fontSize: 14,
          onTap: widget.busy || _logoBusy || !valid || nothing || coins < cost
              ? null
              : () => widget.run(() async {
                    await parivarChangeIdentity(p.id, {
                      if (newName) 'name': name,
                      if (newSign) 'sign': sign,
                      if (newLogo) 'logo': _logoPath,
                      'key': _idem,
                    });
                    _idem = newKey();
                    if (mounted) setState(() { _logoPath = ''; _logoBytes = null; });
                  }, 'Saved'),
        ),
        const SizedBox(height: 8),
        Text('The coins come from your wallet (Mukhiya). Everyone in the Parivar sees the change.', style: body(11, color: P.cream.withValues(alpha: .5))),
      ]),
    );
  }
}

/* ------------------------------ Create Parivar ------------------------------ */

const _emblems = ['🪔', '🦚', '👑', '🐘', '🌺', '🏏', '🎵', '🌙', '🔥', '🪷'];
const _colors = ['#e7bc72', '#f4515b', '#19c3b2', '#8f6bff', '#ff8a3d', '#3fa7ff', '#ff5c8a', '#6fe0a6'];

class ParivarCreateScreen extends StatefulWidget {
  const ParivarCreateScreen({super.key});

  @override
  State<ParivarCreateScreen> createState() => _ParivarCreateScreenState();
}

class _ParivarCreateScreenState extends State<ParivarCreateScreen> {
  PvConfig? _cfg;
  final _name = TextEditingController(), _sign = TextEditingController(), _intro = TextEditingController();
  String _emblem = _emblems.first, _color = _colors.first, _joinMode = 'OPEN';
  String _logoPath = '';
  Uint8List? _logoBytes;
  bool _logoBusy = false, _busy = false;
  String? _created;
  String _idem = newKey();

  @override
  void initState() {
    super.initState();
    parivarConfig().then((c) => mounted ? setState(() => _cfg = c) : null).catchError((_) => null);
  }

  @override
  void dispose() {
    _name.dispose();
    _sign.dispose();
    _intro.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().length >= 3 && RegExp(r'^[A-Za-z0-9]{2,8}$').hasMatch(_sign.text.trim()) && !_logoBusy;

  Future<void> _pick() async {
    setState(() => _logoBusy = true);
    try {
      final r = await _pickLogo(context);
      if (r != null && mounted) setState(() { _logoPath = r.$1; _logoBytes = r.$2; });
    } catch (e) {
      if (mounted) showToast(context, errText(e, "The picture didn't upload. Try again."));
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  Future<void> _create(NavigatorState sheet) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final p = await parivarCreate({
        'name': _name.text.trim(),
        'sign': _sign.text.trim().toUpperCase(),
        'emblem': _emblem,
        'color': _color,
        'intro': _intro.text.trim(),
        'joinMode': _joinMode,
        if (_logoPath.isNotEmpty) 'logo': _logoPath,
      }, _idem);
      sheet.pop();
      if (!mounted) return;
      SessionScope.read(context).refreshCoins();
      showToast(context, '${p.name} is ready');
      setState(() => _created = p.name);
      await Future.delayed(const Duration(milliseconds: 1600));
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      openParivar(nav.context, p.id);
    } catch (e) {
      if (sheet.mounted) sheet.pop();
      if (mounted) {
        showToast(context, errText(e));
        setState(() => _busy = false);
      }
      // A new attempt after an error is a new request
      _idem = newKey();
    }
  }

  void _confirm() {
    final cfg = _cfg;
    openSheet<void>(context, title: 'Create this Parivar?', builder: (c) {
      final nav = Navigator.of(c);
      return StatefulBuilder(
        builder: (c, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _logoBytes != null
                ? ClipOval(child: Image.memory(_logoBytes!, width: 64, height: 64, fit: BoxFit.cover))
                : PvEmblem(emblem: _emblem, color: _color, frame: 'wood', size: 64),
            const SizedBox(height: 8),
            Text(_name.text.trim(), style: display(19)),
            const SizedBox(height: 6),
            SignBadge(sign: _sign.text.trim().toUpperCase(), frame: 'wood'),
            const SizedBox(height: 12),
            Text(
              '${cfg?.requiredCoins == null ? '' : '${pvN(cfg?.requiredCoins ?? 0)} coins will be taken from your wallet.'}${cfg != null && cfg.requiredCharm > 0 && cfg.consumeCharm ? ' ${pvN(cfg.requiredCharm)} Charm will be used up.' : ''}',
              textAlign: TextAlign.center,
              style: body(13, color: P.cream.withValues(alpha: .8)),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: _busy
                  ? null
                  : () {
                      set(() {});
                      _create(nav);
                    },
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                child: Text(_busy ? 'Creating…' : 'Yes, create it', style: display(15, color: P.ink)),
              ),
            ),
          ]),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _cfg;
    final sign = _sign.text.isEmpty ? 'SIGN' : _sign.text.toUpperCase();
    Widget label(String a, [String? b]) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text.rich(TextSpan(style: body(13, weight: FontWeight.w800), children: [TextSpan(text: a), if (b != null) TextSpan(text: '  $b', style: body(13, weight: FontWeight.w500, color: P.muted))])),
        );
    InputDecoration big(String hint) => _field(hint: hint).copyWith(
          fillColor: P.surface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.gold.withValues(alpha: .5))),
        );
    return Stack(children: [
      SubPage(
        title: 'Create New Parivar',
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: P.gold.withValues(alpha: .25)),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.wine, P.surface], stops: [0, .75]),
            ),
            child: Row(children: [
              GestureDetector(
                onTap: _logoBusy ? null : _pick,
                child: Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), color: Colors.black26, border: Border.all(color: P.gold.withValues(alpha: .45), width: 2)),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(fit: StackFit.expand, children: [
                    if (_logoBytes != null)
                      Image.memory(_logoBytes!, fit: BoxFit.cover)
                    else
                      Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(LucideIcons.camera, size: 24, color: P.gold.withValues(alpha: .8)),
                        const SizedBox(height: 4),
                        Text('Add logo', style: body(10.5, weight: FontWeight.w600, color: P.gold.withValues(alpha: .8))),
                      ]),
                    if (_logoBusy) Container(color: Colors.black54, alignment: Alignment.center, child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: P.gold, strokeWidth: 2))),
                  ]),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_name.text.trim().isEmpty ? 'Your Parivar' : _name.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: display(19)),
                  const SizedBox(height: 6),
                  SignBadge(sign: sign, frame: 'wood', height: 44),
                  const SizedBox(height: 8),
                  Text('Members wear this sign after their name', style: body(11.5, color: P.cream.withValues(alpha: .6))),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Text('FRAMES GROW AS YOUR PARIVAR LEVELS UP', style: body(11, weight: FontWeight.w800, color: P.muted)),
          const SizedBox(height: 8),
          SizedBox(
            height: 96,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final (i, fr) in frameOrder.indexed)
                Container(
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: pnCard(radius: 16),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    SignBadge(sign: sign, frame: fr, height: 32),
                    const SizedBox(height: 4),
                    Text(frameName(fr), style: body(10, weight: FontWeight.w600, color: P.cream.withValues(alpha: .55))),
                    Text('Lv ${i + 1}+', style: body(9.5, color: P.cream.withValues(alpha: .35))),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          label('Name'),
          TextField(controller: _name, maxLength: 30, style: body(15), onChanged: (_) => setState(() {}), decoration: big('e.g. Gaon Ke Sher')),
          const SizedBox(height: 16),
          label('Sign', '2 to 8 letters or numbers'),
          TextField(
            controller: _sign,
            maxLength: 8,
            style: body(15, weight: FontWeight.w800).copyWith(letterSpacing: 2),
            onChanged: (v) {
              final clean = v.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
              if (clean != v) _sign.value = TextEditingValue(text: clean, selection: TextSelection.collapsed(offset: clean.length));
              setState(() {});
            },
            decoration: big('e.g. GKSHER'),
          ),
          const SizedBox(height: 16),
          label('Introduction'),
          TextField(controller: _intro, maxLength: 300, maxLines: 3, minLines: 3, style: body(14), decoration: big('What is your Parivar about?')),
          if (_logoBytes == null) ...[
            const SizedBox(height: 16),
            label('No logo yet?', 'Pick an emblem'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in _emblems)
                GestureDetector(
                  onTap: () => setState(() => _emblem = e),
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: _emblem == e ? P.gold.withValues(alpha: .2) : P.surface, border: Border.all(color: _emblem == e ? P.gold : P.line)),
                    child: Text(e, style: const TextStyle(fontSize: 22)),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in _colors)
                GestureDetector(
                  onTap: () => setState(() => _color = c),
                  child: Container(width: 32, height: 32, decoration: BoxDecoration(shape: BoxShape.circle, color: pvHex(c), border: Border.all(color: _color == c ? P.cream : Colors.transparent, width: 2))),
                ),
            ]),
          ],
          const SizedBox(height: 16),
          label('Who can join'),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: pnCard(radius: 16),
            child: Row(children: [
              for (final (k, l) in const [('OPEN', 'Anyone'), ('APPROVAL', 'By approval')])
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _joinMode = k),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: _joinMode == k ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]) : null),
                      child: Text(l, style: body(13.5, weight: FontWeight.w800, color: _joinMode == k ? P.onGold : P.cream.withValues(alpha: .7))),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          PvGoldButton(cfg?.requiredCoins != null && cfg!.requiredCoins! > 0 ? 'Create · ${pvN(cfg.requiredCoins!)} coins' : 'Create Parivar', onTap: !_valid || cfg?.canCreate != true || _busy ? null : _confirm),
          if (cfg != null) ...[
            const SizedBox(height: 10),
            Text('You have ${pvN(cfg.myCoins)} coins${cfg.requiredCoins != null && cfg.requiredCoins! > 0 ? ' — a Parivar costs ${pvN(cfg.requiredCoins!)}.' : '.'}', textAlign: TextAlign.center, style: body(12, color: P.muted)),
            if (cfg.requiredCharm > 0)
              Text('Charm needed: ${pvN(cfg.myCharm < cfg.requiredCharm ? cfg.myCharm : cfg.requiredCharm)} / ${pvN(cfg.requiredCharm)} ${cfg.consumeCharm ? '(used up when you create)' : '(only checked, you keep it)'}',
                  textAlign: TextAlign.center, style: body(12, color: P.muted)),
            for (final pr in cfg.problems) Padding(padding: const EdgeInsets.only(top: 2), child: Text('• $pr', textAlign: TextAlign.center, style: body(12, color: P.coral))),
          ],
        ]),
      ),
      if (_created != null)
        Positioned.fill(
          child: Material(
            color: Colors.black.withValues(alpha: .8),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: .3, end: 1),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.elasticOut,
                  builder: (_, s, c) => Transform.scale(scale: s, child: c),
                  child: Text(_emblem, style: const TextStyle(fontSize: 84)),
                ),
                const SizedBox(height: 16),
                Text('Parivar ban gaya! 🎉', style: display(26, weight: FontWeight.w900, color: P.goldLight)),
                const SizedBox(height: 4),
                Text(_created!, style: body(15, weight: FontWeight.w800)),
                Text('Ab apne logon ko bulao.', style: body(12.5, color: P.cream.withValues(alpha: .6))),
              ]),
            ),
          ),
        ),
    ]);
  }
}

class ParivarRankingScreen extends StatelessWidget {
  const ParivarRankingScreen({super.key});

  @override
  Widget build(BuildContext context) => const ParivarListPage();
}
