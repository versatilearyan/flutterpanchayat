/// Refer & earn (components/rewards/ReferScreen.tsx): your invite link with WhatsApp and Share, how many friends
/// joined and what you earned, how it works, and each friend's progress. Someone who joined with a link sees their
/// own tasks on top.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart';

int _n(dynamic v) => numOf(v)?.toInt() ?? 0;
String _hrs(int m) => m % 60 == 0 ? '${m ~/ 60} ghante' : '$m min';
int? _daysLeft(String? iso) {
  final t = iso == null ? null : DateTime.tryParse(iso);
  if (t == null) return null;
  final d = (t.difference(DateTime.now()).inHours / 24).ceil();
  return d < 0 ? 0 : d;
}

class _Progress {
  final int activeDaysDone, activeDays, activeMinutes, todayActiveMinutes, roomDaysDone, roomDays, roomMinutes, todayRoomMinutes;
  final bool hasRoom;
  final String? deadline;
  _Progress(Map<String, dynamic> o)
      : activeDaysDone = _n(o['activeDaysDone']),
        activeDays = _n(o['activeDays']),
        activeMinutes = _n(o['activeMinutes']),
        todayActiveMinutes = _n(o['todayActiveMinutes']),
        hasRoom = o['hasRoom'] == true,
        roomDaysDone = _n(o['roomDaysDone']),
        roomDays = _n(o['roomDays']),
        roomMinutes = _n(o['roomMinutes']),
        todayRoomMinutes = _n(o['todayRoomMinutes']),
        deadline = str(o['deadline']);
}

class ReferScreen extends StatefulWidget {
  const ReferScreen({super.key});

  @override
  State<ReferScreen> createState() => _ReferScreenState();
}

class _ReferScreenState extends State<ReferScreen> {
  Map<String, dynamic>? _d;
  Map<String, dynamic>? _my;

