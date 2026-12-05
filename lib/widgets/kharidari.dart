/// Kharidari (auction) mode: components/rooms/KharidariRoom.tsx, useAuction.ts and the auction part of
/// lib/api/room-games.ts. Someone sits on the auction seat in the middle of the stage and declares the tag they want;
/// the owner or an admin picks Ordinary bidding or BFF and a starting price gift, and the room bids with gifts. In BFF
/// the winner gets a tag. The server runs it (seat, timer, gifts as bids, winner, tags): GET /auction, live on
/// /topic/voice-rooms/{id}/auction.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/client.dart';
import '../api/room_api.dart';
import '../format.dart';
import '../realtime/stomp.dart';
import '../state/room_session.dart';
import '../theme.dart';
import 'common.dart';
import 'kit.dart';

/* ---------------- tags (lib/app/tags.ts) ---------------- */

class Relationship {
  final String id, label, one, emoji;
  final Color tint, deep;
  const Relationship(this.id, this.label, this.one, this.emoji, this.tint, this.deep);
}

const relationships = [
  Relationship('brosis', 'Bro and sis', 'Bro/Sis', '🍀', Color(0xFF5FE0C6), Color(0xFF127A6B)),
  Relationship('besties', 'Besties', 'Bestie', '🎀', Color(0xFFFF7FA8), Color(0xFFB0245A)),
  Relationship('bro', 'Brothers', 'Bro', '✊🏻', Color(0xFF7FB6FF), Color(0xFF2251B5)),
  Relationship('confidant', 'Confidant', 'Confidant', '🧩', Color(0xFFB48BFF), Color(0xFF5B2BB5)),
  Relationship('apprentice', 'Apprentice', 'Apprentice', '🛡️', Color(0xFFF2C063), Color(0xFFA3651A)),
  Relationship('sibling', 'Sibling', 'Sibling', '☘️', Color(0xFF6FE3A2), Color(0xFF1D8A52)),
];
Relationship relationshipById(String id) => relationships.where((r) => r.id == id).firstOrNull ?? relationships[1];

const declarations = [
  'Looking for someone who stays up for late-night chai talks ☕',
  "Carry me in Ludo and I'm yours forever 🎲",
  "I'll sing for you every night in this room 🎶",
  'Loyal, funny, a little dramatic. Bid wisely 😌',
  'Need a partner for every Kharidari from now on 💫',
];
const declarationMax = 80;
const ordinaryOffers = ['Sing a song', '1 hour of chat', 'Play Ludo together', 'A shayari for you', 'Follow back'];
const tokens = [('bicycle', 'Bicycle', '🚲', 0), ('scooter', 'Scooter', '🛵', 1000), ('cottage', 'Cottage', '🏡', 5000)];

const _roundMs = 45000;
const _violet = Color(0xFF7B5CFF);
const _lilac = Color(0xFFA98BFF);

/// The relationship's badge: its emoji on a tinted disc (RelationIcon).
class RelationIcon extends StatelessWidget {
  final String id;
  final double size;
  const RelationIcon({super.key, required this.id, this.size = 20});
  @override
  Widget build(BuildContext context) {
    final r = relationshipById(id);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [r.tint, r.deep]),
        border: Border.all(color: Colors.white.withValues(alpha: .35), width: max(1, size / 24)),
      ),
      child: Text(r.emoji, style: TextStyle(fontSize: size * .52, height: 1)),
    );
  }
}

/* ---------------- state ---------------- */

class Bid {
  final String id;
  final int total;
  const Bid(this.id, this.total);
}

class AuctionController extends ChangeNotifier {
  final RoomSession session;
  AuctionController(this.session);

  /// idle, bidding or sold.
  String phase = 'idle';
  String? itemId;
  String mode = 'bff';
  String relation = 'besties';
  String declaration = '';
  String offer = '';
  String? startGiftId;
  int startPrice = 0;
  int endsAt = 0;
  List<Bid> bids = const [];
  Bid? winner;

  /// new, existing, full or taken (BFF only).
  String? tagKind;
  ({String id, String? byId})? invite;

  int version = -1, _reported = -1, _offset = 0;
  bool _disposed = false, _active = false;
  VoidCallback? _unsub;
  Timer? _tick;

  void Function(String)? onToast;

  String get _id => session.room.id;
  String get _base => '/api/v1/voice-rooms/${Uri.encodeComponent(_id)}';

