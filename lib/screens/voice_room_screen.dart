/// The live voice room, laid out like the web app (components/rooms/VoiceRoom.tsx and RoomParts.tsx): the top bar
/// with the room pill and live count, the owner and partner seats over rows of seat pairs, the room chat, and the
/// control bar (speaker, mic, chat, emoji, room menu, gifts).
library;

import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/room_api.dart';
import '../api/voice_rooms_api.dart';
import '../format.dart';
import '../main.dart';
import '../state/room_media.dart';
import '../state/room_session.dart';
import '../theme.dart';
import '../widgets/badges.dart';
import '../widgets/emotes.dart';
import 'room_settings.dart';
import 'room_tools.dart';
import 'games/duo_screen.dart' show DuoStartScreen;
import 'games/jackaroo_screen.dart' show JackarooScreen;
import 'games/ludo_screen.dart' show LudoScreen;
import 'games/rmcs_screen.dart' show RmcsTableScreen;
import 'games/web_game_screen.dart' show WebGameScreen;
import '../widgets/common.dart';
import '../widgets/gift_overlay.dart';
import '../widgets/kit.dart';
import '../widgets/person_sheet.dart';
import '../widgets/red_packet.dart';
import '../widgets/red_packet_banner.dart';
import '../widgets/room_backdrop.dart';
import '../widgets/room_music.dart';
import '../widgets/room_pk.dart';
import '../widgets/watch_together.dart';
import '../widgets/kharidari.dart';
import '../widgets/room_treasure.dart';
import '../widgets/room_cover.dart';
import 'chat_screen.dart';

const _speak = Color(0xFF6FE0A6);

/// Opens a room: joins it (asking for the password first when it has one), or goes back into the room you're in.
Future<void> openRoom(BuildContext context, VoiceRoom room) async {
  final cur = RoomSession.current.value;
  final myId = SessionScope.of(context).profile?.id ?? '';
  if (cur != null && cur.room.id == room.id) {
    _push(context, cur);
    return;
  }
  if (cur != null) {
    final ok = await confirmDialog(context, 'Switch rooms?', 'You will leave ${cur.room.name}.', 'Switch');
    if (!ok || !context.mounted) return;
    await cur.leave();
    if (!context.mounted) return;
  }
  String? password;
  if (room.hasPassword && room.ownerId != myId) {
    password = await _askPassword(context);
    if (password == null || !context.mounted) return;
  }
  final s = RoomSession(room, myId);
  unawaited(s.start(password: password));
  _push(context, s);
}

void _push(BuildContext context, RoomSession s) {
  final chat = ChatScope.read(context);
  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => ChatScope(
        store: chat,
        child: VoiceRoomScreen(session: s),
      ),
      transitionsBuilder: (_, a, _, c) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: c,
      ),
    ),
  );
}

Future<String?> _askPassword(BuildContext context) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: P.surface,
      title: Text('Room password', style: display(18)),
      content: TextField(
        controller: c,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        style: body(15),
        decoration: const InputDecoration(hintText: 'Enter the password'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d),
          child: Text('Cancel', style: body(14, color: P.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(d, c.text.trim()),
          child: Text(
            'Join',
            style: body(14, weight: FontWeight.w800, color: P.gold),
          ),
        ),
      ],
    ),
  );
}

/// The web's glass3d look: a soft white gradient, a thin light edge and a deep shadow.
BoxDecoration _glass({double radius = 99, BoxShape shape = BoxShape.rectangle}) => BoxDecoration(
  shape: shape,
  borderRadius: shape == BoxShape.circle ? null : BorderRadius.circular(radius),
  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white.withValues(alpha: .11), Colors.white.withValues(alpha: .035)]),
  border: Border.all(color: Colors.white.withValues(alpha: .14)),
  boxShadow: const [BoxShadow(color: Color(0xD9000000), blurRadius: 30, offset: Offset(0, 14), spreadRadius: -14)],
);

Widget _sheet(BuildContext context, {String? title, required Widget child}) => SafeArea(
  top: false,
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: 10),
      Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
      ),
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(title, style: display(18)),
          ),
        ),
      Flexible(child: child),
    ],
  ),
);

Future<T?> _openSheet<T>(BuildContext context, Widget Function(BuildContext) builder, {bool tall = false}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: tall,
  backgroundColor: const Color(0xFF15121B),
  barrierColor: Colors.black54,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
  builder: builder,
);

class VoiceRoomScreen extends StatefulWidget {
  final RoomSession session;
  const VoiceRoomScreen({super.key, required this.session});

  @override
  State<VoiceRoomScreen> createState() => _VoiceRoomScreenState();
}

class _VoiceRoomScreenState extends State<VoiceRoomScreen> {
  RoomSession get s => widget.session;
  final _scroll = ScrollController();
  final _draft = TextEditingController();
  int _lastChat = 0;
  bool _leaving = false;
  bool _stick = true;
  late final RoomToolsController _tools = RoomToolsController(s);
  late final RedPacketController _packets = RedPacketController(s);
  late final RoomTreasureController _treasure = RoomTreasureController(s);
  late final SongRequests _songs = SongRequests(s);
  late final PkController _pk = PkController(s);
  String _pkShape = '';
  late final RoomMediaController _media = RoomMediaController(s);
  String _modeShown = 'VOICE';
  late final AuctionController _auction = AuctionController(s);
  String? _inviteShown;

