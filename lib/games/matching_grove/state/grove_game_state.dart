import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../drag_rescue.dart';

import '../../../audio/sfx_type.dart';
import '../../../audio/shared_voice_line.dart';
import '../audio/grove_voice_line.dart';
import '../../../audio/spoken_line.dart';
import '../../../models/agency_stage.dart';
import '../../../models/game_status.dart';
import '../../../models/round_set_length.dart';
import '../../high_low/models/round_instrumentation.dart';
import '../audio/grove_audio.dart';
import '../audio/melody_renderer.dart';
import '../models/grove_round.dart';

/// The Matching Grove (MATCHING_GROVE_SPEC.md): two melodies from the
/// hidden groves, and the cards that show whether they matched.
///
/// **Voice: only what is recorded** (as Bright & Dark). The Grove's own
/// lines ([GroveVoiceLine], Cooper's wording of 2026-12-05) are wired and
/// each plays once its take exists; until then the round is silent there.
/// Piper and Clef take turns by round: both are on screen and neither owns
/// an answer. Each character's FIRST round of a set gets the long line.
/// - Observe: "Listen to the melodies coming from each side" (first round,
///   before the melodies); after them "Those melodies match!" / "…sound
///   different!"; when the pair flies up, "Matching melodies, matching
///   cards" / "Different melodies, different cards".
/// - Explore: after the melodies, the long instruction (first round) or
///   "Match or different? Pop the bubble on the correct cards."
/// - Decide: after the melodies, "Complete the set…" (first round only).
/// - Explore and Decide reuse Observe's cards line on a right answer.
/// The shared recorded lines play too: Explore's stall nudge, and "Hmm" on
/// a pattern (two wrong in a row, never one).
///
/// **MELODY CARDS (Cooper's redesign, 2026-12-04).** Each melody becomes a
/// card: on its LAST NOTE a card comes out of its grove and floats up to
/// the top of the meadow, A on the left, B on the right. The cards show
/// exactly the pair that answers — the same sprite twice for a match, the
/// two variants for a difference, in that order — so the answer, once
/// given, sits under them and visibly agrees.
///
/// - **Observe:** the melody cards come out FACE UP and the answering pair
///   lights up. Tapping it flies it up under the melody cards and the two
///   rows glow together; then the earned arrow. The other pair only
///   bounces. Nothing advances on its own.
/// - **Explore:** a bubble below each stump's pair, asleep until both
///   melodies have played. The FIRST POP is the answer (card 231, as the
///   other two games; Cooper kept the bubbles). Right: the bubble bursts,
///   the pair flies up under the melody cards, both rows glow. Wrong: a
///   wiggle, nothing else. ⚠️ FACE UP for now ([exploreFaceUp], Cooper's
///   "maybe Explore should be face up"): the child CAN answer by eye here.
/// - **Decide:** the melody cards come out FACE DOWN. The reference card
///   and the empty place are the row beneath them; a candidate stands on
///   each stump. Drag one to the place. Right: it snaps in, the melody
///   cards flip (left, then right) and the rows glow. Wrong: it slides
///   back, with no comment, and the cards stay down (card 212, control of
///   error): only a right answer is ever turned over.
///
/// Tapping any card that is not the answer gesture (a melody card, a
/// stump's pair, a candidate) hears BOTH melodies again, right card or
/// wrong alike, at every level (Cooper, 2026-12-05); it never turns a card
/// over or makes another. Tapping a grove hears its own melody; tapping a
/// character hears both.
///
/// Observe's answering pair PULSES on its stump until it is tapped
/// (Cooper, 2026-12-05; it replaced the gold ring).
///
/// **Counted** (Cooper, 2026-12-04: "all games in dev should be added to
/// the journey map"): a Journey stone draws it, and its sets reach
/// `GameSession` like every game's. Explore's face-up answers are not tier
/// evidence ([melodyFaceUpBeforeAnswer]). Cooper's level picker is the dev
/// profile's door only.
class GroveGameState extends ChangeNotifier {
  GroveGameState({
    GroveAudio? audio,
    math.Random? random,
    this.agencyStage = AgencyStage.observe,
    this.roundSetLength = RoundSetLength.standard,
    int? totalPrompts,
    this.tier = GroveTier.t1,
  }) : _audio = audio ?? EngineGroveAudio(),
       _generator = GroveGenerator(random: random),
       _totalPromptsOverride = totalPrompts;