  bool get bidding => phase == 'bidding';
  bool get iAmItem => itemId != null && itemId == session.myId;
  Bid? get top => bids.firstOrNull;
  int get myTotal => bids.where((b) => b.id == session.myId).firstOrNull?.total ?? 0;
  int get secondsLeft => bidding ? max(0, ((endsAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil()) : 0;
  double get timeShare => bidding ? min(1, max(0, (endsAt - DateTime.now().millisecondsSinceEpoch) / _roundMs)) : 0;
  String get prize => mode == 'bff' ? relationshipById(relation).label : offer;


  void start() {
    Api.instance.call('$_base/auction', auth: true, forbiddenIsAccess: true).then((d) => _apply(d, false)).catchError((_) {});
    _unsub = Realtime.instance.subscribe('/topic/voice-rooms/$_id/auction', (body) {
      if (body is Map && '${body['roomId']}' == _id) _apply(body, true);
    });
  }

  /// Only the Kharidari screen ticks the clock.
  set active(bool v) {
    if (_active == v) return;
    _active = v;
    _syncTick();
  }

  void _syncTick() {
    if (_active && bidding) {
      _tick ??= Timer.periodic(const Duration(milliseconds: 500), (_) => notifyListeners());
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    _unsub?.call();
    super.dispose();
  }

  static num _num(dynamic v, num or) => v is num ? v : (num.tryParse('$v') ?? or);
  static String? _str(dynamic v) => v == null || '$v'.isEmpty ? null : '$v';

  String _name(String id) => id == session.myId ? 'You' : session.nameOf(id);

  void _apply(dynamic m, bool broadcast) {
    if (_disposed || m is! Map || _str(m['roomId']) == null) return;
    _offset = _num(m['serverTime'], DateTime.now().millisecondsSinceEpoch).toInt() - DateTime.now().millisecondsSinceEpoch;
    final v = _num(m['version'], 0).toInt();
    final ev = m['event'] is Map ? m['event'] as Map : null;
    final report = broadcast && ev != null && v > _reported;
    if (report) _reported = v;
    if (v >= version) {
      version = v;
      phase = m['phase'] == 'bidding' || m['phase'] == 'sold' ? m['phase'] as String : 'idle';
      itemId = _str(m['itemId']);
      mode = m['mode'] == 'ordinary' ? 'ordinary' : 'bff';
      final rel = _str(m['relation']) ?? 'besties';
      relation = relationships.any((r) => r.id == rel) ? rel : 'besties';
      declaration = _str(m['declaration']) ?? '';
      offer = _str(m['offer']) ?? '';
      startGiftId = _str(m['startGiftId']);
      startPrice = _num(m['startPrice'], 0).toInt();
      final e = _num(m['endsAt'], 0).toInt();
      endsAt = e == 0 ? 0 : e - _offset;
      bids = [
        for (final b in (m['bids'] is List ? m['bids'] as List : const []))
          if (b is Map && _str(b['userId']) != null && b['total'] != null) Bid('${b['userId']}', _num(b['total'], 0).toInt()),
      ];
      final w = m['winner'];
      winner = w is Map && _str(w['userId']) != null ? Bid('${w['userId']}', _num(w['total'], 0).toInt()) : null;
      final t = m['tagResult'];
      tagKind = t is Map && const ['new', 'existing', 'full', 'taken'].contains(t['kind']) ? t['kind'] as String : null;
      final i = m['invite'];
      invite = i is Map && _str(i['userId']) != null ? (id: '${i['userId']}', byId: _str(i['byUserId'])) : null;
      _syncTick();
    }
    if (report) _report(ev, v);
    if (!_disposed) notifyListeners();
  }

  void _report(Map ev, int v) {
    final s = session;
    final key = 'auction:$v';
    final item = itemId;
    final actor = _str(ev['actorId']);
    final rel = relationshipById(relation);
    switch (ev['type']) {
      case 'SAT':
        if (item != null) s.addSystem(key, '${_name(item)} sat on the auction seat');
      case 'DECLARED':
        if (item != null) s.addSystem(key, '${_name(item)} declared: ${rel.label}${declaration.isNotEmpty ? '. “$declaration”' : ''}');
      case 'STARTED':
        if (item != null && startGiftId != null) {
          final g = giftById(startGiftId!);
          s.addSystem(key, '🔨 Kharidari started (${mode == 'bff' ? 'BFF' : 'Ordinary bidding'}): ${item == s.myId ? 'you' : _name(item)} for $prize. Starting price: ${g?.name ?? 'Gift'} ($startPrice)');
        }
      case 'INVITED':
        if (actor != null) s.addSystem(key, '${_name(actor)} was invited to the auction seat');
      case 'INVITE_DECLINED':
        if (actor != null) s.addSystem(key, '${_name(actor)} refused the auction seat invite');
      case 'REMOVED':
        if (actor != null) {
          s.addSystem(key, '${_name(actor)} was removed from the auction seat');
          if (actor == s.myId) onToast?.call('The owner or an admin took you off the auction seat');
        }
      case 'NO_SALE':
        if (actor != null) s.addSystem(key, 'No bids reached the starting price for ${_name(actor)}. Kharidari closed.');
      case 'SOLD':
        final w = winner;
        if (w == null || item == null) break;
        final volume = fmtIn(w.total);
        final itemName = item == s.myId ? 'you' : _name(item);
        if (mode == 'bff' && tagKind != null) {
          final kind = tagKind;
          if (kind == 'new') {
            s.addSystem(key, '🎉 ${_name(w.id)} won $itemName with $volume of gifts. New tag: ${rel.label}!');
          } else if (kind == 'existing') {
            s.addSystem(key, "🎉 ${_name(w.id)} won $itemName again. Their $volume of gifts went into their tag's intimacy.");
          } else {
            s.addSystem(key, '🎉 ${_name(w.id)} won $itemName with $volume of gifts, but an intimate space is full, so no new tag.');
          }
          if (w.id == s.myId || item == s.myId) {
            final other = s.nameOf(w.id == s.myId ? item : w.id);
            onToast?.call(kind == 'new'
                ? 'You and $other are now ${rel.label}'
                : kind == 'existing'
                ? '+$volume intimacy with $other'
                : kind == 'taken'
                ? 'One of you already has a ${rel.label} tag. Each person can have one of each type.'
                : 'Your intimate space is full. Remove a tag to make room.');
          }
        } else {
          s.addSystem(key, '🎉 ${_name(w.id)} won “$offer” from $itemName with $volume of gifts');
          if (w.id == s.myId) onToast?.call('You won “$offer” from ${s.nameOf(item)}');
          if (item == s.myId) onToast?.call('${s.nameOf(w.id)} won “$offer” from you!');
        }
    }
  }

  Future<String?> _call(String path, String method, [Map<String, dynamic>? body]) async {
    try {
      _apply(await Api.instance.call('$_base$path', method: method, auth: true, forbiddenIsAccess: true, body: body), false);
      return null;
    } on ApiError catch (e) {
      return e.message.isNotEmpty ? e.message : "That didn't work. Try again.";
    } catch (_) {
      return "That didn't work. Try again.";
    }
  }

  static Object _uid(String id) => int.tryParse(id) ?? id;

  Future<String?> sit(String id) async {
    if (phase != 'idle' || itemId != null) return null;
    if (id == session.state?.ownerId) return id == session.myId ? 'Your owner seat is fixed. Seat someone else on the auction seat.' : null;
    return _call('/auction/seat', 'POST', id == session.myId ? {} : {'userId': _uid(id)});
  }

  Future<String?> leave() async => bidding ? "You can't leave the auction seat while bidding is open" : _call('/auction/leave', 'POST');
  Future<String?> remove() async => bidding ? 'Bidding is open. End it first, then remove them.' : _call('/auction/remove', 'POST');
  Future<String?> inviteTo(String id) async {
    if (phase != 'idle' || itemId != null) return null;
    if (id == session.state?.ownerId) return "The owner's seat is fixed. Invite someone else.";
    return _call('/auction/invite', 'POST', {'userId': _uid(id)});
  }

  Future<String?> cancelInvite() => _call('/auction/invite/cancel', 'POST');
  Future<String?> acceptInvite() => _call('/auction/invite/accept', 'POST');
  Future<String?> declineInvite() => _call('/auction/invite/decline', 'POST');
  Future<String?> declare(String rel, String text) async {
    if (!iAmItem) return null;
    if (bidding) return "You can't change your declaration while bidding is open";
    final t = text.trim();
    return _call('/auction/declaration', 'PUT', {'relation': rel, 'declaration': t.length > declarationMax ? t.substring(0, declarationMax) : t});
  }

  Future<String?> configure(String m, String o, String? gift) => _call('/auction/config', 'PUT', {'mode': m, 'offer': o, 'startGiftId': ?gift});
  Future<String?> begin() async {
    if (bidding) return null;
    if (itemId == null) return 'Seat someone on the auction seat first';
    if (!session.isStaff) return 'Only the owner or an admin can start Kharidari';
    if (startGiftId == null) return 'Pick a starting price gift in Settings first';
    return _call('/auction/start', 'POST');
  }

  Future<String?> endNow() async => session.isStaff ? _call('/auction/end', 'POST') : null;

  /// Bids are gifts sent to the person on the auction seat.
  Future<String?> bid(Gift g) async {
    final item = itemId;
    if (!bidding || item == null) return null;
    if (item == session.myId) return "You can't bid on yourself";
    if (session.balance != null && session.balance! < g.price) return 'Not enough coins. You need ${formatCoins(g.price)}.';
    return session.sendGift(g, item, 1);
  }
}

/* ---------------- the stage ---------------- */

/// The Kharidari room's purple stage lights, behind everything.
class KharidariBackdrop extends StatelessWidget {
  const KharidariBackdrop({super.key});
  @override
  Widget build(BuildContext context) => Stack(children: [
    const Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(center: Alignment.topCenter, radius: 1.3, colors: [Color(0xFF4B2A8F), Color(0xFF2A1752), Color(0xFF160D2C)], stops: [0, .45, 1]),
        ),
      ),
    ),
    Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: 224,
      child: Opacity(
        opacity: .6,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: SweepGradient(
              center: const Alignment(0, -1.2),
              startAngle: 0,
              endAngle: 2 * pi,
              transform: const GradientRotation(200 * pi / 180 - pi / 2),
              colors: [Colors.transparent, const Color(0x33A98BFF), Colors.transparent, const Color(0x22A98BFF), Colors.transparent, Colors.transparent],
              stops: const [0, 20 / 360, 40 / 360, 60 / 360, 80 / 360, 1],
            ),
          ),
        ),
      ),
    ),
  ]);
}

