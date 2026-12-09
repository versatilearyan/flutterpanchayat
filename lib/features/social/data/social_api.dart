/// Friends, friend requests, friends' activity, Moments activity and daily tasks (lib/api/social.ts,
/// lib/app/activity-store.ts, components/sheets/ServerTasks.tsx).
library;

import 'package:panchayat/core/network/api_client.dart';

final _api = Api.instance;
int _n(dynamic v) => numOf(v)?.toInt() ?? 0;
DateTime _t(dynamic v) => v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : DateTime.tryParse(str(v) ?? '') ?? DateTime.now();

/* ---------------- friends ---------------- */

class FriendRoom {
  final String roomId, name;
  final String? game;
  const FriendRoom(this.roomId, this.name, this.game);
}

class FriendCard {
  final String userId, name;
  final String? publicId, avatarUrl;
  final bool online;
  final DateTime? lastSeenAt;
  final FriendRoom? room;
  final DateTime at;
  const FriendCard(this.userId, this.name, this.publicId, this.avatarUrl, this.online, this.lastSeenAt, this.room, this.at);

  static FriendCard read(dynamic v) {
    final o = obj(v) ?? const {};
    final r = obj(o['room']);
    return FriendCard(
      str(o['userId']) ?? '',
      str(o['name']) ?? 'Someone',
      str(o['publicId']),
      mediaSrc(o['avatarUrl']),
      o['online'] == true,
      o['lastSeenAt'] == null ? null : _t(o['lastSeenAt']),
      r == null ? null : FriendRoom(str(r['roomId']) ?? '', str(r['name']) ?? 'A room', str(r['game'])),
      _t(o['at']),
    );
  }
}

class FriendList {
  final int friendsCount, onlineCount;
  final List<FriendCard> people;
  const FriendList(this.friendsCount, this.onlineCount, this.people);
}

class FriendRequests {
  final List<FriendCard> incoming, sent, accepted;
  final int incomingCount;
  const FriendRequests(this.incoming, this.sent, this.accepted, this.incomingCount);
  static const empty = FriendRequests([], [], [], 0);
}

class FollowStatus {
  final bool following, followsYou, friends;
  final int? friendsCount, followers, followingCount;
  const FollowStatus(this.following, this.followsYou, this.friends, {this.friendsCount, this.followers, this.followingCount});
  static FollowStatus read(dynamic v) {
    final o = obj(v) ?? const {};
    int? c(String k) => numOf(o[k])?.toInt();
    return FollowStatus(o['following'] == true, o['followsYou'] == true, o['friends'] == true, friendsCount: c('friendsCount'), followers: c('followers'), followingCount: c('followingCount'));
  }

  /// none, sent, incoming or friends.
  String get state => following && followsYou ? 'friends' : following ? 'sent' : followsYou ? 'incoming' : 'none';
}

class FriendActivity {
  final String type, userId, name;
  final String? avatarUrl, ref, detail;
  final DateTime at;
  const FriendActivity(this.type, this.userId, this.name, this.avatarUrl, this.ref, this.detail, this.at);
}

Future<FriendList> getFriends([String kind = 'friends']) async {
  final d = obj(await _api.call('/api/v1/friends?kind=$kind', auth: true, forbiddenIsAccess: true)) ?? const {};
  return FriendList(_n(d['friendsCount']), _n(d['onlineCount']), listOf(d['people']).map(FriendCard.read).toList());
}

Future<FriendRequests> getFriendRequests() async {
  final d = obj(await _api.call('/api/v1/friends/requests', auth: true, forbiddenIsAccess: true)) ?? const {};
  List<FriendCard> l(dynamic v) => listOf(v).map(FriendCard.read).toList();
  return FriendRequests(l(d['incoming']), l(d['sent']), l(d['accepted']), _n(d['incomingCount']));
}

Future<FollowStatus> _friendCall(String userId, String what, {bool post = true}) async =>
    FollowStatus.read(await _api.call('/api/v1/friends/${Uri.encodeComponent(userId)}/$what', method: post ? 'POST' : 'GET', auth: true, forbiddenIsAccess: true));

