/// The sign-in screens, the same as the web app's components/auth/AuthFlow.tsx: Google, or email with a
/// 6-digit code (POST /auth/send-otp, then /auth/verify-otp), then a short "You're signed in" screen.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:panchayat/features/authentication/data/auth_api.dart';
import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/authentication/data/google_auth.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/ui/auth_kit.dart';

/// How long the "You're signed in" screen stays before the app opens (the web's SUCCESS_MS).
const _successMs = 1300;

/// Where the Terms and Privacy pages live on a phone (the website).
const _siteForLinks = 'https://panchayat.world';

enum _Step { start, email, otp, success }

/// A message that's fine to show for anything thrown by the auth calls.
String _messageOf(Object e, String fallback) {
  if (e is ApiError) return e.message.isNotEmpty ? e.message : fallback;
  final s = e.toString().replaceFirst('Exception: ', '');
  return s.isNotEmpty ? s : fallback;
}

/// When a 429's wait ends, as a time on this device; null for any other error.
DateTime? _blockedUntil(Object e) =>
    e is ApiError && e.status == 429 ? DateTime.now().add(Duration(seconds: e.retryAfterSeconds ?? 30)) : null;

String _waitText(DateTime until) {
  final s = (until.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(1, 1 << 30);
  return 'Too many attempts. Try again in ${s >= 120 ? '${(s / 60).ceil()} minutes' : '$s seconds'}.';
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  _Step _step = _Step.start;
  final _email = TextEditingController();
  String _codeFor = '';
  DateTime _resendAt = DateTime.now();
  String _sentNote = '';
  AuthUser? _done;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _go(_Step s) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _step = s);
  }

  /// Any method worked: show the success screen, then open the app.
  void _succeed(AuthUser user, int delayMs) {
    Future.delayed(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      setState(() {
        _done = user;
        _step = _Step.success;
      });
      FocusManager.instance.primaryFocus?.unfocus();
      Future.delayed(const Duration(milliseconds: _successMs), () {
        if (mounted) SessionScope.read(context).signedIn(user);
      });
    });
  }

  void _codeSent(String sentTo, int resendIn, String message) {
    setState(() {
      _sentNote = message.isNotEmpty ? message : 'Code sent. Check your inbox (and spam).';
      _codeFor = sentTo;
      _email.text = sentTo;
      _resendAt = DateTime.now().add(Duration(seconds: resendIn));
    });
    _go(_Step.otp);
  }

  VoidCallback? get _back => switch (_step) {
        _Step.email => () => _go(_Step.start),
        _Step.otp => () => _go(_Step.email),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final back = _back;
    return PopScope(
      // Android's back gesture walks back through the steps, like the arrow
      canPop: back == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back?.call();
      },
      child: AuthShell(
        onBack: back,
        child: _Slides(
          child: switch (_step) {
            _Step.start => _StartStep(
                key: const ValueKey('start'),
                email: _email,
                notice: SessionScope.of(context).notice,
                onEmailScreen: () => _go(_Step.email),
                onCodeSent: _codeSent,
                onSignedIn: (u) => _succeed(u, 300),
              ),
            _Step.email => _EmailStep(key: const ValueKey('email'), email: _email, onCodeSent: _codeSent, onBack: () => _go(_Step.start)),
            _Step.otp => _OtpStep(
                key: const ValueKey('otp'),
                email: _codeFor,
                sentNote: _sentNote,
                resendAt: _resendAt,
                onResendAt: (t) => _resendAt = t,
                onChangeEmail: () => _go(_Step.email),
                onVerified: (u) => _succeed(u, 450),
              ),
            _Step.success => _SuccessStep(key: const ValueKey('success'), user: _done!),
          },
        ),
      ),
    );
  }
}