/// Owner + mode + timer, the auction stage, and the numbered seats in pairs.
class KharidariStage extends StatelessWidget {
  final AuctionController a;
  final Widget Function(int index, double size) seat;
  final void Function(String) onCard;
  final void Function(String?) toast;
  const KharidariStage({super.key, required this.a, required this.seat, required this.onCard, required this.toast});

  RoomSession get s => a.session;

  void _onAuctionSeat(BuildContext context) {
    if (a.iAmItem) {
      if (a.bidding) {
        onCard(s.myId);
      } else {
        openDeclaration(context, a, toast);
      }
      return;
    }
    if (a.itemId != null) {
      if (s.isStaff && a.phase == 'idle') {
        _seatRemoveSheet(context);
      } else {
        onCard(a.itemId!);
      }
      return;
    }
    if (a.phase != 'idle') return;
    if (s.isStaff) {
      _seatItemSheet(context);
    } else {
      a.sit(s.myId).then(toast);
    }
  }

  void _seatItemSheet(BuildContext context) {
    final st = s.state;
    final owner = st?.ownerId ?? '';
    final ids = <String>{
      if (!s.isOwner) s.myId,
      for (final u in st?.seats ?? const <String?>[]) if (u != null && u != s.myId && u != owner) u,
      for (final u in s.online) if (u != s.myId && u != owner) u,
    }.toList();
    openSheet<void>(
      context,
      title: 'Auction seat',
      tall: true,
      builder: (sheet) => ListenableBuilder(
        listenable: a,
        builder: (_, _) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            if (a.invite case final inv?)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                child: Row(children: [
                  Avatar(url: s.person(inv.id)?.avatarUrl, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        const TextSpan(text: 'Invited '),
                        TextSpan(text: inv.id == s.myId ? 'you' : s.nameOf(inv.id), style: body(13, weight: FontWeight.w700)),
                        const TextSpan(text: '. Waiting for the answer…'),
                      ]),
                      style: body(13, color: P.cream.withValues(alpha: .85)),
                    ),
                  ),
                  _Chip(label: 'Cancel', onTap: () async => toast(await a.cancelInvite())),
                ]),
              ),
            for (final id in ids)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Avatar(url: s.person(id)?.avatarUrl, size: 40),
                  const SizedBox(width: 8),
                  Expanded(child: Text(id == s.myId ? 'Me' : s.nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600))),
                  if (id != s.myId) ...[
                    _Chip(
                      label: 'Invite',
                      gold: true,
                      onTap: () async {
                        Navigator.pop(sheet);
                        toast(await a.inviteTo(id));
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                  _Chip(
                    label: 'Seat',
                    violet: true,
                    onTap: () async {
                      Navigator.pop(sheet);
                      toast(await a.sit(id));
                    },
                  ),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  void _seatRemoveSheet(BuildContext context) {
    final id = a.itemId;
    if (id == null) return;
    openSheet<void>(
      context,
      title: 'Auction seat',
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Avatar(url: s.person(id)?.avatarUrl, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w700)),
                Text('is on the auction seat', style: body(12, color: P.cream.withValues(alpha: .6))),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          _WideButton(
            label: 'Remove from the auction seat',
            color: const Color(0xFFE2242F),
            onTap: () async {
              Navigator.pop(sheet);
              toast(await a.remove());
            },
          ),
          const SizedBox(height: 8),
          _WideButton(
            label: 'View profile',
            height: 40,
            onTap: () {
              Navigator.pop(sheet);
              onCard(id);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = s.state;
    final item = a.itemId;
    final bidding = a.bidding;
    final gift = a.startGiftId == null ? null : giftById(a.startGiftId!);
    // Eight numbered seats in pairs (a ninth only shows if someone is sitting on it)
    final seats = st?.seats ?? const <String?>[];
    final idx = [for (var i = 1; i < seats.length; i++) if (i <= 8 || seats[i] != null) i];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      // Owner + mode + timer
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // The owner's seat, small: just their picture
          if ((st?.ownerId ?? '').isNotEmpty)
            GestureDetector(
              onTap: () => onCard(st.ownerId),
              child: Container(
                decoration: s.speaking.contains(st!.ownerId) ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.speak, width: 2)) : null,
                child: Avatar(url: s.person(st.ownerId)?.avatarUrl, size: 38),
              ),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(LucideIcons.gavel, size: 16, color: P.gold),
                  const SizedBox(width: 6),
                  Text('Kharidari', style: display(15)),
                ]),
                const SizedBox(height: 2),
                Row(children: [
                  _Pill(label: bidding ? 'Bidding' : (a.phase == 'sold' ? 'Sold' : 'Waiting'), on: bidding),
                  const SizedBox(width: 6),
                  _Pill(label: a.mode == 'bff' ? 'BFF' : 'Ordinary bidding'),
                ]),
              ]),
            ),
          ),
          if (bidding)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(LucideIcons.timer, size: 14, color: P.gold),
                const SizedBox(width: 4),
                Text('${a.secondsLeft}s', style: body(12, weight: FontWeight.w800)),
              ]),
            ),
        ]),
      ),
      // Stage
      Container(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(24), border: Border.all(color: _lilac.withValues(alpha: .25))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            // Tag declaration, set by the person on the auction seat
            Expanded(
              child: GestureDetector(
                onTap: a.iAmItem && !bidding ? () => openDeclaration(context, a, toast) : null,
                child: _StageBox(
                  ring: a.iAmItem && !bidding ? P.gold.withValues(alpha: .6) : null,
                  children: a.mode == 'bff'
                      ? [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            RelationIcon(id: a.relation, size: 20),
                            const SizedBox(width: 4),
                            Flexible(child: Text(relationshipById(a.relation).label, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(13))),
                          ]),
                          const SizedBox(height: 2),
                          Text(
                            a.declaration.isNotEmpty ? '“${a.declaration}”' : (a.iAmItem ? 'Tap to write your declaration' : 'No declaration yet'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: body(10, color: P.cream.withValues(alpha: .65), height: 1.2),
                          ),
                        ]
                      : [
                          Text('On offer', style: body(10, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
                          Text(a.offer, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: display(13, height: 1.15)),
                        ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Column(mainAxisSize: MainAxisSize.min, children: [
              _Press(
                onTap: () => _onAuctionSeat(context),
                child: Container(
                  width: 68,
                  height: 68,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: .3),
                    border: Border.all(color: P.gold.withValues(alpha: .6), width: 2),
                    boxShadow: [BoxShadow(color: _lilac.withValues(alpha: .7), blurRadius: 26, spreadRadius: -4)],
                  ),
                  child: item != null
                      ? Container(
                          decoration: s.speaking.contains(item) ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.speak, width: 2)) : null,
                          child: Avatar(url: s.person(item)?.avatarUrl, size: 60),
                        )
                      : Icon(LucideIcons.plus, size: 24, color: P.cream.withValues(alpha: .7)),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: 90,
                child: Text(
                  item != null ? (item == s.myId ? 'You' : s.nameOf(item)) : (s.isStaff ? 'Seat someone' : 'Tap to sit'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: body(11.5, weight: FontWeight.w700),
                ),
              ),
            ]),
            const SizedBox(width: 8),
            Expanded(
              child: bidding || a.phase == 'sold'
                  ? _StageBox(children: [
                      Text('Top gift volume', style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
                      const SizedBox(height: 2),
                      _CoinValue(fmtIn(a.top?.total ?? 0)),
                    ])
                  : _StageBox(children: [
                      Text('Starting price', style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
                      if (gift != null) GiftPic(gift: gift, size: 28),
                      const SizedBox(height: 2),
                      gift != null ? _CoinValue(fmtIn(gift.price)) : Text('Not set', style: display(14, height: 1.15)),
                    ]),
            ),
          ]),
          // Status
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(16)),
            child: _status(context, gift),
          ),
          // Top bidders
          const SizedBox(height: 6),
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [P.goldLight, P.goldDeep]), borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(LucideIcons.crown, size: 12, color: P.onGold),
                const SizedBox(width: 2),
                Text('TOP', style: body(9.5, weight: FontWeight.w800, color: P.onGold)),
              ]),
            ),
            for (var i = 0; i < 3; i++) ...[
              const SizedBox(width: 6),
              Expanded(child: _BidderChip(rank: i + 1, bid: i < a.bids.length ? a.bids[i] : null, s: s)),
            ],
          ]),
          // Owner and admin controls
          if (s.isStaff) ...[
            const SizedBox(height: 6),
            Row(children: bidding
                ? [Expanded(child: _SmallButton(label: 'End bidding now', onTap: () async => toast(await a.endNow())))]
                : [
                    Expanded(child: _SmallButton(label: 'Settings', onTap: a.phase == 'sold' ? null : () => openKharidariSettings(context, a, toast))),
                    const SizedBox(width: 8),
                    Expanded(child: _SmallButton(label: 'Start Kharidari', gold: true, onTap: item == null || a.phase == 'sold' ? null : () async => toast(await a.begin()))),
                  ]),
          ],
          if (a.iAmItem && !bidding && a.phase != 'sold') ...[
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: _SmallButton(label: 'Tag declaration', violet: true, onTap: () => openDeclaration(context, a, toast))),
              const SizedBox(width: 8),
              _SmallButton(label: 'Leave seat', onTap: () async => toast(await a.leave())),
            ]),
          ],
        ]),
      ),
      // Numbered seats in pairs
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceAround,
          runSpacing: 14,
          children: [
            for (var k = 0; k < idx.length; k += 2)
              SizedBox(
                width: (min(MediaQuery.sizeOf(context).width, 430) - 16) / 2,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  seat(idx[k], 40),
                  if (k + 1 < idx.length) ...[const SizedBox(width: 24), seat(idx[k + 1], 40)],
                ]),
              ),
          ],
        ),
      ),
    ]);
  }

  Widget _status(BuildContext context, Gift? gift) {
    final item = a.itemId;
    if (a.bidding) {
      final t = a.top;
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text(t == null ? 'No bids yet' : (t.id == s.myId ? 'You lead 👑' : '${s.nameOf(t.id)} leads'), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, weight: FontWeight.w700))),
          Text('Biggest gift volume wins', style: body(11.5, color: P.cream.withValues(alpha: .6))),
        ]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: Container(
            height: 6,
            color: Colors.white.withValues(alpha: .1),
            alignment: Alignment.centerLeft,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: a.timeShare),
              duration: const Duration(milliseconds: 500),
              builder: (_, v, _) => FractionallySizedBox(
                widthFactor: v,
                child: Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [_lilac, P.gold]))),
              ),
            ),
          ),
        ),
      ]);
    }
    final w = a.winner;
    if (a.phase == 'sold' && w != null) {
      final rel = relationshipById(a.relation);
      final tagged = a.mode == 'bff' && (a.tagKind == 'new' || a.tagKind == 'existing') && item != null;
      final Widget content = tagged
          ? Row(children: [
              SizedBox(
                width: 46,
                height: 30,
                child: Stack(children: [
                  Positioned(left: 0, child: Avatar(url: s.person(w.id)?.avatarUrl, size: 30)),
                  Positioned(right: 0, child: Avatar(url: s.person(item)?.avatarUrl, size: 30)),
                  Positioned(left: 15, top: 7, child: RelationIcon(id: a.relation, size: 16)),
                ]),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${a.tagKind == 'new' ? 'New tag! ' : 'Tag renewed! '}${item == s.myId ? 'You are' : '${s.nameOf(item)} is'} now ${w.id == s.myId ? 'your' : "${s.nameOf(w.id)}'s"} ${rel.one}',
                    style: body(12, weight: FontWeight.w800, color: P.gold, height: 1.2),
                  ),
                  Text('${fmtIn(w.total)} of gifts', style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .65))),
                ]),
              ),
            ])
          : Text.rich(
              TextSpan(children: [
                TextSpan(
                  text:
                      '🎉 ${w.id == s.myId ? 'You' : s.nameOf(w.id)} won ${a.mode == 'bff' ? (item == null ? '' : (item == s.myId ? 'you' : s.nameOf(item))) : '“${a.offer}”'} with ${fmtIn(w.total)} of gifts',
                ),
                if (a.tagKind == 'full') TextSpan(text: '\nAn intimate space is full, so no tag was formed.', style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
                if (a.tagKind == 'taken') TextSpan(text: '\nOne of them already has this tag type, so no tag was formed.', style: body(10.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
              ]),
              textAlign: TextAlign.center,
              style: body(12, weight: FontWeight.w700, color: P.gold),
            );
      return TweenAnimationBuilder<double>(
        key: ValueKey('sold${a.version}'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 300),
        builder: (_, v, child) => Opacity(opacity: v, child: Transform.scale(scale: .9 + .1 * v, child: child)),
        child: content,
      );
    }
    final text = item == null
        ? 'Waiting for someone to sit on the auction seat'
        : a.iAmItem
        ? (a.declaration.isNotEmpty ? 'Declared! Waiting for the owner to start the bidding.' : "You're up! Tap your tag card to set your declaration.")
        : s.isStaff
        ? (gift != null ? 'All set. Start when the room is ready.' : 'Open Settings to pick the mode and starting price gift.')
        : 'The owner will start the bidding soon';
    return Text(text, textAlign: TextAlign.center, style: body(11.5, color: P.cream.withValues(alpha: .75)));
  }
}

