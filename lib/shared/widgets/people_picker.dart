/// Find someone by their 7-digit ID or name (GET /api/v1/search?q=), the web's FindUser / FindCp sheets.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/shared/widgets/vip_name.dart';
import 'package:panchayat/features/discover/data/search_api.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';

Future<FoundUser?> pickPerson(BuildContext context, {String title = 'Find someone', String action = 'Pick'}) =>
    openSheet<FoundUser>(context, title: title, tall: true, builder: (_) => _Picker(action: action));

class _Picker extends StatefulWidget {
  final String action;
  const _Picker({required this.action});

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final _q = TextEditingController();
  Timer? _t;
  List<FoundUser>? _found;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _t?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _t?.cancel();
    if (v.trim().length < 2) return setState(() => _found = null);
    _t = Timer(const Duration(milliseconds: 350), () async {
      setState(() => _busy = true);
      try {
        final r = await searchUsers(v);
        if (mounted && _q.text == v) setState(() => (_found = r, _error = null));
      } catch (e) {
        if (mounted) setState(() => _error = errText(e));
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _q,
            autofocus: true,
            onChanged: _changed,
            style: body(14),
            decoration: InputDecoration(
              hintText: 'Search by ID or name',
              prefixIcon: Icon(LucideIcons.search, size: 18, color: P.muted),
              suffixIcon: _busy ? Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold))) : null,
            ),
          ),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: body(12.5, color: P.coral))),
        if (_found != null && _found!.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('Nobody found. Try their 7-digit ID.', style: body(13, color: P.muted))),
        Flexible(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 12), children: [
            for (final u in _found ?? const <FoundUser>[])
              ListTile(
                leading: Avatar(url: u.avatarUrl, size: 42),
                title: VipName(vip: u.vipLevel, child: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700, color: vipNameColor(u.vipLevel)))),
                subtitle: Text('ID ${u.publicId}', style: body(12, color: P.muted)),
                trailing: GoldButton(widget.action, onPressed: () => Navigator.pop(context, u)),
              ),
          ]),
        ),
      ]);
}
