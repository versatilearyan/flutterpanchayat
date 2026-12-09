/// The Chats tab (components/chat/ChatScreen.tsx + ServerChat.tsx ServerInbox): header with options and new message,
/// search, Friends online, Message requests, and your conversations from the backend, live over STOMP.
library;

import 'dart:async';
import 'dart:ui';

import 'package:panchayat/features/parivar/ui/parivar_chat_row.dart';
import 'package:flutter/material.dart';
import 'package:panchayat/features/chat/ui/chat_groups.dart' show openCreateGroup;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/features/chat/data/chat_api.dart';
import 'package:panchayat/features/discover/data/search_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/chat/state/chat_store.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/effects/vip_effects.dart' show PersonVipBadge;
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/features/chat/ui/conversation_screen.dart';
import 'package:panchayat/features/voice_rooms/ui/room_placeholder.dart';
import 'package:panchayat/shared/invites/invites.dart' show invitePreview;
import 'package:panchayat/shared/widgets/net_image.dart';

/// Gives the chat store to every screen under the shell.
class ChatScope extends InheritedNotifier<ChatStore> {
  const ChatScope({super.key, required ChatStore store, required super.child}) : super(notifier: store);
  // A sheet or page opened on its own route has no ChatScope above it: the signed-in user's store then (before, it
  // threw, and a release build showed an empty sheet: the Moment comments opened blank)
  static ChatStore of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ChatScope>()?.notifier ?? ChatStore.current!;
  static ChatStore read(BuildContext context) => context.getInheritedWidgetOfExactType<ChatScope>()?.notifier ?? ChatStore.current!;

  /// The store from the tree, or the signed-in user's store when this page has none above it.
  static ChatStore? maybeRead(BuildContext context) => context.getInheritedWidgetOfExactType<ChatScope>()?.notifier ?? ChatStore.current;
}

/// "now", "5m", "3h", "2d".
String chatAgo(String? iso) {
  final at = iso == null ? null : DateTime.tryParse(iso);
  if (at == null) return '';
  final m = DateTime.now().difference(at).inMinutes.clamp(0, 1 << 30);
  if (m < 1) return 'now';
  if (m < 60) return '${m}m';
  final h = (m / 60).round();
  return h < 24 ? '${h}h' : '${(h / 24).round()}d';
}

String typingLine(List<String> names) => switch (names.length) {
      0 => '',
      1 => '${names[0]} is typing…',
      2 => '${names[0]} and ${names[1]} are typing…',
      _ => '${names.length} people are typing…',
    };

/// A short message as the web shows it (components/ui/Toasts.tsx): a rounded pill centred at the top of the screen,
/// above everything (rooms and sheets included), gone after 2.6 s. A new one replaces the one showing.
void showToast(BuildContext context, String text) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastEntry?.remove();
  _toastTimer?.cancel();
  late final OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => _ToastPill(text: text));
  _toastEntry = entry;
  overlay.insert(entry);
  _toastTimer = Timer(const Duration(milliseconds: 2600), () {
    if (identical(_toastEntry, entry)) {
      entry.remove();
      _toastEntry = null;
    }
  });
}

OverlayEntry? _toastEntry;
Timer? _toastTimer;

