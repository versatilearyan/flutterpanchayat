/// Room and game invites in chats (the web's lib/api/invites.ts and components/social/Invites.tsx):
///   POST /api/v1/chat/conversations/{id}/invites  { kind: ROOM|GAME, roomId?, gameId? } or { kind: TABLE, game, code }
/// An invite arrives as a chat message starting with [inviteMark] + JSON, and shows as a card with Join.
/// The invite sheet lists your chats (people and groups) and friends, online first.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show ChatScope, showToast;
import 'package:panchayat/features/games/data/rmcs_api.dart' show rmcsJoinTable, rmcsTableKey;
import 'package:panchayat/features/games/gaddar/gaddar_api.dart' show GaddarTables;
import 'package:panchayat/features/games/gaddar/gaddar_screen.dart' show GaddarScreen;
import 'package:panchayat/features/games/spy/spy_api.dart' show SpyApi, SpyRoom, spyErr;
import 'package:panchayat/features/games/spy/spy_home.dart' show SpyScreen;
import 'package:panchayat/features/games/spy/spy_parts.dart' show askPin;
import 'package:panchayat/features/games/ui/jackaroo_screen.dart' show JackarooScreen;
import 'package:panchayat/features/games/ui/ludo_screen.dart' show LudoScreen;
import 'package:panchayat/features/games/ui/rmcs_screen.dart' show RmcsTableScreen;
import 'package:panchayat/features/social/data/social_api.dart' show FriendCard, getFriends;
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart' show getRoomById;
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

const inviteMark = '::invite::';

class ChatInvite {
  /// ROOM | GAME | TABLE (a game with no voice room: Gaon ka Gaddaar, Raja Mantri Chor Sipahi, Spy in the Village).
  final String kind;
  final String roomId, roomName;
  final String? roomCode, coverUrl, invite, game, gameId, gameCode, status, byUserId;
  final bool private;
  final int? players;
  final DateTime? expiresAt;
  const ChatInvite({
    required this.kind,
    required this.roomId,
    required this.roomName,
    this.roomCode,
    this.coverUrl,
    this.private = false,
    this.invite,
    this.game,
    this.gameId,
    this.gameCode,
    this.status,
    this.players,
    this.byUserId,
    this.expiresAt,
  });

  bool get expired => expiresAt != null && expiresAt!.isBefore(DateTime.now());
}

/// The invite inside a chat message, or null for a normal message.
ChatInvite? parseInvite(String? text) {
  if (text == null || !text.startsWith(inviteMark)) return null;
  try {
    final d = jsonDecode(text.substring(inviteMark.length));
    if (d is! Map) return null;
    String? s(dynamic v) => v == null ? null : '$v';
    final kind = d['kind'];
    if ((kind != 'ROOM' && kind != 'GAME' && kind != 'TABLE') || (kind != 'TABLE' && (d['roomId'] == null || '${d['roomId']}'.isEmpty))) return null;
    return ChatInvite(
      kind: kind as String,
      roomId: d['roomId'] != null ? '${d['roomId']}' : '',
      roomName: s(d['roomName']) ?? 'A room',
      roomCode: s(d['roomCode']),
      coverUrl: s(d['coverUrl']),
      private: d['private'] == true,
      invite: s(d['invite']),
      game: s(d['game']),
      gameId: s(d['gameId']),
      gameCode: s(d['gameCode']),
      status: s(d['status']),
      players: d['players'] is num ? (d['players'] as num).toInt() : null,
      byUserId: s(d['byUserId']),
      expiresAt: d['expiresAt'] is String ? DateTime.tryParse(d['expiresAt'] as String) : null,
    );
  } catch (_) {
    return null;
  }
}

/// A chat line for an invite (inbox previews).
String? invitePreview(String? text) {
  final i = parseInvite(text);
  return i == null ? text : (i.kind == 'ROOM' ? '🎙 Room invite' : '🎮 Game invite');
}

