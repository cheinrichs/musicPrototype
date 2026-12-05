import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../drag_rescue.dart';
import '../../../audio/audio_controller.dart';
import '../../../audio/sfx_type.dart';
import '../../../audio/shared_voice_line.dart';
import '../../../audio/spoken_line.dart';
import '../../../audio/strike_figure.dart';
import '../../../audio/voice_line.dart';
import '../../../models/agency_stage.dart';
import '../../../models/concept_tier.dart';
import '../../../models/game_status.dart';
import '../../../models/pitch_direction.dart';
import '../../../models/round_order.dart';
import '../../../models/round_set_length.dart';
import '../models/high_low_instrument.dart';
import '../models/high_low_prompt.dart';
import '../models/round_instrumentation.dart';
import '../services/prompt_generator.dart';
import '../services/round_sequencer.dart';

/// Result of a single completed round (a recorded, correct answer — see
/// [HighLowGameState] for why wrong Trigger attempts never appear here).
class PromptResult {
  final HighLowPrompt prompt;
  final bool isCorrect;

  const PromptResult({required this.prompt, required this.isCorrect});
}

/// Visual feedback for a Trigger-stage (A2) drop.
enum DragFeedback { none, correct, retry }

/// State machine for the High/Low game, parametrized by [AgencyStage]
/// (Trello card 91), [ConceptTier], and [RoundOrder] (Trello card 95).
///
/// Two controls, not tied to any one stage (Trello card xpAkja5b, "Two
/// controls: the adult's persistent skip, and the child's earned
/// arrow"): [escape] is the adult's, visible every stage, every phase,
/// no criterion — "we're moving on regardless," the escape valve for a
/// child who can't or won't reach whatever the stage actually asks for.
/// [tapArrow]/[showArrow] is the child's, Observe (A0) only, and never
/// timed — it appears once *earned* (see [showArrow]'s doc comment) and
/// stays until tapped. An arrow on a timer would teach a child that
/// waiting is how you progress, which works against what every stage is
/// trying to elicit; it has to be earned each time.
///
/// A tap on an instrument always plays its note — that's exploration, at
/// every stage. What counts as *done* differs by stage (Trello card
/// RqdPFKLf, "Completion criteria for A0 and A1, and the correct-tap
/// sparkle"), because only Observe has no question to answer:
///
/// - Observe (A0): the pair auto-plays; Piper/Clef narrate low/high as
///   each note sounds (see [speakingIsPiper] for the "talker moves"
///   indicator this drives); free tapping is always available and never
///   interrupts the auto-play. No question asked in the caption, and no
///   correct/wrong distinction on a tap either — completing and
///   exploring are the *same action* here, so the criterion is coverage:
///   once both instruments have been tapped at least once, the earned
///   arrow appears (see [showArrow]).
/// - Explore (A1): a constant prompt ("Listen for the high one"), the
///   pair auto-plays but a tap cuts it short, then free tapping
///   continues. A correct tap sparkles the owning character, escalating
///   with each one (Cooper: "a flat sparkle is a reward; an escalating
///   one is a promise") — five *cumulative* correct taps resolve the
///   round in a confetti burst and auto-advance; a wrong tap adds
///   nothing to that count but never subtracts either (see
///   [tapInstrument]'s doc comment for why the gate stays generous on
///   purpose).
/// - Drag (A2): same auto-play/cut-short/free-tap as Explore, plus
///   one drop target and two draggable instruments the child drags to it.
///   The target is a **slot on the tree** (2026-09-27), not a character:
///   dragging to a slot near the top of the tree means "high" because it
///   is physically up there, rather than because a character has taught the
///   child that convention. A wrong drop gets a gentle retry (fresh listen,
///   no failure state); a correct drop is recorded and auto-advances. (Note:
///   ordering, on its own screen, is a separate *skill* built on this same
///   drag capability, not a further agency stage — Trello card 168.)
///
/// At every stage, whichever of Piper/Clef owns the round's pole (Piper is
/// low, Clef is high; see [targetCharacterIsPiper] and Trello card 101) is
/// the one asking, alongside the caption (Trello card 1SpHq2la) — a fixed,
/// parent-facing string (see [captionText]'s doc comment), not a transcript
/// of whichever line is currently playing. Only Drag makes the slot near
/// her an interactive drop target — see [canDrop].
///
/// **Agency names, 2026-09-27:** this class's own prose comments below
/// still say "Participate"/"Trigger" in many places from before the rename
/// to `AgencyStage.explore`/`.drag` (Trello card 168 — "Agency is
/// capability, not difficulty") — read them as the same stages under their
/// old names rather than assuming a mismatch.
class HighLowGameState extends ChangeNotifier {
  /// How long each note of the intro pair rings (and its instrument
  /// wiggles/glows) before the sequence moves on — see the two call sites
  /// in [_runIntro].
  static const Duration _noteRingDuration = Duration(milliseconds: 2300);

  final AudioController _audio;
  final PromptGenerator _generator;
  final RoundSequencer _sequencer;

  /// The shared per-agency round count (Trello card 196) — never a literal
  /// in this game. The screen passes the live setting; settable before
  /// [startGame], like [agencyStage].
  RoundSetLength roundSetLength;

  /// A fixed count instead, for tests that need one regardless of stage.
  final int? _totalPromptsOverride;

  /// Fixed when the set starts, so changing agency mid-set can't change it.
  int? _setLength;

  /// How many rounds this set runs: [roundSetLength] at the set's agency.
  int get totalPrompts =>
      _setLength ??
      _totalPromptsOverride ??
      roundSetLength.lengthFor(agencyStage);

  /// How far through the set the child is, 0 to 1 — the progress bar's
  /// fill (card 196): a step per finished round, full once the set is.
  double get setProgress =>
      _status == GameStatus.completed ? 1 : _currentPromptIndex / totalPrompts;

  /// Mutable so a debug-only pre-game gate can override these (Trello card
  /// 92) before calling [startGame] — see DevSetupOverlay. Never changes
  /// mid-session.
  AgencyStage agencyStage;
  RoundOrder roundOrder;

  /// The tier the session was asked to run at (see [conceptTier]).
  ConceptTier requestedTier;

  /// The tier actually played: [requestedTier], brought down to the
  /// highest one [agencyStage] can reach (see [ConceptTier.isReachableAt])
  /// — A0 holds at T1 and A1 stops short of the three-note tiers, so a
  /// state asked for more than its agency has earned quietly plays what it
  /// has, rather than showing a child a round their stage can't support.
  ConceptTier get conceptTier => requestedTier.clampedTo(agencyStage);
  set conceptTier(ConceptTier tier) => requestedTier = tier;

  GameStatus _status = GameStatus.notStarted;
  List<HighLowPrompt> _prompts = [];
  int _currentPromptIndex = 0;
  final List<PromptResult> _results = [];
  final List<RoundInstrumentation> _instrumentation = [];

  /// Which side is audibly sounding right now, for the UI's wiggle/glow.
  int? _playingIndex;

  /// Bumped on every new round and every replay; in-flight async work
  /// (the intro sequence, a feedback-then-advance delay) checks this
  /// before acting so a stale callback from a superseded round/replay is
  /// a silent no-op instead of corrupting later state (e.g. the "Move On"
  /// arrow firing mid-feedback must not let an old delayed callback also
  /// advance a second time).
  int _roundToken = 0;

  /// The one outstanding delayed action for the current round (the intro's
  /// note-gap wait, or a post-drop feedback-then-continue delay) — a real
  /// [Timer], not a bare `Future.delayed`, specifically so it can be
  /// [Timer.cancel]ed outright whenever something supersedes it (a tap
  /// cutting the intro short, Move On, a new round). A cancelled-but-still
  /// counting-down `Future.delayed` would otherwise fire uselessly later
  /// and, in tests, trips flutter_test's "timer still pending after
  /// dispose" check.
  Timer? _pendingTimer;

  bool _introPlaying = false;

  /// Whether *both* notes of this round's pair have actually finished
  /// ringing out — the narrower, correct half of the invalid-round rule
  /// (Trello card 171, refining an earlier, too-broad version of itself).
  /// An answer given before the **narration** finishes is not evidence of
  /// anything wrong: the pole is conveyed three ways (which character
  /// speaks, the pitch of that character's voice, and the slot's position
  /// on the tree) and the spoken sentence is the slowest of the three, so a
  /// child who interrupts it and goes straight to the instruments has read
  /// a faster channel, not cheated. An answer given before *both notes*
  /// have played, though, had no evidence available at all — see
  /// [_firstResponseHeardBothNotes], which captures this at the moment of
  /// the round's first response.
  ///
  /// Reset false at the top of every [_runIntro] call (a fresh round, a
  /// retry's replay, or an explicit Listen Again all restart the pair) and
  /// set true only at its natural tail, once the second note's own ring-out
  /// wait has elapsed — never on the early-exit path [tapInstrument] takes
  /// to cut the pair short, which is exactly the case this must stay false
  /// for.
  bool _bothNotesHeard = false;

