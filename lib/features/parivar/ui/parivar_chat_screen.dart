/// The family chat (ChatSheet in ParivarExtras.tsx): polls every 3 seconds, the member's own chat settings and
/// background, the gift / reward / welcome / donation / red packet cards, @ tags and the emoji tray.
library;

import 'dart:async';
import 'dart:math';

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/features/parivar/data/parivar_api.dart';
import 'package:panchayat/features/voice_rooms/data/room_api.dart' show getGiftCatalog, giftById;
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/kit.dart' hide errText;
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/market/ui/bag_screen.dart';
import 'package:panchayat/features/profile/ui/user_profile_screen.dart' show openUserProfile;
import 'package:panchayat/features/parivar/ui/parivar_home_screen.dart' show openParivar, errText;
import 'package:panchayat/features/parivar/ui/parivar_sheets.dart';
import 'package:panchayat/features/parivar/ui/parivar_ui.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

final _backgrounds = <String, (String, List<Color>, Color)>{
  'default': ('Default', [P.surface, P.surface], P.surface2),
  'chai': ('Chai', [P.surface2, P.surface], Color(0xFF6B4423)),
  'raat': ('Raat', [P.surface2, P.surface], Color(0xFF1D2B66)),
  'gulaab': ('Gulaab', [P.surface2, P.surface], Color(0xFF7A2A66)),
};
const _nameColors = [Color(0xFFFFB35C), Color(0xFF7FE8DC), Color(0xFFFF8FB1), Color(0xFFB7A1FF), Color(0xFF9BE37A), Color(0xFF6FC6FF), Color(0xFFFFD36E), Color(0xFFFF8A6E)];
Color _colorFor(String? id) {
  var h = 7;
  for (final c in (id ?? '0').codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _nameColors[h % _nameColors.length];
}

const _emojis = ['🙏', '😂', '👍', '🔥', '❤️', '😍', '🎉', '👏', '😎', '🤝', '🪔', '🏏', '☕', '🎶', '😅', '🥳'];
const _chatRole = {
  'LEADER': [Color(0xFFFF6B8A), Color(0xFFFF8FA8)],
  'DEPUTY': [Color(0xFF3A8DFF), Color(0xFF5FB7FF)],
  'ADMIN': [Color(0xFF2FBF86), Color(0xFF58D6A2)],
};
const _welcomeLines = ['Welcome! 👋', 'Nice to meet you~ 😊', "Glad you're here! 🎉", 'Welcome to the family! 🌹'];

String _clock(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'am' : 'pm'}';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _dayKey(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  return d == null ? '' : '${d.year}-${d.month}-${d.day}';
}

String _dayLabel(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  final t = DateTime.now();
  final y = t.subtract(const Duration(days: 1));
  bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  if (same(d, t)) return 'Today';
  if (same(d, y)) return 'Yesterday';
  return '${d.day} ${_months[d.month - 1]}${d.year == t.year ? '' : ' ${d.year}'}';
}

class ParivarChatScreen extends StatefulWidget {
  final String id;
  final ParivarProfile profile;

  /// Opened from the Parivar's home: the house button goes back to it.
  final bool fromHome;
  const ParivarChatScreen({super.key, required this.id, required this.profile, this.fromHome = false});

  @override
  State<ParivarChatScreen> createState() => _ParivarChatScreenState();
}

class _Pending {
  final String tmp, text;
  const _Pending(this.tmp, this.text);
}

class _ParivarChatScreenState extends State<ParivarChatScreen> with AlwaysDark {
  final _msgs = <PvChatMsg>[];
  final _pending = <_Pending>[];
  PvChatPrefs _prefs = const PvChatPrefs();
  String? _me;
  String _err = '';
  bool _loaded = false, _settings = false, _tray = false;
  int _fresh = 0, _last = 0;
  bool _atBottom = true;
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _t;

  ParivarProfile get p => widget.profile;