String _conv(String id) => '/api/v1/chat/conversations/${Uri.encodeComponent(id)}/invites';

Future<void> sendInvite(String conversationId, String kind, {String? roomId, String? gameId}) => Api.instance.call(_conv(conversationId), method: 'POST', auth: true, forbiddenIsAccess: true, body: {
      'kind': kind,
      if (roomId != null) 'roomId': int.tryParse(roomId) ?? roomId,
      if (gameId != null) 'gameId': int.tryParse(gameId) ?? gameId,
    });

/// Invite to a table that has no voice room: it arrives in the chat as a card with the code and Join.
Future<void> sendTableInvite(String conversationId, String game, String code) =>
    Api.instance.call(_conv(conversationId), method: 'POST', auth: true, forbiddenIsAccess: true, body: {'kind': 'TABLE', 'game': game, 'code': code});

String _err(Object e, String f) => e is ApiError && e.message.isNotEmpty ? e.message : f;

/* ---------------- joining from an invite ---------------- */

/// Join a room from an invite (a password room lets you in with the invite), then, for a game, open the table.
Future<void> joinFromInvite(BuildContext context, String roomId, {String? invite, String? gameId, String? game}) async {
  try {
    final cur = RoomSession.current.value;
    if (cur == null || cur.room.id != roomId) {
      final room = await getRoomById(roomId);
      if (!context.mounted) return;
      await openRoom(context, room, invite: invite);
    } else {
      await openRoom(context, cur.room);
    }
    if (gameId != null && context.mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (context.mounted) pushPage(context, game == 'JACKAROO' ? JackarooScreen(roomId: roomId) : LudoScreen(roomId: roomId));
    }
  } catch (e) {
    if (context.mounted) showToast(context, _err(e, "That room isn't open any more."));
  }
}

/// Join a table that has no voice room, from an invite card's code.
Future<void> joinTable(BuildContext context, String? game, String code, {String? pass}) async {
  try {
    if (game == 'SPY') {
      // The room is found by its code; a locked room asks for the password inside the game
      SpyRoom r;
      try {
        r = await SpyApi.join(code: code, password: pass);
      } catch (e) {
        if (spyErr(e) != 'PASSWORD' || !context.mounted) rethrow;
        final pin = await askPin(context);
        if (pin == null || !context.mounted) return;
        r = await SpyApi.join(code: code, password: pin);
      }
      if (context.mounted) Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => SpyScreen(roomId: r.id)));
      return;
    }
    if (game == 'RMCS') {
      final t = await rmcsJoinTable(code);
      if (context.mounted && t.roomId.isNotEmpty) {
        Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => RmcsTableScreen(roomKey: rmcsTableKey(t.roomId))));
      }
    } else {
      final b = await GaddarTables.join(code);
      final id = b.state.table?.id;
      if (context.mounted && id != null) {
        Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => GaddarScreen(table: id)));
      }
    }
  } catch (e) {
    if (context.mounted) showToast(context, _err(e, 'That table is closed.'));
  }
}

/* ---------------- the cards ---------------- */

/// An invite in a chat: the room (or game, or table) with a Join button.
class InviteCard extends StatefulWidget {
  final ChatInvite inv;
  final bool mine;
  const InviteCard({super.key, required this.inv, required this.mine});
  @override
  State<InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends State<InviteCard> {
  bool busy = false;

  Future<void> _go(Future<void> Function() f) async {
    setState(() => busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _tag(String s, {Color color = Colors.white}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .5)),
        child: Text(s, style: body(10.5, weight: FontWeight.w800, color: color)),
      );

  Widget _sentLine(Color c) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('You sent this invite', textAlign: TextAlign.center, style: body(11, color: c)),
      );

