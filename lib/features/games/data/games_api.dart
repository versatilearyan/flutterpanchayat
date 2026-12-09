/// Board games at a room's table (the web's lib/api/ludo.ts, jackaroo.ts, invites.ts gameByCode and lib/games/live.ts).
/// Same endpoints and live topics.
library;

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart' show VoiceRoom, readVoiceRoom;

final _api = Api.instance;
int _n(dynamic v) => (numOf(v) ?? 0).toInt();
Future<dynamic> _get(String p) => _api.call(p, auth: true, forbiddenIsAccess: true);
Future<dynamic> _post(String p, [Object? body]) => _api.call(p, method: 'POST', auth: true, forbiddenIsAccess: true, body: body ?? const {});
String _e(String s) => Uri.encodeComponent(s);

/* ---------------- live counts ---------------- */

const _liveKey = {'gaddar': 'GADDAR', 'rmcs': 'RMCS', 'ludo': 'LUDO', 'jackaroo': 'JACKAROO'};

/// How many people are playing each game right now (GET /api/v1/games/live).
Future<Map<String, int>> gamesLive() async {
  final d = obj(await _get('/api/v1/games/live')) ?? const {};
  return {
    for (final e in _liveKey.entries)
      if (d[e.value] is num) e.key: _n(d[e.value]),
  };
}

/// A game table by its 6-character code.
Future<({String gameId, String game, String roomId, String roomName, String? invite})> gameByCode(String code) async {
  final d = obj(await _get('/api/v1/games/code/${_e(code.trim().toUpperCase())}')) ?? const {};
  return (
    gameId: '${d['gameId']}',
    game: str(d['game']) ?? 'JACKAROO',
    roomId: '${d['roomId']}',
    roomName: str(d['roomName']) ?? 'a room',
    invite: str(d['invite']),
  );
}

bool looksLikeGameCode(String q) => RegExp(r'^[A-Za-z0-9]{6}$').hasMatch(q.trim()) && RegExp('[A-Za-z]').hasMatch(q);

/// A temporary voice room for a game table (closes when its maker leaves).
Future<VoiceRoom> createTableRoom(String name) async {
  final r = readVoiceRoom(await _api.call('/api/v1/voice-rooms',
      method: 'POST', auth: true, forbiddenIsAccess: true, body: {'name': name.length > 60 ? name.substring(0, 60) : name, 'roomType': 'VOICE', 'isPrivate': false, 'maxParticipants': 12, 'temporary': true}));
  if (r == null) throw ApiError("The room was created, but the server's answer couldn't be read.", 200, ApiErrorCode.http);
  return r;
}

String gameTopic(String roomId) => '/topic/voice-rooms/${_e(roomId)}/game';
const myGameQueue = '/user/queue/game';

/* ---------------- Ludo ---------------- */

const ludoStakes = [0, 100, 500, 1000, 5000];
const ludoEmotes = ['😂', '😍', '😡', '😭', '🔥', '👏', '😎', '🤬', '🙏', '🎉', '💀', '🫡'];
String ludoTopic(String id) => '/topic/ludo/$id';
String ludoChatTopic(String id) => '/topic/ludo/$id/chat';

class LudoPlayer {
  final String userId, name;
  final String? avatarUrl;
  final int seat, home;
  final List<int> tokens;
  final bool left;
  const LudoPlayer(this.userId, this.name, this.avatarUrl, this.seat, this.tokens, this.home, this.left);
}

typedef LudoMove = ({int seat, int token, int from, int to});
typedef LudoYou = ({int seat, bool myTurn, bool canRoll, List<int> movable});

class LudoGame {
  final String id, roomId, createdBy, status, phase, last;
  final String? code, turnUserId, winner;
  final int version, turnSeconds, stake, pot, dice, rolls, serverTime;
  final int? turnEndsAt;
  final List<LudoPlayer> players;
  final LudoMove? lastMove;
  final LudoYou? you;
  const LudoGame({
    required this.id,
    required this.roomId,
    required this.code,
    required this.status,
    required this.createdBy,
    required this.version,
    required this.turnEndsAt,
    required this.serverTime,
    required this.turnSeconds,
    required this.stake,
    required this.pot,
    required this.players,
    required this.turnUserId,
    required this.phase,
    required this.dice,
    required this.rolls,
    required this.winner,
    required this.last,
    required this.lastMove,
    required this.you,
  });

