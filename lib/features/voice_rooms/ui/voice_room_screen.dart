/// The live voice room, laid out like the web app (components/rooms/VoiceRoom.tsx and RoomParts.tsx): the top bar
/// with the room pill and live count, the owner and partner seats over rows of seat pairs, the room chat, and the
/// control bar (speaker, mic, chat, emoji, room menu, gifts).
library;

import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:panchayat/shared/widgets/vip_name.dart';
import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:panchayat/shared/safety/report.dart' show openReport, ReportTarget;
import 'package:panchayat/features/voice_rooms/ui/observer_ban.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/voice_rooms/state/room_media.dart';
import 'package:panchayat/features/market/data/market_api.dart' show getMyRewards;
import 'package:panchayat/features/market/ui/wallet_sheet.dart' show openWallet;
import 'package:panchayat/features/parivar/ui/parivar_tag.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/core/theme/theme.dart' hide P, display, body;
import 'package:panchayat/shared/widgets/badges.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/emotes.dart';
import 'package:panchayat/features/voice_rooms/ui/room_settings.dart';
import 'package:panchayat/features/voice_rooms/ui/room_info.dart';
import 'package:panchayat/features/newbie/data/newbie_api.dart' show NewbieFlags;
import 'package:panchayat/features/newbie/ui/newbie_room_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:panchayat/features/voice_rooms/ui/room_tools.dart';
import 'package:panchayat/features/games/ui/duo_screen.dart' show DuoStartScreen;
import 'package:panchayat/features/games/ui/jackaroo_screen.dart' show JackarooScreen;
import 'package:panchayat/features/games/ui/ludo_screen.dart' show LudoScreen;
import 'package:panchayat/features/games/ui/rmcs_screen.dart' show RmcsTableScreen;
import 'package:panchayat/features/games/gaddar/gaddar_screen.dart' show GaddarScreen;
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/features/gifts/ui/gift_overlay.dart';
import 'package:panchayat/features/red_packet/ui/red_packet.dart';
import 'package:panchayat/features/red_packet/ui/red_packet_banner.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_backdrop.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_music.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_pk.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/watch_together.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/kharidari.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_treasure.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_cover.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_links.dart';
import 'package:panchayat/features/cp/ui/love_home_screen.dart' show openLoveHome;
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/shared/invites/invites.dart' show openChatInviteSheet;
import 'package:panchayat/shared/widgets/net_image.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/couple_room.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:panchayat/features/cp/ui/bff_space_screen.dart' show openBffSpace;
import 'package:panchayat/features/cp/ui/propose_sheet.dart' show ProposeButton;
import 'package:panchayat/features/market/ui/ranking_screen.dart' show bffRelations, bffTagLevel;
import 'package:panchayat/features/profile/data/users_api.dart' show UserProfile, getPublicProfile;
import 'package:panchayat/features/profile/ui/edit_profile_sheet.dart' show nameFace;
import 'package:panchayat/features/profile/ui/user_profile_screen.dart' show openUserProfile;
import 'package:panchayat/features/social/ui/friends_screen.dart' show FriendButton;

const _speak = Color(0xFF6FE0A6);

/// Opens a room: joins it (asking for the password first when it has one), or goes back into the room you're in.
/// [invite] ("inv:CODE" from a chat invite) lets you into a password room without the password.
Future<void> openRoom(BuildContext context, VoiceRoom room, {String? invite}) async {
  final cur = RoomSession.current.value;
  final profile = SessionScope.read(context).profile;
  final myId = profile?.id ?? '';
  if (cur != null && cur.room.id == room.id) {
    _push(context, cur);
    return;
  }
  // A Couple Room is only for its two partners: anyone else sees whose it is, on the couple's Love Home
  // (internal IDs still go in unseen: the server decides)
  if (!mayEnterCoupleRoom(room, myId) && !await isObserver(myId)) {
    if (!context.mounted) return;
    showToast(context, "💞 ${coupleNames(room)}'s Couple Room is only for the two of them");
    unawaited(openLoveHome(context, '${room.settings['cpA']}'));
    return;
  }
  if (!context.mounted) return;
  if (cur != null) {
    final ok = await confirmDialog(context, 'Switch rooms?', 'You will leave ${cur.room.name}.', 'Switch');
    if (!ok || !context.mounted) return;
    await cur.leave();
    if (!context.mounted) return;
  }
  String? password = invite;
  if (password == null && room.hasPassword && room.ownerId != myId) {
    // Internal IDs (silent observers) go into locked rooms without it: the server lets them in
    if (!await isObserver(myId)) {
      if (!context.mounted) return;
      password = await _askPassword(context);
      if (password == null) return;
    }
    if (!context.mounted) return;
  }
  final s = RoomSession(room, myId, me: profile);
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
  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.fg(.11), P.fg(.035)]),
  border: Border.all(color: P.fg(.14)),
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

class _VoiceRoomScreenState extends State<VoiceRoomScreen> with AlwaysDark {
  RoomSession get s => widget.session;
  final _scroll = ScrollController();

  // Seat size (useSeatScale.ts + useFitSeatScale): smaller on short phones, and smaller still when the seats would
  // leave the chat less than about a quarter of the room; they grow back when there's room. Never while typing.
  final _seatsKey = GlobalKey(), _chatKey = GlobalKey();
  double? _fitScale;
  double _baseScale = 1;
  bool _fitQueued = false;

  double get _seatScale => _fitScale ?? _baseScale;

  static double _screenScale(Size window) {
    final h = window.height, w = window.width;
    final byHeight = h < 640
        ? .68
        : h < 720
        ? .76
        : h < 800
        ? .84
        : h < 900
        ? .92
        : 1.0;
    return min(byHeight, w < 360 ? .86 : 1.0);
  }

