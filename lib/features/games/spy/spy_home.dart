/// Spy in the Village (the web's SpyScreen.tsx + SpyHome.tsx): the home screen, or the room you are in (it comes
/// back to your room if you were in one). The home: the evening chaupal, the hanging sign, two mode cards (tap =
/// quick play), Search Room, Create Room and the gold reward for sending word pairs. The Play app sells nothing, so
/// Advanced Rooms are not offered when creating a room.
library;

import 'dart:async';

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/games/gaddar/gaddar_sound.dart';
import 'package:panchayat/features/games/spy/spy_api.dart';
import 'package:panchayat/features/games/spy/spy_art.dart';
import 'package:panchayat/features/games/spy/spy_parts.dart';
import 'package:panchayat/features/games/spy/spy_room.dart';
import 'package:panchayat/features/games/ui/games_hub_screen.dart' show rememberPlayed;

class SpyScreen extends StatefulWidget {
  /// Open this room straight away (from an invite or a room code).
  final String? roomId;
  const SpyScreen({super.key, this.roomId});
  @override
  State<SpyScreen> createState() => _SpyScreenState();
}

class _SpyScreenState extends State<SpyScreen> with AlwaysDark {
  SpyRoom? _room;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    unawaited(rememberPlayed('spy'));
    unawaited(GaddarSound.load());
    unawaited(_check());
  }

  Future<void> _check() async {
    try {
      final want = widget.roomId ?? (await SpyApi.home()).myRoom;
      if (want != null && mounted) {
        SpyRoom? r;
        try {
          r = await SpyApi.view(want);
        } catch (_) {
          if (widget.roomId != null) r = await SpyApi.join(id: widget.roomId);
        }
        if (r != null && mounted) setState(() => _room = r);
      }
    } catch (e) {
      // stay on the home screen
      if (widget.roomId != null && mounted) showToast(context, spyErr(e));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _room;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: kNight,
        resizeToAvoidBottomInset: r != null,
        body: _checking
            ? const Center(child: CircularProgressIndicator(color: Colors.white))
            : r != null
                ? SpyRoomView(key: ValueKey(r.id), initial: r, onLeft: () => setState(() => _room = null))
                : _SpyHome(onEnter: (room) => setState(() => _room = room)),
      ),
    );
  }
}

class _SpyHome extends StatefulWidget {
  final ValueChanged<SpyRoom> onEnter;
  const _SpyHome({required this.onEnter});
  @override
  State<_SpyHome> createState() => _SpyHomeState();
}

class _SpyHomeState extends State<_SpyHome> {
  SpyHome? _home;
  String? _busy;
  Timer? _every;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _every = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _every?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final h = await SpyApi.home();
      if (mounted) setState(() => _home = h);
    } catch (_) {}
  }

  Future<void> _quick(String mode) async {
    setState(() => _busy = mode);
    try {
      final r = await SpyApi.quick(mode);
      if (mounted) widget.onEnter(r);
    } catch (e) {
      if (mounted) showToast(context, spyErr(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _page(Widget page) async {
    final r = await pushSpyPage<SpyRoom>(context, page);
    if (r != null && mounted) widget.onEnter(r);
  }

  Widget _round(IconData icon, VoidCallback onTap, String label) => Semantics(
        label: label,
        button: true,
        child: Press(
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .25), border: Border.all(color: Colors.white.withValues(alpha: .15))),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final h = _home;
    final w = MediaQuery.sizeOf(context).width;
    return Stack(fit: StackFit.expand, children: [
      const ChaupalBackdrop(),
      ListView(padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 8, bottom: 40), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _round(Icons.chevron_left_rounded, () => Navigator.maybePop(context), 'Exit'),
            _round(Icons.menu_book_rounded, () => pushSpyPage<void>(context, const RulesPage()), 'Game rules'),
          ]),
        ),
        const SizedBox(height: 4),
        Center(child: _Swing(child: SpyLogo(width: (w * .86).clamp(0, 340).toDouble()))),
        if (h != null && !h.enabled)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(16)),
            child: Text('The game is closed for a short while. Please come back soon.', textAlign: TextAlign.center, style: spyBody(13, color: Colors.white)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 48, 16, 0),
          child: Column(children: [
            _ModeCard(mode: 'CLASSIC', tone: 'orange', busy: _busy == 'CLASSIC', onTap: () => _quick('CLASSIC')),
            const SizedBox(height: 44),
            _ModeCard(mode: 'WORDLESS', tone: 'sky', busy: _busy == 'WORDLESS', onTap: () => _quick('WORDLESS')),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(
                child: Glossy(
                  height: 74,
                  onTap: () => _page(const _SearchPage()),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.search_rounded, size: 24),
                    const SizedBox(width: 8),
                    Text('Search\nRoom', style: spyFont(19, height: 1.05)),
                  ]),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Glossy(
                  height: 74,
                  onTap: () => _page(const _CreatePage()),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.home_rounded, size: 24),
                    const SizedBox(width: 8),
                    Text('Create\nRoom', style: spyFont(19, height: 1.05)),
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            Press(
              scale: .98,
              onTap: () => pushSpyPage<void>(context, ContributePage(categories: h?.categories ?? const [], reward: h?.reward ?? 0)),
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2F6FE0), Color(0xFF1F52B8)]),
                  border: Border.all(color: const Color(0xFF0D3A8C), width: 3),
                  boxShadow: const [BoxShadow(color: Color(0x4D000000), offset: Offset(0, 4))],
                ),
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0xFF0D3A8C), borderRadius: BorderRadius.circular(99)),
                    child: Row(children: [
                      const Icon(Icons.card_giftcard_rounded, size: 16, color: Color(0xFFFFD34D)),
                      const SizedBox(width: 6),
                      Text('Gold Reward', style: spyBody(13, weight: FontWeight.w800, color: const Color(0xFFFFD34D))),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Contribute word pairs to the game', style: spyBody(13.5, weight: FontWeight.w700, color: Colors.white))),
                  Icon(Icons.chevron_right_rounded, color: Colors.white.withValues(alpha: .7)),
                ]),
              ),
            ),
          ]),
        ),
      ]),
    ]);
  }
}