  final GroveAudio _audio;
  final GroveGenerator _generator;
  final int? _totalPromptsOverride;

  /// Settable before [startGame].
  AgencyStage agencyStage;
  RoundSetLength roundSetLength;
  GroveTier tier;

  int? _setLength;
  int get totalPrompts =>
      _setLength ??
      _totalPromptsOverride ??
      roundSetLength.lengthFor(agencyStage);

  /// The quiet between melody A and melody B.
  static const melodyGap = Duration(milliseconds: 700);

  /// A popped bubble's burst, before the pair answers
  /// (`AnswerBubble.burstDuration`).
  static const bubbleBurst = Duration(milliseconds: 520);

  /// ⚠️ Explore's melody cards come out face up (Cooper, 2026-12-04:
  /// "maybe Explore should be face up"). His written design had them face
  /// down, with the flip as Explore's payoff. Face up, a child can match
  /// the pair by EYE, so when the Grove starts counting, Explore's answers
  /// must not be read as hearing. One switch either way.
  static const bool exploreFaceUp = true;

  /// When a melody's card comes out: on its last note (Cooper: "toward the
  /// end of each melody"), from the one rhythm template every melody uses.
  static final Duration emergeAt =
      MelodyTemplate.standard.spacing * (groveMelodyLength - 1);

  /// A melody card's float from its grove to its place.
  static const emergeFlight = Duration(milliseconds: 700);

  /// The answer flying up from its stump (a pair, or Decide's candidate
  /// into the place), before anything turns over.
  static const answerFlight = Duration(milliseconds: 600);

  /// One card's turn, and the wait before the right-hand card starts.
  static const flipTime = Duration(milliseconds: 400);
  static const flipStagger = Duration(milliseconds: 150);

  /// How long the two agreeing rows glow before the next round.
  static const matchedHold = Duration(milliseconds: 1200);

  /// Explore's stall nudge: this long after the bubbles wake with no pop
  /// (Bright & Dark's starting value, for Cooper to feel on device).
  static const stallDelay = Duration(seconds: 8);

  /// "Hmm" after this many wrong answers in a row — a pattern, never one.
  static const nudgeAfterWrong = 2;

  final List<GroveRound> _rounds = [];
  int _index = 0;
  GameStatus _status = GameStatus.notStarted;
  int _token = 0;
  Timer? _timer;

  GroveMelody? _a;
  GroveMelody? _b;
  int? _playingSide;
  bool _heardBoth = false;
  final List<bool> _emerged = [false, false];
  final List<Timer?> _emergeTimers = [null, null];
  bool _flown = false;
  bool _revealed = false;
  bool _matched = false;
  Timer? _stallTimer;
  bool _stallSpoken = false;
  bool _askedThisRound = false;

  /// Which characters have given their long first-round line this set
  /// (true: Piper). Cooper, 2026-12-05: "characters first round as in
  /// other games".
  final Set<bool> _introduced = {};
  int _wrongStreak = 0;
  SpokenLine? _speakingLine;
  int _speakingGeneration = 0;
  final List<int> _bounces = [0, 0, 0, 0];
  int? _burstStump;
  final List<int> _wiggles = [0, 0];
  bool _resolved = false;
  int? _placed;
  int _wrongDrops = 0;
  int _wrongAttempts = 0;
  int? _firstResponse;
  bool? _heardBeforeFirst;
  bool _waitedForPlaythrough = true;
  int _replays = 0;
  bool _recorded = false;
  int _correct = 0;
  final List<RoundInstrumentation> _records = [];
  final List<double> _missedDrops = [];

  // ---- reading ----

  GameStatus get status => _status;
  int get currentPromptIndex => _index;
  GroveRound? get currentRound =>
      _index < _rounds.length ? _rounds[_index] : null;
  int get correctCount => _correct;
  List<RoundInstrumentation> get records => List.unmodifiable(_records);