  void _queueFit() {
    if (_fitQueued) return;
    _fitQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fitQueued = false;
      if (!mounted) return;
      final seats = _seatsKey.currentContext?.findRenderObject() as RenderBox?;
      final chat = _chatKey.currentContext?.findRenderObject() as RenderBox?;
      if (seats == null || chat == null || !seats.hasSize || !chat.hasSize) return;
      final rootH = MediaQuery.sizeOf(context).height, seatsH = seats.size.height, chatH = chat.size.height;
      if (rootH <= 0 || seatsH <= 0) return;
      // The keyboard is open: seats never change size while you type (the chat just gets shorter for a moment)
      if (MediaQuery.viewInsetsOf(context).bottom > 0) return;
      final want = max(120.0, (rootH * .26).roundToDouble());
      final now = _seatScale, base = _baseScale;
      var next = now;
      if (chatH < want - 4) {
        next = now * max(.5, (seatsH - (want - chatH)) / seatsH);
      } else if (chatH > want + 24 && now < base) {
        next = min(base, now * ((seatsH + (chatH - want)) / seatsH));
      }
      next = next.clamp(.45, base).toDouble();
      if ((next - now).abs() > .015) setState(() => _fitScale = double.parse(next.toStringAsFixed(3)));
    });
  }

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
  final _coupleScreen = GlobalKey<CoupleScreenState>();
  String _modeShown = 'VOICE';
  late final AuctionController _auction = AuctionController(s);
  String? _inviteShown;

  @override
  void initState() {
    super.initState();
    s.photoNote = _toast;
    _tools.start(context);
    _packets.start();
    _treasure.start();
    _songs.start();
    _pk.start();
    _media
      ..onToast = _toast
      ..start();
    s.onToast = _toast;
    // A newbie's first visit to a welcome room: the welcome card, once (NewbieUi.tsx NewbieWelcome)
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      maybeShowNewbieWelcome(
        context,
        newbieRoom: s.room.newbie,
        mine: s.room.ownerId == s.myId,
        onMeetHost: () {
          final host = s.state?.ownerId ?? s.room.ownerId;
          if (host != null && host.isNotEmpty && mounted) _card(host);
        },
        onExploreRooms: () {
          if (mounted) Navigator.of(context).pop();
        },
      );
    });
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
    // Holding someone's seat tags them: "@Name " goes into the chat box
    _tagSink = _insertTag;
    _lastChat = s.chat.length;
    // A few gifts unpacked in the background once the seats have loaded, so they play at once (no waiting)
    Future<void>.delayed(const Duration(seconds: 3), () async {
      if (!mounted) return;
      try {
        final catalog = await getGiftCatalog();
        if (mounted) await warmRoomGifts(context, catalog);
      } catch (_) {}
    });
    // The chat list is reversed: offset 0 is the newest line, so it stays at the bottom however tall lines grow
    _scroll.addListener(() {
      if (_scroll.hasClients) _stick = _scroll.position.pixels < 60;
    });
  }

  @override
  void dispose() {
    if (s.onToast == _toast) s.onToast = null;
    s.removeListener(_changed);
    _tools.dispose();
    _packets.dispose();
    _treasure.dispose();
    _songs.dispose();
    _pk.dispose();
    _media.dispose();
    _auction.dispose();
    _scroll.dispose();
    if (_tagSink == _insertTag) _tagSink = null;
    _draft.dispose();
    super.dispose();
  }

  void _insertTag(String tag) {
    final t = _draft.text;
    final next = t.isEmpty || t.endsWith(' ') ? '$t$tag' : '$t $tag';
    _draft.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: next.length));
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
      // Someone mentioned you (the web's useMentionAlerts)
      final myName = s.person(s.myId)?.name ?? SessionScope.read(context).profile?.fullName;
      for (final m in s.chat.skip(min(_lastChat, s.chat.length))) {
        if (m.kind == 'text' && m.senderId != null && m.senderId != s.myId && mentionsName(m.text, myName)) {
          _toast('${s.person(m.senderId!)?.name ?? m.senderName ?? 'Someone'} mentioned you');
        }
      }
      _lastChat = s.chat.length;
      if (_stick) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients && _scroll.position.pixels > 0) _scroll.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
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

  Future<void> _photo() async {
    final s = widget.session;
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    if (x == null || !mounted) return;
    final bytes = await x.readAsBytes();
    var name = x.name;
    if (!RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(name)) name = '$name.jpg';
    final err = await s.sendPhoto(bytes, name);
    if (!mounted) return;
    if (err == 'pending') {
      _toast('Photo check ho rahi hai… pass hote hi room mein dikhegi');
    } else if (err != null) {
      _toast(err);
    }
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
    if (st == null || !s.loaded) return;
    final who = st.seats[i];
    final closed = st.closedSeats.contains(i);
    if (who == null) {
      if (s.isStaff) return _seatMenu(i);
      if (closed) return _toast('This seat is locked.');
      // Already seated: tapping a free seat moves you there (useRoomSession.ts takeSeat)
      final moving = s.onSeat;
      if (s.queued && !moving) return _toast('You are waiting for a seat.');
      s
          .takeSeat(i)
          .then(
            (r) => _toast(
              r ??
                  (moving
                      ? 'You moved to seat ${i + 1}'
                      : st.micOrder && !s.isStaff
                      ? 'Mic order is on. Your request went to the owner and admins.'
                      : 'You took seat ${i + 1}. Tap the mic to unmute.'),
            ),
          );
      return;
    }
    if (who == s.myId) return _seatMenu(i);
    _card(who);
  }

  /// The seat sheet (RoomOverlays.tsx SeatMenuSheet): your own seat (mute, leave), or an empty seat for the owner
  /// and admins (take, open/close, mute, invite someone). Plain centred lines and Cancel, as on the web.
  void _seatMenu(int i) => _openSheet<void>(context, (sheet) {
    var inviting = false;
    return StatefulBuilder(
      builder: (context, set) {
        final st = s.state;
        if (st == null || i >= st.seats.length) return const SizedBox();
        final mine = st.seats[i] == s.myId;
        final closed = st.closedSeats.contains(i);
        final seatMuted = st.mutedSeats.contains(i);
        void done(Future<String?> f) {
          Navigator.pop(sheet);
          f.then(_toast);
        }

        Widget line(String label, VoidCallback onTap, {bool danger = false}) => InkWell(
          onTap: onTap,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: P.line)),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: body(15, weight: FontWeight.w600, color: danger ? const Color(0xFFFF8A8F) : P.cream),
            ),
          ),
        );
        Widget note(String t) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            t,
            textAlign: TextAlign.center,
            style: body(12, color: P.muted),
          ),
        );

        final List<Widget> rows;
        if (mine) {
          rows = [
            line(s.micOn ? 'Mute my mic' : 'Unmute my mic', () => done(s.toggleMic())),
            if (s.isOwner) note('As the owner, your seat is fixed at the top of the room.') else line('Leave the mic', () => done(s.leaveSeat())),
          ];
        } else if (inviting) {
          // Listeners, and people on other seats (accepting moves them here). Never you or the owner.
          final seated = [for (final x in st.seats) ?x];
          final invitable = [
            for (final id in s.present)
              if (!seated.contains(id) && id != s.myId) id,
            for (final id in seated)
              if (id != s.myId && id != st.ownerId && id != st.seats[0] && id != st.seats[i]) id,
          ];
          rows = [
            if (invitable.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Nobody else is in the room right now.',
                  textAlign: TextAlign.center,
                  style: body(13, color: P.muted),
                ),
              ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .5),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final id in invitable)
                    Builder(
                      builder: (_) {
                        final p = s.person(id);
                        final from = st.seats.indexOf(id);
                        final waiting = st.invites.where((x) => x.userId == id).firstOrNull;
                        return InkWell(
                          onTap: () => done(s.inviteToSeat(id, i)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                _PersonAvatar(url: p?.avatarUrl, size: 40),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p?.name ?? 'Someone',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: body(14, weight: FontWeight.w600),
                                      ),
                                      Text(
                                        waiting != null
                                            ? 'Invite to seat No.${waiting.seat + 1} waiting…'
                                            : from >= 0
                                            ? 'On seat No.${from + 1}'
                                            : 'Listening',
                                        style: body(11.5, color: P.muted),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                  decoration: BoxDecoration(color: P.coral, borderRadius: BorderRadius.circular(99)),
                                  child: Text(
                                    from >= 0 ? 'Move here' : 'Invite',
                                    style: body(12, weight: FontWeight.w700, color: Colors.white),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ];
        } else {
          rows = [
            if (!s.isOwner && i != 0 && !closed) line('Take this seat', () => done(s.takeSeat(i))),
            if (i != 0) ...[
              line(closed ? 'Open seat' : 'Close seat', () => done(s.setSeatClosed(i, !closed))),
              line(seatMuted ? 'Unmute seat' : 'Mute seat', () => done(s.setSeatMuted(i, !seatMuted))),
              if (s.isStaff && st.seats[i] == null) line('Invite someone', () => set(() => inviting = true)),
            ] else
              note('This seat belongs to the owner.'),
          ];
        }
        return _sheet(
          sheet,
          title: mine ? 'Your seat' : 'Seat No.${i + 1}',
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...rows,
                InkWell(
                  onTap: () => Navigator.pop(sheet),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'Cancel',
                      textAlign: TextAlign.center,
                      style: body(15, weight: FontWeight.w600, color: P.muted),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  });

  /// Someone's card in the room (RoomOverlays.tsx RoomProfileCard): the white card with their banner, frame,
  /// level and charm, ID, Parivar, bio, Intimate space, then Friend / Chat / Gift, Propose, your seat or staff tools.
  Future<void> _card(String who) async {
    // The safety team's silent observer also gets ban / warn / restrictions here
    final observer = await isObserver(s.myId);
    if (!mounted) return;
    final chat = context.getInheritedWidgetOfExactType<ChatScope>()?.notifier;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: .65),
      transitionDuration: const Duration(milliseconds: 220),
      transitionBuilder: (_, a, _, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
        return FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: .92, end: 1.0).animate(c), child: child),
        );
      },
      pageBuilder: (dialog, _, _) {
        final card = _RoomCard(
          session: s,
          who: who,
          observer: observer,
          outer: context,
          toast: _toast,
          gift: (id) => _gifts(to: id),
        );
        return chat == null ? card : ChatScope(store: chat, child: card);
      },
    );
  }

  // A Couple Room opens the gift panel on the CP gifts
  void _gifts({String? to}) => _openSheet<void>(context, (_) => _GiftPanel(session: s, to: to, cp: isCoupleRoom(s.room)), tall: true);

  void _online([int tab = 0]) => _openSheet<void>(context, (_) => _OnlinePanel(session: s, onPick: _card, tab: tab), tall: true);
  void _info() => openRoomInfo(context, s, media: _media, onPeople: _online);

  static const _messageEmoji = [
    '😀',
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
    '🤗',
  ];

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

  void _roomMenu() => _openSheet<void>(
    context,
    (_) => _RoomMenu(session: s, tools: _tools, pk: _pk, media: _media, onLeave: _leaveRoom, onQueue: _queueSheet, toast: _toast, onCoupleVideo: () => _coupleScreen.currentState?.add()),
    tall: true,
  );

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
                              icon: Icon(LucideIcons.x, color: P.muted),
                            ),
                            IconButton(
                              onPressed: () async => _toast(await s.approve(q[i].userId, true)),
                              icon: Icon(LucideIcons.check, color: P.gold),
                            ),
                          ],
                        )
                      : null,
                ),
              if (!s.isStaff && !s.onSeat)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: GoldButton(
                    mine ? 'Leave the queue' : 'Join the queue',
                    expand: true,
                    onPressed: () async => _toast(mine ? await s.cancelQueue() : await s.joinQueue()),
                  ),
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
    final couple = isCoupleRoom(room);
    // A Couple Room keeps its own look and seats while a video plays
    final watch = _media.mode == 'WATCH' && !couple;
    final kh = _media.mode == 'KHARIDARI';
    final base = _screenScale(MediaQuery.sizeOf(context));
    if (base != _baseScale) {
      // A new screen size starts again from its own scale
      _baseScale = base;
      _fitScale = null;
    }
    _queueFit();
    final screenH = MediaQuery.sizeOf(context).height;
    return Scaffold(
      backgroundColor: vip ? P.wine2 : P.ink,
      resizeToAvoidBottomInset: true,
      body: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          // Backdrop: the room's background (one of the Panchayat village scenes, or the room's own picture / video).
          // Always the whole screen's height: the keyboard only shortens the chat, the picture never zooms or jumps.
          if (kh)
            Positioned(left: 0, right: 0, top: 0, height: screenH, child: const KharidariBackdrop())
          else if (couple)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: screenH,
              child: CoupleBackdrop(scene: coupleSceneOf(room)),
            )
          else ...[
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: screenH,
              child: RoomBackdrop(room: room),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: screenH,
              child: const IgnorePointer(child: _Glows()),
            ),
          ],
          // VIP rooms: gold filigree borders and a floating crown (the web's VipDecor)
          if (vip && !couple && !kh) const Positioned.fill(child: IgnorePointer(child: _VipDecor())),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _TopBar(session: s, onMinimize: () => Navigator.of(context).pop(), onOnline: _online, onInfo: _info),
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
                  Padding(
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
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (watch)
                        _SeatGrid(session: s, gold: vip, onTap: _tapSeat, onOwner: _card)
                      else if (couple)
                        // One pill lower, like the ordinary seats below: the music pill never covers the couple's line
                        Padding(
                          key: _seatsKey,
                          padding: const EdgeInsets.only(top: 36),
                          child: CoupleStage(
                            scale: _seatScale,
                            seat: (i, size) => i < st.seats.length
                                ? _Seat(session: s, index: i, size: size, gold: true, onTap: () => _tapSeat(i), onOwner: _card)
                                : SizedBox(width: size),
                            x: st.seats.isNotEmpty ? st.seats[0] : null,
                            y: st.seats.length > 1 ? st.seats[1] : null,
                            me: s.myId,
                            onHeart: (id) => openLoveHome(context, id),
                            showInvite: s.isOwner && st.seats.where((x) => x != null).length < 2 && s.present.length < 2,
                            onInvite: () =>
                                openChatInviteSheet(context, title: 'Invite to ${room.name}', kind: 'ROOM', roomId: room.id, code: publicRoomId(room.id)),
                          ),
                        )
                      else if (_pk.pk case final pk? when pk.mode == '1v1')
                        KeyedSubtree(
                          key: _seatsKey,
                          child: _PkArena(session: s, pk: _pk, gold: vip, onTap: _tapSeat, onOwner: _card, toast: _toast, scale: _seatScale),
                        )
                      else
                        // The web's pill sits in the flow above the seats (its "relative" wins over "absolute"), so the
                        // seats start one pill lower
                        Padding(
                          key: _seatsKey,
                          padding: const EdgeInsets.only(top: 36),
                          child: s.room.newbie
                              ? _NewbieSeatLayout(session: s, onTap: _tapSeat, onOwner: _card, scale: _seatScale)
                              : _SeatLayout(session: s, gold: vip, pk: _pk.pk, onTap: _tapSeat, onOwner: _card, scale: _seatScale),
                        ),
                      // What's playing in the room: at the left, 8 pt past the edge and 24 pt down, as the web draws it
                      if (!watch)
                        Positioned(
                          left: -8,
                          top: 24,
                          child: MusicPill(s: s, requests: _songs),
                        ),
                    ],
                  ),
                _VoiceNotice(session: s),
                if (st != null && (st.micOrder || st.queue.isNotEmpty)) _MicOrderBar(session: s, onTap: _queueSheet),
                Expanded(
                  child: Stack(
                    key: _chatKey,
                    children: [
                      // Like the web: a short chat starts at the top and flows down; once it fills the space the newest
                      // line stays at the bottom (the list is reversed, shrink-wrapped and held at the top)
                      Align(
                        alignment: Alignment.topCenter,
                        child: ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          shrinkWrap: true,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          itemCount: s.chat.length + 1,
                          // Newest first from the bottom; the announcement sits above the oldest line
                          itemBuilder: (context, i) => i == s.chat.length
                              ? ((room.announcement ?? '').isNotEmpty ? _Announcement(text: room.announcement!) : const SizedBox())
                              : _ChatLine(key: ValueKey(s.chat[s.chat.length - 1 - i].key), m: s.chat[s.chat.length - 1 - i], session: s, onName: _card),
                        ),
                      ),
                      Positioned(left: 10, right: 10, top: 0, child: _GiftBanners(session: s)),
                      // Typing "@": the people in the room, to mention one (the web's MentionPicker)
                      Positioned(
                        left: 56,
                        right: 56,
                        bottom: 6,
                        child: _MentionPicker(session: s, draft: _draft),
                      ),
                    ],
                  ),
                ),
                // The couple's YouTube screen, below the chat: watch a video or just listen to music together
                if (couple && !kh && st != null) CoupleScreen(key: _coupleScreen, session: s, media: _media, toast: _toast),
                // Kharidari: bids are gifts sent to the auction seat
                if (kh)
                  KharidariBidBar(
                    a: _auction,
                    toast: _toast,
                    onMore: (to) => _gifts(to: to),
                  ),
                // Controls. A near-solid bar instead of a live blur: the blur re-ran every frame over the moving seats
                // and chat (the bar was already 90 % opaque, so it looks the same)
                RepaintBoundary(
                  child: DecoratedBox(
                    decoration: const BoxDecoration(),
                    child: Container(
                      decoration: BoxDecoration(
                        color: (vip ? P.maroonBottom : P.ink).withValues(alpha: .95),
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
                                      enabled: !(room.settings['banText'] == true && !s.isStaff),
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
                                        hintText: room.settings['banText'] == true && !s.isStaff
                                            ? 'Text chat is off in this room'
                                            : 'Say something… (@ to mention)',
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
                                        decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle),
                                        child: const Icon(LucideIcons.send, size: 14, color: Colors.white),
                                      ),
                                    )
                                  // A photo for the room chat (RoomParts.tsx PhotoButton)
                                  else if (s.photosAllowed)
                                    GestureDetector(
                                      onTap: s.sendingPhoto ? null : _photo,
                                      child: SizedBox(
                                        width: 32,
                                        height: 32,
                                        child: Center(
                                          child: s.sendingPhoto
                                              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: P.gold))
                                              : Icon(LucideIcons.imagePlus, size: 18, color: P.cream.withValues(alpha: .75)),
                                        ),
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
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]),
                                boxShadow: [BoxShadow(color: const Color(0x1F000000), blurRadius: 18, offset: Offset(0, 6), spreadRadius: -6)],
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
          Positioned(
            right: 12,
            bottom: MediaQuery.paddingOf(context).bottom + 126,
            child: RoomTreasureButton(c: _treasure),
          ),
          // Red packets dropped anywhere in Panchayat (this room's own says Here)
          Positioned(left: 0, right: 0, top: 0, child: RedPacketBanner(hereRoomId: room.id)),
          // VIP entry banners of people joining
          Positioned.fill(child: RoomEntryBanners(session: s)),
          // The gift animation above everything in the room
          Positioned.fill(child: GiftOverlay(session: s)),
          // Send the same gift again
          Positioned(
            right: 16,
            bottom: MediaQuery.paddingOf(context).bottom + 150,
            child: ComboButton(session: s),
          ),
          // Someone invited you to a seat: a dialog in the middle with a countdown (RoomOverlays.tsx SeatInvitePrompt)
          if (s.myInvite case final inv?)
            Positioned.fill(
              child: _SeatInviteDialog(
                key: ValueKey('${inv.byUserId}:${inv.seat}'),
                by: s.nameOf(inv.byUserId),
                seat: inv.seat,
                fromSeat: st?.seats.indexOf(s.myId) ?? -1,
                expiresAt: inv.expiresAt,
                onAnswer: (yes) async => _toast(await s.answerInvite(yes)),
              ),
            ),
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
            gradient: RadialGradient(
              center: const Alignment(-.76, -1),
              radius: .8,
              colors: [const Color(0xFF7C4DFF).withValues(alpha: .30), Colors.transparent],
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(1, -.84),
              radius: .7,
              colors: [const Color(0xFFFF3D8B).withValues(alpha: .24), Colors.transparent],
            ),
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
  final VoidCallback onMinimize, onOnline, onInfo;
  const _TopBar({required this.session, required this.onMinimize, required this.onOnline, required this.onInfo});

  @override
  Widget build(BuildContext context) {
    final room = session.room;
    final live = (session.present.isNotEmpty ? session.present.length : (room.memberCount ?? 0));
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
              // The pill takes the free space (up to 46% of the width); the spacer only what's left over
              flex: 100,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: w * .46),
                // Tapping the pill opens the room's profile (the ID copies, the level opens its page)
                child: GestureDetector(
                  onTap: onInfo,
                  child: Container(
                    height: 40,
                    clipBehavior: Clip.antiAlias,
                    padding: EdgeInsets.fromLTRB(4, 0, session.isOwner ? 12 : 4, 0),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: P.fg(.15)),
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
                                    Flexible(
                                      child: Text(
                                        'ID ${publicRoomId(room.id)} ',
                                        maxLines: 1,
                                        overflow: TextOverflow.clip,
                                        style: body(10.5, color: P.cream.withValues(alpha: .6)),
                                      ),
                                    ),
                                    Icon(LucideIcons.copy, size: 10, color: P.cream.withValues(alpha: .6)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Join / Follow tucked in at the end of the pill (not for the owner)
                        if (!session.isOwner) ...[const SizedBox(width: 4), _JoinFollow(room: room)],
                      ],
                    ),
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
    final l = [for (final id in s.present) ?s.person(id)].where((p) => (p.level ?? 0) > 0).toList()..sort((a, b) => (b.level ?? 0).compareTo(a.level ?? 0));
    return l.take(3).toList();
  }
}

