/// Room settings for the owner and admins (components/rooms/RoomSettings.tsx, RoomSettingsScreen): the light page with
/// Title, Cover, Announcement, Tag, Background, Seat access (VIP rooms), Partner Seat, High Quality Mode, Ban Gift
/// Animation, Password, Blocked members and Manage event. Saved on the server (PATCH /api/v1/voice-rooms/{id}/settings,
/// POST /cover for a picture, GET/DELETE /bans), which tells everyone in the room.
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';
import 'package:panchayat/features/voice_rooms/state/room_session.dart';
import 'package:panchayat/features/voice_rooms/state/room_media.dart' show RoomMediaController;
import 'package:panchayat/features/profile/ui/edit_profile_sheet.dart' show nameFonts, nameFace;
import 'package:panchayat/features/authentication/state/session.dart' show SessionScope;
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_backdrop.dart' show roomBackgrounds, roomBackgroundOf;
import 'package:panchayat/features/voice_rooms/ui/widgets/room_cover.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;

const _ink = Color(0xFF1F1D3A);
const _soft = Color(0xFFA5A3BD);
const _page = Color(0xFFF4F3F8);
const _blue = Color(0xFF19C3F0);
const _field = Color(0xFFF7F6FA);
const _fieldLine = Color(0xFFE6E5EC);

const _categories = ['Chai Adda', 'Music', 'Gaming', 'Bollywood', 'Cricket', 'Poetry', 'Study', 'Devotional', 'Movies', 'Comedy'];
const _partner = [('all', 'Enable All', 'Every pair of seats is linked'), ('owner', 'Owner seat only', "Only the owner's partner seat is linked"), ('off', 'Off', 'No linked seats')];
const _seatAccess = [1, 3, 6, 10];
const _covers = [('dusk', 'banyan'), ('rose', 'lanterns'), ('gold', 'temple'), ('night', 'river'), ('monsoon', 'kites'), ('ember', 'huts')];
const _coverLabels = {'dusk': 'Village dusk', 'rose': 'Rose evening', 'gold': 'Golden hour', 'night': 'Moonlit mela', 'monsoon': 'Monsoon ghat', 'ember': 'Ember sky'};

Future<void> openRoomSettings(BuildContext context, RoomSession s, {RoomMediaController? media}) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => RoomSettingsScreen(s: s, media: media)));

/// Room modes (roomMode.ts MODE_LABEL): the server's id, the label, the hint.
const _modes = [('VOICE', 'Normal', 'Voice seats'), ('WATCH', 'YouTube', 'Watch YouTube together'), ('KHARIDARI', 'Kharidari', 'Kharidari auction')];

class RoomSettingsScreen extends StatelessWidget {
  final RoomSession s;
  final RoomMediaController? media;
  const RoomSettingsScreen({super.key, required this.s, this.media});

