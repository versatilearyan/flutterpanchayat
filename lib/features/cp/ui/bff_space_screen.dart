/// BFF (the intimate space, components/profile/IntimateSpace.tsx): someone's tags won in BFF Kharidari, each with its
/// level, intimacy, token and perks; quick gifts to raise intimacy, customize (type, pet name, theme) and remove.
library;

import 'dart:math' as math;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/parivar/data/parivar_api.dart' show sendDirectGift;
import 'package:panchayat/features/voice_rooms/data/room_api.dart' show Gift, getGiftCatalog;
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast, confirmDialog;

final _api = Api.instance;
String _err(Object e, String f) => e is ApiError && e.message.isNotEmpty ? e.message : f;
int _n(dynamic v) => (numOf(v) ?? 0).toInt();

Color _hex(String? s, Color fallback) {
  final h = (s ?? '').replaceFirst('#', '');
  final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
  return v == null ? fallback : Color(v);
}

typedef BffType = ({String id, String label, String one, String emoji, Color tint, Color deep, String? imageUrl, bool active});

const _defaultTypes = <BffType>[
  (id: 'brosis', label: 'Bro and sis', one: 'Bro/Sis', emoji: '🍀', tint: Color(0xFF5FE0C6), deep: Color(0xFF127A6B), imageUrl: null, active: true),
  (id: 'besties', label: 'Besties', one: 'Bestie', emoji: '🎀', tint: Color(0xFFFF7FA8), deep: Color(0xFFB0245A), imageUrl: null, active: true),
  (id: 'bro', label: 'Brothers', one: 'Bro', emoji: '✊🏻', tint: Color(0xFF7FB6FF), deep: Color(0xFF2251B5), imageUrl: null, active: true),
  (id: 'confidant', label: 'Confidant', one: 'Confidant', emoji: '🧩', tint: Color(0xFFB48BFF), deep: Color(0xFF5B2BB5), imageUrl: null, active: true),
  (id: 'apprentice', label: 'Apprentice', one: 'Apprentice', emoji: '🛡️', tint: Color(0xFFF2C063), deep: Color(0xFFA3651A), imageUrl: null, active: true),
  (id: 'sibling', label: 'Sibling', one: 'Sibling', emoji: '☘️', tint: Color(0xFF6FE3A2), deep: Color(0xFF1D8A52), imageUrl: null, active: true),
];
List<BffType> _types = _defaultTypes;
BffType _typeOf(String id) => _types.where((t) => t.id == id).firstOrNull ?? _types.where((t) => t.id == 'besties').firstOrNull ?? _defaultTypes[1];

const _tokens = {'bicycle': ('Bicycle', '🚲', 0), 'scooter': ('Scooter', '🛵', 1000), 'cottage': ('Cottage', '🏡', 5000)};
final _themes = [
  ('rose', 'Rose', Color(0xFFFF7FA8), Color(0xFFB0245A)),
  ('gold', 'Royal gold', Color(0xFFFFE29A), Color(0xFFB8741A)),
  ('ocean', 'Ocean', Color(0xFF7FD3FF), Color(0xFF1F5FD1)),
  ('violet', 'Violet', Color(0xFFC9A6FF), Color(0xFF5B2BB5)),
  ('emerald', 'Emerald', Color(0xFF8FF0BE), Color(0xFF127A52)),
  ('sunset', 'Sunset', Color(0xFFFFB27A), Color(0xFFD4334F)),
  ('midnight', 'Midnight', Color(0xFF8A93B8), P.surface2),
];
const _thresholds = [0, 13140, 33440, 83600, 131400, 250000, 333000, 520000, 1314000, 2500000];
const _perks = [
  (1, 'Tag badge', 'Your relationship shows on both profiles.'),
  (1, 'Seat link', 'Your tag token shows between your seats when you sit beside each other.'),
  (3, 'Tag title', 'A title like “Aryan\'s Bestie” on both profile cards.'),
  (5, 'Glowing seats', 'A matching glow around both seats in rooms.'),
  (7, 'Entry effect', 'The room announces you when you join while your tag is on mic.'),
  (10, 'Legend token', 'A spinning, sparkling seat token only Lv 10 pairs get.'),
];
const _nicknameMax = 24;