/// The pill's Join button (orange), then a heart to follow / unfollow once you're a member (RoomTopBar).
class _JoinFollow extends StatefulWidget {
  final VoiceRoom room;
  const _JoinFollow({required this.room});

  @override
  State<_JoinFollow> createState() => _JoinFollowState();
}

class _JoinFollowState extends State<_JoinFollow> {
  final _r = RoomRelations.instance;

  @override
  void initState() {
    super.initState();
    _r.addListener(_changed);
    _r.load();
  }

  @override
  void dispose() {
    _r.removeListener(_changed);
    super.dispose();
  }

  void _changed() => mounted ? setState(() {}) : null;

  Future<void> _set({required bool member, required bool on}) async {
    final name = widget.room.name;
    try {
      await _r.set(widget.room.id, member: member, on: on);
      if (mounted)
        showToast(context, member ? (on ? "You're now a member of $name" : 'You left $name membership') : (on ? 'Following $name' : 'Unfollowed $name'));
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "That didn't work. Try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.room.id;
    if (!_r.joined.contains(id)) {
      return GestureDetector(
        onTap: () => _set(member: true, on: true),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: const LinearGradient(colors: [Color(0xFFFFB347), Color(0xFFFF8A3D)]),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.userPlus, size: 12, color: Color(0xFF2A1205)),
              const SizedBox(width: 2),
              Text(
                'Join',
                style: body(11, weight: FontWeight.w800, color: const Color(0xFF2A1205)),
              ),
            ],
          ),
        ),
      );
    }
    final on = _r.followed.contains(id);
    return GestureDetector(
      onTap: () => _set(member: false, on: !on),
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(shape: BoxShape.circle, color: on ? P.coral.withValues(alpha: .2) : P.cream.withValues(alpha: .1)),
        child: Icon(on ? Icons.favorite : LucideIcons.heart, size: 14, color: on ? P.coral : P.cream.withValues(alpha: .8)),
      ),
    );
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
        Icon(Icons.verified, size: 11, color: P.onGold),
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
          child: Icon(LucideIcons.lock, size: 20, color: P.gold),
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
/// A welcome room's seats (NewbieUi.tsx NewbieSeatLayout): a bigger glowing host seat with the HOST tag, the regular
/// seats under it and, when the host has opened them, the 6 extra seats in their own section. Each person can hide
/// the seats (Seats ON / OFF), remembered on this phone.
class _NewbieSeatLayout extends StatefulWidget {
  final RoomSession session;
  final void Function(int) onTap;
  final void Function(String) onOwner;
  final double scale;
  const _NewbieSeatLayout({required this.session, required this.onTap, required this.onOwner, this.scale = 1});

  @override
  State<_NewbieSeatLayout> createState() => _NewbieSeatLayoutState();
}

