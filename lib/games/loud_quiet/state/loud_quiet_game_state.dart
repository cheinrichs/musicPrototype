import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../drag_rescue.dart';
import '../../../audio/audio_controller.dart';
import '../../../audio/shared_voice_line.dart';
import '../../../audio/sfx_type.dart';
import '../../../audio/spoken_line.dart';
import '../../../audio/strike_figure.dart';
import '../../../audio/voice_line.dart';
import '../../../models/agency_stage.dart';
import '../../../models/game_status.dart';
import '../../../models/round_order.dart';
import '../../../models/round_set_length.dart';
import '../../high_low/models/round_instrumentation.dart';
import '../models/dynamic_ladder.dart';
import '../models/loud_quiet_round.dart';

/// What a Decide drop is showing: nothing, a correct landing, or a gentle
/// "not that one" settling back.
enum LoudQuietDrop { none, correct, retry }

/// One complete needle gesture (Trello card 208): out to [position] — 0
/// rest at the quiet end, 1 the loud end — wobbling on arrival, and home
/// to rest within [length], the sound's real length. [serial] tells a new
/// gesture from the last, so the same instrument tapped twice swings twice.
class NeedleSwing {
  final double position;
  final Duration length;
  final int serial;

  const NeedleSwing({
    required this.position,
    required this.length,
    required this.serial,
  });
}

/// The Loud or Quiet game (Trello card 162): the same three agency levels as
/// High vs Low, about loudness instead of pitch.
///
/// - **Observe:** two sounds play; the child taps each as often as they like;
///   the needle swings to how loud each one is; the earned arrow sends both
///   flying onto the meter, quiet one first, each sounding as it lands
///   ([observeFlightPlan], as High vs Low's flight to the tree).
/// - **Explore:** the round asks for the loud (Clef) or the quiet (Piper)
///   one. A tap only listens; the answer is popping the bubble over an
///   instrument ([popBubble], card 231, as High vs Low). No failure state.
/// - **Decide:** drag the asked-for one to its end of the dial — loud to the
///   far side, quiet to the near side.
///
/// **Built directly, not on a shared template** (card 162: extract one from
/// two real examples). Parallels to `HighLowGameState`, to compare when that
/// happens: the round token, the status machine, the earned arrow, Explore's
/// six-second guidance and stall nudge, "Hmm" on a pattern, the per-stage
/// cues (intro then after), the thinking pose while a nudge plays, the skip
/// logged as its own event, Explore's bubbles and Observe's flight (card
/// 231), and [RoundInstrumentation] (borrowed as-is).
///
/// **The needle answers every sound it is free to show** (Trello card 208):
/// the round's own playback and every tap, each a complete gesture — swing
/// out to that sound's level, wobble, home to rest at the quiet end, timed
/// to the sample's real length — see [needleSwing]. At Decide the dial is
/// locked ([dialLocked]) until the correct drop opens it and the needle
/// sweeps while that instrument plays.
///
/// **The characters speak the Voice Lines Doc** (wired 2026-12-01): each
/// round's cue before its sounds, A0's narration after each sound, and
/// nothing over a sound or over another line (rule 4) — see [_cueForRound].
class LoudQuietGameState extends ChangeNotifier {
  LoudQuietGameState({
    AudioController? audio,
    math.Random? random,
    this.roundSetLength = RoundSetLength.standard,
    int? totalPrompts,
    this.agencyStage = AgencyStage.observe,
    this.ladder = DynamicLadder.standard,
    this.step = 0,
    this.roundOrder = RoundOrder.blocked,
  }) : _audio = audio ?? AudioController.instance,
       _random = random ?? math.Random(),
       _totalPromptsOverride = totalPrompts;

  final AudioController _audio;
  final math.Random _random;

  /// The shared per-agency round count (Trello card 196) — never a literal
  /// in this game. The screen passes the live setting. Settable before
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

  /// Settable before [startGame], like High vs Low's.
  AgencyStage agencyStage;
  RoundOrder roundOrder;

  /// Loud or Quiet's own ladder — dynamic distance (card 220), never High
  /// vs Low's concept tiers — and the step this set plays at (an index into
  /// it; clamped onto it, so a ladder of any length works). Settable before
  /// [startGame].
  DynamicLadder ladder;
  int step;

  /// The step actually played: [step], brought down to what [agencyStage]
  /// can reach (no three-instrument round below Decide — none at Observe in
  /// either game), on every path, as High vs Low clamps its tiers.
  int get playedStep => ladder.clampedTo(step, agencyStage);

  /// A sample's length when audio can't say (it isn't running, as in
  /// tests): about what the note samples measure.
  static const fallbackNoteLength = Duration(milliseconds: 1650);

  /// How long each sound is left to ring before the next, as in High vs Low.
  static const noteGap = Duration(milliseconds: 2300);

  /// How long a correct answer celebrates before the next round.
  static const celebration = Duration(milliseconds: 1200);

  /// The least time a "not that one" shows, as a wrong drop does on the tree.
  static const retryMinimum = Duration(milliseconds: 1400);

