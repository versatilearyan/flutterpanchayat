/// The signed-in app: the website's background per tab, five tabs, and the floating maroon-and-gold bottom nav
/// (a copy of components/navigation/BottomNav.tsx: 66px bar, 48×36 gold pill, 22px Lucide icons).
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_weights.dart';

import 'package:panchayat/core/native/voice_service.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/state/chat_store.dart';
import 'package:panchayat/features/voice_rooms/state/rooms_store.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';
import 'package:panchayat/features/discover/ui/discover_screen.dart';
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/backdrop.dart';
import 'package:panchayat/features/red_packet/ui/red_packet_banner.dart';
import 'package:panchayat/features/home/ui/home_screen.dart';
import 'package:panchayat/features/rewards/ui/daily_gift.dart';
import 'package:panchayat/features/rewards/ui/daily_login.dart' show RewardsHost;
import 'package:panchayat/core/native/deep_links.dart' show DeepLinkHost;
import 'package:panchayat/features/festival/festival.dart' show FestivalHost;
import 'package:panchayat/features/profile/ui/vip_prompts.dart' show VipPromptsHost;
import 'package:panchayat/features/gifts/ui/gift_news.dart' show GiftNewsHost;
import 'package:panchayat/features/profile/ui/profile_screen.dart';
import 'package:panchayat/features/voice_rooms/ui/rooms_screen.dart';

/// Shares the room list, counts and status between Home and Rooms.
class RoomsScope extends InheritedNotifier<RoomsStore> {
  const RoomsScope({super.key, required RoomsStore store, required super.child}) : super(notifier: store);
  static RoomsStore of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<RoomsScope>()!.notifier!;
}

/// Lets any screen switch tabs (e.g. Home's "Rooms me jao").
class TabScope extends InheritedWidget {
  final void Function(int) setTab;
  const TabScope({super.key, required this.setTab, required super.child});
  static TabScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<TabScope>()!;
  @override
  bool updateShouldNotify(TabScope old) => false;
}

/// Switches the shell's tab from anywhere (link routes, banners). Null while signed out.
void Function(int tab)? appSetTab;

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final _seen = <int>{0};
  static const _screens = <Widget>[HomeScreen(), RoomsScreen(), ChatScreen(), DiscoverScreen(), ProfileScreen()];
  final _rooms = RoomsStore()..start();
  ChatStore? _chat;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final me = SessionScope.of(context).profile?.id;
    RedPacketBanners.instance.start(me);
    if (_chat == null) {
      _chat = ChatStore(me)..start();
    } else {
      _chat!.myId = me;
    }
  }

  static const _tabs = [
    (icon: LucideIcons.house, active: LucideIcons600.house, label: 'Home', look: BackdropVariant.home),
    (icon: LucideIcons.radio, active: LucideIcons600.radio, label: 'Rooms', look: BackdropVariant.rooms),
    (icon: LucideIcons.messageCircle, active: LucideIcons600.messageCircle, label: 'Chat', look: BackdropVariant.chat),
    (icon: LucideIcons.compass, active: LucideIcons600.compass, label: 'Discover', look: BackdropVariant.discover),
    (icon: LucideIcons.user, active: LucideIcons600.user, label: 'Profile', look: BackdropVariant.profile),
  ];

  @override
  void initState() {
    super.initState();
    appSetTab = (i) {
      if (mounted) setState(() => _tab = i);
    };
  }

  @override
  void dispose() {
    appSetTab = null;
    _rooms.dispose();
    _chat?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChatScope(
    store: _chat!,
    child: RoomsScope(
      store: _rooms,
      child: TabScope(
        setTab: (i) => setState(() => _tab = i),
        // Android back: other tab → Home; on Home → minimise (never close, so a voice room keeps running)
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_tab != 0) {
              setState(() => _tab = 0);
            } else {
              VoiceServiceBridge.instance.minimize();
            }
          },
          child: DailyGiftPinger(child: GiftNewsHost(child: VipPromptsHost(child: RewardsHost(child: DeepLinkHost(child: FestivalHost(onCta: () => setState(() => _tab = 1), child: Scaffold(
          backgroundColor: P.ink,
          body: Stack(
            children: [
              Positioned.fill(
                child: Backdrop(key: ValueKey(_tab), variant: _tabs[_tab].look),
              ),
              Positioned.fill(
                child: IndexedStack(
                  index: _tab,
                  children: [
                    // A tab is built the first time it's opened (the app starts with Home only, not all five
                    // screens loading at once), then kept; hidden tabs stop their animations (no battery spent)
                    for (var i = 0; i < _screens.length; i++)
                      if ((_seen..add(_tab)).contains(i)) TickerMode(enabled: i == _tab, child: _screens[i]) else const SizedBox.shrink(),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(mainAxisSize: MainAxisSize.min, children: [const LiveRoomBar(), _BottomNav(tab: _tab, onTab: (i) => setState(() => _tab = i))]),
              ),
              // Someone dropped a red packet somewhere in Panchayat
              const Positioned(left: 0, right: 0, top: 0, child: RedPacketBanner()),
            ],
          ),
        )))))))),
      ),
    ),
  );
}

class _BottomNav extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onTab;
  const _BottomNav({required this.tab, required this.onTab});

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.only(bottom: 8),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(
        height: 66,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: P.ink.withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: P.line),
          boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 24, offset: Offset(0, 8), spreadRadius: -8)],
        ),
        child: Row(
          children: [
            for (var i = 0; i < _ShellState._tabs.length; i++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTab(i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut, // no overshoot: an overshooting curve gives the shadow a negative blur
                        width: 48,
                        height: 36,
                        decoration: i == tab
                            ? BoxDecoration(
                                color: P.gold,
                                borderRadius: BorderRadius.circular(16),
                              )
                            : const BoxDecoration(),
                        child: AnimatedScale(
                          scale: i == tab ? 1.08 : 1,
                          duration: const Duration(milliseconds: 200),
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              Icon(
                                i == tab ? _ShellState._tabs[i].active : _ShellState._tabs[i].icon,
                                size: 22,
                                color: i == tab ? P.onGold : P.cream.withValues(alpha: .55),
                              ),
                              if (i == 2 && ChatScope.of(context).unread > 0)
                                Positioned(
                                  right: 2,
                                  top: 0,
                                  child: Container(
                                    constraints: const BoxConstraints(minWidth: 16),
                                    height: 16,
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: P.coral,
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(color: P.ink2, width: 1.5),
                                    ),
                                    child: Text(
                                      ChatScope.of(context).unread > 99 ? '99+' : '${ChatScope.of(context).unread}',
                                      style: body(9, weight: FontWeight.w900, color: Colors.white),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _ShellState._tabs[i].label,
                        style: body(10.5, weight: FontWeight.w800, color: i == tab ? P.gold : P.cream.withValues(alpha: .55)),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