class _NewbieSeatLayoutState extends State<_NewbieSeatLayout> with SingleTickerProviderStateMixin {
  static bool? _seatsOn;
  late final _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    if (_seatsOn == null) {
      SharedPreferences.getInstance().then((p) {
        _seatsOn = p.getString('pv-newbie-seats') != 'off';
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _seatsOn = !(_seatsOn ?? true));
    SharedPreferences.getInstance().then((p) => p.setString('pv-newbie-seats', _seatsOn! ? 'on' : 'off'));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final st = s.state!;
    final n = st.seats.length;
    if (n == 0) return const SizedBox();
    final k = min(MediaQuery.sizeOf(context).width, 430) / 393 * widget.scale;
    final host = (92 * k).roundToDouble();
    final size = (56 * k).roundToDouble();
    final on = _seatsOn ?? true;
    Widget seat(int i, double sz) => _Seat(session: s, index: i, size: sz, gold: true, onTap: () => widget.onTap(i), onOwner: widget.onOwner);
    final regular = [for (var i = 1; i < n && i < 10; i++) i];
    final extra = [for (var i = 10; i < n; i++) i];
    Widget wrap(List<int> seats) => Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 10,
      children: [
        for (final i in seats)
          SizedBox(
            width: size + 18,
            child: Center(child: seat(i, size)),
          ),
      ],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          children: [
            // The host: a glowing gold ring and the HOST tag
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    top: -12,
                    child: IgnorePointer(
                      child: FadeTransition(
                        opacity: Tween(begin: .55, end: 1.0).animate(_glow),
                        child: Container(
                          width: host + 46,
                          height: host + 46,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(colors: [Color(0x99F6D899), Color(0x00F6D899)], stops: [0, .68]),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFB8862F)],
                      ),
                      boxShadow: [BoxShadow(color: Color(0xB3E7BC72), blurRadius: 30)],
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF1A0F08)),
                      child: SizedBox(
                        width: host,
                        height: host,
                        child: OverflowBox(maxHeight: host * 2, alignment: Alignment.topCenter, child: seat(0, host)),
                      ),
                    ),
                  ),
                  Positioned(
                    top: -12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFD9A84F)]),
                        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 2))],
                      ),
                      child: Text(
                        'HOST',
                        style: body(10, weight: FontWeight.w800, color: const Color(0xFF2A1A0C), letterSpacing: 2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Room for the host's name, which hangs below the ring
            const SizedBox(height: 30),
            if (on) ...[const SizedBox(height: 4), wrap(regular)],
            if (on && extra.isNotEmpty)
              Container(
                margin: const EdgeInsets.fromLTRB(4, 14, 4, 0),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [P.gold.withValues(alpha: .12), P.gold.withValues(alpha: .03)],
                  ),
                  border: Border.all(color: P.gold.withValues(alpha: .3)),
                ),
                child: Column(
                  children: [
                    Text(
                      '✨ EXTRA WELCOME SEATS',
                      style: body(10.5, weight: FontWeight.w800, color: P.gold, letterSpacing: 2.3),
                    ),
                    const SizedBox(height: 10),
                    wrap(extra),
                  ],
                ),
              ),
          ],
        ),
        // Seats ON / OFF
        Positioned(
          top: 4,
          right: 8,
          child: GestureDetector(
            onTap: _toggle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: on ? P.gold.withValues(alpha: .25) : Colors.black.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: on ? P.gold.withValues(alpha: .5) : Colors.white.withValues(alpha: .2)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.armchair, size: 14, color: on ? P.gold : P.cream.withValues(alpha: .7)),
                  const SizedBox(width: 4),
                  Text(
                    'Seats ${on ? 'ON' : 'OFF'}',
                    style: body(10.5, weight: FontWeight.w800, color: on ? P.gold : P.cream.withValues(alpha: .7), letterSpacing: .5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SeatLayout extends StatelessWidget {
  final RoomSession session;
  final bool gold;
  final Pk? pk;
  final void Function(int) onTap;
  final void Function(String) onOwner;
  final double scale;
  const _SeatLayout({required this.session, required this.gold, this.pk, required this.onTap, required this.onOwner, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    final st = session.state!;
    final n = st.seats.length;
    if (n == 0) return const SizedBox();
    final k = min(MediaQuery.sizeOf(context).width, 430) / 393 * scale;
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
    // CP partners / BFF-tagged people side by side get their badge between the seats; tapping it opens their space
    Widget link(int a, int b, double size, double gap) => SeatLink(
      x: st.seats[a],
      y: st.seats[b],
      me: session.myId,
      gap: gap,
      size: size,
      onCp: (id) => openLoveHome(context, id),
      onTag: (id) => openBffSpace(context, userId: id),
    );
    final rest = [for (var i = 2; i < n; i++) i];
    final pairs = <List<int>>[for (var i = 0; i < rest.length; i += 2) rest.sublist(i, min(i + 2, rest.length))];
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            seat(0, big),
            if (n > 1) ...[link(0, 1, big, bigGap), seat(1, big)],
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
                  for (final (i, p) in pairs.indexed)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            seat(p[0], small),
                            if (p.length > 1) ...[link(p[0], p[1], small, smallGap), seat(p[1], small)],
                          ],
                        ),
                        // Between this pair's right seat and the next pair's first seat, in the gap between the pairs
                        if (i.isEven && p.length > 1 && i + 1 < pairs.length)
                          Positioned(left: small * 2 + smallGap, top: 0, width: smallGap, child: link(p[1], pairs[i + 1][0], small, smallGap)),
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
              children: [
                seat(i),
                if (i + 1 < n) ...[SizedBox(width: (unit * .26).roundToDouble()), seat(i + 1)],
              ],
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
  final double scale;
  const _PkArena({
    required this.session,
    required this.pk,
    required this.gold,
    required this.onTap,
    required this.onOwner,
    required this.toast,
    this.scale = 1,
  });

  @override
  Widget build(BuildContext context) {
    final st = session.state!;
    final n = st.seats.length;
    final k = min(MediaQuery.sizeOf(context).width, 430) / 393 * scale;
    final big = (80 * k).roundToDouble();
    final small = (56 * k).roundToDouble();
    final gap = (42 * k).roundToDouble();
    final phase = pk.pk?.phase;
    final ready = phase == 'ready';
    int? has(int i) => i < n ? i : null;
    Widget seat(int i, double size) =>
        _Seat(session: session, index: i, size: size, gold: gold, pkSide: ready ? pkSideOfSeat('1v1', i) : null, onTap: () => onTap(i), onOwner: onOwner);
    Widget pair(int a, int? b) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        seat(a, small),
        if (b != null) ...[SizedBox(width: gap), seat(b, small)],
      ],
    );
    // Two rows of two linked pairs; the PK seats are the outer ends of the bottom row
    final rows = [
      [(has(3), has(4)), (has(5), has(6))],
      [(has(pkRedSeat), has(7)), (has(8), has(pkBlueSeat))],
    ];
    // Any seat past the host and those eight only shows while someone is sitting on it
    final extra = [
      for (var i = 9; i < n; i++)
        if (st.seats[i] != null) i,
    ];
    Widget join(String side) {
      final at = side == 'red' ? pkRedSeat : pkBlueSeat;
      return PkJoinButton(side: side, disabled: phase == 'live' || at >= n || st.seats[at] != null, onTap: () async => toast(await session.takeSeat(at)));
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

/// The gold ring that grows and fades when someone lands on a seat (RoomParts.tsx Seat "landed").
class _Landed extends StatefulWidget {
  final String? id;
  final bool mine;
  final int index;
  final double size;
  const _Landed({required this.id, required this.mine, required this.index, required this.size});

  @override
  State<_Landed> createState() => _LandedState();
}

class _LandedState extends State<_Landed> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  bool _shown = false;

  @override
  void didUpdateWidget(_Landed old) {
    super.didUpdateWidget(old);
    if (widget.id != null && widget.id != old.id) {
      _shown = true;
      _c.forward(from: 0).whenComplete(() {
        if (mounted) setState(() => _shown = false);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.shrink();
    final size = widget.size;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          // The ring: 0.9 s, ease-out, 0.75 → 1.75 and fading
          final r = Curves.easeOut.transform((_c.value * 16 / 9).clamp(0.0, 1.0));
          // The label: 1.6 s, rises 14 pt, fades in over the first 15 % and out over the last 25 %
          final t = _c.value;
          final labelOpacity = t < .15 ? t / .15 : (t > .75 ? (1 - t) / .25 : 1.0);
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (r < 1)
                Transform.scale(
                  scale: .75 + r,
                  child: Opacity(
                    opacity: .95 * (1 - r),
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: P.gold, width: 2),
                        boxShadow: const [BoxShadow(color: Color(0xCCE7BC72), blurRadius: 18)],
                      ),
                    ),
                  ),
                ),
              if (widget.mine)
                Positioned(
                  top: -20 + 4 - 14 * t,
                  child: Opacity(
                    opacity: labelOpacity.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: .8 + .2 * min(1.0, t / .15),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: P.gold,
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4)],
                        ),
                        child: Text(
                          'Seat ${widget.index}',
                          style: body(10, weight: FontWeight.w800, color: P.ink),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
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
    final ownerAway = index == 0 && id == null && !closed && st.ownerId.isNotEmpty && st.ownerId != session.myId && !session.present.contains(st.ownerId);
    final owner = ownerAway ? session.person(st.ownerId) : null;
    final nameSize = size >= 70 ? 15.0 : (size < 50 ? 11.0 : 12.5);
    final nameW = min(max(72.0, size * 1.3), size * 1.6);
    final nameH = (nameSize * 1.4).roundToDouble();

    Widget avatar;
    if (id != null) {
      avatar = GestureDetector(
        onTap: onTap,
        // Press and hold to @tag them in the chat
        onLongPress: p == null || id == session.myId ? null : () => tagRoomPerson(context, p),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            // The frame is fitted by the wearer's VIP level (or the reward's own fit); the photo shrinks into its window
            VipAvatar(
              frame: p?.fx.frame,
              size: size,
              keepDrop: true,
              avatar: (a) => _PersonAvatar(url: p?.avatarUrl, size: a, speaking: speaking),
            ),
            // Their emote, over the seat for everyone
            if (session.emotes[id] case final em?)
              Positioned(
                top: 0,
                child: EmoteBurst(key: ValueKey(em.$3), emote: em.$1, result: em.$2, size: size),
              ),
          ],
        ),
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
            color: closed ? Colors.black.withValues(alpha: .4) : (gold ? P.wine2 : P.fg(.07)),
            boxShadow: closed || gold ? null : const [BoxShadow(color: Color(0xB37C4DFF), blurRadius: 18, offset: Offset(0, 8), spreadRadius: -8)],
          ),
          child: CustomPaint(
            painter: closed
                ? null
                : _DashedRing(
                    color: gold ? P.gold.withValues(alpha: .6) : const Color(0xFFB9A3FF).withValues(alpha: .6),
                    width: max(1.5, size / 42),
                    dashed: !gold,
                  ),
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
          // Every seat is the same height, framed or not: frame art that hangs lower draws over the gap below
          // instead of making this seat taller (that pushed the rows below up and down as people sat, left or
          // their frames loaded)
          SizedBox(
            width: size,
            height: size + (size * .15).roundToDouble(),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                OverflowBox(alignment: Alignment.topCenter, minHeight: 0, maxHeight: double.infinity, child: avatar),
                // Someone sitting down or moving here: a gold pulse, and "Seat N" over it when it's you
                Positioned(
                  left: 0,
                  top: 0,
                  width: size,
                  height: size,
                  child: _Landed(id: id, mine: id != null && id == session.myId, index: index, size: size),
                ),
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
                if (pkSide case final side?)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: size - 4,
                    child: Center(child: PkSeatTag(side: side)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: size,
            height: nameH,
            child: OverflowBox(
              maxWidth: nameW,
              child: VipName(
                vip: owner != null ? null : p?.vipLevel,
                room: true,
                align: Alignment.center,
                child: Text(
                  p?.name ?? owner?.name ?? (id != null ? 'Someone' : ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  // In their own name font, like the web's seat names (nameFace)
                  style: nameFace(
                    p?.nameFont,
                    body(
                      nameSize,
                      weight: FontWeight.w700,
                      color: owner != null ? P.cream.withValues(alpha: .6) : vipNameColor(p?.vipLevel),
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Welcome rooms: the golden NEWBIE tag under newcomers' names (never the host)
          // (the tag's room is kept under every seat in these rooms, so seats don't jump as tags come and go)
          if (session.room.newbie)
            ListenableBuilder(
              listenable: NewbieFlags.instance,
              builder: (_, _) => Visibility(
                visible: id != null && id != st.ownerId && NewbieFlags.instance.isNewbie(id),
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: const Padding(padding: EdgeInsets.only(top: 2), child: NewbieBadge()),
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
  final String? url;
  final double size;
  final bool speaking;
  const _PersonAvatar({this.url, required this.size, this.speaking = false});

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

class _SeatInviteDialog extends StatefulWidget {
  final String by;
  final int seat, fromSeat, expiresAt;
  final Future<void> Function(bool yes) onAnswer;
  const _SeatInviteDialog({super.key, required this.by, required this.seat, required this.fromSeat, required this.expiresAt, required this.onAnswer});

  @override
  State<_SeatInviteDialog> createState() => _SeatInviteDialogState();
}

class _SeatInviteDialogState extends State<_SeatInviteDialog> {
  Timer? _tick;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    HapticFeedback.mediumImpact();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _answer(bool yes) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onAnswer(yes);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A missing expiry counts as 15 s from when it arrived
    final left = widget.expiresAt > 0 ? ((widget.expiresAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil() : 15;
    if (left <= 0) return const SizedBox.shrink();
    final moving = widget.fromSeat >= 0;
    const ink = Color(0xFF1D1A22), soft = Color(0xFF4D4656), faint = Color(0xFF8D8796);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, _) => _answer(false),
      child: ColoredBox(
        color: Colors.black.withValues(alpha: .55),
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: .92, end: 1),
            duration: const Duration(milliseconds: 220),
            builder: (_, v, child) => Opacity(
              opacity: ((v - .92) / .08).clamp(0.0, 1.0),
              child: Transform.scale(scale: v, child: child),
            ),
            child: Container(
              width: 320,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 40, offset: Offset(0, 16))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF7D8E), Color(0xFFF4515B)]),
                    ),
                    child: const Icon(LucideIcons.mic, color: Colors.white, size: 24),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Seat invite',
                    style: body(16, weight: FontWeight.w800, color: ink),
                  ),
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: widget.by,
                          style: body(13.5, weight: FontWeight.w700, color: soft),
                        ),
                        TextSpan(
                          text: moving
                              ? ' invited you to move from seat No.${widget.fromSeat + 1} to seat No.${widget.seat + 1}.'
                              : ' invited you to seat No.${widget.seat + 1}.',
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    style: body(13.5, color: soft, height: 1.35),
                  ),
                  const SizedBox(height: 4),
                  Text('Expires in ${left}s', style: body(11.5, color: faint)),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: _busy ? null : () => _answer(false),
                          child: Container(
                            height: 44,
                            decoration: BoxDecoration(color: const Color(0xFFF1EDF4), borderRadius: BorderRadius.circular(99)),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(LucideIcons.x, size: 16, color: soft),
                                const SizedBox(width: 6),
                                Text(
                                  'Refuse',
                                  style: body(14, weight: FontWeight.w700, color: soft),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: _busy ? null : () => _answer(true),
                          child: Container(
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [Color(0xFFFF7D8E), Color(0xFFF4515B)]),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(LucideIcons.check, size: 16, color: Colors.white),
                                const SizedBox(width: 6),
                                Text(
                                  'Accept',
                                  style: body(14, weight: FontWeight.w700, color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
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
            border: Border.all(color: P.fg(.15)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.listOrdered, size: 16, color: P.cream),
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
            Icon(LucideIcons.volume2, size: 14, color: P.gold),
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
  const _ChatLine({super.key, required this.m, required this.session, required this.onName});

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
            TextSpan(
              children: [
                TextSpan(
                  text: m.senderId == session.myId ? 'You' : session.nameOf(m.senderId ?? ''),
                  style: body(12.5, weight: FontWeight.w600, color: const Color(0xFFFF6B81)),
                ),
                const TextSpan(text: ' added a video: '),
                TextSpan(
                  text: m.text,
                  style: body(12.5, weight: FontWeight.w600),
                ),
              ],
            ),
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
        final nameStyle = body(11, weight: FontWeight.w800, color: me ? P.pink : P.cream.withValues(alpha: .6));
        // VIPs' names shine like on the web (vipName(vip, "room")); everyone else keeps the plain colour
        final vip = p?.vipLevel ?? 0;
        final InlineSpan nameSpan = vip >= 1
            ? WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: VipName(vip: vip, room: true, child: Text(name, style: nameStyle.copyWith(color: vipNameColor(vip)))),
              )
            : TextSpan(text: name, style: nameStyle);
        final mention = !me && mentionsName(m.text, session.person(session.myId)?.name);
        // Your own line uses your profile's effects until the room's list has them (your bubble shows at once)
        final fx = (me && (p?.fx.isEmpty ?? true)) ? (SessionScope.read(context).profile?.fx ?? VipFx.none) : (p?.fx ?? VipFx.none);
        // Their VIP badge after the name (not on official messages)
        final badge = fx.badge != null && !m.official
            ? WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: VipBadge(badge: fx.badge!, size: 16),
                ),
              )
            : null;
        final nameLine = Text.rich(
          TextSpan(
            children: [
              nameSpan,
              if (m.official)
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsets.only(left: 3),
                    child: Icon(Icons.verified, size: 13, color: Color(0xFF4FA8FF)),
                  ),
                ),
              ?badge,
              // Their Parivar's sign after the name (RoomChat: ParivarTag)
              if (id != null)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: ParivarTag(userId: id),
                  ),
                ),
            ],
          ),
        );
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
                        nameLine,
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: netImage(
                            cacheWidth: 540,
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
                  : fx.bubble != null
                  // Their animated chat bubble: the bubble fits the message and the art's inner box sits over the text
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        nameLine,
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                          child: VipBubble(
                            bubble: fx.bubble!,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 38, minWidth: 84, maxWidth: 230),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              // As wide as the message (a short "hey" is a small bubble), up to 230; an alignment on
                              // the Container itself would stretch every bubble to the full 230
                              child: Align(
                                alignment: Alignment.centerLeft,
                                widthFactor: 1,
                                heightFactor: 1,
                                child: Text.rich(
                                  TextSpan(children: _mentions(m.text)),
                                  style: const TextStyle(
                                    shadows: [Shadow(color: Color(0xB3780A1E), blurRadius: 2, offset: Offset(0, 1))],
                                  ),
                                ),
                              ),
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
                            nameSpan,
                            if (m.official)
                              const WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: EdgeInsets.only(left: 3),
                                  child: Icon(Icons.verified, size: 13, color: Color(0xFF4FA8FF)),
                                ),
                              ),
                            ?badge,
                            if (id != null)
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 4),
                                  child: ParivarTag(userId: id),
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
          // Hold your own message to unsend it
          child: m.kind == 'text' && m.id != null && m.senderId != null && m.senderId == session.myId
              ? GestureDetector(behavior: HitTestBehavior.translucent, onLongPress: () => _hold(context), child: child)
              : child,
        ),
      ),
    );
  }

  void _hold(BuildContext context) {
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: P.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (m.imageUrl == null)
                SheetRow(
                  icon: LucideIcons.copy,
                  label: 'Copy',
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: m.text));
                    Navigator.pop(sheet);
                    if (context.mounted) showToast(context, 'Copied');
                  },
                ),
              SheetRow(
                icon: LucideIcons.undo2,
                label: 'Unsend',
                sub: 'Removed for everyone in this room',
                danger: true,
                onTap: () async {
                  // The line itself goes away once it's unsent, so the toast hangs on the screen behind it
                  final root = context.findAncestorStateOfType<ScaffoldState>()?.context ?? context;
                  Navigator.pop(sheet);
                  final err = await session.unsendChat(m);
                  if (root.mounted) showToast(root, err ?? 'Message unsent');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// @names in gold, like the web's MentionText.
  List<InlineSpan> _mentions(String text) {
    final out = <InlineSpan>[];
    text.splitMapJoin(
      RegExp(r'@[^\s@]+'),
      onMatch: (x) {
        // Yours glow gold, others are blue; "@Bharat_Pathania" reads "@Bharat Pathania"
        final mine = mentionsName(x[0], session.person(session.myId)?.name);
        out.add(
          TextSpan(
            text: x[0]!.replaceAll('_', ' '),
            style: body(
              12.5,
              weight: FontWeight.w800,
              color: mine ? P.gold : const Color(0xFF8FC3FF),
              height: 1.35,
            ).copyWith(backgroundColor: mine ? P.gold.withValues(alpha: .25) : null),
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [P.gold.withValues(alpha: .2), Colors.black.withValues(alpha: .4), Colors.black.withValues(alpha: .4)],
        ),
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
                  netImage(cacheWidth: 360, g!.imageUrl!, width: 44, height: 44, errorBuilder: (_, _, _) => Icon(LucideIcons.gift, color: P.gold))
                else
                  Icon(LucideIcons.gift, size: 36, color: P.gold),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: P.fg(.1))),
            ),
            child: Row(
              children: [
                Text("Receiver's", style: body(11.5, color: P.cream.withValues(alpha: .6))),
                const SizedBox(width: 10),
                const CoinIcon(size: 14),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'Coins +${_indian(e.earned)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body(11.5, weight: FontWeight.w800, color: P.gold),
                  ),
                ),
                if ((e.charm ?? 0) > 0) ...[
                  const SizedBox(width: 10),
                  Icon(Icons.favorite, size: 14, color: P.pink),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Charm +${_indian(e.charm!)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: body(11.5, weight: FontWeight.w800, color: P.pink),
                    ),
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

/// 1,23,456 (the web's toLocaleString("en-IN")).
String _indian(int n) {
  final neg = n < 0;
  var d = n.abs().toString();
  if (d.length > 3) {
    final last = d.substring(d.length - 3);
    var rest = d.substring(0, d.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    d = '${parts.join(',')},$last';
  }
  return neg ? '-$d' : d;
}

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

/* ---------------- room menu ---------------- */

final _tones = {
  'plain': [Color(0xFF4A2436), Color(0xFF22111B), P.goldLight],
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

  /// Drawn instead of the icon.
  final Widget? art;
  const _MenuTile({required this.icon, this.art, required this.label, this.tone = 'plain', required this.onTap});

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
                colors: quiet
                    ? [P.goldLight.withValues(alpha: .55), const Color(0xFF785028).withValues(alpha: .35)]
                    : const [Color(0xFFFFF4CF), Color(0xFFE2A93B), Color(0xFF8A5A12)],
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
                        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.fg(.3), Colors.transparent]),
                      ),
                    ),
                  ),
                  Center(
                    child: art ?? Icon(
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
  final VoidCallback onLeave, onQueue, onCoupleVideo;
  final void Function(String?) toast;
  const _RoomMenu({
    required this.onCoupleVideo,
    required this.session,
    required this.tools,
    required this.pk,
    required this.media,
    required this.onLeave,
    required this.onQueue,
    required this.toast,
  });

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
                child: Text(
                  'ID ${publicRoomId(s.room.id)} · ${formatCount((s.present.isNotEmpty ? s.present.length : (s.room.memberCount ?? 0)))} online',
                  style: body(11, color: P.muted),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'MODE',
                style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.5),
              ),
              if (s.isStaff)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ListenableBuilder(
                    listenable: media,
                    builder: (context, _) => Row(
                      children: [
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
                                // A Couple Room: picking YouTube goes straight to the link box
                                final link = id == 'WATCH' && isCoupleRoom(s.room);
                                if (link) onCoupleVideo();
                                final err = await media.setMode(id);
                                if (err != null) toast(err);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: media.mode == id ? P.coral.withValues(alpha: .15) : P.cream.withValues(alpha: .05),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: media.mode == id ? P.coral : P.line),
                                ),
                                child: Column(
                                  children: [
                                    Icon(icon, size: 20, color: media.mode == id ? P.coral : P.cream),
                                    const SizedBox(height: 4),
                                    Text(modeLabel[id]!, style: body(12.5, weight: FontWeight.w700)),
                                    Text(hint, style: body(10.5, color: P.muted)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: modeLabel[media.mode]),
                        TextSpan(
                          text: ' · the owner and admins set the mode',
                          style: body(12.5, color: P.muted),
                        ),
                      ],
                    ),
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
              Text(
                'MUSIC',
                style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.5),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.musicOff ? 'Off: the music is hidden and silent for you.' : "On: hear the room's songs. Turn off to hide the music.",
                      style: body(12, color: P.cream.withValues(alpha: .8)),
                    ),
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
                  // The Couple Room's own options: watch YouTube / listen to music together, and change the background
                  if (isCoupleRoom(s.room)) ...[
                    _MenuTile(
                      icon: LucideIcons.monitorPlay,
                      art: const YouTubeMark(width: 28, height: 20),
                      label: 'YouTube',
                      tone: 'rose',
                      onTap: () {
                        Navigator.pop(context);
                        onCoupleVideo();
                      },
                    ),
                    _MenuTile(
                      icon: LucideIcons.palette,
                      label: 'Background',
                      tone: 'ruby',
                      onTap: () => tool((ctx) => openCoupleSceneSheet(ctx, current: coupleSceneOf(s.room), onRoom: s.applyRoom, toast: toast)),
                    ),
                  ],
                  // The room's own games (each plays with the people in this room)
                  _MenuTile(
                    icon: LucideIcons.dices,
                    label: 'Ludo',
                    tone: 'emerald',
                    onTap: () => game(LudoScreen(roomId: s.room.id)),
                  ),
                  _MenuTile(
                    icon: LucideIcons.venetianMask,
                    label: 'Gaddaar',
                    tone: 'violet',
                    onTap: () => game(GaddarScreen(roomId: s.room.id)),
                  ),
                  _MenuTile(
                    icon: LucideIcons.crown,
                    label: 'Raja Mantri',
                    tone: 'gold',
                    onTap: () => game(RmcsTableScreen(roomKey: s.room.id)),
                  ),
                  _MenuTile(icon: LucideIcons.zap, label: 'Duo Dash', tone: 'sapphire', onTap: () => game(const DuoStartScreen())),
                  _MenuTile(
                    icon: LucideIcons.spade,
                    label: 'Jackaroo',
                    tone: 'rose',
                    onTap: () => game(JackarooScreen(roomId: s.room.id)),
                  ),
                  if (s.isStaff) ...[
                    _MenuTile(
                      icon: LucideIcons.settings,
                      label: 'Settings',
                      onTap: () => tool((ctx) => openRoomSettings(ctx, s, media: media)),
                    ),
                    _MenuTile(icon: LucideIcons.brush, label: 'Drawing', tone: 'saffron', onTap: () => tool(tools.openDrawing)),
                    _MenuTile(icon: LucideIcons.ticket, label: 'Lottery', tone: 'ruby', onTap: () => tool(tools.openLottery)),
                    _MenuTile(icon: LucideIcons.trophy, label: 'Scoreboard', tone: 'amber', onTap: () => tool(tools.openScoreboard)),
                    if (pk.pk == null && media.mode == 'VOICE')
                      _MenuTile(icon: LucideIcons.swords, label: 'Start PK', tone: 'pk', onTap: () => tool((ctx) => openCreatePk(ctx, pk))),
                    // YouTube Watch Together: pick, change or take off the video
                    if (media.mode == 'WATCH' && !isCoupleRoom(s.room)) ...[
                      _MenuTile(
                        icon: LucideIcons.plus,
                        label: media.video != null ? 'Change video' : 'Add video',
                        onTap: () => tool((ctx) => openAddVideo(ctx, media)),
                      ),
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
                    onTap: () => tool(
                      (ctx) => openChatInviteSheet(ctx, title: 'Invite to ${s.room.name}', kind: 'ROOM', roomId: s.room.id, code: publicRoomId(s.room.id)),
                    ),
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
                  // A real report about this room: the team reads it in the admin panel
                  _MenuTile(
                    icon: LucideIcons.megaphone,
                    label: 'Report',
                    onTap: () => tool((ctx) => openReport(ctx, ReportTarget(type: 'ROOM', ref: s.room.id, userId: s.room.ownerId, name: s.room.name))),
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

  /// 0 Online, 1 Members, 2 Contribution.
  final int tab;
  const _OnlinePanel({required this.session, required this.onPick, this.tab = 0});

  @override
  State<_OnlinePanel> createState() => _OnlinePanelState();
}

class _OnlinePanelState extends State<_OnlinePanel> {
  late int _tab = widget.tab;

  @override
  void initState() {
    super.initState();
    if (_tab == 2) WidgetsBinding.instance.addPostFrameCallback((_) => _loadBoard());
    RoomRelations.instance.load();
  }

  /// Members (RoomPeopleSheet.tsx MembersList): the owner, co-owners and admins, and you when you've joined. The
  /// web pads this with sample people; here only real ones show.
  Widget _members(RoomSession s) {
    final st = s.state;
    final owner = st?.ownerId ?? s.room.ownerId ?? '';
    final co = [
      for (final id in st?.coOwners ?? const <String>[])
        if (id != owner) id,
    ];
    final admins = [
      for (final id in st?.admins ?? const <String>[])
        if (id != owner && !co.contains(id)) id,
    ];
    final joined = RoomRelations.instance.joined.contains(s.room.id);
    Widget row(String id, String sub, {String? pill, bool vip = false}) {
      final p = s.person(id);
      return ListTile(
        onTap: id == s.myId
            ? null
            : () {
                Navigator.pop(context);
                widget.onPick(id);
              },
        leading: _PersonAvatar(url: p?.avatarUrl, size: 42),
        title: Text(
          id == s.myId ? 'You' : (p?.name ?? 'Someone'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: body(14, weight: FontWeight.w800),
        ),
        subtitle: Text(sub, style: body(12, color: P.muted)),
        trailing: pill == null ? null : Pill(tone: vip ? PillTone.vip : PillTone.normal, children: [Text(pill)]),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (!s.isOwner)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: P.cream.withValues(alpha: .05), borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    joined
                        ? "You're a member${admins.contains(s.myId)
                              ? ' and an admin'
                              : co.contains(s.myId)
                              ? ' and a co-owner'
                              : ''} of this room"
                        : 'Join to become a member of this room',
                    style: body(12.5, color: P.cream.withValues(alpha: .8)),
                  ),
                ),
                GestureDetector(
                  onTap: () => RoomRelations.instance.set(s.room.id, member: true, on: !joined).then((_) {
                    if (mounted) setState(() {});
                  }, onError: (_) {}),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: joined ? P.cream.withValues(alpha: .1) : P.coral, borderRadius: BorderRadius.circular(99)),
                    child: Text(
                      joined ? 'Joined' : 'Join',
                      style: body(12, weight: FontWeight.w700, color: joined ? P.cream : Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (owner.isNotEmpty) row(owner, 'Owner · ID ${publicUserId(owner)}', pill: 'Owner', vip: true),
        for (final id in co) row(id, 'Co-owner · ID ${publicUserId(id)}', pill: 'Co-owner', vip: true),
        for (final id in admins) row(id, 'Admin · ID ${publicUserId(id)}', pill: 'Admin'),
        if (joined && !s.isOwner && !admins.contains(s.myId) && !co.contains(s.myId)) row(s.myId, 'Member'),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Text(
            '${fmtIn(s.room.memberCount ?? 0)} members.${s.isOwner ? ' Tap someone to make them an admin or remove them.' : ''}',
            style: body(11, color: P.muted),
          ),
        ),
      ],
    );
  }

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
      final list = [for (final id in s.present) s.person(id) ?? RoomPerson(userId: id)]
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
                    for (final (i, t) in [(0, 'Online ${list.length}'), (1, 'Members ${fmtIn(s.room.memberCount ?? 0)}'), (2, 'Contribution')])
                      Padding(
                        padding: const EdgeInsets.only(right: 20),
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _tab = i);
                            if (i == 2 && _board == null) _loadBoard();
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
              if (_tab == 1)
                Expanded(child: _members(s))
              else if (_tab == 0)
                Expanded(
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      final seat = st?.seatOf(p.userId) ?? -1;
                      final role = p.userId == st?.ownerId
                          ? 'owner'
                          : ((st?.coOwners.contains(p.userId) ?? false) ? 'co-owner' : ((st?.admins.contains(p.userId) ?? false) ? 'admin' : null));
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
                              child: VipName(
                                vip: p.vipLevel,
                                room: true,
                                child: Text(
                                  p.userId == s.myId ? 'You' : (p.name ?? 'Someone'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: nameFace(p.nameFont, body(14, weight: FontWeight.w800, color: vipNameColor(p.vipLevel))),
                                ),
                              ),
                            ),
                            if (role != null) ...[const SizedBox(width: 6), _RoleBadge(role: role)],
                          ],
                        ),
                        subtitle: Text(
                          [if (seat >= 0) 'On seat ${seat + 1}', if (p.level != null) 'Lv ${p.level}'].join(' · '),
                          style: body(12, color: P.muted),
                        ),
                        // Their VIP badge art (the web's VipBadgeFor), the plain pill only when there's no badge picture
                        trailing: p.fx.badge != null ? VipBadge(badge: p.fx.badge!, size: 22) : p.vipLevel != null ? Pill(tone: PillTone.vip, children: [Text('VIP${p.vipLevel}')]) : null,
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
                      ? Center(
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
            netImage(cacheWidth: 360, gift!.imageUrl!, width: 36, height: 36, errorBuilder: (_, _, _) => const Icon(LucideIcons.gift, color: Colors.white))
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
  final bool cp;
  const _GiftPanel({required this.session, this.to, this.cp = false});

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
  List<String> _order = const [];
  String? _lucky;

  /// Free gifts in your Bag (the Package tab): gift id → how many are left.
  Map<String, int> _pkg = const {};
  final _message = TextEditingController();
  static const _package = 'Package';
  static const _qty = [1, 5, 10, 99];
  static const _messageMax = 60;

  RoomSession get s => widget.session;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _loadBag() async {
    try {
      final (list, _) = await getMyRewards();
      final out = <String, int>{};
      for (final r in list) {
        if (r.itemType == 'GIFT' && r.giftId != null && (r.remaining ?? 0) > 0) out[r.giftId!] = (out[r.giftId!] ?? 0) + r.remaining!;
      }
      if (mounted) setState(() => _pkg = out);
    } catch (_) {}
  }

  int get _myVip {
    final p = SessionScope.read(context).profile;
    return p?.vipActive == true ? (p?.vipLevel ?? 0) : 0;
  }

  bool _locked(Gift g) => g.vipLevel != null && _myVip < g.vipLevel!;

  /// The picked gift and the first ones on this tab are unpacked while you look, one at a time, so Send plays at once.
  final Set<String> _warmed = {};
  void _warmTab(List<Gift> gifts) {
    final urls = [
      for (final g in gifts)
        if ((g.animationUrl ?? '').isNotEmpty && _warmed.add(g.animationUrl!)) g.animationUrl!,
    ];
    if (urls.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      for (final u in urls) {
        if (!mounted) return;
        await warmGiftAnimationNow(context, u);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _to = widget.to;
    _load();
    _loadBag();
    // Tab order from the admin's gift categories, and the lucky-coins rule (shown before sending: a Play Store rule).
    Api.instance
        .call('/api/v1/gifts/categories')
        .then((d) {
          if (mounted) setState(() => _order = [for (final c in listOf(d)) ?str(obj(c)?['name'])]);
        })
        .catchError((_) {});
    Api.instance
        .call('/api/v1/gifts/lucky-info', auth: true)
        .then((d) {
          if (mounted) setState(() => _lucky = _luckyText(obj(d)));
        })
        .catchError((_) {});
  }

  static String? _luckyText(Map<String, dynamic>? i) {
    if (i == null || i['enabled'] != true) return null;
    final tiers = [for (final t in listOf(i['returnTiers'])) ?obj(t)];
    num n(Map<String, dynamic> m, String k) => numOf(m[k]) ?? 0;
    if (i['mode'] != 'RANGE' && tiers.isNotEmpty) {
      final lo = tiers.map((t) => n(t, 'minPct')).reduce((a, b) => a < b ? a : b);
      final hi = tiers.map((t) => n(t, 'maxPct')).reduce((a, b) => a > b ? a : b);
      final top = tiers.reduce((a, b) => n(b, 'maxPct') > n(a, 'maxPct') ? b : a);
      final who = i['payee'] == 'SENDER' ? 'you' : 'the person who gets it';
      return "Lucky coins: every gift gives $who $lo% to $hi% of the gift's price back, by luck. Most gifts give a small part; "
          '${str(top['name']) ?? 'the top tier'} (${n(top, 'minPct')}%–${n(top, 'maxPct')}%) has about a ${n(top, 'chance')}% chance. It is a chance, not a promise.';
    }
    return 'Lucky coins: a gift can give the person who gets it random extra coins (${formatCoins(n(i, 'min').toInt())} to ${formatCoins(n(i, 'max').toInt())}). '
        'Each gift has about a ${n(i, 'chancePercent')}% chance, and a big win is about ${n(i, 'bigWinPercent')}%. It is a chance, not a promise.';
  }

  Future<void> _load() async {
    try {
      final l = await getGiftCatalog();
      if (!mounted) return;
      setState(() {
        _gifts = l;
        bool isCp(String c) => c.toUpperCase() == 'CP' || c.toUpperCase().startsWith('CP ');
        _cat = l.isEmpty ? '' : (widget.cp ? l.map((g) => g.category).firstWhere(isCp, orElse: () => l.first.category) : l.first.category);
      });
    } catch (_) {
      if (mounted) setState(() => _error = "Gifts didn't load. Try again.");
    }
  }

  /// Who you can send to: you first ("Me"), then the people on seats (the one you tapped first), else the owner.
  List<String> get _targets {
    final st = s.state;
    final seated = [
      for (final u in st?.seats ?? const <String?>[])
        if (u != null && u != s.myId) u,
    ];
    final to = widget.to;
    final others = to != null && to != s.myId && !seated.contains(to) ? [to, ...seated] : seated;
    final owner = st?.ownerId ?? '';
    return {
      s.myId,
      ...(others.isNotEmpty ? others : (owner.isEmpty || owner == s.myId ? const <String>[] : [owner])),
    }.toList();
  }

  String? get _defaultTo => _targets.where((i) => i != s.myId).firstOrNull ?? (_targets.isEmpty ? null : _targets.first);

  Future<void> _send() async {
    final g = _pick, to = _to ?? _defaultTo;
    if (g == null || to == null || _busy) return;
    final pkg = _cat == _package;
    if (pkg) {
      final have = _pkg[g.id] ?? 0;
      if (have < _count) return showToast(context, 'You only have $have ${g.name} in your package');
    } else {
      if (_locked(g)) {
        final v = _myVip;
        return showToast(context, '${g.name} VIP${g.vipLevel} se unlock hota hai${v > 0 ? '. Aap abhi VIP$v ho.' : '. VIP lo aur level badhao.'}');
      }
      final total = g.price * _count;
      if (s.balance != null && s.balance! < total) return showToast(context, 'Not enough coins. You need ${formatCoins(total)}.');
    }
    setState(() => _busy = true);
    final r = await s.sendGift(g, to, _count, fromBag: pkg, message: g.announce ? _message.text : null);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r != null) {
      showToast(context, r);
    } else {
      _message.clear();
      rememberSentGift(g.animationUrl);
      if (pkg) unawaited(_loadBag());
      Navigator.pop(context);
    }
  }

  /// Picks a tab and its first gift (the web resets the count too).
  void _tab(String c, List<Gift> all) {
    final first = c == _package
        ? all.where((g) => (_pkg[g.id] ?? 0) > 0).firstOrNull
        : (all.where((g) => g.inTab(c)).toList()..sort((a, b) => a.price.compareTo(b.price))).firstOrNull;
    setState(() {
      _cat = c;
      if (first != null) _pick = first;
      _count = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final gifts = _gifts;
    final all = gifts ?? const <Gift>[];
    final cats =
        <String>{
          for (final g in all) ...[g.category, ...g.tabs],
        }.toList()..sort((a, b) {
          final ia = _order.indexOf(a), ib = _order.indexOf(b);
          return (ia < 0 ? 999 : ia).compareTo(ib < 0 ? 999 : ib);
        });
    final tabs = [...cats, _package];
    if (!tabs.contains(_cat)) _cat = tabs.first;
    final isPkg = _cat == _package;
    final shown = isPkg
        ? all.where((g) => (_pkg[g.id] ?? 0) > 0).toList()
        : (all.where((g) => g.inTab(_cat)).toList()..sort((a, b) => a.price.compareTo(b.price)));
    if (_pick == null || (!shown.contains(_pick) && shown.isNotEmpty && !all.contains(_pick))) _pick = shown.firstOrNull;
    _warmTab([?_pick, ...shown.take(5)]);
    final g = _pick;
    final targets = _targets;
    final to = _to ?? _defaultTo;
    final myVip = _myVip;
    final locked = g != null && !isPkg && _locked(g);
    final total = (g?.price ?? 0) * _count;
    final have = g == null ? 0 : (_pkg[g.id] ?? 0);
    final canAfford = isPkg ? have >= _count : (s.balance == null || total <= s.balance!);
    final big = g?.announce == true;
    final vipTab = cats.isNotEmpty && _cat.toUpperCase().contains('VIP');
    final cpTab = _cat.toUpperCase() == 'CP' || _cat.toUpperCase().startsWith('CP ');
    final muted = P.muted;
    final line = Colors.white.withValues(alpha: .08);
    return Container(
      color: const Color(0xFF17141B),
      height: MediaQuery.sizeOf(context).height * .82,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            // Title and close (BottomSheet title="Send a gift")
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Send a gift', style: display(20, color: P.cream)),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .08)),
                      child: Icon(LucideIcons.x, size: 18, color: P.cream),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_lucky != null)
                          Container(
                            margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: P.gold.withValues(alpha: .1),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: P.gold.withValues(alpha: .25)),
                            ),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'Lucky coins:',
                                    style: body(11, weight: FontWeight.w700, color: P.gold, height: 1.35),
                                  ),
                                  TextSpan(text: _lucky!.replaceFirst('Lucky coins:', '')),
                                ],
                              ),
                              style: body(11, color: P.cream.withValues(alpha: .8), height: 1.35),
                            ),
                          ),
                        // Recipients: round pictures with names, the chosen one ringed gold → coral
                        SizedBox(
                          height: 76,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                            children: [
                              for (final id in targets)
                                GestureDetector(
                                  onTap: () => setState(() => _to = id),
                                  child: Container(
                                    width: 56,
                                    margin: const EdgeInsets.only(right: 12),
                                    child: Column(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(2),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: id == to
                                                ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.gold, P.coral])
                                                : null,
                                          ),
                                          child: _PersonAvatar(url: s.person(id)?.avatarUrl, size: 44),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          id == s.myId ? 'Me' : s.nameOf(id),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: body(10.5, weight: id == to ? FontWeight.w700 : FontWeight.w400, color: id == to ? P.cream : muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // Categories, underlined gold
                        Container(
                          height: 36,
                          decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: line)),
                          ),
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            children: [
                              for (final c in tabs)
                                GestureDetector(
                                  onTap: () => _tab(c, all),
                                  behavior: HitTestBehavior.opaque,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 16),
                                    child: IntrinsicWidth(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          const Spacer(),
                                          Text(
                                            c,
                                            style: body(13, weight: FontWeight.w600, color: c == _cat ? P.cream : muted),
                                          ),
                                          const SizedBox(height: 9),
                                          Container(
                                            height: 2,
                                            decoration: BoxDecoration(color: c == _cat ? P.gold : Colors.transparent, borderRadius: BorderRadius.circular(2)),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (vipTab)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                            child: Text(
                              '👑 VIP gifts level ke saath unlock hote hain${myVip > 0 ? ' · aap VIP$myVip ho' : ' · VIP lo aur unlock karo'}.',
                              style: body(11.5, color: P.gold),
                            ),
                          ),
                        if (!isPkg && g != null && (g.charm != null || g.luckyMax != null || g.vipLevel != null || g.perk != null || g.frameDays != null))
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                            child: Text.rich(
                              TextSpan(
                                style: body(11.5, color: P.cream.withValues(alpha: .7)),
                                children: [
                                  TextSpan(
                                    text: g.name,
                                    style: body(11.5, weight: FontWeight.w700, color: P.cream),
                                  ),
                                  if (g.charm != null) TextSpan(text: ' · Charm +${_indian(g.charm!)}'),
                                  if (g.perk != null) ...[
                                    const TextSpan(text: ' · '),
                                    TextSpan(
                                      text: g.perk,
                                      style: body(11.5, color: P.cream),
                                    ),
                                  ],
                                  if (g.frameDays != null) ...[
                                    const TextSpan(text: ' · '),
                                    TextSpan(
                                      text: 'Avatar Frame (${g.frameDays} din)',
                                      style: body(11.5, color: P.cream),
                                    ),
                                  ],
                                  if (g.luckyMax != null) ...[
                                    const TextSpan(text: ' · Gain up to '),
                                    TextSpan(
                                      text: _indian(g.luckyMax!),
                                      style: body(11.5, weight: FontWeight.w700, color: P.gold),
                                    ),
                                    const TextSpan(text: ' Gold Coins'),
                                  ],
                                  if (g.vipLevel != null)
                                    TextSpan(
                                      text: ' · VIP${g.vipLevel}${locked ? ' se unlock' : ' ✓'}',
                                      style: body(11.5, color: locked ? P.coral : P.gold),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        if (cpTab)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                            child: Text('💞 CP gifts: send these to your CP partner.', style: body(11.5, color: P.pink)),
                          ),
                      ],
                    ),
                  ),
                  if (_error != null)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: TextButton(
                          onPressed: _load,
                          child: Text(_error!, style: body(13, color: P.coral)),
                        ),
                      ),
                    )
                  else if (gifts == null)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)),
                      ),
                    )
                  else if (isPkg && shown.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'Your package is empty. Package gifts you get land here.',
                          textAlign: TextAlign.center,
                          style: body(12.5, color: muted),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      sliver: SliverGrid(
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: .8,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          childCount: shown.length,
                          (_, i) => _GiftTile(
                            g: shown[i],
                            on: shown[i].id == g?.id,
                            locked: !isPkg && _locked(shown[i]),
                            package: isPkg ? (_pkg[shown[i].id] ?? 0) : null,
                            onTap: () {
                              setState(() => _pick = shown[i]);
                              // Ready before you press Send
                              warmGiftAnimation(context, shown[i].animationUrl);
                            },
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Footer: message (big gifts), wallet, quantity, send
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              decoration: BoxDecoration(
                color: const Color(0xFF17141B),
                border: Border(top: BorderSide(color: line)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (big)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: LinearGradient(colors: [const Color(0xFF5B1FA8).withValues(alpha: .35), const Color(0xFFC2408F).withValues(alpha: .25)]),
                        border: Border.all(color: const Color(0xFFF6D899).withValues(alpha: .4)),
                      ),
                      child: Row(
                        children: [
                          const Icon(LucideIcons.megaphone, size: 16, color: Color(0xFFFFD98A)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _message,
                              maxLength: _messageMax,
                              onChanged: (_) => setState(() {}),
                              style: body(13, color: P.cream),
                              decoration: InputDecoration(
                                isDense: true,
                                counterText: '',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                hintText: 'Write a message for everyone to see…',
                                hintStyle: body(13, color: P.cream.withValues(alpha: .45)),
                              ),
                            ),
                          ),
                          Text('${_message.text.length}/$_messageMax', style: body(10.5, color: muted)),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () => openWallet(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: P.cream.withValues(alpha: .06), borderRadius: BorderRadius.circular(99)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CoinIcon(size: 16),
                              const SizedBox(width: 4),
                              Text(
                                s.balance == null ? '…' : formatCoins(s.balance!),
                                style: body(12, weight: FontWeight.w700, color: P.cream),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(color: P.cream.withValues(alpha: .06), borderRadius: BorderRadius.circular(99)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final n in _qty)
                              GestureDetector(
                                onTap: () => setState(() => _count = n),
                                child: Container(
                                  height: 28,
                                  constraints: const BoxConstraints(minWidth: 32),
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: _count == n ? P.cream : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                                  child: Text(
                                    '×$n',
                                    style: body(11.5, weight: FontWeight.w700, color: _count == n ? P.ink : P.cream.withValues(alpha: .7)),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: g == null || to == null ? null : _send,
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: canAfford && !locked && g != null && g.legendary && !isPkg
                            ? const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFC9954A)])
                            : null,
                        color: canAfford && !locked && g != null ? (g.legendary && !isPkg ? null : P.coral) : P.cream.withValues(alpha: .1),
                      ),
                      child: _busy
                          ? const Center(
                              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                            )
                          : Builder(
                              builder: (_) {
                                final fg = !(canAfford && !locked && g != null) ? muted : (g.legendary && !isPkg ? const Color(0xFF2A1A0C) : Colors.white);
                                final who = to == null ? '' : (to == s.myId ? 'myself' : s.nameOf(to));
                                return Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        g == null
                                            ? 'Pick a gift'
                                            : (locked ? '🔒 VIP${g.vipLevel} se unlock' : 'Send ${g.name}${_count > 1 ? ' ×$_count' : ''} to $who'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: body(15, weight: FontWeight.w700, color: fg),
                                      ),
                                    ),
                                    if (g != null) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                                        child: isPkg
                                            ? Text(
                                                'Free',
                                                style: body(12, weight: FontWeight.w700, color: fg),
                                              )
                                            : Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const CoinIcon(size: 14),
                                                  const SizedBox(width: 2),
                                                  Text(
                                                    _indian(total),
                                                    style: body(12, weight: FontWeight.w700, color: fg),
                                                  ),
                                                ],
                                              ),
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    big ? 'Everyone in Panchayat sees a server notification for this gift.' : 'Tap Combo after sending to send it again.',
                    textAlign: TextAlign.center,
                    style: body(10.5, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One gift in the panel's grid (GiftPanel.tsx): VIP tag, legendary sparkle, a pulse while picked, price or "Free · ×n".
class _GiftTile extends StatelessWidget {
  final Gift g;
  final bool on, locked;
  final int? package;
  final VoidCallback onTap;
  const _GiftTile({required this.g, required this.on, required this.locked, required this.package, required this.onTap});

  @override
  Widget build(BuildContext context) {
    Widget art = SizedBox(
      width: 44,
      height: 44,
      child: g.imageUrl != null
          ? netImage(
              g.imageUrl!,
              cacheWidth: 180,
              gaplessPlayback: true,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Icon(LucideIcons.gift, size: 32, color: P.gold),
            )
          : Icon(LucideIcons.gift, size: 32, color: P.gold),
    );
    if (locked) {
      art = Stack(
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: .45,
            child: ColorFiltered(colorFilter: const ColorFilter.matrix(_greyMatrix), child: art),
          ),
          Icon(LucideIcons.lock, size: 16, color: P.cream),
        ],
      );
    }
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: on ? P.gold.withValues(alpha: .1) : Colors.transparent,
          border: Border.all(color: on ? P.gold.withValues(alpha: .6) : Colors.transparent),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                on ? _GiftBeat(child: art) : art,
                const SizedBox(height: 6),
                Text(
                  g.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: body(11, weight: FontWeight.w600, color: P.cream),
                ),
                const SizedBox(height: 2),
                if (package != null)
                  Text(
                    'Free · ×$package',
                    style: body(10.5, weight: FontWeight.w700, color: const Color(0xFF7FE8DC)),
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const CoinIcon(size: 12),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(
                          _indian(g.price),
                          maxLines: 1,
                          style: body(10.5, weight: FontWeight.w700, color: P.gold),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            if (g.vipLevel != null && package == null)
              Positioned(
                right: -2,
                top: -8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: locked ? P.cream.withValues(alpha: .15) : null,
                    gradient: locked ? null : const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72)]),
                  ),
                  child: Text(
                    'VIP${g.vipLevel}',
                    style: body(9, weight: FontWeight.w900, color: locked ? P.cream.withValues(alpha: .7) : const Color(0xFF2A1A0C)),
                  ),
                ),
              )
            else if (g.legendary)
              Positioned(right: 2, top: -4, child: Icon(LucideIcons.sparkles, size: 12, color: P.gold)),
          ],
        ),
      ),
    );
  }
}

