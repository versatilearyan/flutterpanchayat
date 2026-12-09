/// Discover: Sarpanch notices, the Billboard, Moments and Parivar, the same calls as the web app
/// (components/sarpanch/Sarpanch.tsx sarpanchApi, BillboardFeed.tsx, lib/api/social.ts momentsApi, lib/api/parivar.ts).
library;

import 'dart:typed_data';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';

int _time(dynamic v) => v is String ? (DateTime.tryParse(v)?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch) : (v is num ? v.toInt() : DateTime.now().millisecondsSinceEpoch);
int _num(dynamic v) => (numOf(v) ?? num.tryParse('$v') ?? 0).toInt();
List _arr(dynamic v) => v is List ? v : const [];

/* ---------------- Notices ---------------- */

class Notice {
  final String id;
  final String? title, body, imageUrl, actionLabel, actionUrl, category, at;
  const Notice({required this.id, this.title, this.body, this.imageUrl, this.actionLabel, this.actionUrl, this.category, this.at});

  static Notice read(dynamic v) {
    final d = obj(v) ?? const {};
    return Notice(
      id: str(d['id']) ?? '',
      title: str(d['title']),
      body: str(d['body']),
      imageUrl: str(d['imageUrl']),
      actionLabel: str(d['actionLabel']),
      actionUrl: str(d['actionUrl']),
      category: str(d['category']),
      at: str(d['at']),
    );
  }
}

Future<List<Notice>> getNotices([int limit = 50]) async => _arr(await Api.instance.call('/api/v1/sarpanch/announcements?limit=$limit', auth: true)).map(Notice.read).toList();

/* ---------------- Billboard ---------------- */

class BillboardEntry {
  final String id, userId, name, what, at;
  final String? publicId, avatarUrl, title, message;
  const BillboardEntry({required this.id, required this.userId, required this.name, required this.what, required this.at, this.publicId, this.avatarUrl, this.title, this.message});
}

/// (enabled, entries).
Future<(bool, List<BillboardEntry>)> getBillboard() async {
  final d = obj(await Api.instance.call('/api/v1/billboard', auth: true)) ?? const {};
  return (
    d['enabled'] != false,
    [
      for (final e in _arr(d['entries']))
        if (obj(e) case final o?)
          BillboardEntry(
            id: str(o['id']) ?? '',
            userId: str(o['userId']) ?? '',
            name: str(o['name']) ?? 'Someone',
            what: str(o['what']) ?? '',
            at: str(o['at']) ?? '',
            publicId: str(o['publicId']),
            avatarUrl: str(o['avatarUrl']),
            title: str(o['title']),
            message: str(o['message']),
          ),
    ]
  );
}

/* ---------------- Moments ---------------- */

class MomentMedia {
  final String url;
  final bool video;
  const MomentMedia(this.url, this.video);
}

class Moment {
  final String id;
  final String authorId;
  final String? authorPublicId;
  final String authorName;
  final String? authorAvatar;
  final int? authorVip;

  /// The author's VIP / worn frame and badge (web MomentAuthor: profileEffects(author.vip)).
  final VipFx authorFx;
  final int? authorLevel, authorCharm;
  final bool? authorCharmLegacy;
  final String? body;
  final List<MomentMedia> media;
  final bool friendsOnly;
  int likeCount;
  final int commentCount;
  bool liked;
  final bool mine;
  final int at;
  Moment({
    required this.id,
    required this.authorId,
    this.authorPublicId,
    required this.authorName,
    this.authorAvatar,
    this.authorVip,
    this.authorFx = VipFx.none,
    this.authorLevel,
    this.authorCharm,
    this.authorCharmLegacy,
    this.body,
    required this.media,
    required this.friendsOnly,
    required this.likeCount,
    required this.commentCount,
    required this.liked,
    required this.mine,
    required this.at,
  });