  @override
  void initState() {
    super.initState();
    getGiftCatalog().then((_) => mounted ? setState(() {}) : null).catchError((_) => null);
    _poll();
    _t = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      _atBottom = _scroll.position.maxScrollExtent - _scroll.offset < 80;
      if (_atBottom && _fresh > 0) setState(() => _fresh = 0);
    });
    _focus.addListener(() {
      if (_focus.hasFocus && _tray) setState(() => _tray = false);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom([bool smooth = true]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      smooth ? _scroll.animateTo(end, duration: const Duration(milliseconds: 250), curve: Curves.easeOut) : _scroll.jumpTo(end);
    });
    if (_fresh != 0 && mounted) setState(() => _fresh = 0);
  }

  Future<void> _poll() async {
    try {
      final r = await parivarChat(widget.id, _last);
      if (!mounted) return;
      var scroll = false;
      setState(() {
        _prefs = r.prefs;
        if (r.me != null) _me = r.me;
        if (r.messages.isNotEmpty) {
          _last = r.messages.last.id;
          final add = r.messages.where((x) => !_msgs.any((y) => y.id == x.id)).toList();
          if (add.isNotEmpty && !_atBottom) _fresh += add.where((x) => x.userId != r.me).length;
          _msgs.addAll(add);
          if (_msgs.length > 300) _msgs.removeRange(0, _msgs.length - 300);
          scroll = add.isNotEmpty && _atBottom;
        }
        _err = '';
        _loaded = true;
      });
      if (scroll) _toBottom(_msgs.length > 1 && _loaded);
    } catch (e) {
      if (mounted) {
        setState(() {
          _err = errText(e, "Couldn't load the chat.");
          _loaded = true;
        });
      }
    }
  }

  Future<void> _send([String? raw]) async {
    final t = (raw ?? _text.text).trim();
    if (t.isEmpty) return;
    if (raw == null) _text.clear();
    final tmp = 'p${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(9999)}';
    setState(() {
      _tray = false;
      _atBottom = true;
      _pending.add(_Pending(tmp, t));
    });
    _toBottom();
    try {
      await parivarSend(widget.id, t);
      await _poll();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
      if (raw == null && _text.text.isEmpty) _text.text = t;
    } finally {
      if (mounted) setState(() => _pending.removeWhere((x) => x.tmp == tmp));
    }
  }

  Future<void> _setPref(PvChatPrefs next, Map<String, dynamic> body) async {
    setState(() => _prefs = next);
    try {
      final r = await parivarSetPrefs(widget.id, body);
      if (mounted) setState(() => _prefs = r);
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    }
  }

  void _gift([String? to]) => openParivarGift(context, p, toId: to);
  void _seeProfile(String uid) => openUserProfile(context, uid);

  void _pick(PvChatMsg m) {
    final uid = m.userId;
    if (uid == null) return;
    openSheet(context, title: m.name ?? 'Member', builder: (c) {
      Widget b(String label, VoidCallback onTap, {bool gold = false, IconData? icon}) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GestureDetector(
              onTap: onTap,
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  color: gold ? null : P.fg(.1),
                  gradient: gold ? LinearGradient(colors: [P.goldLight, P.gold, P.goldDeep]) : null,
                ),
                alignment: Alignment.center,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[Icon(icon, size: 20, color: P.onGold), const SizedBox(width: 8)],
                  Text(label, style: display(15, color: gold ? P.onGold : P.cream)),
                ]),
              ),
            ),
          );
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          b('View profile', () {
            Navigator.pop(c);
            _seeProfile(uid);
          }),
          b(uid == _me ? 'Send a gift to yourself' : 'Send a gift to ${m.name ?? 'them'}', () {
            Navigator.pop(c);
            _gift(uid);
          }, gold: true, icon: LucideIcons.gift),
          b('Cancel', () => Navigator.pop(c)),
        ]),
      );
    });
  }

  void _mention() {
    openSheet(context, title: 'Tag a member', builder: (c) => _MentionSheet(members: p.members, onPick: (name) {
          Navigator.pop(c);
          final t = _text.text;
          final base = t.endsWith('@') ? t.substring(0, t.length - 1) : t;
          _text.text = base.isNotEmpty && !base.endsWith(' ') ? '$base @$name ' : '$base@$name ';
          _text.selection = TextSelection.collapsed(offset: _text.text.length);
          _focus.requestFocus();
          setState(() {});
        }));
  }

  List<PvChatMsg> get _shown => _prefs.foldGifts ? _msgs.where((m) => m.kind == 'TEXT' || !RegExp(r'sent .* to |🎁|🎰').hasMatch(m.text)).toList() : _msgs;

  @override
  Widget build(BuildContext context) {
    final bg = _backgrounds[_prefs.background] ?? _backgrounds['default']!;
    final shown = _shown;
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: bg.$2.last,
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: bg.$2)),
        child: Stack(children: [
          Column(children: [
            _header(pad.top),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  if (_settings || _tray) setState(() => _settings = _tray = false);
                  FocusScope.of(context).unfocus();
                },
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  itemCount: 1 + shown.length + _pending.length,
                  itemBuilder: (c, i) {
                    if (i == 0) return _top(shown);
                    i -= 1;
                    if (i >= shown.length) return _pendingBubble(_pending[i - shown.length]);
                    return _row(shown, i);
                  },
                ),
              ),
            ),
            if (_tray)
              Container(
                color: Colors.black.withValues(alpha: .5),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: GridView.count(
                  crossAxisCount: 8,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (final e in _emojis)
                      GestureDetector(
                        onTap: () {
                          _text.text += e;
                          _text.selection = TextSelection.collapsed(offset: _text.text.length);
                          setState(() {});
                        },
                        child: Center(child: Text(e, style: const TextStyle(fontSize: 22))),
                      ),
                  ],
                ),
              ),
            _composer(pad.bottom),
          ]),
          if (_settings) Positioned(top: pad.top + 64, left: 12, right: 12, child: _settingsCard()),
          if (_fresh > 0)
            Positioned(
              right: 16,
              bottom: pad.bottom + 84,
              child: GestureDetector(
                onTap: () {
                  _atBottom = true;
                  _toBottom();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)]),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(LucideIcons.chevronDown, size: 16, color: P.onGold),
                    const SizedBox(width: 4),
                    Text('$_fresh new', style: body(12, weight: FontWeight.w800, color: P.onGold)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _header(double top) => Container(
        padding: EdgeInsets.fromLTRB(4, top + 6, 8, 8),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), border: Border(bottom: BorderSide(color: P.fg(.1)))),
        child: Row(children: [
          IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(LucideIcons.chevronLeft, size: 26, color: P.cream)),
          PvEmblem(emblem: p.emblem, color: p.color, logoUrl: p.logoUrl, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: p.name, style: display(17)),
                  TextSpan(text: ' (${pvN(p.memberCount)})', style: body(15, weight: FontWeight.w600, color: P.cream.withValues(alpha: .5))),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (_prefs.muted) Text('Notifications muted', style: body(11.5, color: P.cream.withValues(alpha: .55))),
            ]),
          ),
          IconButton(onPressed: () => widget.fromHome ? Navigator.of(context).maybePop() : openParivar(context, widget.id), icon: Icon(LucideIcons.house, size: 20, color: P.cream)),
          GestureDetector(
            onTap: () => setState(() => _settings = !_settings),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: _settings ? P.gold.withValues(alpha: .2) : Colors.transparent),
              child: Icon(LucideIcons.settings2, size: 20, color: _settings ? P.gold : P.cream),
            ),
          ),
        ]),
      );

  Widget _settingsCard() {
    Widget sw(String label, String hint, bool on, VoidCallback onTap) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: body(13.5, weight: FontWeight.w600)),
                  Text(hint, style: body(11, color: P.cream.withValues(alpha: .45))),
                ]),
              ),
              PvSwitch(on: on),
            ]),
          ),
        );
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: P.wine2.withValues(alpha: 0.98),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: P.gold.withValues(alpha: .25)),
          boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 40, offset: Offset(0, 16))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          sw('Mute notifications', 'No pings from this chat', _prefs.muted, () => _setPref(_prefs.copy(muted: !_prefs.muted), {'muted': !_prefs.muted})),
          sw('Hide gift and game lines', 'Only real messages stay', _prefs.foldGifts, () => _setPref(_prefs.copy(foldGifts: !_prefs.foldGifts), {'foldGifts': !_prefs.foldGifts})),
          sw('Gift sound', 'Play a chime on gifts', _prefs.giftSound, () => _setPref(_prefs.copy(giftSound: !_prefs.giftSound), {'giftSound': !_prefs.giftSound})),
          Container(margin: const EdgeInsets.only(top: 8), height: 1, color: P.fg(.1)),
          const SizedBox(height: 12),
          Text('CHAT BACKGROUND', style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .5))),
          const SizedBox(height: 8),
          Row(children: [
            for (final e in _backgrounds.entries)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: GestureDetector(
                  onTap: () => _setPref(_prefs.copy(background: e.key), {'background': e.key}),
                  child: Column(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: e.value.$3, border: Border.all(color: _prefs.background == e.key ? P.gold : Colors.white10, width: 2)),
                      child: _prefs.background == e.key ? Icon(LucideIcons.check, size: 16, color: P.gold) : null,
                    ),
                    const SizedBox(height: 4),
                    Text(e.value.$1, style: body(10.5, color: P.cream.withValues(alpha: .6))),
                  ]),
                ),
              ),
          ]),
        ]),
      ),
    );
  }

  Widget _top(List<PvChatMsg> shown) {
    final kids = <Widget>[];
    if (_err.isNotEmpty) {
      kids.add(Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(color: P.coral.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
        child: Text(_err, textAlign: TextAlign.center, style: body(12, color: P.coral)),
      ));
    }
    if (_loaded && shown.isEmpty && _pending.isEmpty && _err.isEmpty) {
      kids.add(Padding(
        padding: const EdgeInsets.only(top: 64),
        child: Column(children: [
          Icon(LucideIcons.messagesSquare, size: 40, color: P.gold.withValues(alpha: .7)),
          const SizedBox(height: 8),
          Text('No messages yet', style: display(16)),
          const SizedBox(height: 4),
          Text('Say namaste. Everyone in your Parivar talks here.', textAlign: TextAlign.center, style: body(12.5, color: P.cream.withValues(alpha: .55))),
        ]),
      ));
    }
    if (!_loaded && _err.isEmpty) {
      for (var i = 0; i < 3; i++) {
        kids.add(Align(
          alignment: i.isOdd ? Alignment.centerRight : Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: i.isOdd ? .66 : .75,
            child: Container(height: 48, margin: const EdgeInsets.only(top: 12), decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(16))),
          ),
        ));
      }
    }
    return Column(children: kids);
  }

  Widget _pendingBubble(_Pending x) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Align(alignment: Alignment.centerRight, child: Opacity(opacity: .7, child: _MineBubble(text: x.text, time: 'Sending…', members: p.members, last: true))),
      );

  Widget _row(List<PvChatMsg> shown, int i) {
    final m = shown[i];
    final prev = i > 0 ? shown[i - 1] : null;
    final next = i + 1 < shown.length ? shown[i + 1] : null;
    final newDay = prev == null || _dayKey(prev.at) != _dayKey(m.at);
    final mine = m.kind == 'TEXT' && m.userId == _me;
    final first = prev == null || newDay || prev.kind == 'SYSTEM' || prev.userId != m.userId;
    final lastOfRun = next == null || next.kind == 'SYSTEM' || next.userId != m.userId || _dayKey(next.at) != _dayKey(m.at);
    Widget line;
    if (m.kind == 'SYSTEM') {
      final rp = parseRedPacket(m.text);
      final gc = parseGiftCard(m.text);
      final rc = parseRewardCard(m.text);
      final wc = parseWelcomeCard(m.text);
      final dc = parseDonationCard(m.text);
      if (rp != null) {
        line = Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: RedPacketChatCard(p: p, packetId: rp.id, from: rp.from, total: rp.total, pieces: rp.pieces, message: rp.message));
      } else if (gc != null) {
        line = _GiftCardLine(c: gc);
      } else if (rc != null) {
        line = _RewardCardLine(c: rc);
      } else if (wc != null) {
        line = _WelcomeCardLine(c: wc, me: _me, onGift: _gift, onWelcome: (l) => _send(l), onSeeProfile: _seeProfile);
      } else if (dc != null) {
        line = _DonationCardLine(c: dc);
      } else {
        final goldy = RegExp(r'won|gift|sent|🎁|🎰').hasMatch(m.text);
        line = Center(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .88 - 24),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: goldy ? P.gold.withValues(alpha: .1) : Colors.black.withValues(alpha: .35),
              borderRadius: BorderRadius.circular(16),
              border: goldy ? Border.all(color: P.gold.withValues(alpha: .2)) : null,
            ),
            child: Text(m.text, textAlign: TextAlign.center, style: body(11.5, height: 1.35, color: goldy ? P.gold.withValues(alpha: .9) : P.cream.withValues(alpha: .65))),
          ),
        );
      }
    } else if (mine) {
      line = Padding(
        padding: EdgeInsets.only(top: first ? 10 : 2),
        child: Align(
          alignment: Alignment.centerRight,
          child: GestureDetector(onTap: () => _pick(m), child: _MineBubble(text: m.text, time: _clock(m.at), members: p.members, last: lastOfRun)),
        ),
      );
    } else {
      final role = p.members.where((x) => x.userId == m.userId).firstOrNull?.role;
      final col = _colorFor(m.userId);
      line = Padding(
        padding: EdgeInsets.only(top: first ? 10 : 2),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: m.userId == null ? null : () => _pick(m),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            GestureDetector(
              onTap: m.userId == null ? null : () => _seeProfile(m.userId!),
              child: SizedBox(
                width: 32,
                child: lastOfRun
                    ? (m.avatarUrl != null
                        ? ClipOval(child: netImage(cacheWidth: 360, m.avatarUrl!, width: 32, height: 32, fit: BoxFit.cover, errorBuilder: (_, _, _) => _letter(m.name, col)))
                        : _letter(m.name, col))
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78 - 40),
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                decoration: BoxDecoration(
                  color: P.surface2,
                  border: Border.all(color: P.fg(.05)),
                  borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16), topRight: const Radius.circular(16), bottomRight: const Radius.circular(16), bottomLeft: Radius.circular(lastOfRun ? 6 : 16)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  if (first)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text(m.name ?? 'Someone', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w800, color: col))),
                      if (role != null && _chatRole[role] != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: LinearGradient(colors: _chatRole[role]!)),
                          child: Text(role == 'LEADER' ? 'Leader' : role == 'DEPUTY' ? 'Deputy' : 'Admin', style: body(9.5, weight: FontWeight.w800, color: Colors.white)),
                        ),
                      ],
                    ]),
                  _MentionText(text: m.text, members: p.members, light: false),
                  Align(alignment: Alignment.centerRight, child: Text(_clock(m.at), style: body(10, color: P.cream.withValues(alpha: .4)))),
                ]),
              ),
            ),
          ]),
        ),
      );
    }
    if (!newDay) return line;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .4), borderRadius: BorderRadius.circular(99)),
          child: Text(_dayLabel(m.at), style: body(11, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
        ),
      ),
      line,
    ]);
  }

  Widget _letter(String? name, Color col) => Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(shape: BoxShape.circle, color: col),
        alignment: Alignment.center,
        child: Text((name ?? '').isEmpty ? '?' : name!.substring(0, 1).toUpperCase(), style: body(12, weight: FontWeight.w800, color: P.surface)),
      );

  Widget _composer(double bottom) {
    Widget round(IconData icon, VoidCallback onTap, {bool active = false, bool gold = false, bool disabled = false}) => GestureDetector(
          onTap: disabled ? null : onTap,
          child: Opacity(
            opacity: disabled ? .4 : 1,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: gold ? null : (active ? P.gold.withValues(alpha: .2) : P.fg(.08)),
                gradient: gold ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]) : null,
              ),
              child: Icon(icon, size: 20, color: gold ? P.onGold : (active ? P.gold : P.cream.withValues(alpha: .8))),
            ),
          ),
        );
    return Container(
      padding: EdgeInsets.fromLTRB(12, 10, 12, max(10, bottom)),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), border: Border(top: BorderSide(color: P.fg(.1)))),
      child: Row(children: [
        round(LucideIcons.smile, () {
          FocusScope.of(context).unfocus();
          setState(() => _tray = !_tray);
        }, active: _tray),
        const SizedBox(width: 8),
        round(LucideIcons.atSign, _mention),
        const SizedBox(width: 8),
        round(LucideIcons.gift, () => _gift(), gold: true),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: P.fg(.1), borderRadius: BorderRadius.circular(99)),
            alignment: Alignment.center,
            child: TextField(
              controller: _text,
              focusNode: _focus,
              maxLength: 500,
              style: body(14.5),
              cursorColor: P.gold,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              onChanged: (v) {
                setState(() {});
                if (v.endsWith('@')) _mention();
              },
              decoration: InputDecoration(
                isCollapsed: true,
                counterText: '',
                border: InputBorder.none,
                hintText: 'Message your Parivar',
                hintStyle: body(14.5, color: P.cream.withValues(alpha: .4)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        round(LucideIcons.send, () => _send(), gold: true, disabled: _text.text.trim().isEmpty),
      ]),
    );
  }
}