  Future<void> _save(BuildContext context, Future<String?> f) async {
    final err = await f;
    if (err != null && context.mounted) showToast(context, err);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final room = s.room;
          final st = room.settings;
          final locked = !s.isStaff;
          final announcement = room.announcement ?? '';
          final vip = st['vip'] == true;
          bool on(String k, [bool d = false]) => st[k] is bool ? st[k] as bool : d;
          void pick(Widget Function(BuildContext) sheet) {
            if (!locked) _lightSheet(context, sheet);
          }

          return Scaffold(
            backgroundColor: _page,
            appBar: AppBar(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              elevation: 0,
              centerTitle: true,
              leading: IconButton(icon: const Icon(LucideIcons.chevronLeft, color: _ink, size: 26), onPressed: () => Navigator.pop(context)),
              title: Text('Settings', style: body(18, weight: FontWeight.w700, color: _ink)),
            ),
            body: ListView(
              padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 8),
              children: [
                if (locked)
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0xFFFFF3DC), borderRadius: BorderRadius.circular(12)),
                    child: Text('Only the owner and admins can change these settings.', style: body(12.5, weight: FontWeight.w600, color: const Color(0xFFA3701C))),
                  ),
                _Group([
                  _Row('Title', value: Text(room.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _valueStyle), locked: locked, onTap: () => pick((_) => _TextPicker(title: 'Title', initial: room.name, max: 40, onSave: (v) => v.trim().length >= 2 ? _save(context, s.updateRoom({'name': v.trim()})) : null))),
                  _Row(
                    'Name font',
                    value: Text(nameFonts.firstWhere((f) => f.$1 == (st['nameFont'] ?? 'default'), orElse: () => nameFonts.first).$2, style: nameFace('${st['nameFont'] ?? 'default'}', _valueStyle)),
                    locked: locked,
                    onTap: () => pick((_) => _OptionPicker(
                          title: 'Room name font',
                          value: '${st['nameFont'] ?? 'default'}',
                          options: [for (final (id, label) in nameFonts) (id, room.name, label)],
                          face: (id) => nameFace(id, body(16, weight: FontWeight.w800, color: _ink)),
                          onPick: (f) => _save(context, s.updateSettings({'nameFont': f})),
                        )),
                  ),
                  _Row('Cover', value: ClipOval(child: SizedBox(width: 36, height: 36, child: RoomCover(room))), locked: locked, onTap: () => pick((_) => _CoverPicker(s: s))),
                  _Row('Announcement', value: Text(announcement, maxLines: 1, overflow: TextOverflow.ellipsis, style: _valueStyle), locked: locked, onTap: () => pick((_) => _TextPicker(title: 'Announcement', initial: announcement, max: 120, multiline: true, onSave: (v) => _save(context, s.updateRoom({'announcement': v.trim()}))))),
                  if (media case final m?)
                    _Row(
                      'Mode',
                      value: ListenableBuilder(listenable: m, builder: (_, _) => Text(_modes.firstWhere((x) => x.$1 == m.mode, orElse: () => _modes.first).$2, style: _valueStyle)),
                      locked: locked,
                      onTap: () => pick((_) => _OptionPicker(title: 'Mode', value: m.mode, options: _modes, onPick: (id) => _save(context, m.setMode(id)))),
                    ),
                  _Row('Tag', value: Text(room.category ?? '', style: _valueStyle), locked: locked, onTap: () => pick((_) => _OptionPicker(title: 'Tag', chips: true, value: room.category ?? '', options: [for (final c in _categories) (c, c, null)], onPick: (c) => _save(context, s.updateRoom({'category': c}))))),
                  if (!room.newbie)
                    _Row(
                      'Background',
                      value: Text(roomBackgrounds.firstWhere((b) => b.$1 == roomBackgroundOf(room)).$2, style: _valueStyle),
                      locked: locked,
                      onTap: () => pick((_) => _OptionPicker(
                            title: 'Background',
                            value: roomBackgroundOf(room),
                            options: [for (final b in roomBackgrounds) (b.$1, b.$2, null)],
                            swatch: (id) => SvgPicture.asset('assets/art/backgrounds/$id.svg', fit: BoxFit.cover, alignment: Alignment.topCenter),
                            onPick: (b) => _save(context, s.updateSettings({'background': b})),
                          )),
                    ),
                ]),
                if (vip)
                  _Group([
                    _Row('Seat access', value: Text('VIP ${st['vipSeatLevel'] ?? 1}+ only', style: _valueStyle), locked: locked, onTap: () => pick((_) => _OptionPicker(
                          title: 'Seat access',
                          value: '${st['vipSeatLevel'] ?? 1}',
                          options: [for (final n in _seatAccess) ('$n', 'VIP $n+', n == 1 ? 'Any VIP subscriber can sit' : 'Only VIP $n and above can sit')],
                          onPick: (v) => _save(context, s.updateSettings({'vipSeatLevel': int.parse(v)})),
                        ))),
                  ]),
                _Group([
                  _Row('Partner Seat', value: Text(_partner.firstWhere((p) => p.$1 == (st['partnerSeat'] ?? 'all'), orElse: () => _partner.first).$2, style: _valueStyle), locked: locked, onTap: () => pick((_) => _OptionPicker(
                        title: 'Partner Seat',
                        value: '${st['partnerSeat'] ?? 'all'}',
                        options: _partner,
                        onPick: (v) => _save(context, s.updateSettings({'partnerSeat': v})),
                      ))),
                ]),
                _Group([
                  _SwitchRow('High Quality Mode', on: on('highQuality', true), locked: locked, onChange: (v) => _save(context, s.updateSettings({'highQuality': v}))),
                  _SwitchRow('Ban Text Chatting', on: on('banText'), locked: locked, onChange: (v) => _save(context, s.updateSettings({'banText': v}))),
                  _SwitchRow('No Images', on: on('noImages'), locked: locked, onChange: (v) => _save(context, s.updateSettings({'noImages': v}))),
                  _SwitchRow('Ban Red Packet', on: on('banRedPacket'), locked: locked, onChange: (v) => _save(context, s.updateSettings({'banRedPacket': v}))),
                  _SwitchRow('Ban Gift Animation', hint: 'Gifts only give coins and charm, no animation', on: on('banGiftAnimation'), locked: locked, onChange: (v) => _save(context, s.updateSettings({'banGiftAnimation': v}))),
                ]),
                _Group([
                  _SwitchRow(
                    'Password',
                    hint: room.hasPassword ? 'Locked with a 4-digit password' : null,
                    on: room.hasPassword,
                    locked: locked,
                    onChange: (v) => v ? pick((_) => _PasswordPicker(onSave: (pw) => _save(context, s.updateRoom({'password': pw})))) : _save(context, s.updateRoom({'password': ''})),
                  ),
                ]),
                if (room.newbie) _NewbieExtras(s: s, locked: locked) else if (room.official) _ExtraSeatsToggle(s: s, locked: locked),
                if (!room.newbie) _BackgroundUpload(s: s, locked: locked),
                _BlockedGroup(s: s, locked: locked),
                _Group([
                  _SwitchRow('Manage event', hint: 'Shows an event banner in the room', on: on('event'), locked: locked, onChange: (v) => _save(context, s.updateSettings({'event': v}))),
                ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  child: Text('Ban Text Chatting stops members typing; the owner and admins still can.', style: body(11.5, color: _soft)),
                ),
              ],
            ),
          );
        },
      );
}