  /// Which grove is sounding now (0 left, 1 right) — the only thing the
  /// drifting notes may know. Never the pitches, the contour or the answer.
  int? get playingSide => _playingSide;

  /// Whether both melodies have played through at least once this round.
  bool get heardBoth => _heardBoth;

  /// Observe: the pair that shows what was heard, lit once both have played.
  int? get highlightStump => agencyStage == AgencyStage.observe && _heardBoth
      ? currentRound?.answerStump
      : null;

  /// Observe: the earned arrow, once the lit pair has been flown up.
  bool get showArrow =>
      agencyStage == AgencyStage.observe && _flown && !_resolved;

  /// Whether melody [side]'s card has come out of its grove.
  bool melodyCardShown(int side) => _emerged[side];

  /// Whether the melody cards show their faces: always at Observe, at
  /// Explore per [exploreFaceUp], at Decide only once a right answer has
  /// turned them over.
  bool get melodyFaceUp => switch (agencyStage) {
    AgencyStage.observe => true,
    AgencyStage.explore => exploreFaceUp || _revealed,
    AgencyStage.decide => _revealed,
  };

  /// Whether this level shows the melody cards before the child answers,
  /// so an answer may be by eye: never evidence about hearing.
  bool get melodyFaceUpBeforeAnswer => switch (agencyStage) {
    AgencyStage.observe => true,
    AgencyStage.explore => exploreFaceUp,
    AgencyStage.decide => false,
  };

  /// Whether the cards were face down and a right answer turned them.
  bool get revealed => _revealed;

  /// Observe, Explore: the stump whose pair has flown up under the melody
  /// cards.
  int? get flownStump => _flown && agencyStage != AgencyStage.decide
      ? currentRound?.answerStump
      : null;

  /// The two rows agree, and glow together: the round's payoff.
  bool get matched => _matched;

  /// The line sounding now, and who says it — for the speaking mouth.
  SpokenLine? get speakingLine => _speakingLine;
  bool? get speakingIsPiper => _speakingLine?.isPiper;
  int get speakingGeneration => _speakingGeneration;

  /// Who speaks this round: Piper and Clef take turns.
  bool get _piperSpeaks => _index.isEven;

  /// Bumped at each tap on [index] (0, 1: the stumps' pairs; 2, 3: Decide's
  /// candidates) — a little bounce, nothing more.
  int bouncesOf(int index) => _bounces[index];

  /// Explore: bubbles on screen from the start, asleep until both melodies
  /// have played; gone once the round is answered.
  bool get bubblesShown =>
      agencyStage == AgencyStage.explore &&
      _status != GameStatus.notStarted &&
      _status != GameStatus.completed &&
      _burstStump == null &&
      !_resolved;

  bool get bubblesActive =>
      bubblesShown && _heardBoth && _status == GameStatus.awaitingInput;

  int? get burstStump => _burstStump;
  int wigglesOf(int stump) => _wiggles[stump];

  /// The round is answered (or Observe's arrow taken) and on its way out.
  bool get resolved => _resolved;

  /// Decide: the candidate placed beside the reference, once right.
  int? get placedCandidate => _placed;

  /// Decide: bumped at every wrong drop, so the card slides home again.
  int get wrongDrops => _wrongDrops;

  bool get canDrop =>
      agencyStage == AgencyStage.decide &&
      !_resolved &&
      _status != GameStatus.notStarted &&
      _status != GameStatus.completed;

  /// Decide's ghosted drag (card 158, see [DragRescue]): which pass shows
  /// (0 for none), and the candidate it carries, the right one on purpose.
  late final DragRescue _rescue = DragRescue(notifyListeners);
  int get ghostPass => _rescue.pass;
  int? get ghostCandidate =>
      _rescue.pass > 0 ? currentRound?.answerCandidate : null;

  /// Stands in for the round clock in tests: a Stopwatch doesn't follow the
  /// test's fake clock.
  @visibleForTesting
  Duration? debugRoundElapsed;