  Widget _button(String text, Gradient g, Color fg, {Color? shadow, required VoidCallback? onTap, double h = 40, bool upper = false}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              height: h,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: g, boxShadow: shadow == null ? null : [BoxShadow(color: shadow, offset: const Offset(0, 3))]),
              child: Text(upper ? text.toUpperCase() : text, style: body(13.5, weight: FontWeight.w900, color: fg)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final inv = widget.inv;
    if (inv.kind == 'TABLE') return inv.game == 'SPY' ? _spy(inv) : _table(inv);
    final game = inv.kind == 'GAME';
    final mine = widget.mine;
    final cream = const Color(0xFFF7EBDD);
    final gameName = inv.game == 'JACKAROO' ? 'Jackaroo' : inv.game == 'LUDO' ? 'Ludo' : (inv.game ?? 'Game');
    return Container(
      width: 240,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: mine ? Colors.white.withValues(alpha: .15) : null,
        gradient: mine ? null : const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A2238), Color(0xFF1A1624)]),
        border: Border.all(color: Colors.white.withValues(alpha: mine ? .25 : .1)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 86,
          child: Stack(fit: StackFit.expand, children: [
            if (inv.coverUrl != null)
              netImage(inv.coverUrl!, fit: BoxFit.cover, cacheWidth: 500, errorBuilder: (_, _, _) => const SizedBox.shrink())
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: game ? const [Color(0xFF7B5CFF), Color(0xFFFF7FA8)] : const [Color(0xFFF4515B), Color(0xFFFFB347)]),
                ),
              ),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xB3000000), Colors.transparent]))),
            Positioned(left: 8, top: 8, child: _tag(game ? '🎮 GAME INVITE' : '🎙 ROOM INVITE')),
            if (inv.private)
              Positioned(
                right: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .5)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(LucideIcons.lock, size: 12, color: Colors.white),
                    const SizedBox(width: 2),
                    Text('Private', style: body(10.5, weight: FontWeight.w700, color: Colors.white)),
                  ]),
                ),
              ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 6,
              child: Text(game ? '$gameName in ${inv.roomName}' : inv.roomName, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(15, weight: FontWeight.w800, color: Colors.white)),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: game ? 'Table code ' : 'Room ID '),
                TextSpan(text: game ? inv.gameCode : inv.roomCode, style: TextStyle(fontFamily: game ? 'monospace' : null, fontWeight: FontWeight.w700, color: const Color(0xFFE7BC72))),
                TextSpan(text: game ? (inv.players != null ? ' · ${inv.players}/4 seated' : '') : (inv.private ? ' · this invite lets you in' : '')),
              ]),
              style: body(11.5, color: cream.withValues(alpha: .75)),
            ),
            if (mine)
              _sentLine(cream.withValues(alpha: .55))
            else
              _button(
                inv.expired ? 'Invite expired' : busy ? 'Joining…' : game ? 'Join game' : 'Join room',
                const LinearGradient(colors: [Color(0xFFF4515B), Color(0xFFE7BC72)]),
                Colors.white,
                h: 36,
                onTap: busy || inv.expired ? null : () => _go(() => joinFromInvite(context, inv.roomId, invite: inv.invite, gameId: game ? inv.gameId : null, game: inv.game)),
              ),
          ]),
        ),
      ]),
    );
  }

  /// Gaddaar / RMCS: in the Panchayat colours, maroon, marigold and gold.
  Widget _table(ChatInvite inv) {
    final rm = inv.game == 'RMCS';
    final cream = const Color(0xFFF7EBDD);
    return Container(
      width: 250,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A1626), Color(0xFF240C14)]),
        border: Border.all(color: const Color(0xFFE7BC72).withValues(alpha: .4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 90,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: rm ? const [Color(0xFF7A1F3D), Color(0xFFC2417A), Color(0xFFFFB347)] : const [Color(0xFF5A1A3A), Color(0xFFC2417A), Color(0xFFFF8A3D)],
            ),
          ),
          child: Stack(clipBehavior: Clip.hardEdge, children: [
            Positioned(right: -12, top: -16, child: Opacity(opacity: .9, child: Text(rm ? '👑' : '🛖', style: const TextStyle(fontSize: 74)))),
            Positioned(left: 8, top: 8, child: _tag('🎮 GAME INVITE', color: const Color(0xFFFFE9A8))),
            Positioned(left: 10, right: 10, bottom: 6, child: Text(inv.roomName, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(16, weight: FontWeight.w900, color: Colors.white))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Table code '),
                TextSpan(text: inv.gameCode, style: const TextStyle(fontFamily: 'monospace', fontSize: 15, letterSpacing: 3, fontWeight: FontWeight.w700, color: Color(0xFFFFE27A))),
              ]),
              style: body(12, color: cream.withValues(alpha: .8)),
            ),
            if (widget.mine)
              _sentLine(cream.withValues(alpha: .55))
            else
              _button(
                inv.expired ? 'Invite expired' : busy ? 'Joining…' : 'Table me judo',
                const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A8), Color(0xFFE0A93A)]),
                const Color(0xFF4A2600),
                shadow: const Color(0xFF8A5A12),
                upper: true,
                onTap: busy || inv.expired || inv.gameCode == null ? null : () => _go(() => joinTable(context, inv.game, inv.gameCode!)),
              ),
          ]),
        ),
      ]),
    );
  }

  /// Spy in the Village: night-blue chaupal card with the room's name, mode and Room ID.
  Widget _spy(ChatInvite inv) {
    final mode = inv.status == 'WORDLESS' ? 'Wordless Spy' : "Who's the Spy";
    return Container(
      width: 250,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF173A7A), Color(0xFF0B1F4D)]),
        border: Border.all(color: const Color(0xFFFFD34D).withValues(alpha: .4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 92,
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0D2A6B), Color(0xFF1D4AA8), Color(0xFF3B6FD0)])),
          child: Stack(clipBehavior: Clip.hardEdge, children: [
            Positioned(
              right: 12,
              top: 12,
              child: Container(width: 28, height: 28, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFFF6D8), boxShadow: [BoxShadow(color: Color(0xFFFFD77A), blurRadius: 22)])),
            ),
            const Positioned(left: -8, bottom: -12, child: Text('🕵️', style: TextStyle(fontSize: 64))),
            Positioned(left: 8, top: 8, child: _tag('🎮 SPY IN THE VILLAGE', color: const Color(0xFFFFE9A8))),
            Positioned(left: 64, right: 10, bottom: 6, child: Text(inv.roomName, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(16, weight: FontWeight.w900, color: Colors.white))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: const Color(0xFFFF8A12)),
                child: Text(mode, style: body(10.5, weight: FontWeight.w700, color: Colors.white)),
              ),
              const Spacer(),
              Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Room ID '),
                  TextSpan(text: inv.gameCode, style: const TextStyle(fontFamily: 'monospace', fontSize: 14, letterSpacing: 2, fontWeight: FontWeight.w700, color: Color(0xFFFFD34D))),
                ]),
                style: body(12, color: Colors.white.withValues(alpha: .8)),
              ),
            ]),
            if (widget.mine)
              _sentLine(Colors.white.withValues(alpha: .55))
            else
              _button(
                inv.expired ? 'Invite expired' : busy ? 'Joining…' : 'Join the game',
                const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFC24A), Color(0xFFFF8A12)]),
                Colors.white,
                shadow: const Color(0xFF9A4A06),
                onTap: busy || inv.expired || inv.gameCode == null ? null : () => _go(() => joinTable(context, 'SPY', inv.gameCode!, pass: inv.invite)),
              ),
          ]),
        ),
      ]),
    );
  }
}