final _valueStyle = body(15, weight: FontWeight.w800, color: _soft);

class _Group extends StatelessWidget {
  final List<Widget> children;
  const _Group(this.children);
  @override
  Widget build(BuildContext context) => Container(margin: const EdgeInsets.only(top: 12), color: Colors.white, child: Column(children: children));
}

class _Row extends StatelessWidget {
  final String label;
  final Widget? value;
  final bool locked;
  final VoidCallback onTap;
  const _Row(this.label, {this.value, required this.locked, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: locked ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(children: [
              Text(label, style: body(17, weight: FontWeight.w800, color: _ink)),
              const SizedBox(width: 12),
              Expanded(child: Align(alignment: Alignment.centerRight, child: value ?? const SizedBox.shrink())),
              const SizedBox(width: 8),
              const Icon(LucideIcons.chevronRight, size: 16, color: Color(0xFFC4C2CF)),
            ]),
          ),
        ),
      );
}

class _SwitchRow extends StatelessWidget {
  final String label;
  final String? hint;
  final bool on, locked;
  final ValueChanged<bool> onChange;
  const _SwitchRow(this.label, {this.hint, required this.on, required this.locked, required this.onChange});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 58),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: body(17, weight: FontWeight.w800, color: _ink)),
                if (hint != null) Text(hint!, style: body(11.5, weight: FontWeight.w600, color: _soft)),
              ]),
            ),
            GestureDetector(
              onTap: locked ? null : () => onChange(!on),
              child: Opacity(
                opacity: locked ? .6 : 1,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 52,
                  height: 30,
                  decoration: BoxDecoration(color: on ? _blue : _fieldLine, borderRadius: BorderRadius.circular(99)),
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      width: 24,
                      height: 24,
                      margin: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 3, offset: Offset(0, 1))]),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
}

