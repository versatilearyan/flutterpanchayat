/// Pahadi Daud (components/games/hill/HillScreen.tsx and engine.ts): a solo hill climb. Drive a little saffron jeep up
/// the hills, pick up the coins on the road (10, 5, 10, 5 …) and fuel cans, and don't tip over. Every coin you collect
/// goes to your wallet when the run ends (the server checks it).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:panchayat/core/theme/day_night.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/core/theme/dark_art.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;

/* ---------------- the engine (engine.ts) ---------------- */

const double pxPerM = 16, startX = 260, _g = 1500;

double hillGround(double x) {
  final d = math.max(0.0, x - startX);
  final ramp = math.min(1.0, d / 3500);
  final big = 70 + 260 * ramp;
  final mid = 34 + 120 * ramp;
  final small = 10 + 22 * ramp;
  final flat = math.min(1.0, d / 700);
  final h = big * math.sin(d / 330 + .6) + mid * math.sin(d / 150 + 1.7) + small * math.sin(d / 61 + .3) - big * math.sin(.6);
  final rp = (d % 1250) / 1250;
  final jh = rp < .16
      ? 115 * math.pow(rp / .16, 2)
      : rp < .25
          ? 57.5 * (1 + math.cos(math.pi * (rp - .16) / .09))
          : 0.0;
  final jump = d > 1000 ? math.min(1.0, (d - 1000) / 3000) * jh : 0.0;
  return -(flat * h) - jump - d * .045;
}

double _slopeAt(double x) => (hillGround(x + 1.5) - hillGround(x - 1.5)) / 3;

class HillPickup {
  final String kind;
  final int index;
  final double x, y;
  final int value;
  bool got = false;
  HillPickup(this.kind, this.index, this.x, this.y, this.value);
}

class HillWorld {
  final int coinBig, coinSmall;
  final double coinGapM, firstCoinM;
  HillWorld({required this.coinBig, required this.coinSmall, required this.coinGapM, required this.firstCoinM});

  double x = startX, y = hillGround(startX) - 40, vx = 0, vy = 0, angle = 0, omega = 0, wheelSpin = 0;
  bool grounded = false;
  double airTime = 0, airRot = 0;
  ({int id, int flips, double air})? stunt;
  int flipsTotal = 0, _stuntId = 0;
  double fuel = 1;
  int coins = 0, coinsCount = 0;
  bool crashed = false, outOfFuel = false;
  double time = 0, maxX = startX;
  final _pickups = <String, HillPickup>{};

  int get distanceM => math.max(0, ((maxX - startX) / pxPerM).floor());

  List<HillPickup> pickupsBetween(double x0, double x1) {
    final out = <HillPickup>[];
    final gap = coinGapM * pxPerM;
    final first = startX + firstCoinM * pxPerM;
    final i0 = math.max(0, ((x0 - first) / gap).floor());
    final i1 = ((x1 - first) / gap).floor();
    for (var i = i0; i <= i1; i++) {
      out.add(_pickups.putIfAbsent('c$i', () {
        final px = first + i * gap;
        return HillPickup('coin', i, px, hillGround(px) - 54, i.isEven ? coinBig : coinSmall);
      }));
    }
    const fgap = 380 * pxPerM;
    final ffirst = startX + 260 * pxPerM + gap / 2;
    final f0 = math.max(0, ((x0 - ffirst) / fgap).floor());
    final f1 = ((x1 - ffirst) / fgap).floor();
    for (var i = f0; i <= f1; i++) {
      out.add(_pickups.putIfAbsent('f$i', () {
        final px = ffirst + i * fgap;
        return HillPickup('fuel', i, px, hillGround(px) - 54, 0);
      }));
    }
    return out;
  }

