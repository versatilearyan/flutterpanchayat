/// The silent observer (a trusted staff account, invisible in rooms) can act on an account from inside the room
/// (components/rooms/ObserverBan.tsx): ban it (1 day, 7 days, 30 days or for good), send Daroga ji's warning, and
/// put on or lift restrictions (chat, seat, emote, gifting, moment bans; coin and top-up freezes).
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/chat/ui/chat_screen.dart' show showToast, confirmDialog;
import 'package:panchayat/shared/widgets/kit.dart' show errOr;

final _observer = <String, Future<bool>>{};

/// Is the signed-in account a silent observer? Asked once per account (a failed ask isn't kept).
Future<bool> isObserver(String userId) {
  final key = userId;
  return _observer[key] ??= Api.instance.call('/api/v1/observer/me', auth: true).then((d) => obj(d)?['observer'] == true, onError: (_) {
    _observer.remove(key);
    return false;
  });
}

const _lengths = [(1, '1 day'), (7, '7 days'), (30, '30 days'), (null, 'Permanent')];
const _warnText =
    'Your behaviour in the room was reported to the safety team. This is a warning: please be respectful and follow the Panchayat rules. If it happens again, your account can be muted or banned.';
const _kindLabel = {
  'CHAT_BAN': 'Chat ban',
  'MOMENT_BAN': 'Moment ban',
  'SEAT_BAN': 'Seat ban',
  'EMOTE_BAN': 'Emote ban',
  'GIFT_BAN': 'Gifting ban',
  'COIN_FREEZE': 'Coins freeze',
  'TOPUP_FREEZE': 'Top-up freeze',
};
const _kindOrder = ['CHAT_BAN', 'SEAT_BAN', 'EMOTE_BAN', 'GIFT_BAN', 'MOMENT_BAN', 'COIN_FREEZE', 'TOPUP_FREEZE'];

const _red = Color(0xFFA42323), _redBg = Color(0xFFFDF0F0), _redLine = Color(0xFFF3C4C4), _grey = Color(0xFF6D6575), _chipLine = Color(0xFFE6DADA);
const _amber = Color(0xFFB45309);

class ObserverPanel extends StatefulWidget {
  final String roomId, userId, name;
  final VoidCallback onDone;
  const ObserverPanel({super.key, required this.roomId, required this.userId, required this.name, required this.onDone});

  @override
  State<ObserverPanel> createState() => _ObserverPanelState();
}

class _ObserverPanelState extends State<ObserverPanel> {
  int? _days = 7;
  final _reason = TextEditingController();
  final _warn = TextEditingController(text: _warnText);
  bool _busy = false, _warnOpen = false, _warnBusy = false;
  List<String>? _active;
  String? _kindBusy;

  String get _base => '/api/v1/voice-rooms/${Uri.encodeComponent(widget.roomId)}/observer';

  @override
  void initState() {
    super.initState();
    Api.instance.call('$_base/restrictions?user=${Uri.encodeComponent(widget.userId)}', auth: true).then(_read, onError: (_) {
      if (mounted) setState(() => _active = []);
    });
  }

  @override
  void dispose() {
    _reason.dispose();
    _warn.dispose();
    super.dispose();
  }

  void _read(dynamic d) {
    if (mounted) setState(() => _active = [for (final r in listOf(obj(d)?['active'])) '${obj(r)?['kind']}']);
  }