const _greyMatrix = <double>[.2126, .7152, .0722, 0, 0, .2126, .7152, .0722, 0, 0, .2126, .7152, .0722, 0, 0, 0, 0, 0, 1, 0];

/// The picked gift's gentle beat (scale 1 → 1.12 → 1, every 0.8 s).
class _GiftBeat extends StatefulWidget {
  final Widget child;
  const _GiftBeat({required this.child});

  @override
  State<_GiftBeat> createState() => _GiftBeatState();
}

class _GiftBeatState extends State<_GiftBeat> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..repeat();
  late final Animation<double> _s = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.12), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.12, end: 1.0), weight: 1),
  ]).animate(_c);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _s, child: widget.child);
}

/// The bar above the tabs while you're in a room you minimized (components/rooms/LiveVoiceBar.tsx).
class LiveRoomBar extends StatelessWidget {
  const LiveRoomBar({super.key});

  /// What the room is doing (the web's MiniRoom): who is talking, else the song on air, else how many are on mic.
  static String _miniStatus(RoomSession s) {
    if (s.voice != VoiceStatus.connected) return 'Connecting…';
    final talking = s.speaking.where((id) => id != s.myId).toList();
    if (talking.isNotEmpty) {
      final names = talking.take(2).map(s.nameOf).join(' & ');
      return '$names ${talking.length > 1 ? 'are' : 'is'} talking';
    }
    final song = s.activePlayer?.current?.title ?? (s.songOnAirPlaying ? s.songOnAir : null);
    if (song != null && song.isNotEmpty) return '🎵 $song';
    if (s.onSeat) return s.micOn ? 'On a seat · mic on' : 'On a seat · mic off';
    final onMic = s.state?.seats.where((u) => u != null).length ?? 0;
    return onMic > 0 ? '$onMic on mic' : 'Listening';
  }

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
                        _miniStatus(s),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: body(11, color: s.voice == VoiceStatus.connected ? P.speak : P.cream.withValues(alpha: .65)),
                      ),
                    ],
                  ),
                ),
                // Who is talking right now (the web's MiniRoom)
                for (final id in s.speaking.where((x) => x != s.myId).take(2))
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: _PersonAvatar(url: s.person(id)?.avatarUrl, size: 24, speaking: true),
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
                  icon: Icon(LucideIcons.x, size: 19, color: P.cream),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/* ---------------- profile card (RoomOverlays.tsx RoomProfileCard) ---------------- */

