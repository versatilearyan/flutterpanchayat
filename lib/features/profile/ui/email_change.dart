/// Your sign-in email, with Change (components/profile/EmailChange.tsx): a 6-digit code goes to the new email, and
/// once it's entered the email changes. The server answers new sign-in tokens for the new email.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/storage/token_store.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/shared/widgets/kit.dart' show errOr;

class EmailChange extends StatefulWidget {
  const EmailChange({super.key});

  @override
  State<EmailChange> createState() => _EmailChangeState();
}

class _EmailChangeState extends State<EmailChange> {
  String _step = 'view'; // view | email | code
  final _next = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String _err = '';

  @override
  void dispose() {
    _next.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => (_busy = true, _err = ''));
    try {
      final r = obj(await Api.instance.call('/api/v1/users/me/email/code', method: 'POST', auth: true, body: {'email': _next.text.trim()}));
      if (!mounted) return;
      if (str(r?['email']) case final e?) _next.text = e;
      _code.clear();
      setState(() => _step = 'code');
    } catch (e) {
      if (mounted) setState(() => _err = errOr(e, "Couldn't send the code. Try again."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    setState(() => (_busy = true, _err = ''));
    try {
      final r = obj(await Api.instance.call('/api/v1/users/me/email/verify', method: 'POST', auth: true, body: {'email': _next.text.trim(), 'code': _code.text.trim()}));
      if (str(r?['accessToken']) case final t?) TokenStore.instance.save(t, tokenType: str(r?['tokenType']) ?? 'Bearer', refreshToken: str(r?['refreshToken']));
      if (!mounted) return;
      await SessionScope.read(context).refresh();
      if (!mounted) return;
      showToast(context, 'Email changed');
      setState(() => _step = 'view');
    } catch (e) {
      if (mounted) setState(() => _err = errOr(e, "Couldn't change the email. Try again."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _btn(String label, VoidCallback? onTap, {bool primary = false}) => Opacity(
        opacity: onTap == null ? .45 : 1,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 40,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: primary ? P.cream : P.surface, borderRadius: BorderRadius.circular(99), border: primary ? null : Border.all(color: P.line)),
            child: Text(label, style: body(13.5, weight: FontWeight.w800, color: primary ? P.ink : P.cream.withValues(alpha: .75))),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final email = SessionScope.of(context).profile?.email;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('EMAIL', style: body(11, weight: FontWeight.w800, color: P.muted, letterSpacing: 1.5)),
      const SizedBox(height: 8),
      if (_step == 'view')
        Row(children: [
          const Icon(LucideIcons.check, size: 16, color: Color(0xFF4ADE80)),
          const SizedBox(width: 8),
          Expanded(child: Text(email ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, color: P.cream))),
          if (email != null) Text('VERIFIED', style: body(11, weight: FontWeight.w800, color: const Color(0xFF16A34A), letterSpacing: 1)),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => setState(() {
              _next.clear();
              _err = '';
              _step = 'email';
            }),
            child: Text('Change', style: body(13, weight: FontWeight.w700, color: P.cream).copyWith(decoration: TextDecoration.underline)),
          ),
        ])
      else if (_step == 'email') ...[
        TextField(
          controller: _next,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          onChanged: (_) => setState(() {}),
          style: body(15, color: P.cream),
          decoration: const InputDecoration(hintText: 'New email address'),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _btn(_busy ? 'Sending…' : 'Send code', _busy || !_next.text.contains('@') ? null : _send, primary: true)),
          const SizedBox(width: 8),
          _btn('Cancel', () => setState(() => _step = 'view')),
        ]),
      ] else ...[
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'We sent a 6-digit code to '),
            TextSpan(text: _next.text, style: body(12, weight: FontWeight.w700, color: P.cream)),
            const TextSpan(text: '. Enter it to change your email.'),
          ]),
          style: body(12, color: P.cream.withValues(alpha: .7)),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          maxLength: 6,
          autofillHints: const [AutofillHints.oneTimeCode],
          onChanged: (v) {
            final d = v.replaceAll(RegExp(r'\D'), '');
            if (d != v) _code.text = d;
            setState(() {});
          },
          style: body(15, color: P.cream, letterSpacing: 4),
          decoration: const InputDecoration(hintText: '6-digit code', counterText: ''),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _btn(_busy ? 'Checking…' : 'Change email', _busy || _code.text.length != 6 ? null : _verify, primary: true)),
          const SizedBox(width: 8),
          _btn('Resend', _busy ? null : _send),
          const SizedBox(width: 8),
          _btn('Cancel', () => setState(() => _step = 'view')),
        ]),
      ],
      if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_err, style: body(11.5, weight: FontWeight.w600, color: P.coral))),
    ]);
  }
}
