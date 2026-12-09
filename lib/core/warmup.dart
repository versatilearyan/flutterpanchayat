/// Everything the app is likely to show, downloaded ahead and kept on the phone, so screens, rooms and gifts open
/// at once with no loading: your own frame / bubble / entry, room covers and hosts' photos, every gift's picture and
/// every gift animation, every VIP level's and the Shop's frames, bubbles, entries and badges.
///
/// It starts the moment you're signed in and stays out of the way: a few files at a time with a short pause between, never unpacks anything (files go to the phone's storage, not memory), and each file is fetched once
/// (later starts find it already kept and skip it).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/voice_rooms/ui/observer_ban.dart' show isObserver;
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/shared/widgets/net_image.dart';
import 'package:panchayat/shared/widgets/svga_store.dart';

class Warmup {
  Warmup._();

  static bool _started = false;

  /// Starts once, the first time [session] is signed in.
  static void watch(Session session) {
    void check() {
      if (_started || session.status != SessionStatus.signedIn) return;
      _started = true;
      session.removeListener(check);
      unawaited(_run(session));
    }

    session.addListener(check);
    check();
  }

  static Future<void> _picture(String? url) async {
    if (url == null || url.isEmpty) return;
    try {
      await NetImageCache.bytes(url);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }

  static Future<void> _anim(String? url) async {
    if (url == null || url.isEmpty) return;
    try {
      if (VipFx.isSvga(url)) {
        await SvgaStore.instance.prefetch(url);
      } else {
        await NetImageCache.bytes(url);
      }
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 80));
  }

  /// Runs [jobs] three at a time (a phone link carries a few files at once fine; one by one was too slow).
  static Future<void> _pool(List<Future<void> Function()> jobs, [int width = 3]) async {
    var next = 0;
    Future<void> worker() async {
      while (next < jobs.length) {
        final job = jobs[next++];
        await job();
      }
    }

    await Future.wait([for (var i = 0; i < width; i++) worker()]);
  }

  static Future<void> _run(Session session) async {
    if (kIsWeb) return; // the browser keeps its own cache
    // Each part on its own: one that fails doesn't stop the rest
    Future<void> part(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {}
    }

    final me = session.profile;
    unawaited(isObserver(me?.id ?? ''));
    // 1. Your own look: shown in every room you open and on every message you send
    final fx = me?.fx;
    await Future.wait([
      _picture(me?.avatarUrl),
      for (final u in [fx?.frame?.url, fx?.bubble?.url, fx?.entry?.url, fx?.badge?.url]) _anim(u),
    ]);

    final gifts = <Gift>[];
    await Future.wait([
      // 2. Rooms: covers, so Home and Rooms are full at once
      part(() async {
        final rooms = keptPublicRooms().isNotEmpty ? keptPublicRooms() : await getPublicRooms();
        await _pool([for (final r in rooms.take(60)) () => _picture(r.coverImageUrl)]);
      }),
      // 3. Every gift's picture (the gift panel)
      part(() async {
        gifts.addAll(await getGiftCatalog());
        await _pool([for (final g in gifts) () => _picture(g.imageUrl)]);
      }),
      // 4. What people wear: every VIP level's frame, bubble, entry and badge
      part(() async {
        final urls = <String>{};
        for (var lv = 1; lv <= 11; lv++) {
          await part(() async => urls.addAll([for (final c in await getCosmeticsByLevel(lv)) ?c.url]));
        }
        await _pool([for (final u in urls) () => _anim(u)], 2);
      }),
    ]);

    // 5. Gift animations, cheapest first (sent most often)
    final anims = gifts.where((g) => (g.animationUrl ?? '').isNotEmpty).toList()..sort((a, b) => a.price.compareTo(b.price));
    bool video(String u) => RegExp(r'\.(mp4|webm|mov)$', caseSensitive: false).hasMatch(u.split('?').first);
    await _pool([for (final g in anims) if (!video(g.animationUrl!) && VipFx.isSvga(g.animationUrl!)) () => _anim(g.animationUrl)], 4);
    // 6. The Shop's own frames, bubbles and entries
    await part(() async {
      final shop = await getShopProducts();
      await _pool([for (final p in shop) () => _anim(p.animationUrl ?? p.assetUrl)], 3);
    });
    // 7. Video gifts
    await _pool([for (final g in anims) if (video(g.animationUrl!)) () => part(() => NetImageCache.keep(g.animationUrl!))], 1);
  }
}