  /// Whether [_bothNotesHeard] was already true at the moment of this
  /// round's first response (right or wrong) — null until a response has
  /// happened. Captured once, at the same two sites and with the same
  /// first-wins semantics as [_firstResponseCorrect], and threaded into
  /// [RoundInstrumentation.notesHeardBeforeFirstResponse] so an answer with
  /// no evidence behind it can be excluded from tier advancement without
  /// being treated as a wrong answer (it may even have been marked
  /// correct) or blocked from happening at all (Trello card 171: "i don't
  /// think i want to hide the drop targets ever" — detect and mark, never
  /// prevent).
  bool? _firstResponseHeardBothNotes;

  DragFeedback _dragFeedback = DragFeedback.none;
  int? _lastDropSide;
  SpokenLine? _activeCaption;

  /// Whether the target character is "considering" — the thinking pose —
  /// because Explore's five-tap rule just fired a nudge. See
  /// [isConsidering].
  bool _considering = false;

  /// Whether this round has already been recorded (completed, or skipped),
  /// so a Skip pressed during a correct drop's celebration is not logged as
  /// a second, skipped record of the same round.
  bool _roundRecorded = false;
  int _consideringSerial = 0;
  Timer? _consideringTimer;

  /// Cumulative correct taps this round, Participate only (Trello card
  /// RqdPFKLf) — a wrong tap does *not* reset this (see
  /// [tapInstrument]'s doc comment for why); five resolves the round via
  /// [_celebrateCorrect]. Never incremented at Observe (see
  /// [_tappedSidesObserve] instead) or Trigger, where tapping stays pure
  /// exploration and only a drag/drop commits.
  int _correctTapCumulative = 0;

  /// Wrong *responses* this round — wrong taps at Explore (never
  /// subtracted from [_correctTapCumulative]; assessment signal, not a
  /// gate) and, since Trello card 172 ("advancement and demotion"), wrong
  /// drags at Drag too (many failed drags is a demotion signal — "a drag
  /// that never reaches a target is motor difficulty, exactly what agency
  /// measures"). See [RoundInstrumentation.wrongTapCount].
  int _wrongTapCount = 0;

  /// Bumped every time the fifth cumulative correct tap fires the
  /// confetti burst (Cooper: "building to a confetti burst") — a
  /// one-shot event a [ChangeNotifier] has no other clean way to expose.
  /// The screen remembers the last value it acted on and fires its
  /// [ConfettiController] whenever this changes, rather than this class
  /// owning any Flutter-side animation controller itself.
  // Explore's five-tap confetti retired with the taps (card 231); kept as
  // the screen's confetti hook.
  final int _confettiTrigger = 0;

  // Explore's bubbles (Trello card 231). See [popBubble].
  int? _burstSide;
  final List<int> _wiggles = [0, 0];
  int _wrongPopStreak = 0;
  Timer? _landingNoteTimer;

  /// Which instrument sides have been tapped at least once this round,
  /// Observe only — its completion criterion (Trello card RqdPFKLf):
  /// once both are in here, [_showArrow] flips true. No correct/wrong
  /// distinction, unlike Participate's streak — Observe has no question
  /// to answer, so any tap on a side satisfies it.
  final Set<int> _tappedSidesObserve = {};

  /// Every Observe tap this round, in order, repeats included — recorded
  /// onto [RoundInstrumentation.observeTapSequence] when the round ends by
  /// the child's own arrow (2026-10-04).
  final List<int> _observeTapSequence = [];

  /// The order the instruments fly to the tree this Observe round: lowest
  /// pitch first, so the last one the child watches is the highest rising to
  /// the top (Trello card: "Fly them in PITCH ORDER"). Null until the arrow is
  /// tapped with [observeFlight] on.
  List<int>? _observeFlightPlan;

  /// Index into [_observeFlightPlan] of the instrument flying now. Equal to the
  /// plan's length once every instrument has landed.
  int _observeFlightStep = 0;

  Timer? _observeFlightTimer;

  /// Whether Observe's earned arrow is visible this round — see
  /// [showArrow]'s doc comment.
  bool _showArrow = false;

  /// Whether this round's A0 sign-off ("You did it! … Tap the arrow when
  /// you're ready.") has played. Once per round, after the narration of the
  /// tap that earned the arrow — never over it (rule 4).
  bool _signOffSpoken = false;

  /// Bumped on every A0 tap, so a tap's narration (and the sign-off after
  /// it) is dropped when a newer tap has taken over.
  int _observeTapSerial = 0;

  /// An A0 tap's narration waits for its note to finish (rule 4).
  Timer? _tapNarrationTimer;

  /// The spoken cue this round opens with, chosen once at the round's start
  /// so a replay repeats it: A0's opening, A1's bubble line, A2's intro or
  /// after line (see [_cueForRound]).
  SpokenLine? _roundCueLine;

  /// How many rounds each character has asked so far this SET — Piper at
  /// `true`, Clef at `false`. A2's first [introAsksPerCharacter] asks by a
  /// character use the intro line ("Slide the high one up to the top."), the
  /// rest the after line ("Put the high one on top."), as the Doc's "Intro
  /// rounds" / "After". Per character, so each pole is introduced properly
  /// however the rounds are ordered.
  final Map<bool, int> _asksThisSet = {};

  /// Each character's intro-line rounds per set before the after line. ⚠️ A
  /// starting value for Cooper ("Intro rounds" sets no number).
  static const int introAsksPerCharacter = 1;

  /// A1's stall nudge ("Pop a bubble when you've decided."): spoken once a
  /// round, when the bubbles have been awake this long with nothing done —
  /// any tap, pop or replay starts the wait again. ⚠️ A starting value for
  /// Cooper's ear (the Doc sets no time). Longer than the adult's six-second
  /// guidance caption, so the parent can help first.
  static const Duration stallDelay = Duration(seconds: 8);
  Timer? _stallTimer;
  bool _stallSpoken = false;

  /// Wrong drops in a row at A2 before "Hmm" — a pattern, never one error
  /// (rule 2), as A1's two wrong pops.
  static const int nudgeAfterWrongDrops = 2;
  int _wrongDropStreak = 0;

  /// How long a note sample sounds: every note file is trimmed or padded to
  /// 1.645625 s. A0's narration starts once it has finished (rule 4).
  static const Duration _noteSoundLength = Duration(milliseconds: 1650);

  /// The pause after a narration line before the next note.
  static const Duration _afterLineGap = Duration(milliseconds: 400);

  /// Which of Piper/Clef is currently speaking a voice line, tied to real
  /// playback duration via [_speak] (Trello card PIm7xE6n) — null when
  /// neither is.
  bool? _speakingIsPiper;
  SpokenLine? _speakingLine;
  int _speakingGeneration = 0;

  /// Holds a tapped instrument's note effect ([playingIndex]) for
  /// [_noteRingDuration], like the opening cue does. Playback resolves as
  /// soon as a note *starts*, so clearing on playback completion (as this
  /// used to) switched the notes off within a frame and a tap felt dead
  /// next to the scripted cue. Cancelled whenever anything else takes over
  /// [_playingIndex].
  Timer? _tapRingTimer;

  /// Whether the round's secondary guidance (Trello card 5tdMOMh3) should
  /// be visible right now — set true ~6 seconds into an unanswered
  /// Participate round by [_nudgeTimer] (only ever scheduled for
  /// Participate — see [_finishIntro]; A0/A2's own six-second nudge, the
  /// adult move-on control, is gone along with the timed arrow it was
  /// replaced by), reset on every fresh entry to
  /// [GameStatus.awaitingInput] (a new round, a replay, a retry's
  /// re-listen) so a child who's mid-retry always gets a fresh 6-second
  /// window before anything nudges again.
  bool _nudgeVisible = false;
  Timer? _nudgeTimer;

  // Per-round instrumentation (reset in _startRound; see [instrumentation]).
  bool _waitedForPlaythrough = true;
  int? _firstResponseSide;
  bool? _firstResponseCorrect;
  int _listenAgainCount = 0;

  /// Decide's ghosted drag (Trello card 158): when it fires, and which pass
  /// of it is showing (0 when none). See [DragRescue].
  late final DragRescue _rescue = DragRescue(notifyListeners);

  HighLowGameState({
    AudioController? audio,
    PromptGenerator? generator,
    RoundSequencer? sequencer,
    this.roundSetLength = RoundSetLength.standard,
    int? totalPrompts,
    this.agencyStage = AgencyStage.decide,
    ConceptTier conceptTier = ConceptTier.t1,
    this.roundOrder = RoundOrder.blocked,
    this.observeFlight = true,
    this.voiceOverrides = const {},
  }) : _totalPromptsOverride = totalPrompts,
       requestedTier = conceptTier,
       _audio = audio ?? AudioController.instance,
       _generator = generator ?? PromptGenerator(),
       _sequencer = sequencer ?? RoundSequencer();

  /// Whether the earned arrow starts the Observe flight to the tree (see
  /// [observeFlightPlan]). ON by default since card 231 (Cooper: at A0
  /// "both instruments then fly to their places" — pure demonstration, each
  /// note sounding as it lands). The dev gate can still turn it off.
  /// Settable before [startGame], like [agencyStage].
  bool observeFlight;

