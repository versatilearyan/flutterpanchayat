/// The CP Room Pass sheet (the web's CpRoomPassSheet, components/cp/CpRoomPass.tsx): the 4 rewards, "Dono ko milega",
/// the plans with their rates, and the buy button. In the app it's paid through Google Play, at Google's rate for it.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/authentication/state/session.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast;
import 'package:panchayat/features/cp/data/cp_api.dart';
import 'package:panchayat/features/cp/ui/cp_pass_chip.dart';
import 'package:panchayat/features/market/state/play_store.dart';
import 'package:panchayat/features/profile/data/users_api.dart' show getPublicProfile;
import 'package:panchayat/shared/effects/vip_effects.dart';
import 'package:panchayat/shared/widgets/common.dart';
import 'package:panchayat/shared/widgets/kit.dart';

Future<void> openCpPassSheet(BuildContext context) => openSheet<void>(
      context,
      title: 'CP Room Pass',
      tall: true,
      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A1230), Color(0xFF2A0B22), Color(0xFF140812)], stops: [0, .3, 1]),
      builder: (_) => const _PassSheet(),
    );

const _pairLabel = {'GIRL_BOY': 'Girl + Boy', 'BOY_BOY': 'Boy + Boy', 'GIRL_GIRL': 'Girl + Girl'};
const _cream = Color(0xFFF7EDE2);
const _gold = Color(0xFFE7BC72);

class _PassSheet extends StatefulWidget {
  const _PassSheet();
  @override
  State<_PassSheet> createState() => _PassSheetState();
}