/* ---------------- light sheets ---------------- */

Future<void> _lightSheet(BuildContext context, Widget Function(BuildContext) builder) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      barrierColor: Colors.black.withValues(alpha: .55),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .8),
          child: SafeArea(top: false, child: builder(ctx)),
        ),
      ),
    );

class _Header extends StatelessWidget {
  final String title;
  const _Header(this.title);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Row(children: [
          Expanded(child: Text(title, style: body(18, weight: FontWeight.w800, color: _ink))),
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(width: 36, height: 36, decoration: const BoxDecoration(color: Color(0xFFF4F3F7), shape: BoxShape.circle), child: const Icon(LucideIcons.x, size: 16, color: _ink)),
          ),
        ]),
      );
}

Widget _bigButton(String label, VoidCallback? onTap) => GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .4 : 1,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(99)),
          child: Text(label, style: body(15, weight: FontWeight.w800, color: Colors.white)),
        ),
      ),
    );

InputDecoration _fieldDeco({String? hint}) => InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: _field,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: _fieldLine)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: _blue)),
    );

class _TextPicker extends StatefulWidget {
  final String title, initial;
  final int max;
  final bool multiline;
  final void Function(String) onSave;
  const _TextPicker({required this.title, required this.initial, required this.max, this.multiline = false, required this.onSave});
  @override
  State<_TextPicker> createState() => _TextPickerState();
}

class _TextPickerState extends State<_TextPicker> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Header(widget.title),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _c,
              autofocus: true,
              maxLength: widget.max,
              minLines: widget.multiline ? 3 : 1,
              maxLines: widget.multiline ? 3 : 1,
              onChanged: (_) => setState(() {}),
              style: body(16, weight: FontWeight.w600, color: _ink),
              cursorColor: _blue,
              decoration: _fieldDeco(),
            ),
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('${_c.text.length}/${widget.max}', textAlign: TextAlign.right, style: body(11, color: _soft))),
            const SizedBox(height: 8),
            _bigButton('Save', () {
              widget.onSave(_c.text);
              Navigator.pop(context);
            }),
          ]),
        ),
      ]);
}

class _OptionPicker extends StatelessWidget {
  final String title, value;
  final List<(String, String, String?)> options;
  final bool chips;
  final Widget Function(String id)? swatch;

  /// The label's own look (the font picker writes the room name in each font).
  final TextStyle Function(String id)? face;
  final void Function(String) onPick;
  const _OptionPicker({required this.title, required this.value, required this.options, required this.onPick, this.chips = false, this.swatch, this.face});

  void _go(BuildContext context, String id) {
    Navigator.pop(context);
    onPick(id);
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Header(title),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: chips
                ? Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final (id, label, _) in options)
                      GestureDetector(
                        onTap: () => _go(context, id),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: id == value ? const Color(0xFFFFE9EA) : const Color(0xFFF4F3F7),
                            borderRadius: BorderRadius.circular(99),
                            border: id == value ? Border.all(color: const Color(0x66F0505C)) : null,
                          ),
                          child: Text(label, style: body(14, weight: FontWeight.w800, color: id == value ? const Color(0xFFF0505C) : const Color(0xFF5B5868))),
                        ),
                      ),
                  ])
                : Column(children: [
                    for (final (i, (id, label, hint)) in options.indexed)
                      InkWell(
                        onTap: () => _go(context, id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(border: i == options.length - 1 ? null : const Border(bottom: BorderSide(color: Color(0xFFF0EFF4)))),
                          child: Row(children: [
                            if (swatch != null) ...[
                              ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 36, height: 36, child: swatch!(id))),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: face?.call(id) ?? body(16, weight: FontWeight.w800, color: _ink)),
                                if (hint != null) Text(hint, style: body(12, weight: FontWeight.w600, color: _soft)),
                              ]),
                            ),
                            if (id == value) const Icon(LucideIcons.check, size: 20, color: _blue),
                          ]),
                        ),
                      ),
                  ]),
          ),
        ),
      ]);
}

