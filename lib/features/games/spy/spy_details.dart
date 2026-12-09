/// Room Details for Spy in the Village (the web's SpyRoomDetails.tsx): the owner, guests (members), visitors, the
/// room's settings and the Advanced Room section (level requirement, background, announcement, admins, donation
/// history). Settings an Advanced Room unlocks show greyed out until it is one. The Play app sells nothing, so
/// buying, renewing or donating to an Advanced Room is not offered here (as the web does in the Play app).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/games/spy/spy_api.dart';
import 'package:panchayat/features/games/spy/spy_art.dart';
import 'package:panchayat/features/games/spy/spy_parts.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

typedef SpyAct = Future<bool> Function(String action, [Map<String, dynamic>? body]);

int _daysLeft(double until) => ((until - DateTime.now().millisecondsSinceEpoch) / 86400000).ceil().clamp(0, 1 << 30);
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _bgName(String? key) => key == 'PHOTO' ? 'My photo' : (spyBackgrounds.where((b) => b.$1 == key).map((b) => b.$2).firstOrNull ?? 'Chaupal Night');

/// Rebuilds when the room changes.
abstract class _Live<T extends StatefulWidget> extends State<T> {
  Listenable get changes;
  @override
  void initState() {
    super.initState();
    changes.addListener(_changed);
  }

  @override
  void dispose() {
    changes.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }
}

Future<T?> _darkSheet<T>(BuildContext context, String title, Widget Function(BuildContext) body) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF101C3D),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 4, margin: const EdgeInsets.only(top: 10), decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)))),
            Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 12), child: Text(title, style: spyFont(18))),
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), child: body(ctx))),
          ]),
        ),
      ),
    );

class SpyDetailsPage extends StatefulWidget {
  final SpyRoom Function() room;
  final Listenable changes;
  final SpyAct act;
  final ValueChanged<SpyRoom> onRoom;
  final Future<void> Function() onExit, onPeople;
  const SpyDetailsPage({super.key, required this.room, required this.changes, required this.act, required this.onRoom, required this.onExit, required this.onPeople});
  @override
  State<SpyDetailsPage> createState() => _SpyDetailsPageState();
}

class _SpyDetailsPageState extends _Live<SpyDetailsPage> {
  @override
  Listenable get changes => widget.changes;
  late final _title = TextEditingController(text: widget.room().title);
  final _titleFocus = FocusNode();
  List<SpyCategory> _cats = const [];
  (String, String?)? _ownerFace;

