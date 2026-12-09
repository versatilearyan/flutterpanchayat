/// Spy in the Village (rooms of its own, voice for whoever's turn it is): the web's lib/api/spy.ts.
///   GET  /api/v1/spy/home                     switch, categories, gold per word pair, how many play, my room
///   GET  /api/v1/spy/rooms?q=                 open rooms
///   POST /api/v1/spy/rooms {mode,size,password,title} | /quick {mode} | /rooms/join {code|id,password}
///   GET  /api/v1/spy/r/{id}                   the room as I see it (also keeps me in it)
///   POST /api/v1/spy/r/{id}/{action}          leave sit stand ready start settings kick category done vote guess rate like chat emote throw
///   POST /api/v1/spy/r/{id}/admin {user,on} | guest-apply | guest {user,on} | donate {plan}; GET .../guests | .../donations
/// Live: /topic/spy/t/{id} sends {k:"ping"} (fetch again) and chat/emote/throw/like events.
library;

import 'package:panchayat/core/network/api_client.dart';

double _n(dynamic v, [double d = 0]) => v is num && v.isFinite ? v.toDouble() : d;
int _i(dynamic v, [int d = 0]) => v is num && v.isFinite ? v.toInt() : d;
String _s(dynamic v, [String d = '']) => v is String ? v : (v is num ? '$v' : d);
String? _so(dynamic v) => v is String && v.isNotEmpty ? v : (v is num ? '$v' : null);
bool? _b(dynamic v) => v is bool ? v : null;
Map<String, dynamic> _o(dynamic v) => v is Map ? v.cast<String, dynamic>() : const {};
List<dynamic> _l(dynamic v) => v is List ? v : const [];

/// CLASSIC | WORDLESS
const spyModes = ['CLASSIC', 'WORDLESS'];
const modeInfo = {
  'CLASSIC': ("Who's the Spy", 'Spies have a different word from villagers'),
  'WORDLESS': ('Wordless Spy', 'The spy has no word at all'),
};
String modeName(String m) => (modeInfo[m] ?? modeInfo['CLASSIC']!).$1;

/// Backgrounds an Advanced Room can pick (CHAUPAL is every room's).
const spyBackgrounds = [
  ('CHAUPAL', 'Chaupal Night'),
  ('SUNSET', 'Golden Sunset'),
  ('MONSOON', 'Monsoon Rain'),
  ('FESTIVAL', 'Festival Lights'),
  ('WINTER', 'Winter Fog'),
];

class SpyCategory {
  final String key, name, icon;
  const SpyCategory(this.key, this.name, this.icon);
  static SpyCategory read(dynamic raw) {
    final o = _o(raw);
    return SpyCategory(_s(o['key']), _s(o['name']), _s(o['icon']));
  }
}

class SpySeat {
  final int index;
  final String? id, name, avatarUrl, role, catVote;
  final bool ready, quit, away;
  final bool? alive, voted;
  final int votes, likes;
  const SpySeat({
    required this.index,
    this.id,
    this.name,
    this.avatarUrl,
    this.role,
    this.catVote,
    this.ready = false,
    this.quit = false,
    this.away = false,
    this.alive,
    this.voted,
    this.votes = 0,
    this.likes = 0,
  });
  bool get filled => id != null && id!.isNotEmpty;
  static SpySeat read(dynamic raw, int i) {
    final o = _o(raw);
    return SpySeat(
      index: _i(o['index'], i),
      id: _so(o['id']),
      name: _so(o['name']),
      avatarUrl: mediaSrc(o['avatarUrl']),
      role: _so(o['role']),
      catVote: _so(o['catVote']),
      ready: o['ready'] == true,
      quit: o['quit'] == true,
      away: o['away'] == true,
      alive: _b(o['alive']),
      voted: _b(o['voted']),
      votes: _i(o['votes']),
      likes: _i(o['likes']),
    );
  }
}

/// A line in the room's log: bot (Jasoos Chacha) | system | chat | throw.
class SpyLine {
  final String k, text;
  final String? name, from;
  final int? seat;
  final double t;
  const SpyLine(this.k, this.text, {this.name, this.from, this.seat, this.t = 0});
  static SpyLine read(dynamic raw) {
    final o = _o(raw);
    return SpyLine(_s(o['k'], 'system'), _s(o['text']), name: _so(o['name']), from: _so(o['from']), seat: o['seat'] is num ? _i(o['seat']) : null, t: _n(o['t']));
  }
}

