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

      test('the two stumps sit between Piper and Clef, never under them '
          '(Piper\'s 25% growth, 2026-12-04, may reach only into her widest '
          'pose\'s empty canvas: the outer fifth of her box)', () {
        final piperRight =
            l.piperCentreX + l.piperWidth / 2 - l.piperWidth * 0.2;
        final clefLeft = l.clefCentreX - l.clefWidth / 2;
        expect(l.stumpRect(0).left, greaterThanOrEqualTo(piperRight));
        expect(l.stumpRect(1).right, lessThanOrEqualTo(clefLeft));
        expect(l.stumpRect(0).right, lessThan(l.stumpRect(1).left));
      });

      test('a pair fits its stump\'s top', () {
        expect(
          l.pairWidth,
          lessThanOrEqualTo(l.stumpWidth * GroveLayout.stumpTopShare + 0.01),
        );
      });

      test('the melody cards and the row beneath them sit under the top bar '
          'and above the stumps\' cards, between the characters', () {
        final top = insets.top + 56;
        for (final p in [0, 1]) {
          expect(l.melodyCard(p).top, greaterThanOrEqualTo(top));
          expect(l.answerCard(p).top, greaterThan(l.melodyCard(p).bottom));
          for (final s in [0, 1]) {
            expect(
              l.answerCard(p).bottom,
              lessThanOrEqualTo(l.pairCard(s, 0).top),
            );
          }
          expect(l.melodyHit(p).width, greaterThanOrEqualTo(64));
          expect(l.melodyHit(p).height, greaterThanOrEqualTo(64));
        }
        expect(l.melodyCard(0).right, lessThan(l.melodyCard(1).left));
        expect(l.melodyHit(0).right, lessThanOrEqualTo(l.melodyHit(1).left));
        expect(
          l.melodyCard(0).left,
          greaterThan(l.piperCentreX + l.piperWidth / 2),
        );
        expect(
          l.melodyCard(1).right,
          lessThan(l.clefCentreX - l.clefWidth / 2),
        );
        // The place under melody A is under it, to the pixel.
        expect(l.answerCard(0).center.dx, l.melodyCard(0).center.dx);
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
