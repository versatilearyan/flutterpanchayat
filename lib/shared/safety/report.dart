/// Reporting a person, a message or a room to Daroga ji (components/safety/Safety.tsx, lib/api/reports.ts):
/// a reason, an optional note, and up to 4 screenshots or short videos as proof (uploaded first). Also the "⋯"
/// sheet on someone else's profile: report them or block them.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/chat/data/chat_api.dart' show setUserBlocked;
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast, confirmDialog, SheetRow;
import 'package:panchayat/features/profile/data/remarks.dart';
import 'package:panchayat/shared/widgets/kit.dart';

class ReportTarget {
  final String type; // USER | MESSAGE | ROOM
  final String? userId, ref, snippet;
  final String name;
  const ReportTarget({required this.type, this.userId, this.ref, required this.name, this.snippet});
}

const reportReasons = [
  ('SPAM', 'Spam or fake account'),
  ('ABUSE', 'Abuse or bad language'),
  ('HARASSMENT', 'Harassment or bullying'),
  ('NUDITY', 'Nudity or sexual content'),
  ('HATE', 'Hate or violence'),
  ('SCAM', 'Scam or cheating'),
  ('UNDERAGE', 'Seems under 13'),
  ('OTHER', 'Something else'),
];

const _proofMaxFiles = 4, _proofMaxMb = 15;

Future<void> sendReport(ReportTarget t, String reason, String note, List<String> proof) => Api.instance.call('/api/v1/reports', method: 'POST', auth: true, body: {
      'targetType': t.type,
      if (t.userId != null && int.tryParse(t.userId!) != null) 'userId': int.parse(t.userId!),
      'ref': ?t.ref,
      'reason': reason,
      if (note.trim().isNotEmpty) 'note': note.trim(),
      'snippet': ?t.snippet,
      if (proof.isNotEmpty) 'proof': proof,
    });

Future<String> _uploadProof(List<int> bytes, String name) async {
  final r = obj(await Api.instance.call('/api/v1/reports/proof', method: 'POST', auth: true, files: [UploadFile('file', bytes, name)], timeout: const Duration(seconds: 180)));
  final p = str(r?['path']);
  if (p == null) throw ApiError("Couldn't upload the file.", 0, ApiErrorCode.http);
  return p;
}

Future<List<String>> _blockedIds() async => [
      for (final x in listOf(await Api.instance.call('/api/v1/chat/blocks', auth: true)))
        if (obj(x)?['userId'] case final id?) '$id',
    ];

/// Opens the report sheet (a profile, a chat message, a room).
Future<void> openReport(BuildContext context, ReportTarget t) => openSheet<void>(context, title: 'Report', tall: true, builder: (_) => _ReportSheet(t: t));

class _Proof {
  final String key, name;
  final bool video;
  final Uint8List bytes;
  String? path;
  bool failed = false;
  _Proof(this.key, this.name, this.video, this.bytes);
}

class _ReportSheet extends StatefulWidget {
  final ReportTarget t;
  const _ReportSheet({required this.t});

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String _reason = '';
  final _note = TextEditingController();
  final _proof = <_Proof>[];
  bool _busy = false;

