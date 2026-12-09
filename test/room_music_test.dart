// The room's song player: 25 cases of playing, changing, stopping and sharing the room with someone else's song.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/features/voice_rooms/state/room_music_player.dart';
import 'package:panchayat/features/voice_rooms/ui/widgets/room_music.dart';

const ch = MethodChannel('panchayat/music');
const a = Song('a', 'Song A', 'X', src: 'https://x.test/a.mp3', duration: 60);
const b = Song('b', 'Song B', 'X', src: 'https://x.test/b.mp3', duration: 60);
const c = Song('c', 'Song C', 'X', src: 'https://x.test/c.mp3', duration: 60);
Map<String, dynamic> theirs([bool playing = true]) => {'title': 'Theirs', 'artist': 'Y', 'playing': playing};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late List<Map> sent;
  late List<String> toasts;
  late Set<String> broken;
  late bool connected, possible, held;
  String? micError;
  var loadMs = 0, no = 0;
  late DateTime now;

  RoomMusicPlayer make([String room = '7']) => RoomMusicPlayer(
        roomId: room,
        holdMic: () async {
          if (micError == null) held = true;
          return micError;
        },
        releaseMic: () => held = false,
        toast: (t) => toasts.add(t),
        songPossible: () => possible,
        publish: (_, body) {
          if (!connected) throw StateError('offline');
          sent.add(body as Map);
        },
        clock: () => now,
        online: false,
      );

  Future<void> settle([int ms = 30]) => Future<void>.delayed(Duration(milliseconds: ms));
  Future<void> native(String method, [Object? arg]) =>
      m.handlePlatformMessage('panchayat/music', const StandardMethodCodec().encodeMethodCall(MethodCall(method, arg)), (_) {});
  List<String> loaded() => [for (final x in calls) if (x.method == 'load') (x.arguments['url'] as String).split('/').last];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    sent = [];
    toasts = [];
    broken = {};
    connected = possible = true;
    held = false;
    micError = null;
    loadMs = no = 0;
    now = DateTime(2026, 12, 8);
    m.setMockMethodCallHandler(ch, (call) async {
      calls.add(call);
      if (call.method == 'load') {
        final n = ++no;
        if (loadMs > 0) await Future<void>.delayed(Duration(milliseconds: loadMs));
        if (broken.contains(call.arguments['url'])) throw PlatformException(code: 'load');
        return n;
      }
      return true;
    });
  });

  test('1 the first ordered song starts', () async {
    final p = make()..order(a);
    await settle();
    expect(p.playing, true);
    expect(sent.last, {'title': 'Song A', 'artist': 'X', 'playing': true});
  });
  test('2 a second order while one plays waits in the list', () async {
    final p = make()..order(a);
    await settle();
    p.order(b);
    await settle();
    expect(loaded(), ['a.mp3']);
    expect(p.queue, ['a', 'b']);
  });
  test('3 tapping a song in the list plays it now', () async {
    final p = make()..order(a);
    await settle();
    p.order(b);
    p.playAt(1);
    await settle();
    expect(p.current!.id, 'b');
    expect(p.playing, true);
  });
  test('4 next goes round the list', () async {
    final p = make()..order(a);
    await settle();
    p
      ..order(b)
      ..next();
    await settle();
    p.next();
    await settle();
    expect(loaded(), ['a.mp3', 'b.mp3', 'a.mp3']);
  });
  test('5 pause and play', () async {
    final p = make()..order(a);
    await settle();
    p.toggle();
    expect(p.playing, false);
    expect(sent.last['playing'], false);
    p.toggle();
    await settle();
    expect(p.playing, true);
    expect(sent.last['playing'], true);
  });
  test('6 a finished song goes on to the next', () async {
    final p = make()..order(a);
    await settle();
    p.order(b);
    await native('ended', 1);
    await settle();
    expect(p.current!.id, 'b');
  });
  test('7 the only song in the list plays again', () async {
    final p = make()..order(a);
    await settle();
    await native('ended', 1);
    await settle();
    expect(calls.map((x) => x.method), containsAllInOrder(['load', 'seek', 'play']));
    expect(p.playing, true);
  });
  test('8 repeat keeps the same song', () async {
    final p = make()..order(a);
    await settle();
    p
      ..order(b)
      ..setRepeat(true);
    await native('ended', 1);
    await settle();
    expect(p.current!.id, 'a');
  });
  test('9 a late "ended" of the previous song is ignored', () async {
    final p = make()..order(a);
    await settle();
    p
      ..order(b)
      ..order(c)
      ..next();
    await settle();
    await native('ended', 1);
    await settle();
    expect(p.current!.id, 'b');
  });
  test('10 a broken song skips to the next', () async {
    broken = {a.src!};
    final p = make()..order(a);
    p.order(b);
    await settle();
    expect(p.current!.id, 'b');
    expect(p.playing, true);
  });
  test('11 every song broken: stops, mic given back, no endless loop', () async {
    broken = {a.src!, b.src!};
    final p = make()..order(a);
    p.order(b);
    await settle();
    expect(p.playing, false);
    expect(held, false);
    expect(loaded().length, lessThanOrEqualTo(3));
  });
  test('12 after a failed start (no seat) the next order starts', () async {
    micError = 'Take a seat';
    final p = make()..order(a);
    await settle();
    expect(p.playing, false);
    micError = null;
    p.order(b);
    await settle();
    expect(p.current!.id, 'b');
    expect(p.playing, true);
  });
  test('13 fast taps: only the last one plays', () async {
    loadMs = 20;
    final p = make()..order(a);
    p
      ..order(b)
      ..order(c)
      ..playAt(1)
      ..playAt(2);
    await settle(120);
    expect(p.current!.id, 'c');
    expect(p.playing, true);
    expect(sent.where((x) => x['title'] != 'Song C'), isEmpty);
  });
  test('14 removing the playing song plays the next; removing all clears the room', () async {
    final p = make()..order(a);
    await settle();
    p.order(b);
    p.removeFromQueue(0);
    await settle();
    expect(p.current!.id, 'b');
    expect(p.playing, true);
    p.removeFromQueue(0);
    await settle();
    expect(p.playing, false);
    expect(held, false);
    expect(sent.last, {'title': '', 'artist': '', 'playing': false});
  });
  test('15 someone else is playing: yours waits, then starts by itself', () async {
    final p = make()..applyNow(theirs());
    p.order(a);
    await settle();
    expect(loaded(), isEmpty);
    p.applyNow({'title': '', 'artist': '', 'playing': false});
    await settle();
    expect(p.playing, true);
  });
  test('16 pressing again plays yours instead', () async {
    final p = make()..applyNow(theirs());
    p.order(a);
    await settle();
    now = now.add(const Duration(seconds: 2));
    p.toggle();
    await settle();
    expect(p.playing, true);
  });
  test('17 a left-over song of someone who left does not block', () async {
    possible = false;
    final p = make()..applyNow(theirs());
    p.order(a);
    await settle();
    expect(p.playing, true);
  });
  test('18 the other player leaving frees a waiting song', () async {
    final p = make()..applyNow(theirs());
    p.order(a);
    await settle();
    expect(p.playing, false);
    possible = false;
    p.recheck();
    await settle();
    expect(p.playing, true);
  });
  test('19 someone starts after you: yours stops, mic given back', () async {
    final p = make()..order(a);
    await settle();
    p.applyNow(sent.last);
    final before = sent.length;
    p.applyNow(theirs());
    await settle();
    expect(p.playing, false);
    expect(held, false);
    expect(calls.last.method, 'stop');
    expect(sent.length, before); // their song is not cleared
  });
  test('20 both press together: the last one wins, never both or none', () async {
    final p = make()..order(a);
    await settle();
    p.applyNow(theirs()); // theirs reached the room before ours came back
    p.applyNow(sent.last);
    await settle();
    expect(p.playing, true);
  });
  test('21 their paused song does not block', () async {
    final p = make()..applyNow(theirs(false));
    p.order(a);
    await settle();
    expect(p.playing, true);
  });
  test('22 no live connection: the song still plays', () async {
    connected = false;
    final p = make()..order(a);
    await settle();
    expect(p.playing, true);
    expect(toasts.where((t) => t.contains("couldn't")), isEmpty);
  });
  test('23 leaving the seat while the song loads stops it', () async {
    loadMs = 30;
    final p = make()..order(a);
    await settle(5);
    p.stopAll();
    await settle(80);
    expect(p.playing, false);
    expect(held, false);
  });
  test('24 an old room closing late does not stop the new room', () async {
    final old = make()..order(a);
    await settle();
    final p = make('8')..order(b);
    await settle();
    calls.clear();
    old.dispose();
    await native('pos', 12.0);
    await settle();
    expect(calls.where((x) => x.method == 'stop'), isEmpty);
    expect(p.pos, 12.0);
  });
  test('25 leaving the room clears its song', () async {
    final p = make()..order(a);
    await settle();
    p.dispose();
    expect(sent.last['title'], '');
    expect(held, false);
  });
}
