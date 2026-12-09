import 'package:flutter_test/flutter_test.dart';

import 'package:panchayat/features/games/spy/spy_api.dart';

void main() {
  test('a spy room is read from the server answer', () {
    final r = SpyRoom.read({
      'id': 'r1',
      'code': 'AB12',
      'title': "Ravi's room",
      'mode': 'WORDLESS',
      'size': 6,
      'owner': 'u1',
      'phase': 'DESCRIBE',
      'speakerSeat': 2,
      'version': 7,
      'noWord': true,
      'me': {'id': 'u1', 'seat': 0, 'owner': true, 'alive': true, 'canSpeak': true},
      'seats': [
        {'index': 0, 'id': 'u1', 'name': 'Ravi', 'alive': true},
        {'index': 1},
      ],
      'chat': [
        {'k': 'bot', 'text': 'Hello', 't': 1},
      ],
      'advanced': {'active': true, 'until': 1, 'background': 'MONSOON', 'levelReq': 5, 'admins': ['u2']},
    });
    expect(r.mode, 'WORDLESS');
    expect(r.me.owner, isTrue);
    expect(r.seats[0].filled, isTrue);
    expect(r.seats[1].filled, isFalse);
    expect(r.noWord, isTrue);
    expect(r.chat.single.k, 'bot');
    expect(r.advanced!.admins, ['u2']);
    expect(r.limit, 40);
  });

  test('live events and plan labels', () {
    final e = SpyEvent.read({'k': 'throw', 'id': 'x', 'kind': 'TOMATO', 'fromSeat': 1, 'toSeat': 3});
    expect(e!.kind, 'TOMATO');
    expect(e.toSeat, 3);
    expect(SpyEvent.read({'nok': 1}), isNull);
    expect(SpyRoom.isRoom({'phase': 'LOBBY'}), isTrue);
    expect(SpyRoom.isRoom({'k': 'emote'}), isFalse);
    expect(planLabel(30), '1 month');
    expect(planLabel(14), '2 weeks');
    expect(planLabel(365), '1 year');
  });
}