  @override
  void initState() {
    super.initState();
    Api.instance.call('/api/v1/referrals/me', auth: true, forbiddenIsAccess: true).then((v) => mounted ? setState(() => _d = obj(v) ?? {}) : null, onError: (e) {
      if (mounted) showToast(context, errText(e));
    });
    Api.instance.call('/api/v1/referrals/my-tasks', auth: true, forbiddenIsAccess: true).then((v) => mounted ? setState(() => _my = obj(v)) : null, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final t = obj(d?['tasks']);
    final withTasks = t?['enabled'] == true;
    final reward = _n(d?['reward']), gift = _n(d?['welcomeGift']);
    final on = d?['enabled'] != false && reward > 0;
    final link = str(d?['link']);
    final text = d == null
        ? ''
        : 'Namaste! 🙏 Join me on Panchayat: voice rooms, games, gifts and more.${gift > 0 ? ' Use my link and get a ${inr(gift)}-coin welcome red packet 🧧' : ' Use my link to join.'}\n$link';
    final steps = <(IconData, String, String?, bool)>[
      (LucideIcons.share2, 'Share your link', 'On WhatsApp or anywhere', false),
      (LucideIcons.userPlus, 'Your friend joins', gift > 0 ? 'Signs up with your link and gets a ${inr(gift)}-coin welcome red packet 🧧' : 'Signs up with your link and sets up their profile', false),
      if (on && withTasks) ...[
        if (_n(t!['activeDays']) > 0) (LucideIcons.smartphone, 'Active ${_hrs(_n(t['activeMinutes']))} a day', 'Uses Panchayat ${_hrs(_n(t['activeMinutes']))} a day on ${_n(t['activeDays'])} days', false),
        (LucideIcons.mic, 'Makes their own voice room', 'Creates a room from the Rooms tab', false),
        if (_n(t['roomDays']) > 0) (LucideIcons.radio, '${_hrs(_n(t['roomMinutes']))} a day in their room', 'Keeps their room live and stays in it ${_hrs(_n(t['roomMinutes']))} a day on ${_n(t['roomDays'])} days', false),
      ],
      on
          ? (LucideIcons.gift, 'You get ${inr(reward)} coins', withTasks ? 'Added to your wallet as soon as your friend finishes. No limit on friends!' : 'Added to your wallet right away. No limit on friends!', true)
          : (LucideIcons.gift, 'They join the fun', 'Rewards for invites are paused right now', true),
    ];
    final friends = listOf(d?['friends']).map((f) => obj(f) ?? const <String, dynamic>{}).toList();
    final my = _my;
    final myProgress = obj(my?['progress']);

    return Scaffold(
      backgroundColor: P.ink2,
      body: Container(
        decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(0, -1), radius: 1.3, colors: [P.maroonTop, P.surface2, P.ink2], stops: [0, .42, 1])),
        child: SafeArea(
          bottom: false,
          child: Column(children: [
            SizedBox(
              height: 52,
              child: Row(children: [
                IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(LucideIcons.chevronLeft, size: 26, color: P.cream)),
                Expanded(child: Text('Refer & earn', textAlign: TextAlign.center, style: display(18))),
                const SizedBox(width: 48),
              ]),
            ),
            Expanded(
              child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 40 + MediaQuery.paddingOf(context).bottom), children: [
                if (str(my?['status']) == 'PENDING' && myProgress != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1F3A2A), P.surface2, P.surface2]),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0x4D4ADE80)),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Apne dost ko coins dilao 🎁', style: display(16)),
                      const SizedBox(height: 2),
                      Text.rich(TextSpan(style: body(12.5, color: P.cream.withValues(alpha: .75)), children: [
                        const TextSpan(text: 'Aap '),
                        TextSpan(text: str(my?['inviter']) ?? 'apne dost', style: body(12.5, weight: FontWeight.w700)),
                        const TextSpan(text: ' ke link se aaye ho. Ye tasks poore karo, unhe coins mil jayenge.'),
                      ])),
                      _Steps(_Progress(myProgress)),
                    ]),
                  ),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.maroonTop, P.surface2, P.surface]),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: P.gold.withValues(alpha: .35)),
                  ),
                  child: Column(children: [
                    const _Wiggle(),
                    const SizedBox(height: 12),
                    ShaderMask(
                      shaderCallback: (r) => LinearGradient(colors: [P.cream, P.cream.withValues(alpha: .72)]).createShader(r),
                      child: Text(d != null ? (on ? 'Get ${inr(reward)} coins' : 'Invite your friends') : 'Refer & earn', textAlign: TextAlign.center, style: display(24, color: Colors.white)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      on
                          ? withTasks
                              ? 'for every friend who joins with your link and finishes the tasks. No limit!'
                              : 'for every friend who joins Panchayat with your link. No limit!'
                          : d != null
                              ? 'Share Panchayat with your friends. Rewards for invites are paused right now.'
                              : '',
                      textAlign: TextAlign.center,
                      style: body(13, color: P.cream.withValues(alpha: .8)),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .2))),
                      child: Row(children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(link ?? 'Loading…', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Courier', fontSize: 12.5, color: P.cream.withValues(alpha: 0.9))),
                          ),
                        ),
                        GestureDetector(
                          onTap: link == null
                              ? null
                              : () {
                                  Clipboard.setData(ClipboardData(text: link));
                                  showToast(context, 'Link copied!');
                                },
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(color: P.fg(.1), borderRadius: BorderRadius.circular(12)),
                            child: Row(children: [Icon(LucideIcons.copy, size: 16, color: P.cream), const SizedBox(width: 4), Text('Copy', style: body(12.5, weight: FontWeight.w700))]),
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: _BigBtn(
                          label: 'WhatsApp',
                          icon: LucideIcons.messageCircle,
                          color: const Color(0xFF25D366),
                          onTap: link == null ? null : () => launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _BigBtn(
                          label: 'Share',
                          icon: LucideIcons.share2,
                          gradient: LinearGradient(colors: [P.coral, P.gold]),
                          onTap: link == null ? null : () => SharePlus.instance.share(ShareParams(text: text, subject: 'Panchayat')),
                        ),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _Stat(icon: LucideIcons.users, value: d == null ? '–' : '${_n(d['count'])}', label: 'Friends joined')),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Stat(
                      icon: LucideIcons.gift,
                      value: d == null ? '–' : inr(_n(d['earned'])),
                      label: 'Coins earned',
                      coin: true,
                      extra: _n(d?['pending']) > 0 ? '+${inr(_n(d!['pending']))} pending' : null,
                    ),
                  ),
                ]),
                const SizedBox(height: 24),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text('How it works', style: display(17, weight: FontWeight.w700))),
                if (on && withTasks)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
                    child: Text('Your friend has ${_n(t!['deadlineDays'])} days to finish the steps. Coins come the moment the last one is done.', style: body(12, color: P.muted)),
                  ),
                const SizedBox(height: 12),
                for (final (i, s) in steps.indexed)
                  IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      SizedBox(
                        width: 40,
                        child: Column(children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: s.$4 ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFD36B), Color(0xFFE39B2D)]) : null,
                              color: s.$4 ? null : P.surface2,
                              border: Border.all(color: s.$4 ? P.gold : P.gold.withValues(alpha: .3)),
                            ),
                            child: Icon(s.$1, size: 18, color: s.$4 ? P.ink : P.gold),
                          ),
                          if (i < steps.length - 1)
                            Expanded(child: Container(width: 2, decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.gold.withValues(alpha: .5), P.gold.withValues(alpha: .1)])))),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Container(
                          margin: EdgeInsets.only(bottom: i < steps.length - 1 ? 12 : 0),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: s.$4 ? P.gold.withValues(alpha: .1) : Colors.black.withValues(alpha: .25),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: s.$4 ? P.gold.withValues(alpha: .3) : P.gold.withValues(alpha: .1)),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text.rich(TextSpan(children: [
                              TextSpan(text: 'STEP ${i + 1}  ', style: body(11, weight: FontWeight.w800, color: P.gold.withValues(alpha: .8))),
                              TextSpan(text: s.$2, style: body(13.5, weight: FontWeight.w700)),
                            ])),
                            if (s.$3 != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(s.$3!, style: body(12, color: P.cream.withValues(alpha: .65), height: 1.3))),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                if (friends.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text('Your friends', style: display(17, weight: FontWeight.w700))),
                  const SizedBox(height: 8),
                  for (final f in friends) _friendRow(f, reward),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _friendRow(Map<String, dynamic> f, int reward) {
    final status = str(f['status']);
    final r = _n(f['reward']);
    final progress = obj(f['progress']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [P.surface2.withValues(alpha: .95), P.surface.withValues(alpha: .95)]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: P.gold.withValues(alpha: .15)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(url: mediaSrc(f['avatarUrl']), size: 40),
          const SizedBox(width: 12),
          Expanded(child: Text(str(f['name']) ?? 'A friend', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600))),
          if (status == 'PENDING')
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
              child: Row(children: [
                Icon(LucideIcons.clock, size: 14, color: P.gold),
                const SizedBox(width: 4),
                const CoinIcon(size: 14),
                const SizedBox(width: 4),
                Text(inr(r > 0 ? r : reward), style: body(11.5, weight: FontWeight.w700, color: P.gold)),
              ]),
            )
          else if (status == 'EXPIRED')
            Text('Time over', style: body(11.5, weight: FontWeight.w600, color: P.muted))
          else if (status == 'NONE' || r == 0)
            Text('No reward', style: body(11.5, weight: FontWeight.w600, color: P.muted))
          else
            Row(children: [Text('+', style: body(12.5, weight: FontWeight.w700, color: P.gold)), const CoinIcon(size: 14), const SizedBox(width: 4), Text(inr(r), style: body(12.5, weight: FontWeight.w700, color: P.gold))]),
        ]),
        if (status == 'PENDING' && progress != null) Padding(padding: const EdgeInsets.only(left: 52), child: _Steps(_Progress(progress))),
      ]),
    );
  }
}

