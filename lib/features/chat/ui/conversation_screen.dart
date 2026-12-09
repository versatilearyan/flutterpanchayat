/// One conversation (components/chat/ServerChat.tsx ServerConversationView): live messages, photos and View Once,
/// typing, read, message requests, mute / block / clear, and hold a message to copy, delete or unsend it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:panchayat/shared/open_action.dart';
import 'package:panchayat/shared/safety/report.dart' show openReport, ReportTarget;
import 'package:panchayat/shared/widgets/person_sheet.dart' show showPersonSheet;
import 'package:panchayat/features/chat/ui/chat_groups.dart';
import 'package:panchayat/features/discover/ui/sarpanch_screen.dart' show SarpanchScreen;
import 'package:panchayat/features/social/data/social_api.dart' show friendStatus, cancelFriendRequest;

import 'package:panchayat/features/chat/data/chat_api.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/chat/state/chat_store.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/effects/vip_effects.dart' show PersonVipBadge;
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart' show pushPage;
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/shared/invites/invites.dart' show InviteCard, parseInvite;

class ConversationScreen extends StatefulWidget {
  final String? conversationId;
  final String? userId;
  final String? name;
  final String? avatarUrl;
  const ConversationScreen({super.key, this.conversationId, this.userId, this.name, this.avatarUrl});

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  String? _convId;
  String? _openError;
  late final ChatStore _chat;
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  ({Uint8List bytes, String name})? _picked;

  @override
  void initState() {
    super.initState();
    _chat = ChatScope.read(context);
    _convId = widget.conversationId;
    _draft.addListener(_onType);
    _scroll.addListener(() {
      // Reversed list: the end is the oldest message
      if (_convId != null && _scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _chat.loadOlder(_convId!);
    });
    // After the first frame: opening a thread updates the store, which can't happen while this page is being built
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    setState(() => _openError = null);
    if (_convId == null && widget.userId != null) {
      try {
        final id = await _chat.conversationWith(widget.userId!);
        if (!mounted) return;
        setState(() => _convId = id);
      } catch (e) {
        if (mounted) setState(() => _openError = chatErrorText(e, 'open'));
        return;
      }
    }
    if (_convId == null) return;
    _chat.openThread(_convId!);
    if (_chat.inbox == null) _chat.loadInbox();
    final other = widget.userId ?? _chat.conversation(_convId!)?.otherUserId;
    if (other != null) _chat.watchPresence([other]);
  }

  void _onType() {
    setState(() {});
    if (_convId != null) _chat.setTyping(_convId!, _draft.text.trim().isNotEmpty);
  }

  @override
  void dispose() {
    if (_convId != null) {
      _chat.setTyping(_convId!, false);
      _chat.closeThread(_convId!);
    }
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _draft.text.trim();
    if (t.isEmpty || _convId == null || _busy) return;
    if (t.length > chatTextMax) return showToast(context, 'Messages can be up to $chatTextMax characters.');
    for (final o in _chat.outgoing.where((o) => o.conversationId == _convId && !o.image && o.status == 'failed').toList()) {
      _chat.discard(o);
    }
    setState(() => _busy = true);
    final ok = await _chat.sendText(_convId!, t);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _draft.clear();
  }

  Future<void> _pickImage(bool group) async {
    if (_convId == null) return;
    final XFile? f;
    try {
      f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2048, imageQuality: 88);
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open your photos. Allow photo access in Settings.");
      return;
    }
    if (f == null) return;
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    if (bytes.length > chatImageMaxBytes) return showToast(context, 'That image is over 5 MB. Pick a smaller one.');
    if (group) {
      _chat.sendImage(_convId!, bytes, f.name);
    } else {
      setState(() => _picked = (bytes: bytes, name: f!.name));
    }
  }

  void _sendPicked(bool viewOnce) {
    final p = _picked;
    if (p == null || _convId == null) return;
    _chat.sendImage(_convId!, p.bytes, p.name, viewOnce: viewOnce);
    setState(() => _picked = null);
  }