  /// Lines this game replaces in the app's shared set (Trello card 183): a
  /// shared line plays unless this map names a replacement for it. Empty by
  /// default — shared by default, overridden on purpose.
  final Map<SharedVoiceLine, SpokenLine> voiceOverrides;

  SpokenLine _shared(SharedVoiceLine line) => voiceOverrides[line] ?? line;

  // ---- Session-level getters ----
  GameStatus get status => _status;
  int get currentPromptIndex => _currentPromptIndex;
  int get correctCount => _results.where((r) => r.isCorrect).length;
  List<PromptResult> get results => List.unmodifiable(_results);

  /// Local-only, in-memory behavioral signals — see [RoundInstrumentation].
  List<RoundInstrumentation> get instrumentation =>
      List.unmodifiable(_instrumentation);

  /// The round's shared instrument (see [HighLowPrompt] — both sides
  /// always match), or [HighLowInstrument.guitar] as a placeholder before
  /// [startGame] has produced a first prompt.
  HighLowInstrument get leftInstrument =>
      currentPrompt?.firstInstrument ?? HighLowInstrument.guitar;
  HighLowInstrument get rightInstrument =>
      currentPrompt?.secondInstrument ?? HighLowInstrument.guitar;

  /// How many instruments this round has (card 233: 3 at T5–T8).
  int get noteCount => currentPrompt?.noteCount ?? conceptTier.noteCount;

  /// Position [side]'s instrument (0 left; 1 and 2 to its right).
  HighLowInstrument instrumentAt(int side) =>
      currentPrompt?.instrumentAt(side) ?? HighLowInstrument.guitar;

  HighLowPrompt? get currentPrompt =>
      _prompts.isNotEmpty && _currentPromptIndex < _prompts.length
      ? _prompts[_currentPromptIndex]
      : null;

  // ---- Round/phase-level getters ----
  int? get playingIndex => _playingIndex;

  /// True while the pair's auto-play sequence is actively running (i.e.
  /// hasn't finished or been cut off yet).
  bool get introPlaying => _introPlaying;

  DragFeedback get dragFeedback => _dragFeedback;

  /// True while an Explore five-tap nudge is answering a child who has
  /// persisted on the wrong option: the thinking pose's job, a face that
  /// considers rather than judges (Cooper, 2026-10-06). Held for the
  /// nudge line or [_retryFeedbackMinimum], whichever is longer — the same
  /// dwell a wrong drop gets at Decide — and cleared at once by a correct
  /// tap, so a right answer is never met with doubt.
  bool get isConsidering => _considering;

  /// Which of Piper/Clef is currently speaking, for however long the line
  /// actually takes to play (Trello card PIm7xE6n, "the talker moves") —
  /// null when neither is. Nothing else about a character moves any more
  /// (Trello card NcVPjPZ5 moved idle motion onto the instruments), which
  /// is what makes this legible as its own distinct signal.
  bool? get speakingIsPiper => _speakingIsPiper;

  /// The line currently speaking, for looking up its precomputed loudness
  /// envelope (see `VoiceEnvelopeLibrary`) — only meaningful while
  /// [speakingIsPiper] is non-null. Paired with [speakingGeneration] so a
  /// listener can tell a *new* line starting from the same character
  /// speaking twice in a row, which needs its elapsed-time clock reset
  /// even though [speakingIsPiper] doesn't change.
  SpokenLine? get speakingLine => _speakingLine;

  /// Bumped every time [_speak] starts a new line. See [speakingLine].
  int get speakingGeneration => _speakingGeneration;

  /// The instrument wearing Explore's correct-tap sparkle: the target side,
  /// once the child has tapped it correctly at least once this round, and
  /// null otherwise (Trello card 189, Cooper: "the indicator needs to be on
  /// the instrument"). The child is identifying an instrument, so the answer
  /// lands on the thing they chose; on a character it read as "Clef
  /// approves" rather than "that one".
  ///
  /// **Progress, not a response.** It stays for the rest of the round and
  /// grows with [correctTapProgress] toward the confetti at five, where the
  /// music notes are per tap and reset — the two must not blur.
  int? get sparkleSide {
    final prompt = currentPrompt;
    if (agencyStage != AgencyStage.explore || prompt == null) return null;
    return _correctTapCumulative > 0 ? prompt.answerSide : null;
  }

  /// How many cumulative correct taps Participate has banked this round
  /// (0-5) — the screen shows that many sparkles on [sparkleSide], so each
  /// correct tap reads as *more* than the last, building to the confetti
  /// burst [confettiTrigger] signals at five (Cooper: "a flat sparkle is a
  /// reward; an escalating one is a promise"). Always 0 outside Participate.
  int get correctTapProgress => _correctTapCumulative;

  /// Bumped once every time the fifth cumulative correct tap fires the
  /// confetti burst — see [_confettiTrigger]'s doc comment for why this
  /// is a bump-counter rather than a bool. The screen compares this
  /// against the last value it saw and calls its `ConfettiController` on
  /// a change.
  int get confettiTrigger => _confettiTrigger;

  /// Whether Observe's earned arrow is visible right now (Trello card
  /// xpAkja5b, "the child's earned arrow") — true once both instrument
  /// sides have been tapped at least once this round (see
  /// [_tappedSidesObserve]), and stays true until the round turns.
  /// Deliberately **not** time-gated at all, unlike the timed move-on
  /// control this replaced: a child who hasn't earned it yet must never
  /// see it appear on its own, or tapping stops being the thing that
  /// earns it. Modelled on Duolingo ABC — you can't skip the experience,
  /// but once you've had it, you decide when you're done. Always false
  /// outside Observe.
  bool get showArrow => agencyStage == AgencyStage.observe && _showArrow;

  /// Which instruments have been tapped at least once this Observe round —
  /// the persistent highlight's source of truth (2026-10-04, Trello card
  /// "Observe: persistent tap highlights"). Stays set for the whole round,
  /// never decays, never reflects the momentary [playingIndex] ring. Empty
  /// at every other stage. The highlight's own look is a UI decision and
  /// is not built yet — this is the state it will read.
  Set<int> get observeHighlightedSides => agencyStage == AgencyStage.observe
      ? Set.unmodifiable(_tappedSidesObserve)
      : const {};

  /// Sides in the order they fly to the tree after the arrow, lowest pitch
  /// first — null when no flight is running. Side indices, as elsewhere.
  List<int>? get observeFlightPlan => _observeFlightPlan == null
      ? null
      : List.unmodifiable(_observeFlightPlan!);

  /// Index into [observeFlightPlan] of the instrument flying now. Equal to
  /// the plan's length during [observeFlightHold], once all have landed.
  int get observeFlightStep => _observeFlightStep;

  /// Whether an Observe flight is running, including the hold after the
  /// last landing. The adult's skip still works throughout, and a tap on an
  /// instrument still plays its note.
  bool get isObserveFlying => _observeFlightPlan != null;

  /// Where side [side] is in this round's flight: null when no flight is
  /// running; otherwise its place in [observeFlightPlan] (0 = flies first,
  /// the lowest pitch), with whether it has left its stump yet (it is flying
  /// now, or has landed).
  ({int order, bool airborne})? observeFlightOf(int side) {
    final plan = _observeFlightPlan;
    if (plan == null) return null;
    final order = plan.indexOf(side);
    return (order: order, airborne: order <= _observeFlightStep);
  }

  /// Which side the dragged character was last dropped on (correct or
  /// not) — the UI uses this to know which instrument to animate for
  /// [dragFeedback].
  int? get lastDropSide => _lastDropSide;

  /// Parent-facing guidance for the current round — not a transcript of
  /// the voice line (Trello card 5tdMOMh3, "Captions become parent
  /// guidance, not a transcript of the voice line"). Six captions total:
  /// keyed by [agencyStage] and pole only, never by age band or by which
  /// individual voice line happens to be playing — the parent is the same
  /// adult whatever the child's age (band-specific work all happens in
  /// the voice, not here), and this stays constant for the whole round
  /// rather than flickering per phase (intro/feedback/retry all show the
  /// same thing).
  ///
  /// Observe's two poles deliberately share one string: naming which
  /// character owns which pole here would hand the parent — and so the
  /// child — the answer before the round asks one.
  ///
  /// Kept short enough to survive two lines at the narrowest supported
  /// viewport without ellipsizing — see
  /// `test/games/high_low/widgets/high_low_header_test.dart`. The header
  /// is already tight between the close button and the Skip pill, so a
  /// caption that's too long to fit loses exactly the pole word it
  /// exists to carry (Cooper, driving the simulator: "'Find the …' tells
  /// them nothing"). Fix a future truncation by shortening the string
  /// further, not by growing the caption block.
  String? get captionText {
    final prompt = currentPrompt;
    if (prompt == null) return null;
    final isHigh = prompt.targetDirection == PitchDirection.higher;
    return switch (agencyStage) {
      // Not just "let them explore freely" (Trello card 172): a deliberate
      // parent-facing cue naming exactly what the app is watching for, so
      // Observe→Explore advancement is a collaboration with the adult
      // rather than a silent detector — a screen can't tell an adult's
      // finger from a child's, so it never tries to; it tells the adult
      // what to encourage instead.
      AgencyStage.observe => 'Encourage them to tap both.',
      AgencyStage.explore =>
        isHigh ? 'Find the higher one.' : 'Find the lower one.',
      // 2026-09-27: the drop target became a slot on the tree, not a
      // character (see docs/product/HIGH_LOW_SCREEN_LAYOUT.md) — "to Clef"/
      // "to Piper" would now describe the wrong mechanic. The caption is a
      // separate string from the voice line and has a different audience
      // (the watching adult, not the child), so it doesn't need the voice
      // line's social "by me" framing — just an accurate instruction.
      AgencyStage.decide =>
        isHigh ? 'Higher one goes on top.' : 'Lower one goes below.',
    };
  }

