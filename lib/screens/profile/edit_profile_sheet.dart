/// Edit profile (components/profile/EditProfileSheet.tsx): banner and photo (upload / remove), cartoon avatar colours,
/// name, gender, date of birth, name font, bio and favourite games. Every change saves itself a second after you stop
/// (PATCH /api/v1/users/me with only what changed); pictures upload as soon as they're picked.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/client.dart';
import '../../main.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/kit.dart';
import '../chat_screen.dart';

const _bgs = ['#3a2f55', '#7a2f45', '#2f4a63', '#2f5a49', '#7a5a2a', '#5a2f63'];
const _outfits = ['#f4515b', '#e7bc72', '#ff687c', '#8fa8ff', '#6fe0a6', '#fff1d5'];
const _skins = ['#e8b597', '#d39a7c', '#b07a5e', '#9c6a52', '#8d5a44'];
const _genders = [('MALE', 'Male'), ('FEMALE', 'Female'), ('OTHER', 'Other'), ('PREFER_NOT_TO_SAY', 'Prefer not to say')];
const nameFonts = [('default', 'Classic'), ('pacifico', 'Pacifico'), ('dancing', 'Dancing Script'), ('cinzel', 'Royal Cinzel'), ('yatra', 'Yatra'), ('righteous', 'Righteous')];
const _games = [
  ('LUDO', 'Ludo'), ('CHESS', 'Chess'), ('MIC_GRAB', 'Mic Grab'), ('CARROM', 'Carrom'), ('POOL', 'Pool'), //
  ('DRAW_AND_GUESS', 'Draw & Guess'), ('ANTAKSHARI', 'Antakshari'), ('CARD_NIGHT', 'Card Night'),
];
const _bioMax = 150;
const _minAge = 13;

/// A name in someone's chosen name font (lib/app/fonts.ts nameFace).
TextStyle nameFace(String? font, TextStyle base) => switch (font?.toLowerCase()) {
      'pacifico' => GoogleFonts.pacifico(textStyle: base),
      'dancing' => GoogleFonts.dancingScript(textStyle: base),
      'cinzel' => GoogleFonts.cinzelDecorative(textStyle: base),
      'yatra' => GoogleFonts.yatraOne(textStyle: base),
      'righteous' => GoogleFonts.righteous(textStyle: base),
      _ => base,
    };