class _Steps extends StatelessWidget {
  final _Progress p;
  const _Steps(this.p);

  @override
  Widget build(BuildContext context) {
    final rows = <(bool, String, String?)>[
      if (p.activeDays > 0)
        (
          p.activeDaysDone >= p.activeDays,
          '${p.activeDays} din, roz ${_hrs(p.activeMinutes)} active (${p.activeDaysDone}/${p.activeDays})',
          'Aaj: ${_hrs(p.todayActiveMinutes.clamp(0, p.activeMinutes))} / ${_hrs(p.activeMinutes)}',
        ),
      (p.hasRoom, 'Apna voice room banao', null),
      if (p.roomDays > 0)
        (
          p.roomDaysDone >= p.roomDays,
          '${p.roomDays} din, roz ${_hrs(p.roomMinutes)} apne room mein (${p.roomDaysDone}/${p.roomDays})',
          'Aaj: ${_hrs(p.todayRoomMinutes.clamp(0, p.roomMinutes))} / ${_hrs(p.roomMinutes)}',
        ),
    ];
    final left = _daysLeft(p.deadline);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(r.$1 ? LucideIcons.circleCheck : LucideIcons.circle, size: 16, color: r.$1 ? const Color(0xFF4ADE80) : P.cream.withValues(alpha: .4)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$2, style: body(12.5, color: r.$1 ? P.cream.withValues(alpha: .6) : P.cream.withValues(alpha: .9)).copyWith(decoration: r.$1 ? TextDecoration.lineThrough : null)),
                  if (!r.$1 && r.$3 != null) Text(r.$3!, style: body(11, color: P.muted)),
                ]),
              ),
            ]),
          ),
        if (left != null)
          Row(children: [Icon(LucideIcons.clock, size: 14, color: P.gold.withValues(alpha: .8)), const SizedBox(width: 4), Text('$left din baaki', style: body(11, color: P.gold.withValues(alpha: .8)))]),
      ]),
    );
  }
}

class _Wiggle extends StatefulWidget {
  const _Wiggle();

