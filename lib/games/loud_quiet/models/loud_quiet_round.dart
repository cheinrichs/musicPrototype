import 'dart:math' as math;

import '../../high_low/models/high_low_instrument.dart';
import 'dynamic_ladder.dart';

/// One Loud or Quiet round (Trello card 162): two or three sounds that
/// differ only in how loud they are — the same note on the same
/// instrument, so loudness is the only difference (card 220). Loudness is a
/// playback level on the existing samples, not a recording.
///
/// Three sounds are three DISTINCT levels, and the child picks the loudest
/// or the quietest — the shape of High vs Low's three-note rounds, never
/// odd-one-out (that is same-versus-different, another game).
class LoudQuietRound {
  /// One instrument per side, left to right.
  final List<HighLowInstrument> instruments;

  /// Each side's intended level, in dB below full, BEFORE its instrument's
  /// trim: what the dial shows. The quietest is the ladder's quiet level
  /// (the floor plus any lift); see [DynamicLadder.levelsDbAt] for the rest.
  final List<double> levelsDb;

  /// The note every side plays. One pitch, so pitch never answers the
  /// question — a higher note sounds louder at the same level.
  final int midi;

  /// Which pole this round asks about: the loudest (Clef's) or the quietest
  /// (Piper's).
  final bool asksLoud;

  const LoudQuietRound.of({
    required this.instruments,
    required this.levelsDb,
    required this.midi,
    required this.asksLoud,
  }) : assert(instruments.length == levelsDb.length);

  /// A two-sound round.
  factory LoudQuietRound({
    required HighLowInstrument leftInstrument,
    required HighLowInstrument rightInstrument,
    required int midi,
    required int loudSide,
    required double loudDb,
    double quietDb = DynamicLadder.floorDb,
    required bool asksLoud,
  }) => LoudQuietRound.of(
    instruments: [leftInstrument, rightInstrument],
    levelsDb: [
      for (var side = 0; side < 2; side++) side == loudSide ? loudDb : quietDb,
    ],
    midi: midi,
    asksLoud: asksLoud,
  );

  /// How many sounds the round compares.
  int get sideCount => instruments.length;

  HighLowInstrument get leftInstrument => instruments.first;
  HighLowInstrument get rightInstrument => instruments[1];

  /// The loudest side and the quietest.
  int get loudSide => _extreme(loudest: true);
  int get quietSide => _extreme(loudest: false);

  int _extreme({required bool loudest}) {
    var best = 0;
    for (var side = 1; side < sideCount; side++) {
      final d = levelsDb[side] - levelsDb[best];
      if (loudest ? d > 0 : d < 0) best = side;
    }
    return best;
  }

  double get loudDb => levelsDb[loudSide];
  double get quietDb => levelsDb[quietSide];

  /// The gap between the TARGET and its NEAREST COMPETITOR, in dB — the one
  /// comparison picking the loudest (or quietest) turns on. For two sounds,
  /// simply loud minus quiet. (How far apart the non-targets are is
  /// irrelevant to it.)
  double get gapDb {
    final target = levelsDb[targetSide];
    var least = double.infinity;
    for (var side = 0; side < sideCount; side++) {
      if (side == targetSide) continue;
      least = math.min(least, (target - levelsDb[side]).abs());
    }
    return least;
  }

  /// [side]'s intended level in dB — what the needle shows.
  double levelDbOf(int side) => levelsDb[side];

  /// [side]'s intended level as a gain (1 at full).
  double gainOf(int side) => dbToGain(levelDbOf(side));

  /// The quiet side's intended gain.
  double get quietGain => dbToGain(quietDb);

  /// What [side] actually plays at, in dB: its instrument's
  /// [perceptualTrimDb] is its BASELINE, and the level goes on top of it
  /// (card 220: trims before the gap), so two instruments at the same
  /// intended level sound equally loud and the gap heard is the step's.
  double playbackDbOf(int side) =>
      (perceptualTrimDb[instrumentOf(side)] ?? 0) + levelDbOf(side);

  /// [playbackDbOf] as a playback gain.
  double playbackGainOf(int side) => dbToGain(playbackDbOf(side));

