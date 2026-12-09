/// Newbie welcome rooms (/api/v1/newbie/*). Same paths and fields as the web app's lib/api/newbie.ts.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:panchayat/core/network/api_client.dart';

class NewbieHost {
  final String? id;
  final String? name;
  final String? avatarUrl;
  final bool online;
  const NewbieHost({this.id, this.name, this.avatarUrl, this.online = false});
}

class NewbieRoom {
  final int id;
  final int roomId;
  final String name;
  final NewbieHost host;
  final int capacity;
  final int joined;
  final int seatsFree;
  final int newbiesInside;
  const NewbieRoom({
    required this.id,
    required this.roomId,
    required this.name,
    required this.host,
    required this.capacity,
    required this.joined,
    required this.seatsFree,
    required this.newbiesInside,
  });

  static NewbieRoom? read(dynamic raw) {
    final d = obj(raw);
    if (d == null) return null;
    final roomId = numOf(d['roomId']);
    if (roomId == null) return null;
    final h = obj(d['host']) ?? const <String, dynamic>{};
    int n(String k) => (numOf(d[k]) ?? 0).toInt();
    return NewbieRoom(
      id: n('id'),
      roomId: roomId.toInt(),
      name: str(d['name']) ?? '',
      host: NewbieHost(id: str(h['id']), name: str(h['name']), avatarUrl: str(h['avatarUrl']), online: h['online'] == true),
      capacity: n('capacity'),
      joined: n('joined'),
      seatsFree: n('seatsFree'),
      newbiesInside: n('newbiesInside'),
    );
  }
}

Future<List<NewbieRoom>> getNewbieRooms() async =>
    listOf(await Api.instance.call('/api/v1/newbie/rooms', auth: true, forbiddenIsAccess: true)).map(NewbieRoom.read).whereType<NewbieRoom>().toList();

/* ---------------- my newbie status (lib/app/newbie.ts useNewbieMe) ---------------- */

class NewbieMe {
  final bool newbie, welcomeSeen;
  final String welcomeTitle, welcomeMessage;
  const NewbieMe({required this.newbie, required this.welcomeSeen, required this.welcomeTitle, required this.welcomeMessage});
}

NewbieMe? _me;
DateTime _meAt = DateTime(2000);

/// My newbie status, cached a minute.
Future<NewbieMe?> getNewbieMe() async {
  if (_me != null && DateTime.now().difference(_meAt).inSeconds < 60) return _me;
  final d = obj(await Api.instance.call('/api/v1/newbie/me', auth: true, forbiddenIsAccess: true));
  if (d == null) return null;
  _meAt = DateTime.now();
  return _me = NewbieMe(
    newbie: d['newbie'] == true,
    welcomeSeen: d['welcomeSeen'] == true,
    welcomeTitle: str(d['welcomeTitle']) ?? 'Welcome to Panchayat!',
    welcomeMessage: str(d['welcomeMessage']) ?? '',
  );
}

/// The person has seen the welcome card (the server remembers it).
void markWelcomeSeen() {
  final m = _me;
  if (m != null) _me = NewbieMe(newbie: m.newbie, welcomeSeen: true, welcomeTitle: m.welcomeTitle, welcomeMessage: m.welcomeMessage);
  Api.instance.call('/api/v1/newbie/me/welcome-seen', method: 'POST', auth: true, forbiddenIsAccess: true).then((_) {}, onError: (_) {});
}

/* ---------------- the NEWBIE badge: one batched question for everyone on screen ---------------- */

class NewbieFlags extends ChangeNotifier {
  NewbieFlags._();
  static final instance = NewbieFlags._();

  final _flags = <String, ({DateTime at, bool newbie})>{};
  final _queue = <String>{};
  Timer? _timer;

  /// Is this person a newbie? Asks the server (batched, cached 5 minutes); false until it answers.
  bool isNewbie(String userId) {
    final f = _flags[userId];
    if (f == null || DateTime.now().difference(f.at).inMinutes >= 5) {
      _queue.add(userId);
      _timer ??= Timer(const Duration(milliseconds: 200), _flush);
    }
    return f?.newbie ?? false;
  }

  void _flush() {
    _timer = null;
    final ids = _queue.take(100).toList();
    _queue.removeAll(ids);
    if (ids.isEmpty) return;
    for (final i in ids) {
      _flags[i] = (at: DateTime.now(), newbie: _flags[i]?.newbie ?? false);
    }
    Api.instance.call('/api/v1/newbie/check?ids=${ids.map(Uri.encodeComponent).join(',')}', auth: true, forbiddenIsAccess: true).then((d) {
      final set = {for (final x in listOf(obj(d)?['newbies'])) '$x'};
      for (final i in ids) {
        _flags[i] = (at: DateTime.now(), newbie: set.contains(i));
      }
      notifyListeners();
    }, onError: (_) {});
  }
}
