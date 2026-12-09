/// Group chats and chat backgrounds (components/chat/ChatGroups.tsx, lib/api/chat.ts groups, lib/app/chat-wallpaper.ts):
///  - openCreateGroup: a name and the people to add (your chats, or search by ID or name).
///  - openGroupInfo: members (online, roles), and for the owner and admins: add, remove, make admin, rename, group
///    photo. Everyone can mute, set a chat background, clear the chat or leave.
///  - Chat backgrounds: a picture from your gallery, kept on this device for that chat only.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/chat/data/chat_api.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/discover/data/search_api.dart' show searchUsers;
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/person_sheet.dart' show showPersonSheet;
import 'package:panchayat/shared/widgets/net_image.dart';

/* ---------------------------------- data ---------------------------------- */

class GroupMember {
  final String userId, publicId, name, role; // OWNER | ADMIN | MEMBER
  final String? avatarUrl, lastSeenAt;
  final bool online;
  const GroupMember(this.userId, this.publicId, this.name, this.avatarUrl, this.role, this.online, this.lastSeenAt);
}

class GroupInfo {
  final String conversationId, name, myRole;
  final String? imageUrl;
  final bool muted;
  final List<GroupMember> members;
  const GroupInfo(this.conversationId, this.name, this.imageUrl, this.myRole, this.muted, this.members);

  GroupInfo withMuted(bool m) => GroupInfo(conversationId, name, imageUrl, myRole, m, members);

  static GroupInfo? read(dynamic raw) {
    final d = obj(raw);
    final id = d == null ? null : str(d['conversationId']);
    if (d == null || id == null) return null;
    String role(dynamic v) => v == 'OWNER' || v == 'ADMIN' ? v as String : 'MEMBER';
    return GroupInfo(id, str(d['name']) ?? 'Group', str(d['imageUrl']), role(d['myRole']), d['muted'] == true, [
      for (final m in listOf(d['members']))
        if (obj(m) case final o? when str(o['userId']) != null)
          GroupMember(str(o['userId'])!, str(o['publicId']) ?? '', str(o['name']) ?? 'User ${str(o['publicId']) ?? ''}', str(o['avatarUrl']), role(o['role']), o['online'] == true, str(o['lastSeenAt'])),
    ]);
  }
}

String _conv(String id) => '/api/v1/chat/conversations/${Uri.encodeComponent(id)}';
Future<GroupInfo?> _groupCall(String path, String method, [Object? body]) async =>
    GroupInfo.read(await Api.instance.call(path, method: method, auth: true, forbiddenIsAccess: true, body: body));

Future<GroupInfo> createGroup(String name, List<String> memberIds) async {
  final g = await _groupCall('/api/v1/chat/groups', 'POST', {'name': name, 'memberIds': memberIds});
  if (g == null) throw ApiError("The group was made, but the answer couldn't be read.", 200, ApiErrorCode.http);
  return g;
}

Future<GroupInfo?> getGroupInfo(String id) => _groupCall('${_conv(id)}/info', 'GET');
Future<GroupInfo?> renameGroup(String id, String name) => _groupCall(_conv(id), 'PATCH', {'name': name});
Future<GroupInfo?> setGroupImage(String id, List<int> bytes) async => GroupInfo.read(await Api.instance.call('${_conv(id)}/image',
    method: 'POST', auth: true, forbiddenIsAccess: true, files: [UploadFile('file', bytes, 'group.jpg')], timeout: const Duration(seconds: 60)));
Future<GroupInfo?> removeGroupImage(String id) => _groupCall('${_conv(id)}/image', 'DELETE');
Future<GroupInfo?> addGroupMembers(String id, List<String> userIds) => _groupCall('${_conv(id)}/members', 'POST', {'userIds': userIds});
Future<void> removeGroupMember(String id, String userId) => Api.instance.call('${_conv(id)}/members/${Uri.encodeComponent(userId)}', method: 'DELETE', auth: true, forbiddenIsAccess: true);
Future<GroupInfo?> setGroupAdmin(String id, String userId, bool on) => _groupCall('${_conv(id)}/admins/${Uri.encodeComponent(userId)}', 'PUT', {'on': on});