/// Bid bar: bids are gifts sent to the auction seat. Shown above the controls while bidding is open.
class KharidariBidBar extends StatefulWidget {
  final AuctionController a;
  final void Function(String?) toast;
  final void Function(String to) onMore;
  const KharidariBidBar({super.key, required this.a, required this.toast, required this.onMore});
  @override
  State<KharidariBidBar> createState() => _KharidariBidBarState();
}

class _KharidariBidBarState extends State<KharidariBidBar> {
  List<Gift> _gifts = const [];

  @override
  void initState() {
    super.initState();
    getGiftCatalog().then((l) {
      if (mounted) setState(() => _gifts = l);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final s = a.session;
    final show = a.bidding && a.itemId != null && !a.iAmItem;
    final top = a.top;
    final toLead = max(a.startPrice, top != null && top.id != s.myId ? top.total + 1 : 0) - a.myTotal;
    // The starting gift and the next two up, plus a big one to jump ahead
    final up = _gifts.where((g) => g.price >= min(a.startPrice, 999)).toList();
    final first = up.take(3).toList();
    final big = up.where((g) => g.price >= 999 && !first.contains(g)).firstOrNull ?? (up.length > 3 ? up[3] : null);
    final quick = [...first, ?big];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (c, t) => FadeTransition(opacity: t, child: SlideTransition(position: Tween(begin: const Offset(0, .3), end: Offset.zero).animate(t), child: c)),
      child: !show
          ? const SizedBox(width: double.infinity, key: ValueKey('none'))
          : Container(
              key: const ValueKey('bar'),
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
              decoration: BoxDecoration(color: const Color(0xF21D1140), border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .1)))),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                DefaultTextStyle(
                  style: body(10.5, color: P.cream.withValues(alpha: .7)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text.rich(TextSpan(children: [const TextSpan(text: 'Your gifts '), TextSpan(text: fmtIn(a.myTotal), style: body(10.5, weight: FontWeight.w700))])),
                    top?.id == s.myId
                        ? Text('You lead 👑', style: body(10.5, weight: FontWeight.w700, color: P.gold))
                        : Text.rich(TextSpan(children: [const TextSpan(text: 'To lead '), TextSpan(text: '+${fmtIn(toLead)}', style: body(10.5, weight: FontWeight.w700))])),
                    Row(mainAxisSize: MainAxisSize.min, children: [const CoinIcon(size: 12), const SizedBox(width: 4), Text(fmtIn(s.balance ?? 0))]),
                  ]),
                ),
                const SizedBox(height: 4),
                Row(children: [
                  for (final g in quick) ...[
                    Expanded(
                      child: _Press(
                        onTap: () async => widget.toast(await a.bid(g)),
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_violet, Color(0xFF5A3FD0)]),
                          ),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            GiftPic(gift: g, size: 20),
                            const SizedBox(width: 4),
                            Flexible(child: Text(fmtIn(g.price), maxLines: 1, style: body(11, weight: FontWeight.w800, color: Colors.white))),
                          ]),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  GestureDetector(
                    onTap: () => widget.onMore(a.itemId!),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                      child: Text('More', style: body(11, weight: FontWeight.w700)),
                    ),
                  ),
                ]),
              ]),
            ),
    );
  }
}

