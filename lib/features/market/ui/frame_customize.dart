/// Your own name frame from the Bag (RoyalPack.tsx FrameCustomizeSheet): change the name on its plate and its font,
/// with a live preview on its own and on a seat. Rooms read the name and font from the server, so it shows everywhere.
library;

import 'package:flutter/material.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/features/profile/ui/edit_profile_sheet.dart' show nameFonts;
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/name_face.dart';

const plateMax = 14;

Future<bool?> openFrameCustomize(BuildContext context, BagReward reward) =>
    openSheet<bool>(context, title: 'Customize your frame', tall: true, builder: (_) => _FrameCustomize(reward: reward));

class _FrameCustomize extends StatefulWidget {
  final BagReward reward;
  const _FrameCustomize({required this.reward});

  @override
  State<_FrameCustomize> createState() => _FrameCustomizeState();
}

class _FrameCustomizeState extends State<_FrameCustomize> {
  late final _name = TextEditingController(text: widget.reward.plateName ?? '');
  late String _font = widget.reward.plateFont ?? 'default';
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  FxPiece? _frame(String name) {
    final f = widget.reward.frameFit, url = widget.reward.mediaUrl;
    if (f == null || url == null) return null;
    double n(String k, double d) => numOf(f[k])?.toDouble() ?? d;
    Color c(String k, Color d) {
      final h = (str(f[k]) ?? '').replaceAll('#', '');
      final v = h.length == 6 ? int.tryParse(h, radix: 16) : null;
      return v == null ? d : Color(0xFF000000 | v);
    }

    return FxPiece(
      url,
      layoutFor(1).copyWith(
        frameScale: n('scale', 1.4),
        frameY: n('y', .56),
        frameSize: n('size', 1.45),
        plate: NamePlate(
          name: name,
          font: _font,
          x: n('plateX', 21),
          y: n('plateY', 74),
          w: n('plateW', 58),
          h: n('plateH', 17),
          color: c('color', const Color(0xFFFFE9A8)),
          stroke: c('stroke', const Color(0xFF0A2A80)),
        ),
      ),
    );
  }

  Widget _avatar(FxPiece frame, double box, String? avatar) {
    final fit = frameFit(frame.layout, box);
    return Padding(
      padding: EdgeInsets.only(bottom: fit.drop),
      child: SizedBox(width: box, height: box, child: OverflowBox(minWidth: 0, minHeight: 0, maxWidth: double.infinity, maxHeight: double.infinity, child: VipFrame(frame: frame, size: fit.avatar, child: Avatar(url: avatar, size: fit.avatar)))),
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (_busy || name.characters.isEmpty) return;
    setState(() => _busy = true);
    try {
      await customizeFrame(widget.reward.id, name, _font);
      if (!mounted) return;
      showToast(context, 'Your frame is updated');
      SessionScope.read(context).refresh();
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't save. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = SessionScope.read(context).profile;
    final typed = _name.text.trim();
    final shown = typed.isEmpty ? 'Your name' : typed;
    final frame = _frame(shown);
    if (frame == null) return Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), child: Text("This frame can't be previewed.", style: body(13, color: P.muted)));
    Widget empty(String label) => Column(children: [
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .07), border: Border.all(color: const Color(0x99B9A3FF))),
            child: Text('+', style: body(18, color: const Color(0xFFD8CFFF))),
          ),
          const SizedBox(height: 4),
          Text(label, style: body(10, color: P.cream.withValues(alpha: .4))),
        ]);
    const purple = RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [Color(0xFF4B1F86), Color(0xFF26113F), Color(0xFF140A22)], stops: [0, .5, 1]);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.only(top: 36, bottom: 12),
          decoration: BoxDecoration(gradient: purple, borderRadius: BorderRadius.circular(24), border: Border.all(color: P.gold.withValues(alpha: .4))),
          child: Center(child: _avatar(frame, 118, me?.avatarUrl)),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [Color(0xFF3A1D6E), Color(0xFF1B0F33), Color(0xFF0F0A1C)], stops: [0, .55, 1]),
            border: Border.all(color: const Color(0x40B9A3FF)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ON A SEAT IN A ROOM', style: body(10, weight: FontWeight.w700, color: const Color(0xB3CBB8FF), letterSpacing: 1.4)),
            const SizedBox(height: 24),
            Row(mainAxisAlignment: MainAxisAlignment.spaceAround, crossAxisAlignment: CrossAxisAlignment.start, children: [
              empty('Seat 1'),
              Column(children: [
                _avatar(frame, 58, me?.avatarUrl),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 90),
                  child: Text(me?.fullName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w600, color: P.cream)),
                ),
              ]),
              empty('Seat 3'),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('Name on your frame', style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7)))),
          Text('${typed.characters.length}/$plateMax', style: body(12, color: P.cream.withValues(alpha: .45))),
        ]),
        const SizedBox(height: 4),
        TextField(
          controller: _name,
          textAlign: TextAlign.center,
          style: display(17, weight: FontWeight.w800),
          onChanged: (v) {
            final clean = v.replaceAll(RegExp(r'[\r\n\t]'), '');
            final cut = clean.characters.take(plateMax).toString();
            if (cut != v) _name.value = TextEditingValue(text: cut, selection: TextSelection.collapsed(offset: cut.length));
            setState(() {});
          },
          decoration: InputDecoration(
            filled: true,
            fillColor: P.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.gold.withValues(alpha: .4))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.gold)),
          ),
        ),
        const SizedBox(height: 16),
        Text('Font for your name', style: body(12, weight: FontWeight.w600, color: P.cream.withValues(alpha: .7))),
        const SizedBox(height: 6),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.6,
          children: [
            for (final (id, label) in nameFonts)
              GestureDetector(
                onTap: () => setState(() => _font = id),
                child: Container(
                  decoration: BoxDecoration(
                    color: _font == id ? P.gold.withValues(alpha: .15) : P.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _font == id ? P.gold : P.line),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(shown, maxLines: 1, overflow: TextOverflow.ellipsis, style: nameFace(id, body(16, weight: FontWeight.w700, color: P.cream))),
                    Text(label, style: body(11, color: P.muted)),
                  ]),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Opacity(
          opacity: _busy || typed.isEmpty ? .4 : 1,
          child: GestureDetector(
            onTap: _save,
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: const LinearGradient(colors: [Color(0xFFF6D27A), Color(0xFFFFCF6B), Color(0xFFF0A030)]),
              ),
              child: Text(_busy ? 'Saving…' : 'Save', style: body(15, weight: FontWeight.w800, color: const Color(0xFF2A1600))),
            ),
          ),
        ),
      ]),
    );
  }
}
