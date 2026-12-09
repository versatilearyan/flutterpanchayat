/// Raja Mantri Chor Sipahi (the web's lib/api/rmcs.ts). Same endpoints and live topics.
///   GET  /api/v1/voice-rooms/{id}/rmcs                     the table as this player sees it
///   POST …/rmcs/sit | stand | start | lobby | public | size | pick | chat
///   A key "t:<id>" is a table with no voice room: /api/v1/rmcs/t/{id}
library;

import 'dart:ui' show Color;

import 'package:panchayat/core/network/api_client.dart';

final _api = Api.instance;
double _num(dynamic v, [double d = 0]) => (numOf(v) ?? d).toDouble();
String? _s(dynamic v) => v is String ? v : (v is num ? v.toString() : null);

class RoleInfo {
  final String name, icon, line;
  final int points;
  final Color tone;
  const RoleInfo(this.name, this.icon, this.points, this.tone, this.line);
}

const roleInfo = <String, RoleInfo>{
  'RAJA': RoleInfo('Raja', '👑', 1000, Color(0xFFFFC83D), 'Tum Raja ho! 1000 point pakke.'),
  'MANTRI': RoleInfo('Mantri', '🧠', 800, Color(0xFF7C4DFF), 'Tum Mantri ho! Chor ko pehchano.'),
  'SIPAHI': RoleInfo('Sipahi', '🛡️', 500, Color(0xFF2F9BFF), 'Tum Sipahi ho. 500 point.'),
  'CHOR': RoleInfo('Chor', '🦹', 0, Color(0xFFFF4D6D), 'Tum Chor ho! Chhupe raho, pakde mat jana.'),
  'PRAJAA': RoleInfo('Prajaa', '🧑‍🌾', 300, Color(0xFF2EC27E), 'Tum Prajaa ho. 300 point.'),
};

class RmcsSeat {
  final String id, name;
  final String? avatarUrl, role;
  final bool bot;
  final int score, gain;
  const RmcsSeat({required this.id, required this.name, this.avatarUrl, this.role, this.bot = false, this.score = 0, this.gain = 0});
}

class RmcsChat {
  final String k, from, name;
  final String? text, e;
  final int t;
  const RmcsChat({required this.k, required this.from, required this.name, this.text, this.e, required this.t});
}

RmcsChat? readRmcsChat(dynamic raw) {
  final o = obj(raw) ?? const {};
  final k = o['k'] == 'emote' ? 'emote' : o['k'] == 'chat' ? 'chat' : null;
  if (k == null) return null;
  return RmcsChat(k: k, from: _s(o['from']) ?? '', name: _s(o['name']) ?? 'Khiladi', text: _s(o['text']), e: _s(o['e']), t: _num(o['t'], DateTime.now().millisecondsSinceEpoch.toDouble()).toInt());
}

class RmcsTable {
  final String phase; // NONE LOBBY DEAL GUESS RESULT ENDED
  final int round, rounds, size, version;
  final String host, roomId;
  final double endsAt, serverTime;
  final String? picked;
  final bool caught, enabled;
  final List<RmcsSeat> seats;
  final List<RmcsChat> chat;
  final List<String> emotes, winners;
  final ({String code, bool public})? table;
  const RmcsTable({
    required this.phase,
    required this.round,
    required this.rounds,
    required this.size,
    required this.version,
    required this.host,
    required this.roomId,
    required this.endsAt,
    required this.serverTime,
    this.picked,
    this.caught = false,
    this.enabled = true,
    this.seats = const [],
    this.chat = const [],
    this.emotes = const [],
    this.winners = const [],
    this.table,
  });
}

const _phases = ['NONE', 'LOBBY', 'DEAL', 'GUESS', 'RESULT', 'ENDED'];

