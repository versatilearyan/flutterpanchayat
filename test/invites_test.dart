import 'package:flutter_test/flutter_test.dart';

import 'package:panchayat/shared/invites/invites.dart';

void main() {
  test('a table invite is read from the chat text', () {
    final i = parseInvite('::invite::{"kind":"TABLE","game":"GADDAR","gameCode":"K7Q2MX","roomName":"Ravi ka game"}');
    expect(i, isNotNull);
    expect(i!.kind, 'TABLE');
    expect(i.game, 'GADDAR');
    expect(i.gameCode, 'K7Q2MX');
    expect(i.roomId, '');
  });

  test('a room invite needs a room id', () {
    expect(parseInvite('::invite::{"kind":"ROOM","roomName":"x"}'), isNull);
    final r = parseInvite('::invite::{"kind":"ROOM","roomId":42,"roomName":"Chaupal","private":true,"invite":"inv:AB12"}');
    expect(r!.roomId, '42');
    expect(r.private, isTrue);
    expect(r.invite, 'inv:AB12');
  });

  test('normal messages and broken JSON are not invites', () {
    expect(parseInvite('hello'), isNull);
    expect(parseInvite('::invite::{oops'), isNull);
    expect(invitePreview('hello'), 'hello');
    expect(invitePreview('::invite::{"kind":"GAME","roomId":"1"}'), '🎮 Game invite');
    expect(invitePreview('::invite::{"kind":"ROOM","roomId":"1"}'), '🎙 Room invite');
  });

  test('an expired invite says so', () {
    final i = parseInvite('::invite::{"kind":"GAME","roomId":"1","expiresAt":"2000-01-01T00:00:00Z"}');
    expect(i!.expired, isTrue);
  });
}