class _ToastPill extends StatelessWidget {
  final String text;
  const _ToastPill({required this.text});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Positioned(
      left: 0,
      right: 0,
      top: top + 12,
      child: IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * -16), child: Transform.scale(scale: .96 + .04 * v, child: c))),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .88),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(
                    color: P.surface2.withValues(alpha: .96),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: P.fg(.14)),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 20, offset: Offset(0, 8))],
                  ),
                  child: Text(text, textAlign: TextAlign.center, style: body(13, weight: FontWeight.w600, color: P.cream)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a public room someone is in.
Future<void> goToRoom(BuildContext context, String roomId) async {
  try {
    final r = await getRoomById(roomId);
    if (context.mounted) openRoom(context, r);
  } catch (_) {
    if (context.mounted) showToast(context, "That room isn't open any more.");
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _q = TextEditingController();
  bool _requests = false;
  List<ActivePerson>? _active;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ChatScope.read(context).loadInbox(force: true);
      _loadActive();
    });
  }

  Future<void> _loadActive() async {
    try {
      final a = await getActiveNow();
      if (mounted) setState(() => _active = a);
    } catch (_) {
      if (mounted) setState(() => _active ??= []);
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _refresh() => Future.wait([ChatScope.read(context).loadInbox(force: true), _loadActive()]);

  void _menu() => showModalBottomSheet<void>(
        context: context,
        backgroundColor: P.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (sheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), child: Text('Chat options', style: display(18))),
              SheetRow(
                icon: LucideIcons.trash2,
                label: 'Delete all chats',
                sub: 'Clears your whole chat list. Other people keep their copies.',
                danger: true,
                onTap: () async {
                  final ok = await confirmDialog(sheet, 'Delete all your chats?', 'They are removed from your list only. The other people keep theirs.', 'Delete all');
                  if (!ok || !sheet.mounted) return;
                  Navigator.pop(sheet);
                  try {
                    await clearAllChats();
                    if (!mounted) return;
                    ChatScope.read(context).clearedLocally();
                    showToast(context, 'All chats deleted');
                  } catch (e) {
                    if (mounted) showToast(context, chatErrorText(e, 'send'));
                  }
                },
              ),
            ]),
          ),
        ),
      );

  void _newMessage() => showModalBottomSheet<void>(
        context: context,
        backgroundColor: P.surface,
        showDragHandle: true,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (sheet) => _FindUserSheet(onOpen: (userId, name) {
          Navigator.pop(sheet);
          openChatWith(context, userId: userId, name: name);
        }),
      );

  @override
  Widget build(BuildContext context) {
    final chat = ChatScope.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final needle = _q.text.trim().toLowerCase();
    final all = (chat.inbox ?? const <ChatConversation>[])
        .where((c) => needle.isEmpty || (c.otherName ?? '').toLowerCase().contains(needle) || (c.otherPublicId ?? '').contains(needle))
        .toList();
    final requests = all.where((c) => c.pendingRequest).toList();
    final list = _requests ? requests : all.where((c) => !c.pendingRequest).toList();
    final requestUnread = requests.fold<int>(0, (n, c) => n + (c.unreadCount ?? 0));
    final active = (_active ?? const <ActivePerson>[]).where((p) => chat.presence[p.userId]?.online != false).toList();

    return Stack(children: [
      RefreshIndicator(
        color: P.gold,
        backgroundColor: P.surface,
        edgeOffset: top + 120,
        onRefresh: _refresh,
        child: ListView(
          padding: EdgeInsets.fromLTRB(0, top + 128, 0, 130),
          children: [
            if (chat.inboxError != null)
              _ErrorBar(text: chat.inboxError!, onRetry: () => chat.loadInbox(force: true)),
            if (chat.inbox == null && chat.inboxLoading)
              Padding(padding: EdgeInsets.all(40), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: P.gold)))),
            if (!_requests && needle.isEmpty && active.isNotEmpty) _ActiveNow(people: active),
            // Your Parivar's chat, pinned above your conversations (the web's ParivarChatRow)
            if (!_requests && needle.isEmpty) const ParivarChatRow(),
            if (_requests)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(children: [
                  _ChipButton(label: '← Chats', onTap: () => setState(() => _requests = false)),
                  const SizedBox(width: 8),
                  Expanded(child: Text("People who aren't your friends. Reply or accept to move them to your chats.", style: body(11.5, color: P.muted))),
                ]),
              )
            else if (requests.isNotEmpty)
              _RequestsCard(count: requests.length, unread: requestUnread, onTap: () => setState(() => _requests = true)),
            for (final c in list) _InboxRow(c: c),
            if (_requests && requests.isEmpty) _Note('No message requests.'),
            if (chat.inbox != null && chat.inbox!.isEmpty) _Note("No chats yet. Tap the pen above, or open someone's profile and tap Chat."),
            if (chat.inbox != null && chat.inbox!.isNotEmpty && list.isEmpty && needle.isNotEmpty) _Note('No chats match “${_q.text.trim()}”.'),
          ],
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              padding: EdgeInsets.fromLTRB(16, top + 8, 16, 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface.withValues(alpha: .85), P.surface.withValues(alpha: .45)]),
              ),
              child: Column(children: [
                SizedBox(
                  height: 48,
                  child: Row(children: [
                    Text('Chats', style: display(26, weight: FontWeight.w800)),
                    if (chat.unread > 0) ...[
                      const SizedBox(width: 8),
                      _CountBadge(chat.unread),
                    ],
                    const Spacer(),
                    RoundIconButton(icon: LucideIcons.ellipsisVertical, label: 'Chat options', onTap: _menu),
                    const SizedBox(width: 8),
                    RoundIconButton(icon: LucideIcons.squarePen, label: 'New message', onTap: _newMessage),
                  ]),
                ),
                const SizedBox(height: 8),
                SearchBox(controller: _q, hint: 'Search chats'),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Opens a conversation by conversation id, or with a person (made if needed).
void openChatWith(BuildContext context, {String? conversationId, String? userId, String? name, String? avatarUrl}) {
  // Pages pushed on the app's navigator sit above the shell, so they get the chat store handed down again
  final store = ChatScope.read(context);
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ChatScope(store: store, child: ConversationScreen(conversationId: conversationId, userId: userId, name: name, avatarUrl: avatarUrl)),
  ));
}