  /// When Explore's parent guidance arrives, as on High vs Low.
  static const guidanceDelay = Duration(seconds: 6);

  /// How long a correct bubble's burst plays before the instrument flies
  /// (8 frames at 65 ms — `AnswerBubble.burstDuration`, checked by test).
  /// The same as High vs Low's.
  static const bubbleBurst = Duration(milliseconds: 520);

  /// How long a popped instrument takes to reach its end of the dial. It
  /// sounds as it lands.
  static const bubbleFlight = Duration(milliseconds: 500);

  /// Wrong pops in a row before the gentle nudge — two, as High vs Low
  /// (Cooper, 2026-11-23). Explore here is always two instruments (none has
  /// three below Decide), so two wrong pops in a row means popping the SAME
  /// rejected bubble again: a pattern, never bad luck.
  static const nudgeAfterWrongPops = 2;

  /// Each instrument's flight onto the meter at Observe, as High vs Low's
  /// flight to the tree.
  static const observeFlightStepDuration = Duration(milliseconds: 900);

  /// The least time both rest on the meter after the last lands, before the
  /// next round — longer if the loud one is still sounding, so its needle
  /// gesture is never cut off.
  static const observeFlightHold = Duration(milliseconds: 1200);

  /// Each character's intro-line rounds per set at A1 and A2 before the
  /// after line, as High vs Low's. ⚠️ A starting value for Cooper.
  static const int introAsksPerCharacter = 1;

  /// A1's stall nudge, as High vs Low's: once a round, after this long with
  /// the bubbles awake and nothing done. ⚠️ A starting value.
  static const stallDelay = Duration(seconds: 8);

  /// Wrong drops in a row at A2 before "Hmm" — a pattern, never one error.
  static const nudgeAfterWrongDrops = 2;

  /// The pause after a narration line before the next sound.
  static const afterLineGap = Duration(milliseconds: 400);

  SpokenLine? _roundCueLine;
  final Map<bool, int> _asksThisSet = {};
  SpokenLine? _speakingLine;
  Timer? _stallTimer;
  bool _stallSpoken = false;
  int _wrongDropStreak = 0;
  bool _signOffSpoken = false;
  int _observeTapSerial = 0;
  Timer? _tapNarrationTimer;

  /// A0: how many times each side has been tapped this round — the first
  /// tap is named, the second gets the occasional reactive line.
  final Map<int, int> _observeTaps = {};

  /// The line being spoken, or null.
  SpokenLine? get speakingLine => _speakingLine;

  /// Who is speaking now: Piper (true), Clef (false), or nobody (null).
  bool? get speakingIsPiper => _speakingLine?.isPiper;

  /// Bumped at every line, so the mouth restarts on a new one.
  int get speakingGeneration => _speakingGeneration;
  int _speakingGeneration = 0;

  final List<LoudQuietRound> _rounds = [];
  int _index = 0;
  GameStatus _status = GameStatus.notStarted;
  int _token = 0;
  Timer? _timer;
  Timer? _guidanceTimer;
  Timer? _ringTimer;
  Timer? _consideringTimer;
  Timer? _retryTimer;

  int? _playingIndex;
  NeedleSwing? _swing;
  int _swingSerial = 0;
  final Set<int> _heard = {};
  final List<int> _tapSequence = [];
  bool _showArrow = false;
  int _wrongTaps = 0;

  /// Every side whose sound has played in full this round — by the round's
  /// own playthrough or the child's tap. Explore's bubbles wake only once
  /// it holds every side: no answer before listening (card 231).
  final Set<int> _heardSides = {};

  // Explore's bubbles (card 231). See [popBubble].
  int? _burstSide;
  final List<int> _wiggles = [0, 0, 0];
  int _wrongPopStreak = 0;

  // Observe's flight onto the meter. See [tapArrow].
  List<int>? _flightPlan;
  int _flightStep = 0;
  Timer? _flightTimer;
  bool _guidanceVisible = false;
  LoudQuietDrop _drop = LoudQuietDrop.none;
  int? _lastDropSide;
  bool _considering = false;
  int _replays = 0;
  final List<double> _missedDrops = [];
  bool _waitedForPlaythrough = true;
  int? _firstResponseSide;
  bool _roundRecorded = false;
  int _correct = 0;
  final List<RoundInstrumentation> _records = [];

  // ---- reading ----

  GameStatus get status => _status;
  int get currentPromptIndex => _index;
  LoudQuietRound? get currentRound =>
      _index < _rounds.length ? _rounds[_index] : null;

  /// The note-playing ring on an instrument, as on High vs Low.
  int? get playingIndex => _playingIndex;

  /// The needle's latest gesture: every sound the dial is free to show
  /// sends one, and the screen plays it through — swing out, wobble, home
  /// to rest at the quiet end — restarting from wherever the needle is when
  /// a new one arrives (card 208). Null until the first.
  NeedleSwing? get needleSwing => _swing;