class _MineBubble extends StatelessWidget {
  final String text, time;
  final List<PvMember> members;
  final bool last;
  const _MineBubble({required this.text, required this.time, required this.members, required this.last});

  @override
  Widget build(BuildContext context) => Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .8 - 24),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.goldLight, P.goldDeep]),
          borderRadius: BorderRadius.only(topLeft: const Radius.circular(16), topRight: const Radius.circular(16), bottomLeft: const Radius.circular(16), bottomRight: Radius.circular(last ? 6 : 16)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          _MentionText(text: text, members: members, light: true),
          Text(time, style: body(10, color: P.onGold.withValues(alpha: .55))),
        ]),
      );
}

/// A chat message with any "@Name" (or "@ALL") picked out and highlighted.
class _MentionText extends StatelessWidget {
  final String text;
  final List<PvMember> members;
  final bool light;
  const _MentionText({required this.text, required this.members, required this.light});

  @override
  Widget build(BuildContext context) {
    final base = body(14, height: 1.35, color: light ? P.onGold : P.cream);
    if (!text.contains('@')) return Text(text, style: base);
    final names = ['ALL', ...members.map((m) => m.name)].where((x) => x.isNotEmpty).toList()..sort((a, b) => b.length.compareTo(a.length));
    final re = RegExp('@(${names.map(RegExp.escape).join('|')})(?=\\s|\$)');
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      spans.add(TextSpan(text: '@${m.group(1)}', style: TextStyle(fontWeight: FontWeight.w800, color: light ? const Color(0xFF1D4ED8) : const Color(0xFF7DD3FC))));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return Text.rich(TextSpan(style: base, children: spans));
  }
}

