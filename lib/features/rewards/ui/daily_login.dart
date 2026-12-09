/// Daily login calendar and the welcome red packet (components/rewards/DailyLogin.tsx, WelcomeGift.tsx,
/// RewardItemArt.tsx, lib/api/dailyLogin.ts).
///  - Daily login: 7 days of rewards set in the admin panel. Opens by itself once a day (4 s after the app opens)
///    while today's reward is waiting; Home's "Daily" shortcut and Sarpanch links open it any time.
///  - Welcome gift: Sarpanch's red packet for new users. Shows once per app run after sign-in, and from the
///    Sarpanch message's "Open red packet".
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/rewards/ui/refer_screen.dart' show applyRememberedReferral;
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';

/* ---------------------------------- data ---------------------------------- */

/// An item that comes with a reward (as the server describes it).
class RewardItem {
  final String type; // PRODUCT | GIFT | VIP
  final String? name, kind, image, animation, animationFormat;
  final int? quantity, days;
  const RewardItem({required this.type, this.name, this.kind, this.image, this.animation, this.animationFormat, this.quantity, this.days});

  static RewardItem read(dynamic raw) {
    final o = obj(raw) ?? const {};
    return RewardItem(
      type: str(o['type']) ?? 'PRODUCT',
      name: str(o['name']),
      kind: str(o['kind']),
      image: str(o['image']),
      animation: str(o['animation']),
      animationFormat: str(o['animationFormat']),
      quantity: numOf(o['quantity'])?.toInt(),
      days: o['days'] == null ? null : numOf(o['days'])?.toInt(),
    );
  }
}

/// "7 days", "Forever", or nothing.
String daysText(int? d) => d == null ? '' : d == 0 ? 'Forever' : d == 1 ? '1 day' : '$d days';

/// One line under the picture: "Frame · 7 days", "Gift ×2", "VIP · 3 days".
String rewardItemLabel(RewardItem i) {
  final qty = (i.quantity ?? 0) > 1 ? ' ×${i.quantity}' : '';
  final d = daysText(i.days);
  return '${i.kind ?? 'Item'}$qty${d.isNotEmpty ? ' · $d' : ''}';
}

class DailyLoginDay {
  final int day, coins;
  final List<RewardItem> items;
  final String state; // CLAIMED | MISSED | TODAY | UPCOMING
  const DailyLoginDay(this.day, this.coins, this.items, this.state);
  static DailyLoginDay read(dynamic raw) {
    final o = obj(raw) ?? const {};
    return DailyLoginDay(numOf(o['day'])?.toInt() ?? 0, numOf(o['coins'])?.toInt() ?? 0, _items(o['items']), str(o['state']) ?? 'UPCOMING');
  }
}

List<RewardItem> _items(dynamic v) => v is List ? v.map(RewardItem.read).toList() : const [];

class DailyLoginState {
  final bool enabled, claimedToday;
  final int? today, nextDayAt;
  final List<DailyLoginDay> days;
  final DailyLoginDay? claimed;
  const DailyLoginState({required this.enabled, this.claimedToday = false, this.today, this.nextDayAt, this.days = const [], this.claimed});

  static DailyLoginState read(dynamic raw) {
    final o = obj(raw) ?? const {};
    final c = obj(o['claimed']);
    return DailyLoginState(
      enabled: o['enabled'] == true,
      claimedToday: o['claimedToday'] == true,
      today: numOf(o['today'])?.toInt(),
      nextDayAt: numOf(o['nextDayAt'])?.toInt(),
      days: o['days'] is List ? (o['days'] as List).map(DailyLoginDay.read).toList() : const [],
      claimed: c == null ? null : DailyLoginDay(numOf(c['day'])?.toInt() ?? 0, numOf(c['coins'])?.toInt() ?? 0, _items(c['items']), 'CLAIMED'),
    );
  }

  DailyLoginDay? get todayDay {
    for (final d in days) {
      if (d.day == today) return d;
    }
    return null;
  }
}

Future<DailyLoginState> getDailyLogin() async => DailyLoginState.read(await Api.instance.call('/api/v1/daily-login', auth: true, forbiddenIsAccess: true));
Future<DailyLoginState> claimDailyLogin() async => DailyLoginState.read(await Api.instance.call('/api/v1/daily-login/claim', method: 'POST', auth: true, body: const {}, forbiddenIsAccess: true));