  @override
  void initState() {
    super.initState();
    _tools.start(context);
    _packets.start();
    _treasure.start();
    _songs.start();
    _pk.start();
    _media
      ..onToast = _toast
      ..start();
    // The room's layout follows its mode: voice seats, YouTube Watch Together, or the Kharidari auction
    _media.addListener(() {
      if (_media.mode != _modeShown && mounted) setState(() => _modeShown = _media.mode);
      _auction.active = _media.mode == 'KHARIDARI';
    });
    _auction
      ..onToast = _toast
      ..start();
    // The Kharidari stage redraws with the auction (its clock ticks only while bidding is open on this screen)
    _auction.addListener(_auctionChanged);
    // The seats change shape only when a PK appears, starts, ends or goes (not on every tick of its clock)
    _pk.addListener(() {
      final p = _pk.pk;
      final key = p == null ? '' : '${p.mode}/${p.phase}';
      if (key != _pkShape && mounted) setState(() => _pkShape = key);
    });
    s.addListener(_changed);
    _draft.addListener(() => setState(() {}));
    _lastChat = s.chat.length;
    _scroll.addListener(() {
      if (_scroll.hasClients) _stick = _scroll.position.maxScrollExtent - _scroll.position.pixels < 60;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    s.removeListener(_changed);
    _tools.dispose();
    _packets.dispose();
    _treasure.dispose();
    _songs.dispose();
    _pk.dispose();
    _media.dispose();
    _auction.dispose();
    _scroll.dispose();
    _draft.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (s.ended != null && !_leaving) {
      _leaving = true;
      final msg = s.ended!;
      s.dispose();
      Navigator.of(context).pop();
      showToast(context, msg);
      return;
    }
    if (s.chat.length != _lastChat) {
      _lastChat = s.chat.length;
      if (_stick) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
        });
      }
    }
    setState(() {});
  }

  Future<void> _leaveRoom() async {
    final ok = await confirmDialog(context, 'Leave the room?', s.onSeat ? 'You will leave your seat and the room.' : 'You can come back any time.', 'Leave');
    if (!ok || !mounted) return;
    _leaving = true;
    Navigator.of(context).pop();
    await s.leave();
  }

  void _auctionChanged() {
    if (!mounted) return;
    final inv = _auction.invite;
    // Someone invited you to the auction seat: answer it
    if (inv != null && inv.id == s.myId && _inviteShown != '${_auction.version}' && _inviteShown == null) {
      _inviteShown = '${_auction.version}';
      openAuctionInvite(context, _auction, _toast).whenComplete(() => _inviteShown = null);
    }
    if (_media.mode == 'KHARIDARI') setState(() {});
  }

  void _toast(String? t) {
    if (t != null && mounted) showToast(context, t);
  }

  Future<void> _send() async {
    final t = _draft.text;
    if (t.trim().isEmpty) return;
    _draft.clear();
    final r = await s.sendChat(t);
    if (r != null) {
      _draft.text = t;
      _toast(r);
    }
  }

  void _tapSeat(int i) {
    final st = s.state;
    if (st == null) return;
    final who = st.seats[i];
    final closed = st.closedSeats.contains(i);
    if (who == null) {
      if (s.isStaff) {
        _menu([
          if (!closed && !s.onSeat) (LucideIcons.armchair, 'Take this seat', false, () async => _toast(await s.takeSeat(i))),
          (closed ? LucideIcons.lockOpen : LucideIcons.lock, closed ? 'Unlock seat' : 'Lock seat', false, () async => _toast(await s.setSeatClosed(i, !closed))),
          (
            st.mutedSeats.contains(i) ? LucideIcons.mic : LucideIcons.micOff,
            st.mutedSeats.contains(i) ? 'Unmute seat' : 'Mute seat',
            false,
            () async => _toast(await s.setSeatMuted(i, !st.mutedSeats.contains(i))),
          ),
        ], title: 'Seat ${i + 1}');
        return;
      }
      if (closed) return _toast('This seat is locked.');
      if (s.onSeat) return _toast('You already have a seat. Leave it first.');
      if (s.queued) return _toast('You are waiting for a seat.');
      s.takeSeat(i).then((r) => _toast(r ?? (st.micOrder ? 'Request sent. Wait for the host to let you in.' : null)));
      return;
    }
    if (who == s.myId) {
      _menu([
        (s.micOn ? LucideIcons.micOff : LucideIcons.mic, s.micOn ? 'Turn mic off' : 'Turn mic on', false, () async => _toast(await s.toggleMic())),
        (LucideIcons.chevronDown, 'Leave mic', true, () async => _toast(await s.leaveSeat())),
      ], title: 'Your seat');
      return;
    }
    _card(who);
  }

  /// Someone's card in the room, with what you can do for them.
  void _card(String who) {
    final st = s.state;
    final p = s.person(who);
    final staff = s.isStaff && who != st?.ownerId;
    final muted = st?.mutedUsers.contains(who) ?? false;
    final seated = (st?.seatOf(who) ?? -1) >= 0;
    _openSheet<void>(
      context,
      (sheet) => _sheet(
        sheet,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PersonAvatar(url: p?.avatarUrl, size: 76),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      p?.name ?? 'Someone',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: display(19, color: p?.vipLevel != null ? P.gold : P.cream),
                    ),
                  ),
                  if (p?.vipLevel != null) ...[
                    const SizedBox(width: 6),
                    Pill(tone: PillTone.vip, children: [Text('VIP${p!.vipLevel}')]),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text('ID ${publicUserId(who)}${p?.level != null ? ' · Lv ${p!.level}' : ''}', style: body(12, color: P.muted)),
              if (st != null && (who == st.ownerId || st.isStaff(who)))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: _RoleBadge(role: who == st.ownerId ? 'owner' : (st.coOwners.contains(who) ? 'co-owner' : 'admin')),
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _CardButton(
                      icon: LucideIcons.user,
                      label: 'Profile',
                      onTap: () {
                        Navigator.pop(sheet);
                        showPersonCard(context, userId: who, name: p?.name, avatarUrl: p?.avatarUrl);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CardButton(
                      icon: LucideIcons.messageCircle,
                      label: 'Message',
                      onTap: () {
                        Navigator.pop(sheet);
                        openChatWith(context, userId: who, name: p?.name, avatarUrl: p?.avatarUrl);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CardButton(
                      icon: LucideIcons.gift,
                      label: 'Gift',
                      gold: true,
                      onTap: () {
                        Navigator.pop(sheet);
                        _gifts(to: who);
                      },
                    ),
                  ),
                ],
              ),
              if (staff) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (seated)
                      _SmallAction(
                        label: muted ? 'Unmute' : 'Mute',
                        onTap: () async {
                          Navigator.pop(sheet);
                          _toast(await s.setUserMuted(who, !muted));
                        },
                      ),
                    if (seated)
                      _SmallAction(
                        label: 'Remove from mic',
                        onTap: () async {
                          Navigator.pop(sheet);
                          _toast(await s.removeFromMic(who));
                        },
                      ),
                    _SmallAction(
                      label: 'Remove from room',
                      danger: true,
                      onTap: () async {
                        Navigator.pop(sheet);
                        if (await confirmDialog(context, 'Remove ${p?.name ?? 'them'}?', 'They are taken out of the room for a while.', 'Remove')) _toast(await s.kick(who));
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _menu(List<(IconData, String, bool, VoidCallback)> rows, {String? title}) => _openSheet<void>(
    context,
    (sheet) => _sheet(
      sheet,
      title: title,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in rows)
              SheetRow(
                icon: r.$1,
                label: r.$2,
                danger: r.$3,
                onTap: () {
                  Navigator.pop(sheet);
                  r.$4();
                },
              ),
          ],
        ),
      ),
    ),
  );

  void _gifts({String? to}) => _openSheet<void>(context, (_) => _GiftPanel(session: s, to: to), tall: true);

  void _online() => _openSheet<void>(context, (_) => _OnlinePanel(session: s, onPick: _card), tall: true);

  static const _messageEmoji = ['😀',
            '😂',
            '🤣',
            '😍',
            '🥰',
            '😘',
            '😎',
            '🤩',
            '🥳',
            '😇',
            '🙏',
            '👍',
            '👏',
            '🙌',
            '💪',
            '🔥',
            '❤️',
            '💖',
            '💯',
            '✨',
            '🎉',
            '🎁',
            '🌹',
            '👑',
            '😢',
            '😭',
            '😡',
            '🤔',
            '😴',
            '🤫',
            '😜',
            '🤗',];

  void _emoji() => _openSheet<void>(
    context,
    (sheet) => _sheet(
      sheet,
      title: 'Emoji',
      child: Flexible(
        child: EmotePicker(
          seated: s.onSeat,
          messageEmoji: _messageEmoji,
          onEmote: (e) async {
            Navigator.pop(sheet);
            final r = await s.sendEmote(e);
            if (r != null) _toast(r);
          },
          onInsert: (e) {
            _draft.text += e;
            Navigator.pop(sheet);
          },
        ),
      ),
    ),
    tall: true,
  );

  /// Only the owner, co-owners and admins add or change the video.
  void _addVideo() {
    if (!s.isStaff) return _toast('Sirf owner, co-owner aur admin video laga sakte hain.');
    openAddVideo(context, _media);
  }

  void _roomMenu() => _openSheet<void>(context, (_) => _RoomMenu(session: s, tools: _tools, pk: _pk, media: _media, onLeave: _leaveRoom, onQueue: _queueSheet, toast: _toast), tall: true);

  void _queueSheet() => _openSheet<void>(
    context,
    (sheet) => ListenableBuilder(
      listenable: s,
      builder: (_, _) {
        final q = s.state?.queue ?? const [];
        final mine = s.queued;
        return _sheet(
          sheet,
          title: 'Waiting for a seat',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (q.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Nobody is waiting.', style: body(13, color: P.muted)),
                ),
              for (var i = 0; i < q.length; i++)
                ListTile(
                  leading: SizedBox(
                    width: 70,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 22,
                          child: Text('${i + 1}', style: display(14, color: P.muted)),
                        ),
                        _PersonAvatar(url: s.person(q[i].userId)?.avatarUrl, size: 40),
                      ],
                    ),
                  ),
                  title: Text(s.nameOf(q[i].userId), style: body(14, weight: FontWeight.w700)),
                  trailing: s.isStaff
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: () async => _toast(await s.approve(q[i].userId, false)),
                              icon: const Icon(LucideIcons.x, color: P.muted),
                            ),
                            IconButton(
                              onPressed: () async => _toast(await s.approve(q[i].userId, true)),
                              icon: const Icon(LucideIcons.check, color: P.gold),
                            ),
                          ],
                        )
                      : null,
                ),
              if (!s.isStaff && !s.onSeat)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: GoldButton(mine ? 'Leave the queue' : 'Join the queue', expand: true, onPressed: () async => _toast(mine ? await s.cancelQueue() : await s.joinQueue())),
                ),
            ],
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final st = s.state;
    final room = s.room;
    final vip = room.settings['vip'] == true;
    final topic = room.description;
    final watch = _media.mode == 'WATCH';
    final kh = _media.mode == 'KHARIDARI';
    return Scaffold(
      backgroundColor: vip ? P.wine2 : P.ink,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // Backdrop: the room's background (one of the Panchayat village scenes, or the room's own picture / video)
          if (kh) const Positioned.fill(child: KharidariBackdrop()) else ...[
            Positioned.fill(child: RoomBackdrop(room: room)),
            const Positioned.fill(child: IgnorePointer(child: _Glows())),
          ],
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _TopBar(session: s, onMinimize: () => Navigator.of(context).pop(), onOnline: _online),
                // YouTube Watch Together: the player (or the "choose a video" card) and the mode switch
                if (watch) ...[
                  WatchStage(media: _media, canPick: s.isStaff, onAdd: _addVideo, toast: _toast),
                  const SizedBox(height: 16),
                ] else if (!kh)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Row(
                    children: [
                      if (room.official) ...[const _OfficialBadge(), const SizedBox(width: 6)],
                      if ((room.category ?? '').isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: P.cream.withValues(alpha: .1), borderRadius: BorderRadius.circular(6)),
                          child: Text(
                            room.category!,
                            style: body(10, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8)),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if ((topic ?? '').isNotEmpty)
                        Expanded(
                          child: Text(
                            topic!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: body(12, color: P.cream.withValues(alpha: .7)),
                          ),
                        ),
                    ],
                  ),
                ),
                // The PK bar above the seats (the 1v1 arena has it between its rows)
                if (!watch && !kh && _pk.pk?.mode != '1v1') PkPanel(c: _pk, toast: _toast),
                if (!watch && !kh) SizedBox(height: _pk.pk != null ? 6 : 8),
                if (st == null)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)),
                  )
                else if (!st.open && !s.isStaff)
                  _ClosedRoomCard()
                else if (kh)
                  KharidariStage(
                    a: _auction,
                    seat: (i, size) => _Seat(session: s, index: i, size: size, gold: vip, onTap: () => _tapSeat(i), onOwner: _card),
                    onCard: _card,
                    toast: _toast,
                  )
                else
                  Stack(clipBehavior: Clip.none, children: [
                    if (watch)
                      _SeatGrid(session: s, gold: vip, onTap: _tapSeat, onOwner: _card)
                    else if (_pk.pk case final pk? when pk.mode == '1v1')
                      _PkArena(session: s, pk: _pk, gold: vip, onTap: _tapSeat, onOwner: _card, toast: _toast)
                    else
                      _SeatLayout(session: s, gold: vip, pk: _pk.pk, onTap: _tapSeat, onOwner: _card),
                    // What's playing in the room, beside the top seats
                    if (!watch) Positioned(right: 8, top: 24, child: MusicPill(s: s, requests: _songs)),
                  ]),
                _VoiceNotice(session: s),
                if (s.myInvite case final inv?) _InviteBar(by: s.nameOf(inv.byUserId), seat: inv.seat, onAnswer: (yes) async => _toast(await s.answerInvite(yes))),
                if (st != null && (st.micOrder || st.queue.isNotEmpty)) _MicOrderBar(session: s, onTap: _queueSheet),
                Expanded(
                  child: Stack(
                    children: [
                      ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        itemCount: s.chat.length + 1,
                        itemBuilder: (context, i) =>
                            i == 0 ? ((room.announcement ?? '').isNotEmpty ? _Announcement(text: room.announcement!) : const SizedBox()) : _ChatLine(m: s.chat[i - 1], session: s, onName: _card),
                      ),
                      Positioned(left: 10, right: 10, top: 0, child: _GiftBanners(session: s)),
                    ],
                  ),
                ),
                // Kharidari: bids are gifts sent to the auction seat
                if (kh) KharidariBidBar(a: _auction, toast: _toast, onMore: (to) => _gifts(to: to)),
                // Controls
                ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                    child: Container(
                      decoration: BoxDecoration(
                        color: (vip ? const Color(0xFF1A0B11) : P.ink).withValues(alpha: .9),
                        border: Border(top: BorderSide(color: vip ? P.gold.withValues(alpha: .15) : P.line)),
                      ),
                      padding: EdgeInsets.fromLTRB(10, 10, 10, 10 + (MediaQuery.viewInsetsOf(context).bottom > 0 ? 0 : MediaQuery.paddingOf(context).bottom)),
                      child: Row(
                        children: [
                          _IconBtn(icon: s.speakerOn ? LucideIcons.volume2 : LucideIcons.volumeX, dim: !s.speakerOn, onTap: s.toggleSpeaker),
                          const SizedBox(width: 6),
                          _IconBtn(
                            icon: s.onSeat && s.micOn ? LucideIcons.mic : LucideIcons.micOff,
                            active: s.onSeat && s.micOn,
                            dim: !(s.onSeat && s.micOn),
                            onTap: () async => _toast(await s.toggleMic()),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Container(
                              height: 40,
                              padding: const EdgeInsets.only(left: 14, right: 4),
                              decoration: BoxDecoration(
                                color: P.cream.withValues(alpha: .08),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(color: P.line),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _draft,
                                      maxLength: 200,
                                      textInputAction: TextInputAction.send,
                                      onSubmitted: (_) => _send(),
                                      style: body(13),
                                      decoration: InputDecoration(
                                        isCollapsed: true,
                                        counterText: '',
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        filled: false,
                                        hintText: 'Say something…',
                                        hintStyle: body(13, color: P.muted.withValues(alpha: .7)),
                                      ),
                                    ),
                                  ),
                                  if (_draft.text.trim().isNotEmpty)
                                    GestureDetector(
                                      onTap: _send,
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: const BoxDecoration(color: P.coral, shape: BoxShape.circle),
                                        child: const Icon(LucideIcons.send, size: 14, color: Colors.white),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          _IconBtn(icon: LucideIcons.smile, onTap: _emoji),
                          const SizedBox(width: 6),
                          _IconBtn(icon: LucideIcons.hand, active: s.queued, onTap: _roomMenu),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => _gifts(),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D899), Color(0xFFC9954A)]),
                                boxShadow: [BoxShadow(color: Color(0xCCE7BC72), blurRadius: 18, offset: Offset(0, 6), spreadRadius: -6)],
                              ),
                              child: const Icon(LucideIcons.gift, size: 20, color: Color(0xFF3A1A0C)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Scoreboard, lottery draw and drawing board, live for everyone in the room
          Positioned.fill(child: RoomToolsLayer(c: _tools)),
          // The red packet button, countdown, rain and result
          Positioned.fill(child: RoomRedPacket(c: _packets)),
          // RED VS BLUE when a PK starts
          Positioned.fill(child: PkStartSplash(c: _pk)),
          // Daily Task: treasure boxes for time spent in voice rooms
          Positioned(right: 12, bottom: MediaQuery.paddingOf(context).bottom + 126, child: RoomTreasureButton(c: _treasure)),
          // Red packets dropped anywhere in Panchayat (this room's own says Here)
          Positioned(left: 0, right: 0, top: 0, child: RedPacketBanner(hereRoomId: room.id)),
          // VIP entry banners of people joining
          Positioned.fill(child: RoomEntryBanners(session: s)),
          // The gift animation above everything in the room
          Positioned.fill(child: GiftOverlay(session: s)),
          // Send the same gift again
          Positioned(right: 16, bottom: MediaQuery.paddingOf(context).bottom + 150, child: ComboButton(session: s)),
        ],
      ),
    );
  }
}