class _MentionSheet extends StatefulWidget {
  final List<PvMember> members;
  final void Function(String name) onPick;
  const _MentionSheet({required this.members, required this.onPick});

  @override
  State<_MentionSheet> createState() => _MentionSheetState();
}

class _MentionSheetState extends State<_MentionSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final shown = widget.members.where((m) => m.name.toLowerCase().contains(_q.trim().toLowerCase())).toList();
    Widget row(Widget pic, String name) => InkWell(
          onTap: () => widget.onPick(name),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [pic, const SizedBox(width: 12), Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600)))]),
          ),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: P.fg(.1), borderRadius: BorderRadius.circular(99)),
          child: Row(children: [
            Icon(LucideIcons.search, size: 16, color: P.cream.withValues(alpha: .5)),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => _q = v),
                style: body(13.5),
                cursorColor: P.gold,
                decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: 'Search nickname', hintStyle: body(13.5, color: P.cream.withValues(alpha: .4))),
              ),
            ),
          ]),
        ),
      ),
      Flexible(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 16), children: [
          row(
            Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF38BDF8)),
                alignment: Alignment.center,
                child: Text('@', style: body(13, weight: FontWeight.w900, color: Colors.white))),
            'ALL',
          ),
          for (final m in shown) row(PvAvatar(name: m.name, url: m.avatarUrl, size: 36), m.name),
          if (shown.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('No one matches that.', textAlign: TextAlign.center, style: body(13, color: P.muted))),
        ]),
      ),
    ]);
  }
}

