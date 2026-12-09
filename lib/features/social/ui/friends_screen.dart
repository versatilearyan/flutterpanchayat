/// Friends (components/social/FriendsPanel.tsx inside the web's FriendsScreen): Friends (with online status, the
/// room they're in and Join), Activity, Requests (Accept / ×, Cancel) and Find People (Add friend).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/shared/widgets/vip_name.dart';
import 'package:panchayat/features/discover/data/search_api.dart';
import 'package:panchayat/features/social/data/social_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/person_sheet.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart';

String friendAgo(DateTime t) {
  final s = DateTime.now().difference(t).inSeconds;
  if (s < 60) return 'just now';
  if (s < 3600) return '${s ~/ 60}m ago';
  if (s < 86400) return '${s ~/ 3600}h ago';
  return '${s ~/ 86400}d ago';
}

final _goldBtn = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]);

class FriendsScreen extends StatefulWidget {
  final String initialTab;
  const FriendsScreen({super.key, this.initialTab = 'friends'});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  late String _tab = widget.initialTab;
  FriendRequests? _reqs;
  FriendList? _friends;
  List<FriendActivity>? _activity;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadReqs();
    _load();
  }

  void _loadReqs() => getFriendRequests().then((r) => mounted ? setState(() => _reqs = r) : null, onError: (_) => mounted ? setState(() => _reqs ??= FriendRequests.empty) : null);

  Future<void> _load() async {
    if (_tab == 'requests' || _tab == 'find') return;
    setState(() => (_loading = true, _error = null));
    try {
      if (_tab == 'activity') {
        final a = await getFriendActivity();
        if (mounted) setState(() => _activity = a);
      } else {
        final f = await getFriends();
        if (mounted) setState(() => _friends = f);
      }
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setTab(String t) {
    setState(() => _tab = t);
    if (t == 'requests') _loadReqs();
    _load();
  }

  void _profile(String userId, String name, String? avatar) => showPersonSheet(context, userId: userId, name: name, avatarUrl: avatar);

  Future<void> _join(FriendCard p) async {
    try {
      final v = await getRoomById(p.room!.roomId);
      if (mounted) openRoom(context, v);
    } catch (_) {
      if (mounted) showToast(context, "That room isn't open any more.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final reqCount = _reqs?.incomingCount ?? 0;
    final tabs = [('friends', 'Friends', 0), ('requests', 'Requests', reqCount), ('find', 'Find People', 0)];
    bool on(String k) => k == 'friends' ? _tab == 'friends' || _tab == 'activity' : _tab == k;
    return Scaffold(
      backgroundColor: P.ink2,
      body: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [P.maroonTop, P.surface2, P.ink2], stops: [0, .42, 1]),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .3), border: Border.all(color: P.gold.withValues(alpha: .25))),
                    child: Icon(LucideIcons.chevronLeft, size: 24, color: P.cream),
                  ),
                ),
                const SizedBox(width: 12),
                ShaderMask(
                  shaderCallback: (r) => LinearGradient(colors: [P.cream, P.cream.withValues(alpha: .72)]).createShader(r),
                  child: Text('Friends', style: display(24, color: Colors.white)),
                ),
              ]),
            ),
            Container(
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: P.gold.withValues(alpha: .15)))),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(children: [
                for (final (k, label, badge) in tabs)
                  GestureDetector(
                    onTap: () => _setTab(k),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 20),
                      child: Column(children: [
                        Row(children: [
                          Text(label, style: display(16, color: on(k) ? P.cream : P.cream.withValues(alpha: .45))),
                          if (badge > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              constraints: const BoxConstraints(minWidth: 20),
                              height: 20,
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
                              child: Text(badge > 99 ? '99+' : '$badge', style: body(11, weight: FontWeight.w900, color: Colors.white)),
                            ),
                          ],
                        ]),
                        const SizedBox(height: 8),
                        Container(
                          height: 3,
                          width: 60,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: on(k) ? LinearGradient(colors: [P.goldLight, P.coral]) : null),
                        ),
                      ]),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: switch (_tab) {
                'requests' => _RequestsTab(reqs: _reqs, reload: _loadReqs, open: _profile),
                'find' => _FindTab(open: _profile),
                _ => _friendsTab(),
              },
            ),
          ]),
        ),
      ),
    );
  }

  Widget _friendsTab() {
    final list = _friends;
    return RefreshIndicator(
      color: P.gold,
      onRefresh: _load,
      child: ListView(padding: EdgeInsets.only(top: 12, bottom: 24 + MediaQuery.paddingOf(context).bottom), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            GestureDetector(
              onTap: () => _setTab('activity'),
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: _tab == 'activity' ? P.gold.withValues(alpha: .2) : P.surface,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: _tab == 'activity' ? P.gold.withValues(alpha: .5) : P.line),
                ),
                child: Row(children: [
                  Icon(LucideIcons.heart, size: 14, color: _tab == 'activity' ? P.gold : P.cream.withValues(alpha: .8)),
                  const SizedBox(width: 6),
                  Text('Activity', style: body(12.5, weight: FontWeight.w700, color: _tab == 'activity' ? P.gold : P.cream.withValues(alpha: .8))),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            if (_tab == 'friends' && list != null) Text('${list.onlineCount} online', style: body(12, color: P.muted)),
            const Spacer(),
            GestureDetector(
              onTap: _load,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface, border: Border.all(color: P.line)),
                child: _loading ? Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)) : Icon(LucideIcons.refreshCw, size: 16, color: P.cream.withValues(alpha: .7)),
              ),
            ),
          ]),
        ),
        if (_error != null)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
            child: Text(_error!, textAlign: TextAlign.center, style: body(13, color: P.coral)),
          ),
        const SizedBox(height: 8),
        if (_tab == 'activity') ...[
          if (_activity != null && _activity!.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Text('Nothing new from your friends yet.', textAlign: TextAlign.center, style: body(13, color: P.muted))),
          for (final a in _activity ?? const <FriendActivity>[])
            ListTile(
              onTap: () => _profile(a.userId, a.name, a.avatarUrl),
              leading: Avatar(url: a.avatarUrl, size: 40),
              title: Text.rich(TextSpan(children: [TextSpan(text: a.name, style: body(13.5, weight: FontWeight.w800)), TextSpan(text: ' ${_activityText(a)}', style: body(13.5))]), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(friendAgo(a.at), style: body(11, color: P.muted)),
              trailing: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(shape: BoxShape.circle, color: P.cream.withValues(alpha: .06)),
                child: Icon(switch (a.type) { 'MOMENT' => LucideIcons.camera, 'CP' => LucideIcons.heart, 'GIFT' => LucideIcons.gift, _ => LucideIcons.doorOpen }, size: 16, color: P.cream.withValues(alpha: .7)),
              ),
            ),
        ] else ...[
          if (list != null && list.people.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Column(children: [
                Text('Abhi koi friend nahi. Kisi ko friend request bhejo; woh accept kare toh aap friends.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
                const SizedBox(height: 16),
                GestureDetector(
                  onTap: () => _setTab('find'),
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(gradient: _goldBtn, borderRadius: BorderRadius.circular(99)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(LucideIcons.userPlus, size: 16, color: P.onGold), const SizedBox(width: 6), Text('Find people', style: body(13, weight: FontWeight.w800, color: P.onGold))]),
                  ),
                ),
              ]),
            ),
          if (list == null && _loading)
            for (var i = 0; i < 3; i++) const Padding(padding: EdgeInsets.fromLTRB(20, 6, 20, 6), child: Skeleton(height: 46)),
          for (final p in list?.people ?? const <FriendCard>[])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => _profile(p.userId, p.name, p.avatarUrl),
                    behavior: HitTestBehavior.opaque,
                    child: Row(children: [
                      _OnlineAvatar(url: p.avatarUrl, online: p.online, size: 46),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600)),
                          if (p.room != null)
                            Row(children: [
                              Icon(p.room!.game != null ? LucideIcons.gamepad2 : LucideIcons.doorOpen, size: 14, color: P.speak),
                              const SizedBox(width: 4),
                              Expanded(child: Text(p.room!.game != null ? 'Playing ${p.room!.game} in ${p.room!.name}' : 'In ${p.room!.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, color: P.speak))),
                            ])
                          else
                            Text(p.online ? 'Online' : p.lastSeenAt != null ? 'Last seen ${friendAgo(p.lastSeenAt!)}' : 'Offline', style: body(11.5, color: P.muted)),
                        ]),
                      ),
                    ]),
                  ),
                ),
                if (p.room != null)
                  GestureDetector(
                    onTap: () => _join(p),
                    child: Container(
                      height: 32,
                      margin: const EdgeInsets.only(left: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(gradient: LinearGradient(colors: [P.coral, Color(0xFFFF9A6B)]), borderRadius: BorderRadius.circular(99)),
                      child: Text('Join', style: body(12, weight: FontWeight.w700, color: Colors.white)),
                    ),
                  ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => openChatWith(context, userId: p.userId, name: p.name, avatarUrl: p.avatarUrl),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: P.cream.withValues(alpha: .08)),
                    child: Icon(LucideIcons.messageCircle, size: 16, color: P.cream),
                  ),
                ),
              ]),
            ),
        ],
      ]),
    );
  }
}

