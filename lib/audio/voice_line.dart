import 'spoken_line.dart';

/// Spoken lines used by the agency-staged games (Trello card 91).
/// [AudioController.playVoiceLine] silently no-ops on a missing asset
/// (same fallback the Sound Playground uses for missing instrument
/// clips). The on-screen caption no longer transcribes these lines (see [isPiper]'s
/// doc comment), so a missing recording is otherwise silent.
///
/// **No age bands (Cooper, 2026-11-29: out of the MVP).** One canonical
/// script for every child, varied by delivery, never vocabulary. The quiz
/// still asks a child's age and Settings shows it, but nothing reads it:
/// no line, level or game changes with it. The nine band variants once
/// listed below are retired (see the note after [giveMeLow]).
///
/// Re-recorded 2026-09-04/05: nine lines replacing the original
/// placeholder takes, plus one ([listenForLow]) filled from an earlier,
/// separately-delivered take Cooper confirmed was already usable. A
/// 2026-09-07 batch (Trello card "Voice clips for the next age band of
/// High/Low") added the 4-5 and 6-7 bands, per Cooper's same-day script
/// review comment on that card:
///
/// - **4-5's A0 pair became canonical for 2-3 too**, replacing
///   [piperSaysLow]/[piperSaysLowSecond]/[clefSaysHigh]/
///   [clefSaysHighSecond]'s recordings in place rather than adding four
///   new near-duplicate members — the two scripts differed only by the
///   word "one" ("That sounds high" vs. "That one sounds high"), and
///   nothing in the app distinguishes those two bands yet anyway.
/// - **"Drag it to me" is gone from every A2 line** — it ran the ladder
///   backwards, putting the most hand-holding phrase in the least
///   hand-holding bands.
/// - **"Note", not "pitch"**, from 6-7 on — a note is a thing that just
///   played; pitch is one more abstraction at the moment a child is
///   trying to listen.
/// - **The wrong-answer nudges** (`SharedVoiceLine.tryAgainClef`/
///   `tryAgainPiper` and the four recorded for other
///   bands) rotate in one pool for EVERY child (`NudgePool`, card 151):
///   no age decides which plays.
///
/// All lines are gain-normalized together to their own target, separate
/// from the note library (see tool/build_voice_lines.py — cross-batch
/// consistency is a standing concern here, not a one-off: new lines
/// arrive in whatever session Cooper's next batch of recording credits
/// lands in, sometimes one at a time) and format-converted from the
/// 24kHz mono WAVs Cooper delivers to this project's standard
/// mono/44.1kHz/64kbps CBR mp3.
enum VoiceLine implements SpokenLine {
  /// Piper, narrating the lower instrument in Observe (A0) — spoken as
  /// the first note of the pair. Canonical for both the 2-3 and 4-5
  /// bands as of 2026-09-07 ("That one sounds low.") — see the class doc.
  piperSaysLow,

  /// Piper, narrating the lower instrument in Observe (A0) — spoken as
  /// the *second* note of the pair, continuing the sentence the first
  /// note's narration started ("...and that one sounds low."). Distinct
  /// recording from [piperSaysLow], not a reuse — the two are meant to
  /// join into one sentence across the pair, so whichever narration
  /// happens second needs the "and" continuation, not a repeat of the
  /// first-note line.
  piperSaysLowSecond,

  /// Clef, narrating the higher instrument in Observe (A0) — spoken as
  /// the first note of the pair. Canonical for both the 2-3 and 4-5
  /// bands as of 2026-09-07 ("Ooh! That one sounds high!") — see the
  /// class doc.
  clefSaysHigh,

  /// Clef, narrating the higher instrument in Observe (A0) — spoken as
  /// the *second* note of the pair ("...and ooh! That one sounds
  /// high!") — see [piperSaysLowSecond]'s doc comment for why this is a
  /// distinct recording rather than a reuse of [clefSaysHigh].
  clefSaysHighSecond,

  /// Participate (A1) round prompt when the target is the higher one —
  /// the 2-3-band phrasing ("Ooh! Listen for the high one!"). 4-5 asks
  /// the same thing differently — see [listenForHigh45].
  listenForHigh,