  /// Secondary guidance, shown ~6 seconds into an unanswered Participate
  /// round (see [_nudgeTimer], only ever scheduled for this stage) —
  /// Observe and Trigger's own six-second nudge is gone along with the
  /// timed move-on control it used to reveal (Trello card xpAkja5b):
  /// Observe's completion is earned, never timed (see [showArrow]), and
  /// Trigger already auto-advances on a correct drop, so neither needed
  /// a assist control in the first place. Participate's line survives
  /// because it's about what to do, not about a button appearing —
  /// guidance, not a control. Never shown immediately: arriving at the
  /// moment of confusion is help, visible from the start it's noise
  /// nobody reads, and nothing here should suggest the child is
  /// struggling while they're doing fine.
  String? get secondaryCaptionText {
    if (!_nudgeVisible ||
        agencyStage != AgencyStage.explore ||
        _status != GameStatus.awaitingInput) {
      return null;
    }
    final prompt = currentPrompt;
    if (prompt == null) return null;
    // Names no gesture: true while Explore is answered by tapping, and
    // still true once card 231's bubble replaces the taps. "Keep tapping"
    // would instruct a mechanic that is going away.
    return prompt.targetDirection == PitchDirection.higher
        ? 'Listen for the higher one.'
        : 'Listen for the lower one.';
  }

  /// Whether the child can drag an instrument onto the tree slot right now.
  /// Deliberately not gated on [_status] beyond "not finished" — a child's
  /// drop must always override whatever's currently happening on screen (a
  /// retry's replay, its voice line) rather than being locked out behind an
  /// animation or a sound (Trello card jmuMDPcT). The one exception is once
  /// this round has already been answered correctly ([DragFeedback.correct]):
  /// that guard lives in [dropInstrument] itself, to avoid double-recording
  /// a result while the advance-to-next-round delay is still pending.
  bool get canDrop =>
      agencyStage == AgencyStage.decide && _status != GameStatus.completed;

  /// Which pass of Decide's ghosted drag is showing, counting from 1, or 0
  /// when none is (card 158). Each pass is a fresh flight.
  int get ghostPass => _rescue.pass;

  /// The side the ghost carries to the slot: the correct one, on purpose
  /// (see [RoundInstrumentation.ghostShown]). Null while no ghost shows.
  int? get ghostSide => _rescue.pass > 0 ? currentPrompt?.answerSide : null;

  /// The child picked an instrument up: any drag attempt, right or wrong,
  /// ends the ghost and keeps it away for the rest of the set.
  void dragStarted() => _rescue.dragStarted();

  /// Which character owns this round's pole — Piper the low one, Clef the
  /// high one (Trello card 101). This is who is *asking* (her voice line,
  /// her pose), not a drop target: the target is a slot on the tree near
  /// her, not a character (2026-09-27 — see the class doc and
  /// `docs/product/HIGH_LOW_SCREEN_LAYOUT.md`). Meaningful at every stage,
  /// not just Trigger: Observe and Participate also use this to pick who
  /// narrates/asks, even though only Trigger makes the slot an interactive
  /// drop target — see [canDrop] and `HighLowScreen._buildTreeSlot` for the
  /// stage gate on that part. Named for the character, not for dragging,
  /// since 2026-09's reversal made the character (then the target, now the
  /// asker) stationary and the instruments the dragged objects (see the
  /// class doc) — this getter's old name, `draggedIsPiper`, read backwards
  /// once that flipped.
  bool get targetCharacterIsPiper =>
      currentPrompt?.targetDirection == PitchDirection.lower;

  /// Start a new game.
  void startGame() {
    _setLength = _totalPromptsOverride ?? roundSetLength.lengthFor(agencyStage);
    // Three-note rounds only ever ask for the highest (ConceptTier), so
    // Clef asks every one of them (card 233).
    final targets = conceptTier.noteCount == 3
        ? List.filled(totalPrompts, PitchDirection.higher)
        : _sequencer.sequence(count: totalPrompts, order: roundOrder);
    _prompts = _generator.generatePrompts(
      count: totalPrompts,
      tier: conceptTier,
      targetDirections: targets,
    );
    _currentPromptIndex = 0;
    _results.clear();
    _instrumentation.clear();
    _asksThisSet.clear();
    _rescue.startSet();
    _startRound();
  }

  /// Wait for [duration], cancellably — see [_pendingTimer]. If cancelled
  /// via [_cancelPendingTimer] before it elapses, the returned future
  /// simply never completes (its awaiter stays harmlessly suspended); the
  /// real [Timer] backing it is gone, so nothing is left pending.
  Future<void> _delay(Duration duration) {
    final completer = Completer<void>();
    _pendingTimer?.cancel();
    _pendingTimer = Timer(duration, () {
      _pendingTimer = null;
      completer.complete();
    });
    return completer.future;
  }

  void _cancelPendingTimer() {
    _pendingTimer?.cancel();
    _pendingTimer = null;
  }

  /// Run [action] after [duration], cancellably — see [_pendingTimer].
  void _schedule(Duration duration, void Function() action) {
    _pendingTimer?.cancel();
    _pendingTimer = Timer(duration, () {
      _pendingTimer = null;
      action();
    });
  }

  void _cancelNudgeTimer() {
    _nudgeTimer?.cancel();
    _nudgeTimer = null;
  }

  void _cancelTapRingTimer() {
    _tapRingTimer?.cancel();
    _tapRingTimer = null;
  }

  /// Ends [isConsidering] now, and makes any in-flight
  /// [_considerWhileNudging] stale. Does not notify — callers do.
  void _stopConsidering() {
    _consideringSerial++;
    _consideringTimer?.cancel();
    _consideringTimer = null;
    _considering = false;
  }

  /// Speak an Explore nudge with the speaker in the thinking pose, for the
  /// line's length or [_retryFeedbackMinimum], whichever is longer. Its own
  /// timer, not [_delay]: that one shares [_pendingTimer] with the intro's
  /// note-gap wait, which a nudge must not cancel.
  Future<void> _considerWhileNudging(int token, SpokenLine line) async {
    _stopConsidering();
    final serial = _consideringSerial;
    _considering = true;
    final minimum = Completer<void>();
    _consideringTimer = Timer(_retryFeedbackMinimum, minimum.complete);
    notifyListeners();
    await Future.wait([_speak(token, line), minimum.future]);
    if (token != _roundToken || serial != _consideringSerial) return;
    _considering = false;
    _consideringTimer = null;
    notifyListeners();
  }

  /// Play [line], tracking [_speakingIsPiper] for however long it
  /// actually takes to finish (Trello card PIm7xE6n, "the talker moves")
  /// — ties the speaking sway's duration to real playback completion via
  /// [AudioController.playVoiceLineAndAwait], not a guessed timer (this
  /// codebase has been bitten twice by a bare `play()` resolving on start
  /// rather than completion). Guarded by [token] so a superseded round's
  /// late completion can't clear a newer round's speaking state. Callers
  /// that don't need to block on the line finishing wrap this in
  /// `unawaited` themselves — the tracking still happens either way.
  ///
  /// Only the line that is STILL the current one clears the speaker. A
  /// newer line stops the older clip, and the older line's completion used
  /// to clear the newer speaker's flag, so she never moved for her own line
  /// (Cooper, on device, 2026-11-21: at A0, when Clef spoke first, Piper's
  /// mouth never moved; his 2.6 s line outran the 2.3 s gap before hers).
  Future<void> _speak(int token, SpokenLine line) async {
    _speakingIsPiper = line.isPiper;
    _speakingLine = line;
    final generation = ++_speakingGeneration;
    notifyListeners();
    await _audio.playVoiceLineAndAwait(line);
    if (token != _roundToken) return;
    if (generation != _speakingGeneration) return;
    _speakingIsPiper = null;
    _speakingLine = null;
    notifyListeners();
  }

  /// Times each round for the per-round log.
  final Stopwatch _roundClock = Stopwatch();

  /// Stands in for [_roundClock] in tests: a Stopwatch doesn't follow the
  /// test's fake clock.
  @visibleForTesting
  Duration? debugRoundElapsed;

