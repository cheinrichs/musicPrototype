import 'dart:math' as math;
import 'dart:typed_data';

/// Bright & Dark's chord engine (card 232, conflict 1): three real note
/// samples mixed into ONE buffer, so a chord is a single sound file and
/// never three players started by a timer.
///
/// ⚠️ IN A MATCHED PAIR THE THIRD IS THE ONLY DIFFERENCE. If C major flams
/// and C minor does not, a child can sort by the flam without hearing
/// harmony. So, structurally:
///
/// - every note is placed by SAMPLE INDEX at the same frame;
/// - each note is aligned on its own measured ARRIVAL ([arrivalFrame]): the
///   first 10 ms block whose RMS reaches −6 dB of that note's own peak.
///   Not the Grove's −20 dB sample onset: measured on the real library
///   (tool/measure_chord_pairs.py, 2026-12-04) that left notes in one
///   chord arriving up to 20 ms apart even on guitar;
/// - one [ChordTemplate] for every chord: the same length, pre-roll and
///   fades;
/// - a pair is LEVEL-MATCHED ([renderChordPair]): the second chord is
///   scaled to the first's RMS, then ONE gain brings the louder peak under
///   [ChordTemplate.ceiling], applied to both, so three notes summed near
///   full scale never clip.
///
/// Only struck and plucked instruments pass that measurement; see
/// `brightDarkInstruments` for which, and the tool for why bowed and blown
/// ones are held back.
class ChordTemplate {
  final int sampleRate;

  /// How long every chord sounds, fades included.
  final Duration length;

  /// Kept before each note's arrival, the same for every note.
  final Duration preRoll;

  /// Over the pre-roll, so a note cut mid-swell starts without a click.
  final Duration fadeIn;

  /// At the end of every chord, so none ends in a click.
  final Duration fadeOut;

  /// The highest sample peak a rendered pair may reach (about −1 dBFS).
  final double ceiling;

  const ChordTemplate({
    this.sampleRate = 44100,
    required this.length,
    required this.preRoll,
    required this.fadeIn,
    required this.fadeOut,
    this.ceiling = 0.89,
  });

  /// The one template. Mirrored in tool/measure_chord_pairs.py: change
  /// both together, then rerun the tool.
  static const standard = ChordTemplate(
    length: Duration(milliseconds: 1400),
    preRoll: Duration(milliseconds: 30),
    fadeIn: Duration(milliseconds: 20),
    fadeOut: Duration(milliseconds: 150),
  );

  int _frames(Duration d) => (d.inMicroseconds * sampleRate) ~/ 1000000;

  int get frames => _frames(length);
  int get preRollFrames => _frames(preRoll);
  int get fadeInFrames => _frames(fadeIn);
  int get fadeOutFrames => _frames(fadeOut);
}

/// Where a note ARRIVES: the start of the first 10 ms block whose RMS
/// reaches −6 dB (half) of the loudest block's. 0 for silence.
int arrivalFrame(Float32List pcm, {int sampleRate = 44100}) {
  final block = sampleRate ~/ 100;
  final blocks = pcm.length ~/ block;
  if (blocks == 0) return 0;
  final rms = Float64List(blocks);
  var peak = 0.0;
  for (var b = 0; b < blocks; b++) {
    var sum = 0.0;
    for (var i = b * block; i < (b + 1) * block; i++) {
      sum += pcm[i] * pcm[i];
    }
    rms[b] = math.sqrt(sum / block);
    if (rms[b] > peak) peak = rms[b];
  }
  if (peak == 0) return 0;
  for (var b = 0; b < blocks; b++) {
    if (rms[b] >= peak * 0.5) return b * block;
  }
  return 0;
}

/// [notes] (each a whole decoded sample) summed into one chord by
/// [template], every note's arrival on the same frame. Unscaled: use
/// [renderChordPair] for anything a child hears.
Float32List renderChord(
  List<Float32List> notes, {
  ChordTemplate template = ChordTemplate.standard,
}) {
  final frames = template.frames;
  final out = Float32List(frames);
  final fadeIn = template.fadeInFrames;
  final fadeOut = template.fadeOutFrames;
  for (final pcm in notes) {
    // May be negative: a note that arrives sooner than the pre-roll is
    // padded with silence, NEVER shifted, or it would land early.
    final start =
        arrivalFrame(pcm, sampleRate: template.sampleRate) -
        template.preRollFrames;
    for (var k = 0; k < frames; k++) {
      final src = start + k;
      if (src < 0) continue;
      if (src >= pcm.length) break;
      var gain = 1.0;
      if (k < fadeIn) gain = k / fadeIn;
      if (k >= frames - fadeOut) gain = (frames - k) / fadeOut;
      out[k] += pcm[src] * gain;
    }
  }
  return out;
}

double _rms(Float32List x) {
  if (x.isEmpty) return 0;
  var sum = 0.0;
  for (final v in x) {
    sum += v * v;
  }
  return math.sqrt(sum / x.length);
}

double _peak(Float32List x) {
  var p = 0.0;
  for (final v in x) {
    final a = v.abs();
    if (a > p) p = a;
  }
  return p;
}

/// Two chords a child will compare, rendered together: [b] scaled to
/// [a]'s RMS, then both by ONE gain that keeps the louder peak under the
/// ceiling. Returns them in the order given.
(Float32List, Float32List) renderChordPair(
  List<Float32List> a,
  List<Float32List> b, {
  ChordTemplate template = ChordTemplate.standard,
}) {
  final ra = renderChord(a, template: template);
  final rb = renderChord(b, template: template);
  final rmsA = _rms(ra), rmsB = _rms(rb);
  if (rmsA > 0 && rmsB > 0) {
    final match = rmsA / rmsB;
    for (var i = 0; i < rb.length; i++) {
      rb[i] *= match;
    }
  }
  final peak = math.max(_peak(ra), _peak(rb));
  if (peak > template.ceiling) {
    final gain = template.ceiling / peak;
    for (var i = 0; i < ra.length; i++) {
      ra[i] *= gain;
      rb[i] *= gain;
    }
  }
  return (ra, rb);
}
