import 'spoken_line.dart';

/// The games' spoken lines: High vs Low (`hl…`) and Loud or Quiet (`lq…`),
/// from Cooper's 2026-11 batch, which covers every line of the Voice Lines
/// Doc. Wording is the Doc's; the file is `assets/audio/voice/<name>.mp3`,
/// and `tool/voice_batches/2026-11.json` records which delivered take
/// became which key. Wired 2026-12-01 (Cooper: "yeah i want it
/// prioritized"), replacing every older take in the same change.
///
/// The Doc's rules that shape where these play (docs/product/VOICE_LINES.md
/// has the map):
/// - **Rule 4, talk in the gaps:** an instruction before the sounds, silence
///   while they play, feedback after. No line starts over a sound, and no
///   line over another.
/// - **Pole lines belong to the pole's owner:** Clef says high and loud,
///   Piper low and quiet. A line naming both poles (the openings, the
///   ordering line) leads with the speaker's own.
/// - **Rule 12:** a line with no pole word is recorded by both and
///   alternates — see `SharedVoiceLine`.
///
/// ⚠️ THE MATCHING GROVE NEVER SPEAKS (Cooper, 2026-11-29): nothing here is
/// reachable from `lib/games/matching_grove/`, and a test fails the build if
/// it ever is.
///
/// Not members, so never played: the two High vs Low A1 "after" lines
/// (`hlClefPopHigh`, `hlPiperPopLow`, struck through in the Doc), and the four
/// shared celebrations (no set-end moment they fit yet). Their files stay,
/// imported and unwired.
enum VoiceLine implements SpokenLine {
  // ---- High vs Low, A0 Observe (both on screen) ----

  /// The opening, alternating by round: "Give them both a tap — one sounds
  /// high and one sounds low."
  hlClefTapBoth,

  /// The opening, alternating by round: "Tap them both and have a listen."
  hlPiperTapBoth,

  /// Narration after the high note: "That sounds high."
  hlClefThatSoundsHigh,

  /// Narration after the high note when it is the second: "And that sounds
  /// high."
  hlClefAndThatSoundsHigh,

  /// Narration after the low note: "That sounds low."
  hlPiperThatSoundsLow,

  /// Narration after the low note when it is the second: "And that sounds
  /// low."
  hlPiperAndThatSoundsLow,

  /// The sign-off once both are tapped, alternating: "You did it! You played
  /// the high one and the low one. Tap the arrow when you're ready."
  hlClefYouDidIt,

  /// The same sign-off in Piper's voice.
  hlPiperYouDidIt,

  // ---- High vs Low, A1 Explore (the asking character only) ----

  /// "Listen for the high one, then pop its bubble."
  hlClefListenPopHigh,

  /// "Listen for the low one, then pop its bubble."
  hlPiperListenPopLow,

  // ---- High vs Low, A2 Decide (the asking character only) ----

  /// The intro rounds, naming the gesture: "Slide the high one up to the
  /// top."
  hlClefSlideHighUp,

  /// "Slide the low one down to the bottom."
  hlPiperSlideLowDown,

  /// After the intro rounds: "Put the high one on top."
  hlClefPutHighOnTop,

  /// "Put the low one at the bottom."
  hlPiperPutLowAtBottom,

  // ---- High vs Low, Ordering (alternating by round) ----

  /// "Put them in order — the highest up at the top, and the lowest down at
  /// the bottom."
  hlClefOrderHighestFirst,

  /// "Put them in order — the lowest down at the bottom, and the highest up
  /// at the top."
  hlPiperOrderLowestFirst,

  // ---- Loud or Quiet, A0 Observe (both on screen) ----

  /// The opening, alternating: "Give them both a tap — one sounds loud and
  /// one sounds quiet."
  lqClefTapBoth,

  /// The opening, alternating: "Tap them both and have a listen."
  lqPiperTapBoth,

  /// Narration after the loud one: "Wow — that one's loud!"
  lqClefThatsLoud,

  /// Narration after the quiet one: "Ooh, that one's a little quiet."
  lqPiperThatsQuiet,

  /// Reactive, occasional — after a second tap on the loud one: "Look at it
  /// jump!"
  lqClefLookItJump,

  /// Reactive, occasional — after a second tap on the quiet one: "See? It
  /// barely moved."
  lqPiperBarelyMoved,

  /// The sign-off, alternating: "You did it! You played the loud one and the
  /// quiet one. Tap the arrow when you're ready."
  lqClefYouDidIt,

  /// The same sign-off in Piper's voice.
  lqPiperYouDidIt,

  // ---- Loud or Quiet, A1 Explore (the asking character only) ----

  /// The intro rounds: "Listen for the loud one, then pop its bubble."
  lqClefListenPopLoud,

  /// "Listen for the quiet one, then pop its bubble."
  lqPiperListenPopQuiet,

  /// After the intro rounds: "Pop the bubble on the loud one."
  lqClefPopLoud,

  /// "Pop the bubble on the quiet one." (The whisper is in the delivery.)
  lqPiperPopQuiet,

  // ---- Loud or Quiet, A2 Decide (the asking character only) ----

  /// The lock, the intro rounds: "The dial's locked. Help unlock it by
  /// sliding the loud one to the far end."
  lqClefDialLocked,

  /// "The dial's locked. Help unlock it by sliding the quiet one to the near
  /// end."
  lqPiperDialLocked,

  /// After the intro rounds: "Slide the loud one over to the far end."
  lqClefSlideLoudFar,

  /// "Slide the quiet one over to the near end."
  lqPiperSlideQuietNear;

  @override
  String get assetName => name;

  @override
  String get assetPath => 'assets/audio/voice/$name.mp3';

  /// True if Piper speaks this line, false if Clef does: the key names the
  /// speaker (`hlPiper…`, `lqClef…`), checked line by line by a test against
  /// the batch manifest's source file names.
  @override
  bool get isPiper => name.startsWith('hlPiper') || name.startsWith('lqPiper');
}