  void _startRound() {
    _roundClock
      ..reset()
      ..start();
    final token = ++_roundToken;
    _roundRecorded = false;
    _cancelPendingTimer();
    _cancelNudgeTimer();
    _cancelVoiceTimers();
    _signOffSpoken = false;
    _stallSpoken = false;
    _wrongDropStreak = 0;
    _cancelTapRingTimer();
    _cancelObserveFlightTimer();
    _stopConsidering();
    _playingIndex = null;
    _dragFeedback = DragFeedback.none;
    _lastDropSide = null;
    _waitedForPlaythrough = true;
    _firstResponseSide = null;
    _firstResponseCorrect = null;
    _firstResponseHeardBothNotes = null;
    _burstSide = null;
    _wrongPopStreak = 0;
    _landingNoteTimer?.cancel();
    _landingNoteTimer = null;
    _listenAgainCount = 0;
    _rescue.startRound();
    _missedDrops.clear();
    _correctTapCumulative = 0;
    _wrongTapCount = 0;
    _tappedSidesObserve.clear();
    _observeTapSequence.clear();
    _showArrow = false;
    _nudgeVisible = false;
    _speakingIsPiper = null;

    // Every stage opens with its cue BEFORE the notes (rule 4).
    _roundCueLine = _cueForRound();
    _activeCaption = _roundCueLine;
    _status = GameStatus.playing;
    notifyListeners();
    unawaited(_playCaptionThenIntro(token, _activeCaption!));
  }

  /// This round's opening cue, by stage (the Voice Lines Doc):
  /// - A0: the opening, alternating by round — Clef on the first.
  /// - A1: the asking character's bubble line, every round (the A1 "after"
  ///   lines are struck through in the Doc).
  /// - A2: the intro line for a character's first [introAsksPerCharacter]
  ///   asks this set, then the after line.
  SpokenLine _cueForRound() {
    final higher = currentPrompt?.targetDirection == PitchDirection.higher;
    switch (agencyStage) {
      case AgencyStage.observe:
        return _currentPromptIndex.isEven
            ? VoiceLine.hlClefTapBoth
            : VoiceLine.hlPiperTapBoth;
      case AgencyStage.explore:
        return higher
            ? VoiceLine.hlClefListenPopHigh
            : VoiceLine.hlPiperListenPopLow;
      case AgencyStage.decide:
        final asked = _asksThisSet[!higher] ?? 0;
        _asksThisSet[!higher] = asked + 1;
        final intro = asked < introAsksPerCharacter;
        return higher
            ? (intro
                  ? VoiceLine.hlClefSlideHighUp
                  : VoiceLine.hlClefPutHighOnTop)
            : (intro
                  ? VoiceLine.hlPiperSlideLowDown
                  : VoiceLine.hlPiperPutLowAtBottom);
    }
  }

  /// A0's sign-off, by the character who did NOT open the round, so both
  /// voices are heard each round (rule 12).
  SpokenLine get _signOffLine => _currentPromptIndex.isEven
      ? VoiceLine.hlPiperYouDidIt
      : VoiceLine.hlClefYouDidIt;

  void _cancelVoiceTimers() {
    _tapNarrationTimer?.cancel();
    _tapNarrationTimer = null;
    _stallTimer?.cancel();
    _stallTimer = null;
    _observeTapSerial++;
  }

  /// Speak [caption] and only start the note pair once it's actually
  /// finished — see [AudioController.playVoiceLineAndAwait]. Without this,
  /// the notes started over the top of the still-speaking prompt (Trello
  /// card KOuemvVs); [_runIntro]'s own per-note narration (Observe) doesn't
  /// go through here, since [_startRound] never sets a top-level
  /// [_activeCaption] for Observe.
  Future<void> _playCaptionThenIntro(int token, SpokenLine caption) async {
    await _speak(token, caption);
    if (token != _roundToken) return;
    await _runIntro(token);
  }

  /// Play the pair through, cancellable via [_roundToken]. In Observe,
  /// this always runs to completion (taps never cut it short); in
  /// Participate/Trigger, [tapInstrument] cancels it early.
  Future<void> _runIntro(int token) async {
    final prompt = currentPrompt;
    if (prompt == null) return;

    _introPlaying = true;
    _bothNotesHeard = false;
    _cancelTapRingTimer();
    _playingIndex = 0;
    // Observe narrates each note, AFTER it (rule 4): "That sounds high."
    // then "And that sounds low." — the second continues the first, in the
    // other character's voice, and each pole only in its owner's.
    final observe = agencyStage == AgencyStage.observe;
    final firstLine = prompt.leftIsHigher
        ? VoiceLine.hlClefThatSoundsHigh
        : VoiceLine.hlPiperThatSoundsLow;
    final secondLine = prompt.leftIsHigher
        ? VoiceLine.hlPiperAndThatSoundsLow
        : VoiceLine.hlClefAndThatSoundsHigh;

    // Long enough for the first sample to decay before the splice into the
    // second note — see the original High/Low implementation notes
    // (Trello card 57/58). The second note's wait mirrors it (Trello card
    // 97): `playAssetForScale` only awaits the sample *starting*, so
    // without it the right-hand instrument's "I'm sounding" glow was
    // cleared before a frame had painted it.
    if (!await _presentSide(
      token,
      leftInstrument,
      prompt.firstMidi,
      observe ? firstLine : null,
    )) {
      return;
    }

    _cancelTapRingTimer();
    _playingIndex = 1;
    if (!await _presentSide(
      token,
      rightInstrument,
      prompt.secondMidi,
      observe ? secondLine : null,
    )) {
      return;
    }

    // Three-note rounds (card 233, Decide only): the third, unnarrated.
    if (prompt.isThreeNote) {
      _cancelTapRingTimer();
      _playingIndex = 2;
      if (!await _presentSide(
        token,
        prompt.instrumentAt(2),
        prompt.midiAt(2),
        null,
      )) {
        return;
      }
    }

    _bothNotesHeard = true;
    _finishIntro(token);
  }

  /// The intro presenting one instrument: its note, then the ring wait.
  /// False if the round was superseded meanwhile.
  ///
  /// A SHORT sound is played as [StrikeFigure] — three strikes, a beat
  /// apart — and a long one once; which is which is measured
  /// ([HighLowInstrument.introStrikes]), never named. A child's own tap
  /// still plays once ([_soundTap]).
  ///
  /// [line] is Observe's narration: TALK IN THE GAPS, NEVER OVER THE SOUND
  /// (voice rule 4). It starts once the note has finished — the sample's
  /// length after the strike, or after the LAST of three — and the
  /// next instrument waits until the line has finished, so it never lands
  /// across the strikes nor runs into the next note.
  Future<bool> _presentSide(
    int token,
    HighLowInstrument instrument,
    int midi,
    SpokenLine? line,
  ) async {
    final strikes = instrument.introStrikes;
    notifyListeners();
    final path = instrument.assetPathForMidi(midi);
    for (var i = 0; i < strikes; i++) {
      if (i > 0) {
        await _delay(StrikeFigure.spacing);
        if (token != _roundToken) return false;
      }
      await _audio.playAssetForScale(path);
      if (token != _roundToken) return false;
    }
    if (line != null) {
      // After the LAST strike has rung out too: three strikes stretch the
      // sound, and the line waits for all of it.
      await _delay(_noteSoundLength);
      if (token != _roundToken) return false;
      _activeCaption = line;
      await _speak(token, line);
      if (token != _roundToken) return false;
      await _delay(_afterLineGap);
    } else {
      await _delay(_noteRingDuration);
    }
    return token == _roundToken;
  }

  void _finishIntro(int token) {
    if (token != _roundToken) return;
    _introPlaying = false;
    _playingIndex = null;
    _status = GameStatus.awaitingInput;

    // Fresh 6-second window every time a round becomes actionable — the
    // very first time, and again after every retry's re-listen (Trello
    // card 5tdMOMh3: secondary guidance never appears immediately, only
    // once the child's had a real chance to try). Only Participate has
    // anything to reveal after the wait any more — A0/A2's own six-second
    // nudge died with the timed move-on control (Trello card xpAkja5b) —
    // so nothing schedules the timer at those stages at all now.
    _nudgeVisible = false;
    _cancelNudgeTimer();
    if (agencyStage == AgencyStage.explore) {
      _nudgeTimer = Timer(const Duration(seconds: 6), () {
        if (token != _roundToken) return;
        _nudgeVisible = true;
        notifyListeners();
      });
      _armStall();
    }

    notifyListeners();
  }

  /// (Re)starts A1's stall wait — see [stallDelay]. Once spoken, never again
  /// this round.
  void _armStall() {
    _stallTimer?.cancel();
    _stallTimer = null;
    if (agencyStage != AgencyStage.explore || _stallSpoken) return;
    final token = _roundToken;
    _stallTimer = Timer(stallDelay, () {
      _stallTimer = null;
      if (token != _roundToken || !bubblesActive) return;
      // Never over a sound or a line (rule 4): a tap rings for
      // [_noteRingDuration], far inside the wait, and a nudge in progress
      // means the child was just answered.
      if (_playingIndex != null || _considering || _speakingLine != null) {
        return;
      }
      _stallSpoken = true;
      unawaited(
        _speak(
          token,
          _shared(SharedVoiceLine.stall(piper: targetCharacterIsPiper)),
        ),
      );
    });
  }

