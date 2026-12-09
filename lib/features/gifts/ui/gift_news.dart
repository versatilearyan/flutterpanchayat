/// Server-wide gift news (lib/app/gift-news-store.tsx + components/gifts/GiftBanner.tsx): when anyone sends a big gift
/// the server announces it on /topic/gift-news, and a purple-and-gold ribbon slides across the top of the app with the
/// sender's message. Tapping asks before taking you to that room; × closes just that one. Turned off in Settings
/// (pn.giftNews), only gifts you sent or got show. Drawn on the root overlay so it shows over a room too.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart' show giftById, getGiftCatalog;
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart' show getRoomById;
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

class _News {
  final String id, fromId, toId, fromName, toName, giftId, roomId, message;
  final String? fromAvatar, toAvatar, roomName;
  final int count;
  _News(this.id, this.fromId, this.toId, this.fromName, this.toName, this.giftId, this.roomId, this.message, this.fromAvatar, this.toAvatar, this.roomName, this.count);
}

class GiftNewsHost extends StatefulWidget {
  final Widget child;
  const GiftNewsHost({super.key, required this.child});

  @override
  State<GiftNewsHost> createState() => _GiftNewsHostState();
}

class _GiftNewsHostState extends State<GiftNewsHost> {
  VoidCallback? _unsub;
  final _queue = <_News>[];
  final _seen = <String>{};
  OverlayEntry? _entry;
  Timer? _timer;
  var _seq = 0;

  @override
  void initState() {
    super.initState();
    _unsub = Realtime.instance.subscribe('/topic/gift-news', _onNews);
    getGiftCatalog().catchError((_) => <Never>[]);
  }

  @override
  void dispose() {
    _unsub?.call();
    _timer?.cancel();
    _entry?.remove();
    super.dispose();
  }

  Future<void> _onNews(dynamic body) async {
    final b = obj(body);
    final giftId = str(b?['giftId']);
    if (b == null || giftId == null || b['roomId'] == null) return;
    final ev = '${b['eventId'] ?? ''}';
    if (ev.isNotEmpty && !_seen.add(ev)) return;
    if (_seen.length > 300) _seen.remove(_seen.first);
    final me = SessionScope.read(context).profile?.id ?? '';
    final from = '${b['fromUserId']}', to = '${b['toUserId']}';
    final mine = from == me || to == me;
    if (!mine && (await SharedPreferences.getInstance()).getBool('pn.giftNews') == false) return;
    if (!mounted) return;
    final msg = (str(b['message']) ?? '').trim();
    _queue.add(_News(
      '${_seq++}',
      from,
      to,
      from == me ? 'You' : (str(b['fromName']) ?? 'Someone'),
      to == me ? 'you' : (str(b['toName']) ?? 'someone'),
      giftId,
      '${b['roomId']}',
      msg.length > 50 ? msg.substring(0, 50) : msg,
      httpsUrl(b['fromAvatar']),
      httpsUrl(b['toAvatar']),
      str(b['roomName']),
      numOf(b['count'])?.toInt() ?? 1,
    ));
    if (_queue.length > 20) _queue.removeAt(1);
    if (_entry == null) _show();
  }