  bool get _uploading => _proof.any((p) => p.path == null && !p.failed);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final room = _proofMaxFiles - _proof.length;
    if (room <= 0) return;
    final files = await ImagePicker().pickMultipleMedia(limit: room > 1 ? room : null);
    if (!mounted || files.isEmpty) return;
    if (files.length > room) showToast(context, 'Up to $_proofMaxFiles files.');
    for (final f in files.take(room)) {
      final n = f.name.toLowerCase();
      final video = (f.mimeType ?? '').startsWith('video/') || n.endsWith('.mp4') || n.endsWith('.mov') || n.endsWith('.3gp') || n.endsWith('.webm');
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      if (bytes.length > _proofMaxMb * 1024 * 1024) {
        showToast(context, '${f.name} is over $_proofMaxMb MB.');
        continue;
      }
      final p = _Proof('${DateTime.now().microsecondsSinceEpoch}-${f.name}', f.name, video, bytes);
      setState(() => _proof.add(p));
      _uploadProof(bytes, f.name).then((path) {
        if (mounted) setState(() => p.path = path);
      }, onError: (e) {
        if (!mounted) return;
        setState(() => p.failed = true);
        showToast(context, errOr(e, "Couldn't upload the file."));
      });
    }
  }

  Future<void> _send() async {
    if (_reason.isEmpty || _busy || _uploading) return;
    setState(() => _busy = true);
    try {
      await sendReport(widget.t, _reason, _note.text, [for (final p in _proof) ?p.path]);
      if (!mounted) return;
      final c = Navigator.of(context).context;
      Navigator.of(context).pop();
      if (c.mounted) showToast(c, 'Thanks. Daroga ji got your report and will look at it.');
    } catch (e) {
      if (mounted) showToast(context, errOr(e, "Couldn't send the report. Try again."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final what = t.type == 'MESSAGE' ? 'this message' : t.type == 'ROOM' ? 'this room' : t.name;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Why are you reporting $what? We keep your report private.', style: body(12.5, color: P.cream.withValues(alpha: .75))),
        const SizedBox(height: 12),
        for (final (id, label) in reportReasons)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: GestureDetector(
              onTap: () => setState(() => _reason = id),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: _reason == id ? P.fg(.08) : P.fg(.03),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _reason == id ? P.cream : P.line),
                ),
                child: Row(children: [
                  Container(
                    width: 16,
                    height: 16,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _reason == id ? P.cream : P.fg(.3), width: 2)),
                    child: _reason == id ? Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: P.cream)) : null,
                  ),
                  const SizedBox(width: 12),
                  Text(label, style: body(13.5, weight: FontWeight.w600, color: P.cream)),
                ]),
              ),
            ),
          ),
        const SizedBox(height: 6),
        TextField(controller: _note, maxLength: 500, minLines: 3, maxLines: 5, style: body(13.5, color: P.cream), decoration: const InputDecoration(hintText: 'Tell us more (optional)')),
        const SizedBox(height: 8),
        Text('PROOF (OPTIONAL)', style: body(12, weight: FontWeight.w800, color: P.cream.withValues(alpha: .6), letterSpacing: 1)),
        Text('Screenshots or a short video · up to $_proofMaxFiles files, $_proofMaxMb MB each.', style: body(11.5, color: P.muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in _proof)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 80,
                height: 80,
                child: Stack(fit: StackFit.expand, children: [
                  p.video ? Container(color: Colors.black87, child: const Icon(LucideIcons.video, color: Colors.white70)) : Image.memory(p.bytes, fit: BoxFit.cover),
                  if (p.path == null && !p.failed) Container(color: Colors.black54, alignment: Alignment.center, child: Text('Uploading…', style: body(10.5, weight: FontWeight.w700, color: Colors.white))),
                  if (p.failed) Container(color: const Color(0xB37F1D1D), alignment: Alignment.center, child: Text('Failed', style: body(10.5, weight: FontWeight.w700, color: Colors.white))),
                  if (p.video && p.path != null)
                    Positioned(left: 4, bottom: 4, child: Container(padding: const EdgeInsets.symmetric(horizontal: 4), color: Colors.black54, child: Text('VIDEO', style: body(9, weight: FontWeight.w700, color: Colors.white)))),
                  Positioned(
                    right: 4,
                    top: 4,
                    child: GestureDetector(
                      onTap: () => setState(() => _proof.remove(p)),
                      child: Container(width: 20, height: 20, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black87), child: const Icon(LucideIcons.x, size: 12, color: Colors.white)),
                    ),
                  ),
                ]),
              ),
            ),
          if (_proof.length < _proofMaxFiles)
            GestureDetector(
              onTap: _add,
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: P.fg(.2))),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(LucideIcons.plus, size: 18, color: P.muted),
                  const SizedBox(height: 4),
                  Text('Add file', style: body(11, weight: FontWeight.w600, color: P.muted)),
                ]),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        GoldButton(_busy ? 'Sending…' : _uploading ? 'Uploading proof…' : 'Send report', expand: true, onPressed: _reason.isEmpty || _busy || _uploading ? null : _send),
      ]),
    );
  }
}

