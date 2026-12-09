// Every VIP frame (and reward fits) round a seat: the photo has the size and place the website gives it.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';

void main() {
  for (var lv = 1; lv <= 11; lv++) {
    for (final box in const [42.0, 58.0, 76.0, 96.0]) {
      testWidgets('VIP $lv at $box', (t) async {
        final l = layoutFor(lv);
        await t.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: VipAvatar(frame: FxPiece('', l), size: box, avatar: (s) => SizedBox(key: const Key('photo'), width: s, height: s))),
        ));
        final want = (box * 1.45 / l.frameScale).roundToDouble();
        final photo = t.getRect(find.byKey(const Key('photo')));
        final spot = t.getRect(find.byType(VipAvatar));
        expect(photo.width, want);
        expect(spot.width, box);
        expect((photo.center - spot.center).distance, lessThan(.01));
      });
    }
  }
}