class SpyMe {
  final String id;
  final int seat;
  final bool owner, admin, manage, alive, ready, rated, canGuess, canSpeak;
  final String? voted, catVote;
  const SpyMe({
    this.id = '',
    this.seat = -1,
    this.owner = false,
    this.admin = false,
    this.manage = false,
    this.alive = false,
    this.ready = false,
    this.rated = false,
    this.canGuess = false,
    this.canSpeak = false,
    this.voted,
    this.catVote,
  });
  static SpyMe read(dynamic raw) {
    final o = _o(raw);
    return SpyMe(
      id: _s(o['id']),
      seat: _i(o['seat'], -1),
      owner: o['owner'] == true,
      admin: o['admin'] == true,
      manage: o['manage'] == true,
      alive: o['alive'] == true,
      ready: o['ready'] == true,
      rated: o['rated'] == true,
      canGuess: o['canGuess'] == true,
      canSpeak: o['canSpeak'] == true,
      voted: _so(o['voted']),
      catVote: _so(o['catVote']),
    );
  }
}

class SpyResult {
  final String winner, villagerWord;
  final String? spyWord, guess;
  final bool? guessRight;
  final int exp;
  const SpyResult(this.winner, this.villagerWord, this.spyWord, this.guess, this.guessRight, this.exp);
  static SpyResult? read(dynamic raw) {
    if (raw is! Map) return null;
    final o = _o(raw);
    return SpyResult(_s(o['winner']), _s(o['villagerWord']), _so(o['spyWord']), _so(o['guess']), _b(o['guessRight']), _i(o['exp']));
  }
}

class SpyAdvanced {
  final bool active;
  final double until;
  final String? announcement, photoUrl, photoPending;
  final String background;
  final int levelReq;
  final List<String> admins;
  const SpyAdvanced(this.active, this.until, this.announcement, this.background, this.photoUrl, this.photoPending, this.levelReq, this.admins);
  static SpyAdvanced? read(dynamic raw) {
    if (raw is! Map) return null;
    final o = _o(raw);
    return SpyAdvanced(
      o['active'] == true,
      _n(o['until']),
      _so(o['announcement']),
      _s(o['background'], 'CHAUPAL'),
      mediaSrc(o['photoUrl']),
      mediaSrc(o['photoPending']),
      _i(o['levelReq']),
      [for (final a in _l(o['admins'])) '$a'],
    );
  }
}

/// A live event from the room's topic: ping | chat | emote | throw | like.
class SpyEvent {
  final String k;
  final Map<String, dynamic> raw;
  const SpyEvent(this.k, this.raw);
  String? get id => _so(raw['id']);
  String get from => _s(raw['from']);
  String get name => _s(raw['name']);
  int get seat => _i(raw['seat'], -1);
  String get text => _s(raw['text']);
  double get t => _n(raw['t']);
  String get e => _s(raw['e']);
  String? get result => _so(raw['result']);
  String? get kind => _so(raw['kind']);
  int get fromSeat => _i(raw['fromSeat'], -1);
  int? get toSeat => raw['toSeat'] is num ? _i(raw['toSeat']) : null;
  String get to => _s(raw['to']);
  static SpyEvent? read(dynamic raw) {
    if (raw is! Map) return null;
    final o = _o(raw);
    final k = o['k'];
    return k is String ? SpyEvent(k, o) : null;
  }
}

class SpyRoom {
  final String id, code, title, mode, owner, phase;
  final int size, version, round, maxRounds, visitors, people, speakerSeat, limit, guestCount, waiting;
  final bool locked, enabled, noWord;
  final String? password, fixedCategory, category, myWord, myGuest;
  final double endsAt, serverTime, startAt, readyBy;
  final SpyMe me;
  final List<SpySeat> seats;
  final int? outSeat, guessBy;
  final List<SpyCategory> categories;
  final SpyResult? result;
  final List<SpyLine> chat;
  final List<SpyEvent> fx;
  final SpyAdvanced? advanced;
  const SpyRoom({
    required this.id,
    required this.code,
    required this.title,
    required this.mode,
    required this.owner,
    required this.phase,
    required this.size,
    required this.version,
    required this.round,
    required this.maxRounds,
    required this.visitors,
    required this.people,
    required this.speakerSeat,
    required this.limit,
    required this.guestCount,
    required this.waiting,
    required this.locked,
    required this.enabled,
    required this.noWord,
    required this.password,
    required this.fixedCategory,
    required this.category,
    required this.myWord,
    required this.myGuest,
    required this.endsAt,
    required this.serverTime,
    required this.startAt,
    required this.readyBy,
    required this.me,
    required this.seats,
    required this.outSeat,
    required this.guessBy,
    required this.categories,
    required this.result,
    required this.chat,
    required this.fx,
    required this.advanced,
  });

