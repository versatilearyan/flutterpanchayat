/// Sarpanch's daily red packet and the locked prize (components/rewards/DailyGift.tsx).
///  - While the app is open it tells the server once a minute (POST /api/v1/daily-gift/ping): the "active time" the
///    locked prize counts.
///  - Today's red packet pops up by itself once a day (not over a room): tap it, it opens and the coins fly out.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/client.dart';
import '../../main.dart';
import '../../state/room_session.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/kit.dart';
import '../chat_screen.dart';

class DailyBonus {
  final bool enabled, unlocked, claimed;
  final int coins, daysRequired, daysDone, minutesRequired, todayMinutes;
  const DailyBonus(this.enabled, this.coins, this.daysRequired, this.daysDone, this.minutesRequired, this.todayMinutes, this.unlocked, this.claimed);
}

class DailyGiftState {
  final bool dailyEnabled, dailyClaimed;
  final int dailyCoins;
  final DailyBonus bonus;
  const DailyGiftState(this.dailyEnabled, this.dailyCoins, this.dailyClaimed, this.bonus);

  static DailyGiftState read(dynamic raw) {
    final o = obj(raw) ?? const {};
    final b = obj(o['bonus']) ?? const {};
    int n(dynamic v, [int d = 0]) => numOf(v)?.toInt() ?? d;
    return DailyGiftState(
      o['dailyEnabled'] == true,
      n(o['dailyCoins']),
      o['dailyClaimed'] == true,
      DailyBonus(b['enabled'] == true, n(b['coins']), n(b['daysRequired'], 7), n(b['daysDone']), n(b['minutesRequired'], 120), n(b['todayMinutes']), b['unlocked'] == true, b['claimed'] == true),
    );
  }
}

Future<DailyGiftState> getDailyGift() async => DailyGiftState.read(await Api.instance.call('/api/v1/daily-gift', auth: true, forbiddenIsAccess: true));

/// Opens the red packet sheet (Sarpanch chat buttons and the pop-up use this).
Future<void> openDailyGift(BuildContext context) async {
  try {
    final st = await getDailyGift();
    if (!context.mounted) return;
    await _show(context, st);
  } catch (_) {
    if (context.mounted) showToast(context, 'Abhi nahi khul paya. Thodi der baad dekho.');
  }
}

Future<void> _show(BuildContext context, DailyGiftState st) => showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: .75),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (c, _, _) => _DailyGift(initial: st),
      transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    );

/// Sits in the shell: pings once a minute and pops today's packet up once a day.
class DailyGiftPinger extends StatefulWidget {
  final Widget child;
  const DailyGiftPinger({super.key, required this.child});

  @override
  State<DailyGiftPinger> createState() => _DailyGiftPingerState();
}