/// Today in India (the server's day), as yyyy-mm-dd.
String _todayKey() {
  final n = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

const _seenKey = 'panchayat-daily-login-seen-v1';
Future<bool> _seenToday() async => (await SharedPreferences.getInstance()).getString(_seenKey) == _todayKey();
Future<void> _markSeen() async => (await SharedPreferences.getInstance()).setString(_seenKey, _todayKey());

String _short(int n) {
  String f(double v) => (v * 10).round() % 10 == 0 ? v.round().toString() : v.toStringAsFixed(1);
  if (n >= 10000000) return '${f(n / 10000000)}Cr';
  if (n >= 100000) return '${f(n / 100000)}L';
  if (n >= 1000) return '${f(n / 1000)}K';
  return '$n';
}

/* --------------------------------- opening -------------------------------- */

bool _dailyOpen = false;

/// Opens the calendar (the Home shortcut and Sarpanch links). [auto]: only when today's reward is waiting and the
/// calendar wasn't already shown today.
Future<void> openDailyLogin(BuildContext context, {bool auto = false}) async {
  if (_dailyOpen) return;
  DailyLoginState s;
  try {
    s = await getDailyLogin();
  } catch (_) {
    return; // offline or signed out: try next time
  }
  if (!s.enabled || s.todayDay == null || !context.mounted) return;
  if (auto && (s.claimedToday || await _seenToday())) return;
  if (!context.mounted) return;
  _dailyOpen = true;
  try {
    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: .75),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => _DailyLoginCard(initial: s),
      transitionBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: .88, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child),
      ),
    );
  } finally {
    _dailyOpen = false;
    unawaited(_markSeen());
  }
}

/// Is the daily login calendar on, and is today's reward waiting? (Home's "Daily" shortcut and its dot.)
Future<({bool on, bool waiting})> dailyLoginStatus() async {
  try {
    final s = await getDailyLogin();
    return (on: s.enabled, waiting: s.enabled && !s.claimedToday);
  } catch (_) {
    return (on: false, waiting: false);
  }
}

class _DailyLoginCard extends StatefulWidget {
  final DailyLoginState initial;
  const _DailyLoginCard({required this.initial});

  @override
  State<_DailyLoginCard> createState() => _DailyLoginCardState();
}

class _DailyLoginCardState extends State<_DailyLoginCard> {
  late DailyLoginState _s = widget.initial;
  bool _busy = false, _justClaimed = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String get _countdown {
    final at = _s.nextDayAt;
    if (at == null) return '';
    final m = max(0, ((at - DateTime.now().millisecondsSinceEpoch) / 60000).round());
    return m >= 60 ? '${m ~/ 60}h ${m % 60}m' : '${m}m';
  }

