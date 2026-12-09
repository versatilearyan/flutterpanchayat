/// A person's Parivar badge on their profile (ParivarScreens.tsx ParivarTag): their family's sign on the crest its
/// level earned. Nothing when they're not in a Parivar. Tap opens the Parivar.
library;

import 'package:flutter/material.dart';

import 'package:panchayat/features/parivar/data/parivar_api.dart';
import 'package:panchayat/features/parivar/ui/parivar_home_screen.dart' show openParivar;
import 'package:panchayat/features/parivar/ui/parivar_ui.dart';

class ParivarTag extends StatefulWidget {
  final String userId;

  /// The web's "sm" sign: 32 pt tall.
  final double height;
  const ParivarTag({super.key, required this.userId, this.height = 32});

  @override
  State<ParivarTag> createState() => _ParivarTagState();
}

class _ParivarTagState extends State<ParivarTag> {
  ParivarTagInfo? _t;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ParivarTag old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId) _load();
  }

  Future<void> _load() async {
    if (widget.userId.isEmpty) return;
    final t = await parivarTag(widget.userId);
    if (mounted) setState(() => _t = t);
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    if (t == null || t.sign.isEmpty) return const SizedBox.shrink();
    return GestureDetector(
      onTap: () => openParivar(context, t.id),
      child: SignBadge(sign: t.sign, frame: t.frame, height: widget.height),
    );
  }
}