/// The sign swings in and settles (rotate -4, 2, -1, 0).
class _Swing extends StatelessWidget {
  final Widget child;
  const _Swing({required this.child});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1100),
        builder: (context, v, c) {
          const keys = [-4.0, 2.0, -1.0, 0.0];
          final x = v * 3;
          final i = x.floor().clamp(0, 2);
          final deg = keys[i] + (keys[i + 1] - keys[i]) * (x - i);
          return Opacity(
            opacity: v.clamp(0, 1),
            child: Transform.translate(offset: Offset(0, -30 * (1 - Curves.easeOut.transform(v))), child: Transform.rotate(angle: deg * 3.14159 / 180, alignment: Alignment.topCenter, child: c)),
          );
        },
        child: child,
      );
}

class _ModeCard extends StatelessWidget {
  final String mode, tone;
  final bool busy;
  final VoidCallback onTap;
  const _ModeCard({required this.mode, required this.tone, required this.busy, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final (name, line) = modeInfo[mode]!;
    return Glossy(
      tone: tone,
      height: 112,
      clip: false,
      onTap: busy ? null : onTap,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(left: 4, top: -28 - 4, child: JasoosChacha(pose: mode == 'CLASSIC' ? 'magnifier' : 'question', size: 112)),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.only(left: 124, right: 12, top: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyFont(24, weight: FontWeight.w800, height: 1, shadows: const [Shadow(color: Color(0x59000000), offset: Offset(0, 2))])),
              const SizedBox(height: 6),
              Text(line, maxLines: 2, style: spyBody(12.5, color: Colors.white.withValues(alpha: .9))),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .2), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  busy ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text('▶', style: spyBody(11, color: Colors.white)),
                  const SizedBox(width: 4),
                  Text('Quick play', style: spyBody(11.5, weight: FontWeight.w800, color: Colors.white)),
                ]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/* ---------------- Search Room ---------------- */

class _SearchPage extends StatefulWidget {
  const _SearchPage();
  @override
  State<_SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<_SearchPage> {
  final _q = TextEditingController();
  List<SpyListRoom>? _rooms;
  String? _busy;
  Timer? _debounce, _every;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _every = Timer.periodic(const Duration(seconds: 6), (_) => _load());
    _q.addListener(() {
      setState(() {});
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 300), _load);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _every?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final q = _q.text;
    try {
      final r = await SpyApi.rooms(q);
      if (mounted && q == _q.text) setState(() => _rooms = r);
    } catch (_) {
      if (mounted) setState(() => _rooms ??= const []);
    }
  }

  Future<void> _join({String? id, String? code, String? password}) async {
    setState(() => _busy = id ?? 'code');
    try {
      final r = await SpyApi.join(id: id, code: code, password: password);
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      final m = spyErr(e);
      if (!mounted) return;
      setState(() => _busy = null);
      if (m == 'PASSWORD' && password == null) {
        final pin = await askPin(context);
        if (pin != null && mounted) await _join(id: id, code: code, password: pin);
      } else {
        showToast(context, m == 'PASSWORD' ? 'Wrong password.' : m);
      }
      return;
    }
  }

  Future<void> _byCode() async {
    final code = _q.text.trim().toUpperCase();
    if (code.length < 4 || _busy != null) return;
    await _join(code: code);
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms;
    final canGo = _q.text.trim().length >= 4 && _busy == null;
    return SpyPage(
      title: 'Search Room',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _q,
                maxLength: 30,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _byCode(),
                style: spyBody(15, weight: FontWeight.w400),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'Room ID or name',
                  prefixIcon: const Icon(Icons.search_rounded, color: kMuted),
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: const BorderSide(color: Color(0xFFDFE5EF))),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: const BorderSide(color: kBlue, width: 2)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Opacity(
              opacity: canGo ? 1 : .4,
              child: Press(
                onTap: canGo ? _byCode : null,
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: kBlue, borderRadius: BorderRadius.circular(99)),
                  child: _busy == 'code'
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                      : Text('Go', style: spyBody(15, weight: FontWeight.w700, color: Colors.white)),
                ),
              ),
            ),
          ]),
        ),
        Expanded(
          child: rooms == null
              ? const Align(alignment: Alignment.topCenter, child: spySpinner)
              : rooms.isEmpty
                  ? ListView(padding: const EdgeInsets.only(top: 32), children: [
                      const Center(child: JasoosChacha(pose: 'question', size: 110)),
                      const SizedBox(height: 8),
                      Text('No rooms right now. Create one and call your friends!', textAlign: TextAlign.center, style: spyBody(14, color: const Color(0xFF6A7690))),
                    ])
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: rooms.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _RoomTile(r: rooms[i], busy: _busy == rooms[i].id, onTap: () => _join(id: rooms[i].id)),
                    ),
        ),
      ]),
    );
  }
}