  Future<void> _menu(ChatConversation? c) async {
    if (_convId == null) return;
    if (c?.group == true) {
      await openGroupInfo(context, c!);
      return;
    }
    final otherId = widget.userId ?? c?.otherUserId;
    final name = widget.name ?? c?.otherName ?? 'this person';
    // The Remove friend and Chat background rows only show for friends
    var friend = false;
    if (otherId != null) {
      try {
        friend = (await friendStatus(otherId)).friends;
      } catch (_) {}
    }
    final hasBg = await getChatWallpaper(_convId) != null;
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: P.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (otherId != null)
              SheetRow(
                icon: LucideIcons.userPlus,
                label: 'View profile',
                onTap: () {
                  Navigator.pop(sheet);
                  showPersonSheet(context, userId: otherId, name: name, avatarUrl: widget.avatarUrl ?? c?.otherAvatarUrl);
                },
              ),
            SheetRow(
              icon: c?.muted == true ? LucideIcons.bell : LucideIcons.bellOff,
              label: c?.muted == true ? 'Unmute' : 'Mute',
              sub: c?.muted == true ? 'Get alerts from this chat again' : 'No alerts from this chat',
              onTap: () async {
                Navigator.pop(sheet);
                try {
                  await _chat.setMuted(_convId!, !(c?.muted ?? false));
                } catch (e) {
                  if (mounted) showToast(context, chatErrorText(e, 'send'));
                }
              },
            ),
            SheetRow(
              icon: LucideIcons.eraser,
              label: 'Clear chat',
              sub: 'Removes the messages for you only',
              onTap: () async {
                final ok = await confirmDialog(sheet, 'Clear this chat?', 'The messages are removed for you only. The other person keeps theirs.', 'Clear');
                if (!ok || !sheet.mounted) return;
                Navigator.pop(sheet);
                try {
                  await clearChat(_convId!);
                  _chat.clearedLocally(_convId);
                  if (mounted) showToast(context, 'Chat cleared');
                } catch (e) {
                  if (mounted) showToast(context, chatErrorText(e, 'send'));
                }
              },
            ),
            if (otherId != null && c?.group != true)
              SheetRow(
                icon: LucideIcons.ban,
                label: c?.blockedByMe == true ? 'Unblock' : 'Block',
                sub: c?.blockedByMe == true ? 'Let them message you again' : "They can't message you, and you can't message them",
                danger: c?.blockedByMe != true,
                onTap: () async {
                  final block = c?.blockedByMe != true;
                  if (block) {
                    final ok = await confirmDialog(sheet, 'Block ${widget.name ?? 'this person'}?', "Neither of you can send messages until you unblock.", 'Block');
                    if (!ok) return;
                  }
                  if (!sheet.mounted) return;
                  Navigator.pop(sheet);
                  try {
                    await setUserBlocked(otherId, block);
                    await _chat.loadInbox(force: true);
                    if (mounted) showToast(context, block ? 'Blocked' : 'Unblocked');
                  } catch (e) {
                    if (mounted) showToast(context, chatErrorText(e, 'send'));
                  }
                },
              ),
            if (otherId != null && friend)
              SheetRow(
                icon: LucideIcons.userMinus,
                label: 'Remove friend',
                sub: 'You will no longer be friends. Your chat stays.',
                danger: true,
                onTap: () async {
                  if (!await confirmDialog(sheet, 'Remove friend?', 'Remove $name from your friends?', 'Remove') || !sheet.mounted) return;
                  Navigator.pop(sheet);
                  try {
                    await cancelFriendRequest(otherId);
                    await _chat.loadInbox(force: true);
                    if (mounted) showToast(context, '$name removed from your friends');
                  } catch (e) {
                    if (mounted) showToast(context, chatErrorText(e, 'send'));
                  }
                },
              ),
            if (otherId != null && friend)
              SheetRow(
                icon: LucideIcons.image,
                label: 'Chat background',
                sub: 'Pick a picture from your gallery. Only you see it.',
                onTap: () async {
                  Navigator.pop(sheet);
                  try {
                    if (await pickChatWallpaper(_convId!) && mounted) showToast(context, 'Background set');
                  } catch (e) {
                    if (mounted) showToast(context, chatErrorText(e, 'send'));
                  }
                },
              ),
            if (otherId != null && friend && hasBg)
              SheetRow(
                icon: LucideIcons.x,
                label: 'Remove background',
                onTap: () async {
                  Navigator.pop(sheet);
                  await clearChatWallpaper(_convId!);
                  if (mounted) showToast(context, 'Background removed');
                },
              ),
            SheetRow(
              icon: LucideIcons.trash2,
              label: 'Delete chat',
              sub: 'Removes this chat from your list. The other person keeps their copy.',
              danger: true,
              onTap: () async {
                if (!await confirmDialog(sheet, 'Delete chat?', 'Delete your chat with $name? $name will still have it.', 'Delete') || !sheet.mounted) return;
                Navigator.pop(sheet);
                try {
                  await clearChat(_convId!);
                  _chat.clearedLocally(_convId);
                  if (!mounted) return;
                  showToast(context, 'Chat deleted');
                  Navigator.of(context).pop();
                } catch (e) {
                  if (mounted) showToast(context, chatErrorText(e, 'send'));
                }
              },
            ),
          ]),
        ),
      ),
    );
  }

  void _hold(ChatMessage m, bool mine) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: P.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheet) {
        Future<void> act(Future<void> Function() f, String done) async {
          Navigator.pop(sheet);
          try {
            await f();
            _chat.dropMessage(m.conversationId, m.id);
            if (mounted) showToast(context, done);
          } catch (e) {
            if (mounted) showToast(context, chatErrorText(e, 'send'));
          }
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (m.type == 'TEXT' && (m.text ?? '').isNotEmpty)
                SheetRow(
                  icon: LucideIcons.copy,
                  label: 'Copy',
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: m.text!));
                    Navigator.pop(sheet);
                    showToast(context, 'Copied');
                  },
                ),
              SheetRow(icon: LucideIcons.trash2, label: 'Delete for me', sub: 'Only removed from your screen', onTap: () => act(() => hideMessage(m.conversationId, m.id), 'Message deleted')),
              if (!mine && m.senderId != null)
                SheetRow(
                  icon: LucideIcons.flag,
                  label: 'Report',
                  sub: 'Tell Daroga ji about this message',
                  danger: true,
                  onTap: () {
                    Navigator.pop(sheet);
                    openReport(context, ReportTarget(type: 'MESSAGE', userId: m.senderId, ref: m.id, name: 'this message', snippet: m.type == 'TEXT' ? m.text : '[photo]'));
                  },
                ),
              if (mine)
                SheetRow(
                  icon: LucideIcons.undo2,
                  label: 'Unsend',
                  sub: 'Removed for everyone in this chat',
                  danger: true,
                  onTap: () async {
                    final ok = await confirmDialog(sheet, 'Unsend this message?', 'It will be removed for everyone in this chat.', 'Unsend');
                    if (ok) await act(() => unsendMessage(m.conversationId, m.id), 'Message unsent');
                  },
                ),
            ]),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final chat = ChatScope.of(context);
    final id = _convId;
    final c = id == null ? null : chat.conversation(id);
    final group = c?.group ?? false;
    // Sarpanch / Munshi ji: read-only. An Official ID (001, 002, ...) has the blue tick but is a normal chat
    final readOnly = c?.systemConversation == true;
    final official = readOnly || c?.official == true;
    final otherId = widget.userId ?? c?.otherUserId;
    final name = c?.otherName ?? widget.name ?? (group ? 'Group' : 'Chat');
    final avatar = c?.otherAvatarUrl ?? widget.avatarUrl ?? (group ? null : chat.avatarOf(otherId));
    final thread = id == null ? null : chat.threads[id];
    final messages = thread?.messages ?? const <ChatMessage>[];
    final pending = id == null ? const <Outgoing>[] : chat.outgoing.where((o) => o.conversationId == id).toList();
    final typers = id == null ? const <String>[] : chat.typingIn(id);

    return ValueListenableBuilder<StompStatus>(
      valueListenable: Realtime.instance.status,
      builder: (context, status, _) {
        final live = switch (status) {
          StompStatus.connecting || StompStatus.reconnecting => 'Connecting…',
          StompStatus.authFailed => 'Live updates off. Sign in again.',
          _ => '',
        };
        final sub = live.isNotEmpty
            ? live
            : typers.isNotEmpty
                ? (group ? typingLine(typers) : 'typing…')
                : group
                    ? '${c?.memberCount ?? ''} members'
                    : official
                        ? 'Official account'
                        : presenceText(otherId == null ? null : chat.presence[otherId]);
        return Scaffold(
          backgroundColor: P.ink,
          appBar: AppBar(
            backgroundColor: P.ink.withValues(alpha: .95),
            surfaceTintColor: Colors.transparent,
            titleSpacing: 0,
            leading: IconButton(icon: const Icon(LucideIcons.chevronLeft, size: 26), onPressed: () => Navigator.pop(context)),
            title: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (readOnly) {
                  if (c?.systemKind != 'MUNSHI') pushPage(context, const SarpanchScreen());
                } else if (group) {
                  if (c != null) openGroupInfo(context, c);
                } else if (otherId != null) {
                  showPersonSheet(context, userId: otherId, name: name, avatarUrl: avatar);
                }
              },
              child: Row(children: [
              Stack(clipBehavior: Clip.none, children: [
                group ? GroupAvatar(url: avatar, size: 38) : Avatar(url: avatar, size: 38),
                if (!group && otherId != null && chat.presence[otherId]?.online == true) const Positioned(right: 0, bottom: 0, child: OnlineDot(size: 10)),
              ]),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15.5, weight: FontWeight.w800))),
                    if (!group && !official) PersonVipBadge(userId: otherId),
                    if (official) ...[const SizedBox(width: 4), Icon(Icons.verified, size: 15, color: P.gold)],
                  ]),
                  if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, color: typers.isNotEmpty ? P.speak : P.muted)),
                ]),
              ),
            ]),
            ),
            actions: [
              if (id != null && !readOnly) IconButton(icon: const Icon(LucideIcons.ellipsisVertical, size: 20), onPressed: () => _menu(c)),
            ],
            bottom: PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1, color: P.line)),
          ),
          body: _openError != null
              ? _OpenError(text: _openError!, onRetry: _open)
              : Column(children: [
                  if (c?.pendingRequest == true) _RequestBar(name: name, onAnswer: (accept) => _answer(accept)),
                  if (c?.theirRequestState == 'PENDING')
                    const _InfoBar(icon: LucideIcons.clock, text: "Your message request is waiting. You can send 1 message until they accept."),
                  if (c?.theirRequestState == 'DECLINED') const _InfoBar(icon: LucideIcons.circleX, text: "They didn't accept your message request."),
                  Expanded(
                    child: Stack(children: [
                      Positioned.fill(child: ChatWallpaper(conversationId: _convId)),
                      _messageList(chat, thread, messages, pending, group),
                    ]),
                  ),
                  if (_picked != null) _PickedBar(bytes: _picked!.bytes, onCancel: () => setState(() => _picked = null), onSend: _sendPicked),
                  if (readOnly)
                    const _InfoBar(icon: LucideIcons.shieldCheck, text: "This is an official account. You can't reply here.")
                  else if (c?.blockedByMe == true)
                    _InfoBar(icon: LucideIcons.ban, text: 'You blocked $name. Unblock from the menu to message again.')
                  else if (c?.blockedMe == true)
                    const _InfoBar(icon: LucideIcons.ban, text: "You can't message this person.")
                  else
                    _Composer(
                      controller: _draft,
                      busy: _busy,
                      enabled: id != null,
                      onSend: _send,
                      onImage: () => _pickImage(group),
                    ),
                ]),
        );
      },
    );
  }

  Future<void> _answer(bool accept) async {
    if (_convId == null) return;
    try {
      await _chat.answerRequest(_convId!, accept);
      if (!mounted) return;
      if (!accept) Navigator.pop(context);
      showToast(context, accept ? 'Request accepted' : 'Request deleted');
    } catch (e) {
      if (mounted) showToast(context, chatErrorText(e, 'send'));
    }
  }

  Widget _messageList(ChatStore chat, Thread? thread, List<ChatMessage> messages, List<Outgoing> pending, bool group) {
    if (_convId == null || (thread == null) || (thread.loading && messages.isEmpty)) {
      return Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: P.gold)));
    }
    if (thread.error != null && messages.isEmpty) return _OpenError(text: thread.error!, onRetry: () => chat.retryThread(_convId!));
    // Newest at the bottom: a reversed list, so new messages and the keyboard keep the bottom in view
    final items = <Widget>[];
    for (final o in pending.reversed) {
      items.add(_PendingBubble(o: o, onRetry: () => chat.retry(o), onDiscard: () => chat.discard(o)));
    }
    for (var i = messages.length - 1; i >= 0; i--) {
      final m = messages[i];
      final mine = m.senderId != null && m.senderId == chat.myId;
      items.add(m.type == 'SYSTEM'
          ? _SystemCard(m: m)
          : _Bubble(m: m, mine: mine, from: group && !mine ? _memberName(m.senderId) : null, onHold: () => _hold(m, mine)));
      final prev = i > 0 ? messages[i - 1] : null;
      if (m.at != null && (prev?.at == null || !_sameDay(prev!.at!, m.at!))) items.add(_DayLabel(at: m.at!));
    }
    if (thread.loading) {
      items.add(Padding(padding: EdgeInsets.all(12), child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)))));
    } else if (thread.last && messages.isNotEmpty) {
      items.add(Padding(padding: const EdgeInsets.all(16), child: Text('This is the start of your chat.', textAlign: TextAlign.center, style: body(12, color: P.muted))));
    }
    if (messages.isEmpty && pending.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('👋', style: TextStyle(fontSize: 40)),
            const SizedBox(height: 8),
            Text('Say hi to start the chat.', style: body(14, color: P.muted)),
          ]),
        ),
      );
    }
    return ListView(controller: _scroll, reverse: true, padding: const EdgeInsets.fromLTRB(12, 12, 12, 8), children: items);
  }

  String? _memberName(String? id) => id == null ? null : 'User $id';

  static bool _sameDay(int a, int b) {
    final x = DateTime.fromMillisecondsSinceEpoch(a), y = DateTime.fromMillisecondsSinceEpoch(b);
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }
}

