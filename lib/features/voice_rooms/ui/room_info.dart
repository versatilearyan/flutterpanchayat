/// The room's profile (RoomSettings.tsx RoomInfoSheet), opened by tapping the room pill: the cover over the sheet
/// edge, Settings (owner and admins) and Share, the name, category, tier and ID, room exp, the owner and admins,
/// Online / Members, Join / Follow, Fans, Nation, Mode, Contribution, the announcement, and what owners and admins
/// can do.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/profile/data/users_api.dart' show UserProfile, getPublicProfile;
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/voice_rooms/state/room_media.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/features/voice_rooms/ui/room_settings.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_cover.dart';
import 'package:panchayat/shared/widgets/badges.dart';
import 'package:panchayat/shared/widgets/common.dart';

const _ink = Color(0xFF1F1D3A), _soft = Color(0xFFA5A3BD), _line = Color(0xFFF0EFF4);

const _permissions = [
  ('Fixed seat that never changes (Kharidari too)', true, false),
  ('Appoint and remove admins', true, false),
  ('Kick admins out of the room', true, false),
  ('Change the mode', true, true),
  ('Room settings, announcement and password', true, true),
  ('Start and end Kharidari', true, true),
  ('Kick members out of the room', true, true),
  ('Mute people and remove them from the mic', true, true),
  ('Invite people to a seat', true, true),
  ('Close and open seats', true, true),
];

const _modeLabel = {'VOICE': 'Normal', 'WATCH': 'YouTube', 'KHARIDARI': 'Kharidari'};

/// [onPeople] opens the people sheet on a tab: 0 Online, 1 Members, 2 Contribution.
Future<void> openRoomInfo(BuildContext context, RoomSession s, {RoomMediaController? media, required void Function(int tab) onPeople}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: .55),
      builder: (sheet) => _RoomInfo(s: s, media: media, outer: context, onPeople: onPeople),
    );

class _RoomInfo extends StatefulWidget {
  final RoomSession s;
  final RoomMediaController? media;
  final BuildContext outer;
  final void Function(int tab) onPeople;
  const _RoomInfo({required this.s, this.media, required this.outer, required this.onPeople});

  @override
  State<_RoomInfo> createState() => _RoomInfoState();
}

class _RoomInfoState extends State<_RoomInfo> {
  final _profiles = <String, UserProfile>{};
  RoomLevelInfo? _level;

  RoomSession get s => widget.s;

  @override
  void initState() {
    super.initState();
    RoomRelations.instance.load();
    if (!s.room.temporary) getRoomLevel(s.room.id).then((l) => mounted ? setState(() => _level = l) : null, onError: (_) {});
    for (final id in _staff()) {
      if (s.person(id) == null) getPublicProfile(id).then((p) => mounted ? setState(() => _profiles[id] = p) : null, onError: (_) {});
    }
  }

  List<String> _staff() {
    final st = s.state;
    final owner = st?.ownerId ?? s.room.ownerId ?? '';
    return [
      if (owner.isNotEmpty) owner,
      for (final id in st?.coOwners ?? const <String>[])
        if (id != owner) id,
      for (final id in st?.admins ?? const <String>[])
        if (id != owner && !(st?.coOwners.contains(id) ?? false)) id,
    ];
  }

  void _share() {
    final text = 'Join my room "${s.room.name}" on Panchayat. Room ID ${publicRoomId(s.room.id)}';
    SharePlus.instance.share(ShareParams(title: 'Panchayat', text: text)).catchError((_) {
      Clipboard.setData(ClipboardData(text: text));
      if (mounted) showToast(context, 'Room invite copied');
      return ShareResult.unavailable;
    });
  }

