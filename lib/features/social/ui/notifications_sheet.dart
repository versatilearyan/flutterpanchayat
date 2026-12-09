/// Notifications (components/sheets/ServerNotifications.tsx): unread messages, friend requests and accepts, and who
/// liked or commented on your Moments. New ones (since you last opened the list on this phone) are highlighted.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/features/social/data/social_api.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/person_sheet.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/shell/ui/shell.dart';
import 'package:panchayat/features/social/ui/friends_screen.dart';
import 'package:panchayat/shared/widgets/net_image.dart';
import 'package:panchayat/features/discover/ui/discover_screen.dart' show showMomentComments;

const _seenKey = 'panchayat.notify.seen.v1';

/// Everything up to now counts as seen.
Future<void> markActivitySeen() async => (await SharedPreferences.getInstance()).setInt(_seenKey, DateTime.now().millisecondsSinceEpoch);

/// How many new notifications there are (for the bell's dot).
Future<int> freshActivityCount() async {
  final seen = DateTime.fromMillisecondsSinceEpoch((await SharedPreferences.getInstance()).getInt(_seenKey) ?? 0);
  final r = await Future.wait([getMomentActivity().catchError((_) => <MomentActivity>[]), getFriendRequests().catchError((_) => FriendRequests.empty)]);
  final items = r[0] as List<MomentActivity>, fr = r[1] as FriendRequests;
  return items.where((a) => a.at.isAfter(seen)).length + fr.incoming.where((a) => a.at.isAfter(seen)).length + fr.accepted.where((a) => a.at.isAfter(seen)).length;
}

Future<void> openNotifications(BuildContext context) async {
  final setTab = TabScope.of(context).setTab;
  await openSheet<void>(
    context,
    title: 'Notifications',
    tall: true,
    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface2, P.surface, P.surface], stops: [0, .55, 1]),
    builder: (_) => _Notifications(outer: context, setTab: setTab),
  );
  await markActivitySeen();
}

String _ago(DateTime at) {
  final s = DateTime.now().difference(at).inSeconds;
  if (s < 60) return 'abhi';
  final m = (s / 60).round();
  if (m < 60) return '${m}m';
  final h = (m / 60).round();
  if (h < 24) return '${h}h';
  final d = (h / 24).round();
  const mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return d < 7 ? '${d}d' : '${at.day} ${mon[at.month - 1]}';
}

final _kind = {
  'LIKE': (LucideIcons.heart, P.coral, 'liked your Moment'),
  'COMMENT': (LucideIcons.messageCircle, Color(0xFF7B5CFF), 'commented on your Moment'),
  'REPLY': (LucideIcons.reply, Color(0xFF2FBF86), 'replied to your comment'),
};

final _hot = LinearGradient(colors: [P.maroonTop, P.surface2, P.surface]);

class _Notifications extends StatefulWidget {
  final BuildContext outer;
  final void Function(int) setTab;
  const _Notifications({required this.outer, required this.setTab});

