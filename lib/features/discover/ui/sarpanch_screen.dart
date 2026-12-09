/// The official Sarpanch account's page (components/sarpanch/Sarpanch.tsx SarpanchScreen): photo with the blue
/// tick, OFFICIAL / Panchayat Team chips, followers and notices, Follow and Messages, the notice board, and the
/// "Stay safe" note.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show openChatWith;
import 'package:panchayat/features/discover/data/discover_api.dart' show Notice;
import 'package:panchayat/features/social/data/social_api.dart' show addFriend, cancelFriendRequest;
import 'package:panchayat/shared/open_action.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

class SarpanchProfile {
  final String userId, name;
  final String? avatarUrl, bio, publicId, conversationId;
  final int followers;
  final bool youFollow;
  final List<Notice> notices;
  const SarpanchProfile({required this.userId, required this.name, this.avatarUrl, this.bio, this.publicId, this.conversationId, required this.followers, required this.youFollow, required this.notices});

  SarpanchProfile copy({int? followers, bool? youFollow}) => SarpanchProfile(
        userId: userId,
        name: name,
        avatarUrl: avatarUrl,
        bio: bio,
        publicId: publicId,
        conversationId: conversationId,
        followers: followers ?? this.followers,
        youFollow: youFollow ?? this.youFollow,
        notices: notices,
      );
}

Future<SarpanchProfile> getSarpanch() async {
  final d = obj(await Api.instance.call('/api/v1/sarpanch/profile', auth: true, forbiddenIsAccess: true)) ?? const {};
  return SarpanchProfile(
    userId: str(d['userId']) ?? '',
    name: str(d['name']) ?? 'Sarpanch',
    avatarUrl: str(d['avatarUrl']),
    bio: str(d['bio']),
    publicId: str(d['publicId']),
    conversationId: str(d['conversationId']),
    followers: numOf(d['followers'])?.toInt() ?? 0,
    youFollow: d['youFollow'] == true,
    notices: d['notices'] is List ? (d['notices'] as List).map(Notice.read).toList() : const [],
  );
}

String _ago(String? iso) {
  final at = iso == null ? null : DateTime.tryParse(iso);
  if (at == null) return '';
  final m = DateTime.now().difference(at).inMinutes.clamp(0, 1 << 30);
  if (m < 60) return m < 1 ? 'now' : '${m}m';
  final h = (m / 60).round();
  return h < 24 ? '${h}h' : '${(h / 24).round()}d';
}

/// The blue official tick.
class OfficialTick extends StatelessWidget {
  final double size;
  const OfficialTick({super.key, this.size = 16});
  @override
  Widget build(BuildContext context) => Icon(Icons.verified, size: size, color: const Color(0xFF3B82F6));
}

class SarpanchScreen extends StatefulWidget {
  const SarpanchScreen({super.key});

  @override
  State<SarpanchScreen> createState() => _SarpanchScreenState();
}