/* ------------------------------ chat backgrounds ----------------------------- */

String _bgKey(String id) => 'panchayat.chatBg.$id';

/// Tells open chats that a background changed (the conversation id).
final chatWallpaperChanged = ValueNotifier<String?>(null);

Future<Uint8List?> getChatWallpaper(String? conversationId) async {
  if (conversationId == null) return null;
  final s = (await SharedPreferences.getInstance()).getString(_bgKey(conversationId));
  if (s == null) return null;
  try {
    return base64Decode(s.contains(',') ? s.substring(s.indexOf(',') + 1) : s);
  } catch (_) {
    return null;
  }
}

Future<void> clearChatWallpaper(String conversationId) async {
  await (await SharedPreferences.getInstance()).remove(_bgKey(conversationId));
  chatWallpaperChanged.value = '$conversationId#${DateTime.now().millisecondsSinceEpoch}';
}

/// Picks a picture from the gallery, shrinks it and keeps it for this chat. False when nothing was picked.
Future<bool> pickChatWallpaper(String conversationId) async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 960, maxHeight: 960, imageQuality: 72);
  if (x == null) return false;
  final bytes = await x.readAsBytes();
  if (bytes.length > 15 * 1024 * 1024) throw ApiError('That picture is too big. Pick one under 15 MB.', 0, ApiErrorCode.http);
  await (await SharedPreferences.getInstance()).setString(_bgKey(conversationId), 'data:image/jpeg;base64,${base64Encode(bytes)}');
  chatWallpaperChanged.value = '$conversationId#${DateTime.now().millisecondsSinceEpoch}';
  return true;
}

/// The chat's background picture behind the messages, darkened like the web's.
class ChatWallpaper extends StatefulWidget {
  final String? conversationId;
  const ChatWallpaper({super.key, required this.conversationId});

  @override
  State<ChatWallpaper> createState() => _ChatWallpaperState();
}

class _ChatWallpaperState extends State<ChatWallpaper> {
  Uint8List? _img;

  @override
  void initState() {
    super.initState();
    _load();
    chatWallpaperChanged.addListener(_changed);
  }

  @override
  void didUpdateWidget(ChatWallpaper old) {
    super.didUpdateWidget(old);
    if (old.conversationId != widget.conversationId) _load();
  }

  @override
  void dispose() {
    chatWallpaperChanged.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if ((chatWallpaperChanged.value ?? '').startsWith('${widget.conversationId}#')) _load();
  }

  Future<void> _load() async {
    final b = await getChatWallpaper(widget.conversationId);
    if (mounted) setState(() => _img = b);
  }

  @override
  Widget build(BuildContext context) {
    final img = _img;
    if (img == null) return const SizedBox.shrink();
    return Stack(fit: StackFit.expand, children: [
      Image.memory(img, fit: BoxFit.cover, gaplessPlayback: true),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x73080610), Color(0x8C080610)]))),
    ]);
  }
}

/* --------------------------------- picking --------------------------------- */

typedef _Pick = ({String id, String name, String? avatarUrl});

class _PeoplePicker extends StatefulWidget {
  final List<_Pick> picked;
  final ValueChanged<_Pick> onToggle;
  final List<String> exclude;
  const _PeoplePicker({required this.picked, required this.onToggle, this.exclude = const []});

