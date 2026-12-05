import 'package:flutter/foundation.dart';

import '../../../audio/spoken_line.dart';

/// The Matching Grove's own lines (Same or Different), as Cooper settled
/// them on 2026-12-05. No line names a pole, so each has a take from both
/// characters (rule 12), and Piper and Clef take turns by round.
///
/// ⚠️ ONLY WHAT IS RECORDED SPEAKS. A line plays only once it is in
/// [recorded], and a test holds [recorded] to exactly the files in
/// `assets/audio/voice/`: drop the take in as `<enum name>.mp3`, add it
/// here, and it speaks. Until then the round runs silent where it would be
/// (STANDING_RULES: graceful absence of unrecorded lines).
///
/// Where each plays is `GroveGameState`'s; docs/product/VOICE_LINES.md
/// has the map and the wording.
enum GroveVoiceLine implements SpokenLine {
  /// Observe, before the melodies, each character's first round of a set:
  /// "Listen to the melodies coming from each side."
  groveClefListen,
  grovePiperListen,

  /// Observe, after both melodies, when they match: "Those melodies match!"
  groveClefTheyMatch,
  grovePiperTheyMatch,

  /// Observe, after both melodies, when they differ: "Those melodies sound
  /// different!"
  groveClefTheyDiffer,
  grovePiperTheyDiffer,

  /// The answer joins the melody cards, at every level (Observe's fly-up,
  /// Explore's right pop, Decide's right card): "Matching melodies,
  /// matching cards."
  groveClefMatchingCards,
  grovePiperMatchingCards,

  /// The same, when they differ: "Different melodies, different cards."
  groveClefDifferentCards,
  grovePiperDifferentCards,

  /// Explore, after both melodies, each character's first round: "Matching
  /// melodies get the matching cards, but different melodies get the
  /// different cards. Pop the bubble on the correct cards."
  groveClefExploreIntro,
  grovePiperExploreIntro,

  /// Explore, after both melodies, later rounds: "Match or different? Pop
  /// the bubble on the correct cards."
  groveClefExploreAsk,
  grovePiperExploreAsk,

  /// Decide, after both melodies, each character's first round: "Complete
  /// the set. A matching melody gets a matching card, different melodies
  /// get a different card. Slide it up."
  groveClefDecideIntro,
  grovePiperDecideIntro;

  /// The takes that exist. Empty until Cooper records them.
  static const Set<GroveVoiceLine> recorded = {};

  /// Tests stand in a set here to hear the wiring before the takes exist.
  @visibleForTesting
  static Set<GroveVoiceLine>? debugRecorded;

  bool get isRecorded => (debugRecorded ?? recorded).contains(this);

  @override
  String get assetName => name;

  @override
  String get assetPath => 'assets/audio/voice/$name.mp3';

  @override
  bool get isPiper => name.startsWith('grovePiper');

  static GroveVoiceLine _pick(bool piper, GroveVoiceLine p, GroveVoiceLine c) =>
      piper ? p : c;

  static GroveVoiceLine listen({required bool piper}) =>
      _pick(piper, grovePiperListen, groveClefListen);

  static GroveVoiceLine heard({required bool piper, required bool same}) => same
      ? _pick(piper, grovePiperTheyMatch, groveClefTheyMatch)
      : _pick(piper, grovePiperTheyDiffer, groveClefTheyDiffer);

  static GroveVoiceLine cards({required bool piper, required bool same}) => same
      ? _pick(piper, grovePiperMatchingCards, groveClefMatchingCards)
      : _pick(piper, grovePiperDifferentCards, groveClefDifferentCards);

  static GroveVoiceLine exploreAsk({
    required bool piper,
    required bool intro,
  }) => intro
      ? _pick(piper, grovePiperExploreIntro, groveClefExploreIntro)
      : _pick(piper, grovePiperExploreAsk, groveClefExploreAsk);

  static GroveVoiceLine decideIntro({required bool piper}) =>
      _pick(piper, grovePiperDecideIntro, groveClefDecideIntro);
}