  @override
  State<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<_Notifications> {
  List<MomentActivity>? _items;
  FriendRequests? _friends;
  DateTime _seen = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => mounted ? setState(() => _seen = DateTime.fromMillisecondsSinceEpoch(p.getInt(_seenKey) ?? 0)) : null);
    getMomentActivity().then((a) => mounted ? setState(() => _items = a) : null, onError: (_) => mounted ? setState(() => _items = []) : null);
    getFriendRequests().then((f) => mounted ? setState(() => _friends = f) : null, onError: (_) {});
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final unread = ChatScope.of(widget.outer).unread;
    final incoming = _friends?.incoming ?? const <FriendCard>[];
    final accepted = _friends?.accepted ?? const <FriendCard>[];
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      _card(
        hot: unread > 0,
        onTap: () {
          _close();
          widget.setTab(2);
        },
        lead: Stack(clipBehavior: Clip.none, children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(shape: BoxShape.circle, gradient: _goldGrad), child: Icon(LucideIcons.messageCircle, size: 20, color: P.onGold)),
          if (unread > 0)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.surface2, width: 2)),
                child: Text(unread > 99 ? '99+' : '$unread', style: body(10.5, weight: FontWeight.w900, color: Colors.white)),
              ),
            ),
        ]),
        title: unread > 0 ? '$unread naye message${unread == 1 ? '' : 's'}' : 'Messages',
        sub: unread > 0 ? 'Tap karke Chat kholo' : 'Sab padh liye ✓',
      ),
      const SizedBox(height: 10),
      _card(
        hot: incoming.isNotEmpty,
        onTap: () {
          _close();
          pushPage(widget.outer, const FriendsScreen(initialTab: 'requests'));
        },
        lead: incoming.isEmpty
            ? Container(width: 44, height: 44, decoration: BoxDecoration(shape: BoxShape.circle, gradient: _goldGrad), child: Icon(LucideIcons.userPlus, size: 20, color: P.onGold))
            : SizedBox(
                width: 44,
                height: 44,
                child: Stack(children: [
                  for (final (i, p) in incoming.take(2).indexed) Positioned(left: i * 14.0, top: i * 10.0, child: Avatar(url: p.avatarUrl, size: 34)),
                ]),
              ),
        title: incoming.isNotEmpty ? '${incoming.length} friend request${incoming.length == 1 ? '' : 's'}' : 'Friend requests',
        sub: incoming.isEmpty
            ? 'Koi nayi request nahi'
            : incoming.length > 1
                ? '${incoming.first.name} aur ${incoming.length - 1} log aapke friend banna chahte hain'
                : '${incoming.first.name} aapka friend banna chahta hai',
        dot: incoming.any((p) => p.at.isAfter(_seen)),
      ),
      for (final p in accepted.take(5))
        _line(
          isNew: p.at.isAfter(_seen),
          onTap: () {
            _close();
            showPersonSheet(widget.outer, userId: p.userId, name: p.name, avatarUrl: p.avatarUrl);
          },
          avatar: p.avatarUrl,
          badge: (LucideIcons.userCheck, const Color(0xFF3DDC97)),
          name: p.name,
          line: 'accepted your friend request 🤝',
          at: p.at,
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 4),
        child: Text('MOMENTS', style: body(11, weight: FontWeight.w700, color: P.gold.withValues(alpha: .8), letterSpacing: 1.8)),
      ),
      if (_items == null)
        for (var i = 0; i < 3; i++) const Padding(padding: EdgeInsets.only(bottom: 8), child: Skeleton(height: 56))
      else if (_items!.isEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
          decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.fg(.1))),
          child: Column(children: [
            Icon(LucideIcons.bell, size: 32, color: P.gold.withValues(alpha: .6)),
            const SizedBox(height: 8),
            Text('Abhi koi notification nahi', style: body(13, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8))),
            const SizedBox(height: 2),
            Text('Jab koi aapke Moment ko like ya comment karega, yahan dikhega.', textAlign: TextAlign.center, style: body(11.5, color: P.muted)),
          ]),
        )
      else
        for (final a in _items!)
          _line(
            isNew: a.at.isAfter(_seen),
            onTap: () {
              _close();
              widget.setTab(3);
              // Straight into that Moment's comments (a like or comment is on your Moment; a reply is on someone's)
              if (a.momentId.isNotEmpty) unawaited(showMomentComments(widget.outer, a.momentId, mine: a.kind != 'REPLY'));
            },
            avatar: a.avatarUrl,
            badge: (_kind[a.kind]!.$1, _kind[a.kind]!.$2),
            name: a.name,
            line: _kind[a.kind]!.$3,
            text: a.text,
            at: a.at,
            thumb: a.thumb != null && a.thumbType != 'VIDEO'
                ? ClipRRect(borderRadius: BorderRadius.circular(12), child: netImage(cacheWidth: 360, a.thumb!, width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox(width: 48)))
                : a.thumb != null
                    ? Container(width: 48, height: 48, decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(12)), child: const Icon(LucideIcons.play, size: 16))
                    : a.momentBody != null
                        ? Container(
                            width: 48,
                            height: 48,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(12), border: Border.all(color: P.gold.withValues(alpha: .2))),
                            child: Text(a.momentBody!, maxLines: 3, overflow: TextOverflow.ellipsis, style: body(8.5, color: P.cream.withValues(alpha: .7), height: 1.15)),
                          )
                        : null,
          ),
    ]);
  }

  Widget _card({required bool hot, required VoidCallback onTap, required Widget lead, required String title, required String sub, bool dot = false}) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: hot ? _hot : null,
            color: hot ? null : P.fg(.04),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: hot ? P.gold.withValues(alpha: .35) : P.fg(.1)),
          ),
          child: Row(children: [
            lead,
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: display(15)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, color: P.cream.withValues(alpha: .6))),
              ]),
            ),
            if (dot) Container(width: 8, height: 8, margin: const EdgeInsets.only(right: 6), decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle)),
            Icon(LucideIcons.chevronRight, size: 20, color: P.cream.withValues(alpha: .4)),
          ]),
        ),
      );

  Widget _line({required bool isNew, required VoidCallback onTap, String? avatar, required (IconData, Color) badge, required String name, required String line, String? text, required DateTime at, Widget? thumb}) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: isNew ? P.gold.withValues(alpha: .09) : null,
            borderRadius: BorderRadius.circular(16),
            border: isNew ? Border.all(color: P.gold.withValues(alpha: .25)) : null,
          ),
          child: Row(children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.gold.withValues(alpha: .3), width: 2)),
                child: Avatar(url: avatar, size: 40),
              ),
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(color: badge.$2, shape: BoxShape.circle, border: Border.all(color: P.ink2, width: 2)),
                  child: Icon(badge.$1, size: 11, color: Colors.white),
                ),
              ),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [
                  TextSpan(text: name, style: body(13.5, weight: FontWeight.w800)),
                  TextSpan(text: ' $line', style: body(13.5, color: P.cream.withValues(alpha: .75))),
                ])),
                if (text != null) Text('“$text”', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, color: P.cream.withValues(alpha: .6))),
                Text(_ago(at), style: body(11, color: P.muted)),
              ]),
            ),
            if (thumb != null) ...[const SizedBox(width: 8), thumb],
            if (isNew) Container(width: 8, height: 8, margin: const EdgeInsets.only(left: 8), decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle)),
          ]),
        ),
      );
}

final _goldGrad = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]);