  @override
  State<_PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<_PeoplePicker> {
  final _q = TextEditingController();
  List<_Pick>? _found;
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _run(String myId) async {
    if (_q.text.trim().length < 2 || _busy) return;
    setState(() => (_busy = true, _error = ''));
    try {
      final users = await searchUsers(_q.text);
      if (mounted) setState(() => _found = [for (final u in users) if (u.id != myId && !widget.exclude.contains(u.id)) (id: u.id, name: u.name, avatarUrl: u.avatarUrl)]);
    } catch (e) {
      if (mounted) setState(() => _error = errOr(e, "Search didn't work."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = ChatScope.maybeRead(context);
    final myId = chat?.myId ?? '';
    final recent = <_Pick>[
      for (final c in chat?.inbox ?? const <ChatConversation>[])
        if (!c.group && c.otherUserId != null && c.otherUserId != myId && !widget.exclude.contains(c.otherUserId) && !c.systemConversation && !c.official)
          (id: c.otherUserId!, name: c.otherName ?? 'User ${c.otherPublicId ?? ''}', avatarUrl: c.otherAvatarUrl),
    ].take(20).toList();
    final list = _found ?? recent;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _q,
            maxLength: 40,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _run(myId),
            style: body(14, color: P.cream),
            decoration: InputDecoration(counterText: '', hintText: 'Search by ID or name', prefixIcon: Icon(LucideIcons.search, size: 16, color: P.muted)),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: _q.text.trim().length < 2 || _busy ? null : () => _run(myId),
          child: Opacity(
            opacity: _q.text.trim().length < 2 || _busy ? .5 : 1,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: P.fg(.08), borderRadius: BorderRadius.circular(16)),
              child: _busy ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: P.cream)) : Text('Search', style: body(13, weight: FontWeight.w700, color: P.cream)),
            ),
          ),
        ),
      ]),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: body(12, color: P.coral))),
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(_found != null ? 'RESULTS' : 'YOUR CHATS', style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: .6)),
      ),
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .38),
        child: list.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(_found != null ? 'No one found.' : 'Search for people by their ID or name.', textAlign: TextAlign.center, style: body(12.5, color: P.muted)),
              )
            : ListView(shrinkWrap: true, children: [
                for (final p in list)
                  InkWell(
                    onTap: () => widget.onToggle(p),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(children: [
                        Avatar(url: p.avatarUrl, size: 40),
                        const SizedBox(width: 12),
                        Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600, color: P.cream))),
                        _Check(on: widget.picked.any((x) => x.id == p.id)),
                      ]),
                    ),
                  ),
              ]),
      ),
    ]);
  }
}

class _Check extends StatelessWidget {
  final bool on;
  const _Check({required this.on});
  @override
  Widget build(BuildContext context) => Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(shape: BoxShape.circle, color: on ? P.cream : null, border: Border.all(color: on ? P.cream : P.lineStrong)),
        child: on ? Icon(LucideIcons.check, size: 14, color: P.ink) : null,
      );
}

class _Chips extends StatelessWidget {
  final List<_Pick> picked;
  final ValueChanged<String> onRemove;
  const _Chips({required this.picked, required this.onRemove});
  @override
  Widget build(BuildContext context) => picked.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in picked)
              Container(
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                decoration: BoxDecoration(color: P.fg(.08), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(p.name, style: body(12, weight: FontWeight.w600, color: P.cream)),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: () => onRemove(p.id),
                    child: Container(width: 20, height: 20, decoration: BoxDecoration(shape: BoxShape.circle, color: P.fg(.12)), child: Icon(LucideIcons.x, size: 12, color: P.cream)),
                  ),
                ]),
              ),
          ]),
        );
}

/* -------------------------------- new group -------------------------------- */

Future<void> openCreateGroup(BuildContext context) {
  final store = ChatScope.maybeRead(context);
  return openSheet<void>(context, title: 'New group', tall: true, builder: (_) => store == null ? const _CreateGroup() : ChatScope(store: store, child: const _CreateGroup()));
}

class _CreateGroup extends StatefulWidget {
  const _CreateGroup();
  @override
  State<_CreateGroup> createState() => _CreateGroupState();
}