/* ---------------- backdrop and top bar ---------------- */

class _Glows extends StatelessWidget {
  const _Glows();

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(center: const Alignment(-.76, -1), radius: .8, colors: [const Color(0xFF7C4DFF).withValues(alpha: .30), Colors.transparent]),
          ),
        ),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(center: const Alignment(1, -.84), radius: .7, colors: [const Color(0xFFFF3D8B).withValues(alpha: .24), Colors.transparent]),
          ),
        ),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(center: const Alignment(0, 1), radius: .8, colors: [const Color(0xFF14B8A6).withValues(alpha: .14), Colors.transparent]),
          ),
        ),
      ),
    ],
  );
}

class _TopBar extends StatelessWidget {
  final RoomSession session;
  final VoidCallback onMinimize, onOnline;
  const _TopBar({required this.session, required this.onMinimize, required this.onOnline});

  @override
  Widget build(BuildContext context) {
    final room = session.room;
    final live = (session.online.isNotEmpty ? session.online.length : (room.memberCount ?? 0));
    final w = MediaQuery.sizeOf(context).width;
    final top = _topCharm(session);
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            _DarkRound(icon: LucideIcons.chevronDown, onTap: onMinimize),
            const SizedBox(width: 6),
            // Room pill: the cover, the name and the ID (tap the ID to copy it)
            Flexible(
              flex: 3,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: w * .46),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withValues(alpha: .15)),
                        ),
                        child: ClipOval(child: RoomCover(room)),
                      ),
                      // The room level badge, between the cover and the name, as tall as the pill: tap for the level page
                      if (!room.temporary)
                        GestureDetector(
                          onTap: () => openRoomLevel(context, roomId: room.id, exp: room.exp),
                          child: RoomLevelBadge(level: roomLevelOf(room.exp), size: 34),
                        )
                      else
                        const SizedBox(width: 6),
                      Flexible(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              room.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: body(13.5, weight: FontWeight.w700, height: 1.15),
                            ),
                            GestureDetector(
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: publicRoomId(room.id)));
                                showToast(context, 'Room ID copied');
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (room.temporary) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 3),
                                      decoration: BoxDecoration(color: P.cream.withValues(alpha: .15), borderRadius: BorderRadius.circular(3)),
                                      child: Text(
                                        'Temp',
                                        style: body(9.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .8)),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Flexible(child: Text('ID ${publicRoomId(room.id)} ', maxLines: 1, overflow: TextOverflow.clip, style: body(10.5, color: P.cream.withValues(alpha: .6)))),
                                  Icon(LucideIcons.copy, size: 10, color: P.cream.withValues(alpha: .6)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            // The top three in the room (by level), gold, silver and bronze
            if (top.isNotEmpty)
              GestureDetector(
                onTap: onOnline,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < top.length; i++)
                      SizedBox(
                        width: 30,
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(1.5),
                              decoration: BoxDecoration(shape: BoxShape.circle, color: const [Color(0xFFF2C14E), Color(0xFFC3CEDE), Color(0xFFD49A6A)][i]),
                              child: _PersonAvatar(url: top[i].avatarUrl, size: 25),
                            ),
                            Transform.translate(
                              offset: const Offset(0, -7),
                              child: Container(
                                constraints: const BoxConstraints(minWidth: 20),
                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: const [
                                      [Color(0xFFFFD76A), Color(0xFFE9A91C)],
                                      [Color(0xFFD9E2EE), Color(0xFF8F9DB3)],
                                      [Color(0xFFE7B384), Color(0xFFA86B3C)],
                                    ][i],
                                  ),
                                ),
                                child: Text(
                                  '${top[i].level}',
                                  textAlign: TextAlign.center,
                                  style: body(8.5, weight: FontWeight.w900, color: Colors.white, height: 1.4),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: onOnline,
              child: Container(
                height: 32,
                constraints: const BoxConstraints(minWidth: 32),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99)),
                child: Text(formatCount(live), style: body(12.5, weight: FontWeight.w900)),
              ),
            ),
            const SizedBox(width: 6),
            _DarkRound(icon: LucideIcons.ellipsis, onTap: onOnline),
          ],
        ),
      ),
    );
  }

  static List<RoomPerson> _topCharm(RoomSession s) {
    final l = [for (final id in s.online) ?s.person(id)].where((p) => (p.level ?? 0) > 0).toList()..sort((a, b) => (b.level ?? 0).compareTo(a.level ?? 0));
    return l.take(3).toList();
  }
}

class _DarkRound extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _DarkRound({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .3)),
      child: Icon(icon, size: 20, color: P.cream),
    ),
  );
}

class _OfficialBadge extends StatelessWidget {
  const _OfficialBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(6)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.verified, size: 11, color: P.onGold),
        const SizedBox(width: 3),
        Text(
          'Official',
          style: body(10, weight: FontWeight.w900, color: P.onGold),
        ),
      ],
    ),
  );
}

class _VoiceNotice extends StatelessWidget {
  final RoomSession session;
  const _VoiceNotice({required this.session});

  // Like the web: voice recovers by itself, so only a final failure or a mic problem is shown
  @override
  Widget build(BuildContext context) {
    final failed = session.voice == VoiceStatus.error;
    final mic = session.error != null && session.error!.contains('microphone');
    if (!failed && !mic) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: GestureDetector(
        onTap: failed ? session.retryVoice : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
          child: Text(
            failed ? 'Tap to hear the room' : session.error!,
            style: body(11, weight: FontWeight.w900, color: P.ink),
          ),
        ),
      ),
    );
  }
}