  void step(double dt, bool gas, bool brake) {
    if (crashed) return;
    const sub = 4;
    final h = dt / sub;
    for (var s = 0; s < sub; s++) {
      _sub(h, gas && fuel > 0, brake);
    }
    time += dt;
    if (gas && fuel > 0) fuel = math.max(0, fuel - dt / 70);
    if (fuel <= 0 && !outOfFuel) outOfFuel = true;
    maxX = math.max(maxX, x);
    for (final p in pickupsBetween(x - 80, x + 80)) {
      if (p.got) continue;
      final dx = p.x - x, dy = p.y - (y - 10);
      if (math.sqrt(dx * dx + dy * dy) < 46) {
        p.got = true;
        if (p.kind == 'coin') {
          coins += p.value;
          coinsCount++;
        } else {
          fuel = math.min(1, fuel + .55);
        }
      }
    }
    if (outOfFuel && grounded && math.sqrt(vx * vx + vy * vy) < 14) crashed = true;
  }

  void _sub(double h, bool gas, bool brake) {
    final c = math.cos(angle), s = math.sin(angle);
    Offset w(double lx, double ly) => Offset(x + lx * c - ly * s, y + lx * s + ly * c);
    final wheels = [w(-36, 16), w(36, 16)];
    double ax = 0, ay = _g, alpha = 0;
    var contacts = 0;
    for (var i = 0; i < 2; i++) {
      final wh = wheels[i];
      final gy = hillGround(wh.dx);
      final pen = wh.dy + 15 - gy;
      if (pen <= 0) continue;
      contacts++;
      final p = math.min(pen, 34.0);
      final sl = _slopeAt(wh.dx);
      final nl = math.sqrt(sl * sl + 1);
      final nx = sl / nl, ny = -1 / nl, tx = 1 / nl, ty = sl / nl;
      final rx = wh.dx - x, ry = wh.dy - y;
      final wvx = vx - omega * ry, wvy = vy + omega * rx;
      final vn = wvx * nx + wvy * ny;
      final vt = wvx * tx + wvy * ty;
      final fn = math.max(0.0, 1250 * p - 78 * vn);
      double ft = 0;
      final rel = angle - math.atan(_slopeAt(x));
      final ease = rel < -.4 ? math.max(.15, 1 + (rel + .4) * 1.8) : 1.0;
      if (gas && i == 0) ft += 1750 * ease;
      if (gas && i == 1) ft += 600 * ease;
      if (brake) ft -= vt.sign * math.min(vt.abs() * 12, 1500);
      ft -= vt * 1.4;
      ax += fn * nx + ft * tx;
      ay += fn * ny + ft * ty;
      final tq = rx * (fn * ny) - ry * (fn * nx) + .14 * (rx * (ft * ty) - ry * (ft * tx));
      alpha += tq / 1500;
      if (i == 0) wheelSpin += (vt / 16) * h;
    }
    final was = grounded;
    grounded = contacts > 0;
    if (!grounded) {
      airTime += h;
      airRot += omega * h;
    } else if (!was) {
      final slope = math.atan(_slopeAt(x));
      var diff = angle - slope;
      while (diff > math.pi) {
        diff -= 2 * math.pi;
      }
      while (diff < -math.pi) {
        diff += 2 * math.pi;
      }
      if (airTime > .5 && diff.abs() > 1.35) {
        crashed = true;
      } else {
        final flips = (airRot.abs() / (math.pi * 1.7)).floor();
        if (flips >= 1) {
          flipsTotal += flips;
          stunt = (id: ++_stuntId, flips: flips, air: airTime);
        } else if (airTime > 1.1) {
          stunt = (id: ++_stuntId, flips: 0, air: airTime);
        }
      }
      airTime = 0;
      airRot = 0;
    }
    if (!grounded) {
      if (gas) alpha -= 7.5;
      if (brake) alpha += 7.5;
      alpha -= omega * .35;
      wheelSpin += (gas ? 18 : 6) * h;
    } else {
      alpha -= omega * 3.2;
    }
    ax -= vx * vx.abs() * .0030;
    ay -= vy * vy.abs() * .0010;
    vx += ax * h;
    vy += ay * h;
    omega += alpha * h;
    x += vx * h;
    y += vy * h;
    angle += omega * h;
    // the head (the web uses the new position with the old tilt)
    final head = w(-4, -30);
    if (head.dy + 7 > hillGround(head.dx)) crashed = true;
    if (x < startX - 120) {
      x = startX - 120;
      vx = math.max(0, vx);
    }
  }
}

/* ---------------- the server ---------------- */

typedef HillInfo = ({bool enabled, int dailyCap, int dailyLeft, int coinBig, int coinSmall, int coinGap, int firstCoin, int best, String? runId});