  /// The child picked a candidate up: any drag attempt ends the ghost and
  /// keeps it away for the set.
  void dragStarted() => _rescue.dragStarted();

  /// The adult's instruction (the child doesn't read). ≤ 30 characters.
  String? get captionText {
    if (currentRound == null) return null;
    return switch (agencyStage) {
      AgencyStage.observe => 'Tap the cards that light up.',
      AgencyStage.explore => 'Match or different? Pop one.',
      AgencyStage.decide => 'Finish the pair you heard.',
    };
  }

  double get setProgress =>
      _status == GameStatus.completed ? 1 : _index / totalPrompts;

  // ---- the session ----

  void startGame() {
    _setLength = _totalPromptsOverride ?? roundSetLength.lengthFor(agencyStage);
    _rounds
      ..clear()
      ..addAll(_generator.set(totalPrompts, tier: tier));
    _index = 0;
    _correct = 0;
    _records.clear();
    _introduced.clear();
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
    _timer?.cancel();
    _release();
    _playingSide = null;
    _heardBoth = false;
    for (final t in _emergeTimers) {
      t?.cancel();
    }
    _emergeTimers.fillRange(0, 2, null);
    _emerged.fillRange(0, 2, false);
    _flown = false;
    _revealed = false;
    _matched = false;
    _stallTimer?.cancel();
    _stallSpoken = false;
    _askedThisRound = false;
    _wrongStreak = 0;
    _stopSpeaking();
    _bounces.fillRange(0, _bounces.length, 0);
    _burstStump = null;
    _wiggles.fillRange(0, 2, 0);
    _resolved = false;
    _placed = null;
    _wrongDrops = 0;
    _wrongAttempts = 0;
    _firstResponse = null;
    _heardBeforeFirst = null;
    _waitedForPlaythrough = true;
    _replays = 0;
    _recorded = false;
    _missedDrops.clear();
    _rescue.startRound();
    _status = GameStatus.playing;
    notifyListeners();
    unawaited(_prepareAndPlay(token));
  }

  Future<void> _prepareAndPlay(int token) async {
    final round = currentRound;
    if (round == null) return;
    final a = await _audio.prepare(round.instrument, round.melodyA);
    // A "same" pair is ONE rendered melody, played twice (§13, guard 2).
    final b = round.same
        ? a
        : await _audio.prepare(round.instrument, round.melodyB);
    if (token != _token || _disposed) {
      _audio.release(a);
      if (!identical(a, b)) _audio.release(b);
      return;
    }
    _a = a;
    _b = b;
    // Observe opens with its intro on each character's first round, BEFORE
    // the melodies (rule 4: talk in the gaps).
    if (agencyStage == AgencyStage.observe && _introDue()) {
      await _say(GroveVoiceLine.listen(piper: _piperSpeaks));
      if (token != _token || _disposed) return;
    }
    await _playComparison(token);
  }

  /// Whether this round's character still has their long first-round line
  /// to give; asking marks it given.
  bool _introDue() => _introduced.add(_piperSpeaks);

  /// Melody A from the left grove, a breath, then melody B from the right.
  Future<void> _playComparison(int token) async {
    final a = _a, b = _b;
    if (a == null || b == null) return;
    _status = GameStatus.playing;
    _playingSide = 0;
    _armEmerge(0);
    notifyListeners();
    await _audio.play(a);
    if (token != _token) return;
    _emerge(0);
    _playingSide = null;
    notifyListeners();
    await _wait(melodyGap);
    if (token != _token) return;
    _playingSide = 1;
    _armEmerge(1);
    notifyListeners();
    await _audio.play(b);
    if (token != _token) return;
    _emerge(1);
    _playingSide = null;
    _heardBoth = true;
    _status = GameStatus.awaitingInput;
    notifyListeners();
    // After the first full hearing only, never a replay: Observe names what
    // was heard, Explore and Decide ask. The child can answer over it (an
    // answer silences it), and the stall clock starts once it is said.
    if (!_askedThisRound) {
      _askedThisRound = true;
      final line = _afterMelodiesLine();
      if (line != null) {
        await _say(line);
        if (token != _token || _disposed) return;
      }
    }
    _armStall();
  }

