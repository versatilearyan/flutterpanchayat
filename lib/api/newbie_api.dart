/// Newbie welcome rooms (/api/v1/newbie/*). Same paths and fields as the web app's lib/api/newbie.ts.
library;

import 'client.dart';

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