  Widget _round(IconData icon, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(width: 48, height: 48, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFF4F3F7)), child: Icon(icon, size: 21, color: _ink)),
      );

  Widget _chip(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: body(13, weight: FontWeight.w800, color: fg)),
      );

  Widget _count(String label, int n, Color fg, Color bg, Color ring, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16), border: Border.all(color: ring)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: body(13, weight: FontWeight.w800, color: fg)),
                  Text(fmtIn(n), style: display(18, weight: FontWeight.w800, color: fg)),
                ]),
              ),
              Icon(LucideIcons.chevronRight, size: 16, color: fg),
            ]),
          ),
        ),
      );

  Widget _pill(String label, bool done, Gradient? on, Color? onColor, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              color: done ? const Color(0xFFF2F1F6) : onColor,
              gradient: done ? null : on,
            ),
            child: Text(label, style: body(14, weight: FontWeight.w800, color: done ? const Color(0xFF6D6A7C) : Colors.white)),
          ),
        ),
      );

  Widget _row(String label, Widget value, {VoidCallback? onTap}) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _line))),
          child: Row(children: [Text(label, style: body(15, weight: FontWeight.w700, color: _soft)), const Spacer(), value]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final rel = RoomRelations.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([s, rel, ?widget.media]),
      builder: (context, _) {
        final room = s.room;
        final st = s.state;
        final joined = rel.joined.contains(room.id);
        final following = rel.followed.contains(room.id);
        final exp = _level?.exp ?? (room.exp ?? 0).toInt();
        final lv = _level?.level ?? roomLevelOf(exp);
        final floor = roomLevelTable[(lv - 1).clamp(0, roomLevelTable.length - 1)].exp;
        final next = lv < roomLevelTable.length ? roomLevelTable[lv].exp : null;
        final progress = next == null ? 1.0 : ((exp - floor) / (next - floor)).clamp(0.0, 1.0);
        final owner = st?.ownerId ?? room.ownerId ?? '';
        final myRole = s.myId == owner
            ? 'the owner'
            : (st?.coOwners.contains(s.myId) ?? false)
                ? 'a co-owner'
                : (st?.admins.contains(s.myId) ?? false)
                    ? 'an admin'
                    : joined
                        ? 'a member'
                        : 'a guest';
        final ownerPower = s.isOwner || (st?.coOwners.contains(s.myId) ?? false);
        final mode = widget.media?.mode ?? 'VOICE';
        final announcement = (room.announcement ?? '').trim();
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              margin: const EdgeInsets.only(top: 44),
              decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (s.isStaff) ...[
                        _round(LucideIcons.settings, () {
                          Navigator.pop(context);
                          openRoomSettings(widget.outer, s, media: widget.media);
                        }),
                        const SizedBox(width: 12),
                      ],
                      _round(LucideIcons.share2, _share),
                    ]),
                    const SizedBox(height: 12),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(room.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(26, weight: FontWeight.w800, color: _ink)),
                          const SizedBox(height: 4),
                          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            if ((room.category ?? '').isNotEmpty) _chip(room.category!, const Color(0xFFFFE9EA), const Color(0xFFF0505C)),
                            _chip(room.temporary ? 'Temporary' : roomTiers[(lv - 1).clamp(0, 9)], const Color(0xFFF2F1F6), _soft),
                            GestureDetector(
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: publicRoomId(room.id)));
                                showToast(context, 'Room ID copied');
                              },
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Text('ID: ${publicRoomId(room.id)} ', style: body(13.5, weight: FontWeight.w800, color: _soft)),
                                const Icon(LucideIcons.copy, size: 14, color: _soft),
                              ]),
                            ),
                          ]),
                        ]),
                      ),
                      if (!room.temporary)
                        GestureDetector(
                          onTap: () => openRoomLevel(widget.outer, roomId: room.id, exp: exp),
                          child: Transform.translate(
                            offset: const Offset(20, 0),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                              decoration: const BoxDecoration(
                                borderRadius: BorderRadius.horizontal(left: Radius.circular(16)),
                                gradient: LinearGradient(colors: [Color(0xFFEEF3FB), Color(0xFFF8F9FC)]),
                              ),
                              child: Row(children: [
                                RoomLevelBadge(level: lv, size: 44),
                                const SizedBox(width: 8),
                                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('Room exp', style: body(12, weight: FontWeight.w800, color: _ink)),
                                  Text(formatPointsShort(exp), style: body(13, weight: FontWeight.w800, color: const Color(0xFF2F8CF0))),
                                  const SizedBox(height: 2),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: SizedBox(
                                      width: 56,
                                      height: 4,
                                      child: LinearProgressIndicator(value: progress, backgroundColor: const Color(0xFFDFE3EC), color: const Color(0xFF2F8CF0)),
                                    ),
                                  ),
                                ]),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                    // Owner and admins
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onPeople(1);
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: Row(children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [
                                for (final id in _staff())
                                  Padding(
                                    padding: const EdgeInsets.only(right: 16),
                                    child: SizedBox(
                                      width: 64,
                                      child: Column(children: [
                                        Avatar(url: s.person(id)?.avatarUrl ?? _profiles[id]?.avatarUrl, size: 56),
                                        const SizedBox(height: 4),
                                        Text(
                                          id == s.myId ? 'You' : (s.person(id)?.name ?? _profiles[id]?.fullName ?? '…'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: body(13, weight: FontWeight.w800, color: const Color(0xFF2B2833)),
                                        ),
                                        const SizedBox(height: 2),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6),
                                          decoration: BoxDecoration(color: id == owner ? const Color(0xFFFFF3DC) : const Color(0xFFE5F3FF), borderRadius: BorderRadius.circular(99)),
                                          child: Text(id == owner ? 'Owner' : 'Admin', style: body(10.5, weight: FontWeight.w800, color: id == owner ? const Color(0xFFF0A92E) : const Color(0xFF2F8CF0))),
                                        ),
                                      ]),
                                    ),
                                  ),
                              ]),
                            ),
                          ),
                          const Icon(LucideIcons.chevronRight, size: 20, color: Color(0xFFC4C2CF)),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(children: [
                      _count('Online', s.present.length, const Color(0xFF24B36B), const Color(0xFFEBFAF1), const Color(0xFFBFE9CF), () {
                        Navigator.pop(context);
                        widget.onPeople(0);
                      }),
                      const SizedBox(width: 10),
                      _count('Members', room.memberCount ?? 0, const Color(0xFFF08A24), const Color(0xFFFFF3E6), const Color(0xFFFFD9AD), () {
                        Navigator.pop(context);
                        widget.onPeople(1);
                      }),
                    ]),
                    if (!s.isOwner) ...[
                      const SizedBox(height: 12),
                      Row(children: [
                        _pill(joined ? 'Joined' : 'Join', joined, const LinearGradient(colors: [Color(0xFFFFB347), Color(0xFFFF8A3D)]), null,
                            () => rel.set(room.id, member: true, on: !joined).catchError((Object e) => showToast(context, "Couldn't update. Try again."))),
                        const SizedBox(width: 10),
                        _pill(following ? 'Following' : 'Follow', following, null, P.coral,
                            () => rel.set(room.id, member: false, on: !following).catchError((Object e) => showToast(context, "Couldn't update. Try again."))),
                      ]),
                    ],
                    const SizedBox(height: 12),
                    _row('Fans', Text(fmtIn(room.fanCount ?? 0), style: body(15, weight: FontWeight.w800, color: _ink))),
                    _row('Nation', Text('India', style: body(15, weight: FontWeight.w800, color: _ink))),
                    _row('Mode', Text(_modeLabel[mode] ?? 'Normal', style: body(15, weight: FontWeight.w800, color: _ink))),
                    _row('Contribution', const Icon(LucideIcons.chevronRight, size: 16, color: Color(0xFFC4C2CF)), onTap: () {
                      Navigator.pop(context);
                      widget.onPeople(2);
                    }),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Announcement', style: body(15, weight: FontWeight.w700, color: _soft)),
                        const SizedBox(height: 4),
                        Text(announcement.isEmpty ? 'No announcement yet.' : announcement, style: body(14.5, weight: FontWeight.w600, color: const Color(0xFF2B2833))),
                      ]),
                    ),
                    const SizedBox(height: 8),
                    Text('OWNER AND ADMINS', style: body(12, weight: FontWeight.w800, color: _soft, letterSpacing: 1.4)),
                    const SizedBox(height: 8),
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFECEBF2))),
                      child: Column(children: [
                        Container(
                          color: const Color(0xFFF7F6FA),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Row(children: [
                            Expanded(child: Text('Power', style: body(11.5, weight: FontWeight.w800, color: _soft))),
                            SizedBox(width: 54, child: Text('Owner', textAlign: TextAlign.center, style: body(11.5, weight: FontWeight.w800, color: const Color(0xFFF0A92E)))),
                            SizedBox(width: 54, child: Text('Admin', textAlign: TextAlign.center, style: body(11.5, weight: FontWeight.w800, color: const Color(0xFF2F8CF0)))),
                          ]),
                        ),
                        for (final (label, o, a) in _permissions)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
                            child: Row(children: [
                              Expanded(child: Text(label, style: body(12.5, weight: FontWeight.w600, color: const Color(0xFF3A3646)))),
                              for (final yes in [o, a])
                                SizedBox(
                                  width: 54,
                                  child: Icon(yes ? LucideIcons.check : LucideIcons.lock, size: yes ? 16 : 14, color: yes ? const Color(0xFF24B36B) : const Color(0xFFC4C2CF)),
                                ),
                            ]),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'You are $myRole here.${ownerPower ? ' Tap anyone in the room to make them an admin, mute them or kick them out.' : ''} Only people who have joined and followed the room can be made admins.',
                      style: body(12, color: const Color(0xFF8D8A9C)),
                    ),
                  ]),
                ),
              ),
            ),
            // The cover sits over the sheet's top edge
            Positioned(
              left: 20,
              top: 0,
              child: Container(
                width: 92,
                height: 92,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 24, offset: Offset(0, 10), spreadRadius: -8)]),
                child: RoomCover(room),
              ),
            ),
          ]),
        );
      },
    );
  }
}