  /// Participate (A1) round prompt when the target is the lower one —
  /// Piper's equivalent of [listenForHigh]. The 2026-09 nine-line batch
  /// covered every other line but not this one; filled from an earlier,
  /// separately-delivered take instead (Cooper: "there's nothing wrong
  /// with the listen for the low one line ... that line is fine for
  /// use") rather than left silent — same 24kHz source format, and its
  /// measured fundamental (108Hz) sits inside the 2026-09 Piper lines'
  /// own range (106-142Hz).
  listenForLow,

  /// Trigger (A2) round prompt when the target is the higher one — the
  /// 2-3-band phrasing ("Give me the high one!"), from when Clef herself
  /// was the fixed drop target the child dragged an instrument to (renamed
  /// 2026-09 from `putMeOnHigh` when the drag direction reversed).
  ///
  /// **The mechanic has since moved on again, and this recording hasn't
  /// caught up** (2026-09-27): the drop target is now a slot on the tree
  /// near Clef, not Clef herself, so "give me" is no longer quite accurate
  /// — the wanted line is something like "pop the high one up here by me"
  /// or "bring the high one up to my branch" (Cooper), which keeps the same
  /// favour-for-a-friend warmth this line had (losing that social exchange
  /// was the one real cost of moving the target off the character; the
  /// celebration pose now carries the "pleased afterwards" half of it — see
  /// `docs/product/HIGH_LOW_SCREEN_LAYOUT.md`). Still the active, spoken
  /// line at the one Trigger call site until a re-record exists: no
  /// synthesized/placeholder audio was made for the new wording, and
  /// silence would be a worse interim than a slightly dated but still warm
  /// line. The caption (a separate, adult-facing string — see
  /// `HighLowGameState.captionText`) already describes the round correctly
  /// either way.
  giveMeHigh,

  /// Trigger (A2) round prompt when the target is the lower one — the
  /// 2-3-band phrasing ("Give me the low one."). See [giveMeHigh]'s doc
  /// comment — same history, same interim status. Piper no longer stands on
  /// the tree herself (she's beside it, on the ground — see
  /// `docs/product/HIGH_LOW_SCREEN_LAYOUT.md`), but the low slot is still
  /// near the tree's base, close to where she now stands, so a future
  /// "bring the low one down here by me" would still hold together
  /// spatially.
  giveMeLow;

  // AGE BANDS ARE OUT OF THE MVP (Cooper, 2026-11-29): one canonical
  // script, varied by DELIVERY, not vocabulary. The nine band lines that
  // stood here (listenForHigh45, listenForLow45, giveMeHigh45, giveMeLow45,
  // clefSaysHigher67, piperSaysLower67, piperSaysLower67Second,
  // listenForLower67, whichIsLower67) were never wired and are no longer
  // members; their recordings stay in assets/audio/voice/, marked
  // retired-unused in that folder's README.

  @override
  String get assetName => name;

  @override
  String get assetPath => 'assets/audio/voice/$name.mp3';

  /// True if Piper speaks this line, false if Clef does — every line
  /// belongs to exactly one of them (Trello card 101: Piper owns low,
  /// Clef owns high). Drives the "the talker moves" speaking indicator
  /// (Trello card PIm7xE6n) — [HighLowGameState] uses this to know which
  /// of Piper/Clef to animate for however long a given line actually
  /// takes to play, rather than re-deriving the speaker from round
  /// context (which round's [PitchDirection] happens to be centered has
  /// nothing to do with which note a per-note Observe narration is
  /// currently describing).
  ///
  /// The per-line caption this used to carry (a direct transcription,
  /// e.g. "Piper: that one sounds low!") is gone — Trello card 5tdMOMh3
  /// ("Captions become parent guidance, not a transcript of the voice
  /// line") replaced it with six fixed captions keyed by stage and pole
  /// only, not by band or by individual line; see
  /// [HighLowGameState.captionText].
  @override
  bool get isPiper => switch (this) {
    VoiceLine.piperSaysLow => true,
    VoiceLine.piperSaysLowSecond => true,
    VoiceLine.clefSaysHigh => false,
    VoiceLine.clefSaysHighSecond => false,
    VoiceLine.listenForHigh => false,
    VoiceLine.listenForLow => true,
    VoiceLine.giveMeHigh => false,
    VoiceLine.giveMeLow => true,
  };
}