/// The scene header (30 % of the screen, at least 190 px) with the logo, and the scrolling column under it.
class AuthShell extends StatelessWidget {
  final VoidCallback? onBack;
  final Widget child;
  const AuthShell({super.key, this.onBack, required this.child});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final header = (mq.size.height * .30).clamp(190.0, double.infinity);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: P.ink, systemNavigationBarIconBrightness: Brightness.dark),
      child: Scaffold(
        backgroundColor: P.ink,
        body: Column(children: [
          SizedBox(
            height: header,
            child: Stack(fit: StackFit.expand, children: [
              const DuskScene(),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.ink.withValues(alpha: 0.0), P.ink.withValues(alpha: 0.1), P.ink]),
                ),
              ),
              Positioned(
                left: 12,
                top: mq.padding.top + 12,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: onBack == null ? const SizedBox(key: ValueKey('none'), width: 40, height: 40) : SceneBackButton(key: const ValueKey('back'), onPressed: onBack!),
                ),
              ),
              // The web's <Logo size="1.7rem" />: 1.7 × 16 px × 1.9 tall
              const Positioned(left: 0, right: 0, bottom: 12, child: Center(child: BrandLogo(height: 52))),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(24, 0, 24, mq.padding.bottom),
              child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 400), child: child)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Each step slides in from the right and out to the left (200 ms), like the web.
class _Slides extends StatelessWidget {
  final Widget child;
  const _Slides({required this.child});

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
        transitionBuilder: (w, anim) {
          final entering = w.key == child.key;
          return AnimatedBuilder(
            animation: anim,
            child: w,
            builder: (_, c) => Opacity(
              opacity: anim.value,
              child: Transform.translate(offset: Offset((entering ? 24 : -24) * (1 - anim.value), 0), child: c),
            ),
          );
        },
        child: child,
      );
}

class AuthTitle extends StatelessWidget {
  final String title;
  final Widget sub;
  const AuthTitle({super.key, required this.title, required this.sub});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 16),
        Text(title, style: display(26, weight: FontWeight.w800, height: 1.25)),
        const SizedBox(height: 4),
        DefaultTextStyle(style: body(13.5, color: P.muted, height: 1.45), child: sub),
      ]);
}

/// The email box, shared by the first screen and the email screen.
class _EmailInput extends StatelessWidget {
  final TextEditingController controller;
  final bool autofocus;
  final VoidCallback onEdit;
  final VoidCallback onSubmit;
  const _EmailInput({required this.controller, required this.onEdit, required this.onSubmit, this.autofocus = false});

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.none,
        textInputAction: TextInputAction.go,
        cursorColor: P.gold,
        style: body(15),
        decoration: bareInput('you@example.com'),
        onChanged: (_) => onEdit(),
        onSubmitted: (_) => onSubmit(),
      );
}

/// Asking for a code, shared by the first screen and the email screen (the web's useSendCode).
mixin _SendCode<T extends StatefulWidget> on State<T> {
  bool sending = false;
  String sendError = '';
  DateTime? _waitUntil;

  void Function(String email, int resendIn, String message) get onCodeSent;

  Future<void> send(String email) async {
    if (sending) return;
    final err = emailError(email) ?? '';
    setState(() => sendError = err);
    if (err.isNotEmpty) return;
    // Told to wait (429): no call until that time has passed
    if (_waitUntil != null && DateTime.now().isBefore(_waitUntil!)) return setState(() => sendError = _waitText(_waitUntil!));
    setState(() => sending = true);
    try {
      final r = await requestEmailCode(email);
      if (!mounted) return;
      setState(() => sending = false);
      onCodeSent(r.email, r.resendIn, r.message);
    } catch (e) {
      if (!mounted) return;
      _waitUntil = _blockedUntil(e);
      setState(() {
        sendError = _messageOf(e, "Couldn't send the code. Try again.");
        sending = false;
      });
    }
  }

  void clearSendError() {
    if (sendError.isNotEmpty) setState(() => sendError = '');
  }
}

class _StartStep extends StatefulWidget {
  final TextEditingController email;
  final String? notice;
  final VoidCallback onEmailScreen;
  final void Function(String email, int resendIn, String message) onCodeSent;
  final ValueChanged<AuthUser> onSignedIn;
  const _StartStep({super.key, required this.email, required this.notice, required this.onEmailScreen, required this.onCodeSent, required this.onSignedIn});