class _CoverPicker extends StatefulWidget {
  final RoomSession s;
  const _CoverPicker({required this.s});
  @override
  State<_CoverPicker> createState() => _CoverPickerState();
}

class _CoverPickerState extends State<_CoverPicker> {
  bool _busy = false;

  Future<void> _upload() async {
    XFile? x;
    try {
      x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 480, maxHeight: 480, imageQuality: 80);
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open your photos. Allow photo access in Settings.");
      return;
    }
    if (x == null || !mounted) return;
    setState(() => _busy = true);
    final s = widget.s;
    try {
      final r = await Api.instance.call('/api/v1/voice-rooms/${Uri.encodeComponent(s.room.id)}/cover',
          method: 'POST', auth: true, forbiddenIsAccess: true, timeout: const Duration(seconds: 60), files: [UploadFile('file', await x.readAsBytes(), 'cover.jpg')]);
      final room = readVoiceRoom(r);
      if (room != null) s.applyRoom(room);
      if (!mounted) return;
      if (r is Map && r['checking'] == true) showToast(context, 'Cover photo check ho rahi hai, approve hote hi sabko dikhegi');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't change the cover.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.s.room;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _Header('Cover'),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GestureDetector(
            onTap: _busy ? null : _upload,
            child: Container(
              height: 48,
              decoration: BoxDecoration(color: const Color(0xFFE8F8FD), borderRadius: BorderRadius.circular(16)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(LucideIcons.imagePlus, size: 20, color: Color(0xFF0F9CC4)),
                const SizedBox(width: 8),
                Text(_busy ? 'Uploading…' : 'Upload a picture', style: body(15, weight: FontWeight.w800, color: const Color(0xFF0F9CC4))),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          Text('OR PICK A SCENE', style: body(12, weight: FontWeight.w800, color: _soft, letterSpacing: 1.4)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              for (final (theme, motif) in _covers)
                GestureDetector(
                  onTap: () async {
                    Navigator.pop(context);
                    final err = await widget.s.updateRoom({'coverTheme': theme, 'coverMotif': motif, if (room.coverImageUrl != null) 'removeCoverImage': true});
                    if (err != null && context.mounted) showToast(context, err);
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: room.coverImageUrl == null && room.coverTheme == theme && room.coverMotif == motif ? _blue : Colors.transparent, width: 2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(fit: StackFit.expand, children: [
                        SvgPicture.asset('assets/art/cover-$theme-$motif.svg', fit: BoxFit.cover),
                        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0x80000000)]))),
                        Positioned(left: 8, bottom: 4, child: Text(_coverLabels[theme]!, style: body(10.5, weight: FontWeight.w600, color: Colors.white))),
                      ]),
                    ),
                  ),
                ),
            ],
          ),
        ]),
      ),
    ]);
  }
}

class _PasswordPicker extends StatefulWidget {
  final void Function(String) onSave;
  const _PasswordPicker({required this.onSave});
  @override
  State<_PasswordPicker> createState() => _PasswordPickerState();
}