class _SarpanchScreenState extends State<SarpanchScreen> {
  SarpanchProfile? _p;
  String _error = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    getSarpanch().then((p) => mounted ? setState(() => _p = p) : null, onError: (e) {
      if (mounted) setState(() => _error = errOr(e, "Couldn't load Sarpanch."));
    });
  }

  Future<void> _toggleFollow() async {
    final p = _p;
    if (p == null || _busy) return;
    setState(() => _busy = true);
    try {
      final st = p.youFollow ? await cancelFriendRequest(p.userId) : await addFriend(p.userId);
      if (mounted) setState(() => _p = p.copy(youFollow: st.following, followers: (st.followers ?? 0) > 0 ? st.followers : p.followers + (st.following ? 1 : -1)));
    } catch (_) {
      /* keep as is */
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return SubPage(
      title: 'Sarpanch',
      child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        if (_error.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(24, 40, 24, 0), child: Text(_error, textAlign: TextAlign.center, style: body(13, color: P.coral))),
        if (p == null && _error.isEmpty) const Padding(padding: EdgeInsets.only(top: 64), child: Spinner()),
        if (p != null) ...[
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(28), border: Border.all(color: P.lineStrong)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Stack(clipBehavior: Clip.none, children: [
                  Container(
                    width: 80,
                    height: 80,
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: P.fg(.06), border: Border.all(color: P.cream, width: 3)),
                    child: p.avatarUrl != null ? netImage(cacheWidth: 360, p.avatarUrl!, width: 80, height: 80, fit: BoxFit.cover, errorBuilder: (_, _, _) => Text('स', style: display(30, color: P.cream))) : Text('स', style: display(30, color: P.cream)),
                  ),
                  Positioned(right: -4, bottom: -4, child: Container(padding: const EdgeInsets.all(2), decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface), child: const OfficialTick(size: 20))),
                ]),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(22, color: P.cream)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      _chip('OFFICIAL', P.cream, P.ink),
                      _chip('Panchayat Team', P.fg(.08), P.cream),
                    ]),
                    const SizedBox(height: 6),
                    Text('ID ${p.publicId ?? '—'}', style: body(12, color: P.muted).copyWith(fontFamily: 'monospace')),
                  ]),
                ),
              ]),
              if ((p.bio ?? '').isNotEmpty) ...[const SizedBox(height: 16), Text(p.bio!, style: body(13, color: P.cream.withValues(alpha: .8), height: 1.5))],
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: _stat(inr(p.followers), 'Followers')),
                const SizedBox(width: 8),
                Expanded(child: _stat('${p.notices.length}', 'Notices')),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: _button(
                    p.youFollow ? LucideIcons.userCheck : LucideIcons.userPlus,
                    p.youFollow ? 'Following' : 'Follow',
                    filled: !p.youFollow,
                    onTap: _busy ? null : _toggleFollow,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: _button(LucideIcons.messageCircle, 'Messages', onTap: () => openChatWith(context, conversationId: p.conversationId, userId: p.userId, name: p.name, avatarUrl: p.avatarUrl))),
              ]),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
            child: Row(children: [Icon(LucideIcons.bell, size: 16, color: P.cream), const SizedBox(width: 8), Text('Notice board', style: display(17, color: P.cream))]),
          ),
          if (p.notices.isEmpty)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(vertical: 20),
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16)),
              child: Text('No notices yet.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
            ),
          for (final n in p.notices)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (n.imageUrl != null)
                  ConstrainedBox(constraints: const BoxConstraints(maxHeight: 160), child: netImage(cacheWidth: 1080, n.imageUrl!, fit: BoxFit.cover, width: double.infinity, errorBuilder: (_, _, _) => const SizedBox())),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(n.title ?? 'Notice', style: body(14, weight: FontWeight.w700, color: P.cream))),
                      Text(_ago(n.at), style: body(10.5, color: P.muted)),
                    ]),
                    if ((n.body ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(n.body!, style: body(13, color: P.cream.withValues(alpha: .75)))),
                    if (n.actionLabel != null && n.actionUrl != null)
                      GestureDetector(
                        onTap: () => openAction(context, n.actionUrl),
                        child: Padding(padding: const EdgeInsets.only(top: 8), child: Text('${n.actionLabel} →', style: body(12.5, weight: FontWeight.w700, color: P.cream))),
                      ),
                  ]),
                ),
              ]),
            ),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(color: const Color(0xFF10B981).withValues(alpha: .08), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF10B981).withValues(alpha: .25))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(LucideIcons.shieldCheck, size: 20, color: Color(0xFF10B981)),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: 'Stay safe. ', style: body(12.5, weight: FontWeight.w700, color: P.cream)),
                    const TextSpan(text: 'Sarpanch never asks for your password, OTP or payment details. Only messages with the blue tick come from the Panchayat team.'),
                  ]),
                  style: body(12.5, color: P.cream.withValues(alpha: .8), height: 1.5),
                ),
              ),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _chip(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: body(10, weight: FontWeight.w800, color: fg, letterSpacing: .4)),
      );

  Widget _stat(String v, String k) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16)),
        child: Column(children: [Text(v, style: display(18, color: P.cream)), Text(k, style: body(11, color: P.muted))]),
      );

  Widget _button(IconData icon, String label, {bool filled = false, VoidCallback? onTap}) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: filled ? P.cream : P.fg(.07), borderRadius: BorderRadius.circular(99)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: filled ? P.ink : P.cream),
            const SizedBox(width: 6),
            Text(label, style: body(14, weight: FontWeight.w700, color: filled ? P.ink : P.cream)),
          ]),
        ),
      );
}