class _InboxRow extends StatelessWidget {
  final ChatConversation c;
  const _InboxRow({required this.c});

  @override
  Widget build(BuildContext context) {
    final chat = ChatScope.of(context);
    final unread = c.unreadCount ?? 0;
    final online = !c.group && c.otherUserId != null && (chat.presence[c.otherUserId!]?.online ?? c.otherOnline);
    final typers = chat.typingIn(c.id);
    final name = c.otherName ?? (c.otherUserId != null ? 'User ${c.otherUserId}' : (c.group ? 'Group' : 'Chat'));
    final mine = c.lastSenderId != null && c.lastSenderId == chat.myId;
    final preview = typers.isNotEmpty
        ? (c.group ? typingLine(typers) : 'typing…')
        : c.blockedByMe
            ? 'Blocked'
            : c.lastMessage != null
                ? '${mine ? 'You: ' : ''}${invitePreview(c.lastMessage)}'
                : c.group
                    ? '${c.memberCount ?? ''} members'
                    : 'Say hi 👋';
    return InkWell(
      onTap: () => openChatWith(context, conversationId: c.id, userId: c.group ? null : c.otherUserId, name: name, avatarUrl: c.otherAvatarUrl ?? chat.avatarOf(c.otherUserId)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            c.group ? _GroupAvatar(url: c.otherAvatarUrl, size: 52) : Avatar(url: c.otherAvatarUrl ?? chat.avatarOf(c.otherUserId), size: 52),
            if (online) const Positioned(right: 1, bottom: 1, child: OnlineDot()),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: body(15, weight: unread > 0 ? FontWeight.w800 : FontWeight.w700, color: unread > 0 ? P.cream : P.cream.withValues(alpha: .9))),
                ),
                if (!c.group && !c.systemConversation) PersonVipBadge(userId: c.otherUserId),
                if (c.official || c.systemConversation) ...[const SizedBox(width: 4), Icon(Icons.verified, size: 15, color: P.gold)],
                if (c.pinned) ...[const SizedBox(width: 6), const _TinyTag('PINNED')],
                if (c.muted) ...[const SizedBox(width: 6), Icon(LucideIcons.bellOff, size: 13, color: P.muted)],
                const Spacer(),
                Text(chatAgo(c.lastAt), style: body(11, color: P.muted)),
              ]),
              const SizedBox(height: 3),
              Row(children: [
                Expanded(
                  child: Text(preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: body(13, color: typers.isNotEmpty ? P.speak : (unread > 0 ? P.cream.withValues(alpha: .85) : P.muted))),
                ),
                if (typers.isEmpty && online && c.otherRoom != null) ...[
                  const SizedBox(width: 6),
                  _RoomChip(room: c.otherRoom!),
                ],
                if (unread > 0) ...[const SizedBox(width: 6), _CountBadge(unread, muted: c.muted)],
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _ActiveNow extends StatelessWidget {
  final List<ActivePerson> people;
  const _ActiveNow({required this.people});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('FRIENDS ONLINE', style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.6)),
          ),
          SizedBox(
            height: 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: people.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) {
                final p = people[i];
                return SizedBox(
                  width: 64,
                  child: Column(children: [
                    GestureDetector(
                      onTap: () => openChatWith(context, userId: p.userId, name: p.name, avatarUrl: p.avatarUrl),
                      child: Stack(clipBehavior: Clip.none, children: [
                        Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: p.room != null ? LinearGradient(colors: [P.speak, Color(0xFF4FD6A5), P.gold]) : null,
                          ),
                          child: Avatar(url: p.avatarUrl, size: 54),
                        ),
                        const Positioned(right: 1, bottom: 1, child: OnlineDot(size: 14)),
                      ]),
                    ),
                    const SizedBox(height: 4),
                    Text(p.name.split(' ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, color: P.cream.withValues(alpha: .85))),
                    if (p.room != null)
                      GestureDetector(
                        onTap: () => goToRoom(context, p.room!.roomId),
                        child: Container(
                          margin: const EdgeInsets.only(top: 2),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: P.speak.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                          child: Text(p.room!.game != null ? '🎮 ${p.room!.game}' : '🎙 ${p.room!.name}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: body(9.5, weight: FontWeight.w800, color: P.speak)),
                        ),
                      ),
                  ]),
                );
              },
            ),
          ),
        ]),
      );
}