class _ClosedRoomCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 16),
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
    decoration: _glass(radius: 26),
    child: Column(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: P.gold.withValues(alpha: .15),
            border: Border.all(color: P.gold.withValues(alpha: .3)),
          ),
          child: const Icon(LucideIcons.lock, size: 20, color: P.gold),
        ),
        const SizedBox(height: 12),
        Text(
          'The room owner and admins have left the room. Mics are unavailable for now.',
          textAlign: TextAlign.center,
          style: display(17, weight: FontWeight.w700, height: 1.3),
        ),
        const SizedBox(height: 6),
        Text(
          'Seats open again when the owner or an admin joins.',
          textAlign: TextAlign.center,
          style: body(12, color: P.cream.withValues(alpha: .6)),
        ),
      ],
    ),
  );
}

/* ---------------- seats ---------------- */

/// The web's seat layout, measured on a 393pt phone: the owner's seat and the partner seat on top (80pt, 60pt apart),
/// then rows of seat pairs (56pt seats, 42pt between every seat, 30pt between rows).
class _SeatLayout extends StatelessWidget {
  final RoomSession session;
  final bool gold;
  final Pk? pk;
  final void Function(int) onTap;
  final void Function(String) onOwner;
  const _SeatLayout({required this.session, required this.gold, this.pk, required this.onTap, required this.onOwner});

  @override
  Widget build(BuildContext context) {
    final st = session.state!;
    final n = st.seats.length;
    if (n == 0) return const SizedBox();
    final k = min(MediaQuery.sizeOf(context).width, 430) / 393;
    final big = (80 * k).roundToDouble();
    final small = (56 * k).roundToDouble();
    final bigGap = (60 * k).roundToDouble();
    final smallGap = (42 * k).roundToDouble();
    // The red / blue "PK" tag shows while the PK is being set up; once it starts, the seats are clean
    final pk = this.pk;
    Widget seat(int i, double size) => _Seat(
      session: session,
      index: i,
      size: size,
      gold: gold,
      pkSide: pk != null && pk.phase == 'ready' ? pkSideOfSeat(pk.mode, i) : null,
      onTap: () => onTap(i),
      onOwner: onOwner,
    );
    final team = pk?.mode == 'team';
    final rest = [for (var i = 2; i < n; i++) i];
    final pairs = <List<int>>[for (var i = 0; i < rest.length; i += 2) rest.sublist(i, min(i + 2, rest.length))];
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            seat(0, big),
            if (n > 1) ...[SizedBox(width: bigGap), seat(1, big)],
          ],
        ),
        SizedBox(height: (22 * k).roundToDouble()),
        Stack(
          clipBehavior: Clip.none,
          children: [
            // Multiplayer PK: the left pairs are red, the right pairs blue
            if (team) ...[
              Positioned(
                top: -6,
                bottom: -6,
                left: 8,
                right: MediaQuery.sizeOf(context).width / 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pkSoft('red'),
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(16)),
                    border: Border.all(color: pkRed.withValues(alpha: .33)),
                  ),
                ),
              ),
              Positioned(
                top: -6,
                bottom: -6,
                left: MediaQuery.sizeOf(context).width / 2,
                right: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pkSoft('blue'),
                    borderRadius: const BorderRadius.horizontal(right: Radius.circular(16)),
                    border: Border.all(color: pkBlue.withValues(alpha: .33)),
                  ),
                ),
              ),
            ],
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: smallGap,
                runSpacing: (30 * k).roundToDouble() - 14,
                children: [
                  for (final p in pairs)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        seat(p[0], small),
                        if (p.length > 1) ...[SizedBox(width: smallGap), seat(p[1], small)],
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// YouTube room seats: every seat (the owner's included) in pairs, three pairs to a row, sized so a row fills the
/// screen width with even side margins.
class _SeatGrid extends StatelessWidget {
  final RoomSession session;
  final bool gold;
  final void Function(int) onTap;
  final void Function(String) onOwner;
  const _SeatGrid({required this.session, required this.gold, required this.onTap, required this.onOwner});

  @override
  Widget build(BuildContext context) {
    final n = session.state!.seats.length;
    // Row = 6 seats + 3 links (0.26 seat each) + 2 gaps between pairs (0.3 seat each), 12pt margins
    final unit = (min(MediaQuery.sizeOf(context).width, 430) - 24) / (6 + 3 * .26 + 2 * .3);
    final size = unit.floorToDouble();
    Widget seat(int i) => _Seat(session: session, index: i, size: size, gold: gold, onTap: () => onTap(i), onOwner: onOwner);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: (unit * .3).roundToDouble(),
        runSpacing: (unit * .22).roundToDouble(),
        children: [
          for (var i = 0; i < n; i += 2)
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [seat(i), if (i + 1 < n) ...[SizedBox(width: (unit * .26).roundToDouble()), seat(i + 1)]],
            ),
        ],
      ),
    );
  }
}

/// 1v1 PK arena: the host on top with a join button for each side, the PK bar, then the seats. Seat 1 (left, red)
/// and seat 2 (right, blue) are the outer ends of the bottom row; everyone else sits in between.
class _PkArena extends StatelessWidget {
  final RoomSession session;
  final PkController pk;
  final bool gold;
  final void Function(int) onTap;
  final void Function(String) onOwner;
  final void Function(String?) toast;
  const _PkArena({required this.session, required this.pk, required this.gold, required this.onTap, required this.onOwner, required this.toast});

  @override
  Widget build(BuildContext context) {
    final st = session.state!;
    final n = st.seats.length;
    final k = min(MediaQuery.sizeOf(context).width, 430) / 393;
    final big = (80 * k).roundToDouble();
    final small = (56 * k).roundToDouble();
    final gap = (42 * k).roundToDouble();
    final phase = pk.pk?.phase;
    final ready = phase == 'ready';
    int? has(int i) => i < n ? i : null;
    Widget seat(int i, double size) => _Seat(
      session: session,
      index: i,
      size: size,
      gold: gold,
      pkSide: ready ? pkSideOfSeat('1v1', i) : null,
      onTap: () => onTap(i),
      onOwner: onOwner,
    );
    Widget pair(int a, int? b) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [seat(a, small), if (b != null) ...[SizedBox(width: gap), seat(b, small)]],
    );
    // Two rows of two linked pairs; the PK seats are the outer ends of the bottom row
    final rows = [
      [(has(3), has(4)), (has(5), has(6))],
      [(has(pkRedSeat), has(7)), (has(8), has(pkBlueSeat))],
    ];
    // Any seat past the host and those eight only shows while someone is sitting on it
    final extra = [for (var i = 9; i < n; i++) if (st.seats[i] != null) i];
    Widget join(String side) {
      final at = side == 'red' ? pkRedSeat : pkBlueSeat;
      return PkJoinButton(
        side: side,
        disabled: phase == 'live' || at >= n || st.seats[at] != null,
        onTap: () async => toast(await session.takeSeat(at)),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Stack(
            children: [
              Center(child: seat(0, big)),
              Positioned(left: 0, bottom: 0, child: join('red')),
              Positioned(right: 0, bottom: 0, child: join('blue')),
            ],
          ),
        ),
        PkPanel(c: pk, toast: toast),
        for (final row in rows)
          Padding(
            padding: EdgeInsets.only(top: (row == rows.first ? 8 : 22) * k),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, (a, b)) in row.indexed)
                  if (a != null) ...[if (i > 0) SizedBox(width: gap), pair(a, b)],
              ],
            ),
          ),
        if (extra.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: 20 * k),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: gap,
              runSpacing: 26 * k - 14,
              children: [for (var i = 0; i < extra.length; i += 2) pair(extra[i], i + 1 < extra.length ? extra[i + 1] : null)],
            ),
          ),
      ],
    );
  }
}

class _Seat extends StatelessWidget {
  final RoomSession session;
  final int index;
  final double size;
  final bool gold;
  final String? pkSide;
  final VoidCallback onTap;
  final void Function(String) onOwner;
  const _Seat({required this.session, required this.index, required this.size, required this.gold, this.pkSide, required this.onTap, required this.onOwner});