  @override
  State<_StartStep> createState() => _StartStepState();
}

class _StartStepState extends State<_StartStep> with _SendCode {
  bool _google = false;
  String _googleError = '';

  @override
  void Function(String, int, String) get onCodeSent => widget.onCodeSent;

  /// Google gave us an ID token: the backend checks it and returns its own session.
  Future<void> _withGoogle() async {
    if (_google || sending) return;
    setState(() {
      _google = true;
      _googleError = '';
    });
    try {
      final token = await googleIdToken();
      final user = await signInWithGoogle(token);
      widget.onSignedIn(user);
    } on GoogleCancelled {
      if (mounted) setState(() => _google = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _googleError = _messageOf(e, "Google sign-in didn't work. Try again.");
          _google = false;
        });
      }
    }
  }

  void _submit() {
    // No email typed yet: open the email screen. Otherwise send the code straight away.
    if (widget.email.text.trim().isEmpty) return widget.onEmailScreen();
    send(widget.email.text);
  }

  void _open(String path) => launchUrl(Uri.parse('$_siteForLinks$path'), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final link = body(11.5, weight: FontWeight.w600, color: P.cream.withValues(alpha: .85)).copyWith(decoration: TextDecoration.underline, decorationColor: P.cream.withValues(alpha: .85));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const AuthTitle(title: 'Welcome to Panchayat', sub: Text('Sign in or create an account to continue.')),
      if (widget.notice != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: P.coral.withValues(alpha: .12), borderRadius: BorderRadius.circular(14), border: Border.all(color: P.coral.withValues(alpha: .35))),
          child: Text(widget.notice!, style: body(13)),
        ),
      ],
      const SizedBox(height: 24),
      if (googleAvailable)
        GoogleButton(onPressed: _withGoogle, busy: _google, disabled: sending)
      else ...[
        const GoogleButton(disabled: true),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text("Google sign-in isn't available here. Use your email.", textAlign: TextAlign.center, style: body(11.5, weight: FontWeight.w600, color: authErrorRed)),
        ),
      ],
      const SizedBox(height: 6),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 18),
        child: Text(_googleError, textAlign: TextAlign.center, style: body(12, weight: FontWeight.w600, color: authErrorRed)),
      ),
      const SizedBox(height: 4),
      const OrDivider(),
      AuthField(
        label: 'Email',
        icon: LucideIcons.mail,
        error: sendError,
        child: _EmailInput(controller: widget.email, onEdit: clearSendError, onSubmit: _submit),
      ),
      const SizedBox(height: 8),
      AuthButton(onPressed: _submit, loading: sending, disabled: _google, child: const IconLabel(LucideIcons.mail, 'Continue with Email')),
      const SizedBox(height: 24),
      Text.rich(
        TextSpan(children: [
          const TextSpan(text: 'By continuing, you agree to our '),
          TextSpan(text: 'Terms of Service', style: link, recognizer: TapGestureRecognizer()..onTap = () => _open('/terms')),
          const TextSpan(text: ' and '),
          TextSpan(text: 'Privacy Policy', style: link, recognizer: TapGestureRecognizer()..onTap = () => _open('/privacy')),
          const TextSpan(text: '.'),
        ]),
        textAlign: TextAlign.center,
        style: body(11.5, color: P.muted, height: 1.6),
      ),
      const SizedBox(height: 24),
    ]);
  }
}

class _EmailStep extends StatefulWidget {
  final TextEditingController email;
  final void Function(String email, int resendIn, String message) onCodeSent;
  final VoidCallback onBack;
  const _EmailStep({super.key, required this.email, required this.onCodeSent, required this.onBack});

  @override
  State<_EmailStep> createState() => _EmailStepState();
}

