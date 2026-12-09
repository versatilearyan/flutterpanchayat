/// VIP Benefits (components/vip/VipBenefits.tsx): your membership card and growth points (GET /users/me/stats and
/// /users/me), a level preview, the growth table, each level's privileges and the room themes.
/// This app sells nothing inside it, so the card shows your VIP without a buy button (same rule as the wallet).
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/profile/data/users_api.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/profile/ui/vip_cosmetics_preview.dart';

const _coinsPerGrowth = 100;
const _thresholds = [0, 10000, 50000, 250000, 600000, 1400000, 3000000, 6000000, 10800000, 20000000, 48000000];
const _tiers = [
  ['VIP 1 animated frame', 'VIP 1 chat bubble', 'VIP 1 entry effect', 'VIP 1 badge (always on)', 'Shining name'],
  ['VIP 2 animated frame', 'VIP 2 chat bubble', 'VIP 2 entry effect', 'VIP 2 badge (always on)'],
  ['VIP 3 animated frame', 'VIP 3 chat bubble', 'VIP 3 entry effect', 'VIP 3 badge (always on)', 'Sit in VIP 3+ seats'],
  ['VIP 4 animated frame', 'VIP 4 chat bubble', 'VIP 4 entry effect', 'VIP 4 badge (always on)', '2 extra seats in your room'],
  ['VIP 5 animated frame', 'VIP 5 chat bubble', 'VIP 5 entry effect', 'VIP 5 badge (always on)', 'Royal room themes'],
  ['VIP 6 animated frame', 'VIP 6 chat bubble', 'VIP 6 entry effect', 'VIP 6 badge (always on)', 'Gold name', 'Priority seat on mic'],
  ['VIP 7 animated frame', 'VIP 7 chat bubble', 'VIP 7 entry effect', 'VIP 7 badge (always on)', 'Custom room cover'],
  ['Legendary gift discounts'],
  ['Invite-only Darbar rooms'],
  ['Crown next to your name'],
  ['Top of the VIP ranking'],
];
const _perkIcons = [
  LucideIcons.badgeCheck, LucideIcons.messageSquareQuote, LucideIcons.doorOpen, LucideIcons.armchair, LucideIcons.palette, //
  LucideIcons.gem, LucideIcons.sparkles, LucideIcons.crown, LucideIcons.crown, LucideIcons.crown, LucideIcons.crown,
];
final _themes = [
  ('Darbar Gold', [Color(0xFF7A5A2A), P.surface2]),
  ('Velvet Night', [P.surface2, P.surface]),
  ('Ember Palace', [Color(0xFF7A2F2F), P.surface]),
];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _short(int n) => n >= 10000000 ? '${(n / 10000000).toStringAsFixed(n % 10000000 == 0 ? 0 : 1)}Cr' : n >= 100000 ? '${(n / 100000).toStringAsFixed(n % 100000 == 0 ? 0 : 1)}L' : inr(n);

class VipBenefitsScreen extends StatefulWidget {
  /// Switches the app to the Rooms tab (pages pushed over the tabs can't reach it themselves).
  final VoidCallback? onGoRooms;
  const VipBenefitsScreen({super.key, this.onGoRooms});

  @override
  State<VipBenefitsScreen> createState() => _VipBenefitsScreenState();
}