Future<FollowStatus> friendStatus(String userId) => _friendCall(userId, 'status', post: false);

/// Add friend, or accept their request.
Future<FollowStatus> addFriend(String userId) => _friendCall(userId, 'follow');

/// Cancel the request you sent.
Future<FollowStatus> cancelFriendRequest(String userId) => _friendCall(userId, 'unfollow');
Future<FollowStatus> declineFriend(String userId) => _friendCall(userId, 'decline');
Future<FollowStatus> unfriend(String userId) => _friendCall(userId, 'unfriend');

Future<List<FriendActivity>> getFriendActivity([int limit = 40]) async {
  final out = <FriendActivity>[];
  for (final x in listOf(await _api.call('/api/v1/friends/activity?limit=$limit', auth: true, forbiddenIsAccess: true))) {
    final o = obj(x);
    final t = str(o?['type']);
    if (o == null || !const ['MOMENT', 'CP', 'GIFT', 'ROOM'].contains(t)) continue;
    final u = obj(o['user']) ?? const {};
    out.add(FriendActivity(t!, str(u['userId']) ?? '', str(u['name']) ?? 'Someone', mediaSrc(u['avatarUrl']), str(o['ref']), str(o['detail']), _t(o['at'])));
  }
  return out;
}

/* ---------------- Moments activity (notifications) ---------------- */

class MomentActivity {
  final String kind, momentId, userId, name;
  final String? avatarUrl, text, momentBody, thumb, thumbType;
  final DateTime at;
  const MomentActivity(this.kind, this.momentId, this.userId, this.name, this.avatarUrl, this.text, this.momentBody, this.thumb, this.thumbType, this.at);
}

Future<List<MomentActivity>> getMomentActivity([int limit = 40]) async {
  final out = <MomentActivity>[];
  for (final x in listOf(await _api.call('/api/v1/moments/activity?limit=$limit', auth: true, forbiddenIsAccess: true))) {
    final o = obj(x);
    final k = str(o?['kind']);
    if (o == null || !const ['LIKE', 'COMMENT', 'REPLY'].contains(k)) continue;
    final u = obj(o['user']) ?? const {};
    out.add(MomentActivity(k!, str(o['momentId']) ?? '', str(u['userId']) ?? '', str(u['name']) ?? 'Someone', mediaSrc(u['avatarUrl']), str(o['text']), str(o['momentBody']), mediaSrc(o['thumb']), str(o['thumbType']), _t(o['at'])));
  }
  return out;
}

/* ---------------- daily tasks ---------------- */

class DailyTask {
  final String id, title, kind;
  final int goal, progress, rewardCoins, rewardExp;
  final bool claimed, done;
  const DailyTask(this.id, this.title, this.kind, this.goal, this.progress, this.rewardCoins, this.rewardExp, this.claimed, this.done);
  DailyTask asClaimed() => DailyTask(id, title, kind, goal, progress, rewardCoins, rewardExp, true, done);
}

Future<List<DailyTask>> getDailyTasks() async {
  final d = obj(await _api.call('/api/v1/tasks/daily', auth: true, forbiddenIsAccess: true)) ?? const {};
  return [
    for (final x in listOf(d['tasks']))
      if (obj(x) case final o?)
        DailyTask(str(o['id']) ?? '', str(o['title']) ?? 'Task', str(o['kind']) ?? '', _n(o['goal']) == 0 ? 1 : _n(o['goal']), _n(o['progress']), _n(o['rewardCoins']), _n(o['rewardExp']), o['claimed'] == true, o['done'] == true),
  ];
}

Future<({int coins, int exp})> claimDailyTask(String id) async {
  final d = obj(await _api.call('/api/v1/tasks/daily/${Uri.encodeComponent(id)}/claim', method: 'POST', auth: true, forbiddenIsAccess: true)) ?? const {};
  return (coins: _n(d['coins']), exp: _n(d['exp']));
}