typedef _CardTag = ({String partner, String relation, int intimacy, String? nickname});

class _RoomCard extends StatefulWidget {
  final RoomSession session;
  final String who;
  final bool observer;
  final BuildContext outer;
  final void Function(String?) toast;
  final void Function(String id) gift;
  const _RoomCard({required this.session, required this.who, required this.observer, required this.outer, required this.toast, required this.gift});

  @override
  State<_RoomCard> createState() => _RoomCardState();
}

class _RoomCardState extends State<_RoomCard> {
  UserProfile? _pub;
  List<_CardTag>? _tags;
  final Map<String, UserProfile> _partners = {};

  RoomSession get s => widget.session;
  String get who => widget.who;
  bool get me => who == s.myId;

  static const _ink = Color(0xFF1C1820), _grey = Color(0xFF8D8796), _blue = Color(0xFF3AA0F0);

  @override
  void initState() {
    super.initState();
    getPublicProfile(who).then((p) => mounted ? setState(() => _pub = p) : null, onError: (_) {});
    _loadTags();
    RoomSocial.instance.need(who, s.myId);
  }

  Future<void> _loadTags() async {
    try {
      final raw = listOf(await Api.instance.call('/api/v1/tags/user/${Uri.encodeComponent(who)}', auth: true, forbiddenIsAccess: true));
      final tags = <_CardTag>[
        for (final x in raw)
          if (obj(x) case final o? when str(o['a']) != null && str(o['b']) != null)
            (
              partner: str(o['a']) == who ? str(o['b'])! : str(o['a'])!,
              relation: str(o['relation']) ?? 'besties',
              intimacy: (numOf(o['intimacy']) ?? 0).toInt(),
              nickname: str(o['nickname']),
            ),
      ]..sort((x, y) => y.intimacy.compareTo(x.intimacy));
      if (!mounted) return;
      setState(() => _tags = tags);
      for (final t in tags.take(3)) {
        getPublicProfile(t.partner).then((p) => mounted ? setState(() => _partners[t.partner] = p) : null, onError: (_) {});
      }
    } catch (_) {
      if (mounted) setState(() => _tags = const []);
    }
  }

