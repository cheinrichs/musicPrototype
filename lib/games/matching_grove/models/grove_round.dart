import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../high_low/models/high_low_instrument.dart';

/// The Matching Grove's tiers (MATCHING_GROVE_SPEC.md §13). Three notes at
/// every tier; the ladder describes how hard the DIFFERENT pairs are.
///
/// T1 and T2 are built: both change the CONTOUR, by wide steps, which
/// needs nothing more from Cooper. T3–T6 change one interval and wait on
/// his interval sizes (§13, "still to set").
enum GroveTier {
  /// The CONTOUR changes, with wide intervals, at the LAST note.
  t1,

  /// The CONTOUR changes, with wide intervals, at the MIDDLE note.
  t2;

  String get label => 'T${index + 1}';
}

/// Notes per melody, at every tier (§13: "3 notes is the amount to keep").
const int groveMelodyLength = 3;

/// One Grove trial: two melodies on ONE instrument (§13, "not a Grove tier":
/// the cross-instrument version is card 235, a separate game), and where its
/// cards go.
@immutable
class GroveRound {
  /// The instrument both melodies play on — and the one the cards show
  /// (spec §4: one instrument type across a trial's cards).
  final HighLowInstrument instrument;

  /// Melody A (the left grove) and melody B (the right), as MIDI notes.
  final List<int> melodyA;
  final List<int> melodyB;

  /// Observe and Explore: which stump (0 left, 1 right) holds the IDENTICAL
  /// pair of cards. The other holds the different pair. Random, and never
  /// tied to a character (spec §3).
  final int sameStump;

  /// Decide: which card variant (0 or 1, the sheet's left or right card) is
  /// the reference on the pedestal (spec §8: it varies between trials).
  final int referenceVariant;

  /// Decide: which lower stump (0 left, 1 right) holds the candidate that is
  /// the reference's twin. The other holds the other variant.
  final int twinCandidate;

  const GroveRound({
    required this.instrument,
    required this.melodyA,
    required this.melodyB,
    required this.sameStump,
    required this.referenceVariant,
    required this.twinCandidate,
  });

  /// Whether the two melodies are the same.
  bool get same => listEquals(melodyA, melodyB);

  /// Explore's answer: the stump whose pair shows what was heard.
  int get answerStump => same ? sameStump : 1 - sameStump;

  /// Decide's answer: the lower stump whose card completes the pair as
  /// heard — the twin when the melodies matched, the other when not.
  int get answerCandidate => same ? twinCandidate : 1 - twinCandidate;

  /// The card variant on lower stump [side] at Decide.
  int candidateVariant(int side) =>
      side == twinCandidate ? referenceVariant : 1 - referenceVariant;
}

/// Each step of a melody, up (+1) or down (−1): its contour.
List<int> contourOf(List<int> melody) => [
  for (var i = 1; i < melody.length; i++) (melody[i] - melody[i - 1]).sign,
];

/// Builds Grove trials. HALF ARE GENUINELY IDENTICAL (§13, guard 1): a set's
/// same/different order is a shuffled half-and-half, so neither the answer
/// nor the order can be learned without listening.
class GroveGenerator {
  GroveGenerator({math.Random? random}) : _random = random ?? math.Random();

  final math.Random _random;

  /// "Wide" intervals for T1, in semitones. ⚠️ A STARTING GUESS for Cooper's
  /// ear (§13, "still to set"): from a major third to a fifth.
  static const wideSteps = [4, 5, 6, 7];

  /// The instruments with a card sheet the Grove can show. Not the tuba
  /// (four usable notes: no room for a three-note melody), and not the
  /// drums (unpitched; their place is undecided).
  static const cardInstruments = [
    HighLowInstrument.bells,
    HighLowInstrument.cello,
    HighLowInstrument.electricGuitar,
    HighLowInstrument.flute,
    HighLowInstrument.guitar,
    HighLowInstrument.oboe,
    HighLowInstrument.piano,
    HighLowInstrument.trumpet,
    HighLowInstrument.violin,
    HighLowInstrument.xylophone,
  ];