class _PasswordPickerState extends State<_PasswordPicker> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _Header('Room password'),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Everyone except you will need this 4-digit password to enter.', style: body(13, weight: FontWeight.w600, color: const Color(0xFF8D8A9C))),
            const SizedBox(height: 12),
            TextField(
              controller: _c,
              autofocus: true,
              maxLength: 4,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              onChanged: (v) {
                final d = v.replaceAll(RegExp(r'\D'), '');
                if (d != v) _c.text = d;
                setState(() {});
              },
              style: display(26, color: _ink, letterSpacing: 13),
              cursorColor: _blue,
              decoration: _fieldDeco(hint: '••••'),
            ),
            const SizedBox(height: 12),
            _bigButton(
              'Lock room',
              _c.text.length == 4
                  ? () {
                      widget.onSave(_c.text);
                      Navigator.pop(context);
                    }
                  : null,
            ),
          ]),
        ),
      ]);
}

/* ---------------- blocked members ---------------- */

class _BlockedGroup extends StatefulWidget {
  final RoomSession s;
  final bool locked;
  const _BlockedGroup({required this.s, required this.locked});
  @override
  State<_BlockedGroup> createState() => _BlockedGroupState();
}

class _BlockedGroupState extends State<_BlockedGroup> {
  int? _count;

  @override
  Widget build(BuildContext context) => _Group([
        _Row(
          'Blocked members',
          value: Text(_count == null ? '' : '$_count', style: _valueStyle),
          locked: widget.locked,
          onTap: () => openSheetDark(context, widget.s, (n) {
            if (mounted) setState(() => _count = n);
          }),
        ),
      ]);
}

/// The dark "Blocked members" sheet, like the website's.
void openSheetDark(BuildContext context, RoomSession s, void Function(int) onCount) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF15121B),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .75),
        child: SafeArea(top: false, child: _BlockedList(s: s, onCount: onCount)),
      ),
    );

class _BlockedList extends StatefulWidget {
  final RoomSession s;
  final void Function(int) onCount;
  const _BlockedList({required this.s, required this.onCount});
  @override
  State<_BlockedList> createState() => _BlockedListState();
}

class _BlockedListState extends State<_BlockedList> {
  List<Map<String, dynamic>>? _rows;
  String _busy = '';

  String get _base => '/api/v1/voice-rooms/${Uri.encodeComponent(widget.s.room.id)}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await Api.instance.call('$_base/bans', auth: true, forbiddenIsAccess: true);
      final rows = [
        if (raw is List)
          for (final x in raw)
            if (x is Map && x['userId'] != null) x.cast<String, dynamic>(),
      ];
      if (!mounted) return;
      setState(() => _rows = rows);
      widget.onCount(rows.length);
    } catch (e) {
      if (!mounted) return;
      setState(() => _rows = []);
      showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't load the blocked list.");
    }
  }

  Future<void> _unban(Map<String, dynamic> r) async {
    if (_busy.isNotEmpty) return;
    final id = '${r['userId']}';
    setState(() => _busy = id);
    try {
      await Api.instance.call('$_base/bans/${Uri.encodeComponent(id)}', method: 'DELETE', auth: true, forbiddenIsAccess: true);
      if (!mounted) return;
      setState(() => _rows = [...?_rows?.where((x) => '${x['userId']}' != id)]);
      widget.onCount(_rows!.length);
      showToast(context, '${r['name'] ?? 'Someone'} can join the room again');
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't unban.");
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 8), child: Text('Blocked members', style: display(17))),
      Flexible(
        child: rows == null
            ? Padding(padding: const EdgeInsets.all(32), child: Text('Loading…', textAlign: TextAlign.center, style: body(13, color: P.muted)))
            : rows.isEmpty
                ? Padding(padding: const EdgeInsets.all(32), child: Text('No one is blocked from this room.', textAlign: TextAlign.center, style: body(13, color: P.muted)))
                : ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => Divider(height: 1, color: P.fg(.1)),
                    itemBuilder: (_, i) {
                      final r = rows[i];
                      final id = '${r['userId']}';
                      final until = r['expiresAt'] is String ? DateTime.tryParse(r['expiresAt'] as String)?.toLocal() : null;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(children: [
                          Avatar(url: r['avatarUrl'] is String ? r['avatarUrl'] as String : null, size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${r['name'] ?? 'Someone'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600)),
                              Text(until != null ? 'Kicked until ${TimeOfDay.fromDateTime(until).format(context)}' : 'Banned', style: body(11.5, color: P.cream.withValues(alpha: .55))),
                            ]),
                          ),
                          GestureDetector(
                            onTap: _busy == id ? null : () => _unban(r),
                            child: Opacity(
                              opacity: _busy == id ? .5 : 1,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                                child: Text(_busy == id ? '…' : 'Unban', style: body(12.5, weight: FontWeight.w700, color: P.ink)),
                              ),
                            ),
                          ),
                        ]),
                      );
                    },
                  ),
      ),
    ]);
  }
}

