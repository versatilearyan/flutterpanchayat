/// Create Room (components/rooms/CreateRoom.tsx): name, description, type (Voice / YouTube / Kharidari), permanent or
/// temporary, cover, category, private, seats and max people. POST /api/v1/voice-rooms, then opens the new room.
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;
import 'package:panchayat/features/voice_rooms/ui/widgets/couple_room.dart' show isCoupleRoom;

const _nameMax = 40;
const _minPeople = 2, _peopleMax = 50;
const _permanentCost = 1000;
const _types = [
  ('VOICE', 'Voice', 'Talk on mic seats', LucideIcons.mic),
  ('WATCH', 'YouTube', 'Watch together', LucideIcons.monitorPlay),
  ('KHARIDARI', 'Kharidari', 'Auction room', LucideIcons.gavel),
];
const _covers = [('dusk', 'banyan', 'Village dusk'), ('rose', 'lanterns', 'Rose evening'), ('gold', 'temple', 'Golden hour'), ('night', 'river', 'Moonlit river'), ('monsoon', 'kites', 'Monsoon kites'), ('ember', 'huts', 'Ember huts')];
const _categories = ['Chai Adda', 'Music', 'Gaming', 'Bollywood', 'Cricket', 'Poetry', 'Study', 'Devotional', 'Movies', 'Comedy'];

class CreateRoomScreen extends StatefulWidget {
  const CreateRoomScreen({super.key});

  @override
  State<CreateRoomScreen> createState() => _CreateRoomScreenState();
}

class _CreateRoomScreenState extends State<CreateRoomScreen> {
  late final TextEditingController _name;
  final _desc = TextEditingController();
  String _type = 'VOICE';
  int _cover = 0;
  String _category = 'Chai Adda';
  bool _private = false, _permanent = false, _busy = false;
  int _maxPeople = 20;
  Map<String, String> _errors = {};

  /// Your permanent room, if you already have one: everyone gets one permanent room (the web's myPermanentRoom: a
  /// room in the list that you own and that isn't temporary).
  VoiceRoom? _ownPermanent;

  VoiceRoom? _findOwn(List<VoiceRoom> rooms, String? me) =>
      me == null ? null : rooms.where((r) => r.ownerId == me && !r.temporary && !isCoupleRoom(r)).firstOrNull;

  @override
  void initState() {
    super.initState();
    final s = SessionScope.read(context);
    _name = TextEditingController(text: "${s.profile?.fullName ?? 'My'}'s adda");
    final me = s.profile?.id;
    _ownPermanent = _findOwn(keptPublicRooms(), me);
    _permanent = _ownPermanent == null && (s.coins ?? 0) >= _permanentCost;
    _name.addListener(() => setState(() {}));
    // The fresh list decides (the kept one may be old)
    getPublicRooms().then((rooms) {
      if (!mounted) return;
      final own = _findOwn(rooms, me);
      setState(() {
        _ownPermanent = own;
        if (own != null) _permanent = false;
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  int get _seats => _type == 'WATCH' ? 12 : 10;

  Future<void> _submit() async {
    final name = _name.text.trim();
    final errs = <String, String>{};
    if (name.isEmpty) errs['name'] = 'Give your room a name';
    if (_permanent && _ownPermanent != null) errs['form'] = 'You already own a permanent room. Create a temporary one instead.';
    if (_maxPeople < _minPeople || _maxPeople > _peopleMax) errs['maxParticipants'] = 'Pick between $_minPeople and $_peopleMax people';
    setState(() => _errors = errs);
    if (errs.isNotEmpty || _busy) return;
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    final outer = Navigator.of(context, rootNavigator: true).context;
    try {
      final raw = await Api.instance.call('/api/v1/voice-rooms', method: 'POST', auth: true, forbiddenIsAccess: true, body: {
        'name': name,
        'roomType': _type,
        'isPrivate': _private,
        'maxParticipants': _maxPeople,
        if (_desc.text.trim().isNotEmpty) 'description': _desc.text.trim(),
        if (!_permanent) 'temporary': true,
      });
      final room = readVoiceRoom(raw);
      if (!mounted) return;
      if (room == null) {
        setState(() => _errors = {'form': "The room was created, but the server's answer couldn't be read. Refresh the room list."});
        return;
      }
      final session = SessionScope.read(context);
      showToast(context, _permanent ? 'Permanent room created · −${inr(_permanentCost)} coins' : 'Room created');
      if (_permanent) session.refreshCoins();
      nav.pop();
      if (outer.mounted) openRoom(outer, room);
    } on ApiError catch (e) {
      if (mounted) setState(() => _errors = e.fields.isNotEmpty ? {...e.fields} : {'form': e.message.isEmpty ? "Couldn't create the room. Try again." : e.message});
    } catch (_) {
      if (mounted) setState(() => _errors = {'form': "Couldn't create the room. Try again."});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5)),
          const SizedBox(height: 8),
          child,
        ]),
      );

  InputDecoration _box(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: body(14, color: P.muted.withValues(alpha: .7)),
        filled: true,
        fillColor: P.surface,
        counterText: '',
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.gold.withValues(alpha: .5))),
      );