  Future<void> _claim() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final s = await claimDailyLogin();
      if (!mounted) return;
      setState(() => (_s = s, _justClaimed = true));
      unawaited(_markSeen());
      SessionScope.read(context).refreshCoins();
      showToast(context, 'Day ${s.claimed?.day ?? ''} claimed! Rewards are in your wallet and Bag.');
    } catch (e) {
      if (!mounted) return;
      showToast(context, errOr(e, "Couldn't claim. Try again."));
      try {
        final s = await getDailyLogin();
        if (mounted) setState(() => _s = s);
      } catch (_) {}
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s, today = s.todayDay;
    if (today == null) return const SizedBox();
    // The web's compact card (DailyLogin.tsx, e6497a3): a 4-column week with day 7 two columns wide
    final rows = <List<DailyLoginDay>>[];
    var row = <DailyLoginDay>[], used = 0;
    for (final d in s.days) {
      final span = d.day == 7 ? 2 : 1;
      if (used + span > 4) {
        rows.add(row);
        row = [];
        used = 0;
      }
      row.add(d);
      used += span;
    }
    if (row.isNotEmpty) rows.add(row);
    return Material(
      color: Colors.transparent,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF1A0D14),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: P.gold.withValues(alpha: .35)),
                boxShadow: const [BoxShadow(color: Color(0xE6000000), blurRadius: 60, offset: Offset(0, 24), spreadRadius: -12)],
              ),
              child: Stack(children: [
                // soft gold light behind the header
                Positioned(
                  top: -64,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(width: 224, height: 128, decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [P.gold.withValues(alpha: .25), P.gold.withValues(alpha: 0)]))),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    Text('DAILY CHECK-IN', textAlign: TextAlign.center, style: body(10, weight: FontWeight.w800, color: P.gold.withValues(alpha: .8), letterSpacing: 2.5)),
                    const SizedBox(height: 2),
                    if (s.claimedToday)
                      Text('Day ${today.day} claimed ✓', textAlign: TextAlign.center, style: display(20, color: P.cream, height: 1.2))
                    else
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('Day ', style: display(20, color: P.cream, height: 1.2)),
                        FoilText('${today.day}', style: display(20, height: 1.2)),
                        Text(' reward is ready', style: display(20, color: P.cream, height: 1.2)),
                      ]),
                    const SizedBox(height: 12),
                    for (final (ri, r) in rows.indexed) ...[
                      if (ri > 0) const SizedBox(height: 6),
                      IntrinsicHeight(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (final (i, d) in r.indexed) ...[
                            if (i > 0) const SizedBox(width: 6),
                            Expanded(flex: d.day == 7 ? 2 : 1, child: _DayTile(d: d, wide: d.day == 7)),
                          ],
                          // A short last row keeps the tiles their width
                          for (var k = r.fold<int>(0, (a, d) => a + (d.day == 7 ? 2 : 1)); k < 4; k++) ...[const SizedBox(width: 6), const Expanded(child: SizedBox())],
                        ]),
                      ),
                    ],
                    if (today.items.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text.rich(
                        TextSpan(style: body(11.5, color: P.muted), children: [
                          const TextSpan(text: 'Today: '),
                          if (today.coins > 0) TextSpan(text: '${inr(today.coins)} coins', style: body(11.5, weight: FontWeight.w700, color: P.cream)),
                          for (final (i, it) in today.items.indexed) ...[
                            if (today.coins > 0 || i > 0) const TextSpan(text: ' + '),
                            TextSpan(text: it.name ?? '', style: body(11.5, weight: FontWeight.w700, color: P.cream)),
                            TextSpan(text: ' (${rewardItemLabel(it)})'),
                          ],
                        ]),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (s.claimedToday)
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                          child: Text(_justClaimed ? 'Done · see you tomorrow' : 'Next reward in $_countdown', style: body(13.5, weight: FontWeight.w700, color: P.cream)),
                        ),
                      )
                    else
                      GoldButton('Claim', expand: true, busy: _busy, onPressed: _claim),
                    const SizedBox(height: 6),
                    Text('Miss a day, lose that day · resets at 12:00 AM', textAlign: TextAlign.center, style: body(10, color: P.muted.withValues(alpha: .8))),
                  ]),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(width: 28, height: 28, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1)), child: Icon(LucideIcons.x, size: 16, color: P.cream.withValues(alpha: .8))),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// One day of the week: its reward, and claimed ✓ / missed ✗ / today glowing. Day 7 takes two columns.
class _DayTile extends StatelessWidget {
  final DailyLoginDay d;
  final bool wide;
  const _DayTile({required this.d, required this.wide});