  @override
  void initState() {
    super.initState();
    _titleFocus.addListener(() {
      if (!_titleFocus.hasFocus) _saveTitle();
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final r = widget.room();
    try {
      final h = await SpyApi.home();
      if (mounted) setState(() => _cats = h.categories);
    } catch (_) {}
    try {
      final list = await SpyApi.people(r.id);
      final o = list.where((p) => p.owner || p.id == r.owner).firstOrNull;
      if (o != null && mounted) setState(() => _ownerFace = (o.name, o.avatarUrl));
    } catch (_) {}
  }

  void _saveTitle() {
    final t = _title.text.trim();
    if (t.isNotEmpty && t != widget.room().title) unawaited(widget.act('settings', {'title': t}));
  }

  void _goEnable() => showToast(context, 'Advanced Rooms are not available here right now.');

  Future<void> _pickCategory() async {
    final r = widget.room();
    final all = [const SpyCategory('VOTE', 'Players vote', '🗳️'), const SpyCategory('RANDOM', 'Random', '🎲'), ..._cats];
    final key = await _darkSheet<String>(
      context,
      'Category',
      (ctx) => GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 3,
        children: [
          for (final c in all)
            Press(
              onTap: () => Navigator.pop(ctx, c.key),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(color: (r.fixedCategory ?? 'VOTE') == c.key ? kBlue : Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
                child: Text('${c.icon} ${c.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(13.5, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
        ],
      ),
    );
    if (key != null) await widget.act('settings', {'category': key});
  }

  Future<void> _pickLevel() async {
    final value = widget.room().advanced?.levelReq ?? 0;
    const levels = [0, 1, 3, 5, 8, 10, 15, 20, 25, 30, 40, 50];
    final n = await _darkSheet<int>(
      context,
      'Level Requirement',
      (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text("People below this level can't enter. The owner, admins and guests always can.", style: spyBody(12.5, weight: FontWeight.w400, color: Colors.white.withValues(alpha: .7))),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.6,
          children: [
            for (final l in levels)
              Press(
                onTap: () => Navigator.pop(ctx, l),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: value == l ? kBlue : Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
                  child: Text(l == 0 ? 'None' : 'Lv $l+', style: spyBody(14, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
          ],
        ),
      ]),
    );
    if (n != null) await widget.act('settings', {'level': n});
  }

  Future<void> _announce() => _darkSheet<void>(context, 'Room announcement', (ctx) => _AnnounceBody(value: widget.room().advanced?.announcement ?? '', onSave: (t) => widget.act('settings', {'announcement': t})));

  @override
  Widget build(BuildContext context) {
    final r = widget.room();
    final owner = r.me.owner;
    final manage = r.me.manage;
    final lobby = r.phase == 'LOBBY';
    final adv = r.advanced;
    final active = adv?.active == true;
    final ownerSeat = r.seats.where((s) => s.id == r.owner).firstOrNull;
    final ownerName = ownerSeat?.name ?? _ownerFace?.$1 ?? 'Owner';
    final ownerAvatar = ownerSeat?.avatarUrl ?? _ownerFace?.$2;
    final catName = r.fixedCategory == null
        ? 'Players vote'
        : r.fixedCategory == 'RANDOM'
            ? 'Random'
            : (_cats.where((c) => c.key == r.fixedCategory).map((c) => c.name).firstOrNull ?? r.fixedCategory!);
    if (!_titleFocus.hasFocus && _title.text != r.title && !owner) _title.text = r.title;
    final grey = const Color(0xFF6A7690);

    Widget? guestBtn;
    if (!owner && r.myGuest != 'GUEST') {
      final pending = r.myGuest == 'PENDING';
      guestBtn = Press(
        onTap: pending
            ? null
            : () async {
                if (await widget.act('guest-apply') && context.mounted) showToast(context, 'Request sent to the owner.');
              },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: pending ? null : const LinearGradient(colors: [kBlue, Color(0xFF3AA0FF)]),
            color: pending ? const Color(0xFFC5CBD6) : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(pending ? LucideIcons.clock : LucideIcons.userPlus, size: 16, color: Colors.white),
            const SizedBox(width: 6),
            Text(pending ? 'Applied' : 'Apply for Guest', style: spyBody(13.5, weight: FontWeight.w800, color: Colors.white)),
          ]),
        ),
      );
    } else if (r.myGuest == 'GUEST') {
      guestBtn = Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: const Color(0xFFE3F8EA), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(LucideIcons.userCheck, size: 16, color: Color(0xFF16713B)),
          const SizedBox(width: 4),
          Text('Guest', style: spyBody(12.5, weight: FontWeight.w800, color: const Color(0xFF16713B))),
        ]),
      );
    }