({int level, int? next, double progress}) _level(int intimacy) {
  var i = 0;
  for (var k = 0; k < _thresholds.length; k++) {
    if (intimacy >= _thresholds[k]) i = k;
  }
  final next = i + 1 < _thresholds.length ? _thresholds[i + 1] : null;
  // Lv 1 from 0 intimacy up to Lv 10 (lib/app/tags.ts tagLevel)
  return (level: i + 1, next: next, progress: next == null ? 1.0 : ((intimacy - _thresholds[i]) / (next - _thresholds[i])).clamp(0.0, 1.0));
}

({Color from, Color to}) _colors(String relation, String? theme) {
  final t = _themes.where((x) => x.$1 == theme).firstOrNull;
  if (t != null) return (from: t.$3, to: t.$4);
  final r = _typeOf(relation);
  return (from: r.tint, to: r.deep);
}

class BffTag {
  final String id, a, b, relation, token;
  final int intimacy;
  final String? roomName, declaration, nickname, theme;
  final DateTime? createdAt;
  const BffTag(this.id, this.a, this.b, this.relation, this.token, this.intimacy, this.roomName, this.declaration, this.createdAt, this.nickname, this.theme);
  static BffTag? read(dynamic x) {
    final o = obj(x);
    final id = str(o?['id']), a = str(o?['a']), b = str(o?['b']);
    if (o == null || id == null || a == null || b == null) return null;
    return BffTag(id, a, b, str(o['relation']) ?? 'besties', str(o['token']) ?? 'bicycle', _n(o['intimacy']), str(o['roomName']), str(o['declaration']),
        DateTime.tryParse(str(o['createdAt']) ?? '')?.toLocal(), str(o['nickname']), str(o['theme']));
  }
}

typedef _Slots = ({int slots, int max, int price, bool canBuy, bool unlimited});
_Slots _readSlots(dynamic v) {
  final d = obj(v);
  return (slots: d?['slots'] is num ? _n(d!['slots']) : 5, max: d?['max'] is num ? _n(d!['max']) : 12, price: _n(d?['price']), canBuy: d?['canBuy'] == true, unlimited: d?['unlimited'] == true);
}

Future<void> openBffSpace(BuildContext context, {String? userId, String? name}) => pushPage(context, BffSpaceScreen(userId: userId, name: name));

class BffSpaceScreen extends StatefulWidget {
  /// null: yours.
  final String? userId;
  final String? name;
  const BffSpaceScreen({super.key, this.userId, this.name});
  @override
  State<BffSpaceScreen> createState() => _BffSpaceScreenState();
}

class _BffSpaceScreenState extends State<BffSpaceScreen> with AlwaysDark {
  List<BffTag>? _tags;
  _Slots? _slots;
  bool _buying = false;
  final Map<String, ({String name, String? avatar})> _people = {};
  List<Gift> _quick = const [];