  @override
  Widget build(BuildContext context) {
    final st = session.state!;
    final id = st.seats[index];
    final p = id == null ? null : session.person(id);
    final closed = st.closedSeats.contains(index);
    final seatMuted = st.mutedSeats.contains(index);
    final speaking = id != null && session.speaking.contains(id);
    // The owner's seat while the owner is out of the room: their photo stays, dimmed, with "Leave" on it
    final ownerAway = index == 0 && id == null && !closed && st.ownerId.isNotEmpty && st.ownerId != session.myId && !session.online.contains(st.ownerId);
    final owner = ownerAway ? session.person(st.ownerId) : null;
    final nameSize = size >= 70 ? 15.0 : (size < 50 ? 11.0 : 12.5);
    final nameW = min(max(72.0, size * 1.3), size * 1.6);
    final nameH = (nameSize * 1.4).roundToDouble();
    final role = id == null ? null : (id == st.ownerId ? 'owner' : (st.coOwners.contains(id) ? 'co-owner' : (st.admins.contains(id) ? 'admin' : null)));

    Widget avatar;
    if (id != null) {
      avatar = GestureDetector(
        onTap: onTap,
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
          _PersonAvatar(url: p?.avatarUrl, size: size, speaking: speaking, frameUrl: p?.frameUrl),
          // Their emote, over the seat for everyone
          if (session.emotes[id] case final em?) Positioned(top: 0, child: EmoteBurst(key: ValueKey(em.$3), emote: em.$1, result: em.$2, size: size)),
        ]),
      );
    } else if (owner != null || ownerAway) {
      avatar = GestureDetector(
        onTap: () => onOwner(st.ownerId),
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            children: [
              Opacity(
                opacity: .45,
                child: ColorFiltered(
                  colorFilter: const ColorFilter.matrix([.6, .3, .1, 0, 0, .2, .7, .1, 0, 0, .2, .3, .5, 0, 0, 0, 0, 0, 1, 0]),
                  child: _PersonAvatar(url: owner?.avatarUrl, size: size),
                ),
              ),
              Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .45)),
                child: Text(
                  'Leave',
                  style: body(size >= 70 ? 14 : 12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .9)),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      avatar = GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: closed ? Colors.black.withValues(alpha: .4) : (gold ? const Color(0xFF241018) : Colors.white.withValues(alpha: .07)),
            boxShadow: closed || gold ? null : const [BoxShadow(color: Color(0xB37C4DFF), blurRadius: 18, offset: Offset(0, 8), spreadRadius: -8)],
          ),
          child: CustomPaint(
            painter: closed ? null : _DashedRing(color: gold ? P.gold.withValues(alpha: .6) : const Color(0xFFB9A3FF).withValues(alpha: .6), width: max(1.5, size / 42), dashed: !gold),
            child: Center(
              child: closed
                  ? Icon(LucideIcons.lock, size: size * .3, color: P.cream.withValues(alpha: .3))
                  : Icon(LucideIcons.plus, size: size * .42, color: gold ? P.gold.withValues(alpha: .7) : const Color(0xFFD8CFFF)),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: size,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              avatar,
              if (seatMuted)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFFE2242F),
                      border: Border.all(color: const Color(0xFF1A1018), width: 2),
                    ),
                    child: const Icon(LucideIcons.micOff, size: 11, color: Colors.white),
                  ),
                ),
              if (role != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: -6,
                  child: Center(child: _RoleBadge(role: role)),
                ),
              if (pkSide case final side?)
                Positioned(
                  left: 0,
                  right: 0,
                  top: size - 4,
                  child: Center(child: PkSeatTag(side: side)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: size,
            height: nameH,
            child: OverflowBox(
              maxWidth: nameW,
              child: Text(
                p?.name ?? owner?.name ?? (id != null ? 'Someone' : ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: body(nameSize, weight: FontWeight.w700, color: owner != null ? P.cream.withValues(alpha: .6) : (p?.vipLevel != null ? P.gold : P.cream), height: 1.4),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedRing extends CustomPainter {
  final Color color;
  final double width;
  final bool dashed;
  _DashedRing({required this.color, required this.width, required this.dashed});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final r = Rect.fromLTWH(width / 2, width / 2, size.width - width, size.height - width);
    if (!dashed) {
      canvas.drawOval(r, paint);
      return;
    }
    const dashes = 22;
    const sweep = 2 * pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(r, i * sweep, sweep * .55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRing o) => o.color != color || o.width != width || o.dashed != dashed;
}

class _RoleBadge extends StatelessWidget {
  final String role;
  const _RoleBadge({required this.role});

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = switch (role) {
      'owner' => ('OWNER', P.gold, P.ink),
      'co-owner' => ('CO-OWNER', P.gold.withValues(alpha: .8), P.ink),
      _ => ('ADMIN', const Color(0xFF8F7AE0), Colors.white),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
      child: Text(
        label,
        style: body(9, weight: FontWeight.w900, color: fg, height: 1.45),
      ),
    );
  }
}

/// A person's round photo, with the web's speaking ring: a steady green ring and a pulse going out from it.
class _PersonAvatar extends StatelessWidget {
  final String? url, frameUrl;
  final double size;
  final bool speaking;
  const _PersonAvatar({this.url, required this.size, this.speaking = false, this.frameUrl});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        if (speaking) ...[
          Positioned(
            left: -3,
            top: -3,
            right: -3,
            bottom: -3,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: _speak, width: 2),
              ),
            ),
          ),
          Positioned.fill(child: _Pulse(size: size)),
        ],
        Avatar(url: url, size: size),
        // The avatar frame: a picture or an SVGA animation, playing all the time (not only while the mic is on)
        if (frameUrl != null && frameUrl!.isNotEmpty)
          Positioned(
            left: -size * .18,
            top: -size * .18,
            child: IgnorePointer(
              child: RepaintBoundary(child: MediaArt(url: frameUrl, size: size * 1.36, quiet: true)),
            ),
          ),
      ],
    ),
  );
}

class _Pulse extends StatefulWidget {
  final double size;
  const _Pulse({required this.size});

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => Transform.scale(
      scale: 1 + .35 * Curves.easeOut.transform(_c.value),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: _speak.withValues(alpha: .8 * (1 - _c.value)), width: 2),
        ),
      ),
    ),
  );
}

class _InviteBar extends StatelessWidget {
  final String by;
  final int seat;
  final void Function(bool) onAnswer;
  const _InviteBar({required this.by, required this.seat, required this.onAnswer});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
    decoration: _glass(radius: 18),
    child: Row(
      children: [
        Expanded(
          child: Text('$by invited you to seat ${seat + 1}', style: body(13, weight: FontWeight.w700)),
        ),
        TextButton(
          onPressed: () => onAnswer(false),
          child: Text('Decline', style: body(13, color: P.muted)),
        ),
        GoldButton('Sit', onPressed: () => onAnswer(true)),
      ],
    ),
  );
}

/// Mic order: a "Waiting" pill under the seats opens the queue.
class _MicOrderBar extends StatelessWidget {
  final RoomSession session;
  final VoidCallback onTap;
  const _MicOrderBar({required this.session, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final q = session.state?.queue ?? const [];
    final place = q.indexWhere((r) => r.userId == session.myId) + 1;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: .45),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: Colors.white.withValues(alpha: .15)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.listOrdered, size: 16, color: P.cream),
              const SizedBox(width: 6),
              Text(place > 0 ? "You're No.$place in the queue" : 'Waiting', style: body(12, weight: FontWeight.w800)),
              const SizedBox(width: 6),
              Container(
                constraints: const BoxConstraints(minWidth: 20),
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: q.isNotEmpty ? P.coral : P.cream.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                child: Text(
                  '${q.length}',
                  style: body(11, weight: FontWeight.w800, color: q.isNotEmpty ? Colors.white : P.cream.withValues(alpha: .7)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/* ---------------- chat ---------------- */

class _Announcement extends StatelessWidget {
  final String text;
  const _Announcement({required this.text});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.volume2, size: 14, color: P.gold),
            const SizedBox(width: 4),
            Text(
              'Announcement:',
              style: body(12, weight: FontWeight.w800, color: P.gold),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(text, style: body(13)),
      ],
    ),
  );
}

class _ChatLine extends StatelessWidget {
  final RoomChatLine m;
  final RoomSession session;
  final void Function(String) onName;
  const _ChatLine({required this.m, required this.session, required this.onName});

  @override
  Widget build(BuildContext context) {
    final maxW = MediaQuery.sizeOf(context).width * .92 - 24;
    final base = BoxConstraints(maxWidth: maxW);
    Widget child;
    switch (m.kind) {
      case 'join':
        final me = m.senderId == session.myId;
        child = Container(
          constraints: base,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(16)),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: me ? 'You' : session.nameOf(m.senderId ?? ''),
                  style: body(12.5, weight: FontWeight.w700, color: _speak),
                ),
                TextSpan(
                  text: ' joined the room',
                  style: body(12.5, color: P.cream.withValues(alpha: .7)),
                ),
              ],
            ),
          ),
        );
      case 'gift':
        child = _GiftCard(e: m.gift!, session: session);
      case 'video':
        child = Container(
          constraints: base,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: const Color(0xFFFF0033).withValues(alpha: .15), borderRadius: BorderRadius.circular(16)),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: m.senderId == session.myId ? 'You' : session.nameOf(m.senderId ?? ''), style: body(12.5, weight: FontWeight.w600, color: const Color(0xFFFF6B81))),
              const TextSpan(text: ' added a video: '),
              TextSpan(text: m.text, style: body(12.5, weight: FontWeight.w600)),
            ]),
            style: body(12.5),
          ),
        );
      case 'system':
        child = Container(
          constraints: base,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(16)),
          child: Text.rich(
            TextSpan(
              children: [
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(Icons.notifications, size: 13, color: Color(0xFFFFC94A)),
                  ),
                ),
                TextSpan(
                  text: 'System: ',
                  style: body(12.5, weight: FontWeight.w800, color: const Color(0xFFFFC94A)),
                ),
                TextSpan(
                  text: m.text,
                  style: body(12.5, color: P.cream.withValues(alpha: .9)),
                ),
              ],
            ),
          ),
        );
      default:
        final id = m.senderId;
        final p = id == null ? null : session.person(id);
        final me = id == session.myId;
        final name = me ? 'You' : (p?.name ?? m.senderName ?? 'Someone');
        final nameStyle = body(11, weight: FontWeight.w800, color: me ? P.pink : (p?.vipLevel != null ? P.gold : P.cream.withValues(alpha: .6)));
        final mention = !me && session.person(session.myId)?.name != null && m.text.contains('@${session.person(session.myId)!.name}');
        child = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: id == null || me ? null : () => onName(id),
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: _PersonAvatar(url: p?.avatarUrl, size: 24),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: m.imageUrl != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: nameStyle),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.network(
                            m.imageUrl!,
                            width: 150,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              width: 150,
                              height: 150,
                              color: Colors.black26,
                              alignment: Alignment.center,
                              child: Text('Photo unavailable', style: body(11, color: P.cream.withValues(alpha: .6))),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .3),
                        borderRadius: BorderRadius.circular(16),
                        border: mention ? Border.all(color: P.gold.withValues(alpha: .4)) : null,
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: name, style: nameStyle),
                            if (m.official)
                              const WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: EdgeInsets.only(left: 3),
                                  child: Icon(Icons.verified, size: 13, color: Color(0xFF4FA8FF)),
                                ),
                              ),
                            const TextSpan(text: '  '),
                            ..._mentions(m.text),
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 200),
          builder: (_, v, c) => Opacity(
            opacity: v,
            child: Transform.translate(offset: Offset(0, (1 - v) * 6), child: c),
          ),
          child: child,
        ),
      ),
    );
  }

  /// @names in gold, like the web's MentionText.
  List<InlineSpan> _mentions(String text) {
    final out = <InlineSpan>[];
    text.splitMapJoin(
      RegExp(r'@\S+'),
      onMatch: (x) {
        out.add(
          TextSpan(
            text: x[0],
            style: body(12.5, weight: FontWeight.w800, color: P.gold, height: 1.35),
          ),
        );
        return '';
      },
      onNonMatch: (t) {
        out.add(
          TextSpan(
            text: t,
            style: body(12.5, color: P.cream, height: 1.35),
          ),
        );
        return '';
      },
    );
    return out;
  }
}