String _activityText(FriendActivity a) => switch (a.type) {
      'MOMENT' => a.detail != null ? 'posted a Moment: “${a.detail}”' : 'posted a new Moment',
      'CP' => a.detail != null ? 'became a CP with ${a.detail} 💍' : 'found a CP 💍',
      'GIFT' => () {
          final parts = (a.detail ?? '').split('|');
          final to = parts.first, count = parts.length > 1 ? parts[1] : '';
          return 'sent ${count.isNotEmpty && count != '1' ? '$count× ' : ''}a gift${to.isNotEmpty ? ' to $to' : ''} 🎁';
        }(),
      _ => a.detail != null ? 'is in ${a.detail}' : 'joined a room',
    };

class _OnlineAvatar extends StatelessWidget {
  final String? url;
  final bool online;
  final double size;
  const _OnlineAvatar({this.url, required this.online, required this.size});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(children: [
          Avatar(url: url, size: size),
          if (online)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(width: 14, height: 14, decoration: BoxDecoration(color: P.speak, shape: BoxShape.circle, border: Border.all(color: P.ink2, width: 2))),
            ),
        ]),
      );
}

class _PersonRow extends StatelessWidget {
  final FriendCard p;
  final String sub;
  final VoidCallback onOpen;
  final List<Widget> actions;
  const _PersonRow({required this.p, required this.sub, required this.onOpen, required this.actions});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.surface2.withValues(alpha: .95), P.surface.withValues(alpha: .95)]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: P.gold.withValues(alpha: .15)),
        ),
        child: Row(children: [
          Expanded(
            child: GestureDetector(
              onTap: onOpen,
              behavior: HitTestBehavior.opaque,
              child: Row(children: [
                _OnlineAvatar(url: p.avatarUrl, online: p.online, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w800)),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, color: P.muted)),
                  ]),
                ),
              ]),
            ),
          ),
          ...actions,
        ]),
      );
}

