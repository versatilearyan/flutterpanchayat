/// Event Center (components/events/EventCenter.tsx): every live event the admins set up, in their sections (Bonus,
/// Recommend, ...), two banners to a row, each with its corner tag. Tapping one opens what the admin linked.
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/discover/data/search_api.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/market/ui/pk_coins_screen.dart';
import 'package:panchayat/features/market/ui/ranking_screen.dart';
import 'package:panchayat/features/market/ui/shop_screen.dart';
import 'package:panchayat/features/market/ui/wallet_sheet.dart';
import 'package:panchayat/features/profile/ui/vip_benefits_screen.dart';
import 'package:panchayat/features/social/ui/tasks_sheet.dart';
import 'package:panchayat/features/voice_rooms/ui/voice_room_screen.dart' show openRoom;
import 'package:panchayat/shared/widgets/net_image.dart';

const _themes = ['dusk', 'rose', 'gold', 'night', 'monsoon', 'ember'];
const _motifs = ['banyan', 'temple', 'huts', 'river', 'kites', 'lanterns'];

class SpecialEvent {
  final String id, title, when, body, theme, motif, section;
  final String? imageUrl, tag, link;
  final Color? tagColor;
  const SpecialEvent({
    required this.id,
    required this.title,
    required this.when,
    required this.body,
    required this.theme,
    required this.motif,
    required this.section,
    this.imageUrl,
    this.tag,
    this.tagColor,
    this.link,
  });
}

String? _s(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// GET /api/v1/events
Future<List<SpecialEvent>> fetchEvents() async {
  final raw = await Api.instance.call('/api/v1/events', auth: true);
  if (raw is! List) return [];
  final out = <SpecialEvent>[];
  for (final x in raw) {
    final o = obj(x) ?? const {};
    if (o['title'] is! String) continue;
    final color = _s(o['tagColor']);
    out.add(SpecialEvent(
      id: '${o['id']}',
      title: o['title'] as String,
      when: o['whenText'] is String ? o['whenText'] as String : '',
      body: o['body'] is String ? o['body'] as String : '',
      theme: _themes.contains(o['theme']) ? o['theme'] as String : 'gold',
      motif: _motifs.contains(o['motif']) ? o['motif'] as String : 'lanterns',
      imageUrl: mediaSrc(o['imageUrl']),
      section: _s(o['section']) ?? 'Recommend',
      tag: _s(o['tag']),
      tagColor: color != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color) ? Color(int.parse('FF${color.substring(1)}', radix: 16)) : null,
      link: _s(o['link']),
    ));
  }
  return out;
}

/// GET /api/v1/events/center: whether the admins switched the Event Center on (off when it can't be read).
Future<bool> eventCenterOn() async {
  try {
    final d = obj(await Api.instance.call('/api/v1/events/center', auth: true, forbiddenIsAccess: true));
    return d?['enabled'] == true;
  } catch (_) {
    return false;
  }
}

class EventCenterScreen extends StatefulWidget {
  final VoidCallback? onGoRooms;
  const EventCenterScreen({super.key, this.onGoRooms});

  @override
  State<EventCenterScreen> createState() => _EventCenterScreenState();
}

class _EventCenterScreenState extends State<EventCenterScreen> {
  List<SpecialEvent>? _events;
  String _error = '';

  @override
  void initState() {
    super.initState();
    fetchEvents().then((e) {
      if (mounted) setState(() => _events = e);
    }).catchError((Object e) {
      if (mounted) {
        setState(() {
          _events = [];
          _error = e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't load the events.";
        });
      }
    });
  }

  Future<void> _go(SpecialEvent e) async {
    final l = e.link ?? '';
    if (l.isEmpty) return _details(e);
    if (l.startsWith('https://')) {
      await launchUrl(Uri.parse(l), mode: LaunchMode.externalApplication);
      return;
    }
    if (l.startsWith('room:')) {
      try {
        final rooms = await searchRooms(l.substring(5));
        if (!mounted) return;
        if (rooms.isEmpty) return showToast(context, "That room isn't open right now.");
        await openRoom(context, rooms.first);
      } catch (_) {
        if (mounted) showToast(context, "Couldn't open the room. Try again.");
      }
      return;
    }
    if (!mounted) return;
    switch (l) {
      case 'shop':
        pushPage(context, const ShopScreen());
      case 'pk':
        pushPage(context, const PkCoinsScreen());
      case 'ranking':
        pushPage(context, const RankingScreen());
      case 'recharge':
        openWallet(context);
      case 'vip':
        pushPage(context, VipBenefitsScreen(onGoRooms: widget.onGoRooms));
      case 'tasks':
        openTasks(context);
      case 'parivar':
      case 'games':
        showToast(context, 'Open it from the Home tab.');
      default:
        Navigator.of(context).pop();
    }
  }

