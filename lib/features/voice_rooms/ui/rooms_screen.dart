/// Rooms tab, a copy of the website's components/rooms/RoomsScreen.tsx:
/// "My room" / "All" at the top, Join by ID, create (+), search, type chips, then Official PK, Newbie, Official,
/// Active now / Other rooms, Recommended and the per-type sections. Searching or picking a chip shows one list.
library;

import 'dart:async';

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/discover/data/search_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/voice_rooms/state/recent_rooms.dart';
import 'package:panchayat/features/voice_rooms/state/rooms_store.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/features/newbie/ui/newbie_rooms.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/couple_room.dart' show CoupleRoomTag, isCoupleRoom, isCoupleRoomOf, shownRoomName;
import 'package:panchayat/features/voice_rooms/ui/widgets/room_cards.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_cover.dart';
import 'package:panchayat/features/voice_rooms/ui/room_placeholder.dart';
import 'package:panchayat/features/shell/ui/shell.dart';
import 'package:panchayat/features/voice_rooms/ui/create_room_screen.dart';
import 'package:panchayat/shared/widgets/kit.dart';

const _filters = ['All', 'Voice', 'YouTube', 'Kharidari', 'VIP'];
const _mine = ['Recents', 'Joined', 'Following'];

bool _matches(VoiceRoom r, String f) => switch (f) {
      'All' => true,
      'Voice' => r.roomType == VoiceRoomType.voice,
      'YouTube' => r.roomType == VoiceRoomType.watch,
      'Kharidari' => r.roomType == VoiceRoomType.kharidari,
      _ => false, // VIP: backend rooms are never VIP rooms (server-rooms.tsx sets vip: false)
    };

String _typeLabel(VoiceRoomType t) => switch (t) {
      VoiceRoomType.watch => 'YouTube',
      VoiceRoomType.kharidari => 'Kharidari',
      VoiceRoomType.voice => 'Voice',
    };

void _openTracked(BuildContext context, VoiceRoom r) {
  RecentRooms.instance.add(r.id);
  openRoom(context, r);
}

class RoomsScreen extends StatefulWidget {
  const RoomsScreen({super.key});

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  String _top = 'All';
  String _filter = 'All';
  final _q = TextEditingController();
  int _resultsShown = 30, _activeShown = 20, _quietShown = 15;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _open(VoiceRoom r) => _openTracked(context, r);

