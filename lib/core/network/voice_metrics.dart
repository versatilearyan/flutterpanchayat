/// Voice timings measured on this phone, sent to the server in small batches (lib/api/voice-metrics.ts,
/// VoiceMetricsController). Numbers and fixed words only, never a token or an address. A lost batch doesn't matter:
/// nothing is retried, and it never gets in the way of the call.
library;

import 'dart:async';

import 'package:panchayat/core/network/api_client.dart';

final List<Map<String, Object>> _waiting = [];
Timer? _timer;

void reportVoiceMetric(String name, {int? ms, String? reason}) {
  if (_waiting.length >= 20) return;
  _waiting.add({'name': name, 'ms': ?ms, 'reason': ?reason});
  _timer ??= Timer(const Duration(seconds: 4), () {
    _timer = null;
    final batch = List.of(_waiting);
    _waiting.clear();
    Api.instance.call('/api/v1/voice-metrics', method: 'POST', auth: true, body: batch).catchError((_) => null);
  });
}