  void _show() {
    if (_queue.isEmpty || !mounted) return;
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    if (overlay == null) return;
    final n = _queue.first;
    final key = GlobalKey<_RibbonState>();
    _entry = OverlayEntry(builder: (_) => _Ribbon(key: key, news: n, onTap: () => _ask(n), onClose: () => _next(n)));
    overlay.insert(_entry!);
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 8), () => key.currentState?.leave().then((_) => _next(n)) ?? _next(n));
  }

  void _next(_News n) {
    _timer?.cancel();
    if (_queue.isNotEmpty && _queue.first.id == n.id) _queue.removeAt(0);
    _entry?.remove();
    _entry = null;
    if (_queue.isNotEmpty) Future.delayed(const Duration(milliseconds: 300), _show);
  }

  Future<void> _ask(_News n) async {
    final here = RoomSession.current.value?.room.id == n.roomId;
    _next(n);
    if (here || !mounted) return;
    final nav = Navigator.of(context, rootNavigator: true);
    final go = await showDialog<bool>(
      context: nav.context,
      builder: (c) => AlertDialog(
        backgroundColor: P.surface,
        title: Text('Join this room?', textAlign: TextAlign.center, style: display(18, color: P.cream)),
        content: Text('${n.fromName} sent a gift in ${n.roomName ?? 'a room'}. Go there now?', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .8))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Not now', style: body(13, color: P.muted))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Go to room', style: body(13, weight: FontWeight.w800, color: P.gold))),
        ],
      ),
    );
    if (go != true || !nav.mounted) return;
    try {
      final room = await getRoomById(n.roomId);
      if (nav.mounted) await openRoom(nav.context, room);
    } catch (_) {
      if (nav.mounted) showToast(nav.context, "That room isn't open now.");
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Ribbon extends StatefulWidget {
  final _News news;
  final VoidCallback onTap, onClose;
  const _Ribbon({super.key, required this.news, required this.onTap, required this.onClose});

  @override
  State<_Ribbon> createState() => _RibbonState();
}

class _RibbonState extends State<_Ribbon> with TickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 520))..forward();
  late final _sway = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);

  Future<void> leave() async {
    if (!mounted) return;
    await _in.reverse();
  }

  @override
  void dispose() {
    _in.dispose();
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.news;
    final gift = giftById(n.giftId);
    final here = RoomSession.current.value?.room.id == n.roomId;
    final to = n.toId == n.fromId ? (n.fromName == 'You' ? 'yourself' : 'themselves') : n.toName;
    final line = '${n.fromName} sent ${gift?.name ?? 'a gift'}${n.count > 1 ? ' ×${n.count}' : ''} to $to in ${n.roomName ?? 'a room'}${n.message.isNotEmpty ? ' · “${n.message}”' : ''}';
    return Positioned(
      left: 12,
      right: 12,
      top: MediaQuery.paddingOf(context).top + 52,
      child: SlideTransition(
        position: Tween(begin: const Offset(1.1, 0), end: Offset.zero).animate(CurvedAnimation(parent: _in, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn)),
        child: Material(
          color: Colors.transparent,
          child: GestureDetector(
            onTap: widget.onTap,
            child: SizedBox(
              height: 40,
              child: Row(children: [
                AnimatedBuilder(
                  animation: _sway,
                  builder: (_, c) => Transform.rotate(angle: (_sway.value - .5) * .2, child: Transform.scale(scale: 1 + .06 * _sway.value, child: c)),
                  child: SizedBox(width: 40, height: 40, child: gift?.imageUrl != null ? MediaArt(url: gift!.imageUrl, size: 40, quiet: true) : const Center(child: Text('🎁', style: TextStyle(fontSize: 26)))),
                ),
                Expanded(
                  child: Transform.translate(
                    offset: const Offset(-18, 0),
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.only(left: 22, right: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: const LinearGradient(colors: [Color(0xF54C188C), Color(0xEB8428A0), Color(0xE0BE3C8C)]),
                        border: Border.all(color: const Color(0x8CF6D899)),
                        boxShadow: const [BoxShadow(color: Color(0xB39646DC), blurRadius: 16, offset: Offset(0, 4), spreadRadius: -4)],
                      ),
                      child: Row(children: [
                        _face(n.fromAvatar),
                        Transform.translate(offset: const Offset(-6, 0), child: _face(n.toAvatar)),
                        Expanded(child: _Marquee(text: line)),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            gradient: here ? null : const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF3C4), Color(0xFFF0C66A)]),
                            color: here ? const Color(0xFF4C1888) : null,
                          ),
                          child: Text(here ? 'Here' : 'Join', style: body(10.5, weight: FontWeight.w800, color: here ? Colors.white : const Color(0xFF5B1FA8))),
                        ),
                        GestureDetector(
                          onTap: widget.onClose,
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            width: 24,
                            height: 24,
                            margin: const EdgeInsets.only(left: 4),
                            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x40000000)),
                            child: const Icon(LucideIcons.x, size: 14, color: Colors.white70),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _face(String? url) => Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF8A2BB8), width: 1.5), color: Colors.white24),
        clipBehavior: Clip.antiAlias,
        child: url != null ? netImage(cacheWidth: 360, url, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()) : const Icon(Icons.person, size: 14, color: Colors.white70),
      );
}

/// One line that scrolls sideways when it's longer than the space.
class _Marquee extends StatefulWidget {
  final String text;
  const _Marquee({required this.text});

  @override
  State<_Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<_Marquee> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(vsync: this, duration: const Duration(seconds: 7));

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = body(11.5, weight: FontWeight.w700, color: Colors.white);
    return LayoutBuilder(builder: (_, box) {
      final tp = TextPainter(text: TextSpan(text: widget.text, style: style), maxLines: 1, textDirection: TextDirection.ltr)..layout();
      final over = tp.width - box.maxWidth;
      if (over <= 0) {
        _t.stop();
        return Align(alignment: Alignment.centerLeft, child: Text(widget.text, maxLines: 1, style: style));
      }
      if (!_t.isAnimating) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_t.isAnimating) _t.repeat();
        });
      }
      return ClipRect(
        child: AnimatedBuilder(
          animation: _t,
          builder: (_, c) {
            // Hold, scroll to the end, hold.
            final v = ((_t.value - .15) / .7).clamp(0.0, 1.0);
            return Transform.translate(offset: Offset(-over * Curves.easeInOut.transform(v), 0), child: c);
          },
          child: OverflowBox(alignment: Alignment.centerLeft, maxWidth: double.infinity, child: Text(widget.text, maxLines: 1, softWrap: false, style: style)),
        ),
      );
    });
  }
}
