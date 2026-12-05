/// After the first sign-in: name, gender and date of birth (POST /auth/complete-profile), same fields as the web app.
library;

import 'package:flutter/material.dart';

import '../api/client.dart';
import '../main.dart';
import '../theme.dart';

class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _name = TextEditingController();
  String? _gender;
  DateTime? _dob;
  bool _busy = false;
  String? _error;

  String _iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year - 18, now.month, now.day),
      firstDate: DateTime(1920),
      lastDate: now,
    );
    if (d != null) setState(() => _dob = d);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Enter your name');
    if (_gender == null) return setState(() => _error = 'Pick male or female');
    if (_dob == null) return setState(() => _error = 'Pick your date of birth');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SessionScope.of(context).completeProfile(name: name, gender: _gender!, dob: _iso(_dob!));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.fields.values.isNotEmpty ? e.fields.values.first : e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
            const SizedBox(height: 24),
            FoilText('Apna parichay do', style: display(28, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text('Just once, so people in rooms know who you are.', style: body(14, color: P.muted)),
            const SizedBox(height: 24),
            TextField(controller: _name, maxLength: 40, style: body(15), decoration: const InputDecoration(hintText: 'Your name', counterText: '')),
            const SizedBox(height: 14),
            Row(children: [
              for (final g in const ['male', 'female']) ...[
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _gender = g),
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _gender == g ? P.wine : P.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _gender == g ? P.gold : P.line, width: _gender == g ? 1.5 : 1),
                      ),
                      child: Text(g == 'male' ? 'Male' : 'Female', style: body(15, weight: FontWeight.w700, color: _gender == g ? P.gold : P.cream)),
                    ),
                  ),
                ),
                if (g == 'male') const SizedBox(width: 12),
              ],
            ]),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: _pickDob,
              child: Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                child: Text(_dob == null ? 'Date of birth' : _iso(_dob!), style: body(15, color: _dob == null ? P.muted : P.cream)),
              ),
            ),
            if (_error != null) ...[const SizedBox(height: 14), Text(_error!, style: body(13, color: P.coral))],
            const SizedBox(height: 24),
            GoldButton('Continue', onPressed: _save, busy: _busy, expand: true),
          ]),
        ),
      );
}
