/// "CP Room Pass · 23 din baaki" (the web's CpPassChip, components/cp/CpRoomPass.tsx), on the CP page and in the
/// Couple Room, with the web's "ending soon" note. Extend / Renew opens the plans.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/cp/data/cp_api.dart';
import 'package:panchayat/features/cp/ui/cp_pass_sheet.dart';

class CpPassChip extends StatefulWidget {
  /// Also show the "ends in N days" note under it (the CP page does, the room doesn't).
  final bool withNote;

  /// On the plans sheet itself: no Extend button.
  final bool onSheet;
  const CpPassChip({super.key, this.withNote = false, this.onSheet = false});
  @override
  State<CpPassChip> createState() => _CpPassChipState();
}

class _CpPassChipState extends State<CpPassChip> {
  CpPass? _pass;

  @override
  void initState() {
    super.initState();
    cpPassVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    cpPassVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await cpMyPass();
      if (mounted) setState(() => _pass = p);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = _pass;
    if (p == null || !p.active) return const SizedBox.shrink();
    final ending = (p.daysLeft ?? 99) <= 3;
    final chip = Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFC9954A)]),
        boxShadow: const [BoxShadow(color: Color(0x66E7BC72), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(LucideIcons.crown, size: 14, color: Color(0xFF2A1A0C)),
        const SizedBox(width: 6),
        Text('CP Room Pass · ${p.daysLeft ?? 0} din baaki', style: body(12, weight: FontWeight.w800, color: const Color(0xFF2A1A0C))),
        SizedBox(width: 8, height: widget.onSheet ? 20 : null),
        if (!widget.onSheet) GestureDetector(
          onTap: () => openCpPassSheet(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: ending ? const Color(0xFFB3001B) : const Color(0xFF2A1A0C)),
            child: Text(ending ? 'Renew' : 'Extend', style: body(11, weight: FontWeight.w800, color: ending ? Colors.white : const Color(0xFFF6D899))),
          ),
        ),
      ]),
    );
    if (!widget.withNote || !ending) return chip;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      chip,
      Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: P.coral.withValues(alpha: .15)),
        child: Text(
          'CP Room Pass ${p.daysLeft} din mein khatam ho raha hai. Renew karo taaki Couple Room khula rahe.',
          textAlign: TextAlign.center,
          style: body(12, weight: FontWeight.w600, color: P.coral),
        ),
      ),
    ]);
  }
}
