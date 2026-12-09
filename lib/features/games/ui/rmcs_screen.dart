/// Raja Mantri Chor Sipahi (the web's components/games/rmcs/RmcsScreen.tsx): an entrance (open a table, join by code,
/// open tables) and the table itself: 4 or 5 chairs round a tilted green table, hidden cards that flip, chat and emotes.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/games/data/rmcs_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/shared/invites/invites.dart' show openChatInviteSheet;
import 'package:panchayat/shared/widgets/net_image.dart';

const _bg = BoxDecoration(
  gradient: RadialGradient(center: Alignment(0, -1), radius: 1.4, colors: [Color(0xFF4B1D6B), Color(0xFF241038), Color(0xFF120A1E)], stops: [0, .5, 1]),
);
const _colors = [Color(0xFFFF5F7E), Color(0xFFFFB02E), Color(0xFF3DDC97), Color(0xFF4DA3FF), Color(0xFFB57CFF)];
const _yellow = Color(0xFFFFE27A);
const _pinkOrange = LinearGradient(colors: [Color(0xFFFF3D8B), Color(0xFFFFB347)]);
const _goldOrange = LinearGradient(colors: [Color(0xFFFFD86B), Color(0xFFFF9A3D)]);
const _violetPink = LinearGradient(colors: [Color(0xFF7C4DFF), Color(0xFFFF3D8B)]);

String _err(Object e) => e is ApiError && e.message.isNotEmpty ? e.message : 'Nahi hua.';

/// Seats go round an oval, the first one at the bottom (you). Left/top as fractions.
Offset _spot(int i, int n) {
  final a = math.pi / 2 + (i / n) * math.pi * 2;
  return Offset(.5 + math.cos(a) * .41, .47 + math.sin(a) * .36);
}

class _Pic extends StatelessWidget {
  final String name;
  final String? url;
  final double size;
  final Color? ring;
  const _Pic({required this.name, this.url, required this.size, this.ring});
  @override
  Widget build(BuildContext context) {
    final letter = Center(child: Text(name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(), style: TextStyle(fontSize: size * .42, fontWeight: FontWeight.w900, color: Colors.white)));
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(colors: [Color(0xFF7C4DFF), Color(0xFFFF3D8B)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: ring != null ? [BoxShadow(color: ring!, spreadRadius: 3), BoxShadow(color: ring!, blurRadius: 18)] : const [BoxShadow(color: Colors.black38, blurRadius: 8)],
      ),
      clipBehavior: Clip.antiAlias,
      child: url == null || url!.isEmpty ? letter : netImage(cacheWidth: 360, mediaSrc(url!) ?? url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => letter),
    );
  }
}

/// A card that flips.
class _Card extends StatelessWidget {
  final String? role;
  final bool up, mine, glow;
  final double size;
  const _Card({this.role, required this.up, this.size = 1, this.mine = false, this.glow = false});
  @override
  Widget build(BuildContext context) {
    final info = role == null ? null : roleInfo[role];
    final w = 44 * size, h = 62 * size;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: up ? 1 : 0),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      builder: (_, v, _) {
        final angle = v.clamp(0.0, 1.0) * math.pi;
        final front = angle > math.pi / 2;
        return Transform.translate(
          offset: Offset(0, -4 * v.clamp(0.0, 1.0)),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 1 / 600)
              ..rotateY(angle),
            child: front
                ? Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationY(math.pi),
                    child: Container(
                      width: w,
                      height: h,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: const LinearGradient(colors: [Colors.white, Color(0xFFFFF3D0)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
                        border: Border.all(color: info?.tone ?? Colors.white, width: 2),
                        boxShadow: glow && info != null ? [BoxShadow(color: info.tone, blurRadius: 18)] : null,
                      ),
                      alignment: Alignment.center,
                      child: info == null
                          ? null
                          : Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(info.icon, style: TextStyle(fontSize: 24 * size, height: 1)),
                              const SizedBox(height: 2),
                              Text(info.name.toUpperCase(), style: TextStyle(fontSize: 8.5 * size, fontWeight: FontWeight.w900, color: const Color(0xFF2A1440))),
                            ]),
                    ),
                  )
                : Container(
                    width: w,
                    height: h,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: const LinearGradient(colors: [Color(0xFFFF3D8B), Color(0xFF7C4DFF), Color(0xFF2D1A6B)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                      border: Border.all(color: Colors.white.withValues(alpha: .6), width: 2),
                      boxShadow: mine ? const [BoxShadow(color: _yellow, blurRadius: 14)] : null,
                    ),
                    alignment: Alignment.center,
                    child: Text('♛', style: TextStyle(fontSize: 20 * size, color: Colors.white)),
                  ),
          ),
        );
      },
    );
  }
}

Widget _round(IconData icon, VoidCallback? onTap, {bool gold = false, double s = 40}) => GestureDetector(
      onTap: onTap,
      child: Container(
        width: s,
        height: s,
        decoration: BoxDecoration(shape: BoxShape.circle, color: gold ? P.gold : Colors.black.withValues(alpha: .4)),
        child: Icon(icon, size: s * .5, color: gold ? P.ink : Colors.white),
      ),
    );

