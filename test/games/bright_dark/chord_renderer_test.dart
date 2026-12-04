import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ear_trainer/games/bright_dark/audio/chord_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

const _sr = 44100;

/// A stand-in note: [lead] frames of near-silence, an attack of [attack]
/// frames, then a decaying tone at [peak]. Test data only.
Float32List _note({
  required int lead,
  int attack = 40,
  double peak = 0.8,
  double freq = 440,
}) {
  final pcm = Float32List(lead + _sr * 2);
  for (var i = 0; i < lead; i++) {
    pcm[i] = 0.0005 * math.sin(i.toDouble());
  }
  for (var i = 0; i < _sr * 2; i++) {
    final env = i < attack ? i / attack : math.exp(-(i - attack) / 30000);
    pcm[lead + i] = peak * env * math.sin(2 * math.pi * freq * i / _sr);
  }
  return pcm;
}

/// Each note rendered alone through the same template: where it arrives
/// in the chord.
int _arrivalInChord(Float32List note) => arrivalFrame(renderChord([note]));

double _rms(Float32List x) {
  var s = 0.0;
  for (final v in x) {
    s += v * v;
  }
  return math.sqrt(s / x.length);
}

double _peak(Float32List x) => x.fold(0.0, (p, v) => math.max(p, v.abs()));

void main() {
  const t = ChordTemplate.standard;
  // 10 ms: the arrival measure's own block.
  const block = _sr ~/ 100;

  group('IDENTICAL TIMING IS STRUCTURAL (card 232, conflict 1)', () {
    test('every note of a chord arrives on the same frame, however late '
        'each sample starts', () {
      // Lead-ins as uneven as the library's worst (flute, 81 ms apart).
      final notes = [
        _note(lead: 100, freq: 262),
        _note(lead: 3600, freq: 330),
        _note(lead: 900, freq: 392),
      ];
      final arrivals = [for (final n in notes) _arrivalInChord(n)];
      for (final a in arrivals) {
        expect(a, closeTo(arrivals.first, block));
        expect(a, closeTo(t.preRollFrames, block));
      }
    });

    test('a pair whose thirds start at different moments still lines both '
        'thirds up with the shared root and fifth', () {
      final root = _note(lead: 200, freq: 262);
      final fifth = _note(lead: 1500, freq: 392);
      final major3 = _note(lead: 3000, freq: 330);
      final minor3 = _note(lead: 50, freq: 311);
      expect(_arrivalInChord(major3), closeTo(_arrivalInChord(minor3), block));
      expect(_arrivalInChord(major3), closeTo(_arrivalInChord(root), block));
      expect(_arrivalInChord(minor3), closeTo(_arrivalInChord(fifth), block));
    });

    test('every chord is the template\'s length, whatever its notes', () {
      final a = renderChord([_note(lead: 10), _note(lead: 4000)]);
      final b = renderChord([_note(lead: 700, freq: 300)]);
      expect(a.length, t.frames);
      expect(b.length, t.frames);
    });

    test('a note that arrives sooner than the pre-roll is padded, never '
        'pulled early', () {
      final out = renderChord([_note(lead: 0, attack: 1)]);
      expect(arrivalFrame(out), closeTo(t.preRollFrames, block));
    });
  });

  group('LEVEL IS IDENTICAL ACROSS A PAIR, AND NOTHING CLIPS', () {
    test('the two chords of a pair come out at the same RMS', () {
      final (a, b) = renderChordPair(
        [_note(lead: 0, peak: 0.9), _note(lead: 0, freq: 330, peak: 0.9)],
        [_note(lead: 0, peak: 0.3), _note(lead: 0, freq: 311, peak: 0.3)],
      );
      expect(_rms(a), closeTo(_rms(b), _rms(a) * 0.001));
    });

    test('three loud notes summed stay under the ceiling, and one gain '
        'serves both chords', () {
      final loud = [
        _note(lead: 0, peak: 0.95, freq: 262),
        _note(lead: 0, peak: 0.95, freq: 330),
        _note(lead: 0, peak: 0.95, freq: 392),
      ];
      final loudMinor = [
        loud[0],
        _note(lead: 0, peak: 0.95, freq: 311),
        loud[2],
      ];
      final (a, b) = renderChordPair(loud, loudMinor);
      expect(_peak(a), lessThanOrEqualTo(t.ceiling + 1e-6));
      expect(_peak(b), lessThanOrEqualTo(t.ceiling + 1e-6));
      expect(math.max(_peak(a), _peak(b)), closeTo(t.ceiling, 1e-3));
      expect(_rms(a), closeTo(_rms(b), _rms(a) * 0.001));
    });

    test('a quiet pair is not boosted', () {
      final (a, _) = renderChordPair(
        [_note(lead: 0, peak: 0.1)],
        [_note(lead: 0, peak: 0.1, freq: 311)],
      );
      expect(_peak(a), lessThan(0.2));
    });
  });
}