Color _hex(String s) => Color(int.parse('FF${s.replaceFirst('#', '')}', radix: 16));

Future<void> openEditProfile(BuildContext context) => openSheet<void>(context, title: 'Edit profile', tall: true, builder: (_) => const _Edit());

class _Edit extends StatefulWidget {
  const _Edit();

  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  Map<String, dynamic>? _saved;
  final _name = TextEditingController();
  final _bio = TextEditingController();
  String? _gender, _dob, _font, _bg, _skin, _outfit, _hair, _avatar, _banner;
  List<String> _fav = [];
  String _status = 'idle';
  String? _uploading, _error, _confirmRemove;
  Map<String, String> _fieldErrors = {};
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _name.addListener(_changed);
    _bio.addListener(_changed);
  }

  @override
  void dispose() {
    if (_t?.isActive ?? false) {
      _t!.cancel();
      _save();
    }
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = obj(await Api.instance.call('/api/v1/users/me', auth: true)) ?? {};
      if (!mounted) return;
      setState(() {
        _name.text = str(d['fullName']) ?? '';
        _bio.text = str(d['bio']) ?? '';
        _saved = d;
        _gender = str(d['gender']);
        _dob = str(d['dateOfBirth']);
        if (_dob != null && _dob!.length > 10) _dob = _dob!.substring(0, 10);
        _font = str(d['nameFont'])?.toLowerCase() ?? 'default';
        _bg = str(d['avatarBackground']) ?? _bgs.first;
        _skin = str(d['avatarSkinTone']) ?? _skins.first;
        _outfit = str(d['avatarOutfit']) ?? _outfits.first;
        _hair = str(d['avatarHair']) ?? '0';
        _avatar = httpsUrl(d['avatarUrl']);
        _banner = httpsUrl(d['bannerUrl']);
        _fav = [for (final g in listOf(d['favoriteGames'])) ?str(g)];
      });
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  void _changed() {
    if (_saved == null) return;
    _t?.cancel();
    setState(() => _status = 'pending');
    _t = Timer(const Duration(seconds: 1), _save);
  }

  void _set(VoidCallback f) {
    setState(f);
    _changed();
  }

  String? get _dobError {
    final d = _dob;
    if (d == null || d.isEmpty) return null;
    final t = DateTime.tryParse(d);
    if (t == null || t.isBefore(DateTime(1920))) return 'Check the date';
    if (t.isAfter(DateTime.now())) return 'That date is in the future';
    final now = DateTime.now();
    var age = now.year - t.year;
    if (now.month < t.month || (now.month == t.month && now.day < t.day)) age--;
    return age < _minAge ? 'You need to be $_minAge or older' : null;
  }

  Map<String, dynamic> _patch() {
    final s = _saved ?? const {};
    final p = <String, dynamic>{};
    final name = _name.text.trim(), bio = _bio.text.trim();
    if (name != (str(s['fullName']) ?? '')) p['fullName'] = name;
    if (bio != (str(s['bio']) ?? '')) p['bio'] = bio;
    if (_gender != null && _gender != str(s['gender'])) p['gender'] = _gender;
    if (_dob != null && _dob!.isNotEmpty && !(str(s['dateOfBirth']) ?? '').startsWith(_dob!)) p['dateOfBirth'] = _dob;
    if (_font != (str(s['nameFont'])?.toLowerCase() ?? 'default')) p['nameFont'] = _font;
    final savedFav = [for (final g in listOf(s['favoriteGames'])) ?str(g)];
    if (savedFav.join(',') != _fav.join(',')) p['favoriteGames'] = _fav;
    if (_bg != (str(s['avatarBackground']) ?? _bgs.first)) p['avatarBackground'] = _bg;
    if (_skin != (str(s['avatarSkinTone']) ?? _skins.first)) p['avatarSkinTone'] = _skin;
    if (_outfit != (str(s['avatarOutfit']) ?? _outfits.first)) p['avatarOutfit'] = _outfit;
    if (_hair != (str(s['avatarHair']) ?? '0')) p['avatarHair'] = _hair;
    return p;
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 2 || _bio.text.length > _bioMax || _dobError != null) {
      if (mounted) setState(() => _status = 'idle');
      return;
    }
    final p = _patch();
    if (p.isEmpty) {
      if (mounted) setState(() => _status = 'idle');
      return;
    }
    if (mounted) setState(() => (_status = 'saving', _error = null, _fieldErrors = {}));
    final session = mounted ? SessionScope.read(context) : null;
    try {
      final d = obj(await Api.instance.call('/api/v1/users/me', method: 'PATCH', auth: true, body: p));
      _saved = {...?_saved, ...p, ...?d};
      session?.refresh();
      if (mounted) setState(() => _status = 'saved');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = 'error';
        _error = errText(e);
        if (e is ApiError) _fieldErrors = {for (final MapEntry(:key, :value) in e.fields.entries) key: value};
      });
    }
  }

  Future<void> _pick(String kind) async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: kind == 'avatar' ? 1024 : 1600, imageQuality: 85);
    if (x == null || !mounted) return;
    final bytes = await x.readAsBytes();
    if (bytes.length > (kind == 'avatar' ? 5 : 8) * 1024 * 1024) {
      if (mounted) showToast(context, 'Yeh photo ${kind == 'avatar' ? 5 : 8} MB se badi hai. Chhoti photo chuno.');
      return;
    }
    setState(() => (_uploading = kind, _error = null));
    final label = kind == 'avatar' ? 'Profile photo' : 'Banner';
    try {
      final r = obj(await Api.instance.call('/api/v1/users/me/$kind', method: 'POST', auth: true, forbiddenIsAccess: true, files: [UploadFile('file', bytes, x.name)]));
      final status = str(obj(r?['moderation'])?['status']);
      if (status == 'REJECTED') throw ApiError('Yeh photo community rules ke khilaaf lagti hai, isliye nahi lag sakti.', 422, ApiErrorCode.http);
      final url = httpsUrl(r?[kind == 'avatar' ? 'avatarUrl' : 'bannerUrl']) ?? httpsUrl(obj(r?['data'])?[kind == 'avatar' ? 'avatarUrl' : 'bannerUrl']) ?? httpsUrl(r?['url']);
      if (!mounted) return;
      if (status != 'PENDING' && url != null) setState(() => kind == 'avatar' ? _avatar = url : _banner = url);
      showToast(context, status == 'PENDING' ? '$label check ho rahi hai, approve hote hi dikhegi' : '$label lag gayi ✓');
      SessionScope.read(context).refresh();
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiError && e.message.isNotEmpty ? e.message : '$label abhi upload nahi hui. Phir se try karo.');
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  Future<void> _remove(String kind) async {
    setState(() => (_uploading = kind, _error = null));
    try {
      await Api.instance.call('/api/v1/users/me/$kind', method: 'DELETE', auth: true, forbiddenIsAccess: true);
      if (!mounted) return;
      setState(() => (kind == 'avatar' ? _avatar = null : _banner = null, _confirmRemove = null));
      showToast(context, kind == 'avatar' ? 'Profile photo hata di' : 'Banner hata diya');
      SessionScope.read(context).refresh();
    } catch (e) {
      if (mounted) setState(() => _error = '${kind == 'avatar' ? 'Profile photo' : 'Banner'} abhi hat nahi payi. Phir se try karo.');
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5)));
  Widget _err(String? t) => t == null ? const SizedBox() : Padding(padding: const EdgeInsets.only(top: 4), child: Text(t, style: body(11.5, weight: FontWeight.w600, color: const Color(0xFFFF8A8F))));

  InputDecoration _box({String? hint}) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: P.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: P.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: P.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.gold.withValues(alpha: .5))),
        counterText: '',
      );

  @override
  Widget build(BuildContext context) {
    if (_saved == null) return _error != null ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: body(13, color: P.coral))) : const Padding(padding: EdgeInsets.all(40), child: Spinner());
    final busy = _uploading != null;
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
      Align(
        alignment: Alignment.centerRight,
        child: switch (_status) {
          'saving' || 'pending' => Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: P.cream.withValues(alpha: .6))),
              const SizedBox(width: 4),
              Text(busy ? 'Uploading…' : 'Saving…', style: body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6))),
            ]),
          'saved' => Row(mainAxisSize: MainAxisSize.min, children: [const Icon(LucideIcons.check, size: 14, color: Color(0xFF7DFF9A)), const SizedBox(width: 4), Text('Saved', style: body(11.5, weight: FontWeight.w600, color: const Color(0xFF7DFF9A)))]),
          'error' => Text('Not saved', style: body(11.5, weight: FontWeight.w600, color: const Color(0xFFFF8A8F))),
          _ => const SizedBox(height: 14),
        },
      ),
      const SizedBox(height: 6),
      // Banner + photo
      Stack(clipBehavior: Clip.none, children: [
        GestureDetector(
          onTap: busy ? null : () => _pick('banner'),
          child: AspectRatio(
            aspectRatio: 3,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [P.wine, P.surface2]), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
              child: Stack(fit: StackFit.expand, children: [
                if (_banner != null) Image.network(_banner!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
                if (_uploading == 'banner') const ColoredBox(color: Colors.black45, child: Center(child: CircularProgressIndicator(color: Colors.white))),
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(99)),
                    child: Row(children: [const Icon(LucideIcons.imagePlus, size: 14, color: P.cream), const SizedBox(width: 4), Text(_banner != null ? 'Change banner' : 'Add banner', style: body(11, weight: FontWeight.w600))]),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Positioned(
          left: 16,
          bottom: -40,
          child: GestureDetector(
            onTap: busy ? null : () => _pick('avatar'),
            child: Container(
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.ink2, width: 4)),
              child: Stack(children: [
                _avatar != null ? Avatar(url: _avatar, size: 84) : _Cartoon(bg: _bg!, size: 84),
                if (_uploading == 'avatar') const Positioned.fill(child: ClipOval(child: ColoredBox(color: Colors.black54, child: Center(child: CircularProgressIndicator(color: Colors.white))))),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(color: P.coral, shape: BoxShape.circle, border: Border.all(color: P.ink2, width: 2)),
                    child: const Icon(LucideIcons.camera, size: 14, color: Colors.white),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.only(left: 112, top: 8),
        child: Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
          if (_avatar != null) _SmallChip(icon: LucideIcons.trash2, label: 'Remove photo', onTap: busy ? null : () => setState(() => _confirmRemove = 'avatar')),
          if (_banner != null) _SmallChip(icon: LucideIcons.trash2, label: 'Remove banner', onTap: busy ? null : () => setState(() => _confirmRemove = 'banner')),
        ]),
      ),
      SizedBox(height: _avatar == null && _banner == null ? 40 : 8),
      if (_confirmRemove != null)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFF3A1418), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x4DFF8A8F))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_confirmRemove == 'avatar' ? 'Remove your profile picture? Your cartoon avatar shows instead.' : 'Remove your banner? The default banner shows instead.', style: body(12.5)),
            const SizedBox(height: 8),
            Row(children: [
              _SmallChip(label: busy ? 'Removing…' : 'Remove', danger: true, onTap: busy ? null : () => _remove(_confirmRemove!)),
              const SizedBox(width: 8),
              _SmallChip(label: 'Cancel', onTap: busy ? null : () => setState(() => _confirmRemove = null)),
            ]),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('Tap the picture or banner to choose an image. JPG, PNG or WebP: picture up to 5 MB, banner up to 8 MB. Chunte hi apne aap lag jaati hai, aur baaki sab badlav bhi apne aap save hote hain.', style: body(11, color: P.muted)),
      ),
      const SizedBox(height: 24),
      Text.rich(TextSpan(children: [
        TextSpan(text: 'Cartoon avatar ', style: body(12, weight: FontWeight.w700)),
        TextSpan(text: _avatar != null ? '(shown if you remove your photo)' : '(used when you have no photo)', style: body(12, color: P.muted)),
      ])),
      const SizedBox(height: 12),
      _Swatches(label: 'Background', colors: _bgs, value: _bg, onPick: (c) => _set(() => _bg = c)),
      _Swatches(label: 'Skin tone', colors: _skins, value: _skin, onPick: (c) => _set(() => _skin = c)),
      _Swatches(label: 'Outfit', colors: _outfits, value: _outfit, onPick: (c) => _set(() => _outfit = c)),
      _label('Hair'),
      Row(children: [
        for (final h in ['0', '1', '2', '3'])
          GestureDetector(
            onTap: () => _set(() => _hair = h),
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _hair == h ? P.coral : Colors.transparent, width: 2)),
              child: _Cartoon(bg: _bg!, size: 46, label: '${int.parse(h) + 1}'),
            ),
          ),
      ]),
      const SizedBox(height: 20),
      _label('Display name'),
      TextField(controller: _name, maxLength: 20, style: body(15), decoration: _box()),
      _err(_name.text.trim().length < 2 ? 'At least 2 letters' : _fieldErrors['fullName']),
      const SizedBox(height: 20),
      _label('Gender'),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 3.6,
        children: [
          for (final (id, label) in _genders)
            _Choice(on: _gender == id, onTap: () => _set(() => _gender = id), child: Text(label, style: body(14, weight: FontWeight.w600, color: _gender == id ? P.cream : P.cream.withValues(alpha: .75)))),
        ],
      ),
      _err(_fieldErrors['gender']),
      const SizedBox(height: 20),
      _label('Date of birth'),
      GestureDetector(
        onTap: () async {
          final now = DateTime.now();
          final latest = DateTime(now.year - _minAge, now.month, now.day);
          final cur = DateTime.tryParse(_dob ?? '') ?? DateTime(now.year - 20);
          final d = await showDatePicker(context: context, initialDate: cur.isAfter(latest) ? latest : cur, firstDate: DateTime(1920), lastDate: latest);
          if (d != null) _set(() => _dob = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
        },
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
          child: Row(children: [Expanded(child: Text(_dob ?? 'Pick a date', style: body(15, color: _dob == null ? P.muted : P.cream))), const Icon(LucideIcons.calendar, size: 18, color: P.muted)]),
        ),
      ),
      _err(_dobError ?? _fieldErrors['dateOfBirth']),
      const SizedBox(height: 20),
      _label('Name font'),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.8,
        children: [
          for (final (id, label) in nameFonts)
            _Choice(
              on: _font == id,
              onTap: () => _set(() => _font = id),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(_name.text.trim().isEmpty ? 'Your name' : _name.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: nameFace(id, display(17, weight: FontWeight.w700))),
                Text(label, style: body(10, color: P.muted)),
              ]),
            ),
        ],
      ),
      Padding(padding: const EdgeInsets.only(top: 6), child: Text('From VIP 6 your name also shines gold in this font.', style: body(11, color: P.muted))),
      const SizedBox(height: 20),
      _label('Bio'),
      TextField(controller: _bio, maxLength: _bioMax, minLines: 3, maxLines: 3, style: body(14), decoration: _box()),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [Expanded(child: _err(_fieldErrors['bio'])), Text('${_bio.text.length}/$_bioMax', style: body(11, color: P.muted))]),
      ),
      const SizedBox(height: 20),
      _label('Favorite games (up to 4)'),
      _err(_fieldErrors['favoriteGames']),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (id, label) in _games)
          GestureDetector(
            onTap: () => _set(() {
              if (_fav.contains(id)) {
                _fav = [..._fav]..remove(id);
              } else {
                _fav = [..._fav, id];
                if (_fav.length > 4) _fav = _fav.sublist(_fav.length - 4);
              }
            }),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: _fav.contains(id) ? P.cream : P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (_fav.contains(id)) ...[const Icon(LucideIcons.check, size: 14, color: P.ink), const SizedBox(width: 4)],
                Text(label, style: body(12.5, weight: FontWeight.w600, color: _fav.contains(id) ? P.ink : P.cream.withValues(alpha: .75))),
              ]),
            ),
          ),
      ]),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_error!, textAlign: TextAlign.center, style: body(12.5, weight: FontWeight.w600, color: const Color(0xFFFF8A8F)))),
      const SizedBox(height: 20),
      GoldButton(busy ? 'Uploading…' : _status == 'saving' ? 'Saving…' : 'Done', onPressed: busy ? null : () => Navigator.of(context).pop()),
      const SizedBox(height: 6),
      Text('Sab badlav apne aap save ho jaate hain.', textAlign: TextAlign.center, style: body(11, color: P.muted)),
    ]);
  }
}