RmcsTable readRmcsTable(dynamic raw) {
  final o = obj(raw) ?? const {};
  final tb = obj(o['table']);
  return RmcsTable(
    phase: _phases.contains(o['phase']) ? o['phase'] as String : 'NONE',
    round: _num(o['round']).toInt(),
    rounds: _num(o['rounds'], 5).toInt(),
    size: _num(o['size'], 4).toInt(),
    host: _s(o['host']) ?? '',
    endsAt: _num(o['endsAt']),
    serverTime: _num(o['serverTime'], DateTime.now().millisecondsSinceEpoch.toDouble()),
    version: _num(o['version']).toInt(),
    picked: _s(o['picked']),
    caught: o['caught'] == true,
    enabled: o['enabled'] != false,
    roomId: _s(o['roomId']) ?? '',
    table: tb == null ? null : (code: _s(tb['code']) ?? '', public: tb['public'] != false),
    seats: [
      for (final x in (o['seats'] is List ? o['seats'] as List : const []))
        () {
          final s = obj(x) ?? const {};
          return RmcsSeat(
            id: _s(s['id']) ?? '',
            name: _s(s['name']) ?? 'Khiladi',
            avatarUrl: _s(s['avatarUrl']),
            bot: s['bot'] == true,
            score: _num(s['score']).toInt(),
            gain: _num(s['gain']).toInt(),
            role: roleInfo.containsKey(s['role']) ? s['role'] as String : null,
          );
        }(),
    ],
    chat: [for (final c in (o['chat'] is List ? o['chat'] as List : const [])) ?readRmcsChat(c)],
    emotes: [for (final e in (o['emotes'] is List ? o['emotes'] as List : const [])) '$e'],
    winners: [for (final e in (o['winners'] is List ? o['winners'] as List : const [])) '$e'],
  );
}

bool isRmcsTableKey(String k) => k.startsWith('t:');
String rmcsTableKey(String id) => 't:$id';
String _base(String key) => isRmcsTableKey(key) ? '/api/v1/rmcs/t/${Uri.encodeComponent(key.substring(2))}' : '/api/v1/voice-rooms/${Uri.encodeComponent(key)}/rmcs';
String rmcsTopic(String key) => isRmcsTableKey(key) ? '/topic/rmcs/t/${Uri.encodeComponent(key.substring(2))}' : '/topic/voice-rooms/${Uri.encodeComponent(key)}/rmcs';

Future<RmcsTable> _post(String key, String path, [Object? body]) async =>
    readRmcsTable(await _api.call('${_base(key)}$path', method: 'POST', auth: true, forbiddenIsAccess: true, body: body ?? const {}));

Future<RmcsTable> rmcsGet(String key) async => readRmcsTable(await _api.call(_base(key), auth: true, forbiddenIsAccess: true));
Future<RmcsTable> rmcsSit(String key) => _post(key, '/sit');
Future<RmcsTable> rmcsSetPublic(String key, bool isPublic) => _post(key, '/public', {'isPublic': isPublic});
Future<RmcsTable> rmcsStand(String key) => _post(key, '/stand');
Future<RmcsTable> rmcsStart(String key) => _post(key, '/start');
Future<RmcsTable> rmcsLobby(String key) => _post(key, '/lobby');
Future<RmcsTable> rmcsSize(String key, int size) => _post(key, '/size', {'size': size});
Future<RmcsTable> rmcsPick(String key, String target) => _post(key, '/pick', {'target': int.tryParse(target) ?? target});
Future<RmcsTable> rmcsSay(String key, String text) => _post(key, '/chat', {'text': text});
Future<RmcsTable> rmcsEmote(String key, String emote) => _post(key, '/chat', {'emote': emote});

typedef RmcsOpenTable = ({String id, String host, int players, int max});

Future<RmcsTable> rmcsCreateTable() async => readRmcsTable(await _api.call('/api/v1/rmcs/tables', method: 'POST', auth: true, forbiddenIsAccess: true, body: const {}));
Future<RmcsTable> rmcsJoinTable(String code) async =>
    readRmcsTable(await _api.call('/api/v1/rmcs/tables/join', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'code': code}));
Future<RmcsTable> rmcsJoinTableById(String id) async =>
    readRmcsTable(await _api.call('/api/v1/rmcs/tables/join', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'id': int.tryParse(id) ?? id}));
Future<List<RmcsOpenTable>> rmcsOpenTables() async {
  final o = obj(await _api.call('/api/v1/rmcs/tables', auth: true, forbiddenIsAccess: true)) ?? const {};
  return [
    for (final x in (o['tables'] is List ? o['tables'] as List : const []))
      () {
        final t = obj(x) ?? const {};
        return (id: _s(t['id']) ?? '', host: _s(t['host']) ?? 'Khiladi', players: _num(t['players']).toInt(), max: _num(t['max'], 4).toInt());
      }(),
  ];
}