  @override
  Widget build(BuildContext context) {
    final store = RoomsScope.of(context);
    final myId = SessionScope.of(context).profile?.id;
    final top = MediaQuery.paddingOf(context).top;
    final headerH = top + 56 + (_top == 'All' ? 112 : 0);
    final needle = _q.text.trim().toLowerCase();
    final browsing = needle.isEmpty && _filter == 'All';

    final rooms = store.rooms;
    final results = rooms.where((r) {
      if (!_matches(r, _filter)) return false;
      if (needle.isEmpty) return true;
      final host = store.host(r.ownerId)?.fullName ?? '';
      return [r.name, r.description ?? '', r.category ?? '', host, publicRoomId(r.id)].any((s) => s.toLowerCase().contains(needle));
    }).toList()
      ..sort((a, b) => store.inRoom(b).compareTo(store.inRoom(a)));

    final List<Widget> children;
    if (_top == 'My room') {
      children = [_MyRoomTab(myId: myId, onFind: () => setState(() => _top = 'All'), onCreate: () => pushPage(context, const CreateRoomScreen()))];
    } else if (store.loading) {
      children = [Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: P.gold, strokeWidth: 2.4)))];
    } else if (store.error != null && rooms.isEmpty) {
      children = [EmptyNote(icon: Icons.wifi_off_rounded, text: store.error!, action: 'Retry', onAction: store.load)];
    } else if (browsing) {
      children = _browse(store, myId);
    } else {
      children = [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text('${results.length} ${results.length == 1 ? 'room' : 'rooms'}', style: body(12, color: P.muted)),
        ),
        for (final r in results.take(_resultsShown)) RoomRow(room: r, onTap: () => _open(r)),
        if (results.length > _resultsShown) _ShowMore(left: results.length - _resultsShown, onTap: () => setState(() => _resultsShown += 30)),
        if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 56, 32, 0),
            child: Column(children: [
              Icon(LucideIcons.searchX, size: 40, color: P.muted),
              const SizedBox(height: 12),
              Text('No rooms found', style: display(18, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('Try another word, or start your own room.', textAlign: TextAlign.center, style: body(14, color: P.muted)),
              const SizedBox(height: 20),
              _CoralButton(label: 'Create a room', onTap: () => pushPage(context, const CreateRoomScreen())),
            ]),
          ),
      ];
    }

    return Stack(children: [
      RefreshIndicator(
        color: P.gold,
        edgeOffset: headerH,
        onRefresh: store.refreshAll,
        child: ListView(
          padding: EdgeInsets.only(top: headerH, bottom: 100 + MediaQuery.paddingOf(context).bottom),
          children: children,
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        // backdrop-blur-xl, like the website's sticky header
        child: ClipRect(child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24), child: _header(top))),
      ),
    ]);
  }

  List<Widget> _browse(RoomsStore store, String? myId) {
    final rooms = store.rooms;
    int byOnline(VoiceRoom a, VoiceRoom b) => store.inRoom(b).compareTo(store.inRoom(a));
    int byMembers(VoiceRoom a, VoiceRoom b) => (b.memberCount ?? 0).compareTo(a.memberCount ?? 0);
    final pk = rooms.where((r) => r.officialPk).toList()..sort(byOnline);
    final official = rooms.where((r) => r.official && !r.newbie && !r.officialPk).toList()..sort(byOnline);
    final real = rooms.where((r) => !(myId != null && r.ownerId == myId) && !r.official).toList();
    final active = store.live == null ? <VoiceRoom>[] : (real.where((r) => store.inRoom(r) > 0).toList()..sort(byOnline));
    final quiet = real.where((r) => !active.contains(r)).toList()..sort(byMembers);
    final recommended = (real.toList()..sort(byMembers)).take(5).toList();
    List<VoiceRoom> ofType(VoiceRoomType t) => rooms.where((r) => r.roomType == t && !r.official).toList();
    final voice = ofType(VoiceRoomType.voice).take(4).toList();
    final watch = ofType(VoiceRoomType.watch);
    final auctions = ofType(VoiceRoomType.kharidari);

    return [
      if (pk.isNotEmpty) ...[const SizedBox(height: 4), const SectionTitle('⚔️ Official PK'), _Cards(pk, onOpen: _open)],
      const NewbieRoomsSection(),
      if (official.isNotEmpty) ...[const SizedBox(height: 32), const SectionTitle('Official rooms'), _Cards(official, onOpen: _open)],
      const SizedBox(height: 20),
      SectionTitle('Active now', action: 'Refresh', onAction: store.refreshAll),
      if (active.isNotEmpty) ...[
        for (final r in active.take(_activeShown)) RoomRow(room: r, onTap: () => _open(r)),
        if (active.length > _activeShown) _ShowMore(left: active.length - _activeShown, onTap: () => setState(() => _activeShown += 20)),
      ] else
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: P.cream.withValues(alpha: .05), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Icon(LucideIcons.radio, size: 20, color: P.muted),
            const SizedBox(width: 12),
            Expanded(child: Text('Nobody is in a room right now. Create one and invite your friends.', style: body(12.5, color: P.muted, height: 1.35))),
          ]),
        ),
      if (quiet.isNotEmpty) ...[
        const SizedBox(height: 12),
        const SectionTitle('Other rooms'),
        for (final r in quiet.take(_quietShown)) RoomRow(room: r, onTap: () => _open(r)),
        if (quiet.length > _quietShown) _ShowMore(left: quiet.length - _quietShown, onTap: () => setState(() => _quietShown += 15)),
      ],
      if (recommended.isNotEmpty) ...[const SizedBox(height: 12), const SectionTitle('Recommended'), _Cards(recommended, onOpen: _open)],
      if (voice.isNotEmpty) ...[
        const SizedBox(height: 28),
        SectionTitle('Voice rooms', action: 'See all', onAction: () => setState(() => _filter = 'Voice')),
        for (final r in voice) RoomRow(room: r, onTap: () => _open(r)),
      ],
      if (watch.isNotEmpty) ...[
        const SizedBox(height: 28),
        SectionTitle('YouTube Watch Together', action: 'See all', onAction: () => setState(() => _filter = 'YouTube')),
        for (final r in watch) RoomRow(room: r, onTap: () => _open(r)),
      ],
      if (auctions.isNotEmpty) ...[
        const SizedBox(height: 28),
        SectionTitle('Kharidari auctions', action: 'See all', onAction: () => setState(() => _filter = 'Kharidari')),
        for (final r in auctions) RoomRow(room: r, onTap: () => _open(r)),
      ],
    ];
  }

  /// The sticky header: My room / All, Join by ID, the coral +, then search and chips on "All".
  Widget _header(double top) => Container(
        padding: EdgeInsets.only(top: top),
        // The light theme: the page colour, nearly solid so the list scrolls under it cleanly.
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.ink.withValues(alpha: .97), P.ink.withValues(alpha: .9)]),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                for (final t in const ['My room', 'All']) ...[
                  _TopTab(label: t, on: _top == t, big: 24, small: 17, onTap: () => setState(() => _top = t)),
                  const SizedBox(width: 16),
                ],
                const Spacer(),
                GestureDetector(
                  onTap: _joinById,
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: P.cream.withValues(alpha: .08), borderRadius: BorderRadius.circular(99)),
                    child: Row(children: [
                      Icon(LucideIcons.hash, size: 16, color: P.cream),
                      const SizedBox(width: 4),
                      Text('Join by ID', style: body(12.5, weight: FontWeight.w700)),
                    ]),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => pushPage(context, const CreateRoomScreen()),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle),
                    child: const Icon(LucideIcons.plus, size: 20, color: Colors.white),
                  ),
                ),
              ]),
            ),
          ),
          if (_top == 'All')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(children: [
                _SearchField(controller: _q, hint: 'Search rooms, hosts or room ID'),
                const SizedBox(height: 12),
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    itemCount: _filters.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => _Chip(label: _filters[i], on: _filter == _filters[i], onTap: () => setState(() => _filter = _filters[i])),
                  ),
                ),
              ]),
            ),
        ]),
      );

  void _joinById() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: P.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (sheet) => _JoinByIdSheet(onJoin: (r) {
          Navigator.of(sheet).pop();
          _open(r);
        }),
      );
}