/// The "⋯" on someone else's profile: report them or block them.
/// "Change name": a private name for someone that only you see (rooms, chats, tags). Blank removes it.
Future<void> openChangeName(BuildContext context, {required String userId, required String ownName}) async {
  final had = Remarks.of(userId);
  final ctl = TextEditingController(text: had ?? '');
  final out = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: P.surface,
      title: Text('Change name', style: display(18)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('A name for $ownName that only you see: in rooms, chats and when you tag them. You can still tag them by their own name too.',
            style: body(13, color: P.cream.withValues(alpha: .75), height: 1.35)),
        const SizedBox(height: 12),
        TextField(
          controller: ctl,
          autofocus: true,
          maxLength: Remarks.max,
          style: body(15),
          decoration: InputDecoration(hintText: 'Nickname', hintStyle: body(15, color: P.muted)),
          onSubmitted: (v) => Navigator.pop(d, v),
        ),
      ]),
      actions: [
        if (had != null) TextButton(onPressed: () => Navigator.pop(d, ''), child: Text('Remove', style: body(14, weight: FontWeight.w700, color: P.coral))),
        TextButton(onPressed: () => Navigator.pop(d), child: Text('Cancel', style: body(14, weight: FontWeight.w700, color: P.muted))),
        TextButton(onPressed: () => Navigator.pop(d, ctl.text), child: Text('Save', style: body(14, weight: FontWeight.w800, color: P.gold))),
      ],
    ),
  );
  ctl.dispose();
  if (out == null || !context.mounted) return;
  if (out.trim().isEmpty && had == null) return;
  try {
    final saved = await Remarks.save(userId, out);
    if (context.mounted) showToast(context, saved.isEmpty ? 'Name removed' : 'Saved. Only you see "$saved".');
  } catch (e) {
    if (context.mounted) showToast(context, errOr(e, "Couldn't save the name."));
  }
}

Future<void> openProfileSafety(BuildContext context, {required String userId, required String name}) async {
  bool? blocked;
  try {
    blocked = (await _blockedIds()).contains(userId);
  } catch (_) {
    blocked = false;
  }
  if (!context.mounted) return;
  var busy = false;
  await openSheet<void>(
    context,
    title: name,
    builder: (sheet) => StatefulBuilder(
      builder: (sheet, set) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SheetRow(
            icon: LucideIcons.pencilLine,
            label: 'Change name',
            sub: Remarks.of(userId) != null ? '"${Remarks.of(userId)}" · only you see it' : 'Give them a nickname only you see',
            onTap: () {
              Navigator.pop(sheet);
              openChangeName(context, userId: userId, ownName: name);
            },
          ),
          SheetRow(
            icon: LucideIcons.flag,
            label: 'Report $name',
            danger: true,
            onTap: () {
              Navigator.pop(sheet);
              openReport(context, ReportTarget(type: 'USER', userId: userId, name: name));
            },
          ),
          SheetRow(
            icon: blocked == true ? LucideIcons.shieldCheck : LucideIcons.ban,
            label: blocked == true ? 'Unblock $name' : 'Block $name',
            sub: blocked == true ? 'They can message you again.' : "They can't message you.",
            onTap: busy
                ? null
                : () async {
                    final b = blocked == true;
                    if (!b && !await confirmDialog(sheet, 'Block $name?', "They won't be able to message you.", 'Block')) return;
                    set(() => busy = true);
                    try {
                      await setUserBlocked(userId, !b);
                      blocked = !b;
                      if (sheet.mounted) Navigator.pop(sheet);
                      if (context.mounted) showToast(context, b ? '$name is unblocked' : '$name is blocked');
                    } catch (e) {
                      if (context.mounted) showToast(context, errOr(e, "That didn't work."));
                    } finally {
                      if (sheet.mounted) set(() => busy = false);
                    }
                  },
          ),
        ]),
      ),
    ),
  );
}