String _time(int? at) {
  if (at == null) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(at);
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

class _DayLabel extends StatelessWidget {
  final int at;
  const _DayLabel({required this.at});

  @override
  Widget build(BuildContext context) {
    final d = DateTime.fromMillisecondsSinceEpoch(at);
    final now = DateTime.now();
    final y = now.subtract(const Duration(days: 1));
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final text = d.year == now.year && d.month == now.month && d.day == now.day
        ? 'Today'
        : d.year == y.year && d.month == y.month && d.day == y.day
            ? 'Yesterday'
            : '${d.day} ${months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
        child: Text(text, style: body(11, weight: FontWeight.w700, color: P.muted)),
      ),
    );
  }
}

final _mineGradient = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.goldLight, P.goldDeep]);
final _mineText = P.onGold;
final _theirs = P.surface2;

BoxDecoration _bubbleBox(bool mine) => BoxDecoration(
      gradient: mine ? _mineGradient : null,
      color: mine ? null : _theirs,
      border: mine ? null : Border.all(color: P.fg(.05)),
      borderRadius: BorderRadius.only(
        topLeft: const Radius.circular(22),
        topRight: const Radius.circular(22),
        bottomLeft: Radius.circular(mine ? 22 : 6),
        bottomRight: Radius.circular(mine ? 6 : 22),
      ),
      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))],
    );