HillInfo _readInfo(dynamic raw) {
  final o = obj(raw) ?? const {};
  int n(String k, [int d = 0]) => o[k] is num ? (o[k] as num).toInt() : d;
  return (
    enabled: o['enabled'] != false,
    dailyCap: n('dailyCap'),
    dailyLeft: n('dailyLeft'),
    coinBig: n('coinBig', 10),
    coinSmall: n('coinSmall', 5),
    coinGap: n('coinGap', 40),
    firstCoin: n('firstCoin', 30),
    best: n('best'),
    runId: o['runId'] is String ? o['runId'] as String : (o['runId'] is num ? '${o['runId']}' : null),
  );
}

/* ---------------- the screen ---------------- */

class HillScreen extends StatefulWidget {
  const HillScreen({super.key});
  @override
  State<HillScreen> createState() => _HillScreenState();
}

class _HillScreenState extends State<HillScreen> with AlwaysDark, SingleTickerProviderStateMixin {
  HillInfo? _info;
  String _phase = 'loading'; // loading | ready | playing | over
  ({int m, int coins, double fuel}) _hud = (m: 0, coins: 0, fuel: 1);
  ({int paid, int balance, int distance})? _result;
  ({int m, int coins}) _final = (m: 0, coins: 0);
  bool _paying = false, _gas = false, _brake = false;
  ({int id, String text})? _stunt;
  HillWorld? _world;
  ({String id, bool done})? _run;
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _acc = 0, _hudAt = 0, _t = 0;
  int _prevCoins = 0, _stuntSeen = 0;
  final _cam = _Cam();
  final _repaint = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_frame)..start();
    Api.instance.call('/api/v1/games/hill', auth: true).then((r) {
      if (!mounted) return;
      setState(() {
        _info = _readInfo(r);
        _phase = 'ready';
      });
    }).catchError((Object e) {
      if (!mounted) return;
      showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : 'Game nahi khul paya.');
      setState(() {
        _phase = 'ready';
        _info = _readInfo({'enabled': false});
      });
    });
  }

  @override
  void dispose() {
    // leaving in the middle: what was collected still counts
    if (_run != null && !_run!.done && _world != null) _finish();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _frame(Duration now) {
    final dt = math.min(.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    _t = now.inMicroseconds / 1e6;
    final w = _world;
    if (w != null && _phase == 'playing') {
      _acc += dt;
      while (_acc >= 1 / 60) {
        w.step(1 / 60, _gas, _brake);
        _acc -= 1 / 60;
      }
      if (w.coins != _prevCoins) {
        _prevCoins = w.coins;
        HapticFeedback.selectionClick();
      }
      final st = w.stunt;
      if (st != null && st.id != _stuntSeen) {
        _stuntSeen = st.id;
        setState(() => _stunt = (id: st.id, text: st.flips > 0 ? (st.flips > 1 ? '${st.flips}x FLIP!' : 'FLIP!') : 'HAWA ME ${st.air.toStringAsFixed(1)}s!'));
        HapticFeedback.mediumImpact();
        Future.delayed(const Duration(milliseconds: 1300), () {
          if (mounted && _stunt?.id == st.id) setState(() => _stunt = null);
        });
      }
      if (_t - _hudAt > .1) {
        _hudAt = _t;
        setState(() => _hud = (m: w.distanceM, coins: w.coins, fuel: w.fuel));
      }
      if (w.crashed) {
        HapticFeedback.heavyImpact();
        setState(() {
          _final = (m: w.distanceM, coins: w.coins);
          _phase = 'over';
          _gas = _brake = false;
        });
        _finish();
      }
    }
    _repaint.value++;
  }

  /// Tell the server how the run went, once. The coins go to the wallet.
  Future<void> _finish() async {
    final r = _run, w = _world;
    if (r == null || r.done || w == null) return;
    _run = (id: r.id, done: true);
    if (mounted) setState(() => _paying = true);
    try {
      final res = obj(await Api.instance.call('/api/v1/games/hill/finish',
              method: 'POST', auth: true, body: {'runId': int.tryParse(r.id) ?? r.id, 'distance': w.distanceM, 'coins': w.coins})) ??
          const {};
      int n(String k, int d) => res[k] is num ? (res[k] as num).toInt() : d;
      if (!mounted) return;
      setState(() {
        _result = (paid: n('paid', 0), balance: n('balance', 0), distance: n('distance', w.distanceM));
        final cur = _info;
        if (cur != null) {
          _info = (
            enabled: cur.enabled,
            dailyCap: cur.dailyCap,
            dailyLeft: n('dailyLeft', cur.dailyLeft),
            coinBig: cur.coinBig,
            coinSmall: cur.coinSmall,
            coinGap: cur.coinGap,
            firstCoin: cur.firstCoin,
            best: math.max(cur.best, n('best', 0)),
            runId: cur.runId,
          );
        }
      });
      if (n('paid', 0) > 0) SessionScope.read(context).refreshCoins();
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : 'Coins jama nahi ho paye.');
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _begin() async {
    if (_info == null) return;
    try {
      final s = _readInfo(await Api.instance.call('/api/v1/games/hill/start', method: 'POST', auth: true, body: const {}));
      if (!mounted) return;
      setState(() {
        _info = s;
        _run = (id: s.runId ?? '', done: false);
        _world = HillWorld(coinBig: s.coinBig, coinSmall: s.coinSmall, coinGapM: s.coinGap.toDouble(), firstCoinM: s.firstCoin.toDouble());
        _prevCoins = 0;
        _result = null;
        _hud = (m: 0, coins: 0, fuel: 1);
        _phase = 'playing';
      });
    } catch (e) {
      if (mounted) showToast(context, e is ApiError && e.message.isNotEmpty ? e.message : 'Abhi shuru nahi ho sakta.');
    }
  }

  Widget _pedal(String label, bool gas) => Listener(
        onPointerDown: (_) => setState(() => gas ? _gas = true : _brake = true),
        onPointerUp: (_) => setState(() => gas ? _gas = false : _brake = false),
        onPointerCancel: (_) => setState(() => gas ? _gas = false : _brake = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 60),
          transform: Matrix4.translationValues(0, (gas ? _gas : _brake) ? 3 : 0, 0),
          width: gas ? 104 : 92,
          height: gas ? 104 : 92,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: gas ? const [Color(0xFF7DFF9A), Color(0xFF1F9A4F)] : const [Color(0xFFFF5D6C), Color(0xFFA3203A)],
            ),
            boxShadow: [BoxShadow(color: gas ? const Color(0xFF0D5A29) : const Color(0xFF5A0F20), offset: Offset(0, (gas ? _gas : _brake) ? 2 : 6))],
          ),
          child: Text(label.toUpperCase(), style: display(gas ? 17 : 15, weight: FontWeight.w900, color: gas ? const Color(0xFF06250F) : Colors.white)),
        ),
      );

  Widget _card(Widget child) => Container(
        constraints: const BoxConstraints(maxWidth: 380),
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A1A46), Color(0xFF1C0D22)]),
          border: Border.all(color: P.gold.withValues(alpha: .45)),
          boxShadow: const [BoxShadow(color: Color(0xE6000000), blurRadius: 60, offset: Offset(0, 30), spreadRadius: -20)],
        ),
        child: child,
      );

  Widget _hotButton(String text, VoidCallback? onTap, {double h = 56, double size = 18}) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Container(
            height: h,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(colors: [Color(0xFFFF3D8B), Color(0xFFFFB347)]),
              boxShadow: const [BoxShadow(color: Color(0xFFA3204F), offset: Offset(0, 5))],
            ),
            child: Text(text.toUpperCase(), style: display(size, weight: FontWeight.w900, color: Colors.white)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final info = _info;
    const yellow = Color(0xFFFFE27A);
    return Scaffold(
      backgroundColor: const Color(0xFF150A1F),
      body: Stack(children: [
        Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _HillPainter(this, _repaint)))),
        if (_stunt != null)
          Positioned(
            left: 0,
            right: 0,
            top: MediaQuery.sizeOf(context).height * .24,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(_stunt!.id),
              tween: Tween(begin: .4, end: 1),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              builder: (_, v, child) => Opacity(opacity: ((v - .4) / .6).clamp(0, 1), child: Transform.scale(scale: v, child: child)),
              child: Text(_stunt!.text,
                  textAlign: TextAlign.center,
                  style: display(34, weight: FontWeight.w900, color: yellow).copyWith(shadows: const [Shadow(color: Color(0xE6781E3C), offset: Offset(0, 3))])),
            ),
          ),
        if (_phase == 'playing') ...[
          Positioned(left: 20, bottom: 24 + bottom, child: _pedal('Brake', false)),
          Positioned(right: 20, bottom: 24 + bottom, child: _pedal('Gas', true)),
        ],
        if (_phase == 'loading') Positioned.fill(child: Container(color: Colors.black54, alignment: Alignment.center, child: const Spinner())),
        if (_phase == 'ready' && info != null)
          Positioned.fill(
            child: Container(
              color: Colors.black.withValues(alpha: .55),
              alignment: Alignment.center,
              child: _card(Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('🚙', style: TextStyle(fontSize: 52, height: 1)),
                const SizedBox(height: 8),
                Text('PAHADI DAUD', style: display(28, weight: FontWeight.w900, color: yellow)),
                const SizedBox(height: 4),
                Text('Jeep ko pahadi par chadhao, sadak ke coins uthao aur ulat mat jana!',
                    textAlign: TextAlign.center, style: body(13, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .8))),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final v in [info.coinBig, info.coinSmall, info.coinBig, info.coinSmall])
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(99), border: Border.all(color: yellow.withValues(alpha: .3))),
                      child: Row(children: [const CoinIcon(size: 16), const SizedBox(width: 2), Text('$v', style: body(13, weight: FontWeight.w900, color: yellow))]),
                    ),
                ]),
                const SizedBox(height: 8),
                Text('Jitne coins uthaoge sab seedha aapke wallet me jayenge.', textAlign: TextAlign.center, style: body(12.5, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .7))),
                const SizedBox(height: 4),
                Text('Aaj aur ${inr(info.dailyLeft)} coins mil sakte hain · Best ${info.best} m', textAlign: TextAlign.center, style: body(11.5, color: Colors.white.withValues(alpha: .5))),
                const SizedBox(height: 16),
                if (info.enabled)
                  _hotButton('▶ Shuru karo', _begin)
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
                    child: Text('Ye game abhi band hai. Thodi der baad aana.', textAlign: TextAlign.center, style: body(13, weight: FontWeight.w700, color: Colors.white)),
                  ),
                const SizedBox(height: 12),
                Text('Gas: aage chalao, hawa me peeche ghumao (flip!) · Brake: rokna, hawa me aage ghumao · Ulta utarne par game khatam',
                    textAlign: TextAlign.center, style: body(11, color: Colors.white.withValues(alpha: .45))),
              ])),
            ),
          ),
        if (_phase == 'over')
          Positioned.fill(
            child: Container(
              color: Colors.black.withValues(alpha: .6),
              alignment: Alignment.center,
              child: _card(Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Game khatam!', style: display(26, weight: FontWeight.w900, color: yellow)),
                const SizedBox(height: 12),
                Row(children: [
                  for (final (big, small, isCoins) in [('${_final.m} m', 'Doori', false), ('${_final.coins}', 'Coins uthaye', true)])
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(16)),
                        child: Column(children: [
                          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            if (isCoins) ...[const CoinIcon(size: 24), const SizedBox(width: 4)],
                            Text(big, style: display(26, weight: FontWeight.w900, color: isCoins ? yellow : Colors.white)),
                          ]),
                          Text(small, style: body(11, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .55))),
                        ]),
                      ),
                    ),
                ]),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: _paying
                      ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70)),
                          const SizedBox(width: 8),
                          Text('Wallet me jama ho rahe hain…', style: body(13, weight: FontWeight.w700, color: Colors.white70)),
                        ])
                      : _result == null
                          ? const SizedBox.shrink()
                          : _result!.paid > 0
                              ? Column(children: [
                                  Text('✅ ${inr(_result!.paid)} coins wallet me aa gaye!', textAlign: TextAlign.center, style: body(15, weight: FontWeight.w900, color: const Color(0xFF7DFF9A))),
                                  if (_result!.paid < _final.coins)
                                    Text('Aaj ki limit ya raste ke hisaab se itne hi mile.', textAlign: TextAlign.center, style: body(11.5, weight: FontWeight.w700, color: Colors.white54)),
                                ])
                              : Text(_final.coins > 0 ? 'Aaj ki limit poori ho gayi, kal phir aana.' : 'Is baar coins nahi mile. Dobara try karo!',
                                  textAlign: TextAlign.center, style: body(13, weight: FontWeight.w700, color: Colors.white.withValues(alpha: .65))),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white24)),
                        child: Text('Wapas', style: display(14, weight: FontWeight.w900, color: Colors.white)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(flex: 14, child: _hotButton('Phir khelo', _paying ? null : _begin, h: 48, size: 15)),
                ]),
              ])),
            ),
          ),
        // top bar
        Positioned(
          left: 12,
          right: 12,
          top: top + 8,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GestureDetector(
              onTap: () {
                if (_run != null && !_run!.done) _finish();
                Navigator.of(context).maybePop();
              },
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .45), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                child: const Icon(LucideIcons.chevronLeft, color: Colors.white),
              ),
            ),
            Expanded(
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                    child: Text('${_hud.m} m', style: display(17, weight: FontWeight.w900, color: Colors.white)),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), borderRadius: BorderRadius.circular(99), border: Border.all(color: yellow.withValues(alpha: .4))),
                    child: Row(children: [const CoinIcon(size: 20), const SizedBox(width: 4), Text('${_hud.coins}', style: display(17, weight: FontWeight.w900, color: yellow))]),
                  ),
                ]),
                const SizedBox(height: 6),
                FractionallySizedBox(
                  widthFactor: .7,
                  child: Row(children: [
                    const Icon(LucideIcons.fuel, size: 16, color: Color(0xFFFF8A8A)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        height: 10,
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white.withValues(alpha: .15))),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: _hud.fuel.clamp(0, 1),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              color: _hud.fuel < .25 ? const Color(0xFFFF4D4D) : null,
                              gradient: _hud.fuel < .25 ? null : const LinearGradient(colors: [Color(0xFF7DFF9A), yellow]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
            const SizedBox(width: 40),
          ]),
        ),
      ]),
    );
  }
}