  /// Decide's lock over the dial (card 208, Cooper's design): shut while the
  /// child is being asked, so the needle can't give the answer away; opened
  /// by the correct drop, and only by it — a wrong drop leaves it shut, a
  /// wordless "not that one". Observe and Explore have no lock.
  bool get dialLocked =>
      agencyStage == AgencyStage.decide && _drop != LoudQuietDrop.correct;

  /// Observe: the earned arrow, once every instrument has been heard — gone
  /// once it has sent them flying.
  bool get showArrow =>
      agencyStage == AgencyStage.observe && _showArrow && !isObserveFlying;

  /// Observe's flight onto the meter: the sides in the order they fly, the
  /// quiet one first, so the last thing the child watches is the loud one
  /// landing at the loud end. Null when no flight is running.
  List<int>? get observeFlightPlan =>
      _flightPlan == null ? null : List.unmodifiable(_flightPlan!);

  /// Whether the flight is running, including the hold after the last
  /// landing. Skip still works throughout; taps are ignored.
  bool get isObserveFlying => _flightPlan != null;

  /// Where [side] is in the flight: null when none is running; otherwise its
  /// place in [observeFlightPlan] and whether it has left its stump yet.
  ({int order, bool airborne})? observeFlightOf(int side) {
    final plan = _flightPlan;
    if (plan == null) return null;
    final order = plan.indexOf(side);
    return (order: order, airborne: order <= _flightStep);
  }

  /// Whether Explore's bubbles can be popped: only once every sound has been
  /// heard (so every pop follows listening), while the round waits for an
  /// answer, and not once it is answered. Both wake together.
  bool get bubblesActive =>
      agencyStage == AgencyStage.explore &&
      _status == GameStatus.awaitingInput &&
      _heardSides.length >= (currentRound?.sideCount ?? 2) &&
      _burstSide == null &&
      !advanceUnderway;

  /// Whether Explore's bubbles are on screen: from the moment the round
  /// loads, asleep until [bubblesActive] (Cooper, 2026-11-27: visible at
  /// once, inert, then they wake), until the round is answered.
  bool get bubblesShown =>
      agencyStage == AgencyStage.explore &&
      _status != GameStatus.completed &&
      _status != GameStatus.notStarted &&
      _burstSide == null &&
      !advanceUnderway;

  /// The side whose bubble burst (a correct pop), or null.
  int? get burstSide => _burstSide;

  /// Bumped at every wrong pop on [side] — each bump wiggles its bubble.
  int wigglesOf(int side) => _wiggles[side];

  LoudQuietDrop get drop => _drop;
  int? get lastDropSide => _lastDropSide;

  /// Whether the asking character is "considering" — the thinking pose —
  /// while a nudge plays or a wrong drop settles back.
  bool get isConsidering => _considering;

  /// Decide: a drop can land.
  bool get canDrop =>
      agencyStage == AgencyStage.decide &&
      _status != GameStatus.completed &&
      _drop != LoudQuietDrop.correct;

  /// Decide's ghosted drag (card 158, see [DragRescue]): which pass shows
  /// (0 for none), and the side it carries, the correct one on purpose.
  late final DragRescue _rescue = DragRescue(notifyListeners);
  int get ghostPass => _rescue.pass;
  int? get ghostSide => _rescue.pass > 0 ? currentRound?.targetSide : null;

  /// Stands in for the round clock in tests: a Stopwatch doesn't follow the
  /// test's fake clock.
  @visibleForTesting
  Duration? debugRoundElapsed;

  /// The child picked an instrument up: any drag attempt ends the ghost
  /// and keeps it away for the set.
  void dragStarted() => _rescue.dragStarted();

  /// Whether the round asks about the loud pole — Clef's — or the quiet one,
  /// Piper's.
  bool get asksLoud => currentRound?.asksLoud ?? true;

  int get correctCount => _correct;
  List<RoundInstrumentation> get records => List.unmodifiable(_records);

  /// The parent instruction (adult-facing; the child doesn't read).
  String? get captionText {
    final round = currentRound;
    if (round == null) return null;
    final pole = round.asksLoud ? 'loud' : 'quiet';
    return switch (agencyStage) {
      AgencyStage.observe => 'Watch the dial as they tap.',
      AgencyStage.explore => 'Find the $pole one.',
      AgencyStage.decide =>
        round.asksLoud
            ? 'Loud one to the loud end.'
            : 'Quiet one to the quiet end.',
    };
  }

  /// Explore's guidance, six seconds in — beneath the instruction, never
  /// instead of it (card 193).
  String? get guidanceText {
    if (!_guidanceVisible ||
        agencyStage != AgencyStage.explore ||
        _status != GameStatus.awaitingInput) {
      return null;
    }
    // Names no gesture: true for tapping now and for card 231's bubble.
    return 'Listen for the ${asksLoud ? 'loud' : 'quiet'} one.';
  }

  // ---- the session ----