  Future<void> _ban() async {
    final n = widget.name, d = _days;
    if (!await confirmDialog(context, 'Ban $n?', "Ban $n's account ${d != null ? 'for $d day${d == 1 ? '' : 's'}' : 'for good'}? They are signed out and removed from the room.", 'Ban')) return;
    setState(() => _busy = true);
    try {
      await Api.instance.call('$_base/ban', method: 'POST', auth: true, body: {'user': widget.userId, 'days': d, 'reason': _reason.text.trim()});
      if (!mounted) return;
      showToast(context, '$n is banned');
      widget.onDone();
    } catch (e) {
      if (mounted) showToast(context, errOr(e, "Couldn't ban. Try again."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendWarn() async {
    setState(() => _warnBusy = true);
    try {
      await Api.instance.call('$_base/warn', method: 'POST', auth: true, body: {'user': widget.userId, 'message': _warn.text.trim()});
      if (!mounted) return;
      showToast(context, 'Daroga ji warned ${widget.name}');
      setState(() => _warnOpen = false);
    } catch (e) {
      if (mounted) showToast(context, errOr(e, "Couldn't send the warning. Try again."));
    } finally {
      if (mounted) setState(() => _warnBusy = false);
    }
  }

  Future<void> _toggle(String kind) async {
    final on = !(_active ?? const []).contains(kind);
    setState(() => _kindBusy = kind);
    try {
      _read(await Api.instance.call('$_base/restrict', method: 'POST', auth: true, body: {'user': widget.userId, 'kind': kind, 'on': on, 'days': _days, 'reason': _reason.text.trim()}));
      if (mounted) showToast(context, on ? '${_kindLabel[kind]} on ${widget.name}' : '${_kindLabel[kind]} lifted');
    } catch (e) {
      if (mounted) showToast(context, errOr(e, "Couldn't change it. Try again."));
    } finally {
      if (mounted) setState(() => _kindBusy = null);
    }
  }

  Widget _chip(String label, bool on, VoidCallback? onTap) => Opacity(
        opacity: onTap == null ? .6 : 1,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: on ? _red : Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: on ? _red : _chipLine)),
            child: Text(label, style: body(12, weight: FontWeight.w700, color: on ? Colors.white : _grey)),
          ),
        ),
      );

  Widget _btn(String label, Color bg, Color fg, VoidCallback? onTap, {IconData? icon, Color? line}) => Opacity(
        opacity: onTap == null ? .5 : 1,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99), border: line == null ? null : Border.all(color: line)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)],
              Text(label, style: body(13.5, weight: FontWeight.w800, color: fg)),
            ]),
          ),
        ),
      );

  InputDecoration _input(String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _chipLine)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _red)),
      );

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _redBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: _redLine)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(LucideIcons.ban, size: 16, color: _red),
            const SizedBox(width: 6),
            Text('Ban account (safety team)', style: body(12.5, weight: FontWeight.w800, color: _red)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final (d, l) in _lengths) _chip(l, _days == d, () => setState(() => _days = d))]),
          const SizedBox(height: 8),
          TextField(controller: _reason, maxLength: 200, style: body(13, color: const Color(0xFF1F1D3A)), decoration: _input('Reason (they see it)').copyWith(counterText: '')),
          const SizedBox(height: 8),
          _btn(_busy ? 'Banning…' : 'Ban account', _red, Colors.white, _busy ? null : _ban),
          const SizedBox(height: 12),
          const Divider(height: 1, color: _redLine),
          const SizedBox(height: 10),
          if (_warnOpen) ...[
            Row(children: [
              const Icon(LucideIcons.triangleAlert, size: 16, color: _amber),
              const SizedBox(width: 6),
              Text('Warning from Daroga ji', style: body(12.5, weight: FontWeight.w800, color: _amber)),
            ]),
            const SizedBox(height: 8),
            TextField(controller: _warn, maxLength: 900, minLines: 3, maxLines: 5, onChanged: (_) => setState(() {}), style: body(13, color: const Color(0xFF1F1D3A)), decoration: _input('').copyWith(counterText: '')),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: _btn(_warnBusy ? 'Sending…' : 'Send warning', const Color(0xFFD97706), Colors.white, _warnBusy || _warn.text.trim().isEmpty ? null : _sendWarn)),
              const SizedBox(width: 8),
              SizedBox(width: 90, child: _btn('Cancel', Colors.white, _grey, () => setState(() => _warnOpen = false), line: _chipLine)),
            ]),
          ] else
            _btn('Send warning', const Color(0xFFFFF4E0), _amber, () => setState(() {
                  _warn.text = _warnText;
                  _warnOpen = true;
                }), icon: LucideIcons.triangleAlert, line: const Color(0xFFF5D49A)),
          const SizedBox(height: 12),
          const Divider(height: 1, color: _redLine),
          const SizedBox(height: 10),
          Text('Restrictions', style: body(12.5, weight: FontWeight.w800, color: _red)),
          Text('Tap to put on (for the length above), tap again to lift.', style: body(11, color: const Color(0xFF8D7070))),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in _kindOrder)
              () {
                final on = (_active ?? const []).contains(k);
                return _chip(_kindBusy == k ? '…' : on ? '✓ ${_kindLabel[k]}' : _kindLabel[k]!, on, _active == null || _kindBusy != null ? null : () => _toggle(k));
              }(),
          ]),
        ]),
      );
}