BoxDecoration _goldCard() => BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.gold.withValues(alpha: .2), Colors.black.withValues(alpha: .4), Colors.black.withValues(alpha: .4)]),
      border: Border.all(color: P.gold.withValues(alpha: .25)),
    );

Widget _cardFoot(List<Widget> kids) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: P.fg(.1)))),
      child: Row(children: kids),
    );

class _GiftCardLine extends StatelessWidget {
  final ({String giftId, int count, String from, String to, int people, bool everyone, bool self, int earned, int charm}) c;
  const _GiftCardLine({required this.c});

  @override
  Widget build(BuildContext context) {
    final g = giftById(c.giftId);
    final to = c.everyone ? 'everyone (${c.people})' : c.self ? 'themselves' : c.to;
    final gold = body(12.5, weight: FontWeight.w800, color: P.gold);
    return Center(
      child: Container(
        width: min(300, MediaQuery.sizeOf(context).width * .92 - 24),
        margin: const EdgeInsets.symmetric(vertical: 8),
        decoration: _goldCard(),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Row(children: [
              Expanded(
                child: Text.rich(TextSpan(style: body(12.5, height: 1.35), children: [
                  TextSpan(text: c.from, style: gold),
                  const TextSpan(text: ' sent '),
                  TextSpan(text: to, style: gold),
                  TextSpan(text: ' ${g?.name ?? 'a gift'} '),
                  TextSpan(text: '×${c.count}', style: display(13, color: P.gold).copyWith(fontStyle: FontStyle.italic)),
                ])),
              ),
              const SizedBox(width: 8),
              g?.imageUrl != null ? MediaArt(url: g!.imageUrl, size: 44) : Icon(LucideIcons.gift, color: P.gold, size: 32),
            ]),
          ),
          _cardFoot([
            Text(c.everyone ? 'Total' : 'Receiver’s', style: body(11.5, color: P.cream.withValues(alpha: .6))),
            const SizedBox(width: 12),
            const RewardArt('COINS', size: 14),
            const SizedBox(width: 4),
            Text('Coins +${pvN(c.earned)}', style: body(11.5, weight: FontWeight.w800, color: P.gold)),
            const SizedBox(width: 12),
            Icon(Icons.favorite, size: 14, color: P.pink),
            const SizedBox(width: 4),
            Text('Charm +${pvN(c.charm)}', style: body(11.5, weight: FontWeight.w800, color: P.pink)),
          ]),
        ]),
      ),
    );
  }
}