class _RequestsTab extends StatefulWidget {
  final FriendRequests? reqs;
  final VoidCallback reload;
  final void Function(String, String, String?) open;
  const _RequestsTab({required this.reqs, required this.reload, required this.open});

  @override
  State<_RequestsTab> createState() => _RequestsTabState();
}

class _RequestsTabState extends State<_RequestsTab> {
  String? _busy;

  Future<void> _act(String uid, Future<Object?> Function() f, String ok) async {
    setState(() => _busy = uid);
    try {
      await f();
      if (mounted) showToast(context, ok);
      widget.reload();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reqs;
    if (r == null) {
      return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 0), children: [for (var i = 0; i < 3; i++) const Padding(padding: EdgeInsets.only(bottom: 8), child: Skeleton(height: 78))]);
    }
    return ListView(padding: EdgeInsets.fromLTRB(20, 16, 20, 32 + MediaQuery.paddingOf(context).bottom), children: [
      Text.rich(TextSpan(children: [TextSpan(text: 'Requests ', style: display(17)), TextSpan(text: '(${r.incoming.length})', style: body(13, color: P.muted))])),
      if (r.incoming.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text('Abhi koi nayi request nahi.', style: body(13, color: P.muted))),
      const SizedBox(height: 8),
      for (final p in r.incoming)
        _PersonRow(p: p, sub: 'wants to be friends · ${friendAgo(p.at)}', onOpen: () => widget.open(p.userId, p.name, p.avatarUrl), actions: [
          GestureDetector(
            onTap: _busy == p.userId ? null : () => _act(p.userId, () => addFriend(p.userId), "You're friends now 🤝"),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(gradient: _goldBtn, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [Icon(LucideIcons.check, size: 16, color: P.onGold), const SizedBox(width: 4), Text('Accept', style: body(13, weight: FontWeight.w800, color: P.onGold))]),
            ),
          ),
          IconButton(onPressed: _busy == p.userId ? null : () => _act(p.userId, () => declineFriend(p.userId), 'Request removed'), icon: Icon(LucideIcons.x, size: 20, color: P.cream.withValues(alpha: .6))),
        ]),
      if (r.sent.isNotEmpty) ...[
        const SizedBox(height: 24),
        Text('Sent', style: display(17)),
        const SizedBox(height: 8),
        for (final p in r.sent)
          _PersonRow(p: p, sub: 'waiting for an answer', onOpen: () => widget.open(p.userId, p.name, p.avatarUrl), actions: [
            GestureDetector(
              onTap: _busy == p.userId ? null : () => _act(p.userId, () => cancelFriendRequest(p.userId), 'Request cancelled'),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(12), border: Border.all(color: P.gold.withValues(alpha: .25))),
                child: Text('Cancel', style: body(13, weight: FontWeight.w700)),
              ),
            ),
          ]),
      ],
    ]);
  }
}