  void startGame() {
    _rounds.clear();
    _setLength = _totalPromptsOverride ?? roundSetLength.lengthFor(agencyStage);
    final half = (totalPrompts + 1) ~/ 2;
    for (var i = 0; i < totalPrompts; i++) {
      final asksLoud = switch (roundOrder) {
        RoundOrder.blocked => i < half,
        RoundOrder.mixed => _random.nextBool(),
      };
      _rounds.add(
        LoudQuietRound.generate(
          ladder: ladder,
          step: playedStep,
          asksLoud: asksLoud,
          random: _random,
        ),
      );
    }
    _index = 0;
    _correct = 0;
    _records.clear();
    _asksThisSet.clear();
    _rescue.startSet();
    _startRound();
  }

  /// Times each round for the per-round log.
  final Stopwatch _roundClock = Stopwatch();

  void _startRound() {
    _roundClock
      ..reset()
      ..start();
    final token = ++_token;
    _cancelTimers();
    _playingIndex = null;
    _heard.clear();
    _tapSequence.clear();
    _showArrow = false;
    _wrongTaps = 0;
    _heardSides.clear();
    _burstSide = null;
    _wiggles.fillRange(0, _wiggles.length, 0);
    _wrongPopStreak = 0;
    _flightPlan = null;
    _flightStep = 0;
    _guidanceVisible = false;
    _drop = LoudQuietDrop.none;
    _lastDropSide = null;
    _considering = false;
    _replays = 0;
    _rescue.startRound();
    _missedDrops.clear();
    _waitedForPlaythrough = true;
    _firstResponseSide = null;
    _roundRecorded = false;
    _stallSpoken = false;
    _wrongDropStreak = 0;
    _signOffSpoken = false;
    _observeTaps.clear();
    _roundCueLine = _cueForRound();
    unawaited(_speakThenPlay(token, _roundCueLine));
  }

  /// This round's cue, by stage (the Voice Lines Doc):
  /// - A0: the opening, alternating by round — Clef first.
  /// - A1: the bubble line for a character's first [introAsksPerCharacter]
  ///   asks this set, then "Pop the bubble on the loud one."
  /// - A2: the lock line ("The dial's locked…") likewise, then "Slide the
  ///   loud one over to the far end." Far and near are ALONG THE DIAL.
  SpokenLine _cueForRound() {
    final loud = asksLoud;
    if (agencyStage == AgencyStage.observe) {
      return _index.isEven ? VoiceLine.lqClefTapBoth : VoiceLine.lqPiperTapBoth;
    }
    final asked = _asksThisSet[!loud] ?? 0;
    _asksThisSet[!loud] = asked + 1;
    final intro = asked < introAsksPerCharacter;
    if (agencyStage == AgencyStage.explore) {
      return loud
          ? (intro ? VoiceLine.lqClefListenPopLoud : VoiceLine.lqClefPopLoud)
          : (intro
                ? VoiceLine.lqPiperListenPopQuiet
                : VoiceLine.lqPiperPopQuiet);
    }
    return loud
        ? (intro ? VoiceLine.lqClefDialLocked : VoiceLine.lqClefSlideLoudFar)
        : (intro
              ? VoiceLine.lqPiperDialLocked
              : VoiceLine.lqPiperSlideQuietNear);
  }

  /// A0's sign-off, by the character who did not open the round.
  SpokenLine get _signOffLine =>
      _index.isEven ? VoiceLine.lqPiperYouDidIt : VoiceLine.lqClefYouDidIt;

  /// Plays [line] to its end, remembering it while it plays — which is
  /// what moves the speaker's mouth (Cooper, 2026-12-02: no mouth moved
  /// here; the screen never had a speaking state to read). Only the line
  /// still current clears it, as High vs Low's (build 162).
  Future<void> _speak(SpokenLine line) async {
    _speakingLine = line;
    final generation = ++_speakingGeneration;
    notifyListeners();
    await _audio.playVoiceLineAndAwait(line);
    if (_disposed || generation != _speakingGeneration) return;
    _speakingLine = null;
    notifyListeners();
  }

  /// [line] first, THEN the round's sounds (rule 4).
  Future<void> _speakThenPlay(int token, SpokenLine? line) async {
    if (line != null) {
      _status = GameStatus.playing;
      notifyListeners();
      await _speak(line);
      if (token != _token) return;
    }
    await _playRound(token);
  }

  void _cancelVoiceTimers() {
    _stallTimer?.cancel();
    _stallTimer = null;
    _tapNarrationTimer?.cancel();
    _tapNarrationTimer = null;
    _observeTapSerial++;
  }

  /// (Re)starts A1's stall wait — see [stallDelay].
  void _armStall() {
    _stallTimer?.cancel();
    _stallTimer = null;
    if (agencyStage != AgencyStage.explore || _stallSpoken) return;
    final token = _token;
    _stallTimer = Timer(stallDelay, () {
      _stallTimer = null;
      if (token != _token || !bubblesActive) return;
      if (_playingIndex != null || _considering || _speakingLine != null) {
        return;
      }
      _stallSpoken = true;
      unawaited(_speak(SharedVoiceLine.stall(piper: !asksLoud)));
    });
  }