  @override
  Widget build(BuildContext context) {
    final coins = SessionScope.of(context).coins ?? 0;
    final canPermanent = _ownPermanent == null && coins >= _permanentCost;
    final valid = _name.text.trim().length >= 3 && (!_permanent || canPermanent);
    final cover = _covers[_cover];
    final typeLabel = _types.firstWhere((t) => t.$1 == _type).$2;
    return SubPage(
      title: 'Create Room',
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        // Live preview
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: AspectRatio(
            aspectRatio: 2,
            child: Stack(fit: StackFit.expand, children: [
              SvgPicture.asset('assets/art/cover-${cover.$1}-${cover.$2}.svg', fit: BoxFit.cover),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xD90B0A0D)], stops: [.35, 1]))),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${typeLabel.toUpperCase()} ROOM · ${_category.toUpperCase()}', style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7), letterSpacing: 1.5)),
                  const SizedBox(height: 2),
                  Text(_name.text.trim().isEmpty ? 'Room name' : _name.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: display(20, weight: FontWeight.w700)),
                ]),
              ),
              Positioned(
                right: 12,
                top: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(99)),
                  child: Row(children: [
                    Icon(_private ? LucideIcons.lock : LucideIcons.globe, size: 12, color: P.cream),
                    const SizedBox(width: 4),
                    Text(_private ? 'Private' : 'Public', style: body(11, weight: FontWeight.w600)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        _field(
          'Room name',
          Column(children: [
            TextField(controller: _name, maxLength: _nameMax, style: body(15), decoration: _box('Give your room a name')),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text(_errors['name'] ?? '', style: body(11, color: P.coral))),
              Text('${_name.text.length}/$_nameMax', style: body(11, color: P.muted)),
            ]),
          ]),
        ),
        _field(
          'Description',
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: _desc, maxLength: 200, minLines: 2, maxLines: 2, style: body(14), decoration: _box("What's the room about? (optional)")),
            if (_errors['description'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_errors['description']!, style: body(11, color: P.coral))),
          ]),
        ),
        _field(
          'Room type',
          Row(children: [
            for (final (i, (id, label, hint, icon)) in _types.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _type = id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                    decoration: BoxDecoration(
                      color: _type == id ? P.coral.withValues(alpha: .15) : P.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _type == id ? P.coral : P.line),
                    ),
                    child: Column(children: [
                      Icon(icon, size: 20, color: _type == id ? P.coral : P.cream.withValues(alpha: .7)),
                      const SizedBox(height: 4),
                      Text(label, style: body(12.5, weight: FontWeight.w700)),
                      Text(hint, textAlign: TextAlign.center, style: body(10.5, color: P.muted)),
                    ]),
                  ),
                ),
              ),
            ],
          ]),
        ),
        _field(
          'Room kind',
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  child: _Kind(
                    on: _permanent,
                    disabled: !canPermanent,
                    onTap: () => setState(() => _permanent = true),
                    icon: LucideIcons.crown,
                    title: 'Permanent',
                    text: 'Yours forever. Levels up from Lv.1 to Lv.10 as people gift.',
                    foot: _ownPermanent != null
                        ? Text('You already own one', style: body(11.5, weight: FontWeight.w700, color: P.muted))
                        : Row(children: [const CoinIcon(size: 14), const SizedBox(width: 4), Text('${inr(_permanentCost)} coins', style: body(11.5, weight: FontWeight.w700, color: P.gold))]),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _Kind(
                    on: !_permanent,
                    onTap: () => setState(() => _permanent = false),
                    icon: LucideIcons.clock3,
                    title: 'Temporary',
                    text: 'Free. Closes as soon as you leave. No room level.',
                    foot: Text('Free', style: body(11.5, weight: FontWeight.w700, color: P.speak)),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            Text.rich(TextSpan(children: [
              TextSpan(text: 'Your balance: ', style: body(11.5, color: P.muted)),
              TextSpan(text: inr(coins), style: body(11.5, weight: FontWeight.w600)),
              TextSpan(text: _ownPermanent == null && coins < _permanentCost ? ' coins. Recharge coins from your profile to unlock a permanent room.' : ' coins.', style: body(11.5, color: P.muted)),
            ])),
            if (_ownPermanent case final own?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: GestureDetector(
                  onTap: () => openRoom(context, own),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: 'Your permanent room: ', style: body(11.5, color: P.muted)),
                    TextSpan(text: '${own.name} ›', style: body(11.5, weight: FontWeight.w700, color: P.gold)),
                  ])),
                ),
              ),
          ]),
        ),
        _field(
          'Cover',
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 4 / 3,
            children: [
              for (final (i, c) in _covers.indexed)
                GestureDetector(
                  onTap: () => setState(() => _cover = i),
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _cover == i ? P.gold : Colors.transparent, width: 2)),
                    child: Stack(fit: StackFit.expand, children: [
                      SvgPicture.asset('assets/art/cover-${c.$1}-${c.$2}.svg', fit: BoxFit.cover),
                      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xB30B0A0D)], stops: [.4, 1]))),
                      Positioned(left: 8, bottom: 4, child: Text(c.$3, style: body(10.5, weight: FontWeight.w600))),
                      if (_cover == i)
                        Positioned(
                          right: 6,
                          top: 6,
                          child: Container(width: 20, height: 20, decoration: BoxDecoration(color: P.gold, shape: BoxShape.circle), child: Icon(LucideIcons.check, size: 12, color: P.ink)),
                        ),
                    ]),
                  ),
                ),
            ],
          ),
        ),
        _field(
          'Category',
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in _categories)
              GestureDetector(
                onTap: () => setState(() => _category = c),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: _category == c ? P.cream : P.surface, borderRadius: BorderRadius.circular(99)),
                  child: Text(c, style: body(12.5, weight: FontWeight.w600, color: _category == c ? P.ink : P.cream.withValues(alpha: .75))),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 24),
        _Card(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Private room', style: body(14, weight: FontWeight.w600)),
                Text("Won't show in the public room list", style: body(11.5, color: P.muted)),
              ]),
            ),
            Switch.adaptive(value: _private, activeTrackColor: P.coral, onChanged: (v) => setState(() => _private = v)),
          ]),
        ),
        const SizedBox(height: 12),
        _Card(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Seats', style: body(14, weight: FontWeight.w600)),
                Text('Fixed: 10 on mic, 12 in a YouTube room', style: body(11.5, color: P.muted)),
              ]),
            ),
            Text('$_seats', style: display(18, weight: FontWeight.w700)),
          ]),
        ),
        const SizedBox(height: 12),
        _Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Max people', style: body(14, weight: FontWeight.w600)),
                  Text('Everyone in the room, listeners included', style: body(11.5, color: P.muted)),
                ]),
              ),
              _Step(icon: LucideIcons.minus, onTap: _maxPeople <= _minPeople ? null : () => setState(() => _maxPeople = (_maxPeople - (_maxPeople > 10 ? 5 : 1)).clamp(_minPeople, _peopleMax))),
              SizedBox(width: 40, child: Text('$_maxPeople', textAlign: TextAlign.center, style: display(18, weight: FontWeight.w700))),
              _Step(icon: LucideIcons.plus, onTap: _maxPeople >= _peopleMax ? null : () => setState(() => _maxPeople = (_maxPeople + (_maxPeople >= 10 ? 5 : 1)).clamp(_minPeople, _peopleMax))),
            ]),
            if (_errors['maxParticipants'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_errors['maxParticipants']!, style: body(11, color: P.coral))),
          ]),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: P.cream.withValues(alpha: .04), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
          child: Text(
            'The room, its name, type, privacy and size are saved on the server and voice is live. Cover and category are only a preview for now.${_permanent ? '' : ' A temporary room closes when you leave it.'}',
            style: body(11.5, color: P.muted, height: 1.4),
          ),
        ),
        if (_errors['form'] != null)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.coral.withValues(alpha: .25))),
            child: Text(_errors['form']!, style: body(12.5)),
          ),
        const SizedBox(height: 16),
        Opacity(
          opacity: valid && !_busy ? 1 : .5,
          child: GestureDetector(
            onTap: valid && !_busy ? _submit : null,
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
              child: Text(
                _busy ? 'Creating…' : _permanent ? 'Create permanent room · ${inr(_permanentCost)} coins' : 'Create temporary room',
                style: body(15, weight: FontWeight.w700, color: Colors.white),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}


class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
        child: child,
      );
}

class _Step extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  const _Step({required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .3 : 1,
          child: Container(width: 36, height: 36, decoration: BoxDecoration(color: P.cream.withValues(alpha: .1), shape: BoxShape.circle), child: Icon(icon, size: 16, color: P.cream)),
        ),
      );
}

class _Kind extends StatelessWidget {
  final bool on, disabled;
  final VoidCallback onTap;
  final IconData icon;
  final String title, text;
  final Widget foot;
  const _Kind({required this.on, this.disabled = false, required this.onTap, required this.icon, required this.title, required this.text, required this.foot});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: disabled ? null : onTap,
        child: Opacity(
          opacity: disabled ? .45 : 1,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: on ? P.coral.withValues(alpha: .15) : P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? P.coral : P.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 20, color: on ? P.coral : P.cream.withValues(alpha: .7)),
              const SizedBox(height: 4),
              Text(title, style: body(14, weight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(text, style: body(11, color: P.muted, height: 1.3)),
              const Spacer(),
              const SizedBox(height: 6),
              foot,
            ]),
          ),
        ),
      );
}