class _TopTab extends StatelessWidget {
  final String label;
  final bool on;
  final double big, small;
  final VoidCallback onTap;
  const _TopTab({required this.label, required this.on, required this.big, required this.small, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 180),
            style: display(on ? big : small, weight: FontWeight.w800, color: on ? P.cream : P.cream.withValues(alpha: .45)),
            child: Text(label),
          ),
          const SizedBox(height: 2),
          AnimatedOpacity(
            opacity: on ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: Container(width: big > 20 ? 20 : 16, height: 4, decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99))),
          ),
        ]),
      );
}

/// components/ui/kit.tsx SearchField: a 48px glass field with a search icon and a clear button.
class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  const _SearchField({required this.controller, required this.hint});

  @override
  Widget build(BuildContext context) => Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: glass3d(radius: 16),
        child: Row(children: [
          Icon(LucideIcons.search, size: 18, color: P.muted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.search,
              style: body(14, weight: FontWeight.w600),
              cursorColor: P.pink,
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: hint,
                hintStyle: body(14, weight: FontWeight.w600, color: P.muted.withValues(alpha: .7)),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            GestureDetector(
              onTap: controller.clear,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(color: P.cream.withValues(alpha: .1), shape: BoxShape.circle),
                child: Icon(LucideIcons.x, size: 14, color: P.muted),
              ),
            ),
        ]),
      );
}

/// components/ui/kit.tsx Chips: the chosen one is a violet-to-pink pill with a deep shadow, the rest are glass.
class _Chip extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Chip({required this.label, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: on
              ? BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF7C4DFF), Color(0xFFFF3D8B)]),
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: const [BoxShadow(color: Color(0xFF4A1F9E), offset: Offset(0, 4)), BoxShadow(color: Color(0xB3FF3D8B), blurRadius: 18, offset: Offset(0, 10), spreadRadius: -8)],
                )
              : glass3d(radius: 99),
          child: Text(label, style: body(13.5, weight: FontWeight.w800, color: on ? Colors.white : P.cream.withValues(alpha: .75))),
        ),
      );
}

class _Cards extends StatelessWidget {
  final List<VoiceRoom> rooms;
  final ValueChanged<VoiceRoom> onOpen;
  const _Cards(this.rooms, {required this.onOpen});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 214,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          itemCount: rooms.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, i) => RoomCard(room: rooms[i], onTap: () => onOpen(rooms[i])),
        ),
      );
}

