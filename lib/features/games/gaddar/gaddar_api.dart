/// Gaon ka Gaddaar: a village social-deduction game in a voice room, or a table of its own (the web's lib/api/gaddar.ts).
///   GET  /api/v1/voice-rooms/{id}/gaddar            { map, state, me?, snap?, chat }
///   POST /api/v1/voice-rooms/{id}/gaddar/join | leave | start | lobby | settings | look | vote
///   GET  /api/v1/voice-rooms/{id}/gaddar/map/{mapId}
///   Tables: /api/v1/gaddar/t/{id}/…, /api/v1/gaddar/tables (create, list), /api/v1/gaddar/tables/join
/// Live (STOMP): publish move {dx, dy, work}, act {a}, chat {text}; listen on the game topic (state, snap, event,
/// chat) and /user/queue/gaddar (your role and tasks).
library;

import 'package:panchayat/core/network/api_client.dart';

double _n(dynamic v, [double d = 0]) => v is num && v.isFinite ? v.toDouble() : d;
String? _s(dynamic v) => v is String ? v : null;
Map<String, dynamic> _o(dynamic v) => v is Map ? v.cast<String, dynamic>() : const {};
List<dynamic> _l(dynamic v) => v is List ? v : const [];

const taskKinds = ['seq', 'wires', 'swipe', 'align', 'shield'];
String _kind(dynamic v) => taskKinds.contains('$v') ? '$v' : 'hold';

class GaddarWall {
  final double x, y, w, h;
  final String kind;
  final String? label;
  const GaddarWall(this.x, this.y, this.w, this.h, this.kind, this.label);
}

class GaddarDecor {
  final String t; // rect | circle | text
  final double x, y, w, h;
  final String c;
  final String? text;
  const GaddarDecor(this.t, this.x, this.y, this.w, this.h, this.c, this.text);
}

class GaddarTask {
  final int id;
  final String name, kind;
  final double x, y;

  /// Your progress (0..1), in your own task list.
  final double p;
  const GaddarTask(this.id, this.name, this.kind, this.x, this.y, [this.p = 0]);
  static GaddarTask read(dynamic raw) {
    final t = _o(raw);
    return GaddarTask(_n(t['id']).toInt(), _s(t['name']) ?? 'Kaam', _kind(t['kind']), _n(t['x']), _n(t['y']), _n(t['p']));
  }
}

class GaddarVent {
  final int id, group;
  final double x, y;
  const GaddarVent(this.id, this.x, this.y, this.group);
}

class GaddarMap {
  final String id, name, blurb, ground;
  final double w, h, radius, speed;
  final List<double> meeting, lightFix;
  final List<List<double>> reactor;
  final List<GaddarWall> walls;
  final List<GaddarDecor> decor;
  final List<GaddarTask> tasks;
  final List<GaddarVent> vents;
  const GaddarMap({
    required this.id,
    required this.name,
    required this.blurb,
    required this.w,
    required this.h,
    required this.radius,
    required this.speed,
    required this.ground,
    required this.meeting,
    required this.walls,
    required this.decor,
    required this.tasks,
    required this.vents,
    required this.lightFix,
    required this.reactor,
  });

  static GaddarMap? read(dynamic raw) {
    final o = _o(raw);
    if (o['walls'] is! List) return null;
    List<double> pt(dynamic v, List<double> d) => v is List && v.length >= 2 ? [_n(v[0], d[0]), _n(v[1], d[1])] : d;
    final reactor = _l(o['reactor']);
    return GaddarMap(
      id: _s(o['id']) ?? 'gaon',
      name: _s(o['name']) ?? 'Gaon',
      blurb: _s(o['blurb']) ?? '',
      w: _n(o['w'], 1600),
      h: _n(o['h'], 1000),
      radius: _n(o['radius'], 18),
      speed: _n(o['speed'], 190),
      ground: _s(o['ground']) ?? '#3f7d3a',
      meeting: pt(o['meeting'], const [800, 500]),
      walls: [
        for (final x in _l(o['walls']))
          if (_o(x) case final w) GaddarWall(_n(w['x']), _n(w['y']), _n(w['w']), _n(w['h']), _s(w['kind']) ?? 'wall', _s(w['label'])),
      ],
      decor: [
        for (final x in _l(o['decor']))
          if (_o(x) case final d) GaddarDecor(d['t'] == 'circle' ? 'circle' : d['t'] == 'text' ? 'text' : 'rect', _n(d['x']), _n(d['y']), _n(d['w']), _n(d['h']), _s(d['c']) ?? '#000', _s(d['text'])),
      ],
      tasks: [for (final x in _l(o['tasks'])) GaddarTask.read(x)],
      vents: [
        for (final x in _l(o['vents']))
          if (_o(x) case final v) GaddarVent(_n(v['id']).toInt(), _n(v['x']), _n(v['y']), _n(v['group']).toInt()),
      ],
      lightFix: pt(o['lightFix'], const [0, 0]),
      reactor: [pt(reactor.isNotEmpty ? reactor[0] : null, const [0, 0]), pt(reactor.length > 1 ? reactor[1] : null, const [0, 0])],
    );
  }
}