/* --------------------- extra seats and room background --------------------- */

String _err(Object e, String fallback) => e is ApiError && e.message.isNotEmpty ? e.message : fallback;

/// Reads the room again and shows it (after a change the server makes, like extra seats or a background).
Future<void> _reload(RoomSession s) async {
  try {
    s.applyRoom(await getRoomById(s.room.id));
  } catch (_) {}
}

/// Official rooms: just the extra-seats switch.
class _ExtraSeatsToggle extends StatefulWidget {
  final RoomSession s;
  final bool locked;
  const _ExtraSeatsToggle({required this.s, required this.locked});
  @override
  State<_ExtraSeatsToggle> createState() => _ExtraSeatsToggleState();
}

class _ExtraSeatsToggleState extends State<_ExtraSeatsToggle> {
  bool _busy = false;

  Future<void> _change(bool on) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Api.instance.call('/api/v1/newbie/rooms/${Uri.encodeComponent(widget.s.room.id)}/extra-seats', method: 'PUT', auth: true, forbiddenIsAccess: true, body: {'enabled': on});
      await _reload(widget.s);
      if (mounted) showToast(context, on ? (widget.s.room.newbie ? '6 extra welcome seats are open' : '6 extra seats are open') : (widget.s.room.newbie ? 'Extra welcome seats closed' : 'Extra seats closed'));
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't change the extra seats."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Group([
        _SwitchRow(widget.s.room.newbie ? 'Enable Extra Welcome Seats' : 'Enable extra seats', hint: 'Opens 6 more seats below the regular seats', on: widget.s.room.extraSeats, locked: widget.locked || _busy, onChange: _change),
      ]);
}

/// A row with a label, a hint, an Upload button and an optional second button (Remove / Reset).
class _UploadRow extends StatelessWidget {
  final String hint;
  final bool busy, enabled;
  final String busyText;
  final VoidCallback onUpload;
  final String? secondLabel;
  final VoidCallback? onSecond;
  const _UploadRow({required this.hint, required this.busy, required this.enabled, required this.onUpload, this.busyText = 'Uploading…', this.secondLabel, this.onSecond});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 58),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Room background', style: body(17, weight: FontWeight.w800, color: _ink)),
                Text(hint, style: body(11.5, weight: FontWeight.w600, color: _soft)),
              ]),
            ),
            GestureDetector(
              onTap: enabled && !busy ? onUpload : null,
              child: Opacity(
                opacity: enabled && !busy ? 1 : .5,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                  child: Text(busy ? busyText : 'Upload', style: body(12.5, weight: FontWeight.w700, color: P.ink)),
                ),
              ),
            ),
            if (secondLabel != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: busy ? null : onSecond,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: _fieldLine)),
                  child: Text(secondLabel!, style: body(12.5, weight: FontWeight.w600, color: _soft)),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// Any room's own background (picture, GIF, WEBP or MP4 up to 100 MB): owner or admin at level 5+, or an Official PK host.
class _BackgroundUpload extends StatefulWidget {
  final RoomSession s;
  final bool locked;
  const _BackgroundUpload({required this.s, required this.locked});
  @override
  State<_BackgroundUpload> createState() => _BackgroundUploadState();
}

class _BackgroundUploadState extends State<_BackgroundUpload> {
  bool _busy = false;