  GroveVoiceLine? _afterMelodiesLine() {
    final round = currentRound;
    if (round == null) return null;
    final piper = _piperSpeaks;
    return switch (agencyStage) {
      AgencyStage.observe => GroveVoiceLine.heard(
        piper: piper,
        same: round.same,
      ),
      AgencyStage.explore => GroveVoiceLine.exploreAsk(
        piper: piper,
        intro: _introDue(),
      ),
      // Decide's later rounds go without a line (Cooper gave it the intro
      // only).
      AgencyStage.decide =>
        _introDue() ? GroveVoiceLine.decideIntro(piper: piper) : null,
    };
  }

  /// [line], if its take exists; otherwise nothing, at once.
  Future<void> _say(GroveVoiceLine line) =>
      line.isRecorded ? _speak(line) : Future<void>.value();

  /// The answer has joined the melody cards: "Matching melodies, matching
  /// cards" (or different), at every level.
  Future<void> _sayCards() {
    final round = currentRound;
    if (round == null) return Future<void>.value();
    return _say(GroveVoiceLine.cards(piper: _piperSpeaks, same: round.same));
  }

  Future<void> _speak(SpokenLine line) async {
    _speakingLine = line;
    final generation = ++_speakingGeneration;
    notifyListeners();
    await _audio.speak(line);
    if (_disposed || generation != _speakingGeneration) return;
    _speakingLine = null;
    notifyListeners();
  }

  void _stopSpeaking() {
    if (_speakingLine == null) return;
    _audio.stopSpeaking();
    _speakingLine = null;
    _speakingGeneration++;
  }

  /// Explore: once a round, if the bubbles have been awake [stallDelay]
  /// with no pop and nothing sounding.
  void _armStall() {
    _stallTimer?.cancel();
    if (agencyStage != AgencyStage.explore || _stallSpoken) return;
    final round = _index;
    _stallTimer = Timer(stallDelay, () {
      if (round != _index || _disposed || !bubblesActive) return;
      if (_playingSide != null || _speakingLine != null) return;
      _stallSpoken = true;
      unawaited(_speak(SharedVoiceLine.stall(piper: _piperSpeaks)));
    });
  }

  /// A wrong answer: "Hmm" on the second in a row, never the first.
  void _wrong() {
    _wrongAttempts++;
    _wrongStreak++;
    if (_wrongStreak >= nudgeAfterWrong) {
      _wrongStreak = 0;
      unawaited(_speak(SharedVoiceLine.hmm(piper: _piperSpeaks)));
    }
  }

  /// Melody [side]'s card comes out on its last note — once a round: a
  /// replay never makes another card.
  void _armEmerge(int side) {
    if (_emerged[side]) return;
    _emergeTimers[side]?.cancel();
    final round = _index;
    _emergeTimers[side] = Timer(emergeAt, () {
      if (round != _index || _disposed) return;
      _emerge(side);
      notifyListeners();
    });
  }

  /// Out now, if not already (also when the melody has ended, should the
  /// timer not have fired: the card never waits on a late clock).
  void _emerge(int side) {
    _emergeTimers[side]?.cancel();
    _emerged[side] = true;
  }

  Future<void> _wait(Duration d) {
    final done = Completer<void>();
    _timer?.cancel();
    _timer = Timer(d, done.complete);
    return done.future;
  }

  void _release() {
    final a = _a, b = _b;
    if (a != null) _audio.release(a);
    if (b != null && !identical(a, b)) _audio.release(b);
    _a = null;
    _b = null;
  }

  // ---- the child ----

  /// A tap on a stump's pair (0 or 1): a bounce. At Observe, the lit pair
  /// flies up under the melody cards (once both have played); at no stage
  /// does a tap answer.
  void tapPair(int stump) {
    if (_status == GameStatus.notStarted || _status == GameStatus.completed) {
      return;
    }
    if (stump == highlightStump && !_flown && !_resolved) {
      _flown = true;
      final token = _token;
      _sceneTimer?.cancel();
      _stopSpeaking();
      _sceneTimer = Timer(answerFlight, () {
        if (token != _token || _disposed) return;
        _matched = true;
        notifyListeners();
        unawaited(_sayCards());
      });
    } else {
      // Any other card: a bounce, and both melodies again — never a
      // verdict (Cooper, 2026-12-05, at every level).
      if (!(_flown && stump == highlightStump)) _bounces[stump]++;
      tapCard();
    }
    notifyListeners();
  }