  @override
  Widget build(BuildContext context) {
    final today = d.state == 'TODAY', done = d.state == 'CLAIMED', missed = d.state == 'MISSED';
    final item = d.items.isEmpty ? null : d.items.first;
    final more = d.items.length - (d.coins > 0 ? 0 : 1);
    Widget tile = Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: today
            ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.gold.withValues(alpha: .3), P.gold.withValues(alpha: .06)])
            : wide
                ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A2030), Color(0xFF2A121C)])
                : null,
        color: today || wide ? null : Colors.white.withValues(alpha: .05),
        border: Border.all(color: today ? P.gold : (wide ? P.gold.withValues(alpha: .4) : Colors.white.withValues(alpha: .1)), width: today ? 1.5 : 1),
        boxShadow: today ? [BoxShadow(color: P.gold.withValues(alpha: .6), blurRadius: 16, spreadRadius: -2)] : null,
      ),
      child: Stack(clipBehavior: Clip.none, children: [
        Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(today ? 'TODAY' : 'DAY ${d.day}', style: body(9.5, weight: FontWeight.w800, color: today ? P.gold : P.muted, letterSpacing: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Opacity(
              opacity: done ? .5 : 1,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (item != null) RewardItemArt(item: item, size: 36) else const CoinIcon(size: 28),
                if (wide && item != null && d.coins > 0) ...[const SizedBox(width: 4), const CoinIcon(size: 24)],
              ]),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (d.coins > 0) ...[const CoinIcon(size: 10), const SizedBox(width: 2), Text(_short(d.coins), style: body(10.5, weight: FontWeight.w700, color: P.cream, height: 1))]
            else Flexible(child: Text(item?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(10.5, weight: FontWeight.w700, color: P.cream, height: 1))),
            if (more > 0) Text('+$more', style: body(10.5, weight: FontWeight.w700, color: P.muted, height: 1)),
          ]),
        ]),
        if (done)
          Positioned.fill(
            child: Center(
              child: Container(width: 24, height: 24, decoration: BoxDecoration(shape: BoxShape.circle, color: P.gold), child: Icon(LucideIcons.check, size: 14, color: P.ink)),
            ),
          ),
        if (missed) Positioned(right: 0, top: 0, child: Icon(LucideIcons.x, size: 12, color: P.muted)),
        if (wide && !today && !done && !missed) Positioned(right: 0, top: 0, child: Icon(LucideIcons.star, size: 12, color: P.gold)),
      ]),
    );
    if (missed) tile = Opacity(opacity: .45, child: ColorFiltered(colorFilter: const ColorFilter.matrix(_grey), child: tile));
    return tile;
  }
}

const _grey = <double>[.2126, .7152, .0722, 0, 0, .2126, .7152, .0722, 0, 0, .2126, .7152, .0722, 0, 0, 0, 0, 0, 1, 0];

/// The picture of a reward item: its animation (SVGA / MP4), else its picture, else an icon.
class RewardItemArt extends StatelessWidget {
  final RewardItem item;
  final double size;
  const RewardItemArt({super.key, required this.item, this.size = 48});

  @override
  Widget build(BuildContext context) {
    if (item.type == 'VIP') {
      return Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6D899), Color(0xFFB7791F)])),
        child: Icon(LucideIcons.crown, size: size / 2, color: const Color(0xFF3B1D05)),
      );
    }
    final a = item.animation, img = item.image;
    if (a != null && a.isNotEmpty) return ClipRect(child: MediaArt(url: a, type: item.animationFormat, size: size));
    if (img != null && img.isNotEmpty) return MediaArt(url: img, size: size);
    return SizedBox(width: size, height: size, child: Icon(LucideIcons.gift, size: size * .66, color: P.cream));
  }
}

/* ------------------------------ welcome gift ------------------------------ */

bool _welcomeShown = false, _welcomeOpen = false;

/// Sarpanch's welcome red packet. [force]: from the Sarpanch message's button (says so when already opened).
Future<void> openWelcomeGift(BuildContext context, {bool force = false}) async {
  if (_welcomeOpen) return;
  dynamic d;
  try {
    d = obj(await Api.instance.call('/api/v1/welcome-gift', auth: true, forbiddenIsAccess: true));
  } catch (_) {
    return; // try again next time
  }
  if (!context.mounted) return;
  if (d?['available'] != true) {
    if (force) showToast(context, "You've already opened your welcome red packet 🧧");
    return;
  }
  if (!force && _welcomeShown) return;
  _welcomeShown = true;
  _welcomeOpen = true;
  final amount = numOf(d?['amount'])?.toInt() ?? 50000;
  try {
    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: .75),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => _WelcomeGift(amount: amount),
      transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    );
  } finally {
    _welcomeOpen = false;
  }
}

class _WelcomeGift extends StatefulWidget {
  final int amount;
  const _WelcomeGift({required this.amount});

  @override
  State<_WelcomeGift> createState() => _WelcomeGiftState();
}