  /// A tap on an instrument always plays that instrument's note — pure
  /// exploration at every stage, never a right/wrong verdict the way a
  /// Trigger drop's feedback is. But at Observe/Participate a tap also
  /// counts toward that stage's own completion criterion (Trello card
  /// RqdPFKLf) — see the arrow-coverage and cumulative-sparkle branches
  /// below. In Participate/Trigger, a tap during the intro also cuts it
  /// short (a tap must never be swallowed); in Observe the intro keeps
  /// running regardless.
  void tapInstrument(int side) {
    if (_status == GameStatus.notStarted || _status == GameStatus.completed) {
      return;
    }
    final prompt = currentPrompt;
    if (prompt == null) return;

    // INPUT MAY NOT INTERFERE WITH AN ADVANCE ALREADY UNDERWAY (Cooper,
    // 2026-11: a child spamming the right instrument at Explore hung the
    // round — every tap past the fifth re-ran the celebration, which bumped
    // the round token and so cancelled the advance the fifth had scheduled).
    // Once the round is resolved and on its way out, a tap still plays the
    // instrument — the apparatus answers honestly when touched (card 212) —
    // but it counts for nothing: no scoring, no criterion, no narration, no
    // intro cut, nothing that touches the advance. At Observe nothing is
    // underway until the arrow is pressed, so tapping stays fully live
    // before that.
    if (advanceUnderway) {
      // Observe's flight (card 231): taps are IGNORED while it runs — not
      // queued, not sounded; the landing notes are the sound to hear.
      if (isObserveFlying) return;
      _soundTap(side, prompt);
      return;
    }

    // A child's tap is never swallowed, and it silences whatever was being
    // said: nothing plays over a line (rule 4).
    _audio.stopCurrentClip();

    // At A1/A2 a tap during the cue or the notes cuts them short.
    if ((_introPlaying || _status == GameStatus.playing) &&
        agencyStage != AgencyStage.observe) {
      _waitedForPlaythrough = false;
      _audio.stopCurrentNote();
      _cancelPendingTimer(); // the note-gap wait, if that's where this landed
      // Bump the token first so the intro's in-flight `_runIntro` (still
      // suspended on an `await` somewhere) sees a stale token on its next
      // continuation and bails instead of resuming and clobbering the
      // state `_finishIntro` is about to set.
      final token = ++_roundToken;
      _finishIntro(token);
    }

    // A tap is never the round's answer: at Explore the answer is popping
    // a bubble ([popBubble], card 231), at Decide the first drop
    // ([dropInstrument]); Observe has no answer at all.

    // Observe's per-note narration comes before the arrow-coverage check
    // below so its speaker is already reflected in [_speakingIsPiper] —
    // the interlock in [speakingIsPiper]'s doc comment means a character
    // must never speak and sparkle at the same instant, and Participate's
    // sparkle (below) needs the same ordering.
    if (agencyStage == AgencyStage.observe) {
      // Observe's completion criterion is coverage, not correctness — it
      // has no question to answer, so any tap on a side satisfies it
      // (Trello card RqdPFKLf). Once both sides have been tapped at
      // least once, the earned arrow appears and stays until tapped;
      // never re-hidden by a later tap.
      _tappedSidesObserve.add(side);
      if (!isObserveFlying) _observeTapSequence.add(side);
      if (!_showArrow && _tappedSidesObserve.length >= 2) _showArrow = true;
    }
    if (agencyStage == AgencyStage.explore) _armStall();
    // Explore (card 231): a tap ONLY plays the instrument — it is listening.
    // The answer is popping a bubble ([popBubble]); the old repeated-tap
    // resolution (five correct taps, the per-tap sparkle, the five-tap
    // nudge) is retired with it.

    _soundTap(side, prompt);
    // Named only after its note has sounded (rule 4) — so the note first.
    if (agencyStage == AgencyStage.observe) _narrateObserveTap(side, prompt);
    // Decide: tapping and tapping with no drag starts the ghost (card 158).
    if (agencyStage == AgencyStage.decide) {
      _rescue.tap(debugRoundElapsed ?? _roundClock.elapsed);
    }
  }

  /// Wrong pops in a row before the existing gentle nudge (Cooper,
  /// 2026-11-23: two). WHY TWO WORKS: with TWO bubbles one is right and one
  /// wrong, so two wrong pops in a row means popping the SAME rejected
  /// bubble again — the other option is by definition right. That is
  /// confusion or testing, not bad luck: the pattern rule 2 wants answered.
  ///
  /// ⚠️ ITS LIMIT: with THREE instruments (card 233's T5–T8), two wrong
  /// pops can be two DIFFERENT wrong answers — far more plausibly
  /// exploration. Revisit this number when three-instrument rounds arrive;
  /// do not let it carry over by default.
  static const int nudgeAfterWrongPops = 2;

  /// How long a correct bubble's burst plays before the instrument flies
  /// (8 frames at 65 ms — `AnswerBubble.burstDuration`, checked by test).
  static const Duration bubbleBurst = Duration(milliseconds: 520);

  /// How long the instrument takes to reach its slot (the screen's slide).
  static const Duration bubbleFlight = Duration(milliseconds: 500);

  /// Whether Explore's bubbles can be popped now: only once the intro has
  /// played both sounds (so every pop is a valid answer), and not once the
  /// round is answered.
  bool get bubblesActive =>
      agencyStage == AgencyStage.explore &&
      _status == GameStatus.awaitingInput &&
      _burstSide == null &&
      _dragFeedback != DragFeedback.correct;

  /// Whether Explore's bubbles are on screen: from the moment the round
  /// loads (asleep until [bubblesActive]), until the round is answered —
  /// then only the burst one, while it plays.
  bool get bubblesShown =>
      agencyStage == AgencyStage.explore &&
      _status != GameStatus.completed &&
      _status != GameStatus.notStarted &&
      _dragFeedback != DragFeedback.correct &&
      _burstSide == null;

  /// The side whose bubble burst (a correct pop), or null.
  int? get burstSide => _burstSide;

  /// Bumped at every wrong pop on [side] — each bump wiggles its bubble.
  int wigglesOf(int side) => _wiggles[side];

  /// Explore's answer (Trello card 231): the child pops the bubble over
  /// [side].
  ///
  /// **The pop is the round's FIRST ANSWER** for tier evidence (Cooper,
  /// 2026-11-22): deliberate, and only possible after both sounds played —
  /// clean evidence, where the first tap was an approximation.
  ///
  /// - **Right:** the bubble bursts, then the instrument flies to its slot
  ///   (the slot appears as it lands) and plays its note on landing.
  /// - **Wrong:** the bubble wiggles and does not burst; the instrument
  ///   never moves; nothing speaks (control of error, card 212). A wrong pop
  ///   counts as Explore's wrong attempt for agency (two or fewer per round
  ///   still qualifies). Two wrong pops in a row — a pattern, never one —
  ///   get the existing gentle nudge; no new lines.
  void popBubble(int side) {
    if (!bubblesActive) return;
    final prompt = currentPrompt;
    if (prompt == null) return;
    final correct = side == prompt.answerSide;
    // A pop is the child's: it silences whatever was being said (rule 4).
    _audio.stopCurrentClip();
    _firstResponseSide ??= side;
    _firstResponseCorrect ??= correct;
    _firstResponseHeardBothNotes ??= _bothNotesHeard;
    if (correct) {
      _stopConsidering();
      _stallTimer?.cancel();
      _burstSide = side;
      _wrongPopStreak = 0;
      notifyListeners();
      final token = _roundToken;
      _schedule(bubbleBurst, () {
        if (token != _roundToken) return;
        _celebrateCorrect(side);
        final landing = _roundToken;
        _landingNoteTimer?.cancel();
        _landingNoteTimer = Timer(bubbleFlight, () {
          _landingNoteTimer = null;
          if (landing != _roundToken) return;
          final instrument = prompt.instrumentAt(side);
          final midi = prompt.midiAt(side);
          unawaited(
            _audio.playAssetForScale(instrument.assetPathForMidi(midi)),
          );
        });
      });
      return;
    }
    _wrongTapCount++;
    _wiggles[side]++;
    _wrongPopStreak++;
    if (_wrongPopStreak == nudgeAfterWrongPops) {
      unawaited(
        _considerWhileNudging(
          _roundToken,
          _shared(SharedVoiceLine.hmm(piper: targetCharacterIsPiper)),
        ),
      );
    }
    _armStall();
    notifyListeners();
  }

  /// The round is resolved and leaving: a correct answer's celebration is
  /// running, or Observe's arrow has sent the instruments flying. See
  /// [tapInstrument].
  bool get advanceUnderway =>
      _dragFeedback == DragFeedback.correct || isObserveFlying;

  /// A0: the tapped note is named AFTER it has sounded (rule 4) — then, once
  /// the arrow is earned, the sign-off, once a round. Not while the round's
  /// own opening or narrated pair is playing (that narrates itself), and a
  /// newer tap drops this one's lines.
  void _narrateObserveTap(int side, HighLowPrompt prompt) {
    final serial = ++_observeTapSerial;
    _tapNarrationTimer?.cancel();
    _tapNarrationTimer = null;
    if (_status == GameStatus.playing) return;
    final token = _roundToken;
    final line = side == prompt.higherSide
        ? VoiceLine.hlClefThatSoundsHigh
        : VoiceLine.hlPiperThatSoundsLow;
    _tapNarrationTimer = Timer(_noteSoundLength, () async {
      _tapNarrationTimer = null;
      if (token != _roundToken || serial != _observeTapSerial) return;
      if (isObserveFlying) return;
      _activeCaption = line;
      await _speak(token, line);
      if (token != _roundToken || serial != _observeTapSerial) return;
      if (!_showArrow || _signOffSpoken || isObserveFlying) return;
      _signOffSpoken = true;
      await _speak(token, _signOffLine);
    });
  }