/* ---------------- the invite sheet ---------------- */

/// "Last seen 5m ago" for someone offline.
String _lastSeen(DateTime? at) {
  if (at == null) return 'Offline';
  final m = DateTime.now().difference(at).inMinutes.clamp(1, 1 << 30);
  if (m < 60) return 'Last seen ${m}m ago';
  final h = (m / 60).round();
  if (h < 24) return 'Last seen ${h}h ago';
  return 'Last seen ${(h / 24).round()}d ago';
}

/// Invite people to a room or a game table: your chats (people and groups) and your friends. The invite arrives in
/// their chat as a card with Join. [table] (GADDAR | RMCS | SPY) with [code]: a table with no voice room.
Future<void> openChatInviteSheet(BuildContext context, {required String title, String kind = 'GAME', String? roomId, String? gameId, String? code, String? table}) =>
    openSheet<void>(context, title: title, tall: true, builder: (_) => _InviteSheet(kind: kind, roomId: roomId, gameId: gameId, code: code, table: table));

class _InviteSheet extends StatefulWidget {
  final String kind;
  final String? roomId, gameId, code, table;
  const _InviteSheet({required this.kind, this.roomId, this.gameId, this.code, this.table});
  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

typedef _Person = ({String k, String name, String? avatar, bool online, DateTime? lastSeenAt, Future<String> Function() conv});

class _InviteSheetState extends State<_InviteSheet> {
  List<FriendCard> friends = const [];
  final Map<String, String> sent = {}; // key -> sending | sent