class _CreateGroupState extends State<_CreateGroup> {
  final _name = TextEditingController();
  final _picked = <_Pick>[];
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Give the group a name.');
    if (_picked.isEmpty) return setState(() => _error = 'Add at least one person.');
    setState(() => (_busy = true, _error = ''));
    try {
      final g = await createGroup(_name.text.trim(), [for (final p in _picked) p.id]);
      if (!mounted) return;
      final store = ChatScope.maybeRead(context);
      await store?.loadInbox(force: true);
      if (!mounted) return;
      final nav = Navigator.of(context);
      showToast(context, '${g.name} is ready');
      nav.pop();
      if (nav.context.mounted) openChatWith(nav.context, conversationId: g.conversationId, name: g.name, avatarUrl: g.imageUrl);
    } catch (e) {
      if (mounted) setState(() => _error = errOr(e, "Couldn't make the group."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('GROUP NAME', style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: .6)),
          const SizedBox(height: 4),
          TextField(controller: _name, maxLength: 60, style: body(14, color: P.cream), decoration: const InputDecoration(counterText: '', hintText: 'e.g. Chai Adda Gang')),
          const SizedBox(height: 12),
          _Chips(picked: _picked, onRemove: (id) => setState(() => _picked.removeWhere((x) => x.id == id))),
          _PeoplePicker(
            picked: _picked,
            onToggle: (p) => setState(() => _picked.any((x) => x.id == p.id) ? _picked.removeWhere((x) => x.id == p.id) : _picked.add(p)),
          ),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: body(12.5, weight: FontWeight.w600, color: P.coral))),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _busy ? null : _create,
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: P.cream, borderRadius: BorderRadius.circular(99)),
              child: _busy
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: P.ink))
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(LucideIcons.users, size: 16, color: P.ink),
                      const SizedBox(width: 8),
                      Text('Create group${_picked.isNotEmpty ? ' (${_picked.length + 1})' : ''}', style: body(15, weight: FontWeight.w700, color: P.ink)),
                    ]),
            ),
          ),
        ]),
      );
}

/* -------------------------------- group info -------------------------------- */

/// The group's info sheet. Pops the conversation too when you leave.
Future<void> openGroupInfo(BuildContext context, ChatConversation c) {
  final store = ChatScope.maybeRead(context);
  final page = Navigator.of(context);
  return openSheet<void>(
    context,
    title: c.otherName ?? 'Group',
    tall: true,
    builder: (_) {
      final w = _GroupInfo(conversationId: c.id, onLeft: () => page.pop());
      return store == null ? w : ChatScope(store: store, child: w);
    },
  );
}

class _GroupInfo extends StatefulWidget {
  final String conversationId;
  final VoidCallback onLeft;
  const _GroupInfo({required this.conversationId, required this.onLeft});

  @override
  State<_GroupInfo> createState() => _GroupInfoState();
}

class _GroupInfoState extends State<_GroupInfo> {
  GroupInfo? _g;
  String? _busy;
  bool _adding = false, _renaming = false, _hasBg = false;
  final _picked = <_Pick>[];
  final _name = TextEditingController();
  String _error = '';

  String get _id => widget.conversationId;