  /// A0: a tapped sound is named after it has played (rule 4) — the second
  /// tap on a side gets the reactive line instead ("Look at it jump!" /
  /// "See? It barely moved."), later taps nothing — then, once the arrow is
  /// earned, the sign-off, once a round. Not while the round's own opening
  /// or narrated sounds are playing; a newer tap drops this one's lines.
  void _narrateObserveTap(int side) {
    final round = currentRound;
    if (round == null) return;
    final serial = ++_observeTapSerial;
    _tapNarrationTimer?.cancel();
    _tapNarrationTimer = null;
    final taps = _observeTaps[side] = (_observeTaps[side] ?? 0) + 1;
    if (_status == GameStatus.playing) return;
    final loud = side == round.loudSide;
    final SpokenLine? line = switch (taps) {
      1 => loud ? VoiceLine.lqClefThatsLoud : VoiceLine.lqPiperThatsQuiet,
      2 => loud ? VoiceLine.lqClefLookItJump : VoiceLine.lqPiperBarelyMoved,
      _ => null,
    };
    final token = _token;
    _tapNarrationTimer = Timer(fallbackNoteLength, () async {
      _tapNarrationTimer = null;
      if (token != _token || serial != _observeTapSerial || isObserveFlying) {
        return;
      }
      if (line != null) {
        await _speak(line);
        if (token != _token || serial != _observeTapSerial) return;
      }
      if (!_showArrow || _signOffSpoken || isObserveFlying) return;
      _signOffSpoken = true;
      await _speak(_signOffLine);
    });
  }

  /// The round's sounds (two or three), in order — at its start and on a replay. The
  /// needle follows each (unless Decide's lock is shut) and is home at rest
  /// again by the next, never parked on the answer (card 208).
  Future<void> _playRound(int token) async {
    _status = GameStatus.playing;
    notifyListeners();
    final round = currentRound;
    if (round == null) return;
    for (var side = 0; side < round.sideCount; side++) {
      if (token != _token) return;
      _ring(side);
      // A short sound is presented as the strike figure, three a beat
      // apart; a child's own tap still plays once.
      final strikes = round.instrumentOf(side).introStrikes;
      for (var s = 0; s < strikes; s++) {
        if (s > 0) {
          await _wait(StrikeFigure.spacing);
          if (token != _token) return;
        }
        unawaited(_playSide(side));
      }
      if (agencyStage == AgencyStage.observe) {
        // A0 names each sound AFTER it (rule 4): the sample's length after
        // the strike, or after the LAST of three; the next sound waits for
        // the line.
        await _wait(fallbackNoteLength);
        if (token != _token) return;
        await _speak(
          side == round.loudSide
              ? VoiceLine.lqClefThatsLoud
              : VoiceLine.lqPiperThatsQuiet,
        );
        if (token != _token) return;
        await _wait(afterLineGap);
      } else {
        await _wait(noteGap);
      }
      if (token != _token) return;
      _heardSides.add(side);
    }
    if (token != _token) return;
    _becomeAnswerable(token);
  }

  void _becomeAnswerable(int token) {
    _status = GameStatus.awaitingInput;
    _guidanceVisible = false;
    _guidanceTimer?.cancel();
    if (agencyStage == AgencyStage.explore) {
      _guidanceTimer = Timer(guidanceDelay, () {
        if (token != _token) return;
        _guidanceVisible = true;
        notifyListeners();
      });
      _armStall();
    }
    notifyListeners();
  }

  /// Plays [side], and — unless the dial is locked — sends the needle its
  /// gesture for it, timed to the sample's real length (card 208: `play()`
  /// resolves when a note starts, so it can't time an end). Returns that
  /// length.
  Future<Duration> _playSide(int side) async {
    final round = currentRound;
    if (round == null) return fallbackNoteLength;
    final path = round.instrumentOf(side).assetPathForMidi(round.midi);
    // The sound first, at once — a retap must never wait on anything.
    final playing = _audio.playAssetForScale(
      path,
      volume: round.playbackGainOf(side),
    );
    final length = await _audio.noteLength(path) ?? fallbackNoteLength;
    // Unless the round moved on, or the game closed, while it was read.
    if (!_disposed && currentRound == round && !dialLocked) {
      _swing = NeedleSwing(
        position: round.needlePositionOf(side),
        length: length,
        serial: ++_swingSerial,
      );
      notifyListeners();
    }
    await playing;
    return length;
  }

