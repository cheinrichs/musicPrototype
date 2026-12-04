import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../high_low/models/high_low_instrument.dart';

/// The Matching Grove's tiers (MATCHING_GROVE_SPEC.md §13). Three notes at
/// every tier; the ladder describes how hard the DIFFERENT pairs are.
///
/// All six are built. T1 and T2 change the CONTOUR, by wide steps. T3–T6
/// keep the contour and change one interval, by the sizes in
/// [GroveGenerator.intervalChange] and [GroveGenerator.smallChange]:
/// ⚠️ STARTING VALUES for Cooper's ear (§13, "still to set"), like
/// [GroveGenerator.wideSteps]. The zigzag holds: odd tiers change the LAST
/// note, even tiers the MIDDLE one.
enum GroveTier {
  /// The CONTOUR changes, with wide intervals, at the LAST note.
  t1,

  /// The CONTOUR changes, with wide intervals, at the MIDDLE note.
  t2,

  /// The contour is KEPT; one interval differs, at the LAST note.
  t3,

  /// The contour is kept; one interval differs, at the MIDDLE note.
  t4,

  /// The contour is kept; a SMALL interval difference, at the LAST note.
  t5,

  /// The contour is kept; a small interval difference, at the MIDDLE note.
  t6;

  String get label => 'T${index + 1}';

  /// Whether the change falls on the middle note (else the last).
  bool get atMiddle => index.isOdd;

  /// Whether the change turns the contour (T1, T2) or keeps it.
  bool get turnsContour => index < 2;

  /// What the picker calls it.
  String get pickerLabel => switch (this) {
    GroveTier.t1 => 'T1: shape, last note',
    GroveTier.t2 => 'T2: shape, middle note',
    GroveTier.t3 => 'T3: leap, last note',
    GroveTier.t4 => 'T4: leap, middle note',
    GroveTier.t5 => 'T5: small, last note',
    GroveTier.t6 => 'T6: small, middle note',
  };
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

  /// Which card variant (0 or 1, the sheet's left or right card) every
  /// pair starts from: Decide's reference card, and the first card of both
  /// pairs at Observe and Explore (spec §8: it varies between trials).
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

  /// Observe and Explore: card [card] (0 left, 1 right) of stump [stump]'s
  /// pair. Both pairs start from [referenceVariant] (it varies between
  /// trials, spec §8): the identical pair is it twice, the different pair
  /// it and then the other variant.
  int pairVariant(int stump, int card) =>
      stump == sameStump || card == 0 ? referenceVariant : 1 - referenceVariant;

  /// Melody [side]'s card: EXACTLY the answering pair's card for that
  /// place (Cooper, 2026-12-04: "including their left-to-right ordering")
  /// — at Decide, the reference and the right candidate alike.
  int melodyVariant(int side) =>
      same || side == 0 ? referenceVariant : 1 - referenceVariant;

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

  /// The steps of a T3–T6 REFERENCE melody, in semitones: a whole tone to a
  /// fifth. ⚠️ A starting guess, like [wideSteps].
  static const intervalSteps = [2, 3, 4, 5, 6, 7];

  /// How far the changed note moves at T3 and T4, in semitones (a minor to
  /// a major third), keeping the contour. ⚠️ A STARTING VALUE for Cooper's
  /// ear.
  static const intervalChange = [3, 4];

  /// How far it moves at T5 and T6: a whole tone. ⚠️ A STARTING VALUE. A
  /// semitone is the obvious harder rung, left out until Cooper hears this:
  /// his "tricky" is the TOP of a children's ladder (T6), never the middle.
  static const smallChange = [2];

  /// The widest step a changed melody may take, in semitones, so a kept
  /// contour never becomes a leap no reference makes.
  static const maxChangedStep = 9;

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
    GroveTier.t3 || GroveTier.t5 => _keptContourPairs(
      notes,
      tier == GroveTier.t3 ? intervalChange : smallChange,
      middle: false,
    ),
    GroveTier.t4 || GroveTier.t6 => _keptContourPairs(
      notes,
      tier == GroveTier.t4 ? intervalChange : smallChange,
      middle: true,
    ),
  };

  /// T3–T6: the reference moves by two [intervalSteps]; the different
  /// melody moves ONE note (the last, or with [middle] the middle) by one of
  /// [changes] semitones, up or down, so that EVERY step keeps its
  /// direction: the contour is identical, only an interval differs. Moving
  /// the middle note changes both steps around it (it is one note that
  /// moved, §13 "where").
  static List<(List<int>, List<int>)> _keptContourPairs(
    Set<int> notes,
    List<int> changes, {
    required bool middle,
  }) {
    bool fine(int step, int sign) =>
        step.sign == sign && step.abs() <= maxChangedStep;
    final pairs = <(List<int>, List<int>)>[];
    for (final n0 in notes) {
      for (final s1 in [-1, 1]) {
        for (final w1 in intervalSteps) {
          final n1 = n0 + s1 * w1;
          if (!notes.contains(n1)) continue;
          for (final s2 in [-1, 1]) {
            for (final w2 in intervalSteps) {
              final n2 = n1 + s2 * w2;
              if (!notes.contains(n2)) continue;
              for (final d in changes) {
                for (final dir in [-1, 1]) {
                  if (middle) {
                    final moved = n1 + dir * d;
                    if (!notes.contains(moved)) continue;
                    if (!fine(moved - n0, s1) || !fine(n2 - moved, s2)) {
                      continue;
                    }
                    pairs.add(([n0, n1, n2], [n0, moved, n2]));
                  } else {
                    final moved = n2 + dir * d;
                    if (!notes.contains(moved)) continue;
                    if (!fine(moved - n1, s2)) continue;
                    pairs.add(([n0, n1, n2], [n0, n1, moved]));
                  }
                }
              }
            }
          }
        }
      }
    }
    return pairs;
  }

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