const _slotText = {'FRAME': 'Frame', 'BUBBLE': 'Chat bubble', 'ENTRY': 'Entry effect', 'BADGE': 'Badge', 'PROFILE': 'Profile effect'};

class _RewardCardLine extends StatelessWidget {
  final ({String name, String slot, String? mediaUrl, String? mediaFormat, String? expiresAt, String from, int plus}) c;
  const _RewardCardLine({required this.c});

  @override
  Widget build(BuildContext context) {
    final exp = c.expiresAt == null ? null : DateTime.tryParse(c.expiresAt!);
    final days = exp == null ? 0 : max(1, (exp.difference(DateTime.now()).inHours / 24).round());
    final gold = body(12.5, weight: FontWeight.w800, color: P.gold);
    return Center(
      child: GestureDetector(
        onTap: () => pushPage(context, const BagScreen()),
        child: Container(
          width: min(300, MediaQuery.sizeOf(context).width * .92 - 24),
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: _goldCard(),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text.rich(TextSpan(style: body(12.5, height: 1.35), children: [
                      TextSpan(text: c.from, style: gold),
                      const TextSpan(text: ' won '),
                      TextSpan(text: c.name, style: gold),
                      const TextSpan(text: ' from a Family chest'),
                    ])),
                    if (c.plus > 0) Text('+${c.plus} more in the chest', style: body(11.5, color: P.cream.withValues(alpha: .65))),
                  ]),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
                  clipBehavior: Clip.antiAlias,
                  child: c.mediaUrl != null && c.mediaFormat != 'MP3' ? MediaArt(url: c.mediaUrl, type: c.mediaFormat, size: 44) : Icon(LucideIcons.medal, size: 24, color: P.gold),
                ),
              ]),
            ),
            _cardFoot([
              Text(c.slot.isNotEmpty ? (_slotText[c.slot] ?? c.slot) : 'Gift card', style: body(11.5, color: P.cream.withValues(alpha: .6))),
              const SizedBox(width: 12),
              Text(days > 0 ? '$days day${days == 1 ? '' : 's'} left' : 'Permanent', style: body(11.5, weight: FontWeight.w800, color: P.gold)),
              const Spacer(),
              Text(c.slot.isNotEmpty ? 'Wear from Bag →' : 'Send from Bag →', style: body(11.5, color: P.cream.withValues(alpha: .6))),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _WelcomeCardLine extends StatefulWidget {
  final ({String userId, String name, String? avatarUrl}) c;
  final String? me;
  final void Function([String? to]) onGift;
  final void Function(String line) onWelcome;
  final void Function(String uid) onSeeProfile;
  const _WelcomeCardLine({required this.c, required this.me, required this.onGift, required this.onWelcome, required this.onSeeProfile});

  @override
  State<_WelcomeCardLine> createState() => _WelcomeCardLineState();
}

class _WelcomeCardLineState extends State<_WelcomeCardLine> {
  late final String _line = _welcomeLines[Random().nextInt(_welcomeLines.length)];

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    const sky = Color(0xFF7DD3FC);
    return Center(
      child: Container(
        width: min(320, MediaQuery.sizeOf(context).width * .92 - 24),
        margin: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(onTap: () => widget.onSeeProfile(c.userId), child: PvAvatar(name: c.name, url: c.avatarUrl, size: 40)),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.only(topLeft: Radius.circular(4), topRight: Radius.circular(16), bottomLeft: Radius.circular(16), bottomRight: Radius.circular(16)),
                gradient: LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [const Color(0xFF38BDF8).withValues(alpha: .15), Colors.black.withValues(alpha: .4), Colors.black.withValues(alpha: .4)]),
                border: Border.all(color: sky.withValues(alpha: .3)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w800, color: sky)),
                const SizedBox(height: 2),
                Text("Hi everyone, I'm ${c.name}. Nice to meet you!", style: body(13.5, height: 1.35, color: P.cream.withValues(alpha: .9))),
                if (c.userId != widget.me) ...[
                  Container(margin: const EdgeInsets.only(top: 8), height: 1, color: P.fg(.1)),
                  const SizedBox(height: 6),
                  Row(children: [
                    GestureDetector(onTap: () => widget.onWelcome('@${c.name} $_line'), child: Text('Welcome', style: body(12.5, weight: FontWeight.w800, color: sky))),
                    const SizedBox(width: 16),
                    GestureDetector(onTap: () => widget.onGift(c.userId), child: Text('Send a gift', style: body(12.5, weight: FontWeight.w800, color: P.gold))),
                  ]),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _DonationCardLine extends StatelessWidget {
  final ({String name, int amount, int fundsAfter}) c;
  const _DonationCardLine({required this.c});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: min(300, MediaQuery.sizeOf(context).width * .92 - 24),
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: _goldCard(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(children: [
                Icon(LucideIcons.landmark, size: 14, color: P.gold.withValues(alpha: .85)),
                const SizedBox(width: 6),
                Text('DONATE TO THE FAMILY!', style: body(11.5, weight: FontWeight.w800, color: P.gold.withValues(alpha: .85))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Text.rich(TextSpan(style: body(13, height: 1.35, color: P.cream.withValues(alpha: .9)), children: [
                TextSpan(text: c.name, style: body(13, weight: FontWeight.w800, color: P.gold)),
                const TextSpan(text: ' donated '),
                TextSpan(text: pvN(c.amount), style: display(13, color: P.gold)),
                const TextSpan(text: ' Family Fund.'),
              ])),
            ),
            _cardFoot([
              Text('Family Fund', style: body(11.5, color: P.cream.withValues(alpha: .6))),
              const SizedBox(width: 6),
              Text('+${pvN(c.amount)} = ${pvN(c.fundsAfter)}', style: body(11.5, weight: FontWeight.w800, color: P.gold)),
            ]),
          ]),
        ),
      );
}