  void _close() => Navigator.of(context).pop();

  Future<void> _run(Future<String?> f) async => widget.toast(await f);

  Widget _action(IconData icon, String label, VoidCallback onTap, {bool danger = false}) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle, color: danger ? const Color(0xFFFFE3E5) : const Color(0xFFF1EDF4)),
            child: Icon(icon, size: 18, color: danger ? const Color(0xFFE2404A) : const Color(0xFF3A3340)),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: body(11, weight: FontWeight.w600, color: danger ? const Color(0xFFE2404A) : const Color(0xFF3A3340), height: 1.15),
          ),
        ],
      ),
    ),
  );

  Widget _section(String title, List<Widget> actions, {String? note}) => Container(
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.only(top: 12),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Color(0x0F000000))),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: body(10.5, weight: FontWeight.w700, color: _grey, letterSpacing: 1.5),
        ),
        const SizedBox(height: 4),
        GridView.count(crossAxisCount: 4, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: .95, children: actions),
        if (note != null) Text(note, style: body(11.5, color: const Color(0xFF6D6575))),
      ],
    ),
  );

  Widget _note(String t) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: const Color(0xFFF6F3F8), borderRadius: BorderRadius.circular(12)),
    child: Text(t, style: body(11.5, color: const Color(0xFF6D6575))),
  );

  Widget _pill(String label, IconData icon, VoidCallback onTap, {Gradient? gradient, Color? color}) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 44,
      decoration: BoxDecoration(color: color, gradient: gradient, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: body(13, weight: FontWeight.w700, color: Colors.white),
            ),
          ),
        ],
      ),
    ),
  );

  static const _giftGradient = LinearGradient(colors: [Color(0xFFFF7D8E), Color(0xFFF4515B)]);

  Widget _tagTitle(String name) {
    final best = (_tags ?? const <_CardTag>[]).where((t) => bffTagLevel(t.intimacy) >= 3).firstOrNull;
    if (best == null) return const SizedBox.shrink();
    final rel = bffRelations[best.relation] ?? bffRelations['besties']!;
    final owner = _partners[best.partner]?.fullName ?? s.nameOf(best.partner);
    final title = "$owner's ${rel.$1}";
    final c = rel.$3;
    final deep = Color.lerp(c, Colors.black, .35)!;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.all(1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: LinearGradient(colors: [const Color(0xFFFFE3A3), c, const Color(0xFFE7BC72)]),
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 2, 8, 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(colors: [deep, c]),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(rel.$2, style: const TextStyle(fontSize: 12)),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    best.nickname != null && best.nickname!.isNotEmpty ? '$title · “${best.nickname}”' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body(11, weight: FontWeight.w800, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tagStrip(String name) {
    final tags = _tags ?? const <_CardTag>[];
    return GestureDetector(
      onTap: () {
        _close();
        openBffSpace(widget.outer, userId: me ? null : who, name: name);
      },
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(colors: [Color(0xFFFBEAFF), Color(0xFFFFF1F4)]),
        ),
        child: Row(
          children: [
            Text(
              'Intimate space',
              style: body(12, weight: FontWeight.w800, color: const Color(0xFF7A3FA8)),
            ),
            const Spacer(),
            for (final t in tags.take(3))
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Avatar(url: _partners[t.partner]?.avatarUrl ?? s.person(t.partner)?.avatarUrl, size: 28),
                    Positioned(
                      right: -6,
                      bottom: -4,
                      child: Text((bffRelations[t.relation] ?? bffRelations['besties']!).$2, style: const TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
              ),
            if (_tags != null && tags.isEmpty) Text('No tags yet', style: body(11.5, color: const Color(0xFFA5A3BD))),
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text('›', style: body(14, color: const Color(0xFFA5A3BD))),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: Listenable.merge([s, RoomSocial.instance]), builder: (context, _) => _build(context));
  }

  /// "His/Her CP" on the banner: the words and the partner's photo, opening the couple's Love Home.
  Widget? _cpPill() {
    final cp = RoomSocial.instance.coupleOf(who);
    if (cp == null) return null;
    final partnerId = cp.a == who ? cp.b : cp.a;
    final partner = cp.people[partnerId];
    final g = _pub?.gender;
    final whose = me
        ? 'My CP'
        : g == 'male'
        ? 'His CP'
        : g == 'female'
        ? 'Her CP'
        : 'His/Her CP';
    final name = partner?.name ?? 'Partner';
    return GestureDetector(
      onTap: () {
        _close();
        openLoveHome(widget.outer, who);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 4, 0, 4),
        decoration: const BoxDecoration(
          color: Color(0x73000000),
          borderRadius: BorderRadius.horizontal(left: Radius.circular(99)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              whose,
              style: display(14, weight: FontWeight.w800, color: Colors.white),
            ),
            const SizedBox(width: 8),
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: .8), width: 2),
              ),
              child: partner?.avatarUrl != null
                  ? ClipOval(child: netImage(partner!.avatarUrl!, width: 44, height: 44, fit: BoxFit.cover, cacheWidth: 132))
                  : Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF7FA8), Color(0xFFB0245A)]),
                      ),
                      child: Text(
                        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                        style: display(17.6, weight: FontWeight.w800, color: Colors.white),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _build(BuildContext context) {
    final st = s.state;
    final p = s.person(who);
    final pub = _pub;
    final name = pub?.fullName ?? p?.name ?? 'Someone';
    final fx = pub?.fx ?? p?.fx ?? VipFx.none;
    final official = pub?.officialCode != null;
    final banner = pub?.bannerUrl;
    final owner = st?.ownerId ?? s.room.ownerId;
    final role = who == owner
        ? 'owner'
        : (st?.coOwners.contains(who) ?? false)
        ? 'co-owner'
        : (st?.admins.contains(who) ?? false)
        ? 'admin'
        : null;
    final onMic = (st?.seatOf(who) ?? -1) >= 0;
    final myCo = st?.coOwners.contains(s.myId) ?? false;
    final ownerPower = s.isOwner || myCo;
    final canModerate = s.isStaff;
    final manage = !me && canModerate && (ownerPower || (who != owner && role == null));
    final muted = st?.mutedUsers.contains(who) ?? false;
    final uid = pub?.officialCode ?? pub?.publicId ?? publicUserId(who);
    final observer = widget.observer;

    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        GestureDetector(
          onTap: () {
            _close();
            openUserProfile(widget.outer, who);
          },
          child: Container(
            decoration: fx.frame == null ? const BoxDecoration(shape: BoxShape.circle, color: Colors.white) : null,
            padding: EdgeInsets.all(fx.frame == null ? 4 : 0),
            // Room for the frame's art, so it doesn't cover the name or the buttons
            margin: fx.frame == null
                ? EdgeInsets.zero
                : () {
                    final fit = frameFit(fx.frame!.layout, 76);
                    return EdgeInsets.only(left: max(0.0, fit.side - 12), right: fit.side, bottom: fit.below + 4);
                  }(),
            child: VipAvatar(
              frame: fx.frame,
              size: 76,
              avatar: (a) => _PersonAvatar(url: pub?.avatarUrl ?? p?.avatarUrl, size: a),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: nameFace(pub?.nameFont, body(19, weight: FontWeight.w800, color: _ink)),
                      ),
                    ),
                    if (official) ...[const SizedBox(width: 6), const Icon(Icons.verified, size: 20, color: Color(0xFF2D8CFF))],
                    if (fx.badge != null) ...[const SizedBox(width: 6), VipBadge(badge: fx.badge!, size: 18)],
                    if (role != null) ...[const SizedBox(width: 6), _RoleBadge(role: role)],
                  ],
                ),
                const SizedBox(height: 2),
                if (official)
                  Text(
                    'Official Panchayat account',
                    style: body(12, weight: FontWeight.w800, color: const Color(0xFF2D8CFF)),
                  )
                else if (pub?.internal != true)
                  Row(
                    children: [
                      if (pub?.gender == 'male')
                        const Padding(
                          padding: EdgeInsets.only(right: 3),
                          child: Icon(LucideIcons.mars, size: 12, color: Color(0xFF3B8CF5)),
                        ),
                      if (pub?.gender == 'female')
                        const Padding(
                          padding: EdgeInsets.only(right: 3),
                          child: Icon(LucideIcons.venus, size: 12, color: Color(0xFFFF5C9A)),
                        ),
                      if ((pub?.level ?? p?.level) case final lv?)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFFFF8455), Color(0xFFF0512D)],
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Lv.${max(1, lv)}',
                            style: body(9.5, weight: FontWeight.w800, color: Colors.white, height: 1),
                          ),
                        )
                      else
                        Container(
                          width: 36,
                          height: 16,
                          decoration: BoxDecoration(color: const Color(0x0F000000), borderRadius: BorderRadius.circular(4)),
                        ),
                      const SizedBox(width: 4),
                      if (pub != null) CharmBadge(points: pub.charmPoints ?? 0, legacy: pub.charmLegacy, showCount: true, light: true),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            elevation: 24,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 112,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (banner != null)
                          netImage(banner, fit: BoxFit.cover, cacheWidth: 720)
                        else
                          SvgPicture.asset('assets/art/cover-rose-lanterns.svg', fit: BoxFit.cover),
                        if (_cpPill() case final pill?) Positioned(right: 0, bottom: 8, child: pill),
                        Positioned(
                          right: 10,
                          top: 10,
                          child: GestureDetector(
                            onTap: _close,
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x59000000)),
                              child: const Icon(LucideIcons.x, size: 16, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The avatar rides 28 pt up over the banner
                        Transform.translate(offset: const Offset(0, -28), child: head),
                        Transform.translate(
                          offset: const Offset(0, -20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  GestureDetector(
                                    onTap: () {
                                      Clipboard.setData(ClipboardData(text: uid));
                                      widget.toast('ID $uid copied');
                                    },
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'ID: $uid',
                                          style: body(13, weight: FontWeight.w700, color: _grey),
                                        ),
                                        const SizedBox(width: 4),
                                        const Icon(LucideIcons.copy, size: 14, color: _grey),
                                      ],
                                    ),
                                  ),
                                  const Spacer(),
                                  ParivarTag(userId: who, height: 40),
                                ],
                              ),
                              _tagTitle(name),
                              if ((pub?.bio ?? '').isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    pub!.bio!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: body(13, color: const Color(0xFF5B5163)),
                                  ),
                                ),
                              _tagStrip(name),
                              if (me)
                                Padding(
                                  padding: const EdgeInsets.only(top: 16),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _pill('My profile', LucideIcons.user, () {
                                          _close();
                                          openUserProfile(widget.outer, who);
                                        }, color: _blue),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _pill('Gift', LucideIcons.gift, () {
                                          _close();
                                          widget.gift(who);
                                        }, gradient: _giftGradient),
                                      ),
                                    ],
                                  ),
                                )
                              else if (!observer) ...[
                                Padding(
                                  padding: const EdgeInsets.only(top: 16),
                                  child: Row(
                                    children: [
                                      Expanded(child: FriendButton(userId: who, light: true)),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _pill('Chat', LucideIcons.messageCircle, () {
                                          _close();
                                          openChatWith(widget.outer, userId: who, name: name, avatarUrl: pub?.avatarUrl ?? p?.avatarUrl);
                                        }, color: _blue),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _pill('Gift', LucideIcons.gift, () {
                                          _close();
                                          widget.gift(who);
                                        }, gradient: _giftGradient),
                                      ),
                                    ],
                                  ),
                                ),
                                ProposeButton(userId: who, name: name, light: true, onBeforeOpen: _close),
                              ],
                              if (me && onMic)
                                _section('Your seat', [
                                  _action(s.micOn ? LucideIcons.micOff : LucideIcons.mic, s.micOn ? 'Mute' : 'Unmute', () => _run(s.toggleMic())),
                                  if (!s.isOwner)
                                    _action(LucideIcons.eye, 'Spectate', () {
                                      _close();
                                      _run(s.leaveSeat());
                                    }),
                                ], note: s.isOwner ? 'As the owner, your seat is fixed at the top of the room.' : null),
                              if (manage)
                                _section(s.isOwner ? 'Owner tools' : 'Admin tools', [
                                  if (role != 'co-owner') ...[
                                    if (onMic) ...[
                                      _action(muted ? LucideIcons.mic : LucideIcons.micOff, muted ? 'Unmute' : 'Mute', () => _run(s.setUserMuted(who, !muted))),
                                      if (who != owner) _action(LucideIcons.userMinus, 'Lift up', () => _run(s.removeFromMic(who))),
                                    ] else
                                      _action(LucideIcons.mic, 'Invite to mic', () => _run(s.inviteToSeat(who))),
                                  ],
                                  if (ownerPower && role != 'co-owner')
                                    _action(
                                      role == 'admin' ? LucideIcons.shieldOff : LucideIcons.shield,
                                      role == 'admin' ? 'Remove admin' : 'Make admin',
                                      () => _run(s.setAdmin(who, role != 'admin')),
                                    ),
                                  if (s.isOwner)
                                    _action(
                                      role == 'co-owner' ? LucideIcons.shieldOff : LucideIcons.crown,
                                      role == 'co-owner' ? 'Remove co-owner' : 'Make co-owner',
                                      () => _run(s.setCoOwner(who, role != 'co-owner')),
                                    ),
                                  if (role != 'co-owner') ...[
                                    _action(LucideIcons.userX, 'Kick out', () => _run(s.kick(who)), danger: true),
                                    _action(LucideIcons.ban, 'Ban', () async {
                                      if (await confirmDialog(context, 'Ban $name?', "They can't come back to this room until unbanned.", 'Ban'))
                                        _run(s.ban(who));
                                    }, danger: true),
                                  ],
                                ]),
                              if (observer && !me)
                                Container(
                                  margin: const EdgeInsets.only(top: 12),
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(color: P.ink, borderRadius: BorderRadius.circular(16)),
                                  child: ObserverPanel(roomId: s.room.id, userId: who, name: name, onDone: _close),
                                ),
                              if (!manage && canModerate && !me)
                                _note(role == 'owner' ? 'This is the room owner.' : 'Only the owner can manage another admin.'),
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
      ),
    );
  }
}

