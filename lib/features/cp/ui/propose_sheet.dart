/// "Propose to X" (ServerCp.tsx ServerProposeSheet) and the pink Propose button (FriendButton.tsx ProposeButton,
/// CardPropose): pick a ring (from your bag, or bought with coins), a message, send.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/cp/data/cp_api.dart';
import 'package:panchayat/features/market/data/market_api.dart' show proposeCp;
import 'package:panchayat/features/market/data/wallet_api.dart' show getMyCoinBalance;
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

const proposalLines = [
  'Will you be my CP? Every room feels better with you in it.',
  'Chai, Ludo and you. Will you be mine?',
  'I saved my favourite seat for you. Say yes?',
];

Future<void> openProposeSheet(BuildContext context, {required String toUserId, required String toName}) =>
    openSheet<void>(context, title: 'Propose to $toName', builder: (_) => _ProposeSheet(toUserId: toUserId, toName: toName, outer: context));

/// The Propose button under a profile card; shown only when neither of you is in a CP.
class ProposeButton extends StatefulWidget {
  final String userId, name;
  final bool light;

  /// Runs before the sheet opens (the room card closes itself).
  final VoidCallback? onBeforeOpen;
  const ProposeButton({super.key, required this.userId, required this.name, this.light = false, this.onBeforeOpen});

  @override
  State<ProposeButton> createState() => _ProposeButtonState();
}

class _ProposeButtonState extends State<ProposeButton> {
  bool _can = false;

  @override
  void initState() {
    super.initState();
    cpCanPropose(widget.userId).then((v) => mounted ? setState(() => _can = v) : null);
  }

  @override
  Widget build(BuildContext context) {
    if (!_can) return const SizedBox.shrink();
    final light = widget.light;
    final fg = light ? const Color(0xFFC2185B) : const Color(0xFFFFB3CF);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: () {
            final ctx = context;
            widget.onBeforeOpen?.call();
            openProposeSheet(ctx, toUserId: widget.userId, toName: widget.name);
          },
          child: Ink(
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(colors: light ? const [Color(0xFFFFF0F5), Color(0xFFFFE4EE)] : const [Color(0xFF4A1626), Color(0xFF2C1622)]),
              border: Border.all(color: light ? const Color(0xFFF8BBD0) : const Color(0x66FF7FA8)),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(LucideIcons.heart, size: 16, color: fg),
              const SizedBox(width: 6),
              Text('💍 Propose', style: body(13, weight: FontWeight.w700, color: fg)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ProposeSheet extends StatefulWidget {
  final String toUserId, toName;
  final BuildContext outer;
  const _ProposeSheet({required this.toUserId, required this.toName, required this.outer});

  @override
  State<_ProposeSheet> createState() => _ProposeSheetState();
}

class _ProposeSheetState extends State<_ProposeSheet> {
  List<CpRingInfo> _rings = const [];
  Map<String, int> _bag = const {};
  String? _ring;
  int? _coins;
  bool _busy = false;
  final _msg = TextEditingController(text: proposalLines.first);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([cpRings(), cpBag()]);
      final rings = r[0] as List<CpRingInfo>, bag = r[1] as Map<String, int>;
      if (!mounted) return;
      setState(() {
        _rings = rings;
        _bag = bag;
        _ring = bag.keys.firstOrNull ?? rings.firstOrNull?.id;
      });
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't load rings."));
    }
    getMyCoinBalance().then((c) => mounted ? setState(() => _coins = c) : null, onError: (_) {});
  }

  Future<void> _send() async {
    final ring = _ring;
    if (ring == null || _busy) return;
    setState(() => _busy = true);
    try {
      if ((_bag[ring] ?? 0) == 0) _bag = await cpBuyRing(ring);
      await proposeCp(widget.toUserId, ring, _msg.text.trim());
      if (!mounted) return;
      Navigator.pop(context);
      if (widget.outer.mounted) showToast(widget.outer, 'Proposal sent to ${widget.toName} 💍');
    } catch (e) {
      if (mounted) showToast(context, _err(e, "Couldn't send the proposal."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _label(String t) => Text(t.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.5));

  @override
  Widget build(BuildContext context) {
    final info = _rings.where((r) => r.id == _ring).firstOrNull;
    final owned = _ring == null ? 0 : (_bag[_ring] ?? 0);
    final shown = _rings.where((r) => r.onSale || (_bag[r.id] ?? 0) > 0).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('Choose a ring'),
        const SizedBox(height: 8),
        SizedBox(
          height: 124,
          child: shown.isEmpty
              ? Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold)))
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final r = shown[i];
                    final on = r.id == _ring;
                    final have = _bag[r.id] ?? 0;
                    return GestureDetector(
                      onTap: () => setState(() => _ring = r.id),
                      child: AnimatedScale(
                        scale: on ? 1.03 : 1,
                        duration: const Duration(milliseconds: 150),
                        child: Container(
                          width: 92,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: on ? P.pink.withValues(alpha: .15) : P.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: on ? P.pink : P.line),
                          ),
                          child: Column(children: [
                            SizedBox(
                              width: 46,
                              height: 46,
                              child: r.imageUrl != null ? netImage(r.imageUrl!, fit: BoxFit.contain, cacheWidth: 140) : const Center(child: Text('💍', style: TextStyle(fontSize: 30))),
                            ),
                            const SizedBox(height: 4),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11, weight: FontWeight.w600, color: P.cream)),
                            ),
                            Text(have > 0 ? 'You have $have' : r.rarity, maxLines: 1, style: body(10, color: P.muted)),
                            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              const CoinIcon(size: 12),
                              const SizedBox(width: 2),
                              Text(fmtIn(r.price), style: body(10.5, weight: FontWeight.w700, color: P.gold)),
                            ]),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 16),
        _label('Your message'),
        const SizedBox(height: 8),
        TextField(
          controller: _msg,
          maxLines: 2,
          maxLength: 120,
          style: body(13.5, color: P.cream),
          decoration: InputDecoration(
            counterText: '',
            filled: true,
            fillColor: P.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.line)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: P.pink)),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final l in proposalLines)
            GestureDetector(
              onTap: () => setState(() => _msg.text = l),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: P.cream.withValues(alpha: .06), borderRadius: BorderRadius.circular(99)),
                child: Text(l, style: body(11, color: P.cream.withValues(alpha: .75))),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        Text("The ring leaves your bag now. It comes back if they decline or don't answer in 7 days.", style: body(11, color: P.muted)),
        const SizedBox(height: 12),
        Opacity(
          opacity: _ring == null || _busy ? .4 : 1,
          child: GestureDetector(
            onTap: _send,
            child: Container(
              height: 48,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: LinearGradient(colors: [P.pink, P.gold])),
              alignment: Alignment.center,
              child: _busy
                  ? Text('Sending…', style: body(15, weight: FontWeight.w700, color: Colors.white))
                  : owned > 0
                      ? Text('💍 Send proposal', style: body(15, weight: FontWeight.w700, color: Colors.white))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('Buy ring & propose · ', style: body(15, weight: FontWeight.w700, color: Colors.white)),
                          const CoinIcon(size: 16),
                          const SizedBox(width: 3),
                          Text(fmtIn(info?.price ?? 0), style: body(15, weight: FontWeight.w700, color: Colors.white)),
                        ]),
            ),
          ),
        ),
        if (owned == 0 && info != null && _coins != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(child: Text('Your balance: ${fmtIn(_coins!)} coins', style: body(11, color: P.muted))),
          ),
      ]),
    );
  }
}

String _err(Object e, String fallback) => e is ApiError && e.message.isNotEmpty ? e.message : fallback;
