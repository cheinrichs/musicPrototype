import 'dart:math';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/games/high_low/models/scene_layout.dart';
import 'package:ear_trainer/games/high_low/ordering/ordering_layout.dart';
import 'package:ear_trainer/games/high_low/widgets/speaking_pulse.dart';

void main() {
  stumpGrowthTests();
  // Real landscape phones: an SE-sized screen, an iPhone 14 (notch insets),
  // iPhone 17 and a Pro Max.
  const cases = {
    'tight': (Size(667, 375), EdgeInsets.zero),
    'roomy with notch': (Size(844, 390), EdgeInsets.symmetric(horizontal: 47)),
    'iPhone 17': (Size(874, 402), EdgeInsets.symmetric(horizontal: 62)),
    'Pro Max': (Size(932, 430), EdgeInsets.symmetric(horizontal: 59)),
  };

  // The most a character ever grows: the speaking pulse, or the celebration
  // pose's own scale-up, whichever is larger.
  final grow = max(SpeakingPulse.maxScaleDelta, 0.08);

  test('A0 Clef is ONE size whichever way the phone is turned (Cooper, '
      '2026-11-20): the inset does not change her', () {
    const size = Size(874, 402);
    final islandLeft = SceneLayout(
      size,
      insets: const EdgeInsets.fromLTRB(62, 0, 16, 20),
      noteCount: 2,
    );
    final islandRight = SceneLayout(
      size,
      insets: const EdgeInsets.fromLTRB(16, 0, 62, 20),
      noteCount: 2,
    );
    expect(islandRight.observeClefHeight, islandLeft.observeClefHeight);
    expect(islandLeft.observeClefScale, greaterThan(4));
  });

  test('the layout\'s own growth allowance covers the pulse and the '
      'celebration', () {
    expect(SceneLayout.maxCharacterGrowth, greaterThanOrEqualTo(grow));
  });

  for (final entry in cases.entries) {
    final (size, insets) = entry.value;
    group('SceneLayout — ${entry.key}', () {
      SceneLayout two() => SceneLayout(size, insets: insets, noteCount: 2);
      SceneLayout three() => SceneLayout(size, insets: insets, noteCount: 3);

      Rect instrumentBox(SceneLayout l, int i) => Rect.fromCenter(
        center: Offset(
          l.stumpAnchorX(i),
          l.stumpFeet(i).dy - l.instrumentSize / 2,
        ),
        width: l.instrumentSize,
        height: l.instrumentSize,
      );

      test('A0: Clef stands on the GROUND below the bottom platform (Cooper, '
          '2026-12-02), sized as large as fits from that platform — her arm '
          'short of the screen edge (NOT the inset: one size in both '
          'orientations), her head under the top bar (card 222)', () {
        final l = two();
        expect(l.observeClefPerch.dx, l.platform(2).dx);
        expect(l.observeClefPerch.dy, greaterThan(l.platform(2).dy + 20));
        final b = l.observeClefBounds(pulse: SceneLayout.maxCharacterGrowth);
        expect(
          b.right,
          lessThanOrEqualTo(
            size.width - SceneLayout.observeClefEdgeMargin + 0.01,
          ),
        );
        expect(
          b.top,
          greaterThanOrEqualTo(insets.top + SceneLayout.topBarClearance - 0.01),
        );
        expect(b.bottom, closeTo(l.observeClefPerch.dy, 0.01));
        // Sized from the platform, limited by one of the two, never by an
        // arbitrary multiplier: lowering her feet does not change her size.
        final drop = l.observeClefPerch.dy - l.platform(2).dy;
        expect(
          (b.right - (size.width - SceneLayout.observeClefEdgeMargin)).abs() <
                  0.5 ||
              (b.top - drop - insets.top - SceneLayout.topBarClearance).abs() <
                  0.5,
          isTrue,
        );
      });

      test('the tree is full screen height with a quarter of its width off '
          'the right edge (Trello card 187 — smaller was tested and does '
          'not work: the platforms become too small to hit)', () {
        final l = two();
        expect(
          l.treeRect.right - size.width,
          greaterThanOrEqualTo(l.treeWidth * 0.25),
        );
      });

      test('the tree bleeds past the top and the bottom of the screen — '
          'scenery bigger than the frame, no gap under its roots (Trello '
          'card 190)', () {
        final l = two();
        expect(l.treeRect.top, lessThan(0));
        // The art's last opaque row is 1018 of its 1024.
        expect(
          l.treeRect.top + l.treeRect.height * 1018 / 1024,
          greaterThan(size.height),
        );
      });

      test('every platform face is on screen and inside the safe area', () {
        final l = two();
        for (var i = 0; i < 3; i++) {
          final c = l.platform(i);
          final half = l.platformFaceWidth(i) / 2;
          expect(c.dx + half, lessThanOrEqualTo(size.width - insets.right));
          expect(c.dx - half, greaterThan(insets.left));
          expect(c.dy, inInclusiveRange(0, size.height));
        }
        // Top to bottom, as the art has them.
        expect(l.platform(0).dy, lessThan(l.platform(1).dy));
        expect(l.platform(1).dy, lessThan(l.platform(2).dy));
      });

      test('CLEF\'S SEAT FOLLOWS THE INSTRUMENT COUNT (Trello cards 188, '
          '214): with two he sits on the MIDDLE platform — the reference '
          'point, high above him and low below — and is fully on screen and '
          'inside the safe area even at the peak of the speaking pulse', () {
        final l = two();
        expect(l.clefOnBranch, isFalse);
        expect(l.clefPerch, l.platform(1));
        expect(l.freePlatforms, [0, 2]);
        final clef = l.clefBounds(pulse: grow);
        expect(clef.top, greaterThan(0));
        expect(clef.right, lessThanOrEqualTo(size.width - insets.right));
      });

      test('with three he moves to the branch, freeing all three platforms, '
          'and covers none of them', () {
        final l = three();
        expect(l.clefOnBranch, isTrue);
        expect(l.freePlatforms, [0, 1, 2]);
        final clef = l.clefBounds(pulse: grow);
        expect(clef.top, greaterThan(0));
        expect(clef.left, greaterThanOrEqualTo(insets.left));
        expect(clef.right, lessThan(l.platformColumnLeftX));
        expect(l.clefPerch.dx, greaterThan(l.treeRect.left));
      });

      test('with two, high is truly above Clef and low truly below him — '
          '"put the higher one up on top" is true of the screen', () {
        final l = two();
        final high = l.slotPlatformFor(isPiperTarget: false);
        final low = l.slotPlatformFor(isPiperTarget: true);
        expect(
          l.slotRect(high).bottom,
          lessThanOrEqualTo(l.clefBounds(pulse: grow).top),
        );
        expect(l.platform(low).dy, greaterThan(l.clefPerch.dy));
      });

      test('with three he is on the branch, above every platform', () {
        final l = three();
        for (final p in l.freePlatforms) {
          expect(l.clefPerch.dy, lessThan(l.platform(p).dy));
        }
      });

      test('Piper stands at the TRUE left edge, not inset by the safe area '
          '(Cooper, 2026-11-21: a decorative character may bleed to the '
          'edge; interactive chrome may not), at a '
          'clearly larger scale than Clef, with only a sliver of her own '
          'height (ankles at most) below the frame', () {
        final l = two();
        final piper = l.piperBounds(pulse: grow);
        // At her largest she just touches the edge: never cropped.
        expect(piper.left, closeTo(0, 1e-6));
        expect(piper.right, lessThan(size.width * 0.35));
        expect(l.piperHeight, greaterThan(l.characterHeight * 1.5));
        expect(l.piperFeetY, greaterThan(size.height));
        expect(l.piperFeetY - size.height, lessThan(l.piperHeight * 0.1));
      });

      test('Piper is 50% bigger than before (three-quarters of the height, '
          'Trello card 192) wherever the touch-target floor allows it, and '
          'never smaller than she was (half the height)', () {
        final l = two();
        expect(l.piperHeight, lessThanOrEqualTo(size.height * 0.75 + 0.001));
        expect(l.piperHeight, greaterThan(size.height * 0.5));
        if (size.width / size.height >= 2) {
          expect(
            l.piperHeight,
            closeTo(size.height * 0.75, 0.001),
            reason: 'every notched phone has room for the full size',
          );
        }
      });

      test('the instruments stand between Piper and the tree: clear of '
          'each other, of both characters, and of the platform column', () {
        final l = two();
        final a = instrumentBox(l, 0);
        final b = instrumentBox(l, 1);
        expect(
          b.left,
          greaterThanOrEqualTo(a.right - 0.5),
          reason: 'boxes may touch, not overlap',
        );
        final piper = l.piperBounds(pulse: grow);
        final clef = l.clefBounds(pulse: grow);
        for (final box in [a, b]) {
          expect(box.left, greaterThanOrEqualTo(piper.right));
          expect(box.right, lessThanOrEqualTo(l.platformColumnLeftX));
          expect(box.overlaps(clef), isFalse);
        }
      });

      test('THE TOUCH-TARGET FLOOR: the smallest instrument stays big '
          'enough for a small finger — that, not looks, is what limits how '
          'far back the stumps go (Trello card 187)', () {
        final l = two();
        final smallest = HighLowInstrument.values
            .map((i) => i.displaySizeScale)
            .reduce(min);
        expect(
          l.instrumentSize * smallest,
          greaterThanOrEqualTo(SceneLayout.minTouchTarget),
        );
      });

      test('the stumps sit back in space: higher up and smaller than '
          'before the layout pass (ground line was 0.84 of the height, '
          'instruments half of it)', () {
        final l = two();
        expect(size.height - l.groundY, lessThan(size.height * 0.84));
        expect(l.instrumentSize, lessThan(size.height * 0.5));
      });

      test('one floor: the stumps\' ground line agrees with the tree\'s '
          'base — its bottom platform sits just above it', () {
        final l = two();
        final groundLine = size.height - l.groundY;
        expect(
          (l.platform(2).dy - groundLine).abs(),
          lessThan(size.height * 0.05),
        );
      });

      test('placed instruments fit the gap between platforms', () {
        final l = two();
        expect(
          l.placedSize,
          lessThanOrEqualTo(l.platform(1).dy - l.platform(0).dy),
        );
        expect(
          l.placedSize,
          lessThanOrEqualTo(l.platform(2).dy - l.platform(1).dy),
        );
      });

      group('the tree slot (the drop target, not a character)', () {
        test('two instruments: Clef has the middle, so HIGH is the top '
            'platform and LOW the bottom (Trello card 214)', () {
          final l = two();
          expect(l.slotPlatformFor(isPiperTarget: false), 0);
          expect(l.slotPlatformFor(isPiperTarget: true), 2);
        });

        test('three instruments: all three free, so high is the top and low '
            'the bottom', () {
          final l = three();
          expect(l.slotPlatformFor(isPiperTarget: false), 0);
          expect(l.slotPlatformFor(isPiperTarget: true), 2);
        });

        test('a slot is never the platform Clef is sitting on', () {
          for (final l in [two(), three()]) {
            for (final isPiperTarget in [true, false]) {
              expect(
                l.freePlatforms,
                contains(l.slotPlatformFor(isPiperTarget: isPiperTarget)),
              );
            }
          }
        });

        test('NO CHARACTER OVERLAPS A DROP SLOT — Piper\'s tail used to cover '
            'half the bottom one; verified, not assumed (Trello card 187), '
            'for every free platform, with Clef in either seat', () {
          for (final l in [two(), three()]) {
            for (final i in l.freePlatforms) {
              final slot = l.slotRect(i);
              expect(
                slot.overlaps(l.piperBounds(pulse: grow)),
                isFalse,
                reason: 'Piper over platform $i (${l.noteCount} instruments)',
              );
              expect(
                slot.overlaps(l.clefBounds(pulse: grow)),
                isFalse,
                reason: 'Clef over platform $i (${l.noteCount} instruments)',
              );
            }
          }
        });

        test('A TAP NEVER ANSWERS (Trello card L00pxs7q): from anywhere on '
            'an instrument, a finger that slips during a tap cannot reach a '
            'drop slot — every slot is more than a slip away from every '
            'instrument, on every phone, in every seat Clef can take', () {
          // Comfortably past the touch slop that starts a drag (18 px), so
          // only a deliberate drag reaches the tree.
          const slip = 48.0;
          for (final l in [two(), three()]) {
            for (var i = 0; i < l.noteCount; i++) {
              final box = instrumentBox(l, i);
              for (final p in l.freePlatforms) {
                final slot = l.slotRect(p);
                expect(
                  slot.left - box.right,
                  greaterThan(slip),
                  reason:
                      'instrument $i to platform $p '
                      '(${l.noteCount} instruments)',
                );
              }
            }
          }
        });

        test('the slot footprint fits its platform\'s face', () {
          final l = two();
          for (var i = 0; i < 3; i++) {
            expect(l.slotSize.width, lessThanOrEqualTo(l.platformFaceWidth(i)));
          }
        });
      });

      test('three instruments are the same composition with one more: same '
          'tree, same Piper, same floor — only Clef moves, up to the '
          'branch — all clear of each other and of the tree, and fixed for '
          'the round (no reflow)', () {
        final a = two();
        final b = three();
        expect(b.treeRect, a.treeRect);
        expect(b.piperFeetY, a.piperFeetY);
        expect(b.groundY, a.groundY);
        final xs = [for (var i = 0; i < 3; i++) b.stumpAnchorX(i)];
        expect(xs, orderedEquals([...xs]..sort()));
        for (var i = 0; i < 2; i++) {
          expect(
            instrumentBox(b, i + 1).left,
            greaterThanOrEqualTo(instrumentBox(b, i).right - 0.5),
          );
        }
        expect(b.instrumentsRight, lessThanOrEqualTo(b.platformColumnLeftX));
      });

      group('the ordering screen is the same tree (Trello card 188)', () {
        test('its slots are the free platforms, highest first: above and '
            'below Clef with two notes, all three with three', () {
          final o2 = OrderingLayout(size, insets: insets, noteCount: 2);
          expect(o2.slotCentre(0), o2.platform(0));
          expect(o2.slotCentre(1), o2.platform(2));
          expect(o2.clefFeet, o2.platform(1));
          final o3 = OrderingLayout(size, insets: insets, noteCount: 3);
          for (var s = 0; s < 3; s++) {
            expect(o3.slotCentre(s), o3.platform(s));
          }
          expect(o3.clefOnBranch, isTrue);
        });

        test('with no Piper its instruments start at the left edge, clear of '
            'each other and of the platform column, and above the touch '
            'floor', () {
          for (final n in [2, 3]) {
            final o = OrderingLayout(size, insets: insets, noteCount: n);
            expect(
              o.stumpAnchorX(0) - o.instrumentSize / 2,
              greaterThanOrEqualTo(insets.left),
            );
            expect(
              o.instrumentsRight,
              lessThanOrEqualTo(o.platformColumnLeftX),
            );
            final smallest = HighLowInstrument.values
                .map((i) => i.displaySizeScale)
                .reduce(min);
            expect(
              o.instrumentSize * smallest,
              greaterThanOrEqualTo(SceneLayout.minTouchTarget),
            );
          }
        });
      });
    });
  }
}

void stumpGrowthTests() {
  test('stumps grow +40% with two in a row and +20% with three (Cooper, '
      '2026-11-23); the instruments do not grow', () {
    expect(SceneLayout.stumpGrowthFor(2), 1.4);
    expect(SceneLayout.stumpGrowthFor(3), 1.2);
    expect(SceneLayout.stumpWidthFor(100, 2), closeTo(133, 1e-9));
    expect(SceneLayout.stumpWidthFor(100, 3), closeTo(114, 1e-9));
  });
}