class _RequestsCard extends StatelessWidget {
  final int count, unread;
  final VoidCallback onTap;
  const _RequestsCard({required this.count, required this.unread, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(colors: [const Color(0xFF7B5CFF).withValues(alpha: .22), P.coral.withValues(alpha: .1)]),
                border: Border.all(color: const Color(0xFF7B5CFF).withValues(alpha: .3)),
              ),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF7B5CFF).withValues(alpha: .3)),
                  child: const Text('✉️', style: TextStyle(fontSize: 18)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Message requests', style: body(14, weight: FontWeight.w800)),
                    Text('$count waiting for your answer', style: body(12, color: P.muted)),
                  ]),
                ),
                if (unread > 0) _CountBadge(unread),
                const SizedBox(width: 4),
                Icon(LucideIcons.chevronRight, size: 18, color: P.muted),
              ]),
            ),
          ),
        ),
      );
}

class _RoomChip extends StatelessWidget {
  final RoomRef room;
  const _RoomChip({required this.room});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => goToRoom(context, room.roomId),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 120),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: P.speak.withValues(alpha: .15), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.speak.withValues(alpha: .3))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            LiveDot(color: P.speak, size: 6),
            const SizedBox(width: 4),
            Flexible(child: Text(room.game != null ? '🎮 ${room.game}' : '🎙 ${room.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, weight: FontWeight.w800, color: P.speak))),
            Text(' ›', style: body(10.5, weight: FontWeight.w800, color: P.speak)),
          ]),
        ),
      );
}

class _FindUserSheet extends StatefulWidget {
  final void Function(String userId, String? name) onOpen;
  const _FindUserSheet({required this.onOpen});

  @override
  State<_FindUserSheet> createState() => _FindUserSheetState();
}

class _FindUserSheetState extends State<_FindUserSheet> {
  final _id = TextEditingController();
  bool _busy = false;
  String? _error;
  List<FoundUser>? _found;

  Future<void> _find() async {
    final q = _id.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final users = await searchUsers(q);
      if (!mounted) return;
      final me = ChatScope.read(context).myId;
      setState(() {
        _found = users.where((u) => u.id != me).toList();
        if (_found!.isEmpty) _error = 'Nobody found for “$q”.';
      });
    } catch (e) {
      if (mounted) setState(() => _error = chatErrorText(e, 'open'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('New message', style: display(20)),
          const SizedBox(height: 4),
          Text("Search by user ID or name. The ID is on each person's profile.", style: body(13, color: P.muted)),
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              final outer = Navigator.of(context);
              outer.pop();
              openCreateGroup(outer.context);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
              child: Row(children: [
                Icon(LucideIcons.users, size: 20, color: P.cream),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('New group', style: body(14, weight: FontWeight.w600)),
                    Text("Chat with several people. You'll be its admin.", style: body(11.5, color: P.muted)),
                  ]),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _id,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _find(),
                style: body(16, weight: FontWeight.w700),
                decoration: InputDecoration(hintText: 'e.g. 6372289', prefixIcon: Icon(LucideIcons.search, size: 18, color: P.muted)),
              ),
            ),
            const SizedBox(width: 10),
            GoldButton('Find', busy: _busy, onPressed: _find),
          ]),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: body(12.5, color: P.coral))),
          if (_found != null && _found!.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .4),
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(top: 10), children: [
                for (final u in _found!)
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => widget.onOpen(u.id, u.name),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      child: Row(children: [
                        Avatar(url: u.avatarUrl, size: 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14.5, weight: FontWeight.w700)),
                            Text('ID ${u.publicId}', style: body(11.5, color: P.muted)),
                          ]),
                        ),
                        Icon(LucideIcons.messageCircle, size: 18, color: P.gold),
                      ]),
                    ),
                  ),
              ]),
            ),
        ]),
      );
}