Widget _bigButton(String label, Gradient g, Color shadow, VoidCallback? onTap, {Color text = Colors.white, Widget? lead, double h = 56}) => Opacity(
      opacity: onTap == null ? .55 : 1,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: h,
          alignment: Alignment.center,
          decoration: BoxDecoration(gradient: g, borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: shadow, offset: const Offset(0, 6))]),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (lead != null) ...[lead, const SizedBox(width: 8)],
            Text(label.toUpperCase(), style: display(17, weight: FontWeight.w900, color: text)),
          ]),
        ),
      ),
    );

void _guide(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (c) {
      Widget li(String t) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(t, style: body(14, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .9))));
      return Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .88),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF2B1650), Color(0xFF150A26)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: Colors.white.withValues(alpha: .15)),
        ),
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(c).padding.bottom),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('KAISE KHELTE HAIN 👑', style: display(20, weight: FontWeight.w900, color: _yellow))),
              _round(LucideIcons.x, () => Navigator.pop(c), s: 36),
            ]),
            const SizedBox(height: 12),
            li('🪑 4 ya 5 log table par baithte hain. Chair kam pade to table apne aap bhar jati hai.'),
            li('🃏 Har round me sabko ek chhupa patta milta hai: Raja 👑 1000, Mantri 🧠 800, Sipahi 🛡️ 500, Chor 🦹 0, aur 5 log ho to Prajaa 🧑‍🌾 300.'),
            li('👀 Apna patta sirf tum dekh sakte ho. Patta dabake dekho, kisi ko batana mat!'),
            li('👑 Phir Raja aur Mantri apna patta dikhate hain.'),
            li('🧠 Mantri ko batana hai: Chor kaun? Baaki chhupe logon me se ek ko chuno. Sahi nikla to Mantri ke 800, aur Chor ke 0. Galat nikla to Chor Mantri ke 800 le jata hai!'),
            li('🗣️ Sab mic pe baat karo, chat karo, emotes bhejo. Chor ko bluff karna hai, Mantri ko dimaag lagana hai.'),
            li('🏆 5 round ke baad sabse zyada point wala jeetta hai.'),
            const SizedBox(height: 6),
            _bigButton('Samajh gaya', _goldOrange, Colors.transparent, () => Navigator.pop(c), text: const Color(0xFF3A1D00), h: 48),
          ]),
        ),
      );
    },
  );
}

/* ---------------- entrance ---------------- */

/// The front door from Game Modes: open a table (you get a code), join by code, or join an open table.
class RmcsEntranceScreen extends StatefulWidget {
  const RmcsEntranceScreen({super.key});
  @override
  State<RmcsEntranceScreen> createState() => _RmcsEntranceScreenState();
}

