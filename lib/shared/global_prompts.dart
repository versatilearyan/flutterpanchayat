/// App-wide prompts mounted once above every page (app.dart), like the web's AppShell:
/// - SarpanchBanner (components/sarpanch/SarpanchBanner.tsx): a SYSTEM chat message (Sarpanch, Munshi ji, Daroga)
///   slides a banner down from the top for 7 s; tapping it opens that chat.
/// - ParivarRedPacketPrompt (components/parivar/ParivarFamilyExtras.tsx): a red banner for 12 s when your Parivar gets
///   a red packet (PARIVAR_REDPACKET on /user/queue/notify), with "Chat kholo" to the family chat.
/// - RewardWon (components/market/RewardWon.tsx): "You won!" when the server gives you a spend reward
///   (/user/queue/rewards), with the item's art and a button to your Bag.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/native/notify_sound.dart';
import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/core/utils/format.dart' show fmtIn;
import 'package:panchayat/features/chat/data/chat_api.dart';
import 'package:panchayat/features/chat/state/chat_store.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/chat/ui/conversation_screen.dart';
import 'package:panchayat/features/cp/ui/cp_proposal_prompt.dart' show appNavigatorKey;
import 'package:panchayat/features/discover/ui/sarpanch_screen.dart' show OfficialTick, SarpanchScreen, getSarpanch;
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/market/ui/bag_screen.dart';
import 'package:panchayat/features/parivar/data/parivar_api.dart' show parivarProfile;
import 'package:panchayat/features/parivar/ui/parivar_chat_screen.dart';
import 'package:panchayat/features/profile/data/users_api.dart' show getPublicProfile;
import 'package:panchayat/features/voice_rooms/data/room_api.dart' show giftById, getGiftCatalog;
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

const _typeText = {'GIFT': 'Gift', 'CHAT_BUBBLE': 'Chat bubble', 'ENTRY_EFFECT': 'Entry effect', 'PROFILE_EFFECT': 'Profile effect'};
String rewardTypeText(String t) => _typeText[t] ?? (t.isEmpty ? '' : t[0] + t.substring(1).toLowerCase().replaceAll('_', ' '));

class GlobalPrompts extends StatefulWidget {
  final bool signedIn;
  final String? myId;
  final Widget child;

  /// Your new coin balance, pushed by the server after gifts (sent or received) and purchases (/user/queue/wallet).
  final void Function(int coins)? onCoins;
  const GlobalPrompts({super.key, required this.signedIn, required this.myId, required this.child, this.onCoins});

  @override
  State<GlobalPrompts> createState() => _GlobalPromptsState();
}

typedef _Notice = ({String id, String? title, String? text, String? imageUrl, String? fromId, String? conversationId});

class _GlobalPromptsState extends State<GlobalPrompts> {
  final List<VoidCallback> _unsubs = [];
  _Notice? _n;
  Timer? _hide;
  static ({String userId, String? avatarUrl})? _sarpanch;
  final Map<String, ({String? name, String? avatarUrl})> _people = {};
  final List<BagReward> _won = [];
  ({String id, String parivarId, String from, int coins})? _packet;
  Timer? _packetHide;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void didUpdateWidget(GlobalPrompts old) {
    super.didUpdateWidget(old);
    if (old.signedIn != widget.signedIn || old.myId != widget.myId) _watch();
  }

  void _watch() {
    for (final u in _unsubs) {
      u();
    }
    _unsubs.clear();
    if (!widget.signedIn) {
      _hide?.cancel();
      setState(() {
        _n = null;
        _won.clear();
      });
      return;
    }
    _unsubs.add(Realtime.instance.subscribe('/user/queue/chat', _onChat));
    _unsubs.add(Realtime.instance.subscribe('/user/queue/rewards', _onRewards));
    _unsubs.add(Realtime.instance.subscribe('/user/queue/notify', _onNotify));
    _unsubs.add(Realtime.instance.subscribe('/user/queue/wallet', _onWallet));
    // A friend request (FOLLOWED) or an accepted one (FRIEND_NEW), the events the web's activity store listens for
    _unsubs.add(Realtime.instance.subscribe('/user/queue/notify', (body) {
      final t = obj(body)?['type'];
      if (t == 'FOLLOWED' || t == 'FRIEND_NEW') NotifySound.play();
    }));
  }