  /// Per-instrument trim in dB (Trello card 207), Loud or Quiet only — High
  /// vs Low shares the samples and its balance is right, so they are not
  /// re-exported. The samples sit at −18 LUFS, but LUFS is not perceived
  /// loudness: K-weighting misses sharpness, the harmonic density that makes
  /// a sound cut through. Cooper on build 90: "loud oboe sounds a little too
  /// loud, guitar and flute also just a touch too loud."
  ///
  /// ⚠️ Starting values, to be tuned by ear on a device speaker — Cooper is
  /// the measurement here, not a meter. Guitar's is smallest of the three:
  /// it is also the one whose energy a phone speaker reproduces least
  /// (≈76% above 200 Hz, tool/measure_speaker_audibility.py), so a hard cut
  /// would cost it most at the quiet end. The oboe (≈94%) can take more.
  static const Map<HighLowInstrument, double> perceptualTrimDb = {
    HighLowInstrument.oboe: -3.0,
    HighLowInstrument.flute: -1.5,
    HighLowInstrument.guitar: -1.0,
  };

  static double dbToGain(double db) => math.pow(10, db / 20).toDouble();

  /// The instruments Loud or Quiet may draw from: see
  /// [DynamicLadder.poolFor]. Which of them can play a given step is
  /// [DynamicLadder.eligibleAt].
  static List<HighLowInstrument> get pool => poolFor(2);

  static List<HighLowInstrument> poolFor(int count) =>
      DynamicLadder.poolFor(count);

  /// The side the round asks for: the loudest, or the quietest.
  int get targetSide => asksLoud ? loudSide : quietSide;

  HighLowInstrument instrumentOf(int side) => instruments[side];

  /// ⚠️ THE DIAL READS THE ROUND, NOT DECIBELS (Cooper, 2026-12-02,
  /// restoring card 208). Where the needle points for [side]: by its RANK in
  /// this round, never by its absolute level.
  ///
  /// - Two sounds: the quieter a short way ([quietPosition]), the louder ALL
  ///   THE WAY to the loud end. Medium is not a reading in a pair, whatever
  ///   the two actually play at.
  /// - Three sounds: quiet, [mediumPosition], loud — the first point at
  ///   which medium means anything.
  ///
  /// Cooper: "if the dial is only comparing 2 instruments we're comparing
  /// between quiet and loud and the dial should reflect that, regardless of
  /// if the instrument is actually playing medium loud at those games."
  /// Card 208 already said it: rest at zero below the quietest, "the
  /// shortest movement to reach quiet and the longest movement is for the
  /// loudest". An absolute-dB dial (scaled to T1's +4 dB) broke that once
  /// tiers reached the game (build 170): at T3 the loud one, 8 dB above the
  /// quiet, stopped mid-dial. Do NOT "fix" this back to absolute dB.
  ///
  /// WHY: the dial teaches the RELATIONSHIP, not sound pressure — a child
  /// has no reference for an absolute level, only "louder than that one".
  /// And it still tells the truth (card 212, control of error): the truth
  /// about the comparison this round makes. A child who picked the loud one
  /// rightly and watched the needle stop at medium was being muddled by the
  /// apparatus that exists to confirm them.
  double needlePositionOf(int side) {
    final louder = [
      for (var s = 0; s < sideCount; s++)
        if (levelsDb[s] > levelsDb[side]) s,
    ].length;
    if (louder == 0) return 1;
    if (louder == sideCount - 1) return quietPosition;
    return mediumPosition;
  }

  /// The quiet sound's needle position: a short way up from rest, mid-quiet
  /// zone (−65°; the face's zone boundaries are at about ±30°).
  static const double quietPosition = 20 / 140;

  /// The middle sound's, in a three-sound round: mid-scale (0°).
  static const double mediumPosition = 85 / 140;

  /// A round at [step] of [ladder], asking about the loud pole if
  /// [asksLoud]: as many sounds as the step compares, the target the step's
  /// PLAYED gap from its nearest competitor (compressed where the span won't
  /// hold it — see [DynamicLadder.levelsDbAt]), the levels shuffled across
  /// the sides so position never answers it.
  factory LoudQuietRound.generate({
    required DynamicLadder ladder,
    required int step,
    required bool asksLoud,
    required math.Random random,
  }) {
    final count = ladder.instrumentCountAt(step);
    // Only instruments with the room for this step's loud level — the
    // mirror of High vs Low's range rule (see DynamicLadder.hasRoomFor).
    final pool = ladder.eligibleAt(step);
    final instrument = pool[random.nextInt(pool.length)];
    final notes = instrument.availableMidis;
    final midi = notes[notes.length ~/ 2];
    final levels = ladder.levelsDbAt(step, asksLoud: asksLoud)..shuffle(random);
    return LoudQuietRound.of(
      instruments: List.filled(count, instrument),
      levelsDb: levels,
      midi: midi,
      asksLoud: asksLoud,
    );
  }
}
