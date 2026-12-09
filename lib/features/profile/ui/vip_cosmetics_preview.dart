/// What one VIP level comes with (components/vip/VipCosmeticsPreview.tsx): the frame, chat bubble, entry and badge
/// uploaded for it (GET /vip/cosmetics?level=N), grouped by type. SVGA files can be several MB, so each plays only
/// when tapped; PNGs show as pictures. Signed in, each tile says whether you wear it and has Wear / Take off
/// (POST / DELETE /vip/cosmetics/{id}/wear); the server decides what you may wear and a refusal is shown.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/market/data/market_api.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/features/authentication/state/session.dart';

const _types = ['FRAME', 'BUBBLE', 'ENTRY', 'BADGE'];
const _label = {'FRAME': 'Frame', 'BUBBLE': 'Chat bubble', 'ENTRY': 'Entry', 'BADGE': 'Badge'};

/// Each level's list, kept for a minute (the web's useCachedLoad).
final _cache = <int, (DateTime, List<Cosmetic>)>{};

class VipCosmeticsPreview extends StatefulWidget {
  final int level;
  const VipCosmeticsPreview({super.key, required this.level});

  @override
  State<VipCosmeticsPreview> createState() => _VipCosmeticsPreviewState();
}

class _VipCosmeticsPreviewState extends State<VipCosmeticsPreview> {
  List<Cosmetic>? _list;
  String? _error, _actionError, _busy;
  Set<String>? _worn, _owned;

  @override
  void initState() {
    super.initState();
    _load();
    _loadEquipped();
  }

  @override
  void didUpdateWidget(VipCosmeticsPreview old) {
    super.didUpdateWidget(old);
    if (old.level != widget.level) _load();
  }

  Future<void> _load() async {
    final level = widget.level;
    final hit = _cache[level];
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 1)) {
      setState(() => (_list = hit.$2, _error = null));
      return;
    }
    setState(() => (_list = null, _error = null));
    try {
      final list = await getCosmeticsByLevel(level);
      _cache[level] = (DateTime.now(), list);
      if (mounted && widget.level == level) setState(() => _list = list);
    } on ApiError catch (e) {
      if (mounted && widget.level == level) setState(() => _error = e.message);
    }
  }

  Future<void> _loadEquipped() async {
    try {
      final r = await Future.wait([getEquippedCosmetics(), getCosmeticInventory()]);
      if (mounted) setState(() => (_worn = {for (final c in r[0]) c.id}, _owned = {for (final c in r[1]) c.id}));
    } on ApiError {
      // Tiles show without Wear buttons
    }
  }

  Future<void> _wear(Cosmetic c, bool on) async {
    setState(() => (_busy = c.id, _actionError = null));
    try {
      await wearCosmetic(c.id, on);
      await _loadEquipped();
      // Your profile (and its frame) follows what you wear
      if (mounted) SessionScope.read(context).refresh();
    } on ApiError catch (e) {
      if (mounted) setState(() => _actionError = e.message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final level = widget.level;
    final list = _list;
    Widget box(Widget child) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
          child: child,
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('VIP $level cosmetics', style: display(18, weight: FontWeight.w700)),
        if (_error != null)
          box(Row(children: [
            Expanded(child: Text("Couldn't load VIP $level cosmetics. $_error", style: body(12.5, color: P.cream.withValues(alpha: .8)))),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _load,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: P.fg(.06), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(LucideIcons.rotateCcw, size: 13, color: P.cream), const SizedBox(width: 4), Text('Retry', style: body(12, weight: FontWeight.w700))]),
              ),
            ),
          ]))
        else if (list == null)
          box(const Center(child: Spinner()))
        else if (list.isEmpty)
          box(Text('No cosmetics have been uploaded for VIP $level yet.', style: body(12.5, color: P.muted)))
        else ...[
          const SizedBox(height: 2),
          Text('What VIP $level comes with. Tap an animation to play it.', style: body(12, color: P.muted)),
          if (_actionError != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: const Color(0x1AE2404A), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x4DE2404A))),
              child: Text(_actionError!, style: body(12, weight: FontWeight.w600, color: const Color(0xFFC62833))),
            ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .62,
            children: [
              for (final t in _types)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: P.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: P.line)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_label[t]!.toUpperCase(), style: body(11, weight: FontWeight.w700, color: P.cream.withValues(alpha: .6), letterSpacing: 1.3)),
                    const SizedBox(height: 8),
                    Expanded(
                      child: switch ([for (final c in list) if (c.type == t) c]) {
                        final items when items.isEmpty => Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(12)),
                            child: Text('Not uploaded yet', style: body(11, color: P.muted)),
                          ),
                        final items => ListView(padding: EdgeInsets.zero, children: [
                            for (final c in items)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _Tile(
                                  item: c,
                                  worn: _worn?.contains(c.id),
                                  owned: _owned == null ? null : (_owned!.contains(c.id) || (_worn?.contains(c.id) ?? false)),
                                  busy: _busy == c.id,
                                  disabled: _busy != null,
                                  onWear: (on) => _wear(c, on),
                                ),
                              ),
                          ]),
                      },
                    ),
                  ]),
                ),
            ],
          ),
        ],
      ]),
    );
  }
}

class _Tile extends StatefulWidget {
  final Cosmetic item;
  final bool? worn, owned;
  final bool busy, disabled;
  final void Function(bool on) onWear;
  const _Tile({required this.item, this.worn, this.owned, required this.busy, required this.disabled, required this.onWear});

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _play = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.item;
    final wide = c.type == 'ENTRY' || c.type == 'BUBBLE';
    final png = c.format == 'PNG';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(
        aspectRatio: wide ? 2 : 1,
        child: Container(
          decoration: BoxDecoration(color: const Color(0xFF1A1420), borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: png || _play
              ? Padding(padding: EdgeInsets.all(png ? 8 : 0), child: MediaArt(url: c.url, type: c.format))
              : GestureDetector(
                  onTap: () => setState(() => _play = true),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(color: Color(0x26FFFFFF), shape: BoxShape.circle),
                      child: const Icon(LucideIcons.play, size: 16, color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    Text('Play', style: body(11, weight: FontWeight.w700, color: Colors.white)),
                  ]),
                ),
        ),
      ),
      const SizedBox(height: 4),
      Row(children: [
        Text('VIP ${c.level ?? ''}', style: body(10.5, color: P.cream.withValues(alpha: .6))),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(color: P.fg(.08), borderRadius: BorderRadius.circular(4)),
          child: Text(c.format ?? '', style: body(10.5, weight: FontWeight.w700)),
        ),
      ]),
      if (widget.owned == false)
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(vertical: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: P.fg(.05), borderRadius: BorderRadius.circular(99)),
          child: Text('Not unlocked', style: body(11, weight: FontWeight.w700, color: P.muted)),
        )
      else if (widget.owned == true && widget.worn != null)
        GestureDetector(
          onTap: widget.disabled ? null : () => widget.onWear(!widget.worn!),
          child: Opacity(
            opacity: widget.disabled && !widget.busy ? .6 : 1,
            child: Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(vertical: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.worn! ? P.gold : P.fg(.06),
                borderRadius: BorderRadius.circular(99),
              ),
              child: widget.busy
                  ? SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: widget.worn! ? P.onGold : P.cream))
                  : Text(widget.worn! ? 'Wearing · Take off' : 'Wear', style: body(11, weight: FontWeight.w700, color: widget.worn! ? P.onGold : P.cream)),
            ),
          ),
        ),
    ]);
  }
}
