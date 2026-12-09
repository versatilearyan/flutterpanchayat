/// VIP celebrations and reminders, mounted once in the shell (components/vip/VipLevelUp.tsx, VipRenewPrompt.tsx):
///  - VIP_LEVEL_UP on /user/queue/notify: "VIP n" with the rewards it unlocks, then "Wear my rewards" → Bag.
///  - VIP_EXPIRED (live), or opening the app after VIP ended (once per end date): "Your VIP has ended" → VIP page.
///  - VIP_GRANTED closes the reminder.
/// Also the account ban notice (components/safety/AccountBans.tsx): BANNED on /user/queue/account covers the app and
/// the only way on is to sign out.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/realtime/stomp.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/market/ui/bag_screen.dart' show BagScreen;
import 'package:panchayat/features/profile/ui/vip_benefits_screen.dart' show VipBenefitsScreen;
import 'package:panchayat/shared/widgets/kit.dart';

const _seenKey = 'panchayat-vip-renew-seen-v1';
const _label = {'FRAME': 'Avatar frame', 'BUBBLE': 'Chat bubble', 'BADGE': 'VIP badge', 'ENTRY': 'Entry effect', 'ENTRY_ANIMATION': 'Entry effect'};

typedef _Reward = ({String id, String type, String? format, String? url, int level});

class VipPromptsHost extends StatefulWidget {
  final Widget child;
  const VipPromptsHost({super.key, required this.child});

  @override
  State<VipPromptsHost> createState() => _VipPromptsHostState();
}

class _VipPromptsHostState extends State<VipPromptsHost> {
  VoidCallback? _unsub, _unsubAccount;
  bool _banned = false;
  bool _renewOpen = false;
  Session? _session;

  @override
  void initState() {
    super.initState();
    _unsub = Realtime.instance.subscribe('/user/queue/notify', _onNotice);
    _unsubAccount = Realtime.instance.subscribe('/user/queue/account', _onAccount);
  }

  Future<void> _onAccount(dynamic body) async {
    final b = obj(body);
    if (b == null || b['type'] != 'BANNED' || _banned || !mounted) return;
    _banned = true;
    final permanent = b['permanent'] == true;
    final message = str(b['message']) ?? 'Your Panchayat account has been banned.';
    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: .9),
      pageBuilder: (ctx, _, _) => PopScope(
        canPop: false,
        child: Material(
          color: Colors.transparent,
          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              constraints: const BoxConstraints(maxWidth: 340),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A0D16), Color(0xFF14070A)]),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0x66FF6B6B)),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x33E2404A)),
                    child: const Icon(LucideIcons.ban, size: 36, color: Color(0xFFFF6B6B)),
                  ),
                ),
                const SizedBox(height: 12),
                Text(permanent ? 'Aapki ID ban ho gayi hai' : 'Aapki ID suspend ho gayi hai', textAlign: TextAlign.center, style: display(22, color: Colors.white)),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center, style: body(13, color: Colors.white.withValues(alpha: .75), height: 1.35)),
                const SizedBox(height: 8),
                Text('Aapke rooms band kar diye gaye hain. Galti lagti hai to support@panchayat.world pe likhein.', textAlign: TextAlign.center, style: body(11.5, color: Colors.white.withValues(alpha: .45))),
                const SizedBox(height: 20),
                GestureDetector(
                  onTap: () => Navigator.of(ctx).pop(),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                    child: Text('OK', style: body(14, weight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
    _banned = false;
    _session?.signOut();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = SessionScope.read(context);
    if (s != _session) {
      _session?.removeListener(_checkEnded);
      _session = s..addListener(_checkEnded);
      _checkEnded();
    }
  }

  @override
  void dispose() {
    _unsub?.call();
    _unsubAccount?.call();
    _session?.removeListener(_checkEnded);
    super.dispose();
  }

  /// Opened (or reopened) after VIP ended: ask once for this end date.
  Future<void> _checkEnded() async {
    final p = _session?.profile;
    final ends = p?.vipExpiresAt;
    if (ends == null || p?.vipActive == null || _renewOpen) return;
    final at = DateTime.tryParse(ends);
    if (at == null || at.isAfter(DateTime.now())) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_seenKey) == ends || !mounted) return;
    _renew();
  }

  void _onNotice(dynamic body) {
    final b = obj(body);
    if (b == null || !mounted) return;
    switch (b['type']) {
      case 'VIP_LEVEL_UP':
        final rewards = <_Reward>[
          for (final r in listOf(b['rewards']))
            if (obj(r) case final o? when o['id'] != null) (id: '${o['id']}', type: '${o['type'] ?? ''}', format: str(o['format']), url: str(o['url']), level: numOf(o['level'])?.toInt() ?? 0),
        ];
        _session?.refresh();
        _levelUp(numOf(b['level'])?.toInt() ?? 0, rewards);
      case 'VIP_EXPIRED':
        _session?.refresh();
        _renew();
      case 'VIP_GRANTED':
        _session?.refresh();
        if (_renewOpen) Navigator.of(context, rootNavigator: true).maybePop();
    }
  }

  Future<void> _renew() async {
    if (_renewOpen) return;
    _renewOpen = true;
    final go = await showGeneralDialog<bool>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: .7),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => const _Renew(),
      transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .85, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child)),
    );
    _renewOpen = false;
    final ends = _session?.profile?.vipExpiresAt;
    if (ends != null) (await SharedPreferences.getInstance()).setString(_seenKey, ends);
    if (go == true && mounted) pushPage(context, const VipBenefitsScreen());
  }

  Future<void> _levelUp(int level, List<_Reward> rewards) async {
    final wear = await showGeneralDialog<bool>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: .75),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) => _LevelUp(level: level, rewards: rewards),
      transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .7, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child)),
    );
    if (wear == true && mounted) pushPage(context, const BagScreen());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

