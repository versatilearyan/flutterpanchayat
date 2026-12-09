/// Opens an action link from Sarpanch messages, notices and invite links (components/sarpanch/Sarpanch.tsx
/// useOpenAction): a web link opens in the browser; an app path opens that part of the app.
///   /game/<id>, /user/<publicId>, /room/<publicId>, /friends[/requests], /notifications, /wallet, /coins, /bag, /vip,
///   /cp, /shop, /rooms, /discover, /tasks, /moments, /refer, /guard, /welcome-gift, /daily-gift, /daily-login,
///   /sarpanch. The same paths work as panchayat://… links.
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/cp/ui/love_home_screen.dart' show openLoveHome;
import 'package:panchayat/features/discover/data/search_api.dart' show searchRooms, searchUsers;
import 'package:panchayat/features/discover/ui/discover_screen.dart' show discoverPickTab;
import 'package:panchayat/features/discover/ui/sarpanch_screen.dart' show SarpanchScreen;
import 'package:panchayat/features/games/gaddar/gaddar_screen.dart' show GaddarScreen;
import 'package:panchayat/features/games/ui/duo_screen.dart' show DuoStartScreen;
import 'package:panchayat/features/games/ui/games_hub_screen.dart' show openGameSheet;
import 'package:panchayat/features/market/ui/bag_screen.dart' show BagScreen;
import 'package:panchayat/features/market/ui/shop_screen.dart' show ShopScreen;
import 'package:panchayat/features/market/ui/wallet_sheet.dart' show openWallet;
import 'package:panchayat/features/profile/ui/guard_screen.dart' show openGuard;
import 'package:panchayat/features/profile/ui/user_profile_screen.dart' show openUserProfile;
import 'package:panchayat/features/profile/ui/vip_benefits_screen.dart' show VipBenefitsScreen;
import 'package:panchayat/features/rewards/ui/daily_gift.dart' show openDailyGift;
import 'package:panchayat/features/rewards/ui/daily_login.dart' show openDailyLogin, openWelcomeGift;
import 'package:panchayat/features/rewards/ui/refer_screen.dart' show ReferScreen;
import 'package:panchayat/features/shell/ui/shell.dart' show appSetTab;
import 'package:panchayat/features/social/ui/friends_screen.dart' show FriendsScreen;
import 'package:panchayat/features/social/ui/notifications_sheet.dart' show openNotifications;
import 'package:panchayat/features/social/ui/tasks_sheet.dart' show openTasks;
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;
import 'package:panchayat/shared/widgets/kit.dart' show pushPage;

const _gameLinks = {'coop': 'coop', 'duo': 'coop', 'duo-dash': 'coop', 'gaddar': 'gaddar', 'rmcs': 'rmcs', 'ludo': 'ludo', 'jackaroo': 'jackaroo', 'chess': 'chess', 'spy': 'spy', 'hill': 'hill'};

/// Someone's profile from their 7-digit app ID (as written in a notice: /user/1234567).
Future<void> openByPublicId(BuildContext context, String publicId) async {
  try {
    final users = await searchUsers(publicId);
    if (!context.mounted) return;
    final u = users.where((x) => x.publicId == publicId).firstOrNull ?? users.firstOrNull;
    if (u != null) {
      await openUserProfile(context, u.id);
    } else {
      showToast(context, "That ID wasn't found.");
    }
  } catch (_) {
    if (context.mounted) showToast(context, "Couldn't open that profile.");
  }
}

/// A room from the ID people see (searched like the Discover search box).
Future<void> openRoomByCode(BuildContext context, String code) async {
  try {
    final rooms = await searchRooms(code);
    if (!context.mounted) return;
    if (rooms.isNotEmpty) {
      await openRoom(context, rooms.first);
    } else {
      showToast(context, "That room isn't open.");
    }
  } catch (_) {
    if (context.mounted) showToast(context, "Couldn't open that room.");
  }
}

/// Back to the tabs, then the given tab (0 Home, 1 Rooms, 2 Chat, 3 Discover, 4 Profile).
void _goTab(BuildContext context, int tab) {
  Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
  appSetTab?.call(tab);
}

void openAction(BuildContext context, String? url) {
  if (url == null || url.trim().isEmpty) return;
  final raw = url.trim();
  if (RegExp(r'^https?://', caseSensitive: false).hasMatch(raw)) {
    final u = Uri.tryParse(raw);
    if (u != null) launchUrl(u, mode: LaunchMode.externalApplication);
    return;
  }
  final path = raw.split('?').first.toLowerCase().replaceFirst(RegExp(r'^panchayat://'), '/');
  final parts = path.split('/').where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return;
  bool starts(String p) => path.startsWith(p) || path.startsWith(p.substring(1));
  // A game: /game/coop (Duo Dash), /game/gaddar, /game/ludo …
  if (parts[0] == 'game' && parts.length > 1 && _gameLinks.containsKey(parts[1])) {
    final g = _gameLinks[parts[1]]!;
    final nav = Navigator.of(context, rootNavigator: true);
    if (g == 'coop') {
      nav.push(MaterialPageRoute<void>(builder: (_) => const DuoStartScreen()));
    } else if (g == 'gaddar') {
      nav.push(MaterialPageRoute<void>(builder: (_) => const GaddarScreen()));
    } else {
      openGameSheet(context, g);
    }
    return;
  }
  if (parts[0] == 'user' && parts.length > 1) {
    openByPublicId(context, parts[1]);
    return;
  }
  if (parts[0] == 'room' && parts.length > 1) {
    openRoomByCode(context, parts[1]);
    return;
  }
  if (starts('/friends')) {
    pushPage(context, FriendsScreen(initialTab: parts.length > 1 && parts[1] == 'requests' ? 'requests' : 'friends'));
  } else if (starts('/notifications')) {
    openNotifications(context);
  } else if (starts('/wallet') || starts('/coins') || starts('/topup') || starts('/ticket')) {
    // Payments and their tickets stay on the website; the wallet shows the balance (the Play app sells nothing)
    openWallet(context);
  } else if (starts('/bag')) {
    pushPage(context, const BagScreen());
  } else if (starts('/vip')) {
    pushPage(context, VipBenefitsScreen(onGoRooms: () => _goTab(context, 1)));
  } else if (starts('/cp')) {
    openLoveHome(context);
  } else if (starts('/shop')) {
    pushPage(context, const ShopScreen());
  } else if (starts('/rooms')) {
    _goTab(context, 1);
  } else if (starts('/discover')) {
    _goTab(context, 3);
  } else if (starts('/tasks')) {
    openTasks(context);
  } else if (starts('/moments')) {
    _goTab(context, 3);
    discoverPickTab?.call(2);
  } else if (starts('/refer')) {
    pushPage(context, const ReferScreen());
  } else if (starts('/guard')) {
    openGuard(context);
  } else if (starts('/welcome-gift')) {
    openWelcomeGift(context, force: true);
  } else if (starts('/daily-gift')) {
    openDailyGift(context);
  } else if (starts('/daily-login')) {
    openDailyLogin(context);
  } else if (starts('/sarpanch')) {
    pushPage(context, const SarpanchScreen());
  }
}
