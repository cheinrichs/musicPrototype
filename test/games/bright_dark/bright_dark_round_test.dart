import 'dart:io';
import 'dart:math' as math;

import 'package:ear_trainer/games/bright_dark/models/bright_dark_round.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the chords', () {
    test('bright is a major triad and dark a minor one, root position: '
        'only the third differs', () {
      expect(ChordQuality.bright.midisOn(60), [60, 64, 67]);
      expect(ChordQuality.dark.midisOn(60), [60, 63, 67]);
    });

    test('the instruments dealt are exactly the ones the measuring tool '
        'gates, so none reaches a child unmeasured', () {
      final tool = File('tool/measure_chord_pairs.py').readAsStringSync();
      final gated = RegExp(
        r'^INSTRUMENTS = \{(.*?)^\}',
        multiLine: true,
        dotAll: true,
      ).firstMatch(tool)!.group(1)!;
      final names = RegExp(
        r'"(\w+)": \("(\w+)"',
      ).allMatches(gated).map((m) => m.group(2)).toSet();
      expect(names, {
        for (final i in brightDarkInstruments) i.sampleInstrument,
      });
    });

    test('every dealt instrument can play both qualities somewhere', () {
      for (final i in brightDarkInstruments) {
        expect(BrightDarkGenerator.roots(i), isNotEmpty, reason: i.name);
      }
    });
  });

  group('the ladder', () {
    final gen = BrightDarkGenerator(random: math.Random(7));

    for (final tier in BrightDarkTier.values) {
      test('${tier.label} deals what it says, on playable notes', () {
        for (var n = 0; n < 300; n++) {
          final p = gen.pair(tier);
          expect(p.bright.quality, ChordQuality.bright);
          expect(p.dark.quality, ChordQuality.dark);
          expect(p.bright.instrument == p.dark.instrument, tier.sameInstrument);
          expect(p.bright.root == p.dark.root, tier.sameRoot);
          if (!tier.sameRoot) {
            expect(
              (p.bright.root - p.dark.root).abs(),
              lessThanOrEqualTo(BrightDarkGenerator.maxRootGap),
            );
          }
          for (final c in p.chords) {
            final have = c.instrument.availableMidis.toSet();
            expect(have.containsAll(c.midis), isTrue, reason: '$c');
          }
          if (tier.sameInstrument) {
            expect(p.bright.variant, isNot(p.dark.variant));
          }
        }
      });
    }

    test('at T3 and T4 the bright chord is as often lower as higher, so '
        'height never stands in for quality', () {
      var brightHigher = 0, brightLower = 0;
      for (var n = 0; n < 2000; n++) {
        final p = gen.pair(BrightDarkTier.t3);
        if (p.bright.root > p.dark.root) brightHigher++;
        if (p.bright.root < p.dark.root) brightLower++;
      }
      expect(brightHigher / (brightHigher + brightLower), closeTo(0.5, 0.06));
    });
  });

  group(
    'NOTHING BUT THE SOUND CUES THE ANSWER (card 232, conflicts 1 and 5)',
    () {
      final gen = BrightDarkGenerator(random: math.Random(11));

      test('which column holds the bright chord is a coin', () {
        var left = 0;
        const n = 4000;
        for (var i = 0; i < n; i++) {
          final r = gen.round(BrightDarkTier.t1);
          if (r.slots.indexWhere((c) => c.quality == ChordQuality.bright) % 2 ==
              0) {
            left++;
          }
        }
        expect(left / n, closeTo(0.5, 0.04));
      });

      test('an instrument\'s colour says nothing about its quality', () {
        // counts[quality][variant]
        final counts = {
          for (final q in ChordQuality.values) q: List.filled(3, 0),
        };
        for (var i = 0; i < 6000; i++) {
          for (final c in gen.pair(BrightDarkTier.values[i % 4]).chords) {
            counts[c.quality]![c.variant]++;
          }
        }
        expect(counts[ChordQuality.bright]![1], 0, reason: 'centre look');
      for (final v in [0, 2]) {
          final b = counts[ChordQuality.bright]![v];
          final d = counts[ChordQuality.dark]![v];
          expect(b / (b + d), closeTo(0.5, 0.04), reason: 'variant $v');
        }
      });

      test('with two instruments, which one plays bright is a coin', () {
        final brightOn = <String, int>{}, seen = <String, int>{};
        for (var i = 0; i < 6000; i++) {
          final p = gen.pair(BrightDarkTier.t4);
          brightOn.update(
            p.bright.instrument.name,
            (x) => x + 1,
            ifAbsent: () => 1,
          );
          for (final c in p.chords) {
            seen.update(c.instrument.name, (x) => x + 1, ifAbsent: () => 1);
          }
        }
        for (final name in seen.keys) {
          expect(
            (brightOn[name] ?? 0) / seen[name]!,
            closeTo(0.5, 0.05),
            reason: name,
          );
        }
      });

      test('a round holds every pair, each once, in six slots at most', () {
        for (final count in [1, 2, 3]) {
          final r = gen.round(BrightDarkTier.t2, pairCount: count);
          expect(r.slots, hasLength(count * 2));
          expect(
            r.answers.where((q) => q == ChordQuality.bright),
            hasLength(count),
          );
        }
      });
    },
  );
}