BoxDecoration _card() => BoxDecoration(
      color: P.surface,
      borderRadius: BorderRadius.circular(28),
      border: Border.all(color: P.lineStrong, width: 1.5),
      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 50, offset: Offset(0, 20), spreadRadius: -10)],
    );

Widget _crown(double size) => Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF1C9), Color(0xFFE7BC72), Color(0xFF9A6A24)]),
        boxShadow: [BoxShadow(color: Color(0x99E7BC72), blurRadius: 40)],
      ),
      child: Icon(LucideIcons.crown, size: size / 2, color: const Color(0xFF3A1A08)),
    );

Widget _goldButton(String label, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFF6D899), Color(0xFFE7BC72), Color(0xFFC9954A)]), borderRadius: BorderRadius.circular(99)),
        child: Text(label, style: display(15, color: const Color(0xFF2A1A0C))),
      ),
    );

class _Renew extends StatelessWidget {
  const _Renew();

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            constraints: const BoxConstraints(maxWidth: 320),
            padding: const EdgeInsets.all(24),
            decoration: _card(),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: _crown(64)),
              const SizedBox(height: 12),
              Text('Your VIP has ended', textAlign: TextAlign.center, style: display(22, color: P.cream)),
              const SizedBox(height: 6),
              Text('Renew to get your VIP frame, badge, entry effect and VIP rooms back.', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .75), height: 1.4)),
              const SizedBox(height: 20),
              _goldButton('Renew VIP', () => Navigator.of(context).pop(true)),
              GestureDetector(
                onTap: () => Navigator.of(context).pop(false),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Maybe later', textAlign: TextAlign.center, style: body(13, weight: FontWeight.w600, color: P.muted))),
              ),
            ]),
          ),
        ),
      );
}

class _LevelUp extends StatefulWidget {
  final int level;
  final List<_Reward> rewards;
  const _LevelUp({required this.level, required this.rewards});

  @override
  State<_LevelUp> createState() => _LevelUpState();
}

class _LevelUpState extends State<_LevelUp> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400))..repeat();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width, h = MediaQuery.sizeOf(context).height;
    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        // Gold sparks rising
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _t,
            builder: (_, _) => Stack(children: [
              for (var i = 0; i < 18; i++)
                () {
                  final v = ((_t.value * 3400 - (i % 6) * 120) % 3400) / 2200;
                  if (v < 0 || v > 1) return const SizedBox.shrink();
                  return Positioned(
                    left: w * ((i * 53) % 100) / 100 + ((i % 7) - 3) * 18 * v,
                    top: h / 2 - (260 + (i % 5) * 40) * v,
                    child: Opacity(opacity: sin(v * pi), child: Transform.scale(scale: .4 + .6 * v, child: Text(i % 3 != 0 ? '✨' : '⭐', style: const TextStyle(fontSize: 16)))),
                  );
                }(),
            ]),
          ),
        ),
        Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            constraints: const BoxConstraints(maxWidth: 340),
            padding: const EdgeInsets.all(24),
            decoration: _card(),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: AnimatedBuilder(
                  animation: _t,
                  builder: (_, c) {
                    final v = (_t.value * 3400 % 2000) / 2000;
                    return Transform.rotate(angle: sin(v * pi * 2) * .14, child: Transform.scale(scale: 1 + .08 * sin(v * pi), child: c));
                  },
                  child: _crown(80),
                ),
              ),
              const SizedBox(height: 12),
              Text('LEVEL UP', textAlign: TextAlign.center, style: body(12, weight: FontWeight.w700, color: P.muted, letterSpacing: 2.4)),
              Center(child: FoilText('VIP ${widget.level}', style: display(34).copyWith(fontStyle: FontStyle.italic))),
              Text('Your rewards for VIP ${widget.level} are ready to wear.', textAlign: TextAlign.center, style: body(13, color: P.cream.withValues(alpha: .75))),
              const SizedBox(height: 16),
              if (widget.rewards.isNotEmpty)
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.15,
                  children: [
                    for (final r in widget.rewards.take(4))
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          SizedBox(width: 64, height: 64, child: r.url != null ? MediaArt(url: r.url, type: r.format, size: 64) : Icon(LucideIcons.sparkles, size: 32, color: P.cream)),
                          const SizedBox(height: 4),
                          Text(_label[r.type] ?? r.type, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, weight: FontWeight.w700, color: P.cream)),
                          Text('VIP ${r.level}', style: body(10, color: P.muted)),
                        ]),
                      ),
                  ],
                )
              else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: P.fg(.04), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                  child: Text('A brighter name, a new badge and more perks come with VIP ${widget.level}.', textAlign: TextAlign.center, style: body(12.5, color: P.cream.withValues(alpha: .75))),
                ),
              const SizedBox(height: 20),
              _goldButton('Wear my rewards', () => Navigator.of(context).pop(true)),
              GestureDetector(
                onTap: () => Navigator.of(context).pop(false),
                child: Padding(padding: const EdgeInsets.only(top: 10), child: Text('Later', textAlign: TextAlign.center, style: body(12, color: P.muted))),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
