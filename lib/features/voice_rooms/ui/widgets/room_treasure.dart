/// "Daily Task" in a voice room (components/rooms/RoomTreasure.tsx): boxes open as you spend time in voice rooms
/// today. Following a room, sending a gift and sending a message each take a few minutes off the wait. VIP-only boxes
/// need VIP. Everything (times, coins, which boxes) comes from the server:
///   GET  /api/v1/room-treasure/me
///   POST /api/v1/room-treasure/claim  { boxId }
/// A floating chest button opens it; a dot shows when a box is ready.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/authentication/state/session.dart' show SessionScope;
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/parivar/ui/parivar_ui.dart' show ChestArt;
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';

class TreasureBox {
  final String id, state; // CLAIMED, CLAIMABLE, COUNTDOWN, PREPARING
  final int minutes, coins, secondsLeft;
  final bool vipOnly, locked;
  const TreasureBox(this.id, this.state, this.minutes, this.coins, this.secondsLeft, this.vipOnly, this.locked);
}

class TreasureTask {
  final String kind, title; // FOLLOW_ROOM, SEND_GIFT, SEND_MESSAGE
  final int minutes;
  final bool done;
  const TreasureTask(this.kind, this.title, this.minutes, this.done);
}

class RoomTreasureData {
  final bool enabled;
  final List<TreasureBox> boxes;
  final List<TreasureTask> tasks;
  final int? got;
  final int at;
  const RoomTreasureData(this.enabled, this.boxes, this.tasks, this.got, this.at);

  static int _n(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  static RoomTreasureData read(dynamic raw) {
    final d = raw is Map ? raw : const {};
    return RoomTreasureData(
      d['enabled'] == true,
      [
        if (d['boxes'] is List)
          for (final b in d['boxes'] as List)
            if (b is Map && '${b['id'] ?? ''}'.isNotEmpty)
              TreasureBox(
                '${b['id']}',
                const {'CLAIMED', 'CLAIMABLE', 'COUNTDOWN'}.contains(b['state']) ? b['state'] as String : 'PREPARING',
                _n(b['minutes']),
                _n(b['coins']),
                _n(b['secondsLeft']),
                b['vipOnly'] == true,
                b['locked'] == true,
              ),
      ],
      [
        if (d['tasks'] is List)
          for (final t in d['tasks'] as List)
            if (t is Map && const {'FOLLOW_ROOM', 'SEND_GIFT', 'SEND_MESSAGE'}.contains(t['kind'])) TreasureTask(t['kind'] as String, '${t['title'] ?? ''}', _n(t['minutes']), t['done'] == true),
      ],
      d['got'] == null ? null : _n(d['got']),
      DateTime.now().millisecondsSinceEpoch,
    );
  }
}

String _clock(double s) {
  final t = s < 0 ? 0 : s.floor();
  final h = t ~/ 3600, m = (t % 3600) ~/ 60, sec = t % 60;
  String two(int v) => '$v'.padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
}

class RoomTreasureController extends ChangeNotifier {
  final RoomSession session;
  RoomTreasureController(this.session);

  RoomTreasureData? data;
  int now = DateTime.now().millisecondsSinceEpoch;
  String? busy;
  bool _loading = false, _disposed = false;
  Timer? _tick, _minute, _again;

  void start() {
    load();
    // Staying in a room also moves the server's minute counter: look again once a minute
    _minute = Timer.periodic(const Duration(seconds: 60), (_) {
      if (data?.enabled == true) load();
    });
  }

  Future<void> load() async {
    if (_loading || _disposed) return;
    _loading = true;
    try {
      _set(RoomTreasureData.read(await Api.instance.call('/api/v1/room-treasure/me', auth: true, forbiddenIsAccess: true)));
    } catch (_) {
      // the button just stays as it was
    } finally {
      _loading = false;
    }
  }

  void _set(RoomTreasureData d) {
    if (_disposed) return;
    data = d;
    now = DateTime.now().millisecondsSinceEpoch;
    final counting = d.enabled && d.boxes.any((b) => b.state == 'COUNTDOWN');
    if (counting) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        now = DateTime.now().millisecondsSinceEpoch;
        // A countdown reached zero: ask the server (it decides when a box is ready)
        if (data!.boxes.any((b) => b.state == 'COUNTDOWN' && left(b) <= 0) && _again == null) {
          _again = Timer(const Duration(milliseconds: 1500), () {
            _again = null;
            load();
          });
        }
        _notify();
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
    _notify();
  }

  double left(TreasureBox b) => b.state == 'COUNTDOWN' && data != null ? b.secondsLeft - (now - data!.at) / 1000 : 0;
  bool get ready => data?.boxes.any((b) => b.state == 'CLAIMABLE' && !b.locked) ?? false;

  /// Opens a box. Returns the toast text, and whether it went well.
  Future<(String, bool)> claim(TreasureBox b) async {
    if (busy != null) return ('', false);
    busy = b.id;
    _notify();
    try {
      final r = RoomTreasureData.read(await Api.instance.call('/api/v1/room-treasure/claim', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'boxId': b.id}));
      _set(r);
      return (r.got != null && r.got! > 0 ? '+${fmtIn(r.got!)} coins' : 'Box opened', r.got != null && r.got! > 0);
    } catch (e) {
      load();
      return (e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't open the box. Try again.", false);
    } finally {
      busy = null;
      _notify();
    }
  }