  Future<void> _upload() async {
    XFile? x;
    try {
      x = await ImagePicker().pickMedia();
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open your photos. Allow photo access in Settings.");
      return;
    }
    if (x == null || !mounted) return;
    if (await x.length() > 100 * 1024 * 1024) return showToast(context, 'The background can be at most 100 MB.');
    setState(() => _busy = true);
    try {
      final r = await Api.instance.call('/api/v1/voice-rooms/${Uri.encodeComponent(widget.s.room.id)}/background',
          method: 'POST', auth: true, forbiddenIsAccess: true, timeout: const Duration(minutes: 10), files: [UploadFile('file', await x.readAsBytes(), x.name)]);
      await _reload(widget.s);
      final st = str(obj(obj(r)?['moderation'])?['status']);
      if (mounted) showToast(context, st != null && st != 'APPROVED' ? 'Background check ho raha hai, approve hote hi sabko dikhega' : 'Room background changed');
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't change the background."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      await Api.instance.call('/api/v1/voice-rooms/${Uri.encodeComponent(widget.s.room.id)}/background', method: 'DELETE', auth: true, forbiddenIsAccess: true);
      await _reload(widget.s);
      if (mounted) showToast(context, 'Background removed');
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't remove the background."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final level = SessionScope.read(context).profile?.level ?? 0;
    final allowed = widget.s.room.officialPk || level >= 5;
    return _Group([
      _UploadRow(
        hint: allowed ? 'Picture, GIF or video (MP4), up to 100 MB' : 'Unlocks at level 5',
        busy: _busy,
        enabled: !widget.locked && allowed,
        onUpload: _upload,
        secondLabel: widget.s.room.newbieBackground != null ? 'Remove' : null,
        onSecond: widget.locked ? null : _remove,
      ),
    ]);
  }
}

/// Newbie Welcome Rooms: the host's own background (picture) or back to the welcome look, and the extra welcome seats.
class _NewbieExtras extends StatefulWidget {
  final RoomSession s;
  final bool locked;
  const _NewbieExtras({required this.s, required this.locked});
  @override
  State<_NewbieExtras> createState() => _NewbieExtrasState();
}

class _NewbieExtrasState extends State<_NewbieExtras> {
  bool _busy = false;
  String get _bg => '/api/v1/newbie/rooms/${Uri.encodeComponent(widget.s.room.id)}/background';

  Future<void> _upload() async {
    XFile? x;
    try {
      x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 768, maxHeight: 1376, imageQuality: 85);
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open your photos. Allow photo access in Settings.");
      return;
    }
    if (x == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await Api.instance.call(_bg, method: 'POST', auth: true, forbiddenIsAccess: true, timeout: const Duration(seconds: 60), files: [UploadFile('file', await x.readAsBytes(), 'background.jpg')]);
      final st = str(obj(obj(r)?['moderation'])?['status']);
      if (st == 'REJECTED') throw ApiError('Yeh photo community rules ke khilaaf lagti hai, isliye nahi lagi.', 422, ApiErrorCode.http);
      await _reload(widget.s);
      if (mounted) showToast(context, st != null && st != 'APPROVED' ? 'Background check ho raha hai, approve hote hi sabko dikhega' : 'Room background changed');
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't change the background."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    setState(() => _busy = true);
    try {
      await Api.instance.call(_bg, method: 'DELETE', auth: true, forbiddenIsAccess: true);
      await _reload(widget.s);
      if (mounted) showToast(context, 'Back to the welcome room background');
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't reset the background."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        _Group([
          _UploadRow(hint: 'Put your own picture behind the room', busy: _busy, busyText: 'Wait…', enabled: !widget.locked, onUpload: _upload, secondLabel: 'Reset', onSecond: widget.locked ? null : _reset),
        ]),
        _ExtraSeatsToggle(s: widget.s, locked: widget.locked),
      ]);
}