class _WelcomeGiftState extends State<_WelcomeGift> with TickerProviderStateMixin {
  String _stage = 'closed'; // closed | opening | opened
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  late final _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 450))..forward();

  @override
  void dispose() {
    _pulse.dispose();
    _shake.dispose();
    _burst.dispose();
    _enter.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_stage != 'closed') return;
    setState(() => _stage = 'opening');
    _shake.forward(from: 0);
    try {
      await Api.instance.call('/api/v1/welcome-gift/claim', method: 'POST', auth: true, body: const {}, forbiddenIsAccess: true);
      await Future.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      setState(() => _stage = 'opened');
      _burst.forward(from: 0);
      SessionScope.read(context).refreshCoins();
    } catch (e) {
      if (!mounted) return;
      showToast(context, errOr(e, "Couldn't open it. Try again."));
      setState(() => _stage = 'closed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final opened = _stage == 'opened';
    return PopScope(
      child: Material(
        color: Colors.transparent,
        child: Stack(children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('🙏 Sarpanch sent you a red packet', textAlign: TextAlign.center, style: display(14, weight: FontWeight.w700, color: const Color(0xFFFFD36E))),
                const SizedBox(height: 16),
                AnimatedBuilder(
                  animation: Listenable.merge([_pulse, _shake, _enter]),
                  builder: (_, child) {
                    final e = Curves.easeOutBack.transform(_enter.value);
                    double scale = .6 + .4 * e, rot = 0, dy = 40 * (1 - e);
                    if (_shake.isAnimating) {
                      final t = _shake.value;
                      scale = 1 + .15 * sin(t * pi);
                      rot = sin(t * pi * 3) * .1;
                    } else if (opened) {
                      scale = .85;
                      dy = -10;
                    } else if (_enter.isCompleted) {
                      scale = 1 + .04 * sin(_pulse.value * pi);
                    }
                    return Transform.translate(offset: Offset(0, dy), child: Transform.rotate(angle: rot, child: Transform.scale(scale: scale, child: child)));
                  },
                  child: GestureDetector(onTap: _open, child: _Packet(amount: widget.amount, opened: opened)),
                ),
                const SizedBox(height: 20),
                if (opened) ...[
                  Text('+${inr(widget.amount)} coins!', style: display(24, color: const Color(0xFFFFD36E))),
                  const SizedBox(height: 4),
                  Text('Added to your balance. Have fun on Panchayat 🎉', textAlign: TextAlign.center, style: body(13, color: Colors.white.withValues(alpha: .8))),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFF6B5B), Color(0xFFE7BC72)]), borderRadius: BorderRadius.circular(99)),
                      child: Text("Let's go", style: body(14, weight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
                ] else
                  Text(_stage == 'opening' ? 'Opening…' : 'Tap the red packet to open it', style: body(13, color: Colors.white.withValues(alpha: .8))),
              ]),
            ),
          ),
          Positioned(
            right: 16,
            top: MediaQuery.paddingOf(context).top + 12,
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Container(width: 40, height: 40, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1)), child: const Icon(LucideIcons.x, size: 20, color: Colors.white)),
            ),
          ),
          if (opened)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _burst,
                  builder: (_, _) => Stack(alignment: Alignment.center, children: [
                    for (var i = 0; i < 18; i++)
                      Transform.translate(
                        offset: Offset(cos(i / 18 * pi * 2) * 160 * _burst.value, (sin(i / 18 * pi * 2) * 160 - 40) * _burst.value),
                        child: Opacity(opacity: 1 - _burst.value, child: const CoinIcon(size: 24)),
                      ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Packet extends StatelessWidget {
  final int amount;
  final bool opened;
  const _Packet({required this.amount, required this.opened});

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
            top: 260 * .34,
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
              Text('Welcome gift', style: display(13, weight: FontWeight.w700, color: const Color(0xFFFFE9A8))),
              const SizedBox(height: 2),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [const CoinIcon(size: 20), const SizedBox(width: 4), Text(inr(amount), style: display(22, color: Colors.white))]),
            ]),
          ),
        ]),
      );
}

/* --------------------------------- the host -------------------------------- */

/// Sits in the shell: the welcome gift 1.5 s after sign-in, the daily login calendar after 4 s.
class RewardsHost extends StatefulWidget {
  final Widget child;
  const RewardsHost({super.key, required this.child});

  @override
  State<RewardsHost> createState() => _RewardsHostState();
}

class _RewardsHostState extends State<RewardsHost> {
  final _timers = <Timer>[];

  @override
  void initState() {
    super.initState();
    unawaited(applyRememberedReferral()); // the shell only shows with a finished profile
    _timers
      ..add(Timer(const Duration(milliseconds: 1500), () => mounted ? openWelcomeGift(context) : null))
      ..add(Timer(const Duration(seconds: 4), () => mounted ? openDailyLogin(context, auto: true) : null));
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
