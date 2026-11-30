import 'dart:typed_data';

/// The Matching Grove's melody engine (MATCHING_GROVE_SPEC.md §13, guard 2):
/// three real note samples mixed into ONE buffer at fixed sample positions.
///
/// ⚠️ IDENTICAL TIMING IS STRUCTURAL HERE, NOT REMEMBERED. If one melody of a
/// pair has even slightly different rhythm, a child can answer without
/// hearing a single pitch. So:
///
/// - there is ONE template ([MelodyTemplate.standard]) and no other: every
///   melody at every tier has the same note length, spacing and fade;
/// - each note is placed by SAMPLE INDEX, never by an app timer (the old
///   prototype's `Future.delayed` jitter alone can make two identical
///   melodies sound different);
/// - each note is aligned on its own MEASURED ONSET ([onsetFrame]), not its
///   file start — where the sound starts varies across one instrument's
///   samples by up to 81 ms on the flute (card 232);
/// - no gain is applied: every note keeps the sample library's normalised
///   level, so a melody's level is never set per melody;
/// - a "same" pair is literally ONE rendered buffer played twice (see
///   `MelodyPair`).
///
/// Mixing real samples, never pitch-shifted, is not generated audio: it is
/// the app's own notes, played in sequence (Cooper's approach, tried in
/// `audio_review/melody_test/`).
class MelodyTemplate {
  /// Frames per second. Every note sample is 44.1 kHz mono.
  final int sampleRate;

  /// How long each note sounds, from its onset, before it is faded out.
  final Duration noteLength;

  /// Onset to onset — the beat. Longer than [noteLength], so no two notes
  /// overlap.
  final Duration spacing;

  /// The fade at the end of every note, so none ends in a click.
  final Duration fadeOut;

  /// Kept before each measured onset, so the attack's very start is not
  /// shaved off. The same for every note, so it shifts nothing relative.
  final Duration preRoll;

  const MelodyTemplate({
    this.sampleRate = 44100,
    required this.noteLength,
    required this.spacing,
    required this.fadeOut,
    required this.preRoll,
  });

  /// The one template. Spacing as Cooper's prototype (onsets about 450 ms
  /// apart); the rest a guess for his ear (§13: "note length, spacing and
  /// tempo: one template, the same at every tier").
  static const standard = MelodyTemplate(
    noteLength: Duration(milliseconds: 420),
    spacing: Duration(milliseconds: 460),
    fadeOut: Duration(milliseconds: 60),
    preRoll: Duration(milliseconds: 5),
  );

  int _frames(Duration d) => (d.inMicroseconds * sampleRate) ~/ 1000000;

  int get noteFrames => _frames(noteLength);
  int get spacingFrames => _frames(spacing);
  int get fadeFrames => _frames(fadeOut);
  int get preRollFrames => _frames(preRoll);

  /// The frame where note [index]'s onset lands in a rendered melody.
  int onsetAt(int index) => index * spacingFrames + preRollFrames;

  /// A melody of [notes] notes, in frames — the same for every melody of
  /// that length, whatever its pitches.
  int framesFor(int notes) => (notes - 1) * spacingFrames + noteFrames;

  /// The same, as time.
  Duration lengthOf(int notes) =>
      Duration(microseconds: framesFor(notes) * 1000000 ~/ sampleRate);
}

/// Where a note sample's sound starts: the first frame at or above a tenth
/// (−20 dB) of its own peak. 0 for silence.
int onsetFrame(Float32List pcm) {
  var peak = 0.0;
  for (final x in pcm) {
    final a = x.abs();
    if (a > peak) peak = a;
  }
  if (peak == 0) return 0;
  final threshold = peak * 0.1;
  for (var i = 0; i < pcm.length; i++) {
    if (pcm[i].abs() >= threshold) return i;
  }
  return 0;
}

/// Renders [notes] (each a whole decoded sample) to one buffer by
/// [template]: note i's onset at exactly [MelodyTemplate.onsetAt]`(i)`,
/// every note the same length with the same fade, at its own level.
Float32List renderMelody(
  List<Float32List> notes, {
  MelodyTemplate template = MelodyTemplate.standard,
}) {
  final out = Float32List(template.framesFor(notes.length));
  final length = template.noteFrames;
  final fade = template.fadeFrames;
  for (var i = 0; i < notes.length; i++) {
    final pcm = notes[i];
    // May be negative: a sample whose sound starts sooner than the pre-roll
    // is padded with silence, NEVER shifted, or its onset would land early.
    final start = onsetFrame(pcm) - template.preRollFrames;
    final at = i * template.spacingFrames;
    for (var k = 0; k < length; k++) {
      final src = start + k;
      if (src < 0) continue;
      if (src >= pcm.length) break;
      final gain = k >= length - fade ? (length - k) / fade : 1.0;
      out[at + k] += pcm[src] * gain;
    }
  }
  return out;
}

/// [pcm] as a 16-bit mono WAV file in memory, for the audio engine to load.
Uint8List wavBytes(Float32List pcm, {int sampleRate = 44100}) {
  final data = pcm.length * 2;
  final bytes = ByteData(44 + data);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bytes.setUint32(4, 36 + data, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  bytes.setUint32(40, data, Endian.little);
  for (var i = 0; i < pcm.length; i++) {
    final v = (pcm[i].clamp(-1.0, 1.0) * 32767).round();
    bytes.setInt16(44 + i * 2, v, Endian.little);
  }
  return bytes.buffer.asUint8List();
}