class _DailyGiftPingerState extends State<DailyGiftPinger> with WidgetsBindingObserver {
  Timer? _first, _every;
  bool _front = true, _pending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _first = Timer(const Duration(seconds: 4), _ping);
    _every = Timer.periodic(const Duration(minutes: 1), (_) => _ping());
    RoomSession.current.addListener(_maybePop);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    RoomSession.current.removeListener(_maybePop);
    _first?.cancel();
    _every?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) => _front = s == AppLifecycleState.resumed;

  Future<void> _ping() async {
    if (!_front) return;
    try {
      final s = DailyGiftState.read(await Api.instance.call('/api/v1/daily-gift/ping', method: 'POST', auth: true, body: const {}, forbiddenIsAccess: true));
      if (s.dailyEnabled && s.dailyCoins > 0 && !s.dailyClaimed) {
        _pending = true;
        _maybePop(s);
      }
    } catch (_) {/* the next minute tries again */}
  }

  Future<void> _maybePop([DailyGiftState? st]) async {
    if (!_pending || RoomSession.current.value != null || !mounted) return;
    final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final key = 'panchayat-daily-popup-${now.year}-${now.month}-${now.day}';
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(key) == true) return;
    await prefs.setBool(key, true);
    _pending = false;
    if (!mounted) return;
    try {
      final s = st ?? await getDailyGift();
      if (mounted) await _show(context, s);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _DailyGift extends StatefulWidget {
  final DailyGiftState initial;
  const _DailyGift({required this.initial});

  @override
  State<_DailyGift> createState() => _DailyGiftState();
}

class _DailyGiftState extends State<_DailyGift> with TickerProviderStateMixin {
  late DailyGiftState _st = widget.initial;
  String? _busy;
  int? _won;
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void dispose() {
    _pulse.dispose();
    _shake.dispose();
    _burst.dispose();
    super.dispose();
  }

  Future<void> _claim(String which) async {
    if (_busy != null) return;
    setState(() => _busy = which);
    try {
      if (which == 'daily') _shake.forward(from: 0);
      final r = obj(await Api.instance.call(which == 'daily' ? '/api/v1/daily-gift/claim' : '/api/v1/daily-gift/bonus/claim', method: 'POST', auth: true, body: const {}, forbiddenIsAccess: true));
      if (which == 'daily') await Future.delayed(const Duration(milliseconds: 700));
      final st = await getDailyGift();
      if (!mounted) return;
      setState(() => (_won = numOf(r?['amount'])?.toInt() ?? 0, _st = st));
      _burst.forward(from: 0);
      SessionScope.read(context).refreshCoins();
    } catch (e) {
      if (mounted) showToast(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _st, b = st.bonus;
    final opened = _won != null || st.dailyClaimed;
    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (st.dailyEnabled) ...[
                  Text('🙏 Sarpanch ne aaj ka red packet bheja', style: display(14, weight: FontWeight.w700, color: P.gold)),
                  const SizedBox(height: 16),
                  AnimatedBuilder(
                    animation: Listenable.merge([_pulse, _shake]),
                    builder: (_, child) {
                      double scale, rot = 0;
                      if (_shake.isAnimating) {
                        final t = _shake.value;
                        scale = 1 + .15 * sin(t * pi);
                        rot = sin(t * pi * 3) * .1;
                      } else if (opened) {
                        scale = .85;
                      } else {
                        scale = 1 + .04 * sin(_pulse.value * pi);
                      }
                      return Transform.rotate(angle: rot, child: Transform.scale(scale: scale, child: child));
                    },
                    child: GestureDetector(onTap: st.dailyClaimed || _busy != null ? null : () => _claim('daily'), child: _Envelope(coins: st.dailyCoins, opened: opened)),
                  ),
                  const SizedBox(height: 20),
                  if (_won != null) ...[
                    Text('+${inr(_won!)} coins!', style: display(24, color: P.gold)),
                    const SizedBox(height: 4),
                    Text('Coins aapke wallet me aa gaye 🎉', style: body(13, color: P.cream.withValues(alpha: .8))),
                  ] else
                    Text(
                      st.dailyClaimed ? 'Aaj ka khul chuka. Kal naya red packet aayega.' : _busy == 'daily' ? 'Khul raha hai…' : 'Red packet pe tap karke kholo',
                      style: body(13, color: P.cream.withValues(alpha: .8)),
                    ),
                  const SizedBox(height: 12),
                ],
                if (b.enabled) _bonusCard(b),
                if (!st.dailyEnabled && !b.enabled)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
                    child: Text('Abhi koi reward chalu nahi hai.', textAlign: TextAlign.center, style: body(13, weight: FontWeight.w700, color: Colors.white)),
                  ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: _won != null ? const LinearGradient(colors: [P.coral, P.gold]) : null,
                      color: _won != null ? null : Colors.white.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(99),
                      border: _won != null ? null : Border.all(color: Colors.white.withValues(alpha: .2)),
                    ),
                    child: Text(_won != null ? "Let's go" : st.dailyClaimed ? 'Band karo' : 'Baad mein', style: body(14, weight: FontWeight.w800, color: _won != null ? Colors.white : P.cream)),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Positioned(
          right: 16,
          top: MediaQuery.paddingOf(context).top + 12,
          child: GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: Container(width: 40, height: 40, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1)), child: const Icon(LucideIcons.x, size: 20, color: P.cream)),
          ),
        ),
        if (_won != null) Positioned.fill(child: IgnorePointer(child: _CoinBurst(_burst))),
      ]),
    );
  }

  Widget _bonusCard(DailyBonus b) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2B1A52), Color(0xFF150A2C)]),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withValues(alpha: .2)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
              child: Icon(b.unlocked ? LucideIcons.lockOpen : LucideIcons.lock, size: 24, color: b.unlocked ? const Color(0xFF7DFF9A) : const Color(0xFFFFE27A)),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Locked prize', style: display(16, weight: FontWeight.w900, color: Colors.white)),
              Row(children: [const CoinIcon(size: 16), const SizedBox(width: 4), Text('${inr(b.coins)} coins', style: body(13, weight: FontWeight.w700, color: const Color(0xFFFFE27A)))]),
            ]),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            for (var i = 0; i < b.daysRequired; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 10,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    gradient: i < b.daysDone ? const LinearGradient(colors: [Color(0xFF7DFF9A), Color(0xFF2EA44F)]) : null,
                    color: i < b.daysDone ? null : Colors.white.withValues(alpha: .15),
                  ),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 6),
          Text(b.unlocked ? 'Prize khul gaya! 🎉' : '${b.daysDone}/${b.daysRequired} din poore. ${max(0, b.daysRequired - b.daysDone)} din aur!', style: body(12.5, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .85))),
          if (!b.unlocked) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Container(
                height: 8,
                color: Colors.white.withValues(alpha: .1),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: (b.todayMinutes / max(1, b.minutesRequired)).clamp(0.0, 1.0),
                  child: Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF7AB8), Color(0xFFFFB347)]))),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text('Aaj: ${b.todayMinutes}/${b.minutesRequired} minute active. Itna rahoge to aaj ka din ginega.', style: body(11.5, color: Colors.white.withValues(alpha: .65))),
          ] else ...[
            const SizedBox(height: 12),
            GestureDetector(
              onTap: b.claimed || _busy != null ? null : () => _claim('bonus'),
              child: Opacity(
                opacity: b.claimed || _busy != null ? .6 : 1,
                child: Container(
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF7DFF9A), Color(0xFF2EA44F)]),
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: const [BoxShadow(color: Color(0xFF16672F), offset: Offset(0, 4))],
                  ),
                  child: Text(b.claimed ? 'PRIZE LE LIYA ✓' : _busy == 'bonus' ? 'KHUL RAHA HAI…' : 'PRIZE KHOLO', style: display(15, weight: FontWeight.w900, color: const Color(0xFF08260F))),
                ),
              ),
            ),
          ],
        ]),
      );
}