class _RmcsEntranceScreenState extends State<RmcsEntranceScreen> with AlwaysDark {
  final _code = TextEditingController();
  String? _busy;
  List<RmcsOpenTable>? _open;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 6), (_) => _refresh());
    _code.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final l = await rmcsOpenTables();
      if (mounted) setState(() => _open = l);
    } catch (_) {
      if (mounted) setState(() => _open = const []);
    }
  }

  Future<void> _go(String what, Future<RmcsTable> Function() f) async {
    if (_busy != null) return;
    setState(() => _busy = what);
    try {
      final t = await f();
      if (!mounted) return;
      if (t.roomId.isNotEmpty) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RmcsTableScreen(roomKey: rmcsTableKey(t.roomId))));
      }
    } catch (e) {
      if (mounted) showToast(context, _err(e));
      unawaited(_refresh());
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final voice = RoomSession.current.value;
    final spin = const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white));
    return Scaffold(
      backgroundColor: const Color(0xFF120A1E),
      body: Container(
        decoration: _bg,
        child: ListView(padding: EdgeInsets.fromLTRB(0, top + 8, 0, 40), children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              _round(LucideIcons.chevronLeft, () => Navigator.of(context).maybePop()),
              const SizedBox(width: 8),
              Expanded(child: Text('RAJA MANTRI CHOR SIPAHI', maxLines: 1, overflow: TextOverflow.ellipsis, style: display(17, weight: FontWeight.w900, color: Colors.white))),
              _round(LucideIcons.bookOpen, () => _guide(context), gold: true),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(colors: [Color(0xFF7C4DFF), Color(0xFFC2417A), Color(0xFFFF8A3D)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              border: Border.all(color: Colors.white.withValues(alpha: .3)),
              boxShadow: const [BoxShadow(color: Color(0xB37C4DFF), blurRadius: 40, offset: Offset(0, 18), spreadRadius: -14)],
            ),
            child: Column(children: [
              const _Bob(),
              const SizedBox(height: 16),
              Text('RAJA MANTRI CHOR SIPAHI', textAlign: TextAlign.center, style: display(25, weight: FontWeight.w900, color: Colors.white, height: 1)),
              const SizedBox(height: 8),
              Text('Chhupe patte, bluff aur point. Mantri ko Chor pehchanna hai, warna Chor uske 800 le jata hai.',
                  textAlign: TextAlign.center, style: body(13.5, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .95))),
              const SizedBox(height: 12),
              Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                for (final x in const ['Bina voice room', '4 ya 5 chair', 'Chat + emotes'])
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .25))),
                    child: Text(x, style: body(11, weight: FontWeight.w800, color: Colors.white)),
                  ),
              ]),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _bigButton('Naya table kholo', _pinkOrange, const Color(0xFFA3204F), _busy != null ? null : () => _go('create', rmcsCreateTable),
                  lead: _busy == 'create' ? spin : const Icon(LucideIcons.plus, color: Colors.white, size: 20)),
              const SizedBox(height: 10),
              Text('Aapko ek code milega. Dost us code se judenge, ya table ko sabke liye khula rakho.',
                  textAlign: TextAlign.center, style: body(12, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7))),
              if (voice != null) ...[
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RmcsTableScreen(roomKey: voice.room.id))),
                  child: Container(
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .2))),
                    child: Text('🎙️ Apne voice room me khelo (mic ke saath)', style: body(14, weight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(LucideIcons.hash, size: 16, color: P.gold),
                    const SizedBox(width: 6),
                    Text('Code se judo', style: body(14, weight: FontWeight.w800, color: Colors.white)),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _code,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                          LengthLimitingTextInputFormatter(6),
                          TextInputFormatter.withFunction((o, n) => n.copyWith(text: n.text.toUpperCase())),
                        ],
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 18, letterSpacing: 5, color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'jaise K7Q2MX',
                          hintStyle: body(16, color: Colors.white.withValues(alpha: .4)),
                          filled: true,
                          fillColor: Colors.black.withValues(alpha: .3),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Opacity(
                      opacity: _busy != null || _code.text.length < 4 ? .5 : 1,
                      child: GestureDetector(
                        onTap: _busy != null || _code.text.length < 4 ? null : () => _go('join', () => rmcsJoinTable(_code.text)),
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: const Color(0xFF7B5CFF), borderRadius: BorderRadius.circular(12)),
                          child: _busy == 'join' ? spin : Text('Judo', style: body(14, weight: FontWeight.w800, color: Colors.white)),
                        ),
                      ),
                    ),
                  ]),
                ]),
              ),
              const SizedBox(height: 16),
              Row(children: [
                const Icon(LucideIcons.users, size: 20, color: Colors.white),
                const SizedBox(width: 8),
                Text('Khule tables', style: display(18, weight: FontWeight.w900, color: Colors.white)),
              ]),
              const SizedBox(height: 8),
              if (_open == null) _note('Dhoondh rahe hain…'),
              if (_open != null && _open!.isEmpty) _note('Abhi koi khula table nahi hai. Pehle aap kholo!'),
              for (final t in _open ?? const <RmcsOpenTable>[])
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                  child: Row(children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: P.gold.withValues(alpha: .15)),
                      child: const Text('👑', style: TextStyle(fontSize: 20)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${t.host} ka table', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w800, color: Colors.white)),
                        Text('${t.players}/${t.max} baithe', style: body(11.5, color: P.cream.withValues(alpha: .6))),
                      ]),
                    ),
                    GestureDetector(
                      onTap: _busy != null ? null : () => _go(t.id, () => rmcsJoinTableById(t.id)),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                        child: _busy == t.id
                            ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: P.ink))
                            : Text('Judo', style: body(13, weight: FontWeight.w800, color: P.ink)),
                      ),
                    ),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _note(String t) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .2), borderRadius: BorderRadius.circular(18)),
        child: Text(t, textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .6))),
      );
}

/// The crown that bobs on the entrance card.
class _Bob extends StatefulWidget {
  const _Bob();
  @override
  State<_Bob> createState() => _BobState();
}

class _BobState extends State<_Bob> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final s = math.sin(_c.value * math.pi * 2);
          return Transform.translate(offset: Offset(0, -3.5 + 3.5 * math.cos(_c.value * math.pi * 2) * -1), child: Transform.rotate(angle: s * 3 * math.pi / 180, child: child));
        },
        child: Container(
          width: 80,
          height: 80,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .2),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Colors.white.withValues(alpha: .4)),
            boxShadow: const [BoxShadow(color: Color(0x40000000), offset: Offset(0, 12), spreadRadius: -4)],
          ),
          child: const Text('👑', style: TextStyle(fontSize: 46)),
        ),
      );
}

/* ---------------- the table ---------------- */

class RmcsTableScreen extends StatefulWidget {
  /// A voice room's id, or "t:<id>" for a table with no room.
  final String roomKey;

  /// A table to draw without the network (for tests).
  final RmcsTable? preview;
  final String? previewMe;
  const RmcsTableScreen({super.key, required this.roomKey, this.preview, this.previewMe});
  @override
  State<RmcsTableScreen> createState() => _RmcsTableScreenState();
}