/// The invited person: accept to sit on the auction seat, or refuse.
Future<void> openAuctionInvite(BuildContext context, AuctionController a, void Function(String?) toast) async {
  final by = a.invite?.byId;
  var answered = false;
  await openSheet<void>(
    context,
    title: 'Auction seat invite',
    builder: (sheet) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text.rich(
          TextSpan(children: [
            by != null && by != a.session.myId ? TextSpan(text: a.session.nameOf(by), style: body(14, weight: FontWeight.w700)) : const TextSpan(text: 'The owner'),
            const TextSpan(text: ' invited you to the auction seat.\n'),
            TextSpan(text: "You'll declare the tag you want, and the room bids with gifts.", style: body(12, color: P.cream.withValues(alpha: .6), height: 1.8)),
          ]),
          textAlign: TextAlign.center,
          style: body(14, color: P.cream.withValues(alpha: .85), height: 1.5),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: _WideButton(
              label: 'Refuse',
              onTap: () async {
                answered = true;
                Navigator.pop(sheet);
                toast(await a.declineInvite());
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _WideButton(
              label: 'Accept',
              gold: true,
              onTap: () async {
                answered = true;
                Navigator.pop(sheet);
                toast(await a.acceptInvite());
              },
            ),
          ),
        ]),
      ]),
    ),
  );
  // Closing the sheet refuses, as on the web
  if (!answered && a.invite?.id == a.session.myId) toast(await a.declineInvite());
}