  String? get _myId => SessionScope.read(context).profile?.id;
  bool get _mine => widget.userId == null || widget.userId == _myId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _api.call('/api/v1/tags/types', auth: true, forbiddenIsAccess: true).then((d) {
        final l = <BffType>[
          for (final x in listOf(d))
            if (obj(x) case final o? when str(o['id']) != null)
              (
                id: str(o['id'])!,
                label: str(o['label']) ?? str(o['id'])!,
                one: str(o['one']) ?? str(o['label']) ?? str(o['id'])!,
                emoji: str(o['emoji']) ?? '🏷️',
                tint: _hex(str(o['tint']), const Color(0xFFFFB3CF)),
                deep: _hex(str(o['deep']), const Color(0xFFB0245A)),
                imageUrl: mediaSrc(o['imageUrl']),
                active: o['active'] != false,
              ),
        ];
        if (l.isNotEmpty && mounted) setState(() => _types = l);
      }, onError: (_) {});
      getGiftCatalog().then((g) => mounted ? setState(() => _quick = g.take(4).toList()) : null, onError: (_) {});
    });
  }

  Future<void> _load() async {
    final uid = widget.userId;
    try {
      final raw = await _api.call(_mine ? '/api/v1/tags/me' : '/api/v1/tags/user/${Uri.encodeComponent(uid!)}', auth: true, forbiddenIsAccess: true);
      final tags = [for (final x in listOf(raw)) ?BffTag.read(x)]..sort((x, y) => y.intimacy.compareTo(x.intimacy));
      if (!mounted) return;
      setState(() => _tags = tags);
      _api
          .call(_mine ? '/api/v1/tags/me/slots' : '/api/v1/tags/user/${Uri.encodeComponent(uid!)}/slots', auth: true, forbiddenIsAccess: true)
          .then((d) => mounted ? setState(() => _slots = _readSlots(d)) : null, onError: (_) {});
      final ids = {for (final t in tags) ...[t.a, t.b]}..removeWhere(_people.containsKey);
      for (final id in ids) {
        _api.call('/api/v1/users/${Uri.encodeComponent(id)}/profile', auth: true, forbiddenIsAccess: true).then((d) {
          final o = obj(d);
          if (o != null && mounted) setState(() => _people[id] = (name: str(o['fullName']) ?? 'Someone', avatar: mediaSrc(o['avatarUrl'])));
        }, onError: (_) {});
      }
    } catch (e) {
      if (mounted) setState(() => _tags = const []);
    }
  }

  Future<void> _buySlot() async {
    final s = _slots;
    if (_buying || s == null) return;
    if (s.price > 0 && !await confirmDialog(context, 'Open a new BFF slot?', '${inr(s.price)} coins from your balance.', 'Open slot')) return;
    setState(() => _buying = true);
    try {
      final d = await _api.call('/api/v1/tags/me/slots/buy', method: 'POST', auth: true, forbiddenIsAccess: true);
      if (!mounted) return;
      setState(() => _slots = _readSlots(d));
      SessionScope.read(context).refreshCoins();
      showToast(context, 'A new BFF slot is open');
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't open the slot."));
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  void _invite() {
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
    showToast(context, 'Open a Kharidari room from Rooms and bid for a BFF.');
  }

  String _nameOf(String id) => id == _myId ? 'You' : (_people[id]?.name ?? '…');

  @override
  Widget build(BuildContext context) {
    final me = SessionScope.of(context).profile;
    final tags = _tags;
    final s = _slots;
    final unlimited = s?.unlimited ?? true;
    final count = tags?.length ?? 0;
    final slots = unlimited ? count : math.min(s?.max ?? 12, math.max(s?.slots ?? 5, count));
    final empty = _mine && !unlimited ? slots - count : 0;
    final name = _mine ? (me?.fullName ?? 'You') : (widget.name ?? _people[widget.userId]?.name ?? 'Their');
    final avatar = _mine ? me?.avatarUrl : _people[widget.userId]?.avatar;
    return SubPage(
      title: _mine ? 'My BFF' : "$name's BFF",
      background: P.surface2,
      child: Container(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A1F5C), P.surface2, P.surface], stops: [0, .4, 1])),
        child: tags == null
            ? const Center(child: Spinner())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
                  Center(child: Avatar(url: avatar, size: 72)),
                  const SizedBox(height: 8),
                  Text(unlimited ? '$count BFF ${count == 1 ? 'tag' : 'tags'}' : '$count of $slots BFF slots', textAlign: TextAlign.center, style: body(12, color: P.cream.withValues(alpha: .65))),
                  const SizedBox(height: 8),
                  // One line, like the web: with many tags each bar just gets thinner
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (var i = 0; i < slots; i++)
                      Flexible(
                        child: Container(
                        constraints: const BoxConstraints(maxWidth: 24),
                        margin: EdgeInsets.only(left: i == 0 ? 0 : 6),
                        height: 6,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: i < count ? LinearGradient(colors: [Color(0xFFFF7FA8), P.gold]) : null,
                          color: i < count ? null : P.fg(.15),
                        ),
                      )),
                  ]),
                  const SizedBox(height: 20),
                  for (final t in tags)
                    _TagCard(
                      key: ValueKey(t.id),
                      tag: t,
                      viewer: widget.userId ?? _myId ?? '',
                      myId: _myId,
                      nameOf: _nameOf,
                      avatarOf: (id) => id == _myId ? me?.avatarUrl : _people[id]?.avatar,
                      ownerName: name,
                      quick: _quick,
                      onChanged: _load,
                    ),
                  for (var i = 0; i < empty; i++) _dashed('Empty slot', 'Find a BFF in Kharidari Bazaar', _invite),
                  if (_mine && unlimited) _dashed('Find another BFF', 'No limit on BFF tags. Win more in Kharidari Bazaar', _invite),
                  if (_mine && !unlimited && s != null && s.canBuy)
                    GestureDetector(
                      onTap: _buying ? null : _buySlot,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(24)),
                        child: Row(children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: P.gold.withValues(alpha: .15)),
                            child: Icon(LucideIcons.lock, size: 18, color: P.gold),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('Open a new slot', style: body(14, weight: FontWeight.w600)),
                              Text('Hold one more BFF tag, up to ${s.max} slots', style: body(11.5, color: P.cream.withValues(alpha: .55))),
                            ]),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                            child: _buying
                                ? Text('…', style: body(12.5, weight: FontWeight.w800, color: P.ink))
                                : s.price > 0
                                    ? Row(children: [const CoinIcon(size: 14), Text(' ${inr(s.price)}', style: body(12.5, weight: FontWeight.w800, color: P.ink))])
                                    : Text('Free', style: body(12.5, weight: FontWeight.w800, color: P.ink)),
                          ),
                        ]),
                      ),
                    ),
                  if (tags.isEmpty && !_mine)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white10)),
                      child: Column(children: [
                        Text('No BFF yet', style: body(14, weight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text("$name hasn't made a BFF yet.", style: body(12.5, color: P.muted)),
                      ]),
                    ),
                  if (_mine)
                    GestureDetector(
                      onTap: _invite,
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF7B5CFF), Color(0xFFA98BFF)]), borderRadius: BorderRadius.circular(99)),
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const Icon(LucideIcons.gavel, size: 16, color: Colors.white),
                          const SizedBox(width: 8),
                          Text('Go to Kharidari Bazaar', style: body(14, weight: FontWeight.w800, color: Colors.white)),
                        ]),
                      ),
                    ),
                  Container(
                    margin: const EdgeInsets.only(top: 24),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white10)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('How BFF works', style: display(15, weight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      for (final (i, line) in [
                        'In a Kharidari room set to BFF, the person on the auction seat sets a tag declaration like Besties or Bro.',
                        'Everyone bids with gifts. The biggest gift volume when the timer ends wins, and the two become BFF.',
                        'The winning gift volume unlocks a token: 🚲 Bicycle, 🛵 Scooter (1,000+), 🏡 Cottage (5,000+).',
                        'Every coin of gifts between you adds 1 intimacy. Intimacy raises the BFF level up to Lv 10.',
                        'Sit beside your BFF in a room and your token shows between your seats.',
                        'Give your BFF a pet name and a colour theme with Customize. Either of you can change it.',
                        unlimited
                            ? 'You can have as many BFFs as you like, even several of the same type (for example several Confidants), each with a different person.'
                            : 'You can have many BFFs of the same type, each with a different person. Every BFF uses one slot; open more slots with coins, up to ${s?.max ?? 12}.',
                      ].indexed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            SizedBox(width: 18, child: Text('${i + 1}.', style: body(12.5, color: P.cream.withValues(alpha: .75)))),
                            Expanded(child: Text(line, style: body(12.5, color: P.cream.withValues(alpha: .75), height: 1.4))),
                          ]),
                        ),
                    ]),
                  ),
                ]),
              ),
      ),
    );
  }

  Widget _dashed(String title, String sub, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white24)),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: P.fg(.07)),
              child: Icon(LucideIcons.plus, size: 20, color: P.cream.withValues(alpha: .7)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: body(14, weight: FontWeight.w600)),
                Text(sub, style: body(11.5, color: P.cream.withValues(alpha: .55))),
              ]),
            ),
          ]),
        ),
      );
}