class _ShowMore extends StatelessWidget {
  final int left;
  final VoidCallback onTap;
  const _ShowMore({required this.left, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.fg(.1))),
          child: Text('Show more rooms ($left)', style: body(13, weight: FontWeight.w600, color: P.cream.withValues(alpha: .85))),
        ),
      );
}

class _CoralButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final double padX;
  const _CoralButton({required this.label, required this.onTap, this.padX = 20});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: padX, vertical: 10),
          decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
          child: Text(label, style: body(14, weight: FontWeight.w700, color: Colors.white)),
        ),
      );
}

/// "My room": your own room on top (or "Create your room"), then Recents / Joined / Following.
class _MyRoomTab extends StatefulWidget {
  final String? myId;
  final VoidCallback onFind, onCreate;
  const _MyRoomTab({required this.myId, required this.onFind, required this.onCreate});

  @override
  State<_MyRoomTab> createState() => _MyRoomTabState();
}

class _MyRoomTabState extends State<_MyRoomTab> {
  String _tab = 'Recents';

  @override
  void initState() {
    super.initState();
    unawaited(RoomRelations.instance.load(again: true));
  }

  @override
  Widget build(BuildContext context) {
    final store = RoomsScope.of(context);
    // Your own room(s), and your Couple Room as well (either partner's, whoever made it)
    final own = widget.myId == null ? const <VoiceRoom>[] : store.rooms.where((r) => r.ownerId == widget.myId && !isCoupleRoomOf(r, widget.myId)).toList();
    final couples = store.rooms.where((r) => isCoupleRoomOf(r, widget.myId)).toList();
    final shown = {for (final r in own) r.id, for (final r in couples) r.id};
    return ListenableBuilder(
      listenable: Listenable.merge([RecentRooms.instance, RoomRelations.instance]),
      builder: (context, _) {
        final recent = RecentRooms.instance.value;
        final rel = RoomRelations.instance;
        final byId = {for (final r in store.rooms) r.id: r};
        // Recents: rooms you opened on this phone; Joined / Following: from the server (other devices too), as the web
        final list = _tab == 'Recents'
            ? recent.map((id) => byId[id]).whereType<VoiceRoom>().where((r) => !shown.contains(r.id)).toList()
            : store.rooms.where((r) => !shown.contains(r.id) && r.ownerId != widget.myId && (_tab == 'Joined' ? rel.joined : rel.followed).contains(r.id)).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(children: [
              if (own.isEmpty) _CreateCard(onTap: widget.onCreate),
              for (final (i, r) in [...own, ...couples].indexed)
                Padding(
                  padding: EdgeInsets.only(top: i > 0 || own.isEmpty ? 12 : 0),
                  child: _MineCard(room: r),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final t in _mine) ...[
                _TopTab(label: t, on: _tab == t, big: 18, small: 14, onTap: () => setState(() => _tab = t)),
                const SizedBox(width: 20),
              ],
            ]),
          ),
          if (list.isNotEmpty)
            for (final r in list) RoomRow(room: r, onTap: () => _openTracked(context, r))
          else
            Center(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 48, 24, 0),
                child: Column(children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(color: P.cream.withValues(alpha: .06), shape: BoxShape.circle),
                    child: Icon(LucideIcons.compass, size: 36, color: P.cream.withValues(alpha: .5)),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _tab == 'Recents' ? 'No rooms visited yet' : _tab == 'Joined' ? "You haven't joined any rooms yet" : "You aren't following any rooms yet",
                    textAlign: TextAlign.center,
                    style: body(13.5, color: P.muted),
                  ),
                  const SizedBox(height: 20),
                  _CoralButton(label: 'Go find rooms', onTap: widget.onFind, padX: 32),
                ]),
              ),
            ),
        ]);
      },
    );
  }
}

class _MineCard extends StatelessWidget {
  final VoiceRoom room;
  const _MineCard({required this.room});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => _openTracked(context, room),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: P.line)),
          child: Stack(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(width: 64, height: 64, child: RoomCover(room))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(shownRoomName(room), maxLines: 1, overflow: TextOverflow.ellipsis, style: display(17, weight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Row(children: [
                      Text(_typeLabel(room.roomType), style: body(11.5, weight: FontWeight.w700, color: P.coral)),
                      const SizedBox(width: 6),
                      if (isCoupleRoom(room)) ...[const CoupleRoomTag(), const SizedBox(width: 6)],
                      Flexible(child: Text('ID ${publicRoomId(room.id)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, color: P.muted))),
                    ]),
                  ]),
                ),
              ]),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.only(bottomLeft: Radius.circular(12))),
                child: Text(isCoupleRoom(room) ? 'Couple room' : 'My room', style: body(10.5, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ]),
        ),
      );
}