  /// The Follow task: follow this room on the server (same call as the room's Follow button on the website).
  Future<String?> followRoom() async {
    try {
      await Api.instance.call('/api/v1/voice-rooms/${Uri.encodeComponent(session.room.id)}/follow', method: 'PUT', auth: true, forbiddenIsAccess: true);
      Timer(const Duration(milliseconds: 1200), load);
      return null;
    } catch (e) {
      return e is ApiError && e.message.isNotEmpty ? e.message : "That didn't work. Try again.";
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    _minute?.cancel();
    _again?.cancel();
    super.dispose();
  }
}

/// The floating chest button (shown only when the server has the Daily Task on).
class RoomTreasureButton extends StatelessWidget {
  final RoomTreasureController c;
  const RoomTreasureButton({super.key, required this.c});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          if (c.data?.enabled != true) return const SizedBox.shrink();
          return GestureDetector(
            onTap: () {
              c.load();
              openSheet<void>(context, title: 'Daily Task', tall: true, builder: (_) => _TreasureSheet(c: c));
            },
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), shape: BoxShape.circle, border: Border.all(color: P.gold.withValues(alpha: .4))),
                child: const ChestArt(tier: 'NORMAL', size: 34),
              ),
              if (c.ready)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(width: 12, height: 12, decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle, border: Border.all(color: P.ink, width: 2))),
                ),
            ]),
          );
        },
      );
}

class _TreasureSheet extends StatelessWidget {
  final RoomTreasureController c;
  const _TreasureSheet({required this.c});

  Widget _cell(BuildContext context, TreasureBox b) {
    final t = c.left(b);
    final Widget status;
    if (b.state == 'CLAIMABLE' && !b.locked) {
      status = GestureDetector(
        onTap: c.busy != null
            ? null
            : () async {
                final (msg, gold) = await c.claim(b);
                if (msg.isEmpty || !context.mounted) return;
                showToast(context, msg);
                if (gold) SessionScope.read(context).refreshCoins();
              },
        child: Container(
          height: 28,
          constraints: const BoxConstraints(minWidth: 64),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFFFF8A1F).withValues(alpha: c.busy != null ? .6 : 1), borderRadius: BorderRadius.circular(99)),
          child: Text(c.busy == b.id ? '…' : 'Claim', style: body(12.5, weight: FontWeight.w700, color: Colors.white)),
        ),
      );
    } else if (b.state == 'CLAIMABLE') {
      status = Text('VIP Only', style: body(12, weight: FontWeight.w600, color: P.gold.withValues(alpha: .9)));
    } else if (b.state == 'CLAIMED') {
      status = Text('Opened', style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .45)));
    } else if (b.state == 'COUNTDOWN') {
      status = Text(_clock(t), style: body(13, weight: FontWeight.w600).copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
    } else {
      status = Text('Preparing', style: body(12, color: P.cream.withValues(alpha: .45)));
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ChestArt(tier: b.vipOnly ? 'SUPER' : 'NORMAL', size: 64, open: b.state == 'CLAIMED'),
      const SizedBox(height: 6),
      Row(mainAxisSize: MainAxisSize.min, children: [const CoinIcon(size: 12), const SizedBox(width: 4), Text(fmtIn(b.coins), style: body(11, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8)))]),
      const SizedBox(height: 6),
      status,
      if (b.vipOnly && b.locked && b.state != 'CLAIMABLE') Text('VIP Only', style: body(11, weight: FontWeight.w600, color: P.gold.withValues(alpha: .9))),
    ]);
  }

  Widget _grid(BuildContext context, List<TreasureBox> list, int cols) => Column(children: [
        for (var i = 0; i < list.length; i += cols)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 16),
            child: Row(children: [
              for (var j = i; j < i + cols; j++) Expanded(child: j < list.length ? _cell(context, list[j]) : const SizedBox.shrink()),
            ]),
          ),
      ]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final d = c.data;
          if (d == null) return const SizedBox(height: 200);
          final normal = d.boxes.where((b) => !b.vipOnly).toList();
          final vip = d.boxes.where((b) => b.vipOnly).toList();
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Stay in a voice room for some time to open the treasure boxes. Open each box once a day.', style: body(12.5, color: P.cream.withValues(alpha: .7), height: 1.35)),
              const SizedBox(height: 16),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 3, child: Padding(padding: const EdgeInsets.all(4), child: _grid(context, normal, 2))),
                if (vip.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.fg(.1))),
                      child: _grid(context, vip, 1),
                    ),
                  ),
                ],
              ]),
              if (d.tasks.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('Every task you complete takes minutes off the wait for the boxes.', style: body(12.5, color: P.cream.withValues(alpha: .7), height: 1.35)),
                const SizedBox(height: 8),
                for (final (i, t) in d.tasks.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: P.fg(.05)))),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t.title, style: body(14.5, weight: FontWeight.w600)),
                          Text('-${t.minutes} min on the wait', style: body(11.5, color: P.cream.withValues(alpha: .55))),
                        ]),
                      ),
                      if (t.done)
                        Container(
                          height: 36,
                          constraints: const BoxConstraints(minWidth: 72),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: P.fg(.15))),
                          child: Text('Done', style: body(13, weight: FontWeight.w600, color: P.cream.withValues(alpha: .45))),
                        )
                      else
                        GestureDetector(
                          onTap: () async {
                            if (t.kind == 'FOLLOW_ROOM') {
                              final err = await c.followRoom();
                              if (context.mounted) showToast(context, err ?? 'Following ${c.session.room.name}');
                              return;
                            }
                            Navigator.of(context).pop();
                            showToast(context, t.kind == 'SEND_GIFT' ? 'Tap the gift button to send a gift 🎁' : 'Type a message in the room chat');
                          },
                          child: Container(
                            height: 36,
                            constraints: const BoxConstraints(minWidth: 72),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: .7))),
                            child: Text('Go', style: body(13, weight: FontWeight.w600, color: const Color(0xFF7DD3FC))),
                          ),
                        ),
                    ]),
                  ),
              ],
            ]),
          );
        },
      );
}