/// A gift in the chat: who sent what to whom, then what the receiver got back.
class _GiftCard extends StatelessWidget {
  final GiftEvent e;
  final RoomSession session;
  const _GiftCard({required this.e, required this.session});

  @override
  Widget build(BuildContext context) {
    final g = giftById(e.giftId);
    final from = session.person(e.fromUserId);
    final me = session.myId;
    return Container(
      width: min(280, MediaQuery.sizeOf(context).width * .92 - 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.gold.withValues(alpha: .2), Colors.black.withValues(alpha: .4), Colors.black.withValues(alpha: .4)]),
        border: Border.all(color: P.gold.withValues(alpha: .25)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: body(12.5, height: 1.35),
                      children: [
                        TextSpan(
                          text: e.fromUserId == me ? 'You' : (from?.name ?? 'Someone'),
                          style: body(12.5, weight: FontWeight.w800, color: P.gold),
                        ),
                        const TextSpan(text: ' sent '),
                        TextSpan(
                          text: e.toUserId == me ? (e.fromUserId == me ? 'yourself' : 'you') : session.nameOf(e.toUserId),
                          style: body(12.5, weight: FontWeight.w800, color: P.gold),
                        ),
                        TextSpan(text: ' ${g?.name ?? 'a gift'} '),
                        TextSpan(
                          text: '×${e.count}',
                          style: display(13, color: P.gold).copyWith(fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (g?.imageUrl != null)
                  Image.network(g!.imageUrl!, width: 44, height: 44, errorBuilder: (_, _, _) => const Icon(LucideIcons.gift, color: P.gold))
                else
                  const Icon(LucideIcons.gift, size: 36, color: P.gold),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .1))),
            ),
            child: Row(
              children: [
                Text("Receiver's", style: body(11.5, color: P.cream.withValues(alpha: .6))),
                const SizedBox(width: 10),
                const CoinIcon(size: 14),
                const SizedBox(width: 4),
                Text(
                  'Coins +${_indian(e.earned)}',
                  style: body(11.5, weight: FontWeight.w800, color: P.gold),
                ),
                if ((e.charm ?? 0) > 0) ...[
                  const SizedBox(width: 10),
                  const Icon(Icons.favorite, size: 14, color: P.pink),
                  const SizedBox(width: 4),
                  Text(
                    'Charm +${_indian(e.charm!)}',
                    style: body(11.5, weight: FontWeight.w800, color: P.pink),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _indian(int n) => formatCoins(n);

/* ---------------- controls ---------------- */

class _IconBtn extends StatelessWidget {
  final IconData icon;
  final bool active, dim;
  final VoidCallback onTap;
  const _IconBtn({required this.icon, this.active = false, this.dim = false, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 40,
      height: 40,
      decoration: active
          ? const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF3D8B), Color(0xFFFF7A45)]),
              boxShadow: [BoxShadow(color: Color(0xFFA3204F), offset: Offset(0, 3))],
            )
          : _glass(shape: BoxShape.circle),
      child: Icon(icon, size: 20, color: active ? Colors.white : (dim ? P.muted : P.cream)),
    ),
  );
}

class _CardButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool gold;
  final VoidCallback onTap;
  const _CardButton({required this.icon, required this.label, this.gold = false, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 44,
      decoration: gold ? BoxDecoration(gradient: P.goldGradient, borderRadius: BorderRadius.circular(99)) : _glass(),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: gold ? P.onGold : P.cream),
          const SizedBox(width: 6),
          Text(
            label,
            style: body(13, weight: FontWeight.w800, color: gold ? P.onGold : P.cream),
          ),
        ],
      ),
    ),
  );
}

class _SmallAction extends StatelessWidget {
  final String label;
  final bool danger;
  final VoidCallback onTap;
  const _SmallAction({required this.label, this.danger = false, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: danger ? const Color(0xFF3A1418) : P.cream.withValues(alpha: .08), borderRadius: BorderRadius.circular(99)),
      child: Text(
        label,
        style: body(12, weight: FontWeight.w800, color: danger ? const Color(0xFFFF8A8F) : P.cream),
      ),
    ),
  );
}

/* ---------------- room menu ---------------- */

const _tones = {
  'plain': [Color(0xFF4A2436), Color(0xFF22111B), Color(0xFFF6D899)],
  'emerald': [Color(0xFF34D399), Color(0xFF065F46), Colors.white],
  'violet': [Color(0xFFA78BFA), Color(0xFF4C1D95), Colors.white],
  'gold': [Color(0xFFFDE68A), Color(0xFFB7791F), Color(0xFF3B1D05)],
  'rose': [Color(0xFFFB7185), Color(0xFF9F1239), Colors.white],
  'sapphire': [Color(0xFF60A5FA), Color(0xFF1E3A8A), Colors.white],
  'saffron': [Color(0xFFFDBA74), Color(0xFFC2410C), Colors.white],
  'ruby': [Color(0xFFF472B6), Color(0xFF831843), Colors.white],
  'amber': [Color(0xFFFCD34D), Color(0xFFB45309), Color(0xFF3B1D05)],
  'pk': [Color(0xFFFF4F7B), Color(0xFF3D5BFF), Colors.white],
  'danger': [Color(0xFF7A1F2A), Color(0xFF3A0D14), Color(0xFFFF9AA0)],
};

/// One square tile of the room menu: gold-rimmed and glossy, an icon on a jewel-tone gradient.
class _MenuTile extends StatelessWidget {
  final IconData icon;
  final String label, tone;
  final VoidCallback onTap;
  const _MenuTile({required this.icon, required this.label, this.tone = 'plain', required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = _tones[tone]!;
    final quiet = tone == 'plain' || tone == 'danger';
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: quiet ? [const Color(0xFFF6D899).withValues(alpha: .55), const Color(0xFF785028).withValues(alpha: .35)] : const [Color(0xFFFFF4CF), Color(0xFFE2A93B), Color(0xFF8A5A12)],
              ),
              boxShadow: [BoxShadow(color: c[1], blurRadius: 18, offset: const Offset(0, 8), spreadRadius: -8)],
            ),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16.5),
                gradient: RadialGradient(center: const Alignment(-.4, -.7), radius: 1.1, colors: [c[0], c[1]]),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 22,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(16.5)),
                        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: .3), Colors.transparent]),
                      ),
                    ),
                  ),
                  Center(
                    child: Icon(
                      icon,
                      size: 24,
                      color: c[2],
                      shadows: const [Shadow(color: Color(0x73000000), blurRadius: 2, offset: Offset(0, 2))],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .85)),
          ),
        ],
      ),
    );
  }
}

class _RoomMenu extends StatelessWidget {
  final RoomSession session;
  final RoomToolsController tools;
  final PkController pk;
  final RoomMediaController media;
  final VoidCallback onLeave, onQueue;
  final void Function(String?) toast;
  const _RoomMenu({required this.session, required this.tools, required this.pk, required this.media, required this.onLeave, required this.onQueue, required this.toast});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final s = session;
      final st = s.state;
      void tool(void Function(BuildContext) open) {
        final ctx = Navigator.of(context).context;
        Navigator.pop(context);
        open(ctx);
      }

      void game(Widget screen) {
        final nav = Navigator.of(context, rootNavigator: true);
        Navigator.pop(context);
        nav.push(MaterialPageRoute<void>(builder: (_) => screen));
      }