  /// Live balance, on every device (the web's store.tsx): PK Coins are their own currency and never touch the coin
  /// balance; earned or granted ones get a note.
  void _onWallet(dynamic body) {
    final o = obj(body);
    if (o == null) return;
    if (o['type'] == 'PK_COINS') {
      final c = numOf(o['change'])?.toInt() ?? 0;
      final kind = o['kind'];
      final ctx = appNavigatorKey.currentContext;
      if (c > 0 && (kind == 'EARN' || kind == 'GRANT') && ctx != null) {
        showToast(ctx, '+${fmtIn(c)} PK Coins${kind == 'GRANT' ? ' from Panchayat' : ''}');
      }
      return;
    }
    final b = numOf(o['balance']);
    if (b != null && b.isFinite) widget.onCoins?.call(b < 0 ? 0 : b.floor());
  }

  @override
  void dispose() {
    _hide?.cancel();
    _packetHide?.cancel();
    for (final u in _unsubs) {
      u();
    }
    super.dispose();
  }

  // ---- Sarpanch banner ----

  void _onChat(dynamic body) {
    final m = readMessage(body);
    // A message someone else sent you: the phone's notification sound
    if (m != null && m.senderId != null && m.senderId != widget.myId) NotifySound.play();
    if (m == null || !mounted || m.type != 'SYSTEM' || (m.senderId != null && m.senderId == widget.myId)) return;
    setState(() => _n = (id: m.id, title: m.title, text: m.text, imageUrl: m.imageUrl, fromId: m.senderId, conversationId: m.conversationId));
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 7), () => mounted ? setState(() => _n = null) : null);
    if (_sarpanch == null) {
      getSarpanch().then((p) {
        if (p.userId.isNotEmpty) _sarpanch = (userId: p.userId, avatarUrl: p.avatarUrl);
        if (mounted) setState(() {});
      }, onError: (_) {});
    }
    final other = _otherId;
    if (other != null && !_people.containsKey(other)) {
      _people[other] = (name: null, avatarUrl: null);
      getPublicProfile(other).then((p) {
        if (mounted) setState(() => _people[other] = (name: p.fullName, avatarUrl: p.avatarUrl));
      }, onError: (_) {});
    }
  }

  /// Another official account (Munshi ji, Daroga): its own name, not "Sarpanch".
  String? get _otherId {
    final f = _n?.fromId;
    return f != null && RegExp(r'^\d+$').hasMatch(f) && f != _sarpanch?.userId ? f : null;
  }

  void _openNotice() {
    final n = _n;
    _hide?.cancel();
    setState(() => _n = null);
    final nav = appNavigatorKey.currentState;
    if (n == null || nav == null) return;
    final store = ChatStore.current;
    final other = _otherId;
    final userId = other ?? _sarpanch?.userId;
    final conv = n.conversationId == null || n.conversationId!.isEmpty ? null : n.conversationId;
    final Widget page = userId == null && conv == null ? const SarpanchScreen() : ConversationScreen(conversationId: conv, userId: userId);
    nav.push(MaterialPageRoute<void>(builder: (_) => store == null ? page : ChatScope(store: store, child: page)));
  }

  Widget _banner(_Notice n) {
    final other = _otherId;
    final o = other == null ? null : _people[other];
    final face = other != null ? o?.avatarUrl : _sarpanch?.avatarUrl;
    final letter = other != null ? (o?.name ?? 'M').characters.first : 'स';
    Widget avatar = face != null
        ? ClipOval(child: netImage(face, width: 44, height: 44, fit: BoxFit.cover, cacheWidth: 132))
        : Container(width: 44, height: 44, alignment: Alignment.center, color: P.gold.withValues(alpha: .2), child: Text(letter, style: display(18, weight: FontWeight.w700, color: P.gold)));
    avatar = Container(
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.gold, width: 2)),
      child: ClipOval(child: avatar),
    );
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(colors: [Color(0xFF4A1626), Color(0xFF2C1622), Color(0xFF1C1824)]),
          border: Border.all(color: P.gold.withValues(alpha: .4)),
          boxShadow: const [BoxShadow(color: Color(0xE6000000), blurRadius: 40, offset: Offset(0, 16), spreadRadius: -12)],
        ),
        child: Stack(children: [
          InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: _openNotice,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                avatar,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Text(other != null ? (o?.name ?? 'Panchayat') : 'Sarpanch', style: body(12, weight: FontWeight.w700, color: P.gold)),
                      const SizedBox(width: 4),
                      const OfficialTick(size: 14),
                    ]),
                    if (n.title != null && n.title!.isNotEmpty) Text(n.title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700, color: const Color(0xFFF6EBD9))),
                    if (n.text != null && n.text!.isNotEmpty)
                      Text(n.text!, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(12.5, color: const Color(0xFFF6EBD9).withValues(alpha: .8), height: 1.3)),
                  ]),
                ),
                if (n.imageUrl != null) ...[
                  const SizedBox(width: 10),
                  ClipRRect(borderRadius: BorderRadius.circular(12), child: netImage(n.imageUrl!, width: 56, height: 56, fit: BoxFit.cover, cacheWidth: 168)),
                ],
                const SizedBox(width: 18),
              ]),
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: GestureDetector(
              onTap: () => setState(() => _n = null),
              child: Container(
                width: 24,
                height: 24,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x66000000)),
                child: Icon(LucideIcons.x, size: 14, color: const Color(0xFFF6EBD9).withValues(alpha: .7)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  // ---- Parivar red packet ----

  void _onNotify(dynamic body) {
    final b = obj(body);
    if (b == null || b['type'] != 'PARIVAR_REDPACKET' || !mounted) return;
    setState(() => _packet = (id: '${b['packetId']}', parivarId: '${b['parivarId']}', from: str(b['fromName']) ?? 'Mukhiya', coins: numOf(b['coins'])?.toInt() ?? 0));
    _packetHide?.cancel();
    _packetHide = Timer(const Duration(seconds: 12), () => mounted ? setState(() => _packet = null) : null);
  }

  Future<void> _openPacket() async {
    final pk = _packet;
    _packetHide?.cancel();
    setState(() => _packet = null);
    final ctx = appNavigatorKey.currentContext;
    if (pk == null || ctx == null) return;
    try {
      final p = await parivarProfile(pk.parivarId);
      final c = appNavigatorKey.currentContext;
      if (c != null && c.mounted) unawaited(pushPage(c, ParivarChatScreen(id: pk.parivarId, profile: p)));
    } catch (_) {}
  }

  Widget _packetBanner(({String id, String parivarId, String from, int coins}) pk) => Material(
        color: Colors.transparent,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(colors: [Color(0xFFC1121F), Color(0xFF7A0F1C)]),
            border: Border.all(color: const Color(0xFFFFD36E).withValues(alpha: .6)),
            boxShadow: const [BoxShadow(color: Color(0xE6C1121F), blurRadius: 36, offset: Offset(0, 16), spreadRadius: -12)],
          ),
          child: Row(children: [
            const Text('🧧', style: TextStyle(fontSize: 30)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Parivar me red packet aaya!', style: body(13, weight: FontWeight.w800, color: Colors.white)),
                Text('${pk.from} ne ${inr(pk.coins)} coins bheje. Family chat me jaakar loot lo!',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, color: Colors.white.withValues(alpha: .8))),
              ]),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _openPacket,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A8), Color(0xFFE0A93A)]),
                ),
                child: Text('Chat kholo', style: body(12, weight: FontWeight.w900, color: const Color(0xFF4A2600))),
              ),
            ),
          ]),
        ),
      );

  // ---- Reward won ----

  void _onRewards(dynamic body) {
    final o = obj(body);
    final list = [for (final r in (o?['rewards'] is List ? o!['rewards'] as List : const [])) ?BagReward.read(r)];
    if (list.isEmpty || !mounted) return;
    if (list.any((r) => r.itemType == 'GIFT')) getGiftCatalog().then((_) => mounted ? setState(() {}) : null, onError: (_) {});
    setState(() {
      _won.addAll(list);
      if (_won.length > 10) _won.removeRange(0, _won.length - 10);
    });
  }

  void _closeWon() => setState(() => _won.isEmpty ? null : _won.removeAt(0));

  Widget _wonCard(BagReward r) {
    final gift = r.itemType == 'GIFT' && r.giftId != null ? giftById(r.giftId!) : null;
    final Widget art = gift?.imageUrl != null
        ? netImage(gift!.imageUrl!, width: 96, height: 96, cacheWidth: 288)
        : r.mediaUrl != null && r.mediaFormat != 'MP3'
            ? MediaArt(url: r.mediaUrl, type: r.mediaFormat, size: 144)
            : Icon(LucideIcons.gift, size: 48, color: P.gold);
    final days = r.expiresAt == null ? null : (r.expiresAt!.difference(DateTime.now()).inHours / 24).round().clamp(1, 100000);
    return Material(
      color: Colors.black.withValues(alpha: .6),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: Center(
          child: TweenAnimationBuilder<double>(
            key: ValueKey(r.id),
            tween: Tween(begin: .85, end: 1),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            builder: (_, v, c) => Transform.scale(scale: v, child: c),
            child: Container(
              width: 300,
              margin: const EdgeInsets.symmetric(horizontal: 32),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3B2A63), Color(0xFF1B1530)]),
                border: Border.all(color: const Color(0xFFF6D899).withValues(alpha: .4)),
              ),
              child: Stack(clipBehavior: Clip.none, children: [
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(LucideIcons.sparkles, size: 14, color: Color(0xFFFFD98A)),
                    const SizedBox(width: 6),
                    Text('YOU WON', style: body(12, weight: FontWeight.w700, color: const Color(0xFFFFD98A), letterSpacing: 2)),
                  ]),
                  const SizedBox(height: 12),
                  Container(
                    width: 144,
                    height: 144,
                    alignment: Alignment.center,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(24)),
                    child: art,
                  ),
                  const SizedBox(height: 12),
                  Text('${r.itemName}${r.quantity > 1 ? ' ×${r.quantity}' : ''}', textAlign: TextAlign.center, style: body(17, weight: FontWeight.w800, color: const Color(0xFFF6EBD9))),
                  const SizedBox(height: 2),
                  Text('${rewardTypeText(r.itemType)} · ${days == null ? 'Permanent' : '$days days'}', style: body(12.5, color: const Color(0xFFC9BFE0))),
                  const SizedBox(height: 2),
                  Text('From “${r.ruleName}” for spending coins', textAlign: TextAlign.center, style: body(11.5, color: const Color(0xFFA99FC0))),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () {
                      _closeWon();
                      final ctx = appNavigatorKey.currentContext;
                      if (ctx != null) pushPage(ctx, const BagScreen());
                    },
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFC9954A)]),
                      ),
                      child: Text(
                        r.slot != null ? 'Wear it from your Bag' : r.itemType == 'GIFT' ? 'Send it from your Bag' : 'Open your Bag',
                        style: body(14, weight: FontWeight.w700, color: const Color(0xFF2A1A0C)),
                      ),
                    ),
                  ),
                ]),
                Positioned(
                  right: -8,
                  top: -8,
                  child: GestureDetector(
                    onTap: _closeWon,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1)),
                      child: const Icon(LucideIcons.x, size: 16, color: Color(0xFFF6EBD9)),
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

  @override
  Widget build(BuildContext context) {
    final n = _n;
    final pk = _packet;
    final won = _won.isEmpty ? null : _won.first;
    return Stack(children: [
      widget.child,
      if (won != null) Positioned.fill(child: _wonCard(won)),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            transitionBuilder: (c, a) => SlideTransition(position: Tween(begin: const Offset(0, -1.4), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: c),
            child: n != null
                ? KeyedSubtree(key: ValueKey(n.id), child: _banner(n))
                : pk != null
                    ? KeyedSubtree(key: ValueKey('pk-${pk.id}'), child: _packetBanner(pk))
                    : const SizedBox(key: ValueKey('none'), width: double.infinity),
          ),
        ),
      ),
    ]);
  }
}