  /// What a tap sounds like, and nothing else: the instrument plays its note
  /// and rings. Never touches scoring or advancement.
  void _soundTap(int side, HighLowPrompt prompt) {
    _playingIndex = side;
    notifyListeners();

    final instrument = prompt.instrumentAt(side);
    final midi = prompt.midiAt(side);
    unawaited(_audio.playAssetForScale(instrument.assetPathForMidi(midi)));

    // Ring for as long as the scripted cue does, not for however long
    // playback takes to *start* — see [_tapRingTimer]. A newer tap
    // restarts the ring; anything else that takes over [_playingIndex]
    // cancels it.
    _cancelTapRingTimer();
    _tapRingTimer = Timer(_noteRingDuration, () {
      _tapRingTimer = null;
      if (_playingIndex == side) {
        _playingIndex = null;
        notifyListeners();
      }
    });
  }

  /// Trigger-only: the child drags the instrument on [side] onto the
  /// centered character (see [targetCharacterIsPiper]). Never a failure
  /// state — a wrong drop just retries with a fresh listen. [side]
  /// identifies which instrument was dragged, not where it landed — since
  /// 2026-09's reversal the character is the single fixed target, so
  /// there's nowhere else a drop could land (see HighLowScreen's single,
  /// screen-spanning drop zone).
  ///
  /// A drop is a child action, so it always overrides whatever's currently
  /// happening — a pending retry replay, its "try again" voice line, or the
  /// note pair mid-playback — rather than being swallowed while an
  /// animation or sound finishes (Trello card jmuMDPcT). See [canDrop] for
  /// the one exception (a round already answered correctly).
  void dropInstrument(int side) {
    if (!canDrop) return;
    if (_dragFeedback == DragFeedback.correct) return;
    final prompt = currentPrompt;
    if (prompt == null) return;
    dragStarted();

    _audio.stopCurrentNote();
    _audio.stopCurrentClip();
    _cancelPendingTimer();
    _introPlaying = false;
    _cancelTapRingTimer();
    _playingIndex = null;

    _firstResponseSide ??= side;
    _firstResponseCorrect ??= side == prompt.answerSide;
    _firstResponseHeardBothNotes ??= _bothNotesHeard;

    if (side == prompt.answerSide) {
      _celebrateCorrect(side);
    } else {
      _wrongTapCount++;
      final token = ++_roundToken;
      _lastDropSide = side;
      _cancelNudgeTimer();
      _nudgeVisible = false;
      _dragFeedback = DragFeedback.retry;
      // A single wrong drop says nothing: the instrument slides back, the
      // apparatus tells the truth (rules 1 and 2). Two in a row — a pattern
      // — bring "Hmm" from the asking character.
      _wrongDropStreak++;
      final SpokenLine? nudge = _wrongDropStreak >= nudgeAfterWrongDrops
          ? _shared(SharedVoiceLine.hmm(piper: targetCharacterIsPiper))
          : null;
      if (nudge != null) _wrongDropStreak = 0;
      _status = GameStatus.showingFeedback;
      notifyListeners();

      unawaited(_playRetryThenIntro(token, prompt, nudge));
    }
  }

  /// Resolve this round as correct and advance after a short celebration
  /// — shared by an organic Trigger drop and Participate's
  /// five-cumulative-correct-taps gate (Trello card RqdPFKLf). The
  /// instrument visibly traveling to the character (rather than just
  /// pulsing in place) is a Trigger-only distinction the screen makes on
  /// its own, from [agencyStage] and [dragFeedback]/[lastDropSide] — not
  /// something this method needs to know about.
  void _celebrateCorrect(int side) {
    final prompt = currentPrompt;
    if (prompt == null) return;
    // Once per round: a second call would bump the token and cancel the
    // advance already scheduled (the spam-tap hang).
    if (_dragFeedback == DragFeedback.correct) return;
    _cancelNudgeTimer();
    _cancelVoiceTimers();
    _nudgeVisible = false;
    final token = ++_roundToken;
    _lastDropSide = side;
    _dragFeedback = DragFeedback.correct;
    _status = GameStatus.showingFeedback;
    _audio.playSfx(SfxType.correct);
    _recordRoundResult();
    notifyListeners();

    // Explore's popped instrument sounds as it lands; the next round's cue
    // waits for that note to finish (rule 4), as Loud or Quiet's does.
    final dwell = agencyStage == AgencyStage.explore
        ? bubbleFlight + _noteSoundLength
        : const Duration(milliseconds: 1200);
    _schedule(dwell, () {
      if (token != _roundToken) return;
      _advanceOrComplete();
    });
  }

  /// How long a wrong drop's feedback (the shake, the retry line) stays on
  /// screen at minimum, even if the retry line itself is shorter or
  /// missing — see [_playRetryThenIntro].
  static const Duration _retryFeedbackMinimum = Duration(milliseconds: 1400);

  /// Speak [retryLine] to full completion (or [_retryFeedbackMinimum],
  /// whichever is longer) before moving on to the round's own cue and
  /// replaying the notes. This used to fire the retry line and move on
  /// after a flat, guessed 1400ms regardless of the line's real length —
  /// exactly the trap [_playCaptionThenIntro] already avoids for the
  /// round-start cue — so a longer retry recording got cut off by
  /// `giveMeHigh`/`giveMeLow` (then named `putMeOnHigh`/`putMeOnLow`)
  /// starting over the top of it (Trello —
  /// "Clef's audio file keeps getting cut off"). Waiting for the longer of
  /// the two keeps the existing minimum dwell time for the shake/feedback
  /// when the line is short (or the asset's missing, in which case
  /// [AudioController.playVoiceLineAndAwait] resolves immediately) while
  /// letting a longer line actually finish.
  Future<void> _playRetryThenIntro(
    int token,
    HighLowPrompt prompt,
    SpokenLine? retryLine,
  ) async {
    await Future.wait([
      if (retryLine != null) _speak(token, retryLine),
      _delay(_retryFeedbackMinimum),
    ]);
    if (token != _roundToken) return;
    _dragFeedback = DragFeedback.none;
    _activeCaption = _roundCueLine;
    _status = GameStatus.playing;
    notifyListeners();
    await _playCaptionThenIntro(token, _activeCaption!);
  }

  /// Records the current round. A [skipped] round (the adult's Skip) is
  /// logged as its own event but never scored — see
  /// [RoundInstrumentation.skipped].
  void _recordRoundResult({
    List<int> observeFlightOrder = const [],
    bool skipped = false,
    bool leftSet = false,
  }) {
    final prompt = currentPrompt;
    if (prompt == null) return;
    _roundRecorded = true;
    if (!skipped && !leftSet) {
      _results.add(PromptResult(prompt: prompt, isCorrect: true));
    }
    _instrumentation.add(
      RoundInstrumentation(
        durationMs: _roundClock.elapsedMilliseconds,
        promptNumber: prompt.promptNumber,
        waitedForPlaythrough: _waitedForPlaythrough,
        firstResponseCorrect: _firstResponseCorrect,
        notesHeardBeforeFirstResponse: _firstResponseHeardBothNotes,
        listenAgainCount: _listenAgainCount,
        correctTapCount: _correctTapCumulative,
        wrongTapCount: _wrongTapCount,
        observeTapSequence: List.unmodifiable(_observeTapSequence),
        observeFlightOrder: observeFlightOrder,
        skipped: skipped,
        leftSet: leftSet,
        missedDropDistances: List.unmodifiable(_missedDrops),
        ghostShown: _rescue.shown,
      ),
    );
  }

  /// Every drag this round released too far from the slot to land — see
  /// [RoundInstrumentation.missedDropDistances].
  final List<double> _missedDrops = [];
  List<double> get missedDrops => List.unmodifiable(_missedDrops);

  /// A drag released too far from the tree slot to land (card 221) —
  /// [distance] in points from the instrument's centre to the slot's edge.
  /// Not a wrong answer: nothing is scored and nothing on screen changes.
  /// Recorded with the round and printed (no persisted log yet, card 128),
  /// so the accept radius can be set from real releases.
  void missDrop(int side, double distance) {
    if (!canDrop) return;
    dragStarted();
    _missedDrops.add(distance);
    debugPrint(
      'Missed drop: High vs Low, round ${_currentPromptIndex + 1}, side '
      '$side, ${distance.toStringAsFixed(0)} pt from the slot',
    );
  }

  /// The child left the set with the close (Trello card 196): its own
  /// event, distinct from finishing the set and from the adult's [escape].
  /// The round in progress is recorded as left (unless it was already
  /// recorded), never scored. No persisted tracking log exists yet (card
  /// 128), so the event is also [debugPrint]ed — as agency changes are —
  /// rather than lost when the screen closes.
  void leaveSet() {
    if (_status == GameStatus.completed || _status == GameStatus.notStarted) {
      return;
    }
    _audio.stopCurrentNote();
    if (!_roundRecorded) _recordRoundResult(leftSet: true);
    debugPrint(
      'Left the set via close: High vs Low, ${agencyStage.label}, '
      'round ${_currentPromptIndex + 1} of $totalPrompts',
    );
  }

