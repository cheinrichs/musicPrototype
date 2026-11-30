import 'package:ear_trainer/games/matching_grove/models/grove_layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const devices = {
    'iPhone SE': (Size(667, 375), EdgeInsets.zero),
    'iPhone 14': (Size(844, 390), EdgeInsets.symmetric(horizontal: 47)),
    'iPhone 17': (Size(874, 402), EdgeInsets.symmetric(horizontal: 62)),
    'Pro Max': (Size(932, 430), EdgeInsets.symmetric(horizontal: 59)),
    'iPad': (Size(1180, 820), EdgeInsets.zero),
  };

  for (final MapEntry(key: name, value: (size, insets)) in devices.entries) {
    group(name, () {
      final l = GroveLayout(size, insets: insets);

      test('every card keeps the touch floor', () {
        expect(l.cardWidth, greaterThanOrEqualTo(GroveLayout.minTouchTarget));
      });

      test('the two stumps sit between Piper and Clef, never under them', () {
        final piperRight = l.piperCentreX + l.piperWidth / 2;
        final clefLeft = l.clefCentreX - l.clefWidth / 2;
        expect(l.stumpRect(0).left, greaterThanOrEqualTo(piperRight));
        expect(l.stumpRect(1).right, lessThanOrEqualTo(clefLeft));
        expect(l.stumpRect(0).right, lessThan(l.stumpRect(1).left));
      });

      test('a pair fits its stump\'s top; the pedestal\'s top holds TWO '
          'cards side by side', () {
        expect(
          l.pairWidth,
          lessThanOrEqualTo(l.stumpWidth * GroveLayout.stumpTopShare + 0.01),
        );
        expect(l.pairWidth, lessThan(l.pedestalTopWidth));
      });

      test('both bubbles at ONE height, clear of the top bar', () {
        expect(l.bubbleCentre(0).dy, l.bubbleCentre(1).dy);
        expect(
          l.bubbleCentre(0).dy - GroveLayout.bubbleHit / 2,
          greaterThanOrEqualTo(insets.top + 56 - 0.01),
        );
      });

      test('the notes rise only from the outer thirds', () {
        for (final side in [0, 1]) {
          for (final spot in l.noteSpots(side)) {
            final x = spot.dx / size.width;
            expect(side == 0 ? x < 1 / 3 : x > 2 / 3, isTrue);
          }
        }
      });
    });
  }
}