  void _ring(int side) {
    _playingIndex = side;
    _ringTimer?.cancel();
    _ringTimer = Timer(const Duration(milliseconds: 1200), () {
      _playingIndex = null;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> _wait(Duration d) {
    final done = Completer<void>();
    _timer?.cancel();
    _timer = Timer(d, done.complete);
    return done.future;
  }

  // ---- the child ----

  /// A tap plays that instrument — exploration at every level, never an
  /// answer at Decide (a drag answers there). A tap during the round's
  /// opening sounds cuts them short.
  void tapInstrument(int side) {
    final round = currentRound;
    if (round == null ||
        _status == GameStatus.notStarted ||
        _status == GameStatus.completed) {
      return;
    }
    // INPUT MAY NOT INTERFERE WITH AN ADVANCE ALREADY UNDERWAY — as High vs
    // Low (the spam-tap hang): once the round is resolved, a tap still plays
    // the instrument and swings the needle, but counts for nothing.
    if (advanceUnderway) {
      // Observe's flight: taps are IGNORED while it runs — not queued, not
      // sounded; the landing sounds are the ones to hear (card 231).
      if (isObserveFlying) return;
      _ring(side);
      unawaited(_playSide(side));
      return;
    }
    // A child's tap is never swallowed, and it silences whatever was being
    // said: nothing plays over a line (rule 4).
    _audio.stopCurrentClip();
    // A tap during the cue or the sounds cuts them short, at every level, as
    // it always has here: the child has taken over.
    if (_status == GameStatus.playing) {
      _waitedForPlaythrough = false;
      _timer?.cancel();
      _becomeAnswerable(++_token);
    }
    // A tap is never the answer: at Explore the answer is the first pop
    // ([popBubble]), at Decide the first drop. A tap is listening.
    _heardSides.add(side);
    _ring(side);
    // Every tap is its own complete needle gesture, even the same
    // instrument four times running (card 208) — see [_playSide].
    unawaited(_playSide(side));

    switch (agencyStage) {
      case AgencyStage.observe:
        _heard.add(side);
        _tapSequence.add(side);
        if (_heard.length >= 2) _showArrow = true;
        _narrateObserveTap(side);
      // Explore (card 231): a tap ONLY plays the instrument. The old
      // five-correct-taps resolution, its sparkle, confetti and five-tap
      // nudge are retired with it, as on High vs Low.
      case AgencyStage.explore:
        _armStall();
      case AgencyStage.decide:
        // Tapping and tapping with no drag starts the ghost (card 158).
        _rescue.tap(debugRoundElapsed ?? _roundClock.elapsed);
    }
    notifyListeners();
  }

  /// Explore's answer (Trello card 231, as High vs Low): the child pops the
  /// bubble over [side]. A tap on a sleeping bubble never reaches here.
  ///
  /// **The pop is the round's FIRST ANSWER** for tier evidence (Cooper,
  /// 2026-11-22), and it can only come after every sound was heard.
  ///
  /// - **Right:** the bubble bursts, then the instrument flies to its end of
  ///   the dial and sounds as it lands, the needle swinging to its level.
  /// - **Wrong:** the bubble wiggles and does not burst; nothing moves and
  ///   nothing speaks. Two wrong pops in a row bring the gentle nudge.
  void popBubble(int side) {
    final round = currentRound;
    if (round == null || !bubblesActive) return;
    // A pop is the child's: it silences whatever was being said (rule 4).
    _audio.stopCurrentClip();
    _firstResponseSide ??= side;
    if (side == round.targetSide) {
      _stopConsidering();
      _stallTimer?.cancel();
      _burstSide = side;
      _wrongPopStreak = 0;
      final token = _token;
      _timer?.cancel();
      _timer = Timer(bubbleBurst, () {
        if (token != _token) return;
        _celebrate(side);
      });
      notifyListeners();
      return;
    }
    _wrongTaps++;
    _wiggles[side]++;
    _wrongPopStreak++;
    if (_wrongPopStreak == nudgeAfterWrongPops) _nudge(_token);
    _armStall();
    notifyListeners();
  }

  /// Decide: a drag released too far from the slot to land (card 221) —
  /// [distance] in points from the instrument's centre to the slot's edge.
  /// Not a wrong answer: nothing is scored and nothing on screen changes.
  /// Recorded with the round and printed, so the accept radius can be set
  /// from real releases.
  List<double> get missedDrops => List.unmodifiable(_missedDrops);

  void missDrop(int side, double distance) {
    if (!canDrop) return;
    dragStarted();
    _missedDrops.add(distance);
    debugPrint(
      'Missed drop: Loud or Quiet, round ${_index + 1}, side $side, '
      '${distance.toStringAsFixed(0)} pt from the slot',
    );
  }

  /// Decide: the child dropped instrument [side] on the slot.
  void dropInstrument(int side) {
    final round = currentRound;
    if (round == null || !canDrop) return;
    dragStarted();
    // A drop is the child's: it silences whatever was being said (rule 4).
    _audio.stopCurrentClip();
    _firstResponseSide ??= side;
    _lastDropSide = side;
    if (side == round.targetSide) {
      _celebrate(side);
      return;
    }
    _wrongTaps++;
    _drop = LoudQuietDrop.retry;
    final token = _token;
    // A single wrong drop says nothing: it slides back and the lock stays
    // shut (rules 1 and 2). Two in a row — a pattern — bring "Hmm".
    _wrongDropStreak++;
    if (_wrongDropStreak >= nudgeAfterWrongDrops) {
      _wrongDropStreak = 0;
      _nudge(token);
    }
    // Its own timer, unguarded by the round token: a replay restarts the
    // sounds (bumping the token, reusing [_timer]) and must not strand the
    // "not that one" on screen. A new round cancels it in [_cancelTimers].
    _retryTimer?.cancel();
    _retryTimer = Timer(retryMinimum, () {
      // Only a retry clears: a correct drop since must not be undone.
      if (_drop != LoudQuietDrop.retry) return;
      _drop = LoudQuietDrop.none;
      notifyListeners();
    });
    notifyListeners();
  }

  /// "Hmm", in the asking character's voice, with them in the thinking pose
  /// for the line or [retryMinimum]. Only ever on a pattern (two in a row).
  void _nudge(int token) {
    final line = SharedVoiceLine.hmm(piper: !asksLoud);
    _stopConsidering();
    _considering = true;
    final minimum = Completer<void>();
    _consideringTimer = Timer(retryMinimum, minimum.complete);
    notifyListeners();
    unawaited(
      Future.wait([_speak(line), minimum.future]).then((_) {
        if (token != _token || !_considering) return;
        _considering = false;
        notifyListeners();
      }),
    );
  }

  void _stopConsidering() {
    _consideringTimer?.cancel();
    _consideringTimer = null;
    _considering = false;
  }

  /// The round is resolved and on its way out — a correct answer's
  /// celebration, or Observe's flight — see [tapInstrument].
  bool get advanceUnderway => _drop == LoudQuietDrop.correct || isObserveFlying;

  void _celebrate(int side) {
    // Once per round: a second call would cancel the scheduled advance and
    // count the round twice.
    if (advanceUnderway) return;
    final token = ++_token;
    _guidanceTimer?.cancel();
    _guidanceVisible = false;
    _stopConsidering();
    _cancelVoiceTimers();
    _audio.stopCurrentClip();
    _lastDropSide = side;
    _drop = LoudQuietDrop.correct;
    _status = GameStatus.showingFeedback;
    _audio.playSfx(SfxType.correct);
    _correct++;
    _record();
    notifyListeners();
    _timer?.cancel();
    // Both land and sound: Decide's drop opens the lock a beat after the
    // chime; Explore's popped instrument sounds as it reaches the dial.
    unawaited(
      _soundOnTheDial(
        token,
        side,
        agencyStage == AgencyStage.decide ? dialOpenBeat : bubbleFlight,
      ),
    );
  }

  /// A beat after the chime, so the chime doesn't mask a quiet one.
  static const dialOpenBeat = Duration(milliseconds: 400);

  /// After [beat], the answered instrument plays and the needle sweeps to
  /// its level while it does, and the round waits for the sound to finish
  /// before moving on (card 208). At Decide the correct drop has opened the
  /// lock ([dialLocked] is false now); Explore has none.
  Future<void> _soundOnTheDial(int token, int side, Duration beat) async {
    await _wait(beat);
    if (token != _token) return;
    final length = await _playSide(side);
    if (token != _token) return;
    _timer?.cancel();
    _timer = Timer(length > celebration ? length : celebration, () {
      if (token != _token) return;
      _advance();
    });
  }

  /// Observe's earned arrow: the child decides they're done, and both
  /// instruments fly onto the meter (card 231, as High vs Low's flight to
  /// the tree) — the quiet one to the quiet end first, then the loud one to
  /// the loud end, each sounding AS IT LANDS, the needle swinging to its
  /// level: the moment "loud sound" and "loud end" are welded together.
  void tapArrow() {
    final round = currentRound;
    if (!showArrow || round == null) return;
    // The landing sounds are the thing to hear: the sign-off stops.
    _audio.stopCurrentClip();
    _cancelVoiceTimers();
    _audio.playSfx(SfxType.correct);
    _flightPlan = [
      for (var side = 0; side < round.sideCount; side++)
        if (side != round.loudSide) side,
      round.loudSide,
    ];
    _flightStep = 0;
    _scheduleFlightStep(_token);
    notifyListeners();
  }

  void _scheduleFlightStep(int token) {
    _flightTimer?.cancel();
    _flightTimer = Timer(observeFlightStepDuration, () async {
      _flightTimer = null;
      if (token != _token || _flightPlan == null) return;
      final landed = _flightPlan![_flightStep];
      _ring(landed);
      final sounding = _playSide(landed);
      _flightStep++;
      notifyListeners();
      if (_flightStep < _flightPlan!.length) {
        _scheduleFlightStep(token);
        return;
      }
      // All landed: rest there, then the round counts — as High vs Low
      // counts every round not skipped; Observe has no wrong answer — with
      // the flight order on its record, and the next begins.
      final length = await sounding;
      if (token != _token || _flightPlan == null) return;
      _flightTimer = Timer(
        length > observeFlightHold ? length : observeFlightHold,
        () {
          _flightTimer = null;
          if (token != _token) return;
          _correct++;
          _record();
          _flightPlan = null;
          _advance();
        },
      );
    });
  }

  /// Tapping a character replays the round (card 195), as on High vs Low:
  /// the character first, then the sounds. The asking character repeats the
  /// round's cue; the other never says it (her voice on the other pole would
  /// blur the picture), so her tap goes straight to the sounds — the giggle
  /// it once played is retired and was never recorded, so no pause is lost.
  /// At A0 either opening suits either character: the tapped one says hers.
  Future<void> tapCharacter({required bool piper}) async {
    if (_status == GameStatus.completed ||
        _status == GameStatus.showingFeedback ||
        _status == GameStatus.notStarted ||
        // A popped bubble bursting, or Observe's flight: the round is
        // answered and leaving — a replay now would strand it.
        _burstSide != null ||
        advanceUnderway) {
      return;
    }
    _replays++;
    final token = ++_token;
    _guidanceTimer?.cancel();
    _timer?.cancel();
    _cancelVoiceTimers();
    _audio.stopCurrentNote();
    final asking = asksLoud ? !piper : piper;
    final SpokenLine? line = agencyStage == AgencyStage.observe
        ? (piper ? VoiceLine.lqPiperTapBoth : VoiceLine.lqClefTapBoth)
        : (asking ? _roundCueLine : null);
    await _speakThenPlay(token, line);
  }

  /// The adult's Skip: logged as a skip, never scored (card 173's rule).
  ///
  /// [endSet]: inside a stone a skip ends this game's share at once (card
  /// 224) — the stone moves to its next game and sends this one's unplayed
  /// rounds to the back. No reward sound: nothing was finished.
  void escape({bool endSet = false}) {
    if (_status == GameStatus.completed) return;
    _audio.stopCurrentNote();
    _audio.stopCurrentClip();
    if (!_roundRecorded) _record(skipped: true);
    if (endSet) {
      ++_token;
      _cancelTimers();
      _status = GameStatus.completed;
      notifyListeners();
    } else {
      _advance();
    }
  }

  /// The child left the set with the close (Trello card 196): its own
  /// event, distinct from finishing the set and from the adult's [escape].
  /// Recorded against the round in progress, never scored, and
  /// [debugPrint]ed until a persisted tracking log exists (card 128).
  void leaveSet() {
    if (_status == GameStatus.completed || _status == GameStatus.notStarted) {
      return;
    }
    _audio.stopCurrentNote();
    if (!_roundRecorded) _record(leftSet: true);
    debugPrint(
      'Left the set via close: Loud or Quiet, ${agencyStage.label}, '
      'round ${_index + 1} of $totalPrompts',
    );
  }

  /// How far through the set the child is, 0 to 1 — the progress bar's
  /// fill (card 196): a step per finished round, full once the set is.
  double get setProgress =>
      _status == GameStatus.completed ? 1 : _index / totalPrompts;

  void _record({bool skipped = false, bool leftSet = false}) {
    final round = currentRound;
    if (round == null || _roundRecorded) return;
    _roundRecorded = true;
    final flight = _flightPlan;
    _records.add(
      RoundInstrumentation(
        durationMs: _roundClock.elapsedMilliseconds,
        promptNumber: _index + 1,
        waitedForPlaythrough: _waitedForPlaythrough,
        firstResponseCorrect: agencyStage == AgencyStage.observe
            ? null
            : _firstResponseSide == null
            ? null
            : _firstResponseSide == round.targetSide,
        // Explore's pop can only follow every sound (see [bubblesActive]),
        // so its answers are always evidence. Decide still reads
        // [waitedForPlaythrough], unchanged.
        notesHeardBeforeFirstResponse:
            agencyStage == AgencyStage.explore && _firstResponseSide != null
            ? true
            : null,
        listenAgainCount: _replays,
        wrongTapCount: _wrongTaps,
        observeTapSequence: List.unmodifiable(_tapSequence),
        observeFlightOrder: flight == null
            ? const []
            : List.unmodifiable(flight),
        skipped: skipped,
        leftSet: leftSet,
        missedDropDistances: List.unmodifiable(_missedDrops),
        ghostShown: _rescue.shown,
      ),
    );
  }

  void _advance() {
    if (_index < totalPrompts - 1) {
      _index++;
      _startRound();
    } else {
      ++_token;
      _cancelTimers();
      _status = GameStatus.completed;
      _audio.playSfx(SfxType.reward);
      notifyListeners();
    }
  }

  void _cancelTimers() {
    _cancelVoiceTimers();
    _timer?.cancel();
    _guidanceTimer?.cancel();
    _ringTimer?.cancel();
    _retryTimer?.cancel();
    _flightTimer?.cancel();
    _flightTimer = null;
    _stopConsidering();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_token;
    // A line must not follow the child out of the game.
    _audio.stopCurrentClip();
    _cancelTimers();
    _rescue.dispose();
    super.dispose();
  }

  /// A sound's length is read asynchronously; the game may close meanwhile.
  bool _disposed = false;
}