class _Bubble extends StatelessWidget {
  final ChatMessage m;
  final bool mine;
  final String? from;
  final VoidCallback onHold;
  const _Bubble({required this.m, required this.mine, this.from, required this.onHold});

  @override
  Widget build(BuildContext context) {
    // A room / game invite arrives as text with the invite mark: shown as its card with Join
    final inv = m.type == 'IMAGE' || m.type == 'VIEW_ONCE' ? null : parseInvite(m.text);
    if (inv != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
          GestureDetector(onLongPress: onHold, child: InviteCard(inv: inv, mine: mine)),
        ]),
      );
    }
    final fg = mine ? _mineText : P.cream;
    final image = m.type == 'IMAGE';
    final viewOnce = m.type == 'VIEW_ONCE';
    final content = viewOnce
        ? _ViewOnce(m: m, mine: mine)
        : image
            ? _ChatPhoto(conversationId: m.conversationId, messageId: m.id)
            : Text(m.text ?? '', style: body(14.5, color: fg, height: 1.3));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
        Flexible(
          child: GestureDetector(
            onLongPress: onHold,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
              child: Container(
                padding: image || viewOnce ? const EdgeInsets.all(5) : const EdgeInsets.fromLTRB(14, 8, 12, 7),
                decoration: _bubbleBox(mine),
                child: IntrinsicWidth(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    if (from != null) Padding(padding: EdgeInsets.only(left: image ? 6 : 0, bottom: 2), child: Text(from!, style: body(11.5, weight: FontWeight.w800, color: P.gold))),
                    content,
                    Padding(
                      padding: EdgeInsets.only(top: 2, right: image || viewOnce ? 6 : 0),
                      child: Text(_time(m.at), textAlign: TextAlign.right, style: body(10, color: mine ? _mineText.withValues(alpha: .55) : P.cream.withValues(alpha: .4))),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// A chat photo through the protected endpoint, opened full screen on tap.
class _ChatPhoto extends StatefulWidget {
  final String conversationId, messageId;
  const _ChatPhoto({required this.conversationId, required this.messageId});

  @override
  State<_ChatPhoto> createState() => _ChatPhotoState();
}

class _ChatPhotoState extends State<_ChatPhoto> {
  late Future<Uint8List> _f = loadChatPhoto(widget.conversationId, widget.messageId);

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: 210,
          child: FutureBuilder<Uint8List>(
            future: _f,
            builder: (context, snap) {
              if (snap.hasError) {
                return GestureDetector(
                  onTap: () => setState(() => _f = loadChatPhoto(widget.conversationId, widget.messageId)),
                  child: Container(
                    height: 130,
                    color: Colors.black26,
                    alignment: Alignment.center,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(LucideIcons.circleAlert, size: 20, color: P.cream),
                      const SizedBox(height: 4),
                      Text(snap.error is Exception ? chatErrorText(snap.error!, 'load') : "Couldn't load the image.", textAlign: TextAlign.center, style: body(11.5)),
                      Text('Try again', style: body(11.5, weight: FontWeight.w800).copyWith(decoration: TextDecoration.underline)),
                    ]),
                  ),
                );
              }
              if (!snap.hasData || snap.data!.isEmpty) return Container(height: 160, color: P.fg(.08));
              final bytes = snap.data!;
              return GestureDetector(
                onTap: () => _showPhoto(context, bytes),
                child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 280), child: Image.memory(bytes, fit: BoxFit.cover, width: 210, gaplessPlayback: true)),
              );
            },
          ),
        ),
      );
}