class _Cam {
  double x = 0, y = 0;
}

/* ---------------- drawing ---------------- */

class _HillPainter extends CustomPainter {
  final _HillScreenState s;
  _HillPainter(this.s, Listenable repaint) : super(repaint: repaint);

  static final _preview = HillWorld(coinBig: 10, coinSmall: 5, coinGapM: 40, firstCoinM: 30);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, t = s._t;
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2A0F3D), Color(0xFF8A2F5A), Color(0xFFE8743C), Color(0xFFFFB347)],
            stops: [0, .45, .75, 1],
          ).createShader(rect));
    canvas.drawCircle(Offset(w * .78, h * .3), 62, Paint()..color = const Color(0x40FFE2AA));
    canvas.drawCircle(Offset(w * .78, h * .3), 34, Paint()..color = const Color(0xE6FFF0C8));
    for (var i = 0; i < 18; i++) {
      final sx = (i * 137.5) % w;
      final sy = ((i * 61) % (h * .35)) + 8;
      canvas.drawRect(Rect.fromLTWH(sx, sy, 2, 2), Paint()..color = Color.fromRGBO(255, 243, 208, (.25 + .3 * math.sin(t * 2 + i)).clamp(0, 1)));
    }

    final scale = w < 460 ? .82 : 1.0;
    final world = s._world ?? _preview;
    final cam = s._cam;
    final tx = world.x - w / scale * .3;
    final ty = world.y - (h / scale) * .58;
    cam.x += (tx - cam.x) * (cam.x == 0 ? 1 : .18);
    cam.y += (ty - cam.y) * (cam.y == 0 ? 1 : .08);
    final cx = cam.x, cy = cam.y;

    // far mountains and the village (they move slower)
    void hills(Color color, double base, double par, double a1, double f1, double o1, double a2, double f2, double camPar) {
      final p = Path()..moveTo(0, h);
      for (double sx = 0; sx <= w + 20; sx += 20) {
        final wx = sx / scale + cx * par;
        p.lineTo(sx, h * base + math.sin(wx / f1 + o1) * a1 + math.sin(wx / f2) * a2 - cy * camPar);
      }
      p
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(p, Paint()..color = color);
    }

    hills(const Color(0xFF4B1F55), .62, .12, 46, 190, 0, 16, 83, .04);
    hills(const Color(0xFF33143F), .7, .28, 34, 140, 1, 10, 57, .08);
    _village(canvas, w, h, cx, cy, scale);

    canvas.save();
    canvas.scale(scale);
    canvas.translate(-cx, -cy);
    final x0 = cx - 40, x1 = cx + w / scale + 40;
    final groundPath = Path()..moveTo(x0, cy + h / scale + 200);
    for (var x = x0; x <= x1; x += 10) {
      groundPath.lineTo(x, hillGround(x));
    }
    groundPath
      ..lineTo(x1, cy + h / scale + 200)
      ..close();
    canvas.drawPath(
        groundPath,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8A5A2B), Color(0xFF3A1F12)])
              .createShader(Rect.fromLTWH(x0, cy, x1 - x0, h / scale)));
    Path line(double off) {
      final p = Path();
      for (var x = x0; x <= x1; x += 10) {
        x == x0 ? p.moveTo(x, hillGround(x) + off) : p.lineTo(x, hillGround(x) + off);
      }
      return p;
    }

    canvas.drawPath(line(3), Paint()..style = PaintingStyle.stroke..strokeWidth = 12..strokeJoin = StrokeJoin.round..color = const Color(0xFF3DA35A));
    canvas.drawPath(line(-2), Paint()..style = PaintingStyle.stroke..strokeWidth = 4..strokeJoin = StrokeJoin.round..color = const Color(0xFF7FE08A));

    if (s._world != null) {
      for (final p in world.pickupsBetween(x0, x1)) {
        if (p.got) continue;
        final bob = math.sin(t * 4 + p.index) * 4;
        p.kind == 'coin' ? _coin(canvas, p.x, p.y + bob, p.value, t + p.index) : _can(canvas, p.x, p.y + bob);
      }
    }
    _jeep(canvas, world);
    canvas.restore();
  }

  void _village(Canvas canvas, double w, double h, double cx, double cy, double scale) {
    const period = 1500.0, par = .4;
    final base = h * .78 - cy * .1;
    final ink = Paint()..color = const Color(0xFF220E2E);
    final glow = Paint()..color = const Color(0xCCFFB347);
    final start = ((cx * par) / period).floor() - 1;
    for (var k = start; k < start + 4; k++) {
      final ox = (k * period - cx * par) * scale;
      if (ox > w + 300 || ox < -period * scale) continue;
      canvas.drawCircle(Offset(ox + 120, base - 70), 46, ink);
      canvas.drawCircle(Offset(ox + 80, base - 52), 32, ink);
      canvas.drawCircle(Offset(ox + 164, base - 54), 34, ink);
      canvas.drawRect(Rect.fromLTWH(ox + 116, base - 60, 9, 60), ink);
      canvas.drawRect(Rect.fromLTWH(ox + 520, base - 56, 70, 56), ink);
      canvas.drawPath(Path()..moveTo(ox + 508, base - 56)..lineTo(ox + 555, base - 110)..lineTo(ox + 602, base - 56)..close(), ink);
      for (final hx in const [820.0, 980.0, 1210.0]) {
        canvas.drawRect(Rect.fromLTWH(ox + hx, base - 34, 56, 34), ink);
        canvas.drawPath(Path()..moveTo(ox + hx - 8, base - 34)..lineTo(ox + hx + 28, base - 70)..lineTo(ox + hx + 64, base - 34)..close(), ink);
      }
      canvas.drawRect(Rect.fromLTWH(ox + 545, base - 30, 14, 24), glow);
      canvas.drawRect(Rect.fromLTWH(ox + 838, base - 24, 12, 14), glow);
      canvas.drawRect(Rect.fromLTWH(ox + 1228, base - 24, 12, 14), glow);
    }
    canvas.drawRect(Rect.fromLTWH(0, base, w, h - base), ink);
  }

  void _text(Canvas canvas, String text, Offset at, double size, Color color) {
    final tp = TextPainter(text: TextSpan(text: text, style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, color: color)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  void _coin(Canvas canvas, double x, double y, int v, double ph) {
    final sq = .35 + .65 * math.cos(ph * 1.6).abs();
    canvas.drawCircle(Offset(x, y), 26, Paint()..color = const Color(0x40FFE26E));
    canvas.save();
    canvas.translate(x, y);
    canvas.scale(sq, 1);
    canvas.drawCircle(
        Offset.zero,
        17,
        Paint()
          ..shader = const RadialGradient(center: Alignment(-.28, -.28), radius: .9, colors: [Color(0xFFFFF6C2), Color(0xFFF2C23C), Color(0xFFB9852A)], stops: [0, .55, 1])
              .createShader(Rect.fromCircle(center: Offset.zero, radius: 18)));
    canvas.drawCircle(Offset.zero, 17, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = const Color(0xFF8A5A12));
    canvas.restore();
    _text(canvas, '$v', Offset(x, y), 14, const Color(0xFF6A3D00));
  }

  void _can(Canvas canvas, double x, double y) {
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(x - 13, y - 16, 26, 32), const Radius.circular(6));
    canvas.drawRRect(r, Paint()..color = const Color(0xFFE5303A));
    canvas.drawRRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const Color(0xFF1A0B12));
    canvas.drawRect(Rect.fromLTWH(x - 5, y - 22, 12, 7), Paint()..color = const Color(0xFF1A0B12));
    _text(canvas, '⛽', Offset(x, y + 1), 13, Colors.white);
  }

  void _jeep(Canvas canvas, HillWorld w) {
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF1A0B12);
    void rr(Rect r, double rad, Color c) {
      final x = RRect.fromRectAndRadius(r, Radius.circular(rad));
      canvas.drawRRect(x, Paint()..color = c);
      canvas.drawRRect(x, ink);
    }

    canvas.save();
    canvas.translate(w.x, w.y);
    canvas.rotate(w.angle);
    rr(const Rect.fromLTWH(-50, -12, 100, 28), 9, const Color(0xFFFF8A3D));
    rr(const Rect.fromLTWH(14, -22, 36, 14), 6, const Color(0xFFD9501F));
    canvas.drawRect(const Rect.fromLTWH(-46, -2, 92, 5), Paint()..color = const Color(0xFFFFE27A));
    canvas.drawPath(Path()..moveTo(-26, -12)..lineTo(-30, -36)..lineTo(8, -36)..lineTo(10, -12), ink);
    canvas.drawCircle(const Offset(-6, -25), 11, Paint()..color = const Color(0xFFF2C9A0));
    canvas.drawCircle(const Offset(-6, -25), 11, ink);
    final turban = Rect.fromCenter(center: const Offset(-6, -33), width: 25, height: 14);
    canvas.drawArc(turban, math.pi, math.pi, true, Paint()..color = const Color(0xFFC2417A));
    canvas.drawArc(turban, math.pi, math.pi, true, ink);
    canvas.drawRect(const Rect.fromLTWH(-16, -34, 20, 2.5), Paint()..color = Colors.white);
    canvas.drawRect(const Rect.fromLTWH(-2, -27, 3, 3.5), Paint()..color = const Color(0xFF222222));
    canvas.drawRect(const Rect.fromLTWH(2, -21, 8, 2), Paint()..color = const Color(0xFF222222));
    for (final wx in const [-36.0, 36.0]) {
      canvas.save();
      canvas.translate(wx, 16);
      canvas.rotate(w.wheelSpin);
      canvas.drawCircle(Offset.zero, 16, Paint()..color = const Color(0xFF241621));
      canvas.drawCircle(Offset.zero, 16, ink);
      canvas.drawCircle(Offset.zero, 7.5, Paint()..color = const Color(0xFFFFD36E));
      final spoke = Paint()
        ..strokeWidth = 2
        ..color = const Color(0xFF8A5A12);
      for (var i = 0; i < 4; i++) {
        canvas.drawLine(Offset.zero, Offset(math.cos(i * math.pi / 2) * 7, math.sin(i * math.pi / 2) * 7), spoke);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HillPainter old) => false;
}