  /// A tap on a card that is not the answer gesture (a melody card, a
  /// stump's pair, a candidate): both melodies again, right or wrong card
  /// alike (Cooper, 2026-12-05). Only once both have played, so a tap never
  /// cuts the first hearing short.
  void tapCard() {
    if (!_heardBoth) return;
    replay();
  }

  /// Observe's fly-up glow, kept apart from [_timer] (the melodies' gap):
  /// a replay mid-flight must not cancel the glow.
  Timer? _sceneTimer;

  /// Decide: a tap on a candidate (0 or 1) — a bounce, never an answer.
  void tapCandidate(int side) {
    if (_status == GameStatus.notStarted || _status == GameStatus.completed) {
      return;
    }
    _bounces[2 + side]++;
    // Tapping and tapping with no drag starts the ghost (card 158).
    if (canDrop) _rescue.tap(debugRoundElapsed ?? _roundClock.elapsed);
    tapCard();
    notifyListeners();
  }

  /// Tapping a character hears both melodies again (a grove: [replaySide]).
  void replay() {
    if (_resolved ||
        _burstStump != null ||
        _status == GameStatus.notStarted ||
        _status == GameStatus.completed ||
        _a == null) {
      return;
    }
    _replays++;
    _audio.stop();
    _stopSpeaking();
    unawaited(_playComparison(++_token));
  }

  /// A tap on grove [side] (0 left, 1 right): that grove's melody alone,
  /// again. Only once both have played: until then the pair is still
  /// arriving, and a tap would cut it short.
  void replaySide(int side) {
    if (!_heardBoth ||
        _resolved ||
        _burstStump != null ||
        _status == GameStatus.notStarted ||
        _status == GameStatus.completed) {
      return;
    }
    final melody = side == 0 ? _a : _b;
    if (melody == null) return;
    _replays++;
    _audio.stop();
    _stopSpeaking();
    unawaited(_playOne(++_token, side, melody));
  }

  Future<void> _playOne(int token, int side, GroveMelody melody) async {
    _status = GameStatus.playing;
    _playingSide = side;
    notifyListeners();
    await _audio.play(melody);
    if (token != _token) return;
    _playingSide = null;
    _status = GameStatus.awaitingInput;
    notifyListeners();
  }

  /// Explore's answer: the bubble over [stump]'s pair. A pop on a sleeping
  /// bubble never reaches here.
  void popBubble(int stump) {
    final round = currentRound;
    if (round == null || !bubblesActive) return;
    _respond(stump);
    if (stump == round.answerStump) {
      _burstStump = stump;
      final token = _token;
      _timer?.cancel();
      _timer = Timer(bubbleBurst, () {
        if (token != _token) return;
        _resolve();
      });
      notifyListeners();
      return;
    }
    // Wrong: a wiggle; "Hmm" only on a pattern (see the class doc).
    _wrong();
    _wiggles[stump]++;
    notifyListeners();
  }

  /// Decide: candidate [side] dropped on the empty place.
  void dropCandidate(int side) {
    final round = currentRound;
    if (round == null || !canDrop) return;
    dragStarted();
    _respond(side);
    if (side == round.answerCandidate) {
      _placed = side;
      _resolve();
      return;
    }
    _wrong();
    _wrongDrops++;
    notifyListeners();
  }

  /// Decide: a drag let go too far from the place to land — nothing is
  /// scored; recorded, as on the other games (card 221).
  void missDrop(double distance) {
    if (!canDrop) return;
    dragStarted();
    _missedDrops.add(distance);
  }

  void _respond(int choice) {
    if (_firstResponse != null) return;
    _firstResponse = choice;
    _heardBeforeFirst = _heardBoth;
    if (_status == GameStatus.playing) _waitedForPlaythrough = false;
  }