/// The person on the auction seat picks the tag they want and writes a short declaration.
Future<void> openDeclaration(BuildContext context, AuctionController a, void Function(String?) toast) {
  var relation = a.relation;
  final text = TextEditingController(text: a.declaration);
  return openSheet<void>(
    context,
    title: 'Tag declaration',
    tall: true,
    builder: (sheet) => StatefulBuilder(
      builder: (context, set) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (a.mode == 'bff') ...[
            _Label('The tag you want'),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.25,
              children: [
                for (final r in relationships)
                  GestureDetector(
                    onTap: () => set(() => relation = r.id),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: relation == r.id ? .12 : .04),
                        borderRadius: BorderRadius.circular(16),
                        border: relation == r.id ? Border.all(color: r.tint, width: 1.5) : null,
                      ),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        RelationIcon(id: r.id, size: 34),
                        const SizedBox(height: 4),
                        Text(r.label, style: body(12, weight: FontWeight.w800, color: relation == r.id ? P.cream : P.cream.withValues(alpha: .7))),
                      ]),
                    ),
                  ),
              ],
            ),
          ] else
            Text('This round is Ordinary bidding, so no tag is formed. Your declaration still shows to bidders.', style: body(12, color: P.muted)),
          const SizedBox(height: 16),
          _Label('Your declaration'),
          const SizedBox(height: 8),
          TextField(
            controller: text,
            maxLength: declarationMax,
            minLines: 2,
            maxLines: 2,
            onChanged: (_) => set(() {}),
            style: body(14),
            decoration: InputDecoration(
              counterText: '',
              hintText: 'Tell bidders why they should win you…',
              hintStyle: body(14, color: P.muted),
              filled: true,
              fillColor: Colors.white.withValues(alpha: .06),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: _lilac, width: 2)),
            ),
          ),
          Align(alignment: Alignment.centerRight, child: Text('${text.text.length}/$declarationMax', style: body(10.5, color: P.muted))),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final d in declarations)
                GestureDetector(
                  onTap: () => set(() => text.text = d),
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(99)),
                    child: Text(d, style: body(11.5, color: P.cream.withValues(alpha: .8))),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 20),
          _WideButton(
            label: 'Confirm',
            violet: true,
            height: 48,
            onTap: () async {
              Navigator.pop(sheet);
              toast(await a.declare(relation, text.text));
            },
          ),
        ]),
      ),
    ),
  );
}