/// Gold filigree borders and a crown for VIP rooms (the web's VipDecor in VoiceRoom.tsx).
class _VipDecor extends StatefulWidget {
  const _VipDecor();
  @override
  State<_VipDecor> createState() => _VipDecorState();
}

class _VipDecorState extends State<_VipDecor> with SingleTickerProviderStateMixin {
  late final AnimationController _bob = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat(reverse: true);

  @override
  void dispose() {
    _bob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 85.6;
    return Stack(
      children: [
        Positioned.fill(
          left: 8,
          top: 8,
          right: 8,
          bottom: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: P.gold.withValues(alpha: .25)),
            ),
          ),
        ),
        Positioned.fill(
          left: 14,
          top: 14,
          right: 14,
          bottom: 14,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: P.gold.withValues(alpha: .10)),
            ),
          ),
        ),
        Positioned(
          top: top,
          left: 0,
          right: 0,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _bob,
              builder: (context, child) => Transform.translate(offset: Offset(0, -3 * Curves.easeInOut.transform(_bob.value)), child: child),
              child: Center(
                child: Icon(
                  LucideIcons.crown,
                  size: 20,
                  color: P.gold,
                  shadows: [Shadow(color: P.gold.withValues(alpha: .8), blurRadius: 8)],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/* ---------------- @mentions (the web's components/rooms/Mentions.tsx) ---------------- */

/// "Bharat Pathania" → "Bharat_Pathania" (one token, so it can be typed and found again).
String mentionHandle(String name) => name.trim().replaceAll(RegExp(r'\s+'), '_');
String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s_]+'), '_');

/// The "@word" being typed at the end of the message, or null.
String? mentionQuery(String text) => RegExp(r'(^|\s)@([^\s@]{0,30})$').firstMatch(text)?.group(2);

/// True when the text mentions this name (its full handle or, for a longer name, its first word).
bool mentionsName(String? text, String? name) {
  if (text == null || name == null || name.trim().isEmpty) return false;
  final h = _norm(mentionHandle(name));
  final first = _norm(name.trim().split(RegExp(r'\s+')).first);
  return RegExp(r'@[^\s@]+').allMatches(text).any((t) {
    final x = _norm(t[0]!.substring(1)).replaceAll(RegExp(r'[.,!?:;]+$'), '');
    return x == h || (first.length > 1 && x == first);
  });
}

/// The open room's chat box, for [tagRoomPerson].
void Function(String tag)? _tagSink;

/// Tags someone in the room chat (press and hold their seat). With a name you gave them, asks which name to use.
Future<void> tagRoomPerson(BuildContext context, RoomPerson p) async {
  if ((p.name ?? '').trim().isEmpty) return;
  HapticFeedback.mediumImpact();
  final names = tagNamesOf(p);
  var pick = names.first;
  if (names.length > 1) {
    final chosen = await _openSheet<String>(
      context,
      (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('Tag as', style: display(17))),
          for (final (i, n) in names.indexed)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.pop(sheet, n),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.fg(.1))),
                child: Row(children: [
                  _PersonAvatar(url: p.avatarUrl, size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('@$n', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14.5, weight: FontWeight.w700)),
                      Text(i == 0 ? 'The name you gave them (only you see it)' : 'Their own name', style: body(11.5, color: P.muted)),
                    ]),
                  ),
                  Icon(LucideIcons.atSign, size: 16, color: P.gold),
                ]),
              ),
            ),
        ]),
      ),
    );
    if (chosen == null) return;
    pick = chosen;
  }
  _tagSink?.call('@${mentionHandle(pick)} ');
}

/// The names someone can be tagged by: the name you gave them first, then their own.
List<String> tagNamesOf(RoomPerson p) => [p.name!, if (p.realName != null && p.realName != p.name) p.realName!];

/// Typing "@" in the room chat lists the people in the room; picking one puts "@Their_Name " in the message.
class _MentionPicker extends StatelessWidget {
  final RoomSession session;
  final TextEditingController draft;
  const _MentionPicker({required this.session, required this.draft});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: draft,
    builder: (context, v, _) {
      final q = mentionQuery(v.text);
      if (q == null) return const SizedBox.shrink();
      final s = session;
      // Seated people, the owner and listeners, not you
      final ids = <String>{for (final id in s.state?.seats ?? const <String?>[]) ?id, if ((s.state?.ownerId ?? '').isNotEmpty) s.state!.ownerId, ...s.present}
        ..remove(s.myId);
      // Each name they can be tagged by: the one you gave them (only you see it) and their own
      final people = [
        for (final id in ids)
          if (s.person(id) case final p? when (p.name ?? '').trim().isNotEmpty)
            for (final tag in tagNamesOf(p)) (p: p, tag: tag),
      ].where((x) => _norm(x.tag).contains(_norm(q))).take(6).toList();
      if (people.isEmpty) return const SizedBox.shrink();
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 160),
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: child),
        ),
        child: Container(
          constraints: const BoxConstraints(maxHeight: 220),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: const Color(0xF21B1530),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: .1)),
            boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 10))],
          ),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              for (final (:p, :tag) in people)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    final next = v.text.replaceFirst(RegExp(r'@([^\s@]{0,30})$'), '@${mentionHandle(tag)} ');
                    draft.value = TextEditingValue(
                      text: next,
                      selection: TextSelection.collapsed(offset: next.length),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      children: [
                        _PersonAvatar(url: p.avatarUrl, size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(children: [
                              TextSpan(text: tag),
                              if (p.realName != null && tag != p.realName) TextSpan(text: '  your name for them', style: body(11, color: P.cream.withValues(alpha: .5))),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: body(13, weight: FontWeight.w600),
                          ),
                        ),
                        Icon(LucideIcons.atSign, size: 14, color: P.gold),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
