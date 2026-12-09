/// Pinned at the top of Chats for people who are in a Parivar: the family chat, with its last line (the web's
/// ParivarChatRow, components/parivar/ParivarChatRow.tsx). Tapping opens the Parivar chat. Refreshed every 30 s.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/features/parivar/data/parivar_api.dart';
import 'package:panchayat/features/parivar/ui/parivar_chat_screen.dart';
import 'package:panchayat/features/parivar/ui/parivar_ui.dart';
import 'package:panchayat/shared/widgets/kit.dart' show inr, pushPage;
import 'package:panchayat/shared/widgets/net_image.dart';

class ParivarChatRow extends StatefulWidget {
  const ParivarChatRow({super.key});
  @override
  State<ParivarChatRow> createState() => _ParivarChatRowState();
}

class _ParivarChatRowState extends State<ParivarChatRow> {
  /// Kept for the visit, so the row is there at once when Chats opens again.
  static ParivarProfile? _kept;
  static String? _keptLast, _keptAt;

  ParivarProfile? _p = _kept;
  String? _last = _keptLast, _at = _keptAt;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final me = obj(await Api.instance.call('/api/v1/parivar/me', auth: true, forbiddenIsAccess: true)) ?? const {};
      final id = str(me['parivarId']);
      if (me['enabled'] == false || id == null) {
        _kept = null;
        if (mounted) setState(() => _p = null);
        return;
      }
      final p = await parivarProfile(id);
      String? last, at;
      try {
        final c = await parivarChat(id, 0);
        final m = c.messages.isEmpty ? null : c.messages.last;
        if (m != null) {
          last = _preview(m);
          at = m.at;
        }
      } catch (_) {}
      _kept = p;
      _keptLast = last;
      _keptAt = at;
      if (mounted) {
        setState(() {
          _p = p;
          _last = last;
          _at = at;
        });
      }
    } catch (_) {
      // Not in a Parivar (or offline): keep what was shown
    }
  }

  static String _preview(PvChatMsg m) {
    if (m.kind != 'SYSTEM') return '${m.name != null ? '${m.name}: ' : ''}${m.text}';
    final rp = parseRedPacket(m.text);
    if (rp != null) return '🧧 ${rp.from} ne red packet bheja (${inr(rp.total)} coins)';
    final gc = parseGiftCard(m.text);
    if (gc != null) return '🎁 ${gc.from} sent ${gc.everyone ? 'everyone' : gc.self ? 'themselves' : gc.to} a gift';
    final rc = parseRewardCard(m.text);
    if (rc != null) return '🎖️ ${rc.from} won ${rc.name} from a chest${rc.plus > 0 ? ' (+${rc.plus} more)' : ''}';
    final wc = parseWelcomeCard(m.text);
    if (wc != null) return '👋 ${wc.name} joined the family';
    final dc = parseDonationCard(m.text);
    if (dc != null) return '💰 ${dc.name} donated ${inr(dc.amount)} Family Fund';
    return m.text;
  }

  static String _clock(String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    final now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${months[d.month - 1]}';
  }

  Color _color(String hex) {
    final h = hex.replaceFirst('#', '');
    final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
    return v == null ? P.gold : Color(v);
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (p == null) return const SizedBox.shrink();
    final c = _color(p.color);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => pushPage(context, ParivarChatScreen(id: p.id, profile: p)).then((_) => _load()),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: P.fg(.04), border: Border.all(color: P.fg(.06))),
            child: Row(children: [
              FramedPicture(
                frame: p.frame,
                size: 50,
                child: p.logoUrl != null
                    ? netImage(p.logoUrl!, cacheWidth: 200, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())
                    : Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(-.4, -.5), colors: [c.withValues(alpha: .67), c.withValues(alpha: .2)])),
                        child: Text(p.emblem, style: const TextStyle(fontSize: 24)),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(16.5))),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: P.gold.withValues(alpha: .6))),
                      child: Text('Parivar', style: body(10.5, weight: FontWeight.w700, color: P.gold)),
                    ),
                    const SizedBox(width: 6),
                    SignBadge(sign: p.sign, frame: p.frame, height: 22),
                  ]),
                  const SizedBox(height: 2),
                  Text(_last ?? 'Say hello to your Parivar', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, color: P.cream.withValues(alpha: .55))),
                ]),
              ),
              const SizedBox(width: 8),
              Text(_clock(_at), style: body(11.5, color: P.cream.withValues(alpha: .4))),
            ]),
          ),
        ),
      ),
    );
  }
}