/// Kharidari settings: Ordinary bidding or BFF, what's on offer (Ordinary), and a starting price gift.
Future<void> openKharidariSettings(BuildContext context, AuctionController a, void Function(String?) toast) {
  var mode = a.mode;
  var offer = a.offer.isNotEmpty ? a.offer : ordinaryOffers.first;
  String? startGift = a.startGiftId;
  var picking = false;
  List<Gift> gifts = const [];
  var loading = false;
  return openSheet<void>(
    context,
    title: 'Settings',
    tall: true,
    builder: (sheet) => StatefulBuilder(builder: (context, set) {
      if (gifts.isEmpty && !loading) {
        loading = true;
        getGiftCatalog().then((l) => set(() => gifts = l)).catchError((_) {});
      }
      final g = startGift == null ? null : (gifts.where((x) => x.id == startGift).firstOrNull ?? giftById(startGift!));
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .4), borderRadius: BorderRadius.circular(99)),
            child: Row(children: [
              for (final m in const ['ordinary', 'bff'])
                Expanded(
                  child: GestureDetector(
                    onTap: () => set(() => mode = m),
                    child: Container(
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: mode == m ? Colors.white.withValues(alpha: .2) : null, borderRadius: BorderRadius.circular(99)),
                      child: Text(m == 'bff' ? 'BFF' : 'Ordinary bidding', style: body(14, weight: FontWeight.w800, color: mode == m ? Colors.white : P.cream.withValues(alpha: .55))),
                    ),
                  ),
                ),
            ]),
          ),
          if (mode == 'bff')
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(16)),
              child: Text(
                'The person on the auction seat picks the tag (Bro and sis, Besties, Bro, Confidant, Apprentice or Sibling) and writes a declaration. The winner and that person become a tag.',
                style: body(12, color: P.cream.withValues(alpha: .75)),
              ),
            )
          else ...[
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in ordinaryOffers)
                GestureDetector(
                  onTap: () => set(() => offer = o),
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: offer == o ? Colors.white : Colors.white.withValues(alpha: .08), borderRadius: BorderRadius.circular(99)),
                    child: Text(o, style: body(13, weight: FontWeight.w700, color: offer == o ? const Color(0xFF1C1B22) : P.cream.withValues(alpha: .8))),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Text("Ordinary bidding doesn't form a tag. The winner gets what's on offer.", style: body(11.5, color: P.muted)),
          ],
          const SizedBox(height: 20),
          Text.rich(TextSpan(children: [
            TextSpan(text: 'Starting Price', style: display(16)),
            TextSpan(text: "  · bids must reach this gift's value", style: body(11, weight: FontWeight.w600, color: P.muted)),
          ])),
          const SizedBox(height: 8),
          Row(children: [
            GestureDetector(
              onTap: () => set(() => picking = !picking),
              child: Container(
                width: 80,
                height: 80,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                child: g != null
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        GiftPic(gift: g, size: 40),
                        Row(mainAxisSize: MainAxisSize.min, children: [const CoinIcon(size: 12), const SizedBox(width: 2), Text('${g.price}', style: body(11, weight: FontWeight.w700, color: P.gold))]),
                      ])
                    : Icon(LucideIcons.plus, size: 28, color: P.cream.withValues(alpha: .7)),
              ),
            ),
            if (mode == 'bff') ...[
              const SizedBox(width: 16),
              Expanded(
                child: Column(children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [for (final t in tokens) Text(t.$3, style: const TextStyle(fontSize: 26))]),
                  const SizedBox(height: 4),
                  Text('You can unlock any token if the bidding succeeds.', textAlign: TextAlign.center, style: body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .75))),
                  Text(tokens.map((t) => '${t.$2} ${t.$4 > 0 ? '${fmtIn(t.$4)}+' : 'any'}').join(' · '), textAlign: TextAlign.center, style: body(10.5, color: P.muted)),
                ]),
              ),
            ],
          ]),
          if (picking) ...[
            const SizedBox(height: 12),
            if (gifts.isEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(16), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold))))
            else
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.05,
                children: [
                  for (final x in gifts)
                    GestureDetector(
                      onTap: () => set(() {
                        startGift = x.id;
                        picking = false;
                      }),
                      child: Container(
                        decoration: BoxDecoration(
                          color: startGift == x.id ? P.gold.withValues(alpha: .2) : Colors.white.withValues(alpha: .05),
                          borderRadius: BorderRadius.circular(12),
                          border: startGift == x.id ? Border.all(color: P.gold) : null,
                        ),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          GiftPic(gift: x, size: 36),
                          Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w600)),
                          Row(mainAxisSize: MainAxisSize.min, children: [const CoinIcon(size: 12), const SizedBox(width: 2), Text('${x.price}', style: body(10.5, weight: FontWeight.w700, color: P.gold))]),
                        ]),
                      ),
                    ),
                ],
              ),
          ],
          const SizedBox(height: 20),
          _WideButton(
            label: 'Confirm',
            violet: true,
            height: 48,
            onTap: startGift == null
                ? null
                : () async {
                    Navigator.pop(sheet);
                    toast(await a.configure(mode, offer, startGift));
                  },
          ),
          const SizedBox(height: 12),
          Text(
            "Bids are gifts sent to the person on the auction seat. Each gift adds to your gift volume and isn't refunded. The biggest gift volume when the 45 second timer ends wins.",
            style: body(11.5, color: P.muted),
          ),
        ]),
      );
    }),
  );
}