class _TagCard extends StatefulWidget {
  final BffTag tag;
  final String viewer, ownerName;
  final String? myId;
  final String Function(String) nameOf;
  final String? Function(String) avatarOf;
  final List<Gift> quick;
  final Future<void> Function() onChanged;
  const _TagCard({super.key, required this.tag, required this.viewer, required this.myId, required this.nameOf, required this.avatarOf, required this.ownerName, required this.quick, required this.onChanged});
  @override
  State<_TagCard> createState() => _TagCardState();
}

class _TagCardState extends State<_TagCard> with SingleTickerProviderStateMixin {
  bool _open = false, _confirm = false, _sending = false;
  late final _shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 6000))..repeat();

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  Future<void> _gift(Gift g, String to) async {
    if (_sending) return;
    if (!await confirmDialog(context, 'Send ${g.name}?', '${inr(g.price)} coins to ${widget.nameOf(to)}. It adds intimacy to your BFF.', 'Send')) return;
    setState(() => _sending = true);
    try {
      await sendDirectGift(to, g.id, 1, context: 'TAG');
      if (!mounted) return;
      SessionScope.read(context).refreshCoins();
      showToast(context, '${g.name} sent 🎁');
      await widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't send the gift."));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _remove() async {
    try {
      await _api.call('/api/v1/tags/${Uri.encodeComponent(widget.tag.id)}', method: 'DELETE', auth: true, forbiddenIsAccess: true);
      if (mounted) showToast(context, 'Tag removed');
      await widget.onChanged();
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't remove the tag."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tag;
    final c = _colors(t.relation, t.theme);
    final rel = _typeOf(t.relation);
    final token = _tokens[t.token] ?? _tokens['bicycle']!;
    final lv = _level(t.intimacy);
    final partner = t.a == widget.viewer ? t.b : t.a;
    final mine = t.a == widget.myId || t.b == widget.myId;
    final other = t.a == widget.myId ? t.b : t.a;
    final since = t.createdAt;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.from, P.gold, c.to], stops: const [0, .45, 1]),
        boxShadow: [BoxShadow(color: c.from.withValues(alpha: .5), blurRadius: 30, offset: const Offset(0, 10), spreadRadius: -12)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.to.withValues(alpha: .4), P.surface2], stops: const [0, .58]),
          ),
          child: Stack(children: [
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _shine,
                  builder: (_, _) {
                    final v = (_shine.value * 1.6).clamp(0.0, 1.0);
                    return FractionalTranslation(
                      translation: Offset(-1 + v * 3, 0),
                      child: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.transparent, P.fg(.1), Colors.transparent]))),
                    );
                  },
                ),
              ),
            ),
            if (lv.level >= 5) Positioned(right: 12, top: 12, child: Text(lv.level >= 10 ? '👑' : '✨', style: const TextStyle(fontSize: 13))),
            Column(children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _open = !_open),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _PairArt(a: widget.avatarOf(t.a), b: widget.avatarOf(t.b), rel: rel, token: token.$2, size: 56),
                    if (t.nickname != null)
                      Center(
                        child: Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          decoration: BoxDecoration(gradient: LinearGradient(colors: [c.from, c.to]), borderRadius: BorderRadius.circular(99)),
                          child: Text('“${t.nickname}”', style: display(13, weight: FontWeight.w800, color: Colors.white)),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: widget.nameOf(partner)),
                              TextSpan(text: " · ${widget.ownerName}'s ${rel.one}", style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: display(16, weight: FontWeight.w800),
                          ),
                          Text(
                            '${rel.label} · ${token.$2} ${token.$1}${since != null ? ' · since ${since.day} ${months[since.month - 1]}' : ''}${t.roomName != null ? ' in ${t.roomName}' : ''}',
                            style: body(11.5, color: P.cream.withValues(alpha: .6)),
                          ),
                        ]),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: LinearGradient(colors: [P.cream, c.from]),
                          boxShadow: const [BoxShadow(color: Color(0x73FFDC96), blurRadius: 14)],
                        ),
                        child: Text('Lv ${lv.level}', style: display(13, weight: FontWeight.w800, color: P.surface)),
                      ),
                    ]),
                    if (t.declaration != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(12)),
                        child: Text('“${t.declaration}”', style: body(11.5, color: P.cream.withValues(alpha: .8)).copyWith(fontStyle: FontStyle.italic)),
                      ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Text('Intimacy', style: body(11, color: P.cream.withValues(alpha: .7))),
                      const Spacer(),
                      Text.rich(TextSpan(children: [
                        TextSpan(text: inr(t.intimacy), style: TextStyle(color: P.cream, fontWeight: FontWeight.w700)),
                        TextSpan(text: lv.next != null ? ' / ${inr(lv.next!)}' : ' · Max'),
                      ]), style: body(11, color: P.cream.withValues(alpha: .7))),
                    ]),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        height: 8,
                        color: Colors.black.withValues(alpha: .4),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: lv.progress,
                          child: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: [c.from, P.gold]))),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(_open ? 'Hide perks' : 'Perks and gifts', style: body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
                      const SizedBox(width: 4),
                      AnimatedRotation(turns: _open ? .5 : 0, duration: const Duration(milliseconds: 200), child: Icon(LucideIcons.chevronDown, size: 14, color: P.cream.withValues(alpha: .6))),
                    ]),
                  ]),
                ),
              ),
              if (_open)
                Container(
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: Colors.white10))),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final p in _perks)
                      Builder(builder: (_) {
                        final on = lv.level >= p.$1;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(color: on ? P.fg(.07) : Colors.black.withValues(alpha: .2), borderRadius: BorderRadius.circular(12)),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Container(
                              width: 20,
                              height: 20,
                              margin: const EdgeInsets.only(top: 2),
                              decoration: BoxDecoration(shape: BoxShape.circle, color: on ? P.gold : Colors.white10),
                              child: Icon(on ? LucideIcons.check : LucideIcons.lock, size: 12, color: on ? P.ink : P.cream.withValues(alpha: .5)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Lv ${p.$1} · ${p.$2}', style: body(12.5, weight: FontWeight.w700, color: on ? P.cream : P.cream.withValues(alpha: .55))),
                                Text(p.$3, style: body(11.5, color: P.cream.withValues(alpha: .55))),
                              ]),
                            ),
                          ]),
                        );
                      }),
                    if (mine) ...[
                      const SizedBox(height: 8),
                      Text('SEND A GIFT TO RAISE INTIMACY', style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .55)).copyWith(letterSpacing: 1.5)),
                      const SizedBox(height: 8),
                      Row(children: [
                        for (final g in widget.quick)
                          Expanded(
                            child: GestureDetector(
                              onTap: () => _gift(g, other),
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 4),
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(12)),
                                child: Column(children: [
                                  SizedBox(width: 32, height: 32, child: MediaArt(url: g.imageUrl, size: 32)),
                                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    const CoinIcon(size: 12),
                                    const SizedBox(width: 2),
                                    Text(inr(g.price), style: body(10.5, weight: FontWeight.w700, color: P.gold)),
                                  ]),
                                ]),
                              ),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: () => openSheet(context, title: 'Customize tag', builder: (_) => _Customize(tag: t, onSaved: widget.onChanged)),
                        child: Container(
                          height: 40,
                          decoration: BoxDecoration(gradient: LinearGradient(colors: [c.from, c.to]), borderRadius: BorderRadius.circular(99)),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            const Icon(LucideIcons.palette, size: 16, color: Colors.white),
                            const SizedBox(width: 6),
                            Text('Customize tag', style: body(13, weight: FontWeight.w700, color: Colors.white)),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_confirm)
                        Row(children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _confirm = false),
                              child: Container(height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(99)), child: Text('Keep tag', style: body(13, weight: FontWeight.w700))),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: GestureDetector(
                              onTap: _remove,
                              child: Container(
                                height: 40,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
                                child: Text('Remove for good', style: body(13, weight: FontWeight.w700, color: Colors.white)),
                              ),
                            ),
                          ),
                        ])
                      else
                        GestureDetector(
                          onTap: () => setState(() => _confirm = true),
                          child: SizedBox(
                            height: 40,
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(LucideIcons.trash2, size: 14, color: P.cream.withValues(alpha: .6)),
                              const SizedBox(width: 6),
                              Text('Remove tag', style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .6))),
                            ]),
                          ),
                        ),
                    ],
                  ]),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _PairArt extends StatefulWidget {
  final String? a, b;
  final BffType rel;
  final String token;
  final double size;
  const _PairArt({required this.a, required this.b, required this.rel, required this.token, this.size = 64});
  @override
  State<_PairArt> createState() => _PairArtState();
}