class _EmailStepState extends State<_EmailStep> with _SendCode {
  @override
  void Function(String, int, String) get onCodeSent => widget.onCodeSent;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const AuthTitle(title: 'Continue with Email', sub: Text('Enter your email address to receive a verification code.')),
        AuthField(
          label: 'Email',
          icon: LucideIcons.mail,
          error: sendError,
          child: _EmailInput(controller: widget.email, autofocus: true, onEdit: clearSendError, onSubmit: () => send(widget.email.text)),
        ),
        const SizedBox(height: 8),
        AuthButton.text('Continue', onPressed: () => send(widget.email.text), loading: sending),
        const SizedBox(height: 12),
        AuthButton.text('Back', tone: AuthTone.soft, onPressed: widget.onBack, disabled: sending),
        const SizedBox(height: 24),
      ]);
}

enum _Verify { idle, verifying, verified }

class _OtpStep extends StatefulWidget {
  final String email;
  final String sentNote;
  final DateTime resendAt;
  final ValueChanged<DateTime> onResendAt;
  final VoidCallback onChangeEmail;
  final ValueChanged<AuthUser> onVerified;
  const _OtpStep({
    super.key,
    required this.email,
    required this.sentNote,
    required this.resendAt,
    required this.onResendAt,
    required this.onChangeEmail,
    required this.onVerified,
  });

  @override
  State<_OtpStep> createState() => _OtpStepState();
}