class _Envelope extends StatelessWidget {
  final int coins;
  final bool opened;
  const _Envelope({required this.coins, required this.opened});

  @override
  Widget build(BuildContext context) => Container(
        width: 200,
        height: 260,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF3B3B), Color(0xFFB3001B)]),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0x99FFD36E), width: 2),
          boxShadow: const [BoxShadow(color: Color(0xB3FF3B3B), blurRadius: 60, offset: Offset(0, 20), spreadRadius: -10)],
        ),
        child: Stack(children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 260 * .42,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF5252), Color(0xFFD1001F)]),
                borderRadius: BorderRadius.vertical(bottom: Radius.elliptical(100, 50)),
                boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 14, offset: Offset(0, 6))],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 260 * .34 - 32,
            child: Center(
              child: Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A8), Color(0xFFE7A93A)]),
                  border: Border.all(color: const Color(0xFFB3001B), width: 4),
                ),
                child: Text(opened ? '✓' : 'P', style: display(26, color: const Color(0xFF9A1A00))),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: Column(children: [
              Text('Daily gift', style: display(13, weight: FontWeight.w700, color: const Color(0xFFFFE9A8))),
              const SizedBox(height: 2),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [const CoinIcon(size: 20), const SizedBox(width: 4), Text(inr(coins), style: display(22, color: Colors.white))]),
            ]),
          ),
        ]),
      );
}

/// Coins bursting out of the opened packet and flying up toward the wallet.
class _CoinBurst extends StatelessWidget {
  final Animation<double> t;
  const _CoinBurst(this.t);

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return AnimatedBuilder(
      animation: t,
      builder: (_, _) => Stack(alignment: Alignment.center, children: [
        for (var i = 0; i < 16; i++)
          () {
            final a = i / 16 * pi * 2;
            final x = cos(a) * (90 + (i % 3) * 30), y = sin(a) * (70 + (i % 4) * 20) - 40;
            final v = ((t.value - (i % 5) * .03) / .97).clamp(0.0, 1.0);
            final p1 = (v / .4).clamp(0.0, 1.0), p2 = ((v - .4) / .6).clamp(0.0, 1.0);
            final dx = v < .4 ? x * p1 : x + (x * .4 - x) * p2;
            final dy = v < .4 ? y * p1 : y + (-h * .45 - y) * p2;
            final sc = v < .4 ? .3 + .9 * p1 : 1.2 - .6 * p2;
            return Transform.translate(offset: Offset(dx, dy), child: Opacity(opacity: v < .4 ? 1 : 1 - p2, child: Transform.scale(scale: sc, child: const CoinIcon(size: 32))));
          }(),
      ]),
    );
  }
}
