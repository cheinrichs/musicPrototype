import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/games/matching_grove/audio/melody_renderer.dart';
import 'package:ear_trainer/games/matching_grove/models/grove_round.dart';
import 'package:flutter_test/flutter_test.dart';

/// A stand-in note sample: [lead] frames of near-silence, then a decaying
/// tone at [peak]. Test data only — the app renders its real samples.
Float32List _note({required int lead, double peak = 0.8, int freq = 440}) {
  const sr = 44100;
  final pcm = Float32List(lead + sr);
  for (var i = 0; i < lead; i++) {
    pcm[i] = 0.001 * math.sin(i.toDouble());
  }
  for (var i = 0; i < sr; i++) {
    pcm[lead + i] =
        peak * math.exp(-i / 9000) * math.sin(2 * math.pi * freq * i / sr);
  }
  return pcm;
}

/// Where each note's sound starts in a rendered melody, measured the same
/// way as a sample's onset, within each note's own slot.
List<int> _measuredOnsets(Float32List out, MelodyTemplate t, int notes) => [
  for (var i = 0; i < notes; i++)
    i * t.spacingFrames +
        onsetFrame(
          Float32List.sublistView(
            out,
            i * t.spacingFrames,
            i * t.spacingFrames + t.noteFrames,
          ),
        ),
];

double _peak(Float32List x, [int from = 0, int? to]) {
  var p = 0.0;
  for (var i = from; i < (to ?? x.length); i++) {
    p = math.max(p, x[i].abs());
  }
  return p;
}