  static SpyRoom read(dynamic raw) {
    final o = _o(raw);
    final seats = _l(o['seats']);
    return SpyRoom(
      id: _s(o['id']),
      code: _s(o['code']),
      title: _s(o['title']),
      mode: _s(o['mode'], 'CLASSIC'),
      owner: _s(o['owner']),
      phase: _s(o['phase'], 'LOBBY'),
      size: _i(o['size'], 8),
      version: _i(o['version']),
      round: _i(o['round']),
      maxRounds: _i(o['maxRounds']),
      visitors: _i(o['visitors']),
      people: _i(o['people']),
      speakerSeat: _i(o['speakerSeat'], -1),
      limit: _i(o['limit'], 40),
      guestCount: _i(o['guestCount']),
      waiting: _i(o['waiting']),
      locked: o['locked'] == true,
      enabled: o['enabled'] != false,
      noWord: o['noWord'] == true,
      password: _so(o['password']),
      fixedCategory: _so(o['fixedCategory']),
      category: _so(o['category']),
      myWord: _so(o['myWord']),
      myGuest: _so(o['myGuest']),
      endsAt: _n(o['endsAt']),
      serverTime: _n(o['serverTime']),
      startAt: _n(o['startAt']),
      readyBy: _n(o['readyBy']),
      me: SpyMe.read(o['me']),
      seats: [for (var i = 0; i < seats.length; i++) SpySeat.read(seats[i], i)],
      outSeat: o['outSeat'] is num ? _i(o['outSeat']) : null,
      guessBy: o['guessBy'] is num ? _i(o['guessBy']) : null,
      categories: [for (final c in _l(o['categories'])) SpyCategory.read(c)],
      result: SpyResult.read(o['result']),
      chat: [for (final c in _l(o['chat'])) SpyLine.read(c)],
      fx: [for (final f in _l(o['fx'])) ?SpyEvent.read(f)],
      advanced: SpyAdvanced.read(o['advanced']),
    );
  }

  /// An answer to an action that is a room (not an emote/throw event).
  static bool isRoom(dynamic raw) => raw is Map && raw.containsKey('phase');
}

class SpyListRoom {
  final String id, code, title, mode, owner;
  final String? ownerAvatar;
  final int size, seated, people, levelReq;
  final bool locked, playing, advanced;
  const SpyListRoom(this.id, this.code, this.title, this.mode, this.owner, this.ownerAvatar, this.size, this.seated, this.people, this.levelReq, this.locked, this.playing, this.advanced);
  static SpyListRoom read(dynamic raw) {
    final o = _o(raw);
    return SpyListRoom(_s(o['id']), _s(o['code']), _s(o['title']), _s(o['mode'], 'CLASSIC'), _s(o['owner']), mediaSrc(o['ownerAvatar']), _i(o['size']), _i(o['seated']),
        _i(o['people']), _i(o['levelReq']), o['locked'] == true, o['playing'] == true, o['advanced'] == true);
  }
}

class SpyHome {
  final bool enabled;
  final List<SpyCategory> categories;
  final int reward, online, rooms, inPlay;
  final String? myRoom;
  const SpyHome(this.enabled, this.categories, this.reward, this.online, this.rooms, this.inPlay, this.myRoom);
  static SpyHome read(dynamic raw) {
    final o = _o(raw);
    return SpyHome(o['enabled'] != false, [for (final c in _l(o['categories'])) SpyCategory.read(c)], _i(o['reward']), _i(o['online']), _i(o['rooms']), _i(o['inPlay']), _so(o['myRoom']));
  }
}

class SpyPerson {
  final String id, name;
  final String? avatarUrl;
  final int seat;
  final bool owner, admin, guest;
  const SpyPerson(this.id, this.name, this.avatarUrl, this.seat, this.owner, this.admin, this.guest);
  static SpyPerson read(dynamic raw) {
    final o = _o(raw);
    return SpyPerson(_s(o['id']), _s(o['name']), mediaSrc(o['avatarUrl']), _i(o['seat'], -1), o['owner'] == true, o['admin'] == true, o['guest'] == true);
  }
}

class SpyGuest {
  final String id, name;
  final String? avatarUrl;
  final bool admin, here;
  const SpyGuest(this.id, this.name, this.avatarUrl, this.admin, this.here);
  static SpyGuest read(dynamic raw) {
    final o = _o(raw);
    return SpyGuest(_s(o['id']), _s(o['name']), mediaSrc(o['avatarUrl']), o['admin'] == true, o['here'] == true);
  }
}

class SpyDonation {
  final String name, kind, at;
  final String? avatarUrl;
  final int days, coins;
  const SpyDonation(this.name, this.avatarUrl, this.days, this.coins, this.kind, this.at);
  static SpyDonation read(dynamic raw) {
    final o = _o(raw);
    return SpyDonation(_s(o['name']), mediaSrc(o['avatarUrl']), _i(o['days']), _i(o['coins']), _s(o['kind'], 'DONATE'), _s(o['at']));
  }
}