  void _details(SpecialEvent e) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .6),
      builder: (ctx) => Dialog(
        alignment: Alignment.bottomCenter,
        backgroundColor: P.surface,
        insetPadding: const EdgeInsets.all(12),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: P.line)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(aspectRatio: 2 / 1.1, child: _Banner(e: e, withTitle: false)),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, style: display(19, weight: FontWeight.w800)),
                if (e.when.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(e.when, style: body(12, weight: FontWeight.w600, color: P.gold))),
                if (e.body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(e.body, style: body(13, color: P.cream.withValues(alpha: .8), height: 1.35))),
                const SizedBox(height: 16),
                GestureDetector(
                  onTap: () => Navigator.of(ctx).pop(),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                    child: Text('OK', style: body(14, weight: FontWeight.w700, color: P.ink)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final events = _events;
    final sections = <String, List<SpecialEvent>>{};
    for (final e in events ?? const <SpecialEvent>[]) {
      sections.putIfAbsent(e.section, () => []).add(e);
    }
    Widget grid(List<Widget> children) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(builder: (_, c) {
            final w = (c.maxWidth - 12) / 2;
            return Wrap(spacing: 12, runSpacing: 16, children: [for (final ch in children) SizedBox(width: w, child: ch)]);
          }),
        );
    return SubPage(
      title: 'Event Center',
      child: events == null
          ? ListView(padding: const EdgeInsets.only(top: 8), children: [
              grid([
                for (var i = 0; i < 4; i++)
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AspectRatio(aspectRatio: 2 / 1.3, child: Container(decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16)))),
                    const SizedBox(height: 8),
                    FractionallySizedBox(widthFactor: .75, child: Container(height: 14, decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(99)))),
                  ]),
              ]),
            ])
          : events.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
                  child: Text(_error.isNotEmpty ? _error : 'No events right now. Check back soon.', textAlign: TextAlign.center, style: body(13, color: P.muted)),
                )
              : ListView(padding: const EdgeInsets.only(bottom: 40), children: [
                  for (final MapEntry(key: name, value: list) in sections.entries) ...[
                    Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 10), child: Text(name, style: display(19, weight: FontWeight.w800))),
                    grid([
                      for (final e in list)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _go(e),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            AspectRatio(
                              aspectRatio: 2 / 1.3,
                              child: Container(
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                                child: Stack(fit: StackFit.expand, children: [
                                  _Banner(e: e, withTitle: true),
                                  if (e.tag != null) _CornerTag(text: e.tag!, color: e.tagColor ?? const Color(0xFF2F6BF0)),
                                ]),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(15, weight: FontWeight.w800)),
                            if (e.when.isNotEmpty)
                              Row(children: [
                                Icon(LucideIcons.calendarDays, size: 12, color: P.gold.withValues(alpha: .9)),
                                const SizedBox(width: 4),
                                Expanded(child: Text(e.when, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w600, color: P.gold.withValues(alpha: .9)))),
                              ]),
                          ]),
                        ),
                    ]),
                  ],
                ]),
    );
  }
}

/// The admin's banner image, or the sunset cover with the title on it.
class _Banner extends StatelessWidget {
  final SpecialEvent e;
  final bool withTitle;
  const _Banner({required this.e, required this.withTitle});

  @override
  Widget build(BuildContext context) {
    final cover = SvgPicture.asset('assets/art/cover-${e.theme}-${e.motif}.svg', fit: BoxFit.cover);
    if (e.imageUrl != null) {
      return netImage(cacheWidth: 1080, e.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => cover);
    }
    return Stack(fit: StackFit.expand, children: [
      cover,
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withValues(alpha: 0), Colors.black.withValues(alpha: .55)]),
        ),
      ),
      if (withTitle)
        Positioned(
          left: 8,
          right: 8,
          bottom: 8,
          child: Text(
            e.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: display(14, weight: FontWeight.w800, height: 1.15).copyWith(shadows: const [Shadow(color: Colors.black54, blurRadius: 4)]),
          ),
        ),
    ]);
  }
}

/// The diagonal ribbon across the top-left corner (PK, Recharge, Family ...).
class _CornerTag extends StatelessWidget {
  final String text;
  final Color color;
  const _CornerTag({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: -30,
      top: 10,
      width: 110,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: -0.785398,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 24),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [color, color.withValues(alpha: .8)]),
              boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 6, offset: Offset(0, 2))],
            ),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: body(10.5, weight: FontWeight.w800, color: Colors.white).copyWith(fontStyle: FontStyle.italic)),
          ),
        ),
      ),
    );
  }
}