void main() {
  const t = MelodyTemplate.standard;

  group('IDENTICAL TIMING IS STRUCTURAL (§13, guard 2)', () {
    test('every note lands on the template\'s beat, aligned on its OWN '
        'measured onset, however late each sample starts', () {
      // Lead-ins as uneven as the flute's real ones (up to 81 ms apart).
      final notes = [
        _note(lead: 120),
        _note(lead: 3700, freq: 523),
        _note(lead: 900, freq: 659),
      ];
      final out = renderMelody(notes);
      final onsets = _measuredOnsets(out, t, 3);
      for (var i = 0; i < 3; i++) {
        expect(onsets[i], closeTo(t.onsetAt(i), 2), reason: 'note $i');
      }
    });

    test('two melodies of different pitches and lead-ins are the SAME '
        'LENGTH, with their onsets at the SAME frames', () {
      final a = renderMelody([
        _note(lead: 50),
        _note(lead: 2000, freq: 600),
        _note(lead: 10, freq: 330),
      ]);
      final b = renderMelody([
        _note(lead: 3000, freq: 700),
        _note(lead: 400, freq: 250),
        _note(lead: 1200, freq: 900),
      ]);
      expect(a.length, b.length);
      expect(a.length, t.framesFor(3));
      final oa = _measuredOnsets(a, t, 3), ob = _measuredOnsets(b, t, 3);
      for (var i = 0; i < 3; i++) {
        expect((oa[i] - ob[i]).abs(), lessThanOrEqualTo(2), reason: 'note $i');
      }
    });

    test('NO GAIN per melody: each note keeps its own sample level', () {
      final notes = [
        _note(lead: 0, peak: 0.5),
        _note(lead: 700, peak: 0.25),
        _note(lead: 100, peak: 0.9),
      ];
      final out = renderMelody(notes);
      for (var i = 0; i < 3; i++) {
        final from = i * t.spacingFrames;
        expect(
          _peak(out, from, from + t.noteFrames),
          closeTo(_peak(notes[i]), 1e-6),
          reason: 'note $i',
        );
      }
    });

    test('every note is the same length and fades to silence before the '
        'next — no note runs into another', () {
      expect(t.spacing, greaterThan(t.noteLength));
      final out = renderMelody([
        _note(lead: 0),
        _note(lead: 0),
        _note(lead: 0),
      ]);
      for (var i = 0; i < 3; i++) {
        final end = i * t.spacingFrames + t.noteFrames;
        expect(out[end - 1].abs(), lessThan(0.01), reason: 'faded, note $i');
        if (i < 2) {
          expect(
            _peak(out, end, (i + 1) * t.spacingFrames),
            0,
            reason: 'silent gap after note $i',
          );
        }
      }
    });

    test('a WAV of the melody holds exactly its frames', () {
      final out = renderMelody([_note(lead: 0), _note(lead: 0)]);
      final wav = wavBytes(out);
      expect(wav.length, 44 + out.length * 2);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    });
  });

  group('the T1 trials', () {
    test(
      'HALF ARE GENUINELY IDENTICAL, in a shuffled order (§13, guard 1)',
      () {
        final orders = <String>{};
        for (var seed = 0; seed < 40; seed++) {
          final set = GroveGenerator(random: math.Random(seed)).set(6);
          expect(set.where((r) => r.same), hasLength(3), reason: 'seed $seed');
          orders.add(set.map((r) => r.same ? 'S' : 'D').join());
        }
        expect(orders.length, greaterThan(5), reason: 'not one fixed order');
      },
    );

    test('a T1 "different" pair turns its CONTOUR at the LAST note, by wide '
        'steps, and keeps the first two notes', () {
      final g = GroveGenerator(random: math.Random(3));
      for (var n = 0; n < 300; n++) {
        for (final r in g.set(2)) {
          expect(r.melodyA, hasLength(groveMelodyLength));
          if (r.same) continue;
          expect(r.melodyA.take(2), r.melodyB.take(2));
          expect(contourOf(r.melodyA).first, contourOf(r.melodyB).first);
          expect(contourOf(r.melodyA).last, -contourOf(r.melodyB).last);
          for (final m in [r.melodyA, r.melodyB]) {
            for (var i = 1; i < 3; i++) {
              expect(
                GroveGenerator.wideSteps,
                contains((m[i] - m[i - 1]).abs()),
              );
            }
          }
        }
      }
    });

    test('a T2 "different" pair keeps its FIRST and LAST notes and moves '
        'the MIDDLE one, turning the contour; every step wide', () {
      final g = GroveGenerator(random: math.Random(4));
      var differents = 0;
      for (var n = 0; n < 300; n++) {
        for (final r in g.set(2, tier: GroveTier.t2)) {
          for (final m in [...r.melodyA, ...r.melodyB]) {
            expect(r.instrument.availableMidis, contains(m));
          }
          if (r.same) continue;
          differents++;
          expect(r.melodyA.first, r.melodyB.first);
          expect(r.melodyA.last, r.melodyB.last);
          expect(r.melodyA[1], isNot(r.melodyB[1]));
          expect(contourOf(r.melodyA).first, -contourOf(r.melodyB).first);
          for (final m in [r.melodyA, r.melodyB]) {
            for (var i = 1; i < 3; i++) {
              expect(
                GroveGenerator.wideSteps,
                contains((m[i] - m[i - 1]).abs()),
              );
            }
          }
        }
      }
      expect(differents, greaterThan(200));
      // ignore: avoid_print
      print(
        'T2 instruments: '
        '${GroveGenerator.eligibleFor(GroveTier.t2).map((i) => i.name).join(', ')}',
      );
    });

    for (final tier in [
      GroveTier.t3,
      GroveTier.t4,
      GroveTier.t5,
      GroveTier.t6,
    ]) {
      test('a ${tier.label} "different" pair KEEPS THE CONTOUR and moves '
          'only the ${tier.atMiddle ? 'middle' : 'last'} note, by '
          '${tier.index < 4 ? 'an interval change' : 'a small change'}', () {
        final changes = tier.index < 4
            ? GroveGenerator.intervalChange
            : GroveGenerator.smallChange;
        final moved = tier.atMiddle ? 1 : 2;
        final g = GroveGenerator(random: math.Random(tier.index));
        var differents = 0;
        for (var n = 0; n < 300; n++) {
          for (final r in g.set(2, tier: tier)) {
            for (final m in [...r.melodyA, ...r.melodyB]) {
              expect(GroveGenerator.notesFor(r.instrument), contains(m));
            }
            if (r.same) continue;
            differents++;
            expect(contourOf(r.melodyA), contourOf(r.melodyB));
            expect(contourOf(r.melodyA), isNot(contains(0)));
            for (var i = 0; i < 3; i++) {
              if (i == moved) {
                expect(changes, contains((r.melodyA[i] - r.melodyB[i]).abs()));
              } else {
                expect(r.melodyA[i], r.melodyB[i]);
              }
            }
            for (final m in [r.melodyA, r.melodyB]) {
              for (var i = 1; i < 3; i++) {
                expect(
                  (m[i] - m[i - 1]).abs(),
                  lessThanOrEqualTo(GroveGenerator.maxChangedStep),
                );
              }
            }
          }
        }
        expect(differents, greaterThan(200));
        final eligible = GroveGenerator.eligibleFor(tier);
        expect(eligible.length, greaterThanOrEqualTo(8));
        // ignore: avoid_print
        print('${tier.label} instruments: ${eligible.length}');
      });
    }

    test('every note is one the instrument really has — and never the '
        'xylophone\'s quieter low end', () {
      final g = GroveGenerator(random: math.Random(9));
      for (var n = 0; n < 300; n++) {
        for (final r in g.set(2)) {
          for (final m in [...r.melodyA, ...r.melodyB]) {
            expect(r.instrument.availableMidis, contains(m));
            if (r.instrument == HighLowInstrument.xylophone) {
              expect(m, greaterThanOrEqualTo(71));
            }
          }
        }
      }
    });

    test('which melody carries the change, where the identical pair sits, '
        'the reference card and the twin candidate all vary', () {
      final g = GroveGenerator(random: math.Random(5));
      final rounds = [for (var n = 0; n < 100; n++) ...g.set(2)];
      final different = rounds.where((r) => !r.same);
      expect(different.map((r) => r.melodyA.last == r.melodyB.last).toSet(), {
        false,
      });
      expect(rounds.map((r) => r.sameStump).toSet(), {0, 1});
      expect(rounds.map((r) => r.referenceVariant).toSet(), {0, 1});
      expect(rounds.map((r) => r.twinCandidate).toSet(), {0, 1});
      expect(rounds.map((r) => r.instrument).toSet().length, greaterThan(5));
    });

    test('the answers follow the melodies, never a fixed side', () {
      const same = GroveRound(
        instrument: HighLowInstrument.piano,
        melodyA: [60, 65, 70],
        melodyB: [60, 65, 70],
        sameStump: 1,
        referenceVariant: 0,
        twinCandidate: 0,
      );
      const diff = GroveRound(
        instrument: HighLowInstrument.piano,
        melodyA: [60, 65, 70],
        melodyB: [60, 65, 60],
        sameStump: 1,
        referenceVariant: 1,
        twinCandidate: 0,
      );
      expect(same.answerStump, 1);
      expect(diff.answerStump, 0);
      expect(same.answerCandidate, 0);
      expect(diff.answerCandidate, 1);
      expect(diff.candidateVariant(0), 1, reason: 'the twin of reference 1');
      expect(diff.candidateVariant(1), 0);
    });

    test('T1 can be played on most card instruments; the tuba is never '
        'one', () {
      final eligible = GroveGenerator.eligibleFor(GroveTier.t1);
      expect(eligible, isNot(contains(HighLowInstrument.tuba)));
      // ignore: avoid_print
      print('T1 instruments: ${eligible.map((i) => i.name).join(', ')}');
      expect(eligible.length, greaterThanOrEqualTo(8));
    });
  });
}
