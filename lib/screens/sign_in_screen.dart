/// Email sign-in with a 6-digit code (POST /auth/send-otp, then /auth/verify-otp), same flow as the web app.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/auth_api.dart';
import '../main.dart';
import '../theme.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  String? _sentTo;
  String? _error;
  String? _info;
  bool _busy = false;
  int _resendIn = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  String _message(Object e) => e.toString().replaceFirst('Exception: ', '');

  Future<void> _send() async {
    final err = emailError(_email.text);
    if (err != null) return setState(() => _error = err);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final msg = await requestEmailCode(_email.text);
      setState(() {
        _sentTo = cleanEmail(_email.text);
        _info = msg;
        _code.clear();
      });
      _startResend();
    } catch (e) {
      setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startResend() {
    _timer?.cancel();
    setState(() => _resendIn = resendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = SessionScope.of(context);
    try {
      final user = await verifyEmailCode(_sentTo!, _code.text.trim());
      await session.signedIn(user);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = SessionScope.of(context).notice;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment(0, -1.1), radius: 1.3, colors: [Color(0xFF3A1622), P.ink]),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            children: [
              Center(child: Image.asset('assets/brand/logo.png', width: 230)),
              const SizedBox(height: 28),
              Text(_sentTo == null ? 'Namaste!' : 'Code check karo', style: display(28, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(
                _sentTo == null ? 'Sign in with your email. We\'ll send you a 6-digit code.' : 'We sent a code to ${maskEmail(_sentTo!)}',
                style: body(14, color: P.cream.withValues(alpha: .65)),
              ),
              if (notice != null) ...[
                const SizedBox(height: 16),
                _Banner(notice, color: P.coral),
              ],
              const SizedBox(height: 24),
              if (_sentTo == null) ...[
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  style: body(15),
                  decoration: const InputDecoration(hintText: 'name@example.com', prefixIcon: Icon(Icons.mail_outline_rounded, color: P.gold)),
                  onSubmitted: (_) => _send(),
                ),
                const SizedBox(height: 18),
                GoldButton('Send code', onPressed: _send, busy: _busy, expand: true),
              ] else ...[
                TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(otpLength)],
                  textAlign: TextAlign.center,
                  style: display(26, letterSpacing: 10),
                  decoration: const InputDecoration(hintText: '••••••'),
                  onChanged: (v) {
                    if (v.length == otpLength && !_busy) _verify();
                  },
                ),
                if (_info != null && _info!.isNotEmpty) ...[const SizedBox(height: 10), Text(_info!, style: body(12.5, color: P.muted))],
                const SizedBox(height: 18),
                GoldButton('Verify and sign in', onPressed: _code.text.length == otpLength ? _verify : null, busy: _busy, expand: true),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  TextButton(onPressed: _busy ? null : () => setState(() => _sentTo = null), child: Text('Change email', style: body(13, color: P.gold))),
                  TextButton(
                    onPressed: _resendIn > 0 || _busy ? null : _send,
                    child: Text(_resendIn > 0 ? 'Resend in ${_resendIn}s' : 'Resend code', style: body(13, color: _resendIn > 0 ? P.muted : P.gold)),
                  ),
                ]),
              ],
              if (_error != null) ...[const SizedBox(height: 14), _Banner(_error!, color: P.coral)],
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final String text;
  final Color color;
  const _Banner(this.text, {required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: .35))),
        child: Text(text, style: body(13, color: P.cream)),
      );
}