/* ---- small shared pieces, also used by the conversation screen ---- */

class OnlineDot extends StatelessWidget {
  final double size;
  const OnlineDot({super.key, this.size = 12});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: P.speak, shape: BoxShape.circle, border: Border.all(color: P.ink, width: 2)),
      );
}

class _GroupAvatar extends StatelessWidget {
  final String? url;
  final double size;
  const _GroupAvatar({super.key, this.url, this.size = 52});

  @override
  Widget build(BuildContext context) => ClipOval(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF7B5CFF), P.coral])),
          child: url != null ? netImage(cacheWidth: 360, url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(LucideIcons.users, color: Colors.white)) : Icon(LucideIcons.users, color: Colors.white, size: size * .45),
        ),
      );
}

class GroupAvatar extends _GroupAvatar {
  const GroupAvatar({super.key, super.url, super.size});
}

class _CountBadge extends StatelessWidget {
  final int n;
  final bool muted;
  const _CountBadge(this.n, {this.muted = false});

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 20),
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: muted ? P.muted.withValues(alpha: .6) : P.coral, borderRadius: BorderRadius.circular(99)),
        child: Text(n > 99 ? '99+' : '$n', style: body(10.5, weight: FontWeight.w800, color: Colors.white)),
      );
}

class _TinyTag extends StatelessWidget {
  final String text;
  const _TinyTag(this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: body(9.5, weight: FontWeight.w800, color: P.gold)),
      );
}

class _ChipButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _ChipButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
          child: Text(label, style: body(12, weight: FontWeight.w800)),
        ),
      );
}

class _ErrorBar extends StatelessWidget {
  final String text;
  final VoidCallback onRetry;
  const _ErrorBar({required this.text, required this.onRetry});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.coral.withValues(alpha: .3))),
        child: Row(children: [
          Expanded(child: Text(text, style: body(12.5, color: P.cream.withValues(alpha: .8)))),
          TextButton.icon(onPressed: onRetry, icon: Icon(LucideIcons.rotateCcw, size: 14, color: P.gold), label: Text('Retry', style: body(12, weight: FontWeight.w800, color: P.gold))),
        ]),
      );
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(24, 40, 24, 0), child: Text(text, textAlign: TextAlign.center, style: body(14, color: P.muted)));
}

/// A round glass icon button (components/ui/kit.tsx IconButton).
class RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  const RoundIconButton({super.key, required this.icon, required this.label, this.onTap, this.size = 40});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(shape: BoxShape.circle, color: P.cream.withValues(alpha: .07), border: Border.all(color: P.line)),
            child: Icon(icon, size: 18, color: P.cream),
          ),
        ),
      );
}

/// The rounded search field used across the app.
class SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  const SearchBox({super.key, required this.controller, required this.hint});

  @override
  Widget build(BuildContext context) => Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: glass3d(radius: 16),
        child: Row(children: [
          Icon(LucideIcons.search, size: 18, color: P.muted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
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
            GestureDetector(onTap: controller.clear, child: Icon(LucideIcons.x, size: 16, color: P.muted)),
        ]),
      );
}

/// A row in an options sheet.
class SheetRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? sub;
  final bool danger;
  final VoidCallback? onTap;
  const SheetRow({super.key, required this.icon, required this.label, this.sub, this.danger = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = danger ? P.coral : P.cream;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(shape: BoxShape.circle, color: danger ? P.coral.withValues(alpha: .1) : P.cream.withValues(alpha: .07)),
            child: Icon(icon, size: 16, color: fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: body(14.5, weight: FontWeight.w700, color: fg)),
              if (sub != null) Text(sub!, style: body(11.5, color: P.muted)),
            ]),
          ),
        ]),
      ),
    );
  }
}

Future<bool> confirmDialog(BuildContext context, String title, String text, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: P.surface,
        title: Text(title, style: display(18)),
        content: Text(text, style: body(14, color: P.cream.withValues(alpha: .8))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text('Cancel', style: body(14, weight: FontWeight.w700, color: P.muted))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(action, style: body(14, weight: FontWeight.w800, color: P.coral))),
        ],
      ),
    ) ??
    false;
