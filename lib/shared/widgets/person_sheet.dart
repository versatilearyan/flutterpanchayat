/// Someone's card from anywhere in the app (a Moment author, a Billboard member, a Parivar leader …): photo, name,
/// ID, level and VIP from their public profile, with Message.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/features/discover/data/search_api.dart';
import 'package:panchayat/features/profile/data/users_api.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/profile/ui/user_profile_screen.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/badges.dart';
import 'package:panchayat/shared/widgets/common.dart';

/// Opens the card. Give [userId] when known, or only a 7-digit [publicId].
/// Opens their full profile page (UserProfileScreen). With only a 7-digit [publicId], finds the user first.
Future<void> showPersonSheet(BuildContext context, {String? userId, String? publicId, String? name, String? avatarUrl}) async {
  var id = userId;
  if ((id == null || id.isEmpty) && publicId != null) {
    try {
      final hits = await searchUsers(publicId);
      id = (hits.where((u) => u.publicId == publicId).firstOrNull ?? hits.firstOrNull)?.id;
    } catch (_) {}
  }
  if (!context.mounted) return;
  if (id == null || id.isEmpty) return showPersonCard(context, publicId: publicId, name: name, avatarUrl: avatarUrl);
  return openUserProfile(context, id);
}

/// The small card (used inside a voice room).
Future<void> showPersonCard(BuildContext context, {String? userId, String? publicId, String? name, String? avatarUrl}) async {
  final chat = ChatScope.read(context);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: P.surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (sheet) => ChatScope(store: chat, child: _PersonCard(userId: userId, publicId: publicId, name: name, avatarUrl: avatarUrl, outer: context)),
  );
}

class _PersonCard extends StatefulWidget {
  final String? userId, publicId, name, avatarUrl;
  final BuildContext outer;
  const _PersonCard({this.userId, this.publicId, this.name, this.avatarUrl, required this.outer});

  @override
  State<_PersonCard> createState() => _PersonCardState();
}

class _PersonCardState extends State<_PersonCard> {
  String? _userId;
  UserProfile? _p;
  String? _error;

  @override
  void initState() {
    super.initState();
    _userId = widget.userId;
    _load();
  }

  Future<void> _load() async {
    try {
      if (_userId == null && widget.publicId != null) {
        final hits = await searchUsers(widget.publicId!);
        _userId = (hits.where((u) => u.publicId == widget.publicId).firstOrNull ?? hits.firstOrNull)?.id;
        if (_userId == null) throw Exception();
      }
      final p = await getPublicProfile(_userId!);
      if (mounted) setState(() => _p = p);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't load this profile.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final name = p?.fullName ?? widget.name ?? 'Someone';
    final me = ChatScope.of(context).myId;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Avatar(url: p?.avatarUrl ?? widget.avatarUrl, size: 88, ring: (p?.vipLevel ?? 0) > 0 ? P.gold : null),
          const SizedBox(height: 10),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(22))),
            if ((p?.vipLevel ?? 0) > 0) ...[const SizedBox(width: 6), Pill(tone: PillTone.vip, children: [Text('VIP${p!.vipLevel}')])],
          ]),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (p?.publicId != null || widget.publicId != null)
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: p?.publicId ?? widget.publicId!));
                  showToast(context, 'ID copied');
                },
                child: Text('ID ${p?.publicId ?? widget.publicId}', style: body(13, weight: FontWeight.w700, color: P.muted)),
              ),
            if (p?.level != null) ...[const SizedBox(width: 10), Pill(children: [Text('Lv ${p!.level}')])],
            if (p?.charmPoints != null) ...[const SizedBox(width: 8), CharmBadge(points: p!.charmPoints!, legacy: p.charmLegacy, showCount: true)],
          ]),
          if ((p?.bio ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(p!.bio!, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: body(13.5, color: P.cream.withValues(alpha: .8))),
          ],
          if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: body(12.5, color: P.coral))],
          if (p == null && _error == null) Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold))),
          const SizedBox(height: 18),
          if (_userId != null && _userId != me)
            SizedBox(
              width: double.infinity,
              child: GoldButton('Message', expand: true, onPressed: () {
                Navigator.pop(context);
                openChatWith(widget.outer, userId: _userId, name: name, avatarUrl: p?.avatarUrl ?? widget.avatarUrl);
              }),
            ),
          if (_userId != null && _userId != me)
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                openUserProfile(widget.outer, _userId!);
              },
              child: Text('View profile', style: body(13.5, weight: FontWeight.w700, color: P.gold)),
            ),
          if (_userId != null && _userId == me) Text("That's you!", style: body(13, color: P.muted)),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: Icon(LucideIcons.x, size: 16, color: P.muted),
            label: Text('Close', style: body(13, weight: FontWeight.w700, color: P.muted)),
          ),
        ]),
      ),
    );
  }
}