  /// The child tapped a character: replay the round (Trello card 195, which
  /// retired the Listen Again button — tap anything and it makes its own
  /// sound). **The character speaks first, then the notes**: on a replay
  /// the child already knows notes are coming; what helps first is what
  /// they were asked.
  ///
  /// Only the asking character says the cue. The other one doesn't repeat
  /// it — a low-pole instruction in Clef's high voice would blur the pitch
  /// gap between the two voices, which is itself a picture of the concept
  /// (CHARACTER_VOICES.md) — so a tap on her goes straight to the notes
  /// (the giggle it once played is retired, and was never recorded, so no
  /// pause is lost). In Observe each opening suits either character, so the
  /// tapped one says her own, then the narrated pair.
  ///
  /// Always available except while a correct answer celebrates or the game
  /// is over.
  Future<void> tapCharacter({required bool piper}) async {
    if (_status == GameStatus.completed ||
        _status == GameStatus.showingFeedback) {
      return;
    }
    _listenAgainCount++;
    final token = ++_roundToken;
    _cancelVoiceTimers();
    _audio.stopCurrentNote();
    _status = GameStatus.playing;
    notifyListeners();
    final SpokenLine? line = agencyStage == AgencyStage.observe
        ? (piper ? VoiceLine.hlPiperTapBoth : VoiceLine.hlClefTapBoth)
        : (_roundCueLine?.isPiper == piper ? _roundCueLine : null);
    if (line != null) {
      _activeCaption = line;
      await _speak(token, line);
      if (token != _roundToken) return;
    }
    await _runIntro(token);
  }

  /// The adult's persistent skip (Trello card xpAkja5b, "Two controls:
  /// the adult's persistent skip, and the child's earned arrow") —
  /// immediate, no resolution, no correct answer shown, visible every
  /// stage and every phase, never gated behind a criterion of any kind.
  /// "We're moving on regardless" — the escape valve for a child who
  /// can't or won't reach whatever the stage actually asks for, which is
  /// exactly what lets the child's own control ([tapArrow]) stay
  /// strictly earned. This is the control the header's Skip pill calls.
  ///
  /// [endSet]: inside a stone a skip ends this game's share at once (card
  /// 224) — the stone moves to its next game and sends this one's unplayed
  /// rounds to the back. No reward sound: nothing was finished.
  void escape({bool endSet = false}) {
    if (_status == GameStatus.completed) return;
    _audio.stopCurrentNote();
    _audio.stopCurrentClip();
    _cancelPendingTimer();
    _cancelNudgeTimer();
    _cancelVoiceTimers();
    _cancelTapRingTimer();
    _cancelObserveFlightTimer();

    // Logged as a skip — its own event, never scored (Trello card 173,
    // decided 2026-10-12). Not if this round was already recorded (a skip
    // during a correct drop's celebration), or it would be logged twice.
    if (!_roundRecorded) _recordRoundResult(skipped: true);
    if (endSet) {
      _completeGame(quietly: true);
    } else {
      _advanceOrComplete();
    }
  }

  /// The child's earned arrow (Trello card xpAkja5b) — Observe only,
  /// reachable once [showArrow] is true. Unlike [_celebrateCorrect],
  /// Observe has no target to demonstrate (there's no question a
  /// correct/wrong verdict could attach to), so this just records the
  /// round as complete and advances — no sparkle, no note replay, no
  /// travel animation. Modelled on Duolingo ABC: the child decides when
  /// they're done, once they've done the thing that earns the choice.
  void tapArrow() {
    if (!showArrow || isObserveFlying) return;
    final prompt = currentPrompt;
    if (prompt == null) return;
    // The landing notes are the sound now: the sign-off, if still speaking,
    // stops.
    _audio.stopCurrentClip();
    _cancelVoiceTimers();
    _audio.playSfx(SfxType.correct);
    if (observeFlight) {
      _startObserveFlight(prompt);
      return;
    }
    _recordRoundResult();
    _advanceOrComplete();
  }

  /// Seconds per instrument's flight, on the fake clock in tests. A guess, to be
  /// set by feel once the flight is on a device.
  static const observeFlightStepDuration = Duration(milliseconds: 900);

  /// How long both instruments rest on the tree after the last one lands,
  /// before the next round replaces the scene. Without it the highest one
  /// would be swept away the instant it arrived, and the card's point — that
  /// the last thing the child watches is the highest one rising to the top —
  /// would be lost. The same dwell a correct drop gets. A guess, like
  /// [observeFlightStepDuration].
  ///
  /// At least a note's length (1.65 s, was 1.2 s): the last landing note must
  /// finish before the next round opens with a line (voice rule 4).
  static const observeFlightHold = Duration(milliseconds: 1650);

  void _startObserveFlight(HighLowPrompt prompt) {
    // Lowest pitch first. The sides' own midis come from the prompt; equal
    // pitches cannot happen (the two notes are always different).
    _observeFlightPlan = prompt.firstMidi <= prompt.secondMidi
        ? [0, 1]
        : [1, 0];
    _observeFlightStep = 0;
    _scheduleObserveFlightStep(_roundToken);
    notifyListeners();
  }

  void _scheduleObserveFlightStep(int token) {
    _observeFlightTimer?.cancel();
    _observeFlightTimer = Timer(observeFlightStepDuration, () {
      _observeFlightTimer = null;
      if (token != _roundToken) return;
      // The instrument that just arrived plays its note AS IT LANDS (card
      // 231): the moment "high sound" and "top of the tree" are welded
      // together.
      final prompt = currentPrompt;
      final landed = _observeFlightPlan![_observeFlightStep];
      if (prompt != null) {
        final instrument = prompt.instrumentAt(landed);
        final midi = prompt.midiAt(landed);
        unawaited(_audio.playAssetForScale(instrument.assetPathForMidi(midi)));
      }
      _observeFlightStep++;
      if (_observeFlightStep < _observeFlightPlan!.length) {
        _scheduleObserveFlightStep(token);
        notifyListeners();
        return;
      }
      // Every instrument has landed: hold them there for a beat, then record
      // the round, with the flight order on the record so it can be read
      // back later, and advance.
      notifyListeners();
      _observeFlightTimer = Timer(observeFlightHold, () {
        _observeFlightTimer = null;
        if (token != _roundToken) return;
        _recordRoundResult(
          observeFlightOrder: List.unmodifiable(_observeFlightPlan!),
        );
        _observeFlightPlan = null;
        _advanceOrComplete();
      });
    });
  }

  void _cancelObserveFlightTimer() {
    _observeFlightTimer?.cancel();
    _observeFlightTimer = null;
    _observeFlightPlan = null;
    _observeFlightStep = 0;
  }

  /// Advance to the next round, or finish the session on the last one —
  /// shared by [escape] (no scoring), [tapArrow] (already recorded as
  /// complete by the caller), and [_celebrateCorrect]'s own scheduled
  /// callback (also already recorded). Never records anything itself;
  /// callers that need a result logged do so before calling this.
  void _advanceOrComplete() {
    if (_currentPromptIndex < totalPrompts - 1) {
      _currentPromptIndex++;
      _startRound();
    } else {
      _completeGame();
    }
  }

  void _completeGame({bool quietly = false}) {
    _roundToken++;
    _cancelPendingTimer();
    _cancelNudgeTimer();
    _cancelVoiceTimers();
    _cancelTapRingTimer();
    _cancelObserveFlightTimer();
    _status = GameStatus.completed;
    if (!quietly) _audio.playSfx(SfxType.reward);
    notifyListeners();
  }

  /// Reset the game to play again.
  void reset() {
    _roundToken++;
    _cancelPendingTimer();
    _cancelNudgeTimer();
    _cancelTapRingTimer();
    _cancelObserveFlightTimer();
    _status = GameStatus.notStarted;
    _prompts = [];
    _currentPromptIndex = 0;
    _results.clear();
    _instrumentation.clear();
    _activeCaption = null;
    _correctTapCumulative = 0;
    _wrongTapCount = 0;
    _tappedSidesObserve.clear();
    _observeTapSequence.clear();
    _roundRecorded = false;
    _showArrow = false;
    _signOffSpoken = false;
    _asksThisSet.clear();
    _nudgeVisible = false;
    _speakingIsPiper = null;
    _stopConsidering();
    notifyListeners();
  }

  PromptResult? get lastResult => _results.isNotEmpty ? _results.last : null;

  @override
  void dispose() {
    _roundToken++;
    // A line must not follow the child out of the game.
    _audio.stopCurrentClip();
    _cancelPendingTimer();
    _cancelNudgeTimer();
    _cancelVoiceTimers();
    _cancelTapRingTimer();
    _cancelObserveFlightTimer();
    _stopConsidering();
    _landingNoteTimer?.cancel();
    _rescue.dispose();
    super.dispose();
  }
}