class _Cartoon extends StatelessWidget {
  final String bg;
  final double size;
  final String? label;
  const _Cartoon({required this.bg, required this.size, this.label});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: _hex(bg)),
        child: ClipOval(child: Stack(alignment: Alignment.center, children: [Avatar(size: size), if (label != null) Positioned(bottom: 2, child: Text(label!, style: body(10, weight: FontWeight.w800)))])),
      );
}

class _Swatches extends StatelessWidget {
  final String label;
  final List<String> colors;
  final String? value;
  final ValueChanged<String> onPick;
  const _Swatches({required this.label, required this.colors, required this.value, required this.onPick});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5)),
          const SizedBox(height: 8),
          Row(children: [
            for (final c in colors)
              GestureDetector(
                onTap: () => onPick(c),
                child: Container(
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: value?.toLowerCase() == c ? P.cream : Colors.transparent, width: 2)),
                  child: Container(width: 30, height: 30, decoration: BoxDecoration(shape: BoxShape.circle, color: _hex(c))),
                ),
              ),
          ]),
        ]),
      );
}

class _Choice extends StatelessWidget {
  final bool on;
  final VoidCallback onTap;
  final Widget child;
  const _Choice({required this.on, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: on ? P.gold.withValues(alpha: .15) : P.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? P.gold.withValues(alpha: .6) : P.line),
          ),
          child: child,
        ),
      );
}

class _SmallChip extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool danger;
  final VoidCallback? onTap;
  const _SmallChip({this.icon, required this.label, this.danger = false, this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: danger ? const Color(0xFFE2404A) : P.cream.withValues(alpha: .07), borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 12, color: P.cream.withValues(alpha: .8)), const SizedBox(width: 4)],
              Text(label, style: body(11, weight: FontWeight.w600, color: danger ? Colors.white : P.cream.withValues(alpha: .8))),
            ]),
          ),
        ),
      );
}