class _VipBenefitsScreenState extends State<VipBenefitsScreen> {
  int? _points;
  bool _active = false;
  DateTime? _until;
  int _tier = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([getMyStats(), Api.instance.call('/api/v1/users/me', auth: true)]);
      final me = obj(r[1]) ?? const {};
      if (!mounted) return;
      setState(() {
        _points = (r[0] as UserStats).vipPoints;
        // Same rule as the VIP card on the Profile tab
        _active = me['vipActive'] == true || (numOf(me['vipLevel']) ?? 0) > 0 || _points! > 0;
        _until = DateTime.tryParse(str(me['vipExpiresAt']) ?? '');
        _tier = vipLevelFor(_points!, member: _active).level.clamp(1, 11);
      });
    } catch (_) {
      if (mounted) setState(() => _points = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vip = vipLevelFor(_points ?? 0, member: _active);
    final profile = SessionScope.of(context).profile;
    final unlocked = [for (var t = 1; t <= _tier; t++) ..._tiers[t - 1]];
    final coinsToNext = vip.next == null ? 0 : (vip.next! - vip.points) * _coinsPerGrowth;
    final until = _until == null ? '' : '${_until!.day} ${_months[_until!.month - 1]} ${_until!.year}';
    return SubPage(
      title: 'VIP Benefits',
      background: P.wine2,
      child: Container(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.wine2, P.ink])),
        child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
          // Membership card
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.maroonTop, P.wine, P.maroonBottom]),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: P.gold.withValues(alpha: .4)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Avatar(url: profile?.avatarUrl, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(profile?.fullName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
                    Text(_points == null ? '…' : vip.level > 0 ? 'You are VIP ${vip.level}' : 'Not VIP yet', style: body(11.5, color: P.cream.withValues(alpha: .6))),
                  ]),
                ),
                ShaderMask(
                  shaderCallback: (r) => P.foil.createShader(r),
                  child: Text('V${vip.level} ', style: display(34, weight: FontWeight.w800, color: Colors.white).copyWith(fontStyle: FontStyle.italic)),
                ),
              ]),
              const SizedBox(height: 16),
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text('Growth points', style: body(12, weight: FontWeight.w600, color: P.gold)),
                const Spacer(),
                Text.rich(TextSpan(children: [
                  TextSpan(text: inr(vip.points), style: body(12, weight: FontWeight.w700)),
                  if (vip.next != null) TextSpan(text: ' / ${inr(vip.next!)}', style: body(12, color: P.cream.withValues(alpha: .8))),
                ])),
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  height: 10,
                  color: Colors.black.withValues(alpha: .35),
                  alignment: Alignment.centerLeft,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: vip.progress),
                    duration: const Duration(milliseconds: 800),
                    curve: Curves.easeOut,
                    builder: (_, v, _) => FractionallySizedBox(widthFactor: v, heightFactor: 1, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [P.goldLight, P.goldDeep])))),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                vip.level == 0
                    ? 'Subscribe to become VIP 1, then every $_coinsPerGrowth coins you spend adds 1 growth point.'
                    : vip.next != null
                        ? '${inr(vip.next! - vip.points)} pts (spend ${inr(coinsToNext)} coins) to VIP ${vip.level + 1}'
                        : "You've reached the top VIP level",
                style: body(11, color: P.cream.withValues(alpha: .65)),
              ),
              if (vip.level > 0 && until.isNotEmpty) ...[
                const SizedBox(height: 8),
                Center(child: Text('VIP ends $until.', style: body(11, color: P.cream.withValues(alpha: .55)))),
              ],
              const SizedBox(height: 16),
              Text('PREVIEW A LEVEL', style: body(10.5, weight: FontWeight.w700, color: P.cream.withValues(alpha: .55), letterSpacing: 1.7)),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 6,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 1.3,
                children: [
                  for (var t = 1; t <= 11; t++)
                    GestureDetector(
                      onTap: () => setState(() => _tier = t),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: t == _tier ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.goldLight, P.goldDeep]) : null,
                          color: t == _tier ? null : t <= vip.level ? P.gold.withValues(alpha: .25) : Colors.black.withValues(alpha: .3),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: t == _tier ? P.gold : t <= vip.level ? P.gold.withValues(alpha: .5) : P.gold.withValues(alpha: .2)),
                        ),
                        child: Text('V$t', style: body(12, weight: FontWeight.w800, color: t == _tier ? P.onGold : t <= vip.level ? P.gold : P.cream.withValues(alpha: .5))),
                      ),
                    ),
                ],
              ),
            ]),
          ),
          // Only-VIP emoji pack
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [P.surface2, P.surface]),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: P.gold.withValues(alpha: .25)),
            ),
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .3))),
                child: const Text('😎', style: TextStyle(fontSize: 26)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Only-VIP emoji pack', style: display(15, weight: FontWeight.w800)),
                  Text('Special animated emojis just for VIPs, in rooms and chats.', style: body(12, color: P.cream.withValues(alpha: .65))),
                ]),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .4))),
                child: Text('COMING SOON', style: body(10, weight: FontWeight.w800, color: P.gold)),
              ),
            ]),
          ),
          // Growth rate
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.surface2, P.surface]),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: P.gold.withValues(alpha: .25)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('Growth rate', style: display(16, weight: FontWeight.w800)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                  child: Row(children: [Text('1 pt / $_coinsPerGrowth ', style: body(11.5, weight: FontWeight.w800, color: P.gold)), const CoinIcon(size: 12)]),
                ),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                for (final (i, (icon, label)) in const [('🎁', 'Gifts in rooms'), ('💝', 'Profile, CP & BFF gifts'), ('🛍️', 'Shop purchases')].indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      height: 86,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.fg(.05))),
                      child: Column(children: [
                        Text(icon, style: const TextStyle(fontSize: 20)),
                        const SizedBox(height: 2),
                        Text(label, textAlign: TextAlign.center, style: body(11, weight: FontWeight.w600, color: P.cream.withValues(alpha: .8), height: 1.15)),
                      ]),
                    ),
                  ),
                ],
              ]),
              const SizedBox(height: 10),
              Text(
                "Only while you're VIP. Gifts sent from your Bag don't count. Your level never drops while VIP is active; when it ends, growth starts again with your next subscription.",
                style: body(11.5, color: P.cream.withValues(alpha: .6), height: 1.5),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Column(children: [
                  for (final (i, pts) in _thresholds.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      color: vip.level == i + 1 ? P.gold.withValues(alpha: .15) : Colors.black.withValues(alpha: i.isOdd ? .2 : .1),
                      child: Row(children: [
                        SizedBox(
                          width: 52,
                          child: Text('VIP ${i + 1}',
                              style: display(12.5, weight: FontWeight.w800, color: vip.level == i + 1 ? P.gold : vip.level > i + 1 ? P.cream.withValues(alpha: .7) : P.cream.withValues(alpha: .45)).copyWith(fontStyle: FontStyle.italic)),
                        ),
                        Expanded(
                          child: Text(i == 0 ? 'Subscribe' : '${inr(pts)} pts',
                              style: body(12.5, weight: vip.level == i + 1 ? FontWeight.w700 : FontWeight.w400, color: vip.level == i + 1 ? P.cream : P.cream.withValues(alpha: .65))),
                        ),
                        Text(i == 0 ? '' : '${_short(pts * _coinsPerGrowth)} coins', style: body(11, color: P.cream.withValues(alpha: .45))),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 30,
                          child: vip.level > i + 1
                              ? Text('✓', textAlign: TextAlign.end, style: body(12, color: P.speak))
                              : vip.level == i + 1
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4),
                                      decoration: BoxDecoration(color: P.gold, borderRadius: BorderRadius.circular(99)),
                                      child: Text('YOU', textAlign: TextAlign.center, style: body(9.5, weight: FontWeight.w800, color: P.ink)),
                                    )
                                  : const SizedBox(),
                        ),
                      ]),
                    ),
                ]),
              ),
            ]),
          ),
          // Privileges
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: 'VIP $_tier privileges ', style: display(18, weight: FontWeight.w700)),
                TextSpan(text: '· ${unlocked.length}', style: body(14, weight: FontWeight.w600, color: P.muted)),
              ])),
              Text(_tier <= vip.level ? 'Unlocked' : _tier == 1 ? 'Unlocks when you subscribe' : 'Unlocks at ${inr(_thresholds[_tier - 1])} growth points', style: body(12, color: P.muted)),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: .95,
                children: [
                  for (final (i, perk) in unlocked.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                      decoration: BoxDecoration(color: P.wine.withValues(alpha: .6), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .15))),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: P.gold.withValues(alpha: .15), shape: BoxShape.circle),
                          child: Icon(i < _perkIcons.length ? _perkIcons[i] : LucideIcons.crown, size: 20, color: P.gold),
                        ),
                        const SizedBox(height: 8),
                        Text(perk, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: body(11, color: P.cream.withValues(alpha: .85), height: 1.2)),
                      ]),
                    ),
                ],
              ),
            ]),
          ),
          // What the previewed level comes with, from the server
          VipCosmeticsPreview(level: _tier),
          // How to grow
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('How to grow', style: display(18, weight: FontWeight.w700)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: P.wine.withValues(alpha: .6), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .2))),
                child: Row(children: [
                  const CoinIcon(size: 20),
                  const SizedBox(width: 4),
                  Text('$_coinsPerGrowth', style: display(18, weight: FontWeight.w800)),
                  const SizedBox(width: 10),
                  Text('=', style: body(16, color: P.cream.withValues(alpha: .5))),
                  const SizedBox(width: 10),
                  ShaderMask(shaderCallback: (r) => P.foil.createShader(r), child: Text('1 pt', style: display(18, weight: FontWeight.w800, color: Colors.white))),
                  const Spacer(),
                  SizedBox(width: 140, child: Text("Coins you spend while you're VIP", textAlign: TextAlign.end, style: body(11.5, color: P.cream.withValues(alpha: .7)))),
                ]),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .15), borderRadius: BorderRadius.circular(16), border: Border.all(color: P.gold.withValues(alpha: .15))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final t in const ['• Sending gifts', '• Shopping in the Shop', '• Permanent rooms, red packets and anything else paid with coins'])
                    Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t, style: body(12.5, color: P.cream.withValues(alpha: .8)))),
                  const SizedBox(height: 4),
                  Text("When you're not VIP, coins you spend don't add growth.", style: body(11.5, color: P.muted)),
                ]),
              ),
            ]),
          ),
          // Exclusive room themes
          Padding(padding: const EdgeInsets.fromLTRB(16, 28, 16, 12), child: Text('Exclusive room themes', style: display(18, weight: FontWeight.w700))),
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _themes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => Container(
                width: 200,
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: _themes[i].$2),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: P.gold.withValues(alpha: .3)),
                ),
                child: Container(
                  margin: const EdgeInsets.all(8),
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                  alignment: Alignment.bottomLeft,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: P.gold.withValues(alpha: .4))),
                  child: ShaderMask(shaderCallback: (r) => P.foil.createShader(r), child: Text(_themes[i].$1, style: display(15, weight: FontWeight.w700, color: Colors.white))),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
            child: GestureDetector(
              onTap: () {
                Navigator.of(context).maybePop();
                widget.onGoRooms?.call();
              },
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(gradient: LinearGradient(colors: [P.goldLight, P.gold, P.goldDeep]), borderRadius: BorderRadius.circular(99)),
                child: Text('Send gifts in a room to grow', style: display(15, weight: FontWeight.w800, color: P.onGold)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