class _RoomTile extends StatelessWidget {
  final SpyListRoom r;
  final bool busy;
  final VoidCallback onTap;
  const _RoomTile({required this.r, required this.busy, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final adv = r.advanced;
    return Press(
      scale: .98,
      onTap: onTap,
      child: Container(
        clipBehavior: Clip.hardEdge,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: adv ? null : Colors.white,
          gradient: adv ? const LinearGradient(colors: [Color(0xFFFFF1EE), Colors.white]) : null,
          border: Border.all(color: adv ? const Color(0xFFFF7A6B) : const Color(0xFFE8EDF5), width: adv ? 2 : 1),
          boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 4)],
        ),
        child: Stack(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Stack(clipBehavior: Clip.none, children: [
                SpyFace(name: r.owner, avatarUrl: r.ownerAvatar, size: 50),
                if (adv) const Positioned(top: -8, left: 17, child: Icon(Icons.workspace_premium_rounded, size: 16, color: Color(0xFFFFD34D))),
              ]),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (r.locked) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.lock_rounded, size: 14, color: Color(0xFFA06A00))),
                    Expanded(
                      child: adv
                          ? ShaderMask(
                              blendMode: BlendMode.srcIn,
                              shaderCallback: (b) => const LinearGradient(colors: [Color(0xFFE0261A), Color(0xFFFF7A12)]).createShader(b),
                              child: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(15, weight: FontWeight.w800, color: Colors.white)),
                            )
                          : Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(15, weight: FontWeight.w800)),
                    ),
                  ]),
                  const SizedBox(height: 2),
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: r.mode == 'WORDLESS' ? const Color(0xFF2F8FE0) : const Color(0xFFFF8A12)),
                      child: Text(modeName(r.mode), style: spyBody(10.5, weight: FontWeight.w700, color: Colors.white)),
                    ),
                    const SizedBox(width: 8),
                    Text('ID ${r.code}', style: spyBody(12, weight: FontWeight.w400, color: const Color(0xFF6A7690))),
                    if (r.levelReq > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: const Color(0xFFEEF1F6)),
                        child: Text('Lv ${r.levelReq}+', style: spyBody(10.5, weight: FontWeight.w700, color: kSoft)),
                      ),
                    ],
                  ]),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Row(children: [const Icon(Icons.people_alt_rounded, size: 16, color: kInk), const SizedBox(width: 4), Text('${r.seated}/${r.size}', style: spyBody(14, weight: FontWeight.w800))]),
                Text(busy ? 'Joining...' : (r.playing ? 'Playing' : 'Waiting'),
                    style: spyBody(11, weight: FontWeight.w700, color: r.playing ? const Color(0xFFC9271C) : const Color(0xFF16713B))),
              ]),
            ]),
          ),
          if (adv)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: const BoxDecoration(
                  borderRadius: BorderRadius.only(bottomLeft: Radius.circular(12)),
                  gradient: LinearGradient(colors: [Color(0xFFFF5A4A), Color(0xFFE0261A)]),
                ),
                child: Text('ADVANCED', style: spyBody(9.5, weight: FontWeight.w900, color: Colors.white).copyWith(letterSpacing: .6)),
              ),
            ),
        ]),
      ),
    );
  }
}