  static Moment? read(dynamic v) {
    final o = obj(v);
    final id = o == null ? null : str(o['id']);
    if (o == null || id == null) return null;
    final a = obj(o['author']) ?? const {};
    return Moment(
      id: id,
      authorId: str(a['userId']) ?? '',
      authorPublicId: str(a['publicId']),
      authorName: str(a['name']) ?? 'Someone',
      authorAvatar: str(a['avatarUrl']),
      authorVip: a['vipActive'] == true && a['vipLevel'] is num ? (a['vipLevel'] as num).toInt() : null,
      authorFx: VipFx.fromProfile({'vipActive': a['vipActive'], 'vipLevel': a['vipLevel'], 'badgeUrl': a['badgeUrl'], 'frameUrl': a['frameUrl'], 'rewardEffects': a['rewardEffects']}) ?? VipFx.none,
      authorLevel: a['level'] is num ? (a['level'] as num).toInt() : null,
      authorCharm: a['charmPoints'] is num ? (a['charmPoints'] as num).toInt() : null,
      authorCharmLegacy: a['charmLegacy'] is bool ? a['charmLegacy'] as bool : null,
      body: str(o['body']),
      media: [
        for (final m in _arr(o['media']))
          if (obj(m) case final x? when str(x['url']) != null) MomentMedia(str(x['url'])!, x['type'] == 'VIDEO'),
      ],
      friendsOnly: o['visibility'] == 'FRIENDS',
      likeCount: _num(o['likeCount']),
      commentCount: _num(o['commentCount']),
      liked: o['liked'] == true,
      mine: o['mine'] == true,
      at: _time(o['at']),
    );
  }
}

class MomentComment {
  final String id, userId, name, body;
  final String? avatarUrl, replyTo, replyToName;
  final int at;
  const MomentComment({required this.id, required this.userId, required this.name, required this.body, this.avatarUrl, this.replyTo, this.replyToName, required this.at});

  static MomentComment? read(dynamic v) {
    final o = obj(v);
    final id = o == null ? null : str(o['id']);
    if (o == null || id == null) return null;
    return MomentComment(
      id: id,
      userId: str(o['userId']) ?? '',
      name: str(o['name']) ?? 'Someone',
      avatarUrl: str(o['avatarUrl']),
      replyTo: str(o['replyTo']),
      replyToName: str(o['replyToName']),
      body: str(o['body']) ?? '',
      at: _time(o['at']),
    );
  }
}

/// [scope] all, friends or user. Returns (items, next cursor).
Future<(List<Moment>, String?)> getMoments({String scope = 'all', String? userId, String? before, int limit = 15}) async {
  final q = {'scope': scope, 'limit': '$limit', 'userId': ?userId, 'before': ?before};
  final d = obj(await Api.instance.call('/api/v1/moments?${Uri(queryParameters: q).query}', auth: true, forbiddenIsAccess: true)) ?? const {};
  return ([for (final m in _arr(d['items'])) ?Moment.read(m)], str(d['next']));
}

/// Posts a Moment. Returns (moment, still being checked).
Future<(Moment, bool)> postMoment(String body, List<({Uint8List bytes, String name})> files, {bool friendsOnly = false}) async {
  final raw = await Api.instance.call(
    '/api/v1/moments',
    method: 'POST',
    auth: true,
    forbiddenIsAccess: true,
    body: {if (body.trim().isNotEmpty) 'body': body.trim(), 'visibility': friendsOnly ? 'FRIENDS' : 'PUBLIC'},
    files: [for (final f in files) UploadFile('files', f.bytes, f.name)],
    timeout: const Duration(minutes: 5),
  );
  final m = Moment.read(raw);
  if (m == null) throw ApiError("Posted, but the answer couldn't be read. Pull to refresh.", 200, ApiErrorCode.http);
  final st = obj(obj(raw)?['moderation'])?['status'];
  return (m, st != null && st != 'APPROVED');
}

Future<void> deleteMoment(String id) => Api.instance.call('/api/v1/moments/${Uri.encodeComponent(id)}', method: 'DELETE', auth: true, forbiddenIsAccess: true);

Future<(bool, int)> likeMoment(String id, bool on) async {
  final d = obj(await Api.instance.call('/api/v1/moments/${Uri.encodeComponent(id)}/like', method: 'POST', auth: true, forbiddenIsAccess: true, body: {'on': on})) ?? const {};
  return (d['liked'] == true, _num(d['likeCount']));
}

Future<List<MomentComment>> getMomentComments(String id) async =>
    [for (final c in _arr(await Api.instance.call('/api/v1/moments/${Uri.encodeComponent(id)}/comments?limit=100', auth: true, forbiddenIsAccess: true))) ?MomentComment.read(c)];

