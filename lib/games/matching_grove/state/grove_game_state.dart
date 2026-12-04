import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../audio/sfx_type.dart';
import '../../../models/agency_stage.dart';
import '../../../models/game_status.dart';
import '../../../models/round_set_length.dart';
import '../../high_low/models/round_instrumentation.dart';
import '../audio/grove_audio.dart';
import '../models/grove_round.dart';

/// The Matching Grove (MATCHING_GROVE_SPEC.md): two melodies from the
/// hidden groves, and the cards that show whether they matched.
///
/// ⚠️ SILENT BY DESIGN (Cooper, 2026-11-29: "play the matching meadow game
/// without the voice lines … that may help me clarify what needs to be
/// explicitly said"). NO character speech of any kind — not a nudge, not a
/// giggle, not a placeholder. Adult captions in the top bar only. The only
/// sounds are the melodies and the app's success chime. Anything spoken
/// here would corrupt the test: the apparatus must teach the task alone.
///
/// - **Observe:** the melodies play, then the pair that shows the answer
///   lights up. The child taps the pairs freely; once both have been
///   touched, the earned arrow moves on. Nothing they tap advances.
/// - **Explore:** a bubble over each stump's pair, asleep until both
///   melodies have played, then awake together. The FIRST POP is the answer
///   (card 231, as the other two games). Right: the bubble bursts and the
///   pair shows it (matching cards slide together, different ones apart).
///   Wrong: a wiggle, nothing else — and, silent, no nudge.
/// - **Decide:** drag a candidate card onto the empty place beside the
///   reference. Right: it snaps in. Wrong: it slides back, with no comment
///   (card 212, control of error).
///
/// ⚠️ NOT COUNTED YET: a Grove set does not reach `GameSession`, so it never
/// moves a child's agency or level. It is Cooper's play-test.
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

  /// How long a resolved round shows its answer before the next.
  static const celebration = Duration(milliseconds: 1800);

  /// A popped bubble's burst, before the pair answers
  /// (`AnswerBubble.burstDuration`).
  static const bubbleBurst = Duration(milliseconds: 520);

  final List<GroveRound> _rounds = [];
  int _index = 0;
  GameStatus _status = GameStatus.notStarted;
  int _token = 0;
  Timer? _timer;

  GroveMelody? _a;
  GroveMelody? _b;
  int? _playingSide;
  bool _heardBoth = false;
  final Set<int> _touched = {};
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

  /// Observe: the earned arrow, once both pairs have been touched.
  bool get showArrow =>
      agencyStage == AgencyStage.observe &&
      _heardBoth &&
      _touched.length >= 2 &&
      !_resolved;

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

  /// Explore: the stump whose pair answered, while it shows it.
  int? get answeredStump => agencyStage == AgencyStage.explore && _resolved
      ? currentRound?.answerStump
      : null;

  /// Decide: the candidate placed beside the reference, once right.
  int? get placedCandidate => _placed;

  /// Decide: bumped at every wrong drop, so the card slides home again.
  int get wrongDrops => _wrongDrops;

  bool get canDrop =>
      agencyStage == AgencyStage.decide &&
      !_resolved &&
      _status != GameStatus.notStarted &&
      _status != GameStatus.completed;

  /// The adult's instruction (the child doesn't read). ≤ 30 characters.
  String? get captionText {
    if (currentRound == null) return null;
    return switch (agencyStage) {
      AgencyStage.observe => 'Watch which cards light up.',
      AgencyStage.explore => 'Same tunes? Pop a bubble.',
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
    _startRound();
  }

  void _startRound() {
    final token = ++_token;
    _timer?.cancel();
    _release();
    _playingSide = null;
    _heardBoth = false;
    _touched.clear();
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
    await _playComparison(token);
  }

  /// Melody A from the left grove, a breath, then melody B from the right.
  Future<void> _playComparison(int token) async {
    final a = _a, b = _b;
    if (a == null || b == null) return;
    _status = GameStatus.playing;
    _playingSide = 0;
    notifyListeners();
    await _audio.play(a);
    if (token != _token) return;
    _playingSide = null;
    notifyListeners();
    await _wait(melodyGap);
    if (token != _token) return;
    _playingSide = 1;
    notifyListeners();
    await _audio.play(b);
    if (token != _token) return;
    _playingSide = null;
    _heardBoth = true;
    _status = GameStatus.awaitingInput;
    notifyListeners();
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

  /// A tap on a stump's pair (0 or 1): a bounce. At Observe it counts toward
  /// the arrow; at no stage does it answer.
  void tapPair(int stump) {
    if (_status == GameStatus.notStarted || _status == GameStatus.completed) {
      return;
    }
    _bounces[stump]++;
    if (agencyStage == AgencyStage.observe && !_resolved) _touched.add(stump);
    notifyListeners();
  }

  /// Decide: a tap on a candidate (0 or 1) — a bounce, never an answer.
  void tapCandidate(int side) {
    if (_status == GameStatus.notStarted || _status == GameStatus.completed) {
      return;
    }
    _bounces[2 + side]++;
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
    // Wrong: a wiggle, nothing else. Silent: no nudge (see the class doc).
    _wrongAttempts++;
    _wiggles[stump]++;
    notifyListeners();
  }

  /// Decide: candidate [side] dropped on the empty place.
  void dropCandidate(int side) {
    final round = currentRound;
    if (round == null || !canDrop) return;
    _respond(side);
    if (side == round.answerCandidate) {
      _placed = side;
      _resolve();
      return;
    }
    _wrongAttempts++;
    _wrongDrops++;
    notifyListeners();
  }

  /// Decide: a drag let go too far from the place to land — nothing is
  /// scored; recorded, as on the other games (card 221).
  void missDrop(double distance) {
    if (canDrop) _missedDrops.add(distance);
  }

  void _respond(int choice) {
    if (_firstResponse != null) return;
    _firstResponse = choice;
    _heardBeforeFirst = _heardBoth;
    if (_status == GameStatus.playing) _waitedForPlaythrough = false;
  }

  void _resolve() {
    final round = currentRound;
    if (round == null || _resolved) return;
    _resolved = true;
    _audio.stop();
    _audio.playSfx(SfxType.correct);
    _correct++;
    _record();
    final token = ++_token;
    _status = GameStatus.showingFeedback;
    _playingSide = null;
    notifyListeners();
    _timer?.cancel();
    _timer = Timer(celebration, () {
      if (token != _token) return;
      _advance();
    });
  }

  /// Observe's earned arrow.
  void tapArrow() {
    if (!showArrow) return;
    _audio.playSfx(SfxType.correct);
    _correct++;
    _record();
    _advance();
  }

  /// The adult's Skip: logged as a skip, never scored.
  void escape() {
    if (_status == GameStatus.completed) return;
    _audio.stop();
    if (!_recorded) _record(skipped: true);
    _advance();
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
        promptNumber: _index + 1,
        waitedForPlaythrough: _waitedForPlaythrough,
        firstResponseCorrect:
            agencyStage == AgencyStage.observe || _firstResponse == null
            ? null
            : _firstResponse == answer,
        notesHeardBeforeFirstResponse: _heardBeforeFirst,
        listenAgainCount: _replays,
        wrongTapCount: _wrongAttempts,
        observeTapSequence: const [],
        skipped: skipped,
        leftSet: leftSet,
        missedDropDistances: List.unmodifiable(_missedDrops),
      ),
    );
  }

  void _advance() {
    if (_index < totalPrompts - 1) {
      _index++;
      _startRound();
    } else {
      ++_token;
      _timer?.cancel();
      _audio.stop();
      _release();
      _status = GameStatus.completed;
      _audio.playSfx(SfxType.reward);
      notifyListeners();
    }
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    ++_token;
    _timer?.cancel();
    _audio.stop();
    _release();
    super.dispose();
  }
}