class SpySubmission {
  final String id, a, b, status;
  final int reward;
  const SpySubmission(this.id, this.a, this.b, this.status, this.reward);
  static SpySubmission read(dynamic raw) {
    final o = _o(raw);
    return SpySubmission(_s(o['id']), _s(o['a']), _s(o['b']), _s(o['status'], 'PENDING'), _i(o['reward']));
  }
}

String spyTopic(String id) => '/topic/spy/t/$id';
String _r(String id) => '/api/v1/spy/r/${Uri.encodeComponent(id)}';
final _api = Api.instance;
Future<dynamic> _get(String path) => _api.call(path, auth: true, forbiddenIsAccess: true);
Future<dynamic> _post(String path, [Map<String, dynamic>? body]) => _api.call(path, method: 'POST', auth: true, forbiddenIsAccess: true, body: body ?? const {});

/// [password]/[title] are left out when empty, as the web does.
Map<String, dynamic> _room(String mode, int size, String? password, String? title) => {
      'mode': mode,
      'size': size,
      if (password != null && password.isNotEmpty) 'password': password,
      if (title != null && title.isNotEmpty) 'title': title,
    };

class SpyApi {
  static Future<SpyHome> home() async => SpyHome.read(await _get('/api/v1/spy/home'));
  static Future<List<SpyListRoom>> rooms([String q = '']) async {
    final t = q.trim();
    final d = _o(await _get('/api/v1/spy/rooms${t.isEmpty ? '' : '?q=${Uri.encodeQueryComponent(t)}'}'));
    return [for (final r in _l(d['rooms'])) SpyListRoom.read(r)];
  }

  static Future<SpyRoom> create({required String mode, required int size, String? password, String? title}) async =>
      SpyRoom.read(await _post('/api/v1/spy/rooms', _room(mode, size, password, title)));
  static Future<SpyRoom> quick(String mode) async => SpyRoom.read(await _post('/api/v1/spy/quick', {'mode': mode}));
  static Future<SpyRoom> join({String? code, String? id, String? password}) async => SpyRoom.read(await _post('/api/v1/spy/rooms/join', {
        'code': ?code,
        'id': ?id,
        'password': ?password,
      }));
  static Future<SpyRoom> view(String id) async => SpyRoom.read(await _get(_r(id)));
  static Future<List<SpyPerson>> people(String id) async => [for (final p in _l(_o(await _get('${_r(id)}/people'))['people'])) SpyPerson.read(p)];
  static Future<({String url, String room, String token})> voice(String id) async {
    final o = _o(await _get('${_r(id)}/voice'));
    return (url: _s(o['url']), room: _s(o['room']), token: _s(o['token']));
  }

  /// An action. The answer is usually the room; emote and throw answer with their event.
  static Future<dynamic> act(String id, String action, [Map<String, dynamic>? body]) => _post('${_r(id)}/$action', body);
  static Future<int> submit(String category, String a, String b) async => _i(_o(await _post('/api/v1/spy/words', {'category': category, 'a': a, 'b': b}))['reward']);
  static Future<List<SpySubmission>> mine() async => [for (final s in _l(_o(await _get('/api/v1/spy/words/mine'))['items'])) SpySubmission.read(s)];
  static Future<({List<SpyGuest> guests, List<SpyGuest> waiting, int limit})> guests(String id) async {
    final o = _o(await _get('${_r(id)}/guests'));
    return (guests: [for (final g in _l(o['guests'])) SpyGuest.read(g)], waiting: [for (final g in _l(o['waiting'])) SpyGuest.read(g)], limit: _i(o['limit'], 40));
  }

  static Future<List<SpyDonation>> donations(String id) async => [for (final d in _l(_o(await _get('${_r(id)}/donations'))['items'])) SpyDonation.read(d)];
  static Future<SpyRoom> photo(String id, List<int> bytes, String filename) async => SpyRoom.read(await _api.call('${_r(id)}/photo',
      method: 'POST', auth: true, forbiddenIsAccess: true, files: [UploadFile('file', bytes, filename)], timeout: const Duration(seconds: 60)));
}

/// The error text to show (the server's message, as the web's msgOf).
String spyErr(Object e) => e is ApiError && e.message.isNotEmpty ? e.message : "That didn't work.";

String planLabel(int days) {
  if (days % 365 == 0) return days == 365 ? '1 year' : '${days ~/ 365} years';
  if (days % 30 == 0) return days == 30 ? '1 month' : '${days ~/ 30} months';
  if (days % 7 == 0) return days == 7 ? '1 week' : '${days ~/ 7} weeks';
  return days == 1 ? '1 day' : '$days days';
}