  LudoGame withYou(LudoYou? y) => LudoGame(
      id: id,
      roomId: roomId,
      code: code,
      status: status,
      createdBy: createdBy,
      version: version,
      turnEndsAt: turnEndsAt,
      serverTime: serverTime,
      turnSeconds: turnSeconds,
      stake: stake,
      pot: pot,
      players: players,
      turnUserId: turnUserId,
      phase: phase,
      dice: dice,
      rolls: rolls,
      winner: winner,
      last: last,
      lastMove: lastMove,
      you: y);

  static LudoGame? read(dynamic v) {
    final o = obj(v);
    final id = str(o?['id']);
    if (o == null || id == null || o['game'] != 'LUDO') return null;
    final you = obj(o['you']);
    final lm = obj(o['lastMove']);
    return LudoGame(
      id: id,
      roomId: str(o['roomId']) ?? '',
      code: str(o['code']),
      status: str(o['status']) ?? 'WAITING',
      createdBy: str(o['createdBy']) ?? '',
      version: _n(o['version']),
      turnEndsAt: o['turnEndsAt'] is num ? _n(o['turnEndsAt']) : null,
      serverTime: _n(o['serverTime']) == 0 ? DateTime.now().millisecondsSinceEpoch : _n(o['serverTime']),
      turnSeconds: _n(o['turnSeconds']) == 0 ? 20 : _n(o['turnSeconds']),
      stake: _n(o['stake']),
      pot: _n(o['pot']),
      players: [
        for (final x in listOf(o['players']))
          if (obj(x) case final p?)
            LudoPlayer(str(p['userId']) ?? '', str(p['name']) ?? 'Player', mediaSrc(p['avatarUrl']), _n(p['seat']),
                p['tokens'] is List ? [for (final t in p['tokens'] as List) _n(t)] : const [-1, -1, -1, -1], _n(p['home']), p['left'] == true),
      ],
      turnUserId: str(o['turnUserId']),
      phase: o['phase'] == 'MOVE' ? 'MOVE' : 'ROLL',
      dice: _n(o['dice']),
      rolls: _n(o['rolls']),
      winner: str(o['winner']),
      last: str(o['last']) ?? '',
      lastMove: lm == null ? null : (seat: _n(lm['seat']), token: _n(lm['token']), from: _n(lm['from']), to: _n(lm['to'])),
      you: you == null
          ? null
          : (seat: _n(you['seat']), myTurn: you['myTurn'] == true, canRoll: you['canRoll'] == true, movable: [for (final t in listOf(you['movable'])) _n(t)]),
    );
  }
}

typedef LudoChat = ({String id, String userId, String name, int? seat, String? text, String? emote});
LudoChat? readLudoChat(dynamic v) {
  final o = obj(v);
  final id = str(o?['id']);
  if (o == null || id == null) return null;
  return (id: id, userId: str(o['userId']) ?? '', name: str(o['name']) ?? 'Player', seat: o['seat'] is num ? _n(o['seat']) : null, text: str(o['text']), emote: str(o['emote']));
}

Future<LudoGame?> _lp(String path, [Object? body]) async => LudoGame.read(await _post(path, body));

Future<LudoGame?> ludoCurrent(String roomId) async => LudoGame.read(obj(await _get('/api/v1/voice-rooms/${_e(roomId)}/ludo'))?['game']);
Future<LudoGame?> ludoOpen(String roomId, int stake) => _lp('/api/v1/voice-rooms/${_e(roomId)}/ludo', {'stake': stake});
Future<LudoGame?> ludoSit(String id) => _lp('/api/v1/ludo/${_e(id)}/sit');
Future<LudoGame?> ludoLeave(String id) => _lp('/api/v1/ludo/${_e(id)}/leave');
Future<LudoGame?> ludoStart(String id) => _lp('/api/v1/ludo/${_e(id)}/start');
Future<LudoGame?> ludoRoll(String id) => _lp('/api/v1/ludo/${_e(id)}/roll');
Future<LudoGame?> ludoMove(String id, int token) => _lp('/api/v1/ludo/${_e(id)}/move', {'token': token});
Future<LudoChat?> ludoSendChat(String id, {String? text, String? emote}) async =>
    readLudoChat(await _post('/api/v1/ludo/${_e(id)}/chat', {'text': ?text, 'emote': ?emote}));

/* ---------------- Jackaroo ---------------- */

const jCells = 76, jStride = 19, jHome = 100;

class JPlayer {
  final String userId, name;
  final String? avatarUrl;
  final int seat, team, cards;
  final List<int> marbles;
  final bool left;
  const JPlayer(this.userId, this.name, this.avatarUrl, this.seat, this.team, this.marbles, this.cards, this.left);
}