class _RmcsTableScreenState extends State<RmcsTableScreen> with AlwaysDark {
  late final String _myId = widget.previewMe ?? SessionScope.read(context).profile?.id ?? '';
  bool get _standalone => isRmcsTableKey(widget.roomKey);
  RmcsTable? _t;
  String _error = '';
  bool _busy = false;
  List<RmcsChat> _chat = [];
  final List<({int id, String from, String e})> _bursts = [];
  bool _peek = false, _talk = false;
  final _draft = TextEditingController();
  final _log = ScrollController();
  double _offset = 0;
  int _burstId = 0;
  String? _prevPhase;
  int? _prevRound;
  VoidCallback? _un;
  Timer? _keep, _clock;

  @override
  void initState() {
    super.initState();
    if (widget.preview != null) {
      _t = widget.preview;
      _chat = widget.preview!.chat;
      return;
    }
    _refresh();
    _un = Realtime.instance.subscribe(rmcsTopic(widget.roomKey), (raw) {
      final o = obj(raw);
      if (o?['k'] == 'ping') {
        _refresh();
        return;
      }
      final c = readRmcsChat(raw);
      if (c == null || !mounted) return;
      if (c.k == 'chat') {
        setState(() => _chat = [..._chat.length > 39 ? _chat.sublist(_chat.length - 39) : _chat, c]);
        _scrollLog();
      } else if (c.e != null) {
        final id = ++_burstId;
        setState(() => _bursts.add((id: id, from: c.from, e: c.e!)));
        Timer(const Duration(milliseconds: 2200), () {
          if (mounted) setState(() => _bursts.removeWhere((b) => b.id == id));
        });
        if (c.from != _myId) HapticFeedback.selectionClick();
      }
    });
    _keep = Timer.periodic(const Duration(seconds: 8), (_) => _refresh());
    _clock = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && (_t?.phase == 'DEAL' || _t?.phase == 'GUESS')) setState(() {});
    });
    RoomSession.current.addListener(_voice);
    _voice();
  }

  RoomSession? _vs;
  void _voice() {
    final s = RoomSession.current.value;
    if (s != _vs) {
      _vs?.removeListener(_rebuild);
      _vs = s;
      _vs?.addListener(_rebuild);
    }
    _rebuild();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _un?.call();
    _keep?.cancel();
    _clock?.cancel();
    RoomSession.current.removeListener(_voice);
    _vs?.removeListener(_rebuild);
    _draft.dispose();
    _log.dispose();
    super.dispose();
  }

  void _scrollLog() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_log.hasClients) _log.jumpTo(_log.position.maxScrollExtent);
      });

  void _apply(RmcsTable x) {
    if (!mounted) return;
    _offset = x.serverTime - DateTime.now().millisecondsSinceEpoch;
    final p = _prevPhase;
    if (p != null && (p != x.phase || _prevRound != x.round)) {
      if (x.phase == 'DEAL') {
        _peek = false;
        HapticFeedback.mediumImpact();
      } else if (x.phase == 'RESULT' || x.phase == 'ENDED') {
        HapticFeedback.heavyImpact();
      } else {
        HapticFeedback.lightImpact();
      }
    }
    _prevPhase = x.phase;
    _prevRound = x.round;
    setState(() {
      _t = x;
      if (x.chat.isNotEmpty && _chat.length <= x.chat.length) _chat = x.chat;
    });
  }

  Future<void> _refresh() async {
    try {
      _apply(await rmcsGet(widget.roomKey));
    } catch (e) {
      if (mounted && _t == null) setState(() => _error = e is ApiError && e.message.isNotEmpty ? e.message : 'Table nahi khula.');
    }
  }

  Future<void> _run(Future<RmcsTable> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _apply(await f());
    } catch (e) {
      if (mounted) showToast(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say() {
    final x = _draft.text.trim();
    final iAmIn = _t?.seats.any((s) => s.id == _myId) == true;
    if (x.isEmpty || !iAmIn) return;
    _draft.clear();
    setState(() {});
    rmcsSay(widget.roomKey, x).catchError((_) => _t!);
  }

  Future<void> _mic() async {
    final s = RoomSession.current.value;
    if (s == null) return;
    if (!s.onSeat) {
      final free = s.state?.seats.indexOf(null) ?? -1;
      if (free < 0) return showToast(context, 'Room me koi chair khali nahi hai.');
      final r = await s.takeSeat(free);
      if (r != null && mounted) showToast(context, r);
      return;
    }
    final r = await s.toggleMic();
    if (r != null && mounted) showToast(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;
    final t = _t;
    if (t == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF120A1E),
        body: Container(
          decoration: _bg,
          child: Stack(children: [
            Positioned(left: 12, top: top + 8, child: _round(LucideIcons.chevronLeft, () => Navigator.of(context).maybePop())),
            Center(
              child: _error.isEmpty
                  ? CircularProgressIndicator(color: P.gold)
                  : Container(
                      margin: const EdgeInsets.all(24),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: P.coral.withValues(alpha: .1), borderRadius: BorderRadius.circular(18)),
                      child: Text(_error, textAlign: TextAlign.center, style: body(13, weight: FontWeight.w700, color: P.coral)),
                    ),
            ),
          ]),
        ),
      );
    }

    final seats = t.seats;
    final meIdx = seats.indexWhere((s) => s.id == _myId);
    final meSeat = meIdx >= 0 ? seats[meIdx] : null;
    final iAmIn = meSeat != null;
    final isHost = t.host == _myId;
    final now = DateTime.now().millisecondsSinceEpoch + _offset;
    final left = math.max(0, ((t.endsAt - now) / 1000).ceil());
    final ordered = meIdx < 0 ? seats : [...seats.sublist(meIdx), ...seats.sublist(0, meIdx)];
    final total = t.phase == 'LOBBY' ? t.size : math.max(t.size, seats.length);
    final myRole = meSeat?.role;
    final amMantri = myRole == 'MANTRI' && t.phase == 'GUESS' && t.picked == null;
    final voice = RoomSession.current.value;
    final speaking = voice?.speaking ?? const <String>{};
    final banner = switch (t.phase) {
      'LOBBY' => iAmIn ? 'Chair pe baithe ho. Start karte hi table bhar jayegi.' : 'Baitho aur khelo!',
      'DEAL' => 'Patte baant diye! Apna patta dekhne ke liye dabao 👇',
      'GUESS' => amMantri ? 'Tum Mantri ho: Chor ko pehchano. Kisi par dabao 👇' : '${seats.where((s) => s.role == 'MANTRI').firstOrNull?.name ?? 'Mantri'} Chor dhoondh raha hai…',
      'RESULT' => t.caught ? 'Chor pakda gaya! 🎉' : 'Chor bach nikla! Mantri ke 800 le gaya 😈',
      'NONE' => 'Baitho aur khelo!',
      _ => 'Game khatam!',
    };

    return Scaffold(
      backgroundColor: const Color(0xFF120A1E),
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: _bg,
        child: Stack(children: [
          Column(children: [
            // header
            Padding(
              padding: EdgeInsets.fromLTRB(12, top + 8, 12, 4),
              child: Row(children: [
                _round(LucideIcons.chevronLeft, () => Navigator.of(context).maybePop()),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('👑 RAJA MANTRI CHOR SIPAHI', maxLines: 1, overflow: TextOverflow.ellipsis, style: display(14.5, weight: FontWeight.w900, color: Colors.white)),
                    Text(t.phase == 'LOBBY' || t.phase == 'NONE' ? '${seats.length}/${t.size} chair bhari' : 'Round ${t.round}/${t.rounds}',
                        style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7))),
                  ]),
                ),
                _round(LucideIcons.bookOpen, () => _guide(context), gold: true),
              ]),
            ),
            // the table
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460, minHeight: 330),
                  child: LayoutBuilder(builder: (_, box) {
                    final w = box.maxWidth, h = box.maxHeight;
                    return Stack(clipBehavior: Clip.none, children: [
                      Positioned(
                        left: 12,
                        right: 12,
                        top: h * .10,
                        bottom: h * .08,
                        child: Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.identity()
                            ..setEntry(3, 2, 1 / 900)
                            ..rotateX(52 * math.pi / 180),
                          child: LayoutBuilder(builder: (_, b) {
                            return Stack(children: [
                              Positioned(
                                left: b.maxWidth * .08,
                                right: b.maxWidth * .08,
                                top: b.maxHeight * .08,
                                bottom: b.maxHeight * .08,
                                child: Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.rectangle,
                                    borderRadius: BorderRadius.all(Radius.elliptical(b.maxWidth, b.maxHeight)),
                                    gradient: const LinearGradient(colors: [Color(0xFF14A05A), Color(0xFF0A5A3A)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                                    border: Border.all(color: const Color(0xFF8A4B1F), width: 10),
                                    boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 50, offset: Offset(0, 30))],
                                  ),
                                ),
                              ),
                              Positioned(
                                left: b.maxWidth * .16,
                                right: b.maxWidth * .16,
                                top: b.maxHeight * .16,
                                bottom: b.maxHeight * .16,
                                child: CustomPaint(painter: _DashedOval()),
                              ),
                            ]);
                          }),
                        ),
                      ),
                      Center(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey('${t.phase}${t.round}'),
                          tween: Tween(begin: .7, end: 1),
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutBack,
                          builder: (_, v, child) => Opacity(opacity: ((v - .7) / .3).clamp(0.0, 1.0), child: Transform.scale(scale: v, child: child)),
                          child: Container(
                            constraints: BoxConstraints(maxWidth: w * .56),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .2))),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(banner, textAlign: TextAlign.center, style: display(13.5, weight: FontWeight.w900, color: Colors.white, height: 1.2)),
                              if (t.phase == 'DEAL' || t.phase == 'GUESS') Text('${left}s', style: display(18, weight: FontWeight.w900, color: _yellow)),
                            ]),
                          ),
                        ),
                      ),
                      for (var i = 0; i < total; i++) _seat(t, i < ordered.length ? ordered[i] : null, _spot(i, total), w, h, amMantri, speaking),
                    ]);
                  }),
                ),
              ),
            ),
            if (iAmIn && myRole != null && (_peek || t.phase == 'RESULT') && t.phase != 'LOBBY')
              Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(color: roleInfo[myRole]!.tone, borderRadius: BorderRadius.circular(99), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 10)]),
                child: Text('${roleInfo[myRole]!.icon} ${roleInfo[myRole]!.line}', textAlign: TextAlign.center, style: body(13, weight: FontWeight.w900, color: Colors.white)),
              ),
            // controls
            Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + bottom),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (t.phase == 'LOBBY' || t.phase == 'NONE') ..._lobby(t, iAmIn, isHost),
                if (t.phase == 'ENDED') _ended(t, isHost),
                if (iAmIn)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(children: [
                      if (voice != null && !_standalone && voice.room.id == widget.roomKey) ...[
                        GestureDetector(
                          onTap: _mic,
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: voice.micOn ? const Color(0xFF2EA44F) : Colors.black.withValues(alpha: .5),
                              border: Border.all(color: Colors.white.withValues(alpha: .2)),
                              boxShadow: voice.micOn ? const [BoxShadow(color: Color(0xFF7DFF9A), blurRadius: 16)] : null,
                            ),
                            child: Icon(voice.micOn ? LucideIcons.mic : LucideIcons.micOff, size: 20, color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: t.emotes.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 4),
                            itemBuilder: (_, i) => GestureDetector(
                              onTap: () => rmcsEmote(widget.roomKey, t.emotes[i]).catchError((_) => t),
                              child: Container(
                                width: 44,
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1), border: Border.all(color: Colors.white.withValues(alpha: .1))),
                                child: Text(t.emotes[i], style: const TextStyle(fontSize: 22)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () {
                          setState(() => _talk = !_talk);
                          _scrollLog();
                        },
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _violetPink),
                          child: const Text('💬', style: TextStyle(fontSize: 20)),
                        ),
                      ),
                    ]),
                  ),
              ]),
            ),
          ]),
          // chat sheet
          AnimatedPositioned(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            left: 0,
            right: 0,
            bottom: _talk ? 0 : -360,
            child: _chatSheet(bottom),
          ),
        ]),
      ),
    );
  }

  List<Widget> _lobby(RmcsTable t, bool iAmIn, bool isHost) {
    final tb = t.table;
    Widget pill(String label, bool on, VoidCallback? onTap, {double? w}) => GestureDetector(
          onTap: onTap,
          child: Container(
            height: w == null ? 32 : 36,
            width: w,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: on ? _violetPink : null,
              color: on ? null : Colors.white.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: Colors.white.withValues(alpha: on ? .4 : .1)),
            ),
            child: Text(label, style: body(w == null ? 12 : 14, weight: FontWeight.w900, color: Colors.white)),
          ),
        );
    return [
      if (tb != null)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(18), border: Border.all(color: P.gold.withValues(alpha: .3))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('TABLE CODE', style: body(10.5, weight: FontWeight.w900, color: P.cream.withValues(alpha: .6), letterSpacing: 1.4)),
            Row(children: [
              Text(tb.code, style: const TextStyle(fontFamily: 'monospace', fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 7, color: _yellow)),
              const Spacer(),
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: tb.code));
                  showToast(context, 'Code ${tb.code} copy ho gaya');
                },
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1)),
                  child: const Icon(LucideIcons.copy, size: 18, color: Colors.white),
                ),
              ),
              const SizedBox(width: 8),
              _round(LucideIcons.share2, () => openChatInviteSheet(context, title: 'Dost ko bulao', kind: 'GAME', code: tb.code, table: 'RMCS'), gold: true),
            ]),
            if (isHost) ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: pill('Sab judein', tb.public, _busy ? null : () => _run(() => rmcsSetPublic(widget.roomKey, true)))),
                const SizedBox(width: 8),
                Expanded(child: pill('Sirf code se', !tb.public, _busy ? null : () => _run(() => rmcsSetPublic(widget.roomKey, false)))),
              ]),
            ],
          ]),
        ),
      if (isHost)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('CHAIRS', style: body(12, weight: FontWeight.w900, color: P.cream.withValues(alpha: .7))),
            for (final n in const [4, 5]) ...[
              const SizedBox(width: 8),
              pill('$n', t.size == n, _busy ? null : () => _run(() => rmcsSize(widget.roomKey, n)), w: 56),
            ],
          ]),
        ),
      if (!iAmIn)
        _bigButton(t.enabled ? '🪑 Chair par baitho' : 'Abhi band hai', _goldOrange, const Color(0xFFA85A12),
            _busy || t.seats.length >= t.size || !t.enabled ? null : () => _run(() => rmcsSit(widget.roomKey)),
            text: const Color(0xFF3A1D00))
      else ...[
        if (isHost)
          _bigButton('▶ Khel shuru', _pinkOrange, const Color(0xFFA3204F), _busy ? null : () => _run(() => rmcsStart(widget.roomKey)))
        else
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(18)),
            child: Text('Host ke start karne ka intezaar…', textAlign: TextAlign.center, style: body(13, weight: FontWeight.w700, color: Colors.white)),
          ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: _busy
              ? null
              : () {
                  if (_standalone) {
                    rmcsStand(widget.roomKey).then((_) {}, onError: (_) {}).whenComplete(() {
                      if (mounted) Navigator.of(context).maybePop();
                    });
                  } else {
                    _run(() => rmcsStand(widget.roomKey));
                  }
                },
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
            child: Text('Chair chhodo', style: body(13, weight: FontWeight.w700, color: Colors.white)),
          ),
        ),
      ],
    ];
  }

  Widget _ended(RmcsTable t, bool isHost) {
    final sorted = [...t.seats]..sort((a, b) => b.score.compareTo(a.score));
    final won = t.winners.contains(_myId);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white.withValues(alpha: .2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('🏆 ${won ? 'Tum jeet gaye!' : '${t.seats.where((s) => t.winners.contains(s.id)).map((s) => s.name).join(', ')} jeete'}',
            textAlign: TextAlign.center, style: display(18, weight: FontWeight.w900, color: _yellow)),
        const SizedBox(height: 8),
        for (var i = 0; i < sorted.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              SizedBox(width: 20, child: Text('${i + 1}', textAlign: TextAlign.center, style: body(13, weight: FontWeight.w900, color: Colors.white))),
              const SizedBox(width: 8),
              _Pic(name: sorted[i].name, url: sorted[i].avatarUrl, size: 28),
              const SizedBox(width: 8),
              Expanded(child: Text(sorted[i].id == _myId ? 'Tum' : sorted[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, weight: FontWeight.w800, color: Colors.white))),
              Text('${sorted[i].score}', style: body(13, weight: FontWeight.w900, color: _yellow)),
            ]),
          ),
        const SizedBox(height: 8),
        Row(children: [
          if (isHost) ...[
            Expanded(child: _bigButton('Phir se khelo', _goldOrange, Colors.transparent, _busy ? null : () => _run(() => rmcsStart(widget.roomKey)), text: const Color(0xFF3A1D00), h: 44)),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: GestureDetector(
              onTap: _busy ? null : () => _run(() => isHost ? rmcsLobby(widget.roomKey) : rmcsStand(widget.roomKey)),
              child: Container(
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                child: Text(isHost ? 'Lobby' : 'Chair chhodo', style: body(14, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _seat(RmcsTable t, RmcsSeat? s, Offset pos, double w, double h, bool amMantri, Set<String> speaking) {
    final Widget child;
    if (s == null) {
      child = Column(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(
          painter: _DashedCircle(),
          child: Container(width: 46, height: 46, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .25)), child: const Text('🪑', style: TextStyle(fontSize: 20))),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .4), borderRadius: BorderRadius.circular(99)),
          child: Text('Khali', style: body(10.5, weight: FontWeight.w700, color: Colors.white70)),
        ),
      ]);
    } else {
      final mine = s.id == _myId;
      final showUp = s.role != null &&
          (t.phase == 'RESULT' || t.phase == 'ENDED' || (t.phase == 'GUESS' && (s.role == 'RAJA' || s.role == 'MANTRI')) || (mine && _peek));
      final clickable = !mine && amMantri && s.role != 'RAJA';
      final hasCards = t.phase == 'DEAL' || t.phase == 'GUESS' || t.phase == 'RESULT';
      final burst = _bursts.where((b) => b.from == s.id).lastOrNull;
      final ring = speaking.contains(s.id)
          ? const Color(0xFF7DFF9A)
          : mine
              ? _yellow
              : clickable
                  ? const Color(0xFFFF4D6D)
                  : null;
      Widget avatar = Stack(clipBehavior: Clip.none, children: [
        _Pic(name: s.name, url: s.avatarUrl, size: mine ? 58 : 50, ring: ring),
        if (t.phase == 'GUESS' && s.role == 'RAJA') const Positioned(right: -8, top: -12, child: Text('👑', style: TextStyle(fontSize: 20))),
        if (t.phase == 'GUESS' && s.role == 'MANTRI') const Positioned(right: -8, top: -12, child: Text('🧠', style: TextStyle(fontSize: 20))),
        if (t.picked == s.id) const Positioned(right: -8, bottom: -4, child: Text('👈', style: TextStyle(fontSize: 20))),
      ]);
      if (clickable) avatar = _Bounce(child: avatar);
      child = Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
        Column(mainAxisSize: MainAxisSize.min, children: [
          GestureDetector(
            onTap: clickable && !_busy
                ? () {
                    HapticFeedback.selectionClick();
                    _run(() => rmcsPick(widget.roomKey, s.id));
                  }
                : null,
            child: avatar,
          ),
          const SizedBox(height: 2),
          Container(
            constraints: const BoxConstraints(maxWidth: 78),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(99)),
            child: Text(mine ? 'Tum' : s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w800, color: Colors.white)),
          ),
          Text('${s.score}', style: body(11, weight: FontWeight.w900, color: _yellow)),
          if (hasCards)
            GestureDetector(
              onTap: mine && t.phase == 'DEAL' ? () => setState(() => _peek = !_peek) : null,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: _Card(role: s.role, up: showUp, size: mine ? 1.05 : .8, mine: mine && !_peek && t.phase == 'DEAL', glow: t.phase == 'RESULT'),
              ),
            ),
          if (mine && t.phase == 'GUESS' && !showUp)
            GestureDetector(
              onTap: () => setState(() => _peek = !_peek),
              child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(_peek ? 'Chhupao' : 'Patta dekho', style: body(10, weight: FontWeight.w700, color: P.cream.withValues(alpha: .7)))),
            ),
        ]),
        if (t.phase == 'RESULT' && s.gain != 0)
          Positioned(
            top: -24,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .7), borderRadius: BorderRadius.circular(99)),
              child: Text('+${s.gain}', style: body(12, weight: FontWeight.w900, color: s.gain > 0 ? const Color(0xFF3DDC97) : const Color(0xFFFF4D6D))),
            ),
          ),
        if (burst != null)
          Positioned(
            top: -32,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(burst.id),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutBack,
              builder: (_, v, _) => Transform.translate(
                offset: Offset(0, -34 * v),
                child: Transform.scale(scale: .4 + 1.1 * v, child: Opacity(opacity: v.clamp(0.0, 1.0), child: Text(burst.e, style: const TextStyle(fontSize: 28)))),
              ),
            ),
          ),
      ]);
    }
    return Positioned(
      key: ValueKey(s?.id ?? 'empty${pos.dx}${pos.dy}'),
      left: w * pos.dx,
      top: h * pos.dy,
      child: FractionalTranslation(translation: const Offset(-.5, -.5), child: child),
    );
  }

  Widget _chatSheet(double bottom) {
    final mineBg = _violetPink;
    return Container(
      constraints: const BoxConstraints(maxHeight: 360),
      padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottom + MediaQuery.of(context).viewInsets.bottom),
      decoration: BoxDecoration(
        color: const Color(0xF21A0F2B),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: Colors.white.withValues(alpha: .15)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text('💬 Chat', style: display(16, weight: FontWeight.w900, color: Colors.white))),
          GestureDetector(
            onTap: () => setState(() => _talk = false),
            child: Container(width: 32, height: 32, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1)), child: const Icon(LucideIcons.x, size: 16, color: Colors.white)),
          ),
        ]),
        const SizedBox(height: 4),
        SizedBox(
          height: 160,
          child: _chat.isEmpty
              ? Padding(padding: const EdgeInsets.only(top: 24), child: Text('Sabko hello bolo 👋', textAlign: TextAlign.center, style: body(12.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .5))))
              : ListView.separated(
                  controller: _log,
                  itemCount: _chat.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final c = _chat[i];
                    final me = c.from == _myId;
                    return Align(
                      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 300),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(gradient: me ? mineBg : null, color: me ? null : Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(18)),
                        child: Text.rich(TextSpan(children: [
                          if (!me) TextSpan(text: '${c.name}  ', style: body(11.5, weight: FontWeight.w900, color: _colors[c.name.length % _colors.length])),
                          TextSpan(text: c.text ?? '', style: body(13, weight: FontWeight.w600, color: Colors.white)),
                        ])),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _draft,
              maxLength: 140,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _say(),
              style: body(14, weight: FontWeight.w600, color: Colors.white),
              decoration: InputDecoration(
                counterText: '',
                hintText: 'Kuch likho…',
                hintStyle: body(14, color: P.cream.withValues(alpha: .4)),
                filled: true,
                fillColor: Colors.white.withValues(alpha: .1),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Opacity(
            opacity: _draft.text.trim().isEmpty ? .4 : 1,
            child: GestureDetector(
              onTap: _draft.text.trim().isEmpty ? null : _say,
              child: Container(width: 44, height: 44, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _goldOrange), child: Icon(LucideIcons.send, size: 20, color: P.ink)),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _Bounce extends StatefulWidget {
  final Widget child;
  const _Bounce({required this.child});
  @override
  State<_Bounce> createState() => _BounceState();
}

class _BounceState extends State<_Bounce> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.translate(offset: Offset(0, -12 * math.sin(_c.value * math.pi).abs()), child: child),
        child: widget.child,
      );
}

class _DashedOval extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: .2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()..addOval(Offset.zero & size);
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 12) {
        canvas.drawPath(m.extractPath(d, d + 6), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DashedCircle extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: .35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()..addOval(Offset.zero & size);
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 8) {
        canvas.drawPath(m.extractPath(d, d + 4), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
