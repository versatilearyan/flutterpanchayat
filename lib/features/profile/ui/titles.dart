/// Profile titles (components/profile/ProfileTitles.tsx, lib/api/titles.ts): coloured name tags the admin makes.
/// Everyone sees what a person wears (WornTitles, on profiles); you wear, take off or buy your own (My titles sheet,
/// from your profile and the Shop's "Titles" tab).
library;

import 'package:flutter/material.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/shared/widgets/kit.dart';

class ProfileTitle {
  final String id, name, rarity;
  final String? iconUrl;
  final Color from, to, text;
  const ProfileTitle(this.id, this.name, this.iconUrl, this.from, this.to, this.text, this.rarity);
}

class OwnedTitle extends ProfileTitle {
  final bool worn;
  final String? expiresAt;
  OwnedTitle(ProfileTitle t, this.worn, this.expiresAt) : super(t.id, t.name, t.iconUrl, t.from, t.to, t.text, t.rarity);
}

class StoreTitle extends ProfileTitle {
  final int priceCoins, durationDays;
  final bool renew;
  final String? blocked;
  StoreTitle(ProfileTitle t, this.priceCoins, this.durationDays, this.renew, this.blocked) : super(t.id, t.name, t.iconUrl, t.from, t.to, t.text, t.rarity);
}

class MyTitles {
  final int maxWorn;
  final List<OwnedTitle> owned;
  final List<StoreTitle> store;
  const MyTitles(this.maxWorn, this.owned, this.store);
}

Color _hex(dynamic v, Color d) {
  final s = (str(v) ?? '').replaceFirst('#', '');
  final n = int.tryParse(s.length == 6 ? 'FF$s' : s, radix: 16);
  return n == null || (s.length != 6 && s.length != 8) ? d : Color(n);
}

ProfileTitle _title(Map<String, dynamic> o) => ProfileTitle(
      '${o['id'] ?? ''}',
      str(o['name']) ?? 'Title',
      str(o['iconUrl']),
      _hex(o['colorFrom'], const Color(0xFFE7BC72)),
      _hex(o['colorTo'], const Color(0xFFC9954A)),
      _hex(o['textColor'], const Color(0xFF2A1A0C)),
      str(o['rarity']) ?? '',
    );

MyTitles _mine(dynamic raw) {
  final d = obj(raw) ?? const {};
  return MyTitles(numOf(d['maxWorn'])?.toInt() ?? 0, [
    for (final x in listOf(d['owned']))
      if (obj(x) case final o?) OwnedTitle(_title(o), o['worn'] == true, str(o['expiresAt'])),
  ], [
    for (final x in listOf(d['store']))
      if (obj(x) case final o?) StoreTitle(_title(o), numOf(o['priceCoins'])?.toInt() ?? 0, numOf(o['durationDays'])?.toInt() ?? 0, o['renew'] == true, str(o['blocked'])),
  ]);
}

const _base = '/api/v1/titles';
Future<MyTitles> _call(String path, {String method = 'GET'}) async => _mine(await Api.instance.call(path, method: method, auth: true, forbiddenIsAccess: true));

/// Someone's worn titles, kept a minute. Wearing something clears it.
final _cache = <String, (DateTime, List<ProfileTitle>)>{};
final titlesVersion = ValueNotifier(0);

Future<List<ProfileTitle>> titlesOf(String userId) async {
  final hit = _cache[userId];
  if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 1)) return hit.$2;
  final list = [
    for (final x in listOf(await Api.instance.call('$_base/of/${Uri.encodeComponent(userId)}', auth: true, forbiddenIsAccess: true)))
      if (obj(x) case final o?) _title(o),
  ];
  _cache[userId] = (DateTime.now(), list);
  return list;
}

/// One title: its uploaded artwork (WEBP, SVGA or MP4) as it is, else a coloured pill.
class TitlePill extends StatelessWidget {
  final ProfileTitle t;
  final bool fill;
  const TitlePill({super.key, required this.t, this.fill = false});

  @override
  Widget build(BuildContext context) {
    final icon = t.iconUrl;
    if (icon != null && icon.isNotEmpty) {
      return fill ? AspectRatio(aspectRatio: 3.1, child: MediaArt(url: icon, quiet: true)) : SizedBox(width: 112, height: 36, child: MediaArt(url: icon, quiet: true));
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [t.from, t.to]),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withValues(alpha: .25)),
        boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('★', style: TextStyle(fontSize: 12, color: t.text)),
        const SizedBox(width: 6),
        Flexible(child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w700, color: t.text, height: 1))),
      ]),
    );
  }
}

/// The titles someone wears, three to a row (on their profile).
class WornTitles extends StatefulWidget {
  final String userId;
  const WornTitles({super.key, required this.userId});

  @override
  State<WornTitles> createState() => _WornTitlesState();
}

class _WornTitlesState extends State<WornTitles> {
  List<ProfileTitle> _list = const [];