class _PassSheetState extends State<_PassSheet> {
  List<CpRoomPlan>? _plans;
  Map<String, PlayItem> _play = const {};
  CpPass? _pass;
  String? _partnerPhoto, _partnerId;
  String? _pick, _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    cpPassVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    cpPassVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (plans, pass, play) = await (cpRoomPlans(), cpMyPass(), PlayStore.instance.items('CP_ROOM')).wait;
      if (!mounted) return;
      setState(() {
        _error = null;
        _plans = plans;
        _pass = pass;
        _play = {for (final i in play) i.productId: i};
        final on = [for (final p in plans) if (_play.containsKey(p.id)) p];
        if (!on.any((p) => p.id == _pick)) _pick = (on.where((p) => p.code == 'CP_3M').firstOrNull ?? on.firstOrNull)?.id;
      });
      final who = pass.partnerId;
      if (who != null && who != _partnerId) {
        _partnerId = who;
        final p = await getPublicProfile(who);
        if (mounted) setState(() => _partnerPhoto = p.avatarUrl);
      }
    } catch (_) {
      if (mounted && _plans == null) setState(() => _error = "Couldn't load. Try again.");
    }
  }

  Future<void> _buy(PlayItem item) async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await PlayStore.instance.buy(item);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.message case final m?) showToast(context, m);
    // The celebration comes to both partners from the server (cp_proposal_prompt.dart)
    if (r.ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final pass = _pass, plans = _plans;
    final me = SessionScope.of(context).profile;
    final onSale = [for (final p in plans ?? const <CpRoomPlan>[]) if (_play.containsKey(p.id)) p];
    final plan = onSale.where((p) => p.id == _pick).firstOrNull;
    final shown = plan ?? plans?.firstOrNull;
    final item = plan == null ? null : _play[plan.id];
    // Per day of the 1-month plan: what "% bachat" is measured against
    final month = onSale.where((p) => p.code == 'CP_1M').firstOrNull ?? onSale.where((p) => p.days == 30).firstOrNull;
    final monthDay = month == null ? null : _play[month.id]!.amount / month.days;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error != null) ErrorBox(message: _error!, onRetry: _load),
        if (pass != null && !pass.hasCp) _note('CP Room Pass CP couples ke liye hai. Pehle kisi ko CP propose karo 💍'),
        if (pass != null && pass.active) const Padding(padding: EdgeInsets.only(bottom: 12), child: Center(child: CpPassChip(onSheet: true))),
        if (pass != null && pass.pending)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(16), border: Border.all(color: _gold.withValues(alpha: .3))),
            child: Row(children: [
              const Icon(LucideIcons.clock, size: 16, color: _gold),
              const SizedBox(width: 6),
              Expanded(child: Text('Munshi ji aapka payment check kar rahe hain', style: body(13, weight: FontWeight.w700, color: _gold))),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Avatar(url: me?.avatarUrl, size: 36),
            const SizedBox(width: 8),
            const Icon(Icons.favorite, size: 16, color: Color(0xFFFF6F91)),
            const SizedBox(width: 8),
            if (pass?.partnerId != null)
              Avatar(url: _partnerPhoto, size: 36)
            else
              Container(width: 36, height: 36, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .1))),
            const SizedBox(width: 12),
            Text('Dono ko milega', style: display(14, weight: FontWeight.w800, color: Colors.white)),
          ]),
        ),
        if (shown != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 214,
            child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, children: [
              _preview('Frame', shown.reward('FRAME'), (r) => _frame(r, me?.avatarUrl)),
              _preview('Chat bubble', shown.reward('CHAT_BUBBLE'), _bubble),
              _preview('Entry', shown.reward('ENTRY'), _entry),
              _preview('Home effect · ${_pairLabel[pass?.pairVariant] ?? 'Girl + Boy'}', shown.reward('HOME_EFFECT'), _home),
            ]),
          ),
        ],
        const SizedBox(height: 6),
        Text('Couple Room + frame, chat bubble, entry aur home page effect, dono partners ke liye.', textAlign: TextAlign.center, style: body(11.5, color: _cream.withValues(alpha: .6))),
        const SizedBox(height: 18),
        if (plans == null)
          if (_error == null) Container(height: 160, alignment: Alignment.center, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(16)), child: const Spinner()) else const SizedBox.shrink()
        else if (onSale.isEmpty)
          _note('CP Room Pass app mein jald aa raha hai 💞')
        else ...[
          LayoutBuilder(builder: (context, k) {
            final w = (k.maxWidth - 10) / 2;
            return Wrap(spacing: 10, runSpacing: 12, children: [for (final p in onSale) SizedBox(width: w, child: _planCard(p, _play[p.id]!, monthDay))]);
          }),
          const SizedBox(height: 16),
          _payButton(item, enabled: item != null && pass != null && pass.hasCp && !pass.pending && !_busy),
          const SizedBox(height: 8),
          Text('Google Play se surakshit payment (UPI, card, Google Pay). Payment hote hi dono ke liye Couple Room khul jaayega. Pass khatam hone pe rewards bhi chale jaate hain.', textAlign: TextAlign.center, style: body(11, color: _cream.withValues(alpha: .55))),
        ],
      ]),
    );
  }

  Widget _note(String text) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
        child: Text(text, textAlign: TextAlign.center, style: body(12.5, color: _cream.withValues(alpha: .8))),
      );

  Widget _payButton(PlayItem? item, {required bool enabled}) => GestureDetector(
        onTap: enabled ? () => _buy(item!) : null,
        child: Opacity(
          opacity: enabled || _busy ? 1 : .5,
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A8), Color(0xFFE7A93A)]),
              boxShadow: const [BoxShadow(color: Color(0xFF9A5A00), offset: Offset(0, 4))],
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(LucideIcons.sparkles, size: 16, color: Color(0xFF5A1A00)),
              const SizedBox(width: 8),
              Text(_busy ? 'Google Play khul raha hai…' : item == null ? 'Plan chuno' : '${item.price} mein kharido', style: display(15, weight: FontWeight.w900, color: const Color(0xFF5A1A00))),
            ]),
          ),
        ),
      );

  Widget _planCard(CpRoomPlan p, PlayItem item, double? monthDay) {
    final on = p.id == _pick;
    final saved = monthDay != null && p.days > 30 ? ((1 - item.amount / p.days / monthDay) * 100).round() : 0;
    return GestureDetector(
      onTap: () => setState(() => _pick = p.id),
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: on ? null : Colors.white.withValues(alpha: .06),
            gradient: on ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5A1236), Color(0xFF2A0B22)]) : null,
            border: Border.all(width: 2, color: on ? _gold : Colors.white.withValues(alpha: .1)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name, style: display(15, weight: FontWeight.w800, color: Colors.white)),
            const SizedBox(height: 2),
            FittedBox(fit: BoxFit.scaleDown, child: Text(item.price, style: display(20, weight: FontWeight.w900, color: _gold))),
            Text.rich(
              TextSpan(text: '${item.money(item.amount / p.days * 30)}/mahina', children: [
                if (saved > 0) TextSpan(text: ' $saved% bachat', style: body(11, weight: FontWeight.w700, color: const Color(0xFF7DFF9A))),
              ]),
              style: body(11, color: _cream.withValues(alpha: .65)),
            ),
          ]),
        ),
        if (p.tag case final t?)
          Positioned(
            right: 8,
            top: -8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xFFE5484D), _gold])),
              child: Text(t, style: body(10, weight: FontWeight.w800, color: Colors.white)),
            ),
          ),
      ]),
    );
  }

  /* ---------------- the rewards ---------------- */

  Widget _preview(String title, CpPlanReward? r, Widget Function(CpPlanReward) draw) => Container(
        width: 160,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withValues(alpha: .1))),
        child: Column(children: [
          SizedBox(
            height: 168,
            width: double.infinity,
            child: ClipRect(child: Center(child: r == null ? Text('Jald aa raha hai', style: body(11, color: _cream.withValues(alpha: .5))) : draw(r))),
          ),
          const SizedBox(height: 6),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, weight: FontWeight.w700, color: _cream.withValues(alpha: .85))),
        ]),
      );

  FxLayout _layout(CpPlanReward r) => VipFx.withFit(layoutFor(1), r.fit);

  Widget _frame(CpPlanReward r, String? photo) => VipAvatar(frame: FxPiece(r.url, _layout(r)), size: 70, avatar: (s) => Avatar(url: photo, size: s));

  Widget _bubble(CpPlanReward r) => VipBubble(
        bubble: FxPiece(r.url, _layout(r)),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('Hello jaan 💞', style: body(12, weight: FontWeight.w600, color: Colors.white))),
      );

  Widget _entry(CpPlanReward r) {
    final l = _layout(r);
    const w = 138.0;
    return SizedBox(
      width: w,
      height: w / l.entryRatio,
      child: Stack(children: [
        Positioned.fill(child: MediaArt(url: r.url, type: fxType(r.url), fit: BoxFit.fill, quiet: true)),
        Positioned(
          left: w * l.entryLeft,
          right: w * l.entryRight,
          top: 0,
          bottom: 0,
          child: Align(alignment: Alignment.centerLeft, child: Text('Aap aa gaye 💞', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(9, weight: FontWeight.w800, color: Colors.white))),
        ),
      ]),
    );
  }

  Widget _home(CpPlanReward r) => Container(
        height: 166,
        width: 166 * 1080 / 2340,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: const Color(0xFF141018), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white.withValues(alpha: .15))),
        child: Align(alignment: Alignment.topCenter, child: VipPageEffect(page: FxPage(r.url, VipFx.pageRatio(r.fit)))),
      );
}