    return SpyPage(
      title: 'Room Details',
      child: ListView(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom), children: [
        // Owner
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(children: [
            SizedBox(
              width: 58,
              height: 58,
              child: Stack(clipBehavior: Clip.none, children: [
                SpyFace(name: ownerName, avatarUrl: ownerAvatar, size: 58),
                const Positioned(top: -10, left: 19, child: Icon(LucideIcons.crown, size: 20, color: Color(0xFFFFD34D))),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                active
                    ? ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (b) => const LinearGradient(colors: [Color(0xFFE0261A), Color(0xFFFF7A12)]).createShader(b),
                        child: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(17, weight: FontWeight.w800, color: Colors.white)),
                      )
                    : Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(17, weight: FontWeight.w800)),
                Text('Owner · $ownerName', maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(12.5, weight: FontWeight.w400, color: kMuted)),
              ]),
            ),
            ?guestBtn,
          ]),
        ),
        spySection([
          SpyRow(
            icon: const Icon(LucideIcons.users, size: 20, color: kBlue),
            label: 'Guest List',
            value: '${r.guestCount}/${r.limit}',
            badge: manage ? r.waiting : 0,
            onTap: () => pushSpyPage<void>(context, _GuestsPage(room: widget.room, changes: widget.changes, act: widget.act)),
          ),
          SpyRow(icon: const Icon(LucideIcons.users, size: 20, color: kMuted), label: 'Current Visitors', value: '${r.visitors}', onTap: widget.onPeople),
        ]),
        spySection(title: 'Room', [
          SpyRow(
            label: 'Title',
            child: owner
                ? SizedBox(
                    width: MediaQuery.sizeOf(context).width * .55,
                    child: TextField(
                      controller: _title,
                      focusNode: _titleFocus,
                      maxLength: 30,
                      textAlign: TextAlign.right,
                      onSubmitted: (_) => _saveTitle(),
                      style: spyBody(15, weight: FontWeight.w400, color: grey),
                      decoration: const InputDecoration(counterText: '', border: InputBorder.none, isDense: true),
                    ),
                  )
                : null,
            value: owner ? null : r.title,
          ),
          SpyRow(
            label: 'Room ID',
            chevron: false,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: r.code));
              if (context.mounted) showToast(context, 'Room ID copied');
            },
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(r.code, style: spyBody(14.5, weight: FontWeight.w400, color: grey).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(width: 6),
              Icon(LucideIcons.copy, size: 16, color: grey),
            ]),
          ),
          SpyRow(
            label: 'Mode',
            value: manage && lobby ? null : modeName(r.mode),
            child: manage && lobby
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final m in spyModes)
                      GestureDetector(
                        onTap: () => m != r.mode ? widget.act('settings', {'mode': m}) : null,
                        child: Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: r.mode == m ? kBlue : const Color(0xFFDFE5EF), width: 2)),
                          child: Text(modeName(m), style: spyBody(13, weight: FontWeight.w700, color: r.mode == m ? kBlue : kMuted)),
                        ),
                      ),
                  ])
                : null,
          ),
          SpyRow(
            label: 'Players',
            value: '${r.size}',
            onTap: manage && lobby
                ? () async {
                    final n = await pickPlayers(context, r.size);
                    if (n != null) await widget.act('settings', {'size': n});
                  }
                : null,
          ),
          SpyRow(label: 'Category', value: catName, onTap: manage ? _pickCategory : null),
          SpyRow(
            label: 'Password${r.locked && owner && r.password != null ? '  (${r.password})' : ''}',
            value: owner ? null : (r.locked ? 'On' : 'Off'),
            child: owner
                ? SpyToggle(
                    on: r.locked,
                    onChange: (on) async {
                      if (!on) {
                        await widget.act('settings', {'clearPassword': true});
                        return;
                      }
                      final p = await askPin(context, title: 'Set a password');
                      if (p != null) await widget.act('settings', {'password': p});
                    },
                  )
                : null,
          ),
        ]),
        // Advanced
        Container(
          margin: const EdgeInsets.only(top: 12),
          color: Colors.white,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Row(children: [
                const Icon(LucideIcons.crown, size: 20, color: Color(0xFFC98A00)),
                const SizedBox(width: 6),
                Expanded(child: Text('Advanced', style: spyFont(16, color: kInk))),
                if (active && adv != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFFFFF1E0), borderRadius: BorderRadius.circular(99)),
                    child: Text('Active · ${_daysLeft(adv.until)} days left', style: spyBody(12, weight: FontWeight.w800, color: const Color(0xFFC25A06))),
                  )
                else
                  Press(
                    onTap: _goEnable,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xFFE0261A), Color(0xFFFF7A12)])),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(LucideIcons.sparkles, size: 16, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(adv != null ? (owner ? 'Renew' : 'Donate') : 'Go Enable', style: spyBody(13, weight: FontWeight.w800, color: Colors.white)),
                      ]),
                    ),
                  ),
              ]),
            ),
            if (!active)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(adv != null ? 'This Advanced Room ran out. Add time to turn its features back on.' : 'Turn this into an Advanced Room to unlock these.',
                    style: spyBody(12, weight: FontWeight.w400, color: kMuted)),
              ),
            IgnorePointer(
              ignoring: !active,
              child: Opacity(
                opacity: active ? 1 : .45,
                child: Column(children: [
                  SpyRow(
                    icon: Icon(LucideIcons.shield, size: 20, color: grey),
                    label: 'Level Requirement',
                    value: (adv?.levelReq ?? 0) > 0 ? 'Lv ${adv!.levelReq}+' : 'None',
                    onTap: manage ? _pickLevel : null,
                  ),
                  const Divider(height: 1, thickness: 1, color: kLine),
                  SpyRow(
                    icon: Icon(LucideIcons.palette, size: 20, color: grey),
                    label: 'Background',
                    value: _bgName(adv?.background),
                    onTap: owner ? () => pushSpyPage<void>(context, _BackgroundPage(room: widget.room, changes: widget.changes, act: widget.act, onRoom: widget.onRoom)) : null,
                  ),
                  const Divider(height: 1, thickness: 1, color: kLine),
                  SpyRow(icon: Icon(LucideIcons.megaphone, size: 20, color: grey), label: 'Announcement', value: (adv?.announcement ?? '').isNotEmpty ? 'Set' : 'None', onTap: owner ? _announce : null),
                  const Divider(height: 1, thickness: 1, color: kLine),
                  SpyRow(
                    icon: Icon(LucideIcons.shieldCheck, size: 20, color: grey),
                    label: 'Admin',
                    value: '${adv?.admins.length ?? 0}/3',
                    onTap: () => pushSpyPage<void>(context, _GuestsPage(room: widget.room, changes: widget.changes, act: widget.act)),
                  ),
                ]),
              ),
            ),
            if (adv != null) ...[
              const Divider(height: 1, thickness: 1, color: kLine),
              SpyRow(icon: Icon(LucideIcons.clock, size: 20, color: grey), label: owner ? 'Prolong Duration' : 'Donate to this room', value: active ? '${_daysLeft(adv.until)} days' : 'Ran out'),
              const Divider(height: 1, thickness: 1, color: kLine),
              SpyRow(icon: Icon(LucideIcons.sparkles, size: 20, color: grey), label: 'Donation History', onTap: () => pushSpyPage<void>(context, _HistoryPage(roomId: r.id))),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Press(
            onTap: () {
              Navigator.pop(context);
              unawaited(widget.onExit());
            },
            child: Container(
              height: 48,
              decoration: BoxDecoration(color: const Color(0xFFF2483A), borderRadius: BorderRadius.circular(12)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(LucideIcons.logOut, size: 20, color: Colors.white),
                const SizedBox(width: 8),
                Text('Exit', style: spyBody(17, weight: FontWeight.w800, color: Colors.white)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _AnnounceBody extends StatefulWidget {
  final String value;
  final Future<bool> Function(String) onSave;
  const _AnnounceBody({required this.value, required this.onSave});
  @override
  State<_AnnounceBody> createState() => _AnnounceBodyState();
}

class _AnnounceBodyState extends State<_AnnounceBody> {
  late final _t = TextEditingController(text: widget.value);
  bool _busy = false;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  Future<void> _save(String text) async {
    setState(() => _busy = true);
    final ok = await widget.onSave(text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final can = !_busy && _t.text.trim().isNotEmpty && _t.text.trim() != widget.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _t,
        maxLength: 150,
        maxLines: 4,
        minLines: 4,
        onChanged: (_) => setState(() {}),
        style: spyBody(15, weight: FontWeight.w400, color: Colors.white),
        decoration: InputDecoration(
          counterText: '',
          hintText: 'Welcome everyone! Be kind and have fun.',
          hintStyle: spyBody(15, weight: FontWeight.w400, color: Colors.white38),
          filled: true,
          fillColor: Colors.white.withValues(alpha: .1),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: kBlue, width: 2)),
        ),
      ),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: Text('Pinned at the top of the room for everyone.', style: spyBody(11.5, weight: FontWeight.w400, color: Colors.white60))),
        Text('${_t.text.length}/150', style: spyBody(11.5, weight: FontWeight.w400, color: Colors.white60)),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        if (widget.value.isNotEmpty) ...[
          Expanded(
            child: Press(
              onTap: _busy ? null : () => _save(''),
              child: Container(
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                child: Text('Remove', style: spyBody(15, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Opacity(
            opacity: can ? 1 : .4,
            child: Press(
              onTap: can ? () => _save(_t.text.trim()) : null,
              child: Container(
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: kBlue, borderRadius: BorderRadius.circular(99)),
                child: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : Text('Save', style: spyBody(15, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ),
        ),
      ]),
    ]);
  }
}

class _HistoryPage extends StatefulWidget {
  final String roomId;
  const _HistoryPage({required this.roomId});
  @override
  State<_HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<_HistoryPage> {
  List<SpyDonation>? _items;

  @override
  void initState() {
    super.initState();
    SpyApi.donations(widget.roomId).then((d) {
      if (mounted) setState(() => _items = d);
    }).catchError((Object _) {
      if (mounted) setState(() => _items = const []);
    });
  }

  String _label(SpyDonation d) => switch (d.kind) {
        'BUY' => 'Created the room',
        'PROLONG' => 'Added time',
        'STAFF' => 'Gift from Panchayat',
        _ => 'Donated',
      };

  String _date(String at) {
    final d = DateTime.tryParse(at)?.toLocal();
    return d == null ? '' : '${d.day} ${_months[d.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return SpyPage(
      title: 'Donation History',
      child: items == null
          ? const Align(alignment: Alignment.topCenter, child: spySpinner)
          : items.isEmpty
              ? Padding(padding: const EdgeInsets.only(top: 40), child: Text('No donations yet.', textAlign: TextAlign.center, style: spyBody(14, weight: FontWeight.w400, color: kMuted)))
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, thickness: 1, color: kLine),
                  itemBuilder: (_, i) {
                    final d = items[i];
                    final name = d.kind == 'STAFF' ? 'Panchayat' : d.name;
                    return Container(
                      color: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      child: Row(children: [
                        SpyFace(name: name, avatarUrl: d.avatarUrl, size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(15, weight: FontWeight.w700)),
                            Text('${_label(d)} · ${_date(d.at)}', style: spyBody(12, weight: FontWeight.w400, color: kMuted)),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('${d.days > 0 ? '+' : ''}${d.days} days', style: spyBody(14, weight: FontWeight.w800, color: const Color(0xFFC25A06))),
                          if (d.coins > 0) Text('🪙 ${d.coins}', style: spyBody(12, weight: FontWeight.w700, color: const Color(0xFFC98A00))),
                        ]),
                      ]),
                    );
                  },
                ),
    );
  }
}

class _GuestsPage extends StatefulWidget {
  final SpyRoom Function() room;
  final Listenable changes;
  final SpyAct act;
  const _GuestsPage({required this.room, required this.changes, required this.act});
  @override
  State<_GuestsPage> createState() => _GuestsPageState();
}

class _GuestsPageState extends _Live<_GuestsPage> {
  @override
  Listenable get changes => widget.changes;
  ({List<SpyGuest> guests, List<SpyGuest> waiting, int limit})? _data;
  bool _requests = false;
  int _version = -1;

  @override
  void _changed() {
    final v = widget.room().version;
    if (v != _version) {
      _version = v;
      unawaited(_load());
    }
    super._changed();
  }

  @override
  void initState() {
    super.initState();
    _changed();
  }

  Future<void> _load() async {
    try {
      final d = await SpyApi.guests(widget.room().id);
      if (mounted) setState(() => _data = d);
    } catch (_) {
      if (mounted) setState(() => _data ??= (guests: const [], waiting: const [], limit: widget.room().limit));
    }
  }

  Future<void> _do(String action, Map<String, dynamic> body) async {
    await widget.act(action, body);
    await _load();
  }

  Widget _circle(IconData icon, Color bg, Color fg, VoidCallback onTap, String label) => Semantics(
        label: label,
        button: true,
        child: Press(
          onTap: onTap,
          child: Container(width: 36, height: 36, margin: const EdgeInsets.only(left: 8), decoration: BoxDecoration(shape: BoxShape.circle, color: bg), child: Icon(icon, size: 16, color: fg)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = widget.room();
    final manage = r.me.manage;
    final owner = r.me.owner;
    final advOn = r.advanced?.active == true;
    final admins = r.advanced?.admins ?? const <String>[];
    final d = _data;
    final list = d == null ? const <SpyGuest>[] : (_requests ? d.waiting : d.guests);
    return SpyPage(
      title: 'Guest List (${d?.guests.length ?? r.guestCount}/${d?.limit ?? r.limit})',
      child: ListView(children: [
        if (manage)
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(children: [
              for (final (req, label) in const [(false, 'Guests'), (true, 'Requests')])
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: req ? 8 : 0),
                    child: GestureDetector(
                      onTap: () => setState(() => _requests = req),
                      child: Stack(clipBehavior: Clip.none, children: [
                        Container(
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: _requests == req ? kBlue : const Color(0xFFF1F4F9), borderRadius: BorderRadius.circular(99)),
                          child: Text(label, style: spyBody(14, weight: FontWeight.w700, color: _requests == req ? Colors.white : kSoft)),
                        ),
                        if (req && (d?.waiting.length ?? 0) > 0)
                          Positioned(
                            right: -4,
                            top: -4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(color: const Color(0xFFF2483A), borderRadius: BorderRadius.circular(99)),
                              child: Text('${d!.waiting.length}', style: spyBody(11, weight: FontWeight.w900, color: Colors.white)),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        if (advOn && owner && !_requests)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text('Tap the shield to make a guest a room admin (up to 3). Admins can change the mode and players, accept guests, set the level and remove people.',
                style: spyBody(12, weight: FontWeight.w400, color: kMuted)),
          ),
        if (d == null) spySpinner,
        if (d != null && list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Text(_requests ? 'No requests right now.' : 'No guests yet. People can apply from Room Details.',
                textAlign: TextAlign.center, style: spyBody(14, weight: FontWeight.w400, color: kMuted)),
          ),
        if (list.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            color: Colors.white,
            child: Column(children: [
              for (var i = 0; i < list.length; i++) ...[
                if (i > 0) const Divider(height: 1, thickness: 1, color: kLine),
                Builder(builder: (context) {
                  final g = list[i];
                  final isAdmin = admins.contains(g.id);
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: Row(children: [
                      SizedBox(
                        width: 46,
                        height: 46,
                        child: Stack(children: [
                          SpyFace(name: g.name, avatarUrl: g.avatarUrl, size: 46),
                          if (g.here)
                            Positioned(
                              right: -1,
                              bottom: -1,
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(color: const Color(0xFF2FBF68), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                              ),
                            ),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: spyBody(15, weight: FontWeight.w700)),
                          Text(isAdmin ? 'Admin' : (_requests ? 'Wants to join' : 'Guest'), style: spyBody(12, weight: FontWeight.w400, color: kMuted)),
                        ]),
                      ),
                      if (_requests) ...[
                        _circle(LucideIcons.x, const Color(0xFFFFE7E5), const Color(0xFFB3261E), () => _do('guest', {'user': g.id, 'on': false}), 'Decline'),
                        _circle(LucideIcons.check, const Color(0xFFE3F8EA), const Color(0xFF16713B), () => _do('guest', {'user': g.id, 'on': true}), 'Accept'),
                      ] else ...[
                        if (owner && advOn)
                          _circle(LucideIcons.shieldCheck, isAdmin ? kBlue : const Color(0xFFF1F4F9), isAdmin ? Colors.white : const Color(0xFF6A7690),
                              () => _do('admin', {'user': g.id, 'on': !isAdmin}), isAdmin ? 'Remove admin' : 'Make admin'),
                        if (manage && !(isAdmin && !owner))
                          Press(
                            onTap: () => _do('guest', {'user': g.id, 'on': false}),
                            child: Container(
                              margin: const EdgeInsets.only(left: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(color: const Color(0xFFFFE7E5), borderRadius: BorderRadius.circular(99)),
                              child: Text('Remove', style: spyBody(12.5, weight: FontWeight.w700, color: const Color(0xFFB3261E))),
                            ),
                          ),
                      ],
                    ]),
                  );
                }),
              ],
            ]),
          ),
      ]),
    );
  }
}

class _BackgroundPage extends StatefulWidget {
  final SpyRoom Function() room;
  final Listenable changes;
  final SpyAct act;
  final ValueChanged<SpyRoom> onRoom;
  const _BackgroundPage({required this.room, required this.changes, required this.act, required this.onRoom});
  @override
  State<_BackgroundPage> createState() => _BackgroundPageState();
}

class _BackgroundPageState extends _Live<_BackgroundPage> {
  @override
  Listenable get changes => widget.changes;
  bool _busy = false;

  Future<void> _upload() async {
    XFile? f;
    try {
      f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 92, maxWidth: 2000);
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open your photos. Allow photo access in Settings.");
      return;
    }
    if (f == null || !mounted) return;
    final name = f.name.toLowerCase();
    if (!(name.endsWith('.jpg') || name.endsWith('.jpeg') || name.endsWith('.png'))) {
      showToast(context, 'Pick a JPG or PNG photo.');
      return;
    }
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 5 * 1024 * 1024) {
      showToast(context, 'The photo can be up to 5 MB.');
      return;
    }
    setState(() => _busy = true);
    try {
      widget.onRoom(await SpyApi.photo(widget.room().id, bytes, f.name));
      if (mounted) showToast(context, 'Photo sent. It shows after a quick check by our team.');
    } catch (e) {
      if (mounted) showToast(context, spyErr(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _tile(String name, bool selected, VoidCallback onTap, Widget pic, {bool exclusive = false}) => Press(
        scale: .97,
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: 3 / 4,
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: selected ? kBlue : Colors.transparent, width: 3)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: Stack(fit: StackFit.expand, children: [
                ColoredBox(color: kNight, child: pic),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 24, 10, 8),
                    decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xB3000000), Colors.transparent])),
                    child: Text(name, style: spyBody(13, weight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
                if (exclusive)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xFFE0261A), Color(0xFFFF7A12)])),
                      child: Text('EXCLUSIVE', style: spyBody(9.5, weight: FontWeight.w900, color: Colors.white)),
                    ),
                  ),
                if (selected)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(color: kBlue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                      child: const Icon(LucideIcons.check, size: 16, color: Colors.white),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final adv = widget.room().advanced;
    final current = adv?.background ?? 'CHAUPAL';
    final photo = adv?.photoUrl;
    final hasPhoto = photo != null && photo.isNotEmpty;
    return SpyPage(
      title: 'Background',
      child: ListView(padding: const EdgeInsets.all(16), children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 3 / 4,
          children: [
            for (final (key, name) in spyBackgrounds)
              _tile(name, current == key, () => key != current ? widget.act('settings', {'background': key}) : null, BackdropSwatch(theme: key), exclusive: key != 'CHAUPAL'),
            _tile(
              hasPhoto ? 'My photo' : 'Upload photo',
              current == 'PHOTO',
              () => hasPhoto ? (current != 'PHOTO' ? widget.act('settings', {'background': 'PHOTO'}) : null) : _upload(),
              hasPhoto
                  ? BackdropSwatch(theme: 'PHOTO', photoUrl: photo)
                  : ColoredBox(
                      color: const Color(0xFFEEF2F8),
                      child: Center(
                        child: _busy
                            ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF6A7690)))
                            : const Icon(LucideIcons.imagePlus, size: 32, color: Color(0xFF6A7690)),
                      ),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if ((adv?.photoPending ?? '').isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFFF6E0), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFFFD98A))),
            child: Row(children: [
              ClipRRect(borderRadius: BorderRadius.circular(8), child: netImage(adv!.photoPending!, width: 40, height: 56, fit: BoxFit.cover, cacheWidth: 120)),
              const SizedBox(width: 12),
              Expanded(child: Text('Your new photo is waiting for approval.', style: spyBody(13, color: const Color(0xFF8A5A00)))),
            ]),
          ),
        const SizedBox(height: 12),
        Opacity(
          opacity: _busy ? .5 : 1,
          child: Press(
            onTap: _busy ? null : _upload,
            child: Container(
              height: 48,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFF9CC8FF), width: 2)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: kBlue)) : const Icon(LucideIcons.camera, size: 20, color: kBlue),
                const SizedBox(width: 8),
                Text(hasPhoto ? 'Change my photo' : 'Upload my own photo', style: spyBody(15, weight: FontWeight.w700, color: kBlue)),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text('JPG or PNG, up to 5 MB. Photos are checked before everyone can see them.', textAlign: TextAlign.center, style: spyBody(11.5, weight: FontWeight.w400, color: kMuted)),
      ]),
    );
  }
}
