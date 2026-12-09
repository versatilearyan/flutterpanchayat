/// New account, last sign-in step: name, male or female, and date of birth (18+), POST /auth/complete-profile.
/// Same screen as the web app's ProfileStep in components/auth/AuthFlow.tsx.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/core/utils/format.dart' show fmtIn;
import 'package:panchayat/features/authentication/ui/auth_kit.dart';
import 'package:panchayat/features/authentication/ui/sign_in_screen.dart';
import 'package:panchayat/features/rewards/ui/refer_screen.dart' show checkReferral, forgetReferral, referralRates, rememberReferral, rememberedReferral;

/// People must be at least this old to join. Keep in step with the backend's minimum age.
const minAge = 18;
const _nameMax = 24;

String _iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Whole years between [dob] and today.
int ageOn(DateTime dob, [DateTime? today]) {
  final t = today ?? DateTime.now();
  var age = t.year - dob.year;
  if (t.month < dob.month || (t.month == dob.month && t.day < dob.day)) age -= 1;
  return age;
}

class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  late final _name = TextEditingController(text: _initialName());

  /// Optional: the friend who invited you (filled in from an invite link).
  final _ref = TextEditingController();
  String _refError = '';
  bool _refOn = true;
  int _codeBonus = 0;
  String? _gender;
  DateTime? _dob;
  bool _tried = false;
  bool _saving = false;
  String _serverError = '';
  Map<String, String> _fieldErrors = const {};

  String _initialName() {
    final n = SessionScope.read(context).profile?.fullName ?? '';
    return n.length > _nameMax ? n.substring(0, _nameMax) : n;
  }

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    referralRates().then((r) {
      if (mounted && r != null) setState(() {
          _refOn = r.enabled;
          _codeBonus = r.codeBonus;
        });
    });
    rememberedReferral().then((c) {
      if (mounted && _ref.text.isEmpty && c.isNotEmpty) _ref.text = c;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _ref.dispose();
    super.dispose();
  }

  String get _nameError => _name.text.trim().isEmpty ? 'Enter your name' : '';
  String get _genderError => _gender == null ? 'Pick one' : '';
  String get _dobError {
    final d = _dob;
    if (d == null) return 'Enter your date of birth';
    if (d.isBefore(DateTime(1920))) return 'Check the date';
    if (d.isAfter(DateTime.now())) return 'That date is in the future';
    if (ageOn(d) < minAge) return 'You need to be $minAge or older to join Panchayat';
    return '';
  }

  Future<void> _pickDob() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    final latest = DateTime(now.year - minAge, now.month, now.day);
    final d = await showDatePicker(
      context: context,
      initialDate: _dob ?? latest,
      firstDate: DateTime(1920),
      lastDate: latest,
      helpText: 'Date of birth',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: ColorScheme.light(primary: P.gold, onPrimary: P.onGold, surface: P.ink, onSurface: P.cream),
          dialogTheme: DialogThemeData(backgroundColor: P.ink),
        ),
        child: child!,
      ),
    );
    if (d != null) setState(() => _dob = d);
  }

  Future<void> _finish() async {
    setState(() => _tried = true);
    if (_saving || _nameError.isNotEmpty || _genderError.isNotEmpty || _dobError.isNotEmpty) return;
    setState(() {
      _saving = true;
      _serverError = '';
      _fieldErrors = const {};
      _refError = '';
    });
    // Checked first, so a wrong code can be fixed here; it's sent once the profile is saved (applyRememberedReferral)
    final code = _refOn ? _ref.text.trim() : '';
    if (code.isNotEmpty) {
      final bad = await checkReferral(code);
      if (!mounted) return;
      if (bad != null) {
        setState(() {
          _refError = bad;
          _saving = false;
        });
        return;
      }
      await rememberReferral(code);
    } else {
      await forgetReferral();
    }
    if (!mounted) return;
    try {
      await SessionScope.read(context).completeProfile(name: _name.text.trim(), gender: _gender!, dob: _iso(_dob!));
    } catch (e) {
      // A 401/403 has already signed out (Api.onUnauthorized); this shows everything else
      if (!mounted) return;
      setState(() {
        if (e is ApiError) _fieldErrors = e.fields;
        _serverError = e is ApiError ? e.message : "Couldn't save your profile. Try again.";
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final age = _dob == null ? null : ageOn(_dob!);
    final dob = _dob;
    return AuthShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthTitle(
            title: 'A little about you',
            sub: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Signed in as '),
                  TextSpan(
                    text: session.profile?.email ?? 'your account',
                    style: body(13.5, weight: FontWeight.w600),
                  ),
                  const TextSpan(text: '. Finish setting up your profile.'),
                ],
              ),
            ),
          ),
          AuthField(
            label: 'Your name',
            icon: LucideIcons.userRound,
            hint: '${_name.text.length}/$_nameMax',
            error: _tried ? (_nameError.isNotEmpty ? _nameError : _fieldErrors['fullName'] ?? '') : '',
            child: TextField(
              controller: _name,
              maxLength: _nameMax,
              autofillHints: const [AutofillHints.nickname],
              textCapitalization: TextCapitalization.words,
              cursorColor: P.gold,
              style: body(15),
              decoration: bareInput('What should people call you?').copyWith(counterText: ''),
            ),
          ),
          Text(
            'I AM',
            style: body(12, weight: FontWeight.w700, color: P.muted, letterSpacing: 1.68),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _genderCard('male', 'Male', '♂', const Color(0xFF3D9BFF)),
              const SizedBox(width: 12),
              _genderCard('female', 'Female', '♀', const Color(0xFFFF5C8A)),
            ],
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 18),
            child: Text(
              _tried ? (_genderError.isNotEmpty ? _genderError : _fieldErrors['gender'] ?? '') : '',
              style: body(12, weight: FontWeight.w600, color: authErrorRed),
            ),
          ),
          AuthField(
            top: 0,
            label: 'Date of birth',
            hint: age != null && age >= 0 ? '$age years' : null,
            error: _tried ? (_dobError.isNotEmpty ? _dobError : _fieldErrors['dateOfBirth'] ?? '') : '',
            onTap: _pickDob,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    dob == null ? 'dd/mm/yyyy' : '${dob.day.toString().padLeft(2, '0')}/${dob.month.toString().padLeft(2, '0')}/${dob.year}',
                    style: body(15, color: dob == null ? P.cream.withValues(alpha: .35) : P.cream),
                  ),
                ),
                Icon(LucideIcons.calendar, size: 18, color: P.cream.withValues(alpha: .5)),
              ],
            ),
          ),
          Text("You need to be $minAge or older. Your birthday isn't shown to anyone.", style: body(11.5, color: P.muted)),
          if (_refOn)
            AuthField(
              label: 'Referral code',
              icon: LucideIcons.gift,
              hint: 'Optional',
              error: _refError,
              child: TextField(
                controller: _ref,
                maxLength: 12,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => _refError.isEmpty ? null : setState(() => _refError = ''),
                cursorColor: P.gold,
                style: body(15),
                decoration: bareInput("Your friend's code").copyWith(counterText: ''),
              ),
            ),
          if (_refOn && _codeBonus > 0)
            Text(
              'Dost ka code daalo aur ${fmtIn(_codeBonus)} coins pao 🎁',
              style: body(11.5, weight: FontWeight.w700, color: P.gold),
            ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 18),
            child: Text(
              _serverError,
              textAlign: TextAlign.center,
              style: body(12, weight: FontWeight.w600, color: authErrorRed),
            ),
          ),
          const SizedBox(height: 8),
          AuthButton.text("Let's go", tone: AuthTone.gold, onPressed: _finish, loading: _saving),
          const SizedBox(height: 12),
          AuthButton.text('Use a different account', tone: AuthTone.soft, onPressed: session.signOut, disabled: _saving),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _genderCard(String id, String label, String sign, Color tint) {
    final on = _gender == id;
    return Expanded(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: on,
        button: true,
        label: label,
        child: GestureDetector(
          onTap: () => setState(() => _gender = id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: on ? tint.withValues(alpha: .133) : P.fg(.04),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: on ? tint : P.fg(.08), width: 2),
            ),
            child: Column(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
                  child: Text(
                    sign,
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white, height: 1.1),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: body(14.5, weight: FontWeight.w700, color: on ? P.cream : P.cream.withValues(alpha: .75)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