  @override
  void initState() {
    super.initState();
    final chat = ChatScope.maybeRead(context);
    chat?.loadInbox(force: true);
    chat?.addListener(_changed);
    getFriends('friends').then((l) {
      if (mounted) setState(() => friends = l.people);
    }).catchError((_) {});
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ChatScope.maybeRead(context)?.removeListener(_changed);
    super.dispose();
  }

  Future<void> _send(String key, Future<String> Function() conversation) async {
    if (sent[key] != null) return;
    setState(() => sent[key] = 'sending');
    try {
      final conv = await conversation();
      if (widget.table != null && widget.code != null) {
        await sendTableInvite(conv, widget.table!, widget.code!);
      } else {
        await sendInvite(conv, widget.kind, roomId: widget.roomId, gameId: widget.gameId);
      }
      if (mounted) setState(() => sent[key] = 'sent');
    } catch (e) {
      if (!mounted) return;
      setState(() => sent.remove(key));
      showToast(context, _err(e, "Couldn't send the invite."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = ChatScope.maybeRead(context);
    final chats = (chat?.inbox ?? const []).where((c) => !c.pendingRequest && !c.blockedByMe && !c.blockedMe && !c.systemConversation).toList();
    final inChats = {for (final c in chats) ?c.otherUserId};
    final friendById = {for (final f in friends) f.userId: f};
    final people = <_Person>[
      for (final c in chats.where((c) => !c.group))
        (
          k: 'c${c.id}',
          name: c.otherName ?? friendById[c.otherUserId]?.name ?? 'Chat',
          avatar: c.otherAvatarUrl ?? friendById[c.otherUserId]?.avatarUrl,
          online: c.otherOnline || (friendById[c.otherUserId]?.online ?? false),
          lastSeenAt: friendById[c.otherUserId]?.lastSeenAt,
          conv: () async => c.id,
        ),
      for (final f in friends.where((f) => !inChats.contains(f.userId)))
        (k: 'f${f.userId}', name: f.name, avatar: f.avatarUrl, online: f.online, lastSeenAt: f.lastSeenAt, conv: () => chat != null ? chat.conversationWith(f.userId) : Future.error(StateError('no chat'))),
    ];
    final online = people.where((x) => x.online).toList();
    final offline = people.where((x) => !x.online).toList();
    final groups = chats.where((c) => c.group).toList();
    final code = widget.code;

    Widget head(String s, {Color? color, bool dot = false}) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: Row(children: [
            if (dot) ...[Container(width: 8, height: 8, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF3DDC97))), const SizedBox(width: 6)],
            Text(s.toUpperCase(), style: body(11, weight: FontWeight.w700, color: color ?? P.muted, letterSpacing: 1.5)),
          ]),
        );

    Widget row(String k, String name, {String? avatar, bool group = false, String? sub, bool? on, required VoidCallback onSend}) {
      final st = sent[k];
      return Opacity(
        opacity: on == false ? .75 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            if (group)
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7B5CFF), Color(0xFFF4515B)])),
                child: const Icon(LucideIcons.users, size: 20, color: Colors.white),
              )
            else
              SizedBox(
                width: 44,
                height: 44,
                child: Stack(children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: P.surface2, border: Border.all(width: 2, color: on == true ? const Color(0xFF3DDC97) : P.line)),
                    clipBehavior: Clip.antiAlias,
                    child: avatar != null
                        ? netImage(avatar, width: 44, height: 44, fit: BoxFit.cover, cacheWidth: 132, errorBuilder: (_, _, _) => Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: body(16, weight: FontWeight.w700)))
                        : Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: body(16, weight: FontWeight.w700)),
                  ),
                  if (on == true)
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(width: 14, height: 14, decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF3DDC97), border: Border.all(width: 2, color: P.surface))),
                    ),
                ]),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600)),
                if (sub != null) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, weight: on == true ? FontWeight.w600 : FontWeight.w400, color: on == true ? const Color(0xFF2BB673) : P.muted)),
              ]),
            ),
            GestureDetector(
              onTap: st != null ? null : onSend,
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: st == 'sent' ? P.speak.withValues(alpha: .2) : P.coral),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (st == 'sent') ...[Icon(LucideIcons.check, size: 14, color: P.speak), const SizedBox(width: 4), Text('Sent', style: body(12, weight: FontWeight.w700, color: P.speak))],
                  if (st == 'sending') Text('…', style: body(12, weight: FontWeight.w700, color: Colors.white)),
                  if (st == null) ...[const Icon(LucideIcons.send, size: 14, color: Colors.white), const SizedBox(width: 4), Text('Invite', style: body(12, weight: FontWeight.w700, color: Colors.white))],
                ]),
              ),
            ),
          ]),
        ),
      );
    }

    return ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 24), children: [
      if (code != null)
        Container(
          margin: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(colors: [const Color(0xFF7B5CFF).withValues(alpha: .12), P.coral.withValues(alpha: .1)]),
            border: Border.all(color: const Color(0xFF7B5CFF).withValues(alpha: .3)),
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.kind == 'GAME' ? 'TABLE CODE' : 'ROOM ID', style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5)),
                Text(code, style: TextStyle(fontFamily: 'monospace', fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 4, color: P.cream)),
              ]),
            ),
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: code));
                showToast(context, '$code copied');
              },
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: P.fg(.08)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(LucideIcons.copy, size: 14, color: P.cream), const SizedBox(width: 4), Text('Copy', style: body(12, weight: FontWeight.w700))]),
              ),
            ),
          ]),
        ),
      if (people.isEmpty && groups.isEmpty) Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 12), child: Text('Abhi koi chat ya friend nahi.', style: body(13, color: P.muted))),
      if (online.isNotEmpty) ...[
        head('Online · ${online.length}', color: const Color(0xFF2BB673), dot: true),
        for (final x in online) row(x.k, x.name, avatar: x.avatar, on: true, sub: 'Online', onSend: () => _send(x.k, x.conv)),
      ],
      if (offline.isNotEmpty) ...[
        head('Offline · ${offline.length}'),
        for (final x in offline) row(x.k, x.name, avatar: x.avatar, on: false, sub: _lastSeen(x.lastSeenAt), onSend: () => _send(x.k, x.conv)),
      ],
      if (groups.isNotEmpty) ...[
        head('Groups'),
        for (final c in groups) row('c${c.id}', c.otherName ?? 'Group', group: true, sub: '${c.memberCount ?? ''} members', onSend: () => _send('c${c.id}', () async => c.id)),
      ],
    ]);
  }
}