  /// A right answer: it flies up (the pair, or the candidate into the
  /// place), the melody cards turn over if they were down, the two rows
  /// glow together with the chime, and the round moves on. A match and a
  /// difference get exactly the same payoff.
  void _resolve() {
    final round = currentRound;
    if (round == null || _resolved) return;
    _resolved = true;
    _audio.stop();
    _stallTimer?.cancel();
    _stopSpeaking();
    _correct++;
    _record();
    final token = ++_token;
    _status = GameStatus.showingFeedback;
    _playingSide = null;
    // Both cards are out by now (an answer needs both melodies heard), but
    // never reveal over an empty place.
    _emerge(0);
    _emerge(1);
    if (agencyStage != AgencyStage.decide) _flown = true;
    notifyListeners();
    unawaited(_celebrate(token));
  }

  Future<void> _celebrate(int token) async {
    await _wait(answerFlight);
    if (token != _token) return;
    if (!melodyFaceUp) {
      _revealed = true;
      notifyListeners();
      await _wait(flipTime + flipStagger);
      if (token != _token) return;
    }
    _matched = true;
    _audio.playSfx(SfxType.correct);
    notifyListeners();
    final said = _sayCards();
    await _wait(matchedHold);
    if (token != _token) return;
    // The next round waits for the line to finish (rule 4).
    await said;
    if (token != _token) return;
    _advance();
  }

  /// From a right answer to the next round, end to end.
  static Duration celebrationFor({required bool turnsOver}) =>
      answerFlight +
      (turnsOver ? flipTime + flipStagger : Duration.zero) +
      matchedHold;

  /// Observe's earned arrow.
  void tapArrow() {
    if (!showArrow) return;
    _audio.playSfx(SfxType.correct);
    _correct++;
    _record();
    _advance();
  }

  /// The adult's Skip: logged as a skip, never scored. [endSet]: in a
  /// Journey stone Skip ends this game's part; its unplayed rounds go to
  /// the back of the stone (card 224), as the other games.
  void escape({bool endSet = false}) {
    if (_status == GameStatus.completed) return;
    _audio.stop();
    if (!_recorded) _record(skipped: true);
    if (endSet) {
      _finish(reward: false);
    } else {
      _advance();
    }
  }

  /// The child left with the close: its own event, never scored.
  void leaveSet() {
    if (_status == GameStatus.completed || _status == GameStatus.notStarted) {
      return;
    }
    _audio.stop();
    if (!_recorded) _record(leftSet: true);
  }

  void _record({bool skipped = false, bool leftSet = false}) {
    final round = currentRound;
    if (round == null || _recorded) return;
    _recorded = true;
    final answer = agencyStage == AgencyStage.decide
        ? round.answerCandidate
        : round.answerStump;
    _records.add(
      RoundInstrumentation(
        durationMs: _roundClock.elapsedMilliseconds,
        promptNumber: _index + 1,
        waitedForPlaythrough: _waitedForPlaythrough,
        // Not hearing evidence where the answer can be SEEN: Observe, and
        // Explore while its melody cards are face up ([exploreFaceUp]).
        firstResponseCorrect: melodyFaceUpBeforeAnswer || _firstResponse == null
            ? null
            : _firstResponse == answer,
        notesHeardBeforeFirstResponse: _heardBeforeFirst,
        listenAgainCount: _replays,
        wrongTapCount: _wrongAttempts,
        observeTapSequence: const [],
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
      _finish(reward: true);
    }
  }

  void _finish({required bool reward}) {
    ++_token;
    _timer?.cancel();
    _stallTimer?.cancel();
    _stopSpeaking();
    _sceneTimer?.cancel();
    _audio.stop();
    _release();
    _status = GameStatus.completed;
    if (reward) _audio.playSfx(SfxType.reward);
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    ++_token;
    _timer?.cancel();
    _sceneTimer?.cancel();
    _stallTimer?.cancel();
    for (final t in _emergeTimers) {
      t?.cancel();
    }
    _audio.stop();
    _release();
    _rescue.dispose();
    super.dispose();
  }
}