  @override
  State<_Wiggle> createState() => _WiggleState();
}

class _WiggleState extends State<_Wiggle> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final v = _c.value;
          final a = v < .33 ? -.1 * (v / .33) : v < .66 ? -.1 + .2 * ((v - .33) / .33) : .1 - .1 * ((v - .66) / .34);
          return Transform.rotate(angle: a, child: child);
        },
        child: Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF3B3B), P.surface2]),
            boxShadow: const [BoxShadow(color: Color(0xB3FF3B3B), blurRadius: 30, offset: Offset(0, 10), spreadRadius: -8)],
          ),
          child: const Text('🧧', style: TextStyle(fontSize: 30)),
        ),
      );
}

class _BigBtn extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color? color;
  final Gradient? gradient;
  final VoidCallback? onTap;
  const _BigBtn({required this.label, required this.icon, this.color, this.gradient, this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Container(
            height: 48,
            decoration: BoxDecoration(color: color, gradient: gradient, borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 20, color: Colors.white), const SizedBox(width: 8), Text(label, style: body(14, weight: FontWeight.w800, color: Colors.white))]),
          ),
        ),
      );
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String value, label;
  final bool coin;
  final String? extra;
  const _Stat({required this.icon, required this.value, required this.label, this.coin = false, this.extra});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.surface2.withValues(alpha: .95), P.surface.withValues(alpha: .95)]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: P.gold.withValues(alpha: .15)),
        ),
        child: Column(children: [
          Icon(icon, size: 20, color: P.gold),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (coin) ...[const CoinIcon(size: 20), const SizedBox(width: 4)],
            Text(value, style: display(22, color: coin ? P.gold : P.cream)),
          ]),
          Text(label, style: body(11, color: P.muted)),
          if (extra != null) Text(extra!, style: body(10.5, color: P.gold.withValues(alpha: .8))),
        ]),
      );
}

/// What Refer & earn pays right now (lib/api/referral-rates.ts): the inviter's coins per friend and the new user's
/// welcome red packet. Kept for a minute.
typedef ReferralRates = ({bool enabled, int reward, int welcomeGift, int codeBonus});
ReferralRates? _rates;
DateTime? _ratesAt;

Future<ReferralRates?> referralRates() async {
  if (_rates != null && DateTime.now().difference(_ratesAt!) < const Duration(minutes: 1)) return _rates;
  try {
    final d = obj(await Api.instance.call('/api/v1/referrals/rates', auth: true, forbiddenIsAccess: true)) ?? const {};
    int n(dynamic v) => max(0, numOf(v)?.toInt() ?? 0);
    _rates = (enabled: d['enabled'] != false, reward: n(d['reward']), welcomeGift: n(d['welcomeGift']), codeBonus: n(d['codeBonus']));
    _ratesAt = DateTime.now();
    return _rates;
  } catch (_) {
    return null;
  }
}

/// A referral code to send once the profile is finished (an invite link opened the app: panchayat://?ref=1234567).
const _refKey = 'panchayat-ref';
Future<void> rememberReferral(String code) async {
  if (RegExp(r'^\d{4,12}$').hasMatch(code)) await (await SharedPreferences.getInstance()).setString(_refKey, code);
}

/// The friend's code kept on this phone (from an invite link or the sign-up form), or ''.
Future<String> rememberedReferral() async => (await SharedPreferences.getInstance()).getString(_refKey) ?? '';

/// Forget the kept code (the sign-up form's box was emptied).
Future<void> forgetReferral() async => (await SharedPreferences.getInstance()).remove(_refKey);

/// The sign-up form's "Referral code" box, checked before the profile is saved: null when it's a real friend's code,
/// else what to show under the box.
Future<String?> checkReferral(String code) async {
  try {
    final d = obj(await Api.instance.call('/api/v1/referrals/check?code=${Uri.encodeQueryComponent(code)}', auth: true, forbiddenIsAccess: true)) ?? const {};
    return d['valid'] == true ? null : (str(d['message']) ?? 'Ye referral code sahi nahi hai.');
  } catch (e) {
    return e is ApiError && e.message.isNotEmpty ? e.message : "Couldn't check the code. Try again.";
  }
}

/// Signed up with a finished profile: tell the server who invited you (POST /referrals/apply, once).
Future<void> applyRememberedReferral() async {
  final prefs = await SharedPreferences.getInstance();
  final code = prefs.getString(_refKey);
  if (code == null) return;
  try {
    await Api.instance.call('/api/v1/referrals/apply', method: 'POST', auth: true, body: {'code': code}, forbiddenIsAccess: true);
  } catch (_) {
    /* the server decides whether it counts */
  } finally {
    await prefs.remove(_refKey);
  }
}
