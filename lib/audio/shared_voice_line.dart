import 'spoken_line.dart';

/// Lines with NO POLE WORD, shared by High vs Low and Loud or Quiet (Trello
/// card 183): the "Hmm" nudge and the A1 stall nudge. Each name is its asset
/// name, from Cooper's 2026-11 batch.
///
/// **Rule 12: recorded by both characters, and they alternate.** In these
/// games only the asking character is on screen at A1 and A2, so the speaker
/// is always the one the child can see, never a voice from nowhere — and
/// since the asker changes with the round's pole, both voices are heard
/// across a set. [hmm] and [stall] pick the take.
///
/// **A game may replace a shared line** for itself, through the override map
/// its state takes, when the shared wording stops fitting that game.
///
/// Retired 2026-12-01, with their replacements wired in the same change: the
/// six "Nearly" / "so close" nudges (`tryAgain…`, untrue with two options and
/// evaluative; replaced by "Hmm"), the arrow cue "Press the arrow when you're
/// done!" (never recorded; the A0 sign-off carries the arrow now) and the
/// giggle (never recorded; retired in the Doc). The recorded files stay in
/// `assets/audio/voice/`, marked retired-unused in its README.
///
/// ⚠️ THE MATCHING GROVE NEVER SPEAKS: no Grove code may reach these.
enum SharedVoiceLine implements SpokenLine {
  /// The nudge, on persistence and never on a single error: "Hmmm".
  clefHmm,

  /// The nudge, Piper's take: "Hmm".
  piperHmm,

  /// A1's stall nudge: "Pop a bubble when you've decided."
  clefPopWhenDecided,

  /// A1's stall nudge, Piper's take: "Pop a bubble when you're ready."
  piperPopWhenReady;

  @override
  String get assetName => name;

  @override
  String get assetPath => 'assets/audio/voice/$name.mp3';

  @override
  bool get isPiper => name.startsWith('piper');

  /// "Hmm", in [piper]'s voice or Clef's.
  static SharedVoiceLine hmm({required bool piper}) =>
      piper ? piperHmm : clefHmm;

  /// The stall nudge, in [piper]'s voice or Clef's.
  static SharedVoiceLine stall({required bool piper}) =>
      piper ? piperPopWhenReady : clefPopWhenDecided;
}
