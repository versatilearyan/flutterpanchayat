import 'package:flutter_test/flutter_test.dart';
import 'package:panchayat/shared/widgets/badges.dart';

void main() {
  test('new users: the 10x ladder, Star 1 at 10k, Crown 12 at 60M', () {
    expect(charmTierOf(9999, legacy: false), isNull);
    expect(charmTierOf(10000, legacy: false)?.name, 'Star 1');
    expect(charmTierOf(39999, legacy: false)?.name, 'Star 1');
    expect(charmTierOf(40000, legacy: false)?.name, 'Star 2');
    expect(charmTierOf(60000000, legacy: false)?.name, 'Crown 12');
  });

  test('old users (and unknown): the original ladder, Star 1 at 1,000, Crown 12 at 6M, untouched by the admin ladder', () {
    expect(charmTierOf(999, legacy: true), isNull);
    expect(charmTierOf(1000, legacy: true)?.name, 'Star 1');
    expect(charmTierOf(5000)?.name, 'Star 2');
    expect(charmTierOf(6000000, legacy: true)?.name, 'Crown 12');
    applyCharmLadder([(name: 'Only', min: 50, iconUrl: 'https://x/a.png')]);
    expect(charmTierOf(1000, legacy: true)?.name, 'Star 1');
    expect(charmTierOf(60, legacy: false)?.name, 'Only');
    applyCharmLadder([for (final t in legacyCharmTiers) (name: t.name, min: t.min * 10, iconUrl: null)]);
  });

  test('applyCharmLadder takes the server ladder: rising points, any length, with pictures', () {
    final before = [for (final t in charmTiers) (name: t.name, min: t.min, iconUrl: null as String?)];
    // Not rising: ignored
    applyCharmLadder([(name: 'A', min: 5, iconUrl: null), (name: 'B', min: 4, iconUrl: null)]);
    expect(charmTiers.length, before.length);
    expect(charmTierOf(10000, legacy: false)?.name, 'Star 1');
    // The admins added a Crown 13 with its own picture
    applyCharmLadder([...before, (name: 'Crown 13', min: 100000000, iconUrl: 'https://x/c13.png')]);
    expect(charmTiers.length, 13);
    expect(charmTierOf(100000000, legacy: false)?.name, 'Crown 13');
    expect(charmTierOf(100000000, legacy: false)?.rank, 13);
    expect(charmIcons[13], 'https://x/c13.png');
    applyCharmLadder(before);
    expect(charmTiers.length, 12);
    expect(charmIcons, isEmpty);
  });
}