  /// The notes the Grove may use on [instrument]. ⚠️ The xylophone's lowest
  /// notes (F4–A♯4) measure 5–12 dB quieter than the rest of the library,
  /// and peak-limited, so they cannot be raised (2026-11-29). A changed note
  /// that is also a quieter one would let a child hear LOUDNESS instead of
  /// pitch, so they are left out here.
  static List<int> notesFor(HighLowInstrument instrument) => [
    for (final m in instrument.availableMidis)
      if (instrument != HighLowInstrument.xylophone || m >= 71) m,
  ];

  /// The instruments that can build [tier]'s pairs. An instrument that
  /// cannot is left out of the tier, never given a degraded pair (§13).
  static List<HighLowInstrument> eligibleFor(GroveTier tier) => [
    for (final i in cardInstruments)
      if (differentPairs(tier, notesFor(i).toSet()).isNotEmpty) i,
  ];

  /// Every (reference, different) pair [notes] allows at [tier].
  static List<(List<int>, List<int>)> differentPairs(
    GroveTier tier,
    Set<int> notes,
  ) => switch (tier) {
    GroveTier.t1 => _lastNotePairs(notes),
    GroveTier.t2 => _middleNotePairs(notes),
  };

  /// T2: the reference moves by two wide steps; the different melody keeps
  /// its FIRST and LAST notes and moves its middle note to the other side of
  /// the first, so the first step turns the other way. Every step of both
  /// melodies is wide.
  static List<(List<int>, List<int>)> _middleNotePairs(Set<int> notes) {
    final pairs = <(List<int>, List<int>)>[];
    for (final n0 in notes) {
      for (final s1 in [-1, 1]) {
        for (final w1 in wideSteps) {
          final n1 = n0 + s1 * w1;
          if (!notes.contains(n1)) continue;
          for (final s2 in [-1, 1]) {
            for (final w2 in wideSteps) {
              final n2 = n1 + s2 * w2;
              if (!notes.contains(n2)) continue;
              for (final w3 in wideSteps) {
                final moved = n0 - s1 * w3;
                if (!notes.contains(moved)) continue;
                if (!wideSteps.contains((n2 - moved).abs())) continue;
                pairs.add(([n0, n1, n2], [n0, moved, n2]));
              }
            }
          }
        }
      }
    }
    return pairs;
  }

  /// T1: the reference moves by two wide steps; the different melody keeps
  /// its first two notes and turns its last step the other way, by a wide
  /// step.
  static List<(List<int>, List<int>)> _lastNotePairs(Set<int> notes) {
    final pairs = <(List<int>, List<int>)>[];
    for (final n0 in notes) {
      for (final s1 in [-1, 1]) {
        for (final w1 in wideSteps) {
          final n1 = n0 + s1 * w1;
          if (!notes.contains(n1)) continue;
          for (final s2 in [-1, 1]) {
            for (final w2 in wideSteps) {
              final n2 = n1 + s2 * w2;
              if (!notes.contains(n2)) continue;
              for (final w3 in wideSteps) {
                final turned = n1 - s2 * w3;
                if (!notes.contains(turned)) continue;
                pairs.add(([n0, n1, n2], [n0, n1, turned]));
              }
            }
          }
        }
      }
    }
    return pairs;
  }

  /// A set of [count] trials at [tier].
  List<GroveRound> set(int count, {GroveTier tier = GroveTier.t1}) {
    final sames = [for (var i = 0; i < count; i++) i < (count + 1) ~/ 2]
      ..shuffle(_random);
    final instruments = eligibleFor(tier);
    return [
      for (final same in sames)
        _round(instruments[_random.nextInt(instruments.length)], same, tier),
    ];
  }

  GroveRound _round(HighLowInstrument instrument, bool same, GroveTier tier) {
    final pairs = differentPairs(tier, notesFor(instrument).toSet());
    final (reference, different) = pairs[_random.nextInt(pairs.length)];
    // Which melody is heard first is random too, so the changed one is not
    // always second. A "same" trial is the reference twice, so same and
    // different melodies come from one pool and cannot be told apart by
    // range.
    final changedFirst = _random.nextBool();
    final a = same || !changedFirst ? reference : different;
    final b = same ? reference : (changedFirst ? reference : different);
    return GroveRound(
      instrument: instrument,
      melodyA: List.unmodifiable(a),
      melodyB: List.unmodifiable(b),
      sameStump: _random.nextInt(2),
      referenceVariant: _random.nextInt(2),
      twinCandidate: _random.nextInt(2),
    );
  }
}