void _showPhoto(BuildContext context, Uint8List bytes, {String? note}) => Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      pageBuilder: (context, _, _) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          Positioned.fill(child: InteractiveViewer(maxScale: 5, child: Center(child: Image.memory(bytes)))),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            right: 12,
            child: IconButton(icon: const Icon(LucideIcons.x, color: Colors.white), onPressed: () => Navigator.pop(context)),
          ),
          if (note != null)
            Positioned(left: 0, right: 0, bottom: MediaQuery.paddingOf(context).bottom + 40, child: Text(note, textAlign: TextAlign.center, style: body(12, weight: FontWeight.w700, color: Colors.white70))),
        ]),
      ),
    ));

class _ViewOnce extends StatefulWidget {
  final ChatMessage m;
  final bool mine;
  const _ViewOnce({required this.m, required this.mine});

  @override
  State<_ViewOnce> createState() => _ViewOnceState();
}

class _ViewOnceState extends State<_ViewOnce> {
  bool _busy = false;
  bool _gone = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      final bytes = await openViewOnce(widget.m.conversationId, widget.m.id);
      if (!mounted) return;
      setState(() => _gone = true);
      _showPhoto(context, bytes, note: 'Band karte hi yeh photo hamesha ke liye chali jaayegi');
    } catch (e) {
      if (mounted) {
        setState(() => _gone = true);
        showToast(context, e is Exception ? chatErrorText(e, 'open') : 'Photo abhi nahi khuli. Phir try karo.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _gone ? 'OPENED' : widget.m.viewOnce ?? 'SENT';
    final canOpen = !widget.mine && state == 'SENT';
    final fg = widget.mine ? _mineText : P.cream;
    final label = widget.mine
        ? (state == 'OPENED' ? 'Khul gayi' : state == 'EXPIRED' ? 'Expire ho gayi' : 'Bheji gayi · abhi nahi khuli')
        : (state == 'OPENED' ? 'Dekh li' : state == 'EXPIRED' ? 'Expire ho gayi' : _busy ? 'Khul rahi hai…' : 'Kholne ke liye tap karo');
    return GestureDetector(
      onTap: canOpen && !_busy ? _open : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: fg.withValues(alpha: state == 'SENT' ? 1 : .3), width: 2)),
            child: _busy ? Padding(padding: const EdgeInsets.all(9), child: CircularProgressIndicator(strokeWidth: 2, color: fg)) : Icon(LucideIcons.eye, size: 16, color: fg),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('View once photo', style: body(13.5, weight: FontWeight.w800, color: fg)),
            Text(label, style: body(11.5, color: fg.withValues(alpha: .7))),
          ]),
        ]),
      ),
    );
  }
}