class _PairArtState extends State<_PairArt> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size, r = widget.rel;
    Widget face(String? url, List<Color> g) => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: g)),
          child: Avatar(url: url, size: s),
        );
    return SizedBox(
      height: s + 8,
      child: Stack(alignment: Alignment.center, children: [
        Positioned(
          left: 24,
          right: 24,
          child: Container(height: s * .55, decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: LinearGradient(colors: [r.tint.withValues(alpha: .13), r.tint.withValues(alpha: .4), r.tint.withValues(alpha: .13)]))),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          face(widget.a, [r.tint, P.gold]),
          Transform.translate(
            offset: const Offset(0, 0),
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, child) => Transform.rotate(angle: math.sin(_c.value * 2 * math.pi) * .1, child: child),
              child: SizedBox(
                width: s * .6 + 8,
                height: s * .6 + 8,
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                  Container(
                    width: s * .6,
                    height: s * .6,
                    decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: r.tint.withValues(alpha: .67), blurRadius: 18)]),
                    child: r.imageUrl != null ? MediaArt(url: r.imageUrl, size: s * .6) : Center(child: Text(r.emoji, style: TextStyle(fontSize: s * .42))),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: s * .3,
                      height: s * .3,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface, border: Border.all(color: Colors.white24)),
                      child: Text(widget.token, style: TextStyle(fontSize: s * .17)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          face(widget.b, [P.gold, r.tint]),
        ]),
      ]),
    );
  }
}