Future<MomentComment> addMomentComment(String id, String body, {String? replyTo}) async {
  final c = MomentComment.read(await Api.instance.call('/api/v1/moments/${Uri.encodeComponent(id)}/comments',
      method: 'POST', auth: true, forbiddenIsAccess: true, body: {'body': body, if (replyTo != null) 'replyTo': int.tryParse(replyTo)}));
  if (c == null) throw ApiError("Couldn't post the comment.", 200, ApiErrorCode.http);
  return c;
}

Future<void> deleteMomentComment(String id, String commentId) =>
    Api.instance.call('/api/v1/moments/${Uri.encodeComponent(id)}/comments/${Uri.encodeComponent(commentId)}', method: 'DELETE', auth: true, forbiddenIsAccess: true);

/* ---------------- Parivar ---------------- */

class ParivarCard {
  final String id;
  final int code;
  final String name, sign, emblem, color;
  final String? logoUrl, intro, leader, myApplication;
  final int level, exp, weekExp, members, capacity;
  final bool open;
  const ParivarCard({
    required this.id,
    required this.code,
    required this.name,
    required this.sign,
    required this.emblem,
    required this.color,
    this.logoUrl,
    this.intro,
    this.leader,
    this.myApplication,
    required this.level,
    required this.exp,
    required this.weekExp,
    required this.members,
    required this.capacity,
    required this.open,
  });

  static ParivarCard read(dynamic v) {
    final o = obj(v) ?? const {};
    return ParivarCard(
      id: str(o['id']) ?? '',
      code: _num(o['code']),
      name: str(o['name']) ?? 'Parivar',
      sign: str(o['sign']) ?? '',
      emblem: str(o['emblem']) ?? '',
      color: str(o['color']) ?? '#E7BC72',
      logoUrl: mediaSrc(o['logoUrl']),
      intro: str(o['intro']),
      leader: str(o['leader']),
      myApplication: str(o['myApplication']),
      level: _num(o['level']),
      exp: _num(o['exp']),
      weekExp: _num(o['weekExp']),
      members: _num(o['members']),
      capacity: _num(o['capacity']),
      open: o['joinMode'] != 'APPROVAL',
    );
  }
}

class ParivarMe {
  final String? parivarId, role, appliedTo;
  final bool enabled;
  const ParivarMe(this.parivarId, this.role, this.appliedTo, this.enabled);
}

Future<ParivarMe> getMyParivar() async {
  final d = obj(await Api.instance.call('/api/v1/parivar/me', auth: true, forbiddenIsAccess: true)) ?? const {};
  return ParivarMe(str(d['parivarId']), str(d['role']), str(d['appliedTo']), d['enabled'] != false);
}

Future<List<ParivarCard>> listParivars({String q = '', String sort = 'popular', int page = 0}) async {
  final d = obj(await Api.instance.call('/api/v1/parivar?q=${Uri.encodeComponent(q)}&sort=$sort&page=$page&size=20', auth: true, forbiddenIsAccess: true)) ?? const {};
  return _arr(d['content']).map(ParivarCard.read).toList();
}

class ParivarRank {
  final int rank, level, score, members;
  final String id, name, sign, emblem, color;
  final String? logoUrl;
  const ParivarRank(this.rank, this.id, this.name, this.sign, this.emblem, this.color, this.logoUrl, this.level, this.score, this.members);

  static ParivarRank read(dynamic v) {
    final o = obj(v) ?? const {};
    return ParivarRank(_num(o['rank']), str(o['id']) ?? '', str(o['name']) ?? 'Parivar', str(o['sign']) ?? '', str(o['emblem']) ?? '', str(o['color']) ?? '#E7BC72',
        mediaSrc(o['logoUrl']), _num(o['level']), _num(o['score']), _num(o['members']));
  }
}

/// (rows, your Parivar's row).
Future<(List<ParivarRank>, ParivarRank?)> parivarRanking(String period) async {
  final d = obj(await Api.instance.call('/api/v1/parivar/ranking?period=$period', auth: true, forbiddenIsAccess: true)) ?? const {};
  return (_arr(d['rows']).map(ParivarRank.read).toList(), d['mine'] == null ? null : ParivarRank.read(d['mine']));
}

Future<void> joinParivar(String id) => Api.instance.call('/api/v1/parivar/$id/join', method: 'POST', auth: true, forbiddenIsAccess: true);
Future<void> withdrawParivar(String id) => Api.instance.call('/api/v1/parivar/$id/withdraw', method: 'POST', auth: true, forbiddenIsAccess: true);