/* ---------------- small parts ---------------- */

/// A catalog gift's picture.
class GiftPic extends StatelessWidget {
  final Gift? gift;
  final double size;
  const GiftPic({super.key, required this.gift, required this.size});
  @override
  Widget build(BuildContext context) => gift?.imageUrl != null
      ? Image.network(gift!.imageUrl!, width: size, height: size, fit: BoxFit.contain, errorBuilder: (_, _, _) => Icon(LucideIcons.gift, size: size * .7, color: P.gold))
      : Icon(LucideIcons.gift, size: size * .7, color: P.gold);
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5));
}

class _Pill extends StatelessWidget {
  final String label;
  final bool on;
  const _Pill({required this.label, this.on = false});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: on ? _violet : Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
    child: Text(label, style: body(10, weight: FontWeight.w700, color: on ? Colors.white : P.cream.withValues(alpha: .7))),
  );
}

class _StageBox extends StatelessWidget {
  final List<Widget> children;
  final Color? ring;
  const _StageBox({required this.children, this.ring});
  @override
  Widget build(BuildContext context) => Container(
    height: 78,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(16), border: Border.all(color: ring ?? Colors.white.withValues(alpha: .1))),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: children),
  );
}

class _CoinValue extends StatelessWidget {
  final String value;
  const _CoinValue(this.value);
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    const CoinIcon(size: 14),
    const SizedBox(width: 4),
    Flexible(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(14, height: 1.15))),
  ]);
}

class _BidderChip extends StatelessWidget {
  final int rank;
  final Bid? bid;
  final RoomSession s;
  const _BidderChip({required this.rank, required this.bid, required this.s});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(2, 2, 8, 2),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(99)),
    child: Row(children: [
      bid != null
          ? Avatar(url: s.person(bid!.id)?.avatarUrl, size: 20)
          : Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.cream.withValues(alpha: .25))),
              child: Text('$rank', style: body(9, weight: FontWeight.w700, color: P.cream.withValues(alpha: .4))),
            ),
      const SizedBox(width: 4),
      Expanded(child: Text(bid != null ? fmtIn(bid!.total) : '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, weight: FontWeight.w700, color: P.gold))),
    ]),
  );
}

class _SmallButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool gold, violet;
  const _SmallButton({required this.label, this.onTap, this.gold = false, this.violet = false});
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? .4 : 1,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: gold || violet ? null : Colors.white.withValues(alpha: .1),
          gradient: gold ? const LinearGradient(colors: [P.goldLight, P.goldDeep]) : (violet ? const LinearGradient(colors: [_violet, _lilac]) : null),
        ),
        child: Text(label, style: body(12, weight: gold || violet ? FontWeight.w800 : FontWeight.w700, color: gold ? P.onGold : (violet ? Colors.white : P.cream))),
      ),
    ),
  );
}

class _WideButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool gold, violet;
  final Color? color;
  final double height;
  const _WideButton({required this.label, this.onTap, this.gold = false, this.violet = false, this.color, this.height = 44});
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? .4 : 1,
    child: _Press(
      onTap: onTap,
      child: Container(
        height: height,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: color ?? (gold || violet ? null : Colors.white.withValues(alpha: .1)),
          gradient: gold ? const LinearGradient(colors: [P.goldLight, P.goldDeep]) : (violet ? const LinearGradient(colors: [_violet, _lilac]) : null),
        ),
        child: Text(label, style: (gold || violet || color != null ? display(height >= 48 ? 16 : 14) : body(14, weight: FontWeight.w700)).copyWith(color: gold ? P.onGold : (violet || color != null ? Colors.white : P.cream))),
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool gold, violet;
  const _Chip({required this.label, required this.onTap, this.gold = false, this.violet = false});
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        color: gold ? null : (violet ? _violet : Colors.white.withValues(alpha: .1)),
        gradient: gold ? const LinearGradient(colors: [P.goldLight, P.goldDeep]) : null,
      ),
      child: Text(label, style: body(12, weight: gold ? FontWeight.w800 : FontWeight.w700, color: gold ? P.onGold : (violet ? Colors.white : P.cream))),
    ),
  );
}

class _Press extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Press({required this.child, this.onTap});
  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTapDown: (_) => setState(() => _down = true),
    onTapCancel: () => setState(() => _down = false),
    onTapUp: (_) => setState(() => _down = false),
    onTap: widget.onTap,
    child: AnimatedScale(scale: _down ? .94 : 1, duration: const Duration(milliseconds: 100), child: widget.child),
  );
}