/// A Sarpanch / Munshi ji message: a card with a title and an action button.
class _SystemCard extends StatelessWidget {
  final ChatMessage m;
  const _SystemCard({required this.m});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(gradient: P.maroonGradient, borderRadius: BorderRadius.circular(20), border: Border.all(color: P.gold.withValues(alpha: .35))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.verified, size: 16, color: P.gold),
            const SizedBox(width: 6),
            Expanded(child: Text(m.title ?? 'Sarpanch', style: display(15, color: P.gold))),
            Text(_time(m.at), style: body(10, color: P.cream.withValues(alpha: .5))),
          ]),
          if ((m.text ?? '').isNotEmpty) ...[const SizedBox(height: 6), Text(m.text!, style: body(13.5, height: 1.35))],
          if (m.actionLabel != null && m.actionUrl != null) ...[
            const SizedBox(height: 10),
            GoldButton(m.actionLabel!, onPressed: () => openAction(context, m.actionUrl)),
          ],
        ]),
      );
}

class _PendingBubble extends StatelessWidget {
  final Outgoing o;
  final VoidCallback onRetry, onDiscard;
  const _PendingBubble({required this.o, required this.onRetry, required this.onDiscard});

  @override
  Widget build(BuildContext context) {
    final status = switch (o.status) {
      'sending' => Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: _mineText)),
          const SizedBox(width: 6),
          Text(o.viewOnce ? 'View once bhej rahe hain…' : 'Sending…', style: body(11, color: _mineText)),
        ]),
      'checking' => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(LucideIcons.shieldCheck, size: 12, color: _mineText),
          const SizedBox(width: 6),
          Text('Check ho rahi hai…', style: body(11, color: _mineText)),
        ]),
      _ => Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text(o.error ?? 'Not sent', style: body(11, weight: FontWeight.w700, color: const Color(0xFF8B1A22)))),
          const SizedBox(width: 8),
          GestureDetector(onTap: onRetry, child: Text('Retry', style: body(11, weight: FontWeight.w900, color: _mineText).copyWith(decoration: TextDecoration.underline))),
          const SizedBox(width: 8),
          GestureDetector(onTap: onDiscard, child: Icon(LucideIcons.x, size: 14, color: _mineText)),
        ]),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Flexible(
          child: Opacity(
            opacity: o.status == 'failed' ? 1 : .7,
            child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
              padding: o.image ? const EdgeInsets.all(5) : const EdgeInsets.fromLTRB(14, 8, 12, 7),
              decoration: _bubbleBox(true),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                if (o.image && o.bytes != null)
                  ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.memory(o.bytes!, width: 200, height: 200, fit: BoxFit.cover))
                else
                  Text(o.text ?? '', style: body(14.5, color: _mineText, height: 1.3)),
                const SizedBox(height: 3),
                Padding(padding: EdgeInsets.symmetric(horizontal: o.image ? 6 : 0), child: status),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final bool busy, enabled;
  final VoidCallback onSend, onImage;
  const _Composer({required this.controller, required this.busy, required this.enabled, required this.onSend, required this.onImage});

  @override
  Widget build(BuildContext context) {
    final canSend = enabled && !busy && controller.text.trim().isNotEmpty;
    return Container(
      padding: EdgeInsets.fromLTRB(10, 8, 10, 8 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(color: P.ink, border: Border(top: BorderSide(color: P.line))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        RoundIconButton(icon: LucideIcons.imagePlus, label: 'Send a photo', onTap: enabled ? onImage : null, size: 44),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(22), border: Border.all(color: P.lineStrong)),
            child: TextField(
              controller: controller,
              enabled: enabled,
              minLines: 1,
              maxLines: 5,
              maxLength: chatTextMax,
              textCapitalization: TextCapitalization.sentences,
              style: body(14.5),
              cursorColor: P.gold,
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                counterText: '',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                hintText: 'Message',
                hintStyle: body(14.5, color: P.muted),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: canSend ? onSend : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: canSend ? P.goldGradient : null,
              color: canSend ? null : P.surface2,
              boxShadow: canSend ? [BoxShadow(color: const Color(0x1F000000), offset: Offset(0, 3))] : null,
            ),
            child: busy
                ? Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2, color: P.onGold))
                : Icon(LucideIcons.sendHorizontal, size: 19, color: canSend ? P.onGold : P.muted),
          ),
        ),
      ]),
    );
  }
}