class _FindTab extends StatefulWidget {
  final void Function(String, String, String?) open;
  const _FindTab({required this.open});

  @override
  State<_FindTab> createState() => _FindTabState();
}

class _FindTabState extends State<_FindTab> {
  final _q = TextEditingController();
  Timer? _t;
  List<FoundUser>? _found;

  @override
  void dispose() {
    _t?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _t?.cancel();
    if (v.trim().length < 2) return setState(() => _found = null);
    _t = Timer(const Duration(milliseconds: 300), () async {
      try {
        final r = await searchUsers(v.trim());
        if (mounted && _q.text == v) setState(() => _found = r);
      } catch (_) {
        if (mounted) setState(() => _found = []);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListView(padding: EdgeInsets.fromLTRB(20, 16, 20, 32 + MediaQuery.paddingOf(context).bottom), children: [
        TextField(
          controller: _q,
          onChanged: _changed,
          style: body(15),
          decoration: InputDecoration(
            hintText: 'Name ya ID likho',
            prefixIcon: Icon(LucideIcons.search, size: 18, color: P.muted),
            filled: true,
            fillColor: P.fg(.06),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.fg(.1))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.fg(.1))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.gold.withValues(alpha: .6))),
          ),
        ),
        if (_found == null) Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text('Naam ya ID se dhoondho aur friend request bhejo.', textAlign: TextAlign.center, style: body(13, color: P.muted))),
        if (_found != null && _found!.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text('Koi nahi mila.', textAlign: TextAlign.center, style: body(13, color: P.muted))),
        const SizedBox(height: 12),
        for (final u in _found ?? const <FoundUser>[])
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.fg(.07))),
            child: Row(children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => widget.open(u.id, u.name, u.avatarUrl),
                  behavior: HitTestBehavior.opaque,
                  child: Row(children: [
                    Avatar(url: u.avatarUrl, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        VipName(vip: u.vipLevel, child: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w800, color: vipNameColor(u.vipLevel)))),
                        Text('ID ${u.publicId}', style: body(12, color: P.muted)),
                      ]),
                    ),
                  ]),
                ),
              ),
              FriendButton(userId: u.id),
            ]),
          ),
      ]);
}