class _CreateCard extends StatelessWidget {
  final VoidCallback onTap;
  const _CreateCard({required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: CustomPaint(
          foregroundPainter: _Dashed(),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: P.surface.withValues(alpha: .6), borderRadius: BorderRadius.circular(24)),
            child: Row(children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: P.coral.withValues(alpha: .15), borderRadius: BorderRadius.circular(16)),
                child: Icon(LucideIcons.plus, size: 28, color: P.coral),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Create your room', style: display(16, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('Your own room shows up here', style: body(12, color: P.muted)),
                ]),
              ),
            ]),
          ),
        ),
      );
}

class _Dashed extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(24)));
    final paint = Paint()
      ..color = P.cream.withValues(alpha: .2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => false;
}

/// "Join by room ID" (components/sheets/GlobalSheets.tsx JoinRoomSheet): searches the server for the 7-digit ID or name.
class _JoinByIdSheet extends StatefulWidget {
  final ValueChanged<VoiceRoom> onJoin;
  const _JoinByIdSheet({required this.onJoin});

  @override
  State<_JoinByIdSheet> createState() => _JoinByIdSheetState();
}

class _JoinByIdSheetState extends State<_JoinByIdSheet> {
  final _c = TextEditingController();
  bool _loading = false;
  String? _error, _searched;
  List<VoiceRoom> _found = const [];

  @override
  void initState() {
    super.initState();
    _c.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _c.text.trim();
    if (q.length < 2) return;
    setState(() {
      _loading = true;
      _error = null;
      _searched = q;
    });
    try {
      final r = await searchRooms(q);
      if (mounted) setState(() => _found = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message.isNotEmpty ? e.message : "Search didn't work. Try again.");
    } catch (_) {
      if (mounted) setState(() => _error = "Search didn't work. Try again.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Join by room ID', style: display(20, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text("Every room has a 7-digit ID under its name. Enter it (or the room's name) to jump straight in.", style: body(12.5, color: P.muted)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(color: P.ink2, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                child: Row(children: [
                  Icon(LucideIcons.hash, size: 16, color: P.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _c,
                      autofocus: true,
                      maxLength: 40,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      style: display(17, weight: FontWeight.w700, letterSpacing: 2),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        counterText: '',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: 'e.g. 8782798',
                        hintStyle: body(14, color: P.muted.withValues(alpha: .7)),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            Opacity(
              opacity: _c.text.trim().length < 2 ? .5 : 1,
              child: GestureDetector(
                onTap: _search,
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(16)),
                  child: Text('Search', style: body(14, weight: FontWeight.w800, color: P.onGold)),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          if (_loading)
            Center(child: Padding(padding: const EdgeInsets.all(16), child: Text('Searching…', style: body(13, color: P.muted))))
          else if (_error != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
              child: Text(_error!, textAlign: TextAlign.center, style: body(13, color: P.coral)),
            )
          else if (_found.isNotEmpty)
            for (final v in _found)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                child: Row(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 56, height: 56, child: RoomCover(v))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(v.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text('${_typeLabel(v.roomType)} · ID ${publicRoomId(v.id)}', style: body(11.5, color: P.muted)),
                    ]),
                  ),
                  GestureDetector(
                    onTap: () => widget.onJoin(v),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(99)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(LucideIcons.doorOpen, size: 16, color: P.onGold),
                        const SizedBox(width: 4),
                        Text('Join', style: body(13, weight: FontWeight.w800, color: P.onGold)),
                      ]),
                    ),
                  ),
                ]),
              )
          else if (_searched != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: P.cream.withValues(alpha: .05), borderRadius: BorderRadius.circular(16)),
              child: Column(children: [
                Icon(LucideIcons.searchX, size: 24, color: P.muted),
                const SizedBox(height: 8),
                Text('No live room found for “$_searched”. It may have closed, or the number is wrong.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
              ]),
            ),
        ]),
      );
}