  @override
  void initState() {
    super.initState();
    _load();
    titlesVersion.addListener(_load);
  }

  @override
  void didUpdateWidget(WornTitles old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId) _load();
  }

  @override
  void dispose() {
    titlesVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.userId.isEmpty) return;
    try {
      final l = await titlesOf(widget.userId);
      if (mounted) setState(() => _list = l);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (_, c) {
      final w = (c.maxWidth - 8) / 3;
      return Wrap(spacing: 4, runSpacing: 2, children: [
        for (final t in _list) SizedBox(width: w, child: Align(alignment: Alignment.centerLeft, child: TitlePill(t: t, fill: t.iconUrl != null))),
      ]);
    });
  }
}

/// "＋ My titles" on your own profile.
class MyTitlesButton extends StatelessWidget {
  const MyTitlesButton({super.key});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => openMyTitles(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: P.fg(.07), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.lineStrong)),
          child: Text('＋ My titles', style: body(11, weight: FontWeight.w700, color: P.cream)),
        ),
      );
}

Future<void> openMyTitles(BuildContext context) => openSheet<void>(context, title: 'My titles', tall: true, builder: (_) => const _MyTitles());

class _MyTitles extends StatefulWidget {
  const _MyTitles();
  @override
  State<_MyTitles> createState() => _MyTitlesState();
}

class _MyTitlesState extends State<_MyTitles> {
  MyTitles? _d;
  String _err = '';
  String? _busy;

  @override
  void initState() {
    super.initState();
    _call('$_base/mine').then((d) => mounted ? setState(() => _d = d) : null, onError: (e) {
      if (mounted) setState(() => _err = errOr(e, "That didn't work. Try again."));
    });
  }

  Future<void> _run(String key, String path, String method, [String? ok]) async {
    if (_busy != null) return;
    setState(() => _busy = key);
    try {
      final d = await _call(path, method: method);
      _cache.clear();
      titlesVersion.value++;
      if (!mounted) return;
      setState(() => _d = d);
      if (ok != null) showToast(context, ok);
      SessionScope.read(context).refreshCoins();
    } catch (e) {
      if (mounted) showToast(context, errOr(e, "That didn't work. Try again."));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  String _date(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    return d == null ? '' : '${d.day}/${d.month}/${d.year}';
  }

  Widget _btn(String label, VoidCallback onTap, {bool primary = false}) => Opacity(
        opacity: _busy != null ? .45 : 1,
        child: GestureDetector(
          onTap: _busy != null ? null : onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: primary ? P.cream : P.fg(.08), borderRadius: BorderRadius.circular(99)),
            child: Text(label, style: body(12.5, weight: FontWeight.w800, color: primary ? P.ink : P.cream)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: _err.isNotEmpty ? Text(_err, textAlign: TextAlign.center, style: body(13, color: P.coral)) : const Spinner(),
      );
    }
    final wearing = d.owned.where((t) => t.worn).length;
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: Text(t, style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.5)));
    BoxDecoration card() => BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
      Text.rich(
        TextSpan(children: [
          const TextSpan(text: 'Wearing '),
          TextSpan(text: '$wearing', style: body(12.5, weight: FontWeight.w800, color: P.cream)),
          TextSpan(text: '${d.maxWorn > 0 ? ' of ${d.maxWorn}' : ''}. Worn titles show on your profile for everyone.'),
        ]),
        style: body(12.5, color: P.muted),
      ),
      label('YOUR TITLES'),
      if (d.owned.isEmpty)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: card(),
          child: Text("You don't have a title yet. Buy one below or win one in a Family Treasure chest.", textAlign: TextAlign.center, style: body(12.5, color: P.muted)),
        ),
      for (final t in d.owned)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: card(),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TitlePill(t: t),
                if (t.expiresAt != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('until ${_date(t.expiresAt!)}', style: body(10.5, color: P.muted))),
              ]),
            ),
            t.worn ? _btn('Take off', () => _run(t.id, '$_base/${t.id}/wear', 'DELETE')) : _btn('Wear', () => _run(t.id, '$_base/${t.id}/wear', 'POST', '${t.name} is on your profile'), primary: true),
          ]),
        ),
      if (d.store.isNotEmpty) ...[
        label('GET MORE'),
        for (final t in d.store)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: card(),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TitlePill(t: t),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${t.durationDays > 0 ? 'Lasts ${t.durationDays} days' : 'Yours for ever'}${t.renew ? ' · adds more time' : ''}', style: body(10.5, color: P.muted)),
                  ),
                ]),
              ),
              if (t.blocked != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(99)),
                  child: Text(t.blocked!, style: body(11.5, weight: FontWeight.w700, color: P.muted)),
                )
              else
                _btn('${t.renew ? 'Renew ' : ''}🪙 ${inr(t.priceCoins)}', () => _run(t.id, '$_base/${t.id}/buy', 'POST', '${t.name} is yours')),
            ]),
          ),
      ],
    ]);
  }
}
