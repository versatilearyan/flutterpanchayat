/// The CP pill on a profile banner (the web's ProfileCpPill, components/rooms/RoomSocial.tsx): a grey glass pill with
/// the couple's ring spilling over its left end, "Blessing" and the count, and the partner's photo bigger than the
/// pill on the right. Opens the couple's Love Home. Nothing when the person has no CP.
library;

import 'package:flutter/material.dart';

import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/core/utils/format.dart';
import 'package:panchayat/features/cp/data/cp_api.dart';
import 'package:panchayat/features/cp/ui/love_home_screen.dart' show CpRingArt, openLoveHome;
import 'package:panchayat/shared/widgets/common.dart';

class ProfileCpPill extends StatefulWidget {
  /// Whose profile: their user id. [mine]: your own profile (your CP, from /cp/me).
  final String? userId;
  final bool mine;
  const ProfileCpPill({super.key, this.userId, this.mine = false});

  @override
  State<ProfileCpPill> createState() => _ProfileCpPillState();
}

class _ProfileCpPillState extends State<ProfileCpPill> {
  CpFull? _c;
  List<CpRingInfo> _rings = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ProfileCpPill old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId || old.mine != widget.mine) _load();
  }

  Future<void> _load() async {
    final uid = widget.userId;
    try {
      final c = widget.mine ? await cpMine() : uid != null && uid.isNotEmpty ? await cpOf(uid) : null;
      if (mounted) setState(() => _c = c);
      if (c != null) {
        final r = await cpRings();
        if (mounted) setState(() => _rings = r);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return const SizedBox.shrink();
    // The partner: the one of the two who isn't this profile's owner
    final owner = widget.userId;
    final partnerId = owner != null && owner == c.a ? c.b : owner != null && owner == c.b ? c.a : (widget.mine ? null : c.b);
    final partner = partnerId != null ? c.people[partnerId] : c.people.values.where((p) => p.userId != owner).firstOrNull;
    final shadow = [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 14, offset: const Offset(0, 4))];
    final label = display(15, weight: FontWeight.w800, color: Colors.white, height: 1.15);
    return Semantics(
      button: true,
      label: 'CP with ${partner?.name ?? 'partner'}, ${c.blessings} blessings. Open Love Home',
      child: GestureDetector(
        onTap: () => openLoveHome(context, widget.mine ? null : owner),
        child: SizedBox(
          height: 56,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
              Container(
                height: 46,
                padding: const EdgeInsets.only(left: 52, right: 36),
                decoration: BoxDecoration(
                  color: const Color(0xBF4A4A56),
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(23)),
                  border: Border.all(color: Colors.white.withValues(alpha: .1)),
                  boxShadow: shadow,
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('Blessing', style: label.copyWith(letterSpacing: .4)),
                  Text(fmtIn(c.blessings), style: label),
                ]),
              ),
              Positioned(left: -4, child: CpRingArt(id: c.ring, size: 56, catalogue: _rings)),
            ]),
            Transform.translate(
              offset: const Offset(-28, 0),
              child: Container(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5), boxShadow: shadow),
                child: Avatar(url: partner?.avatarUrl, size: 54),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