/* ---------------- Create Room ---------------- */

class _CreatePage extends StatefulWidget {
  const _CreatePage();
  @override
  State<_CreatePage> createState() => _CreatePageState();
}

class _CreatePageState extends State<_CreatePage> {
  String _mode = 'CLASSIC';
  int _size = 8;
  final _title = TextEditingController();
  String? _password;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      final r = await SpyApi.create(mode: _mode, size: _size, password: _password, title: _title.text.trim());
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      if (mounted) showToast(context, spyErr(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = SessionScope.read(context).profile?.fullName ?? '';
    return SpyPage(
      title: 'Create Room',
      child: ListView(children: [
        spySection([
          SpyRow(
            label: 'Mode',
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final m in spyModes)
                GestureDetector(
                  onTap: () => setState(() => _mode = m),
                  child: Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: _mode == m ? kBlue : const Color(0xFFDFE5EF), width: 2)),
                    child: Text(modeName(m), style: spyBody(13, weight: FontWeight.w700, color: _mode == m ? kBlue : kMuted)),
                  ),
                ),
            ]),
          ),
          SpyRow(
            label: 'Room name',
            child: SizedBox(
              width: MediaQuery.sizeOf(context).width * .5,
              child: TextField(
                controller: _title,
                maxLength: 30,
                textAlign: TextAlign.right,
                style: spyBody(15, weight: FontWeight.w400, color: kSoft),
                decoration: InputDecoration(
                  counterText: '',
                  border: InputBorder.none,
                  isDense: true,
                  hintText: "${name.isEmpty ? 'My' : name}'s room",
                  hintStyle: spyBody(15, weight: FontWeight.w400, color: const Color(0xFFA8B1C2)),
                ),
              ),
            ),
          ),
          SpyRow(
            label: 'Players',
            value: '$_size persons',
            onTap: () async {
              final n = await pickPlayers(context, _size);
              if (n != null && mounted) setState(() => _size = n);
            },
          ),
          SpyRow(
            label: 'Password',
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (_password != null) Padding(padding: const EdgeInsets.only(right: 8), child: Text(_password!, style: spyBody(14, weight: FontWeight.w400, color: const Color(0xFF6A7690)).copyWith(letterSpacing: 3))),
              SpyToggle(
                on: _password != null,
                onChange: (on) async {
                  if (!on) return setState(() => _password = null);
                  final pin = await askPin(context, title: 'Set a password');
                  if (pin != null && mounted) setState(() => _password = pin);
                },
              ),
            ]),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Text(
            '${_mode == 'CLASSIC' ? 'With $_size players: ${_size >= 7 ? '2 spies' : '1 spy'} with a similar word.' : '1 spy with no word, who must guess yours.'} The game starts when every chair is full and everyone is ready.',
            style: spyBody(12.5, weight: FontWeight.w400, color: kMuted),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Opacity(
            opacity: _busy ? .5 : 1,
            child: Press(
              onTap: _busy ? null : _create,
              child: Container(
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFF2B9CF0),
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: const [BoxShadow(color: Color(0x802B9CF0), blurRadius: 20, offset: Offset(0, 6), spreadRadius: -6)],
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : const Icon(Icons.add_rounded, color: Colors.white),
                  const SizedBox(width: 8),
                  Text('Create', style: spyBody(17, weight: FontWeight.w800, color: Colors.white)),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