class _Customize extends StatefulWidget {
  final BffTag tag;
  final Future<void> Function() onSaved;
  const _Customize({required this.tag, required this.onSaved});
  @override
  State<_Customize> createState() => _CustomizeState();
}

class _CustomizeState extends State<_Customize> {
  late String _relation = widget.tag.relation;
  late final _nick = TextEditingController(text: widget.tag.nickname ?? '');
  late String _theme = widget.tag.theme ?? '';
  bool _busy = false;

  @override
  void dispose() {
    _nick.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await _api.call('/api/v1/tags/${Uri.encodeComponent(widget.tag.id)}',
          method: 'PUT', auth: true, forbiddenIsAccess: true, body: {'relation': _relation, 'nickname': _nick.text.trim(), 'theme': _theme});
      if (!mounted) return;
      showToast(context, 'Tag updated');
      Navigator.of(context).pop();
      await widget.onSaved();
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't save that."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _colors(_relation, _theme.isEmpty ? null : _theme);
    final rel = _typeOf(_relation);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(gradient: LinearGradient(colors: [preview.from, preview.to]), borderRadius: BorderRadius.circular(16)),
            child: Column(children: [
              Text(_nick.text.trim().isNotEmpty ? '“${_nick.text.trim()}”' : rel.label, style: display(17, weight: FontWeight.w800, color: Colors.white)),
              Text('${rel.label} · Lv ${_level(widget.tag.intimacy).level}', style: body(11.5, weight: FontWeight.w600, color: Colors.white70)),
            ]),
          ),
          const SizedBox(height: 16),
          Text('TAG TYPE', style: body(11, weight: FontWeight.w700, color: P.muted).copyWith(letterSpacing: 1.5)),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.6,
            children: [
              for (final r in _types.where((t) => t.active))
                GestureDetector(
                  onTap: () => setState(() => _relation = r.id),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: _relation == r.id ? LinearGradient(colors: [r.tint, r.deep]) : null,
                      border: Border.all(color: _relation == r.id ? Colors.transparent : Colors.white10),
                    ),
                    child: Text('${r.emoji} ${r.label}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w700, color: _relation == r.id ? Colors.white : P.cream.withValues(alpha: .8))),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('PET NAME', style: body(11, weight: FontWeight.w700, color: P.muted).copyWith(letterSpacing: 1.5)),
          const SizedBox(height: 6),
          TextField(
            controller: _nick,
            maxLength: _nicknameMax,
            onChanged: (_) => setState(() {}),
            style: body(14),
            decoration: InputDecoration(
              hintText: 'Chai Partner, Partner in crime…',
              hintStyle: body(14, color: P.muted),
              filled: true,
              fillColor: P.fg(.06),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              counterStyle: body(10.5, color: P.muted),
            ),
          ),
          const SizedBox(height: 8),
          Text('THEME', style: body(11, weight: FontWeight.w700, color: P.muted).copyWith(letterSpacing: 1.5)),
          const SizedBox(height: 6),
          Wrap(spacing: 10, runSpacing: 10, children: [
            GestureDetector(
              onTap: () => setState(() => _theme = ''),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: _theme.isEmpty ? P.gold : Colors.white10, width: 2)),
                child: Text('Default', style: body(12, weight: FontWeight.w700, color: _theme.isEmpty ? P.cream : P.cream.withValues(alpha: .7))),
              ),
            ),
            for (final t in _themes)
              GestureDetector(
                onTap: () => setState(() => _theme = t.$1),
                child: AnimatedScale(
                  scale: _theme == t.$1 ? 1.1 : 1,
                  duration: const Duration(milliseconds: 150),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [t.$3, t.$4]),
                      border: Border.all(color: _theme == t.$1 ? P.gold : Colors.white10, width: 2),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _busy ? null : _save,
            child: Opacity(
              opacity: _busy ? .6 : 1,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF7FA8), P.gold]), borderRadius: BorderRadius.circular(99)),
                child: Text(_busy ? 'Saving…' : 'Save', style: body(15, weight: FontWeight.w800, color: P.ink)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