      return _sheet(
        context,
        title: 'Room',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.room.name, style: body(14, weight: FontWeight.w700)),
              if ((s.room.description ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(s.room.description!, style: body(12, color: P.muted)),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('ID ${publicRoomId(s.room.id)} · ${formatCount((s.online.isNotEmpty ? s.online.length : (s.room.memberCount ?? 0)))} online', style: body(11, color: P.muted)),
              ),
              const SizedBox(height: 16),
              Text('MODE', style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.5)),
              if (s.isStaff)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ListenableBuilder(
                    listenable: media,
                    builder: (context, _) => Row(children: [
                      for (final (i, (id, icon, hint)) in const [
                        ('VOICE', LucideIcons.audioLines, 'Voice seats'),
                        ('WATCH', LucideIcons.monitorPlay, 'Watch together'),
                        ('KHARIDARI', LucideIcons.gavel, 'Auction'),
                      ].indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: GestureDetector(
                            onTap: () async {
                              Navigator.pop(context);
                              toast(await media.setMode(id));
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: media.mode == id ? P.coral.withValues(alpha: .15) : P.cream.withValues(alpha: .05),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: media.mode == id ? P.coral : P.line),
                              ),
                              child: Column(children: [
                                Icon(icon, size: 20, color: media.mode == id ? P.coral : P.cream),
                                const SizedBox(height: 4),
                                Text(modeLabel[id]!, style: body(12.5, weight: FontWeight.w700)),
                                Text(hint, style: body(10.5, color: P.muted)),
                              ]),
                            ),
                          ),
                        ),
                      ],
                    ]),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: modeLabel[media.mode]),
                      TextSpan(text: ' · the owner and admins set the mode', style: body(12.5, color: P.muted)),
                    ]),
                    style: body(12.5, color: P.cream.withValues(alpha: .8)),
                  ),
                ),
              if (s.isStaff && st != null) ...[
                const SizedBox(height: 16),
                Text(
                  'MIC ORDER',
                  style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.5),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text('Ask before taking a seat', style: body(13, color: P.cream.withValues(alpha: .8))),
                    ),
                    Switch(value: st.micOrder, activeThumbColor: P.gold, onChanged: (v) async => toast(await s.setMicOrder(v))),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Text('MUSIC', style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.5)),
              Row(
                children: [
                  Expanded(
                    child: Text(s.musicOff ? 'Off: the music is hidden and silent for you.' : "On: hear the room's songs. Turn off to hide the music.", style: body(12, color: P.cream.withValues(alpha: .8))),
                  ),
                  Switch(value: !s.musicOff, activeThumbColor: Colors.white, activeTrackColor: P.speak, onChanged: (v) => s.setMusicOff(!v)),
                ],
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                childAspectRatio: .82,
                children: [
                  // The room's own games (each plays with the people in this room)
                  _MenuTile(icon: LucideIcons.dices, label: 'Ludo', tone: 'emerald', onTap: () => game(LudoScreen(roomId: s.room.id))),
                  _MenuTile(icon: LucideIcons.venetianMask, label: 'Gaddaar', tone: 'violet', onTap: () => game(const WebGameScreen(title: 'Gaddaar'))),
                  _MenuTile(icon: LucideIcons.crown, label: 'Raja Mantri', tone: 'gold', onTap: () => game(RmcsTableScreen(roomKey: s.room.id))),
                  _MenuTile(icon: LucideIcons.zap, label: 'Duo Dash', tone: 'sapphire', onTap: () => game(const DuoStartScreen())),
                  _MenuTile(icon: LucideIcons.spade, label: 'Jackaroo', tone: 'rose', onTap: () => game(JackarooScreen(roomId: s.room.id))),
                  if (s.isStaff) ...[
                    _MenuTile(icon: LucideIcons.settings, label: 'Settings', onTap: () => tool((ctx) => openRoomSettings(ctx, s))),
                    _MenuTile(icon: LucideIcons.brush, label: 'Drawing', tone: 'saffron', onTap: () => tool(tools.openDrawing)),
                    _MenuTile(icon: LucideIcons.ticket, label: 'Lottery', tone: 'ruby', onTap: () => tool(tools.openLottery)),
                    _MenuTile(icon: LucideIcons.trophy, label: 'Scoreboard', tone: 'amber', onTap: () => tool(tools.openScoreboard)),
                    if (pk.pk == null && media.mode == 'VOICE') _MenuTile(icon: LucideIcons.swords, label: 'Start PK', tone: 'pk', onTap: () => tool((ctx) => openCreatePk(ctx, pk))),
                    // YouTube Watch Together: pick, change or take off the video
                    if (media.mode == 'WATCH') ...[
                      _MenuTile(icon: LucideIcons.plus, label: media.video != null ? 'Change video' : 'Add video', onTap: () => tool((ctx) => openAddVideo(ctx, media))),
                      if (media.video != null)
                        _MenuTile(
                          icon: LucideIcons.trash2,
                          label: 'Remove video',
                          onTap: () async {
                            Navigator.pop(context);
                            toast(await media.removeVideo());
                          },
                        ),
                    ],
                  ],
                  _MenuTile(
                    icon: LucideIcons.userPlus,
                    label: 'Invite',
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: 'Join me in ${s.room.name} on Panchayat! Room ID ${publicRoomId(s.room.id)}'));
                      Navigator.pop(context);
                      toast('Invite copied. Paste it to your friends.');
                    },
                  ),
                  if (!s.isOwner && !s.onSeat)
                    _MenuTile(
                      icon: LucideIcons.hand,
                      label: s.queued ? 'Lower hand' : 'Raise hand',
                      onTap: () async {
                        Navigator.pop(context);
                        toast(s.queued ? await s.cancelQueue() : (await s.joinQueue() ?? 'Hand raised. Wait for the host.'));
                      },
                    ),
                  if (s.onSeat && !s.isOwner)
                    _MenuTile(
                      icon: LucideIcons.chevronDown,
                      label: 'Leave mic',
                      onTap: () async {
                        Navigator.pop(context);
                        toast(await s.leaveSeat());
                      },
                    ),
                  if (st != null && st.queue.isNotEmpty)
                    _MenuTile(
                      icon: LucideIcons.listOrdered,
                      label: 'Waiting',
                      onTap: () {
                        Navigator.pop(context);
                        onQueue();
                      },
                    ),
                  _MenuTile(
                    icon: LucideIcons.logOut,
                    label: 'Leave room',
                    tone: 'danger',
                    onTap: () {
                      Navigator.pop(context);
                      onLeave();
                    },
                  ),
                  if (s.isOwner)
                    _MenuTile(
                      icon: LucideIcons.power,
                      label: 'Close room',
                      tone: 'danger',
                      onTap: () async {
                        final ok = await confirmDialog(context, 'Close this room for everyone?', 'Everyone is taken out and the room ends.', 'Close room');
                        if (!ok || !context.mounted) return;
                        Navigator.pop(context);
                        toast(await s.closeForAll());
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

/* ---------------- online, members, contribution ---------------- */

class _OnlinePanel extends StatefulWidget {
  final RoomSession session;
  final void Function(String) onPick;
  const _OnlinePanel({required this.session, required this.onPick});

  @override
  State<_OnlinePanel> createState() => _OnlinePanelState();
}

class _OnlinePanelState extends State<_OnlinePanel> {
  int _tab = 0;
  String _period = 'daily';
  (List<({String userId, int coins, int rank})>, int, int?)? _board;

  Future<void> _loadBoard() async {
    setState(() => _board = null);
    try {
      final b = await getContribution(widget.session.room.id, _period);
      if (mounted) setState(() => _board = b);
    } catch (_) {
      if (mounted) setState(() => _board = (const [], 0, null));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final s = widget.session;
      final st = s.state;
      final list = [for (final id in s.online) s.person(id) ?? RoomPerson(userId: id)]
        ..sort((a, b) {
          int rank(RoomPerson p) => p.userId == st?.ownerId ? 0 : ((st?.isStaff(p.userId) ?? false) ? 1 : ((st?.seatOf(p.userId) ?? -1) >= 0 ? 2 : 3));
          return rank(a).compareTo(rank(b));
        });
      return SizedBox(
        height: MediaQuery.sizeOf(context).height * .64,
        child: _sheet(
          context,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    for (final (i, t) in [(0, 'Online ${list.length}'), (1, 'Contribution')])
                      Padding(
                        padding: const EdgeInsets.only(right: 20),
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _tab = i);
                            if (i == 1 && _board == null) _loadBoard();
                          },
                          child: Column(
                            children: [
                              Text(t, style: display(15, color: _tab == i ? P.cream : P.cream.withValues(alpha: .45))),
                              const SizedBox(height: 4),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                height: 3,
                                width: _tab == i ? 22 : 0,
                                decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(2)),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_tab == 0)
                Expanded(
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      final seat = st?.seatOf(p.userId) ?? -1;
                      final role = p.userId == st?.ownerId ? 'owner' : ((st?.coOwners.contains(p.userId) ?? false) ? 'co-owner' : ((st?.admins.contains(p.userId) ?? false) ? 'admin' : null));
                      return ListTile(
                        onTap: p.userId == s.myId
                            ? null
                            : () {
                                Navigator.pop(context);
                                widget.onPick(p.userId);
                              },
                        leading: _PersonAvatar(url: p.avatarUrl, size: 42, speaking: s.speaking.contains(p.userId)),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                p.userId == s.myId ? 'You' : (p.name ?? 'Someone'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: body(14, weight: FontWeight.w800, color: p.vipLevel != null ? P.gold : P.cream),
                              ),
                            ),
                            if (role != null) ...[const SizedBox(width: 6), _RoleBadge(role: role)],
                          ],
                        ),
                        subtitle: Text([if (seat >= 0) 'On seat ${seat + 1}', if (p.level != null) 'Lv ${p.level}'].join(' · '), style: body(12, color: P.muted)),
                        trailing: p.vipLevel != null ? Pill(tone: PillTone.vip, children: [Text('VIP${p.vipLevel}')]) : null,
                      );
                    },
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      for (final (k, l) in const [('daily', 'Today'), ('weekly', 'This week'), ('total', 'All time')])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(
                              l,
                              style: body(12, weight: FontWeight.w800, color: _period == k ? P.onGold : P.cream),
                            ),
                            selected: _period == k,
                            showCheckmark: false,
                            selectedColor: P.gold,
                            backgroundColor: P.surface2,
                            shape: const StadiumBorder(),
                            onSelected: (_) {
                              _period = k;
                              _loadBoard();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _board == null
                      ? const Center(
                          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)),
                        )
                      : _board!.$1.isEmpty
                      ? Center(
                          child: Text('No gifts here yet.', style: body(13, color: P.muted)),
                        )
                      : ListView(
                          children: [
                            for (final r in _board!.$1)
                              ListTile(
                                leading: SizedBox(
                                  width: 76,
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 26,
                                        child: Text(
                                          '${r.rank}',
                                          textAlign: TextAlign.center,
                                          style: display(15, color: r.rank <= 3 ? P.gold : P.muted),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _PersonAvatar(url: s.person(r.userId)?.avatarUrl, size: 40),
                                    ],
                                  ),
                                ),
                                title: Text(s.nameOf(r.userId), style: body(14, weight: FontWeight.w700)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CoinIcon(size: 14),
                                    const SizedBox(width: 4),
                                    Text(
                                      formatCoins(r.coins),
                                      style: body(13, weight: FontWeight.w800, color: P.gold),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/* ---------------- gifts ---------------- */

class _GiftBanners extends StatelessWidget {
  final RoomSession session;
  const _GiftBanners({required this.session});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final live = session.gifts.where((g) => now - g.at < 5000).toList();
    final shown = live.length > 3 ? live.sublist(live.length - 3) : live;
    return IgnorePointer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final g in shown)
            TweenAnimationBuilder<double>(
              key: ValueKey(g.e.eventId),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutBack,
              builder: (_, v, c) => Opacity(
                opacity: v.clamp(0, 1),
                child: Transform.translate(offset: Offset((1 - v) * -60, 0), child: c),
              ),
              child: _GiftBanner(session: session, g: g.e),
            ),
        ],
      ),
    );
  }
}

class _GiftBanner extends StatelessWidget {
  final RoomSession session;
  final GiftEvent g;
  const _GiftBanner({required this.session, required this.g});

  @override
  Widget build(BuildContext context) {
    final gift = giftById(g.giftId);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: LinearGradient(colors: [const Color(0xFFFF3D8B).withValues(alpha: .85), const Color(0xFF7C4DFF).withValues(alpha: .7), Colors.transparent]),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PersonAvatar(url: session.person(g.fromUserId)?.avatarUrl, size: 30),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                session.nameOf(g.fromUserId),
                style: body(12, weight: FontWeight.w900, color: Colors.white),
              ),
              Text('sent ${gift?.name ?? 'a gift'} to ${session.nameOf(g.toUserId)}', style: body(10.5, color: Colors.white.withValues(alpha: .85))),
            ],
          ),
          const SizedBox(width: 8),
          if (gift?.imageUrl != null)
            Image.network(gift!.imageUrl!, width: 36, height: 36, errorBuilder: (_, _, _) => const Icon(LucideIcons.gift, color: Colors.white))
          else
            const Icon(LucideIcons.gift, color: Colors.white),
          const SizedBox(width: 4),
          Text(
            '×${g.count}',
            style: display(20, color: const Color(0xFFFFD36B)).copyWith(fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }
}