class GaddarMapInfo {
  final String id, name, blurb;
  const GaddarMapInfo(this.id, this.name, this.blurb);
}

class GaddarPlayer {
  final String id, name;
  final String? avatarUrl;
  final int color, hat, suit, acc;
  final bool alive, gone, voted;
  final String? role; // GADDAR | GAONWALA (shown at the end)
  const GaddarPlayer({required this.id, required this.name, this.avatarUrl, required this.color, this.hat = 0, this.suit = 0, this.acc = 0, this.alive = true, this.gone = false, this.voted = false, this.role});
}

class GaddarResult {
  final String? ejected, ejectedName;
  final bool wasGaddar;
  final Map<String, double> tally;
  const GaddarResult(this.ejected, this.ejectedName, this.wasGaddar, this.tally);
}

class GaddarMeeting {
  final String by, byName, why, stage;
  final String? speaker;
  final int turn;
  final List<String> turns;
  final double turnEndsAt;
  final GaddarResult? result;
  const GaddarMeeting({required this.by, required this.byName, required this.why, required this.stage, this.speaker, required this.turn, required this.turns, required this.turnEndsAt, this.result});
}

class GaddarTable {
  final String id, code;
  final bool public;
  const GaddarTable(this.id, this.code, this.public);
}

class GaddarSettings {
  final String map;
  final int gaddars, killCd;
  const GaddarSettings(this.map, this.gaddars, this.killCd);
}

class GaddarState {
  final String phase; // NONE | LOBBY | PLAY | MEETING | ENDED
  final int version;
  final String host;
  final int min, max;
  final double serverTime, endsAt, taskPct;
  final List<GaddarPlayer> players;
  final String? mapId;
  final GaddarTable? table;
  final List<GaddarMapInfo> maps;
  final GaddarSettings settings;
  final String? winner; // GAONWALE | GADDAAR
  final GaddarMeeting? meeting;
  const GaddarState({
    required this.phase,
    required this.version,
    required this.host,
    required this.min,
    required this.max,
    required this.serverTime,
    required this.endsAt,
    required this.players,
    required this.taskPct,
    this.mapId,
    this.table,
    required this.maps,
    required this.settings,
    this.winner,
    this.meeting,
  });

  static const empty = GaddarState(phase: 'NONE', version: 0, host: '', min: 4, max: 10, serverTime: 0, endsAt: 0, players: [], taskPct: 0, maps: [], settings: GaddarSettings('random', 0, 25));

  static GaddarState read(dynamic raw) {
    final o = _o(raw);
    final phase = const ['LOBBY', 'PLAY', 'MEETING', 'ENDED'].contains(o['phase']) ? o['phase'] as String : 'NONE';
    final m = _o(o['meeting']);
    final r = _o(m['result']);
    final t = _o(o['table']);
    final s = _o(o['settings']);
    return GaddarState(
      phase: phase,
      version: _n(o['v']).toInt(),
      host: _s(o['host']) ?? '',
      min: _n(o['min'], 4).toInt(),
      max: _n(o['max'], 10).toInt(),
      serverTime: _n(o['serverTime'], DateTime.now().millisecondsSinceEpoch.toDouble()),
      endsAt: _n(o['endsAt']),
      players: [
        for (final x in _l(o['players']))
          if (_o(x) case final p)
            GaddarPlayer(
              id: _s(p['id']) ?? '${p['id'] ?? ''}',
              name: _s(p['name']) ?? 'Gaonwala',
              avatarUrl: _s(p['avatarUrl']),
              color: _n(p['color']).toInt(),
              hat: _n(p['hat']).toInt(),
              suit: _n(p['suit']).toInt(),
              acc: _n(p['acc']).toInt(),
              alive: p['alive'] != false,
              gone: p['gone'] == true,
              role: p['role'] == 'GADDAR' ? 'GADDAR' : p['role'] == 'GAONWALA' ? 'GAONWALA' : null,
              voted: p['voted'] == true,
            ),
      ],
      taskPct: _n(o['taskPct']),
      mapId: _s(o['mapId']),
      table: o['table'] != null ? GaddarTable(_s(t['id']) ?? '', _s(t['code']) ?? '', t['public'] != false) : null,
      maps: [for (final x in _l(o['maps'])) if (_o(x) case final mi) GaddarMapInfo(_s(mi['id']) ?? '', _s(mi['name']) ?? '', _s(mi['blurb']) ?? '')],
      settings: GaddarSettings(_s(s['map']) ?? 'random', _n(s['gaddars']).toInt(), _n(s['killCd'], 25).toInt()),
      winner: o['winner'] == 'GADDAAR' ? 'GADDAAR' : o['winner'] == 'GAONWALE' ? 'GAONWALE' : null,
      meeting: _s(m['by']) != null
          ? GaddarMeeting(
              by: _s(m['by'])!,
              byName: _s(m['byName']) ?? 'Someone',
              why: m['why'] == 'emergency' ? 'emergency' : 'report',
              // The baithak goes in turns: each living player gets 25 seconds to speak, then everyone votes
              stage: m['stage'] == 'TALK' ? 'TALK' : 'VOTE',
              speaker: _s(m['speaker']),
              turn: _n(m['turn']).toInt(),
              turns: [for (final x in _l(m['turns'])) '$x'],
              turnEndsAt: _n(m['turnEndsAt']),
              result: m['result'] != null ? GaddarResult(_s(r['ejected']), _s(r['ejectedName']), r['wasGaddar'] == true, {for (final e in _o(r['tally']).entries) e.key: _n(e.value)}) : null,
            )
          : null,
    );
  }
}