typedef JMove = ({int index, int card, int marble, String action, int? targetSeat, int? targetMarble, String label});
typedef JYou = ({int seat, List<String> hand, bool myTurn, List<JMove> legal, bool mustBurn});

JYou? readJYou(dynamic v) {
  final o = obj(v);
  if (o == null) return null;
  return (
    seat: _n(o['seat']),
    hand: [for (final x in listOf(o['hand'])) if (x is String) x],
    myTurn: o['myTurn'] == true,
    legal: [
      for (final m in listOf(o['legal']))
        if (obj(m) case final x?)
          (
            index: _n(x['index']),
            card: _n(x['card']),
            marble: _n(x['marble']),
            action: str(x['action']) ?? 'MOVE',
            targetSeat: x['targetSeat'] == null ? null : _n(x['targetSeat']),
            targetMarble: x['targetMarble'] == null ? null : _n(x['targetMarble']),
            label: str(x['label']) ?? '',
          ),
    ],
    mustBurn: o['mustBurn'] == true,
  );
}

class JGame {
  final String id, roomId, status, createdBy;
  final String? code, turnUserId, last, lastCard;
  final int version, serverTime, turnSeconds, round, deckLeft;
  final int? turnEndsAt, winnerTeam;
  final List<JPlayer> players;
  final List<String> winners;
  final JYou? you;
  const JGame(this.id, this.roomId, this.status, this.code, this.createdBy, this.version, this.turnEndsAt, this.serverTime, this.turnSeconds, this.players, this.turnUserId,
      this.winnerTeam, this.winners, this.last, this.lastCard, this.round, this.deckLeft, this.you);

  JGame withYou(JYou? y) => JGame(id, roomId, status, code, createdBy, version, turnEndsAt, serverTime, turnSeconds, players, turnUserId, winnerTeam, winners, last, lastCard, round, deckLeft, y);

  static JGame? read(dynamic v) {
    final o = obj(v);
    final id = str(o?['id']);
    if (o == null || id == null || (o['game'] != null && o['game'] != 'JACKAROO')) return null;
    return JGame(
      id,
      str(o['roomId']) ?? '',
      str(o['status']) ?? 'WAITING',
      str(o['code']),
      str(o['createdBy']) ?? '',
      _n(o['version']),
      o['turnEndsAt'] == null ? null : _n(o['turnEndsAt']),
      _n(o['serverTime']) == 0 ? DateTime.now().millisecondsSinceEpoch : _n(o['serverTime']),
      _n(o['turnSeconds']) == 0 ? 25 : _n(o['turnSeconds']),
      [
        for (final p in listOf(o['players']))
          if (obj(p) case final x?)
            JPlayer(str(x['userId']) ?? '', str(x['name']) ?? 'Player', mediaSrc(x['avatarUrl']), _n(x['seat']), _n(x['team']),
                x['marbles'] is List ? [for (final m in x['marbles'] as List) _n(m)] : const [-1, -1, -1, -1], _n(x['cards']), x['left'] == true),
      ],
      str(o['turnUserId']),
      o['winnerTeam'] == null ? null : _n(o['winnerTeam']),
      [for (final w in listOf(o['winners'])) '$w'],
      str(o['last']),
      str(o['lastCard']),
      _n(o['round']),
      _n(o['deckLeft']),
      readJYou(o['you']),
    );
  }
}

Future<JGame?> _jp(String id, String what, [Object? body]) async => JGame.read(await _post('/api/v1/games/${_e(id)}/$what', body));
Future<JGame?> jackarooCurrent(String roomId) async => JGame.read(obj(await _get('/api/v1/voice-rooms/${_e(roomId)}/games/current'))?['game']);
Future<JGame?> jackarooOpen(String roomId) async => JGame.read(await _post('/api/v1/voice-rooms/${_e(roomId)}/games/jackaroo'));
Future<JGame?> jackarooSit(String id, [int? seat]) => _jp(id, 'sit', seat == null ? const {} : {'seat': seat});
Future<JGame?> jackarooLeave(String id) => _jp(id, 'leave');
Future<JGame?> jackarooStart(String id) => _jp(id, 'start');
Future<JGame?> jackarooPlay(String id, int move) => _jp(id, 'play', {'move': move});
Future<JGame?> jackarooBurn(String id, int card) => _jp(id, 'burn', {'card': card});
Future<JGame?> jackarooCancel(String id) => _jp(id, 'cancel');