/* ---------------- CP Room Pass is on ---------------- */

/// "CP Room Pass on!" with hearts and stars flying out, for both partners (the web's CpRoomPassListener).
class CpPassParty extends StatefulWidget {
  final VoidCallback onOpen, onLater;
  const CpPassParty({super.key, required this.onOpen, required this.onLater});
  @override
  State<CpPassParty> createState() => _CpPassPartyState();
}

class _CpPassPartyState extends State<CpPassParty> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat(count: 2);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.black.withValues(alpha: .78),
        child: Stack(alignment: Alignment.center, children: [
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => Stack(alignment: Alignment.center, children: [
                for (var i = 0; i < 22; i++)
                  Builder(builder: (_) {
                    final t = ((_c.value * 2400 - (i % 5) * 60) / 1800).clamp(0.0, 1.0);
                    final e = Curves.easeOut.transform(t);
                    final dir = Offset.fromDirection(i / 22 * 6.2831853);
                    return Transform.translate(
                      offset: Offset(dir.dx * (140 + (i % 3) * 40) * e, dir.dy * (150 + (i % 4) * 30) * e),
                      child: Opacity(opacity: t < .5 ? 1 : (1 - t) * 2, child: Transform.scale(scale: .3 + .9 * e, child: Text(i.isEven ? '💖' : '✨', style: const TextStyle(fontSize: 22)))),
                    );
                  }),
              ]),
            ),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: .6, end: 1),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              width: 320,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5A1236), Color(0xFF2A0B22)]),
                border: Border.all(width: 2, color: _gold.withValues(alpha: .7)),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('💞', style: TextStyle(fontSize: 40)),
                Text('CP Room Pass on!', style: display(22, weight: FontWeight.w900, color: _gold)),
                const SizedBox(height: 4),
                Text('Payment verify ho gaya. Couple Room khul gaya, aur dono ko 4 rewards mile: frame, chat bubble, entry aur home effect.', textAlign: TextAlign.center, style: body(13, color: _cream.withValues(alpha: .8))),
                const SizedBox(height: 16),
                GestureDetector(
                  onTap: widget.onOpen,
                  child: Container(
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A8), Color(0xFFE7A93A)])),
                    child: Text('Open Couple Room', style: display(15, weight: FontWeight.w900, color: const Color(0xFF5A1A00))),
                  ),
                ),
                TextButton(onPressed: widget.onLater, child: Text('Baad mein', style: body(13, weight: FontWeight.w600, color: _cream.withValues(alpha: .7)))),
              ]),
            ),
          ),
        ]),
      );
}