class GaddarMe {
  final String? role;
  final List<String> mates, fake;
  final double killIn, sabIn;
  final List<GaddarTask> tasks;
  final ({int id, double x, double y, int links})? vent;
  final bool alive, canEmergency;
  final String? myVote;
  const GaddarMe({this.role, this.mates = const [], this.killIn = 0, this.sabIn = 0, this.fake = const [], this.tasks = const [], this.vent, this.alive = true, this.canEmergency = false, this.myVote});

  static GaddarMe read(dynamic raw) {
    final o = _o(raw);
    final v = _o(o['vent']);
    return GaddarMe(
      role: o['role'] == 'GADDAR' ? 'GADDAR' : o['role'] == 'GAONWALA' ? 'GAONWALA' : null,
      mates: [for (final x in _l(o['mates'])) '$x'],
      killIn: _n(o['killIn']),
      sabIn: _n(o['sabIn']),
      fake: [for (final x in _l(o['fake'])) '$x'],
      vent: o['vent'] != null ? (id: _n(v['id']).toInt(), x: _n(v['x']), y: _n(v['y']), links: _n(v['links']).toInt()) : null,
      tasks: [for (final x in _l(o['tasks'])) GaddarTask.read(x)],
      alive: o['alive'] != false,
      canEmergency: o['canEmergency'] == true,
      myVote: _s(o['myVote']),
    );
  }
}

/// [id, x, y, alive, moving] per player; b: bodies [id, x, y]; tp: task %; sb: [L|R, deadline ms, fix 0..1].
class GaddarSnap {
  final double t, tp;
  final List<List<dynamic>> p, b;
  final (String, double, double)? sb;
  const GaddarSnap(this.t, this.p, this.b, this.tp, this.sb);

  static GaddarSnap? read(dynamic raw) {
    final o = _o(raw);
    if (o['p'] is! List) return null;
    final sb = o['sb'] is List && (o['sb'] as List).length >= 3 ? o['sb'] as List : null;
    return GaddarSnap(
      _n(o['t'], DateTime.now().millisecondsSinceEpoch.toDouble()),
      [for (final x in _l(o['p'])) if (x is List && x.length >= 5) x],
      [for (final x in _l(o['b'])) if (x is List && x.length >= 3) x],
      _n(o['tp']),
      sb == null ? null : ('${sb[0]}', _n(sb[1]), _n(sb[2])),
    );
  }
}

class GaddarChat {
  final String from, name, text;
  final int color;
  final double t;
  const GaddarChat(this.from, this.name, this.color, this.text, this.t);
  static GaddarChat? read(dynamic raw) {
    final o = _o(raw);
    final text = _s(o['text']);
    if (text == null || text.isEmpty) return null;
    return GaddarChat(_s(o['from']) ?? '', _s(o['name']) ?? 'Gaonwala', _n(o['color']).toInt(), text, _n(o['t'], DateTime.now().millisecondsSinceEpoch.toDouble()));
  }
}

class GaddarBundle {
  final GaddarMap? map;
  final GaddarState state;
  final GaddarMe? me;
  final GaddarSnap? snap;
  final List<GaddarChat> chat;
  const GaddarBundle(this.map, this.state, this.me, this.snap, this.chat);

