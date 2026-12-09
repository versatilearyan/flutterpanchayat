import 'package:flutter_test/flutter_test.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';

void main() {
  const svga = 'https://res.cloudinary.com/x/raw/upload/v1/frame';
  const png = 'https://res.cloudinary.com/x/image/upload/v1/badge.png';

  test('participant: VIP files with the layout of their level', () {
    final fx = VipFx.fromParticipant({'vipLevel': 5, 'frameUrl': svga, 'bubbleUrl': '$svga.svga', 'entryAnimationUrl': svga, 'badgeUrl': png});
    expect(fx.frame?.url, svga);
    expect(fx.frame?.layout.frameScale, 1.4);
    expect(fx.entry?.layout.entryRatio, closeTo(440 / 112, 1e-9));
    expect(fx.badge?.animated, isFalse);
    expect(fx.badge?.level, 5);
  });

  test('no frame without a VIP level; pictures are not used as frames', () {
    expect(VipFx.fromParticipant({'frameUrl': svga}).frame, isNull);
    expect(VipFx.fromParticipant({'vipLevel': 2, 'frameUrl': png}).frame, isNull);
  });

  test('profile: vipActive false keeps only worn rewards; unknown is null', () {
    expect(VipFx.fromProfile({'vipLevel': 3, 'frameUrl': svga}), isNull);
    final fx = VipFx.fromProfile({
      'vipActive': false,
      'vipLevel': 3,
      'frameUrl': svga,
      'rewardEffects': {
        'BUBBLE': {'url': svga, 'layoutLevel': 4},
        'PROFILE': {'url': svga, 'fit': {'pageRatio': '1080 / 1920'}},
      },
    })!;
    expect(fx.frame, isNull);
    expect(fx.bubble?.layout.bubbleBox, [0.12, 0.22, 0.88, 0.79]);
    expect(fx.page?.ratio, closeTo(1080 / 1920, 1e-9));
  });

  test('reward fit, name frame and entry slot', () {
    final fx = VipFx.fromParticipant({
      'vipLevel': 1,
      'rewardEffects': {
        'FRAME': {'url': svga, 'layoutLevel': 2, 'nameFrame': {'name': 'Aryan', 'color': '#ff0000'}},
        'ENTRY': {'url': svga, 'avatar': 'SLOT:head_img', 'fit': {'entryRatio': '660 / 132', 'entryText': ['27%', '11%']}},
        'BADGE': {'url': svga},
      },
    });
    expect(fx.frame?.layout.plate?.name, 'Aryan');
    expect(fx.frame?.layout.frameScale, 1.4);
    expect(fx.entrySlot, 'head_img');
    expect(fx.entry?.layout.entryRatio, 5);
    expect(fx.entry?.layout.entryLeft, closeTo(.27, 1e-9));
    expect(fx.badge?.animated, isTrue);
  });

  test('frameFit leaves room under the seat', () {
    final f = frameFit(layoutFor(1), 60);
    expect(f.avatar, (60 * 1.45 / 1.25).roundToDouble());
    expect(f.drop, greaterThanOrEqualTo(0));
  });
}