class _PickedBar extends StatelessWidget {
  final Uint8List bytes;
  final VoidCallback onCancel;
  final void Function(bool viewOnce) onSend;
  const _PickedBar({required this.bytes, required this.onCancel, required this.onSend});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: P.surface, border: Border(top: BorderSide(color: P.line))),
        child: Row(children: [
          ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(bytes, width: 56, height: 56, fit: BoxFit.cover)),
          const SizedBox(width: 10),
          Expanded(child: Text('Send this photo?', style: body(13.5, weight: FontWeight.w700))),
          IconButton(onPressed: onCancel, icon: Icon(LucideIcons.x, size: 18, color: P.muted)),
          OutlinedButton.icon(
            onPressed: () => onSend(true),
            style: OutlinedButton.styleFrom(side: BorderSide(color: P.gold.withValues(alpha: .5)), shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 10)),
            icon: Icon(LucideIcons.eye, size: 14, color: P.gold),
            label: Text('View once', style: body(12, weight: FontWeight.w800, color: P.gold)),
          ),
          const SizedBox(width: 6),
          GoldButton('Send', onPressed: () => onSend(false)),
        ]),
      );
}

class _RequestBar extends StatelessWidget {
  final String name;
  final void Function(bool accept) onAnswer;
  const _RequestBar({required this.name, required this.onAnswer});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(colors: [const Color(0xFF7B5CFF).withValues(alpha: .22), P.coral.withValues(alpha: .1)]),
          border: Border.all(color: const Color(0xFF7B5CFF).withValues(alpha: .3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$name wants to message you', style: body(14, weight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text("You aren't friends yet. Accept to move this chat to your list.", style: body(12, color: P.muted)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => onAnswer(false),
                style: OutlinedButton.styleFrom(side: BorderSide(color: P.lineStrong), shape: const StadiumBorder(), minimumSize: const Size.fromHeight(42)),
                child: Text('Delete', style: body(13.5, weight: FontWeight.w800, color: P.coral)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: GoldButton('Accept', expand: true, onPressed: () => onAnswer(true))),
          ]),
        ]),
      );
}

class _InfoBar extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoBar({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + (icon == LucideIcons.clock || icon == LucideIcons.circleX ? 0 : MediaQuery.paddingOf(context).bottom)),
        decoration: BoxDecoration(color: P.surface, border: Border(top: BorderSide(color: P.line), bottom: BorderSide(color: P.line))),
        child: Row(children: [
          Icon(icon, size: 16, color: P.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: body(12.5, color: P.cream.withValues(alpha: .8)))),
        ]),
      );
}

class _OpenError extends StatelessWidget {
  final String text;
  final VoidCallback onRetry;
  const _OpenError({required this.text, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(LucideIcons.circleAlert, size: 28, color: P.coral),
            const SizedBox(height: 10),
            Text(text, textAlign: TextAlign.center, style: body(14, color: P.cream.withValues(alpha: .85))),
            const SizedBox(height: 14),
            GoldButton('Try again', onPressed: onRetry),
          ]),
        ),
      );
}