/// Add friend → Requested (tap to cancel) → they Accept → Friends ✓ (tap twice to unfriend); they asked you: Accept / ×.
class FriendButton extends StatefulWidget {
  final String userId;
  final bool light;
  const FriendButton({super.key, required this.userId, this.light = false});

  @override
  State<FriendButton> createState() => _FriendButtonState();
}

class _FriendButtonState extends State<FriendButton> {
  FollowStatus? _st;
  bool _busy = false, _confirm = false;

  @override
  void initState() {
    super.initState();
    friendStatus(widget.userId).then((s) => mounted ? setState(() => _st = s) : null, onError: (_) {});
  }

  Future<void> _run(Future<FollowStatus> Function() f, String Function(FollowStatus) done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final s = await f();
      if (!mounted) return;
      setState(() => _st = s);
      showToast(context, done(s));
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _btn(String label, IconData icon, {Gradient? gradient, Color? color, Color? text, VoidCallback? onTap}) => GestureDetector(
        onTap: _busy ? null : onTap,
        child: Opacity(
          opacity: _busy ? .6 : 1,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(gradient: gradient, color: color, borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 16, color: text ?? P.cream), const SizedBox(width: 6), Text(label, style: body(13, weight: FontWeight.w700, color: text))]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final st = _st;
    final soft = widget.light ? const Color(0xFFF1EDF4) : P.fg(.1);
    final softText = widget.light ? const Color(0xFF3A3340) : P.cream;
    final id = widget.userId;
    if (st == null) return Container(width: 100, height: 40, decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(99)));
    return switch (st.state) {
      'incoming' => Row(mainAxisSize: MainAxisSize.min, children: [
          _btn('Accept', LucideIcons.check, gradient: _goldBtn, text: P.onGold, onTap: () => _run(() => addFriend(id), (_) => "You're friends now 🤝")),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: _busy ? null : () => _run(() => declineFriend(id), (_) => 'Request removed'),
            child: Container(width: 40, height: 40, decoration: BoxDecoration(color: soft, shape: BoxShape.circle), child: Icon(LucideIcons.x, size: 16, color: softText)),
          ),
        ]),
      'sent' => _btn('Requested', LucideIcons.clock, color: soft, text: softText, onTap: () => _run(() => cancelFriendRequest(id), (_) => 'Request cancelled')),
      'friends' => _confirm
          ? _btn('Unfriend?', LucideIcons.x, color: const Color(0xFFE2404A), text: Colors.white, onTap: () {
              setState(() => _confirm = false);
              _run(() => unfriend(id), (_) => 'Removed from friends');
            })
          : _btn('Friends', LucideIcons.userCheck,
              color: widget.light ? const Color(0xFFEAF8F0) : const Color(0xFF3DDC97).withValues(alpha: .15),
              text: widget.light ? const Color(0xFF178A52) : const Color(0xFF3DDC97),
              onTap: () => setState(() => _confirm = true)),
      _ => _btn('Add friend', LucideIcons.userPlus, gradient: _goldBtn, text: P.onGold, onTap: () => _run(() => addFriend(id), (s) => s.friends ? "You're friends now 🤝" : 'Friend request sent')),
    };
  }
}
