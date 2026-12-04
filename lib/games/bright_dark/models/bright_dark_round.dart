import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../high_low/models/high_low_instrument.dart';

/// A chord's quality. Only these two, root position, three notes: no
/// sevenths, suspended, diminished, augmented or power chords (card 232),
/// because they carry ambiguous or different qualities.
enum ChordQuality {
  /// Major: root, major third, fifth.
  bright([0, 4, 7]),

  /// Minor: root, minor third, fifth.
  dark([0, 3, 7]);

  const ChordQuality(this.intervals);

  /// Semitones above the root, root position.
  final List<int> intervals;

  List<int> midisOn(int root) => [for (final i in intervals) root + i];
}

/// The instruments Bright & Dark deals. ⚠️ ONLY THE ONES WHOSE CHORDS PASS
/// tool/measure_chord_pairs.py: struck and plucked notes arrive together
/// (≤ 16 ms across a chord, ≤ 10 ms between a pair's thirds). Bowed and
/// blown notes swell, each at its own rate, and measured up to 440 ms apart
/// (2026-12-04) — a flam a child could sort by. Bells are out for their
/// inharmonic partials, tuba and drums because they cannot play a triad,
/// electric guitar because it is sampled in minor thirds only.
const List<HighLowInstrument> brightDarkInstruments = [
  HighLowInstrument.piano,
  HighLowInstrument.guitar,
  HighLowInstrument.xylophone,
];

/// The LISTENING ladder (card 232, comment of 2026-11-29, which replaces the
/// handoff's section 9). How many pairs are on screen is a separate axis,
/// set by agency, never by tier.
///
/// Inversions are deliberately absent: a first-inversion major triad puts a
/// minor third at the bottom and muddies the very cue being taught. The
/// single chord judged alone (the hardest rung) waits until children have
/// played these.
enum BrightDarkTier {
  /// One instrument, one root: only the third moves.
  t1,

  /// Two instruments, one root: quality apart from timbre.
  t2,

  /// One instrument, two roots: quality apart from pitch height.
  t3,

  /// Two instruments, two roots.
  t4;

  String get label => 'T${index + 1}';

  bool get sameInstrument => this == t1 || this == t3;
  bool get sameRoot => this == t1 || this == t2;

  String get pickerLabel => switch (this) {
    BrightDarkTier.t1 => 'T1: one instrument, one root',
    BrightDarkTier.t2 => 'T2: two instruments, one root',
    BrightDarkTier.t3 => 'T3: one instrument, two roots',
    BrightDarkTier.t4 => 'T4: two instruments, two roots',
  };
}

/// One instrument in the portal and the chord it plays.
@immutable
class BrightDarkChord {
  final HighLowInstrument instrument;
  final int root;
  final ChordQuality quality;

  /// Which of the instrument's sheet looks it wears: 0 or 2, the outer
  /// two. Drawn independently of [quality] (card 232: colour NEVER cues
  /// quality).
  final int variant;

  const BrightDarkChord({
    required this.instrument,
    required this.root,
    required this.quality,
    required this.variant,
  });

  List<int> get midis => quality.midisOn(root);

  @override
  String toString() => '${instrument.name}/${quality.name}@$root v$variant';
}

/// A matched pair: one bright chord and one dark, rendered together.
@immutable
class BrightDarkPair {
  final BrightDarkChord bright;
  final BrightDarkChord dark;
  const BrightDarkPair(this.bright, this.dark);

  List<BrightDarkChord> get chords => [bright, dark];
}

/// One round: [pairs] matched pairs, and where each chord sits in the
/// portal's two columns by three rows.
@immutable
class BrightDarkRound {
  final BrightDarkTier tier;
  final List<BrightDarkPair> pairs;

  /// The chords in portal-slot order: slot i is column i % 2 (0 left),
  /// row i ~/ 2 (0 top). Shuffled, so which column holds the bright
  /// chord is random (card 232, conflict 5). The gardens never move.
  final List<BrightDarkChord> slots;

  const BrightDarkRound({
    required this.tier,
    required this.pairs,
    required this.slots,
  });

  /// The garden each slot's instrument belongs in.
  List<ChordQuality> get answers => [for (final c in slots) c.quality];
}

/// Builds Bright & Dark rounds.
class BrightDarkGenerator {
  BrightDarkGenerator({math.Random? random})
    : _random = random ?? math.Random();

  final math.Random _random;

  /// The furthest apart two roots may be at T3 and T4, in semitones. Wide
  /// enough that height is audible, close enough that both chords sit in
  /// one register. ⚠️ A STARTING VALUE for Cooper's ear.
  static const maxRootGap = 7;

  T _pick<T>(List<T> xs) => xs[_random.nextInt(xs.length)];

  /// Roots on [instrument] whose bright AND dark triads are both playable.
  static List<int> roots(HighLowInstrument instrument) {
    final have = instrument.availableMidis.toSet();
    return [
      for (final r in have)
        if (have.containsAll([r, r + 3, r + 4, r + 7])) r,
    ]..sort();
  }

  BrightDarkPair pair(BrightDarkTier tier) {
    final first = _pick(brightDarkInstruments);
    // At T2 the two must share a root: guitar and xylophone do not.
    final second = tier.sameInstrument
        ? first
        : _pick([
            for (final i in brightDarkInstruments)
              if (i != first &&
                  (!tier.sameRoot ||
                      roots(
                        i,
                      ).toSet().intersection(roots(first).toSet()).isNotEmpty))
                i,
          ]);
    // Which instrument takes which quality is a coin, so a timbre never
    // stands for a quality across a set.
    final brightOnFirst = _random.nextBool();
    final brightInst = brightOnFirst ? first : second;
    final darkInst = brightOnFirst ? second : first;

    final int brightRoot, darkRoot;
    final shared = roots(
      brightInst,
    ).toSet().intersection(roots(darkInst).toSet());
    if (tier.sameRoot) {
      brightRoot = darkRoot = _pick(shared.toList()..sort());
    } else {
      final options = <(int, int)>[
        for (final a in roots(brightInst))
          for (final b in roots(darkInst))
            if (a != b && (a - b).abs() <= maxRootGap) (a, b),
      ];
      (brightRoot, darkRoot) = _pick(options);
    }

    // The sheet's OUTER two looks (0 and 2), as every two-of-a-kind round
    // in the app (Cooper, 2026-11-20: the centre look is for threes). One
    // instrument wears both, so the two are told apart; either way, which
    // colour plays bright is a coin.
    final v1 = _random.nextBool() ? 0 : 2;
    final v2 = first == second ? 2 - v1 : (_random.nextBool() ? 0 : 2);
    return BrightDarkPair(
      BrightDarkChord(
        instrument: brightInst,
        root: brightRoot,
        quality: ChordQuality.bright,
        variant: v1,
      ),
      BrightDarkChord(
        instrument: darkInst,
        root: darkRoot,
        quality: ChordQuality.dark,
        variant: v2,
      ),
    );
  }

  /// A round of [pairCount] pairs (1 to 3), shuffled into the portal.
  BrightDarkRound round(BrightDarkTier tier, {int pairCount = 1}) {
    assert(pairCount >= 1 && pairCount <= 3);
    final pairs = [for (var i = 0; i < pairCount; i++) pair(tier)];
    final slots = [for (final p in pairs) ...p.chords]..shuffle(_random);
    return BrightDarkRound(tier: tier, pairs: pairs, slots: slots);
  }
}