  @override
  void initState() {
    super.initState();
    _load();
    getChatWallpaper(_id).then((b) => mounted ? setState(() => _hasBg = b != null) : null);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final g = await getGroupInfo(_id);
      if (!mounted || g == null) return;
      setState(() => _g = g);
      ChatScope.maybeRead(context)?.watchPresence([for (final m in g.members) m.userId]);
    } catch (e) {
      if (mounted) setState(() => _error = errOr(e, "Couldn't load the group."));
    }
  }

  Future<bool> _run(String key, Future<Object?> Function() f, [String? ok]) async {
    if (_busy != null) return false;
    setState(() => _busy = key);
    try {
      final r = await f();
      if (!mounted) return true;
      if (r is GroupInfo) setState(() => _g = r);
      ChatScope.maybeRead(context)?.loadInbox(force: true);
      if (ok != null) showToast(context, ok);
      return true;
    } catch (e) {
      if (mounted) showToast(context, errOr(e, "That didn't work."));
      return false;
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 85);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    await _run('photo', () => setGroupImage(_id, bytes), 'Group photo updated');
  }

  Widget _tile(IconData icon, String label, VoidCallback? onTap, {bool danger = false}) => Expanded(
        child: GestureDetector(
          onTap: _busy != null ? null : onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
            child: Column(children: [
              Icon(icon, size: 20, color: danger ? P.coral : P.cream),
              const SizedBox(height: 4),
              Text(label, style: body(12, weight: FontWeight.w600, color: danger ? P.coral : P.cream)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final g = _g;
    if (g == null) {
      return Padding(padding: const EdgeInsets.all(32), child: _error.isNotEmpty ? Text(_error, textAlign: TextAlign.center, style: body(13, color: P.coral)) : const Spinner());
    }
    final chat = ChatScope.maybeRead(context);
    final me = chat?.myId;
    final mine = g.myRole;
    final canManage = mine == 'OWNER' || mine == 'ADMIN';
    bool canRemove(GroupMember m) => m.userId != me && (mine == 'OWNER' || (mine == 'ADMIN' && m.role == 'MEMBER'));
    bool online(GroupMember m) => chat?.presence[m.userId]?.online ?? m.online;
    final onlineCount = g.members.where(online).length;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Group · ${g.members.length} members · $onlineCount online', style: body(12.5, color: P.muted)),
        const SizedBox(height: 12),
        Row(children: [
          Container(
            width: 64,
            height: 64,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(shape: BoxShape.circle, color: P.fg(.08)),
            child: g.imageUrl != null ? netImage(cacheWidth: 360, g.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => Icon(LucideIcons.users, size: 28, color: P.cream)) : Icon(LucideIcons.users, size: 28, color: P.cream),
          ),
          const SizedBox(width: 12),
          if (canManage)
            Expanded(
              child: Wrap(spacing: 8, runSpacing: 6, children: [
                GestureDetector(
                  onTap: _busy != null ? null : _photo,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.line)),
                    child: Text(g.imageUrl != null ? 'Change group photo' : 'Add group photo', style: body(12.5, weight: FontWeight.w600, color: P.cream)),
                  ),
                ),
                if (g.imageUrl != null)
                  GestureDetector(
                    onTap: _busy != null ? null : () => _run('photo', () => removeGroupImage(_id), 'Group photo removed'),
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), child: Text('Remove', style: body(12.5, weight: FontWeight.w600, color: P.coral))),
                  ),
              ]),
            ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          _tile(g.muted ? LucideIcons.bell : LucideIcons.bellOff, g.muted ? 'Unmute' : 'Mute', () => _run('mute', () async {
                await setChatMuted(_id, !g.muted);
                return g.withMuted(!g.muted);
              }, g.muted ? 'Alerts on' : 'Muted')),
          const SizedBox(width: 8),
          if (canManage) _tile(LucideIcons.userPlus, 'Add people', () => setState(() => (_adding = !_adding, _renaming = false))) else const Spacer(),
          const SizedBox(width: 8),
          if (canManage)
            _tile(LucideIcons.pencil, 'Rename', () => setState(() {
                  _renaming = !_renaming;
                  _adding = false;
                  _name.text = g.name;
                }))
          else
            const Spacer(),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          _tile(LucideIcons.image, 'Chat background', () async {
            try {
              if (await pickChatWallpaper(_id) && mounted) {
                setState(() => _hasBg = true);
                showToast(context, 'Background set');
              }
            } catch (e) {
              if (mounted) showToast(context, errOr(e, "Couldn't set that background."));
            }
          }),
          const SizedBox(width: 8),
          _tile(LucideIcons.eraser, 'Clear chat', () async {
            if (!await confirmDialog(context, 'Clear chat?', 'Clear all messages in this group? Other members will still have them.', 'Clear')) return;
            await _run('clear', () async {
              await clearChat(_id);
              chat?.clearedLocally(_id);
              return null;
            }, 'Chat cleared');
            if (mounted) Navigator.of(context).pop();
          }, danger: true),
        ]),
        if (_hasBg)
          GestureDetector(
            onTap: () async {
              await clearChatWallpaper(_id);
              if (!mounted) return;
              setState(() => _hasBg = false);
              showToast(context, 'Background removed');
            },
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Remove background', textAlign: TextAlign.center, style: body(12, weight: FontWeight.w600, color: P.muted))),
          ),
        if (_renaming) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: _name, maxLength: 60, autofocus: true, style: body(14, color: P.cream), decoration: const InputDecoration(counterText: '', hintText: 'Group name'))),
            const SizedBox(width: 8),
            GoldButton('Save', onPressed: _busy != null || _name.text.trim().isEmpty
                ? null
                : () async {
                    if (await _run('rename', () => renameGroup(_id, _name.text.trim()), 'Group renamed') && mounted) setState(() => _renaming = false);
                  }),
          ]),
        ],
        if (_adding) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: P.fg(.03), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Chips(picked: _picked, onRemove: (id) => setState(() => _picked.removeWhere((x) => x.id == id))),
              _PeoplePicker(
                picked: _picked,
                exclude: [for (final m in g.members) m.userId],
                onToggle: (p) => setState(() => _picked.any((x) => x.id == p.id) ? _picked.removeWhere((x) => x.id == p.id) : _picked.add(p)),
              ),
              const SizedBox(height: 12),
              GoldButton('Add ${_picked.isEmpty ? '' : '${_picked.length} '}to the group', expand: true, onPressed: _picked.isEmpty || _busy != null
                  ? null
                  : () async {
                      final n = _picked.length;
                      if (await _run('add', () => addGroupMembers(_id, [for (final p in _picked) p.id]), '$n added') && mounted) {
                        setState(() {
                          _picked.clear();
                          _adding = false;
                        });
                      }
                    }),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        for (final m in g.members)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: P.line))),
            child: Row(children: [
              GestureDetector(
                onTap: m.userId == me
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        showPersonSheet(context, userId: m.userId, name: m.name, avatarUrl: m.avatarUrl);
                      },
                child: Stack(children: [
                  Avatar(url: m.avatarUrl, size: 42),
                  if (online(m)) const Positioned(right: 0, bottom: 0, child: OnlineDot(size: 12)),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(m.userId == me ? 'You' : m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600, color: P.cream))),
                    if (m.role != 'MEMBER') ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(color: m.role == 'OWNER' ? P.gold.withValues(alpha: .15) : P.fg(.08), borderRadius: BorderRadius.circular(4)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(m.role == 'OWNER' ? LucideIcons.crown : LucideIcons.shield, size: 10, color: m.role == 'OWNER' ? P.gold : P.cream),
                          const SizedBox(width: 2),
                          Text(m.role == 'OWNER' ? 'Owner' : 'Admin', style: body(10, weight: FontWeight.w700, color: m.role == 'OWNER' ? P.gold : P.cream)),
                        ]),
                      ),
                    ],
                  ]),
                  Text(
                    () {
                      final st = presenceText(chat?.presence[m.userId] ?? Presence(m.online, m.lastSeenAt));
                      return st.isNotEmpty ? st : 'ID ${m.publicId}';
                    }(),
                    style: body(11.5, color: P.muted),
                  ),
                ]),
              ),
              if (mine == 'OWNER' && m.userId != me)
                _round(m.role == 'ADMIN' ? LucideIcons.shieldOff : LucideIcons.shield, () => _run('admin-${m.userId}', () => setGroupAdmin(_id, m.userId, m.role != 'ADMIN'), m.role == 'ADMIN' ? '${m.name} is no longer an admin' : '${m.name} is now an admin')),
              if (canRemove(m)) ...[
                const SizedBox(width: 6),
                _round(LucideIcons.userMinus, () => _run('rm-${m.userId}', () async {
                      await removeGroupMember(_id, m.userId);
                      return getGroupInfo(_id);
                    }, '${m.name} removed'), danger: true),
              ],
            ]),
          ),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: _busy != null || me == null
              ? null
              : () async {
                  if (!await confirmDialog(context, 'Leave ${g.name}?', "You won't get its messages any more.", 'Leave')) return;
                  if (await _run('leave', () async {
                        await removeGroupMember(_id, me);
                        return null;
                      }, 'You left ${g.name}') &&
                      mounted) {
                    Navigator.of(context).pop();
                    widget.onLeft();
                  }
                },
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(LucideIcons.logOut, size: 16, color: P.coral),
              const SizedBox(width: 8),
              Text('Leave group', style: body(14, weight: FontWeight.w700, color: P.coral)),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _round(IconData icon, VoidCallback onTap, {bool danger = false}) => GestureDetector(
        onTap: _busy != null ? null : onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(shape: BoxShape.circle, color: danger ? P.coral.withValues(alpha: .1) : P.fg(.07)),
          child: Icon(icon, size: 16, color: danger ? P.coral : P.cream),
        ),
      );
}