  static GaddarBundle read(dynamic raw) {
    final o = _o(raw);
    return GaddarBundle(
      GaddarMap.read(o['map']),
      GaddarState.read(o['state']),
      o['me'] != null ? GaddarMe.read(o['me']) : null,
      o['snap'] != null ? GaddarSnap.read(o['snap']) : null,
      [for (final c in _l(o['chat'])) ?GaddarChat.read(c)],
    );
  }
}

/// A game is in a voice room (the room's id) or a table of its own: "t:<id>". The same calls work for both.
String tableKey(String id) => 't:$id';
bool isTable(String key) => key.startsWith('t:');
String _tid(String key) => Uri.encodeComponent(key.substring(2));
String _base(String key) => isTable(key) ? '/api/v1/gaddar/t/${_tid(key)}' : '/api/v1/voice-rooms/${Uri.encodeComponent(key)}/gaddar';

Future<GaddarBundle> _post(String path, [Map<String, dynamic> body = const {}]) async =>
    GaddarBundle.read(await Api.instance.call(path, method: 'POST', body: body, auth: true, forbiddenIsAccess: true));

abstract final class GaddarApi {
  static Future<GaddarBundle> get(String key) async => GaddarBundle.read(await Api.instance.call(_base(key), auth: true, forbiddenIsAccess: true));
  static Future<GaddarBundle> join(String key) => _post('${_base(key)}/join');
  static Future<GaddarBundle> leave(String key) => _post('${_base(key)}/leave');
  static Future<GaddarBundle> start(String key) => _post('${_base(key)}/start');
  static Future<GaddarBundle> lobby(String key) => _post('${_base(key)}/lobby');
  static Future<GaddarBundle> settings(String key, {String? map, int? gaddars, int? killCd, bool? isPublic}) => _post('${_base(key)}/settings', {
        'map': ?map,
        'gaddars': ?gaddars,
        'killCd': ?killCd,
        'isPublic': ?isPublic,
      });
  static Future<GaddarMap?> map(String key, String id) async => GaddarMap.read(await Api.instance.call('${_base(key)}/map/${Uri.encodeComponent(id)}', auth: true, forbiddenIsAccess: true));
  static Future<GaddarBundle> look(String key, {required int hat, required int suit, required int acc}) => _post('${_base(key)}/look', {'hat': hat, 'suit': suit, 'acc': acc});

  /// A table's voice channel for the baithak (tables only).
  static Future<({String url, String room, String token})> voice(String key) async {
    final o = _o(await Api.instance.call('${_base(key)}/voice', auth: true, forbiddenIsAccess: true));
    return (url: _s(o['url']) ?? '', room: _s(o['room']) ?? '', token: _s(o['token']) ?? '');
  }

  static Future<GaddarBundle> vote(String key, String? target) => _post('${_base(key)}/vote', {'target': target == null ? 0 : (int.tryParse(target) ?? 0)});
}

class GaddarOpenTable {
  final String id, host, map;
  final int players, max;
  const GaddarOpenTable(this.id, this.host, this.players, this.max, this.map);
}

abstract final class GaddarTables {
  static Future<GaddarBundle> create() => _post('/api/v1/gaddar/tables');
  static Future<GaddarBundle> join(String code) => _post('/api/v1/gaddar/tables/join', {'code': code});
  static Future<List<GaddarOpenTable>> list() async => [
        for (final x in _l(await Api.instance.call('/api/v1/gaddar/tables', auth: true, forbiddenIsAccess: true)))
          if (_o(x) case final t) GaddarOpenTable(_s(t['id']) ?? '', _s(t['host']) ?? 'Someone', _n(t['players']).toInt(), _n(t['max'], 10).toInt(), _s(t['map']) ?? 'random'),
      ];
}

String gaddarTopic(String key) => isTable(key) ? '/topic/gaddar/t/${_tid(key)}' : '/topic/voice-rooms/${Uri.encodeComponent(key)}/gaddar';
String gaddarMoveDest(String key) => isTable(key) ? '/app/gaddar/t/${_tid(key)}' : '/app/voice-rooms/${Uri.encodeComponent(key)}/gaddar';
String gaddarActDest(String key) => isTable(key) ? '/app/gaddar/t/${_tid(key)}/act' : '/app/voice-rooms/${Uri.encodeComponent(key)}/gaddar.act';
String gaddarChatDest(String key) => isTable(key) ? '/app/gaddar/t/${_tid(key)}/chat' : '/app/voice-rooms/${Uri.encodeComponent(key)}/gaddar.chat';
const gaddarMeQueue = '/user/queue/gaddar';

const gaddarColors = ['#e5484d', '#3e8ef7', '#2ea44f', '#f5a623', '#a855f7', '#14b8a6', '#f472b6', '#a0673a', '#94a3b8', '#eab308'];