class _OtpStepState extends State<_OtpStep> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  _Verify _state = _Verify.idle;
  String _error = '';
  late String _note = widget.sentNote;
  bool _resending = false;
  DateTime? _verifyWaitUntil;
  late DateTime _resendAt = widget.resendAt;
  Timer? _tick;

  int get _left => (_resendAt.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(0, 1 << 30);

  @override
  void initState() {
    super.initState();
    _startTick();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startTick() {
    _tick?.cancel();
    if (_left <= 0) return;
    _tick = Timer.periodic(const Duration(milliseconds: 250), (t) {
      if (!mounted) return t.cancel();
      setState(() {});
      if (_left <= 0) t.cancel();
    });
  }

  void _setResendAt(DateTime t) {
    _resendAt = t;
    widget.onResendAt(t);
    _startTick();
  }

  Future<void> _verify([String? value]) async {
    final code = value ?? _code.text;
    if (_state != _Verify.idle) return;
    if (!RegExp(r'^\d+$').hasMatch(code) || code.length < otpLength) return setState(() => _error = 'Enter all $otpLength digits');
    // Told to wait (429): no call until that time has passed
    if (_verifyWaitUntil != null && DateTime.now().isBefore(_verifyWaitUntil!)) return setState(() => _error = _waitText(_verifyWaitUntil!));
    setState(() {
      _error = '';
      _note = '';
      _state = _Verify.verifying;
    });
    try {
      final user = await verifyEmailCode(widget.email, code);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _state = _Verify.verified);
      _focus.unfocus();
      widget.onVerified(user);
    } catch (e) {
      if (!mounted) return;
      _verifyWaitUntil = _blockedUntil(e);
      // Wrong, expired or too many tries: the backend's message says which
      setState(() {
        _state = _Verify.idle;
        _error = _messageOf(e, "Couldn't verify the code. Try again.");
      });
      HapticFeedback.heavyImpact();
    }
  }

  Future<void> _resend() async {
    if (_left > 0 || _resending || _state != _Verify.idle) return;
    setState(() {
      _resending = true;
      _error = '';
    });
    try {
      final r = await requestEmailCode(widget.email);
      if (!mounted) return;
      _setResendAt(DateTime.now().add(Duration(seconds: r.resendIn)));
      _code.clear();
      setState(() => _note = r.message.isNotEmpty ? r.message : 'We sent a new code.');
    } catch (e) {
      if (!mounted) return;
      // Told to wait (429): the Resend countdown shows it, and there's no call until it ends
      final until = _blockedUntil(e);
      if (until != null) _setResendAt(until);
      setState(() => _error = _messageOf(e, "Couldn't send a new code. Try again."));
    }
    if (mounted) setState(() => _resending = false);
  }

  @override
  Widget build(BuildContext context) {
    final left = _left;
    final mm = '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
    final busy = _state != _Verify.idle;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AuthTitle(
        title: 'Verify your email',
        sub: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Enter the 6-digit verification code.'),
          const SizedBox(height: 4),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
            Text.rich(TextSpan(children: [
              const TextSpan(text: 'Sent to '),
              TextSpan(text: maskEmail(widget.email), style: body(13.5, weight: FontWeight.w600)),
            ])),
            GestureDetector(
              onTap: busy ? null : widget.onChangeEmail,
              child: Opacity(opacity: busy ? .5 : 1, child: Text('Change email', style: body(13.5, weight: FontWeight.w700, color: P.gold))),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 24),
      OtpBoxes(
        controller: _code,
        focusNode: _focus,
        length: otpLength,
        invalid: _error.isNotEmpty,
        disabled: busy,
        onChanged: (_) {
          if (_error.isNotEmpty) setState(() => _error = '');
        },
        onComplete: (v) => _verify(v),
      ),
      const SizedBox(height: 8),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 18),
        child: Text(_error.isNotEmpty ? _error : _note, style: body(12, weight: FontWeight.w600, color: _error.isNotEmpty ? authErrorRed : authOkGreen)),
      ),
      const SizedBox(height: 20),
      AuthButton(
        onPressed: () => _verify(),
        tone: _state == _Verify.verified ? AuthTone.gold : AuthTone.coral,
        loading: _state == _Verify.verifying,
        disabled: _state == _Verify.verified,
        child: _state == _Verify.verified ? const IconLabel(LucideIcons.check, 'Verified', size: 20) : const Text('Verify'),
      ),
      const SizedBox(height: 16),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text("Didn't get it?", style: body(13, color: P.muted)),
        const SizedBox(width: 6),
        if (left > 0)
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Resend OTP in '),
              TextSpan(text: mm, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            ]),
            style: body(13, weight: FontWeight.w600, color: P.cream.withValues(alpha: .6)),
          )
        else
          GestureDetector(
            onTap: _resending || busy ? null : _resend,
            child: Opacity(
              opacity: _resending || busy ? .5 : 1,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _resending
                    ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: P.gold))
                    : Icon(LucideIcons.rotateCw, size: 14, color: P.gold),
                const SizedBox(width: 4),
                Text(_resending ? 'Sending…' : 'Resend OTP', style: body(13, weight: FontWeight.w700, color: P.gold)),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 20),
      AuthButton.text('Back', tone: AuthTone.soft, onPressed: widget.onChangeEmail, disabled: busy),
      const SizedBox(height: 24),
    ]);
  }
}

class _SuccessStep extends StatelessWidget {
  final AuthUser user;
  const _SuccessStep({super.key, required this.user});

  static const _method = {AuthMethod.google: 'Google', AuthMethod.apple: 'Apple', AuthMethod.email: 'email'};

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 32),
          child: Column(children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutBack,
              builder: (_, t, c) => Opacity(opacity: t.clamp(0, 1), child: Transform.scale(scale: .4 + .6 * t, child: c)),
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.gold, P.coral]),
                  boxShadow: [BoxShadow(color: Color(0xCCFFBE50), offset: Offset(0, 12), blurRadius: 40, spreadRadius: -12)],
                ),
                child: Icon(LucideIcons.check, size: 40, color: P.ink, weight: 800),
              ),
            ),
            const SizedBox(height: 20),
            Text("You're signed in", style: display(24, weight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: 'With ${_method[user.method]} as '),
                TextSpan(text: user.email, style: body(13.5, weight: FontWeight.w600)),
              ]),
              textAlign: TextAlign.center,
              style: body(13.5, color: P.muted),
            ),
            const SizedBox(height: 24),
            Text('Opening Panchayat…', style: body(12, color: P.muted.withValues(alpha: .8))),
          ]),
        ),
      );
}