class _GiftPanel extends StatefulWidget {
  final RoomSession session;
  final String? to;
  const _GiftPanel({required this.session, this.to});

  @override
  State<_GiftPanel> createState() => _GiftPanelState();
}

class _GiftPanelState extends State<_GiftPanel> {
  List<Gift>? _gifts;
  String? _error;
  String _cat = '';
  Gift? _pick;
  String? _to;
  int _count = 1;
  bool _busy = false;

  RoomSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    _to = widget.to;
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await getGiftCatalog();
      if (!mounted) return;
      setState(() {
        _gifts = l;
        _cat = l.isEmpty ? '' : l.first.category;
      });
    } catch (_) {
      if (mounted) setState(() => _error = "Gifts didn't load. Try again.");
    }
  }

  List<String> get _targets {
    final st = s.state;
    final ids = <String>[if (widget.to != null) widget.to!, for (final u in st?.seats ?? const <String?>[]) ?u, if (st != null && st.ownerId.isNotEmpty) st.ownerId];
    return {
      for (final i in ids)
        if (i != s.myId) i,
    }.toList();
  }

  Future<void> _send() async {
    final g = _pick, to = _to ?? (_targets.isEmpty ? null : _targets.first);
    if (g == null || to == null || _busy) return;
    final total = g.price * _count;
    if (s.balance != null && s.balance! < total) {
      showToast(context, 'Not enough coins. You need ${formatCoins(total)}.');
      return;
    }
    final ok = await confirmDialog(context, 'Send ${g.name} ×$_count?', '${formatCoins(total)} coins go to ${s.nameOf(to)}.', 'Send');
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final r = await s.sendGift(g, to, _count);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r != null) {
      showToast(context, r);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gifts = _gifts;
    final cats = <String>{for (final g in gifts ?? const <Gift>[]) g.category}.toList();
    final shown = (gifts ?? const <Gift>[]).where((g) => g.category == _cat).toList();
    final targets = _targets;
    final to = _to ?? (targets.isEmpty ? null : targets.first);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .56,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
            SizedBox(
              height: 64,
              child: targets.isEmpty
                  ? Center(
                      child: Text('Nobody to send to yet. Wait for someone to take a seat.', style: body(12.5, color: P.muted)),
                    )
                  : ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      children: [
                        for (final id in targets)
                          GestureDetector(
                            onTap: () => setState(() => _to = id),
                            child: Container(
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(99),
                                color: id == to ? P.gold.withValues(alpha: .2) : Colors.white.withValues(alpha: .06),
                                border: Border.all(color: id == to ? P.gold : Colors.transparent),
                              ),
                              child: Row(
                                children: [
                                  _PersonAvatar(url: s.person(id)?.avatarUrl, size: 34),
                                  const SizedBox(width: 6),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 90),
                                    child: Text(
                                      s.nameOf(id),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: body(12, weight: FontWeight.w800),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final c in cats)
                    GestureDetector(
                      onTap: () => setState(() => _cat = c),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 18),
                        child: Column(
                          children: [
                            Text(
                              c,
                              style: body(13.5, weight: FontWeight.w800, color: c == _cat ? P.cream : P.cream.withValues(alpha: .45)),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              height: 2.5,
                              width: c == _cat ? 18 : 0,
                              decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(2)),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _error != null
                  ? Center(
                      child: TextButton(
                        onPressed: _load,
                        child: Text(_error!, style: body(13, color: P.coral)),
                      ),
                    )
                  : gifts == null
                  ? const Center(
                      child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 6, crossAxisSpacing: 6, childAspectRatio: .78),
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final g = shown[i];
                        final on = _pick?.id == g.id;
                        return GestureDetector(
                          onTap: () => setState(() => _pick = g),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: on ? P.gold.withValues(alpha: .14) : Colors.transparent,
                              border: Border.all(color: on ? P.gold : Colors.transparent, width: 1.5),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AnimatedScale(
                                  scale: on ? 1.12 : 1,
                                  duration: const Duration(milliseconds: 160),
                                  child: g.imageUrl != null
                                      ? Image.network(g.imageUrl!, width: 50, height: 50, errorBuilder: (_, _, _) => const Icon(LucideIcons.gift, size: 36, color: P.gold))
                                      : const Icon(LucideIcons.gift, size: 36, color: P.gold),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  g.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: body(11, weight: FontWeight.w700),
                                ),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const CoinIcon(size: 11),
                                    const SizedBox(width: 2),
                                    Text(
                                      formatCoins(g.price),
                                      style: body(10.5, weight: FontWeight.w800, color: P.gold),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
              child: Row(
                children: [
                  const CoinIcon(size: 16),
                  const SizedBox(width: 5),
                  Text(
                    s.balance == null ? '…' : formatCoins(s.balance!),
                    style: body(14, weight: FontWeight.w900, color: P.gold),
                  ),
                  const Spacer(),
                  for (final n in const [1, 10, 66, 99])
                    GestureDetector(
                      onTap: () => setState(() => _count = n),
                      child: Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: _count == n ? P.gold.withValues(alpha: .25) : Colors.white.withValues(alpha: .06)),
                        child: Text(
                          '×$n',
                          style: body(12, weight: FontWeight.w800, color: _count == n ? P.gold : P.cream.withValues(alpha: .7)),
                        ),
                      ),
                    ),
                  const SizedBox(width: 10),
                  GoldButton('Send', busy: _busy, onPressed: _pick == null || to == null ? null : _send),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The bar above the tabs while you're in a room you minimized (components/rooms/LiveVoiceBar.tsx).
class LiveRoomBar extends StatelessWidget {
  const LiveRoomBar({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<RoomSession?>(
    valueListenable: RoomSession.current,
    builder: (context, s, _) {
      if (s == null) return const SizedBox();
      return ListenableBuilder(
        listenable: s,
        builder: (context, _) => GestureDetector(
          onTap: () => _push(context, s),
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              gradient: P.maroonGradient,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: P.gold.withValues(alpha: .45)),
              boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 6))],
            ),
            child: Row(
              children: [
                ClipOval(child: SizedBox(width: 36, height: 36, child: RoomCover(s.room))),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        s.room.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: body(13.5, weight: FontWeight.w800),
                      ),
                      Text(
                        s.voice == VoiceStatus.connected ? (s.onSeat ? (s.micOn ? 'On a seat · mic on' : 'On a seat · mic off') : 'Listening') : 'Connecting…',
                        style: body(11, color: P.cream.withValues(alpha: .65)),
                      ),
                    ],
                  ),
                ),
                if (s.onSeat)
                  IconButton(
                    onPressed: () async {
                      final r = await s.toggleMic();
                      if (r != null && context.mounted) showToast(context, r);
                    },
                    icon: Icon(s.micOn ? LucideIcons.mic : LucideIcons.micOff, size: 19, color: s.micOn ? P.live : P.cream),
                  ),
                IconButton(
                  onPressed: () async {
                    if (await confirmDialog(context, 'Leave the room?', 'You will leave ${s.room.name}.', 'Leave')) await s.leave();
                  },
                  icon: const Icon(LucideIcons.x, size: 19, color: P.cream),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
