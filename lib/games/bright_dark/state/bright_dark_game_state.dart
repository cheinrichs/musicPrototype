import '../../../audio/strike_figure.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../drag_rescue.dart';

import '../../../audio/shared_voice_line.dart';
import '../../../audio/sfx_type.dart';
import '../../../audio/spoken_line.dart';
import '../../../models/agency_stage.dart';
import '../../../models/game_status.dart';
import '../../../models/round_set_length.dart';
import '../../high_low/models/round_instrumentation.dart';
import '../audio/bright_dark_audio.dart';
import '../models/bright_dark_round.dart';

/// Bright & Dark (card 232): instruments in the neutral portal play major
/// (bright) or minor (dark) chords, and go to the Bright Garden or the Dark
/// Garden.
///
/// - **Observe:** one pair. Both chords play; the child taps them freely;
///   once both have been tapped the earned arrow sends each to its own
///   garden, sounding as it lands, the garden's creatures waking.
/// - **Explore:** one pair (more would make "the bright one" ambiguous).
///   The round asks for bright (Clef, the only character on screen) or dark
///   (Piper). A tap only listens; the answer is popping the bubble over an
///   instrument, asleep until both chords have played (card 231). Right:
///   it bursts and the instrument goes to its garden. Wrong: a wiggle.
/// - **Decide:** one, then two, then three pairs as the set goes on (how
///   much there is to DO, never how hard it is to hear: card 232's ladder
///   comment). The child drags every instrument to a garden. THE WHOLE
///   GARDEN IS THE DROP ZONE and the app puts it on the nearest free stump
///   or lily pad (decided 2026-11-20). The wrong garden: it slides back. The
///   neutral portal: it goes home silently, no answer at all.
///
/// **Voice: only what is recorded.** Bright & Dark's own fifteen lines are
/// written but not recorded, so the asking character is the question and
/// the adult caption carries the words until they are (STANDING_RULES:
/// graceful absence). The shared "Hmm" on a pattern (two wrong in a row,
/// never one) and A1's stall nudge are recorded and play.
///
/// **Counted** (Cooper, 2026-12-04: "all games in dev should be added to
/// the journey map"): a Journey stone draws it, and its sets reach
/// `GameSession` like every game's. Cooper's level picker is the dev
/// profile's door only.
class BrightDarkGameState extends ChangeNotifier {
  BrightDarkGameState({
    BrightDarkAudio? audio,
    math.Random? random,
    this.agencyStage = AgencyStage.observe,
    this.roundSetLength = RoundSetLength.standard,
    int? totalPrompts,
    this.tier = BrightDarkTier.t1,
  }) : _audio = audio ?? EngineBrightDarkAudio(),
       _generator = BrightDarkGenerator(random: random),
       _totalPromptsOverride = totalPrompts;

  final BrightDarkAudio _audio;
  final BrightDarkGenerator _generator;
  final int? _totalPromptsOverride;

  /// Settable before [startGame].
  AgencyStage agencyStage;
  RoundSetLength roundSetLength;
  BrightDarkTier tier;

  int? _setLength;
  int get totalPrompts =>
      _setLength ??
      _totalPromptsOverride ??
      roundSetLength.lengthFor(agencyStage);

  /// The quiet between one chord and the next.
  static const chordGap = Duration(milliseconds: 550);

  /// How long an instrument takes to reach its garden. It sounds on landing.
  static const flight = Duration(milliseconds: 650);

  /// How long a finished round rests before the next.
  static const celebration = Duration(milliseconds: 1400);

  /// A popped bubble's burst (`AnswerBubble.burstDuration`).
  static const bubbleBurst = Duration(milliseconds: 520);

  /// Observe: the pause between one instrument landing and the next leaving.
  static const observeStep = Duration(milliseconds: 900);

  /// The least time the asking character stays thinking after "Hmm".
  static const retryMinimum = Duration(milliseconds: 1400);

  /// Explore's parent guidance, as the other games.
  static const guidanceDelay = Duration(seconds: 6);

  /// A1's stall nudge, as the other games. ⚠️ A starting value.
  static const stallDelay = Duration(seconds: 8);

  /// Wrong answers in a row before "Hmm" — a pattern, never one error.
  static const nudgeAfterWrong = 2;

  final List<BrightDarkRound> _rounds = [];
  final List<ChordQuality> _asks = [];
  int _index = 0;
  GameStatus _status = GameStatus.notStarted;
  int _token = 0;
  Timer? _timer;
  Timer? _guidanceTimer;
  Timer? _stallTimer;
  Timer? _consideringTimer;
  final List<Timer> _landings = [];

  final Map<int, BrightDarkSound> _sounds = {};
  int? _playingSlot;
  int _ringSerial = 0;
  final Set<int> _heard = {};
  final Set<int> _tapped = {};
  final List<int> _tapSequence = [];
  final Map<int, int> _placed = {};
  final Set<int> _landed = {};
  final Map<ChordQuality, int> _reactions = {
    ChordQuality.bright: 0,
    ChordQuality.dark: 0,
  };
  int? _burstSlot;
  final List<int> _wiggles = List.filled(6, 0);
  int _wrongStreak = 0;
  int _wrongAttempts = 0;
  int _returns = 0;
  bool _resolved = false;
  bool _flying = false;
  bool _considering = false;
  bool _guidanceVisible = false;
  bool _stallSpoken = false;
  bool? _firstCorrect;
  bool? _heardBeforeFirst;
  bool _waitedForPlaythrough = true;
  int _replays = 0;
  bool _recorded = false;
  int _correct = 0;
  final List<RoundInstrumentation> _records = [];
  SpokenLine? _speakingLine;
  int _speakingGeneration = 0;

  // ---- reading ----

  GameStatus get status => _status;
  int get currentPromptIndex => _index;
  BrightDarkRound? get currentRound =>
      _index < _rounds.length ? _rounds[_index] : null;
  int get correctCount => _correct;
  List<RoundInstrumentation> get records => List.unmodifiable(_records);

  /// Explore: the garden this round asks for.
  ChordQuality? get asked =>
      agencyStage == AgencyStage.explore && _index < _asks.length
      ? _asks[_index]
      : null;

  /// Who is on screen (card 222: the character present IS the question).
  /// Observe: both. Explore: the asker — Clef for bright, Piper for dark
  /// (pole ownership, 2026-11-21). Decide: a host who names both gardens,
  /// alternating by round.
  bool get showsPiper => switch (agencyStage) {
    AgencyStage.observe => true,
    AgencyStage.explore => asked == ChordQuality.dark,
    AgencyStage.decide => _index.isOdd,
  };
  bool get showsClef => switch (agencyStage) {
    AgencyStage.observe => true,
    AgencyStage.explore => asked == ChordQuality.bright,
    AgencyStage.decide => _index.isEven,
  };

  /// The one character a nudge comes from below Observe.
  bool get _hostIsPiper => showsPiper && !showsClef;

  SpokenLine? get speakingLine => _speakingLine;
  bool? get speakingIsPiper => _speakingLine?.isPiper;
  int get speakingGeneration => _speakingGeneration;

  /// The slot whose chord is sounding, for its ring and notes.
  int? get playingSlot => _playingSlot;

  /// Bumped at every chord played, so a retap rings again.
  int get ringSerial => _ringSerial;

  /// Where [slot]'s instrument has been sent: its destination in its own
  /// garden, or null while it is still in the portal.
  int? placedAt(int slot) => _placed[slot];

  /// Whether [slot]'s instrument has reached its destination (it sounds as
  /// it does).
  bool landed(int slot) => _landed.contains(slot);

  /// Bumped each time an instrument lands in [garden]: its creatures wake.
  int reactionsOf(ChordQuality garden) => _reactions[garden]!;

  /// Destinations in [garden] still free.
  List<int> freeIn(ChordQuality garden) => [
    for (var i = 0; i < 3; i++)
      if (!_placed.entries.any(
        (e) => e.value == i && currentRound!.slots[e.key].quality == garden,
      ))
        i,
  ];

  bool get resolved => _resolved;
  bool get isConsidering => _considering;

  /// Observe: the earned arrow, once every instrument has been tapped.
  bool get showArrow =>
      agencyStage == AgencyStage.observe &&
      !_resolved &&
      !_flying &&
      _status == GameStatus.awaitingInput &&
      _tapped.length >= (currentRound?.slots.length ?? 2);

  bool get bubblesShown =>
      agencyStage == AgencyStage.explore &&
      _status != GameStatus.notStarted &&
      _status != GameStatus.completed &&
      _burstSlot == null &&
      !_resolved;

  bool get bubblesActive =>
      bubblesShown &&
      _status == GameStatus.awaitingInput &&
      _heard.length >= (currentRound?.slots.length ?? 2);

  int? get burstSlot => _burstSlot;
  int wigglesOf(int slot) => _wiggles[slot];

  /// Bumped at every return to the portal (a wrong garden, or none), so
  /// the instrument visibly settles home.
  int get returns => _returns;

  bool get canDrag =>
      agencyStage == AgencyStage.decide &&
      !_resolved &&
      _status != GameStatus.notStarted &&
      _status != GameStatus.completed;

  /// Decide's ghosted drag (card 158, see [DragRescue]): which pass shows,
  /// 0 for none.
  late final DragRescue _rescue = DragRescue(notifyListeners);
  int get ghostPass => _rescue.pass;

  /// The instrument the ghost carries, and where to: one still in the
  /// portal (the asked-for garden's first, if one is left) to the front
  /// free place in its own garden, where a right drop would send it.
  ({int slot, int dest})? get ghost {
    final round = currentRound;
    if (_rescue.pass == 0 || round == null) return null;
    final waiting = [
      for (var s = 0; s < round.slots.length; s++)
        if (!_placed.containsKey(s)) s,
    ];
    if (waiting.isEmpty) return null;
    final slot = waiting.firstWhere(
      (s) => round.slots[s].quality == asked,
      orElse: () => waiting.first,
    );
    final free = freeIn(round.slots[slot].quality);
    return free.isEmpty ? null : (slot: slot, dest: free.last);
  }

  /// Stands in for the round clock in tests: a Stopwatch doesn't follow the
  /// test's fake clock.
  @visibleForTesting
  Duration? debugRoundElapsed;

  /// The child picked an instrument up: any drag attempt ends the ghost
  /// and keeps it away for the set.
  void dragStarted() => _rescue.dragStarted();

  /// The adult's instruction (the child doesn't read). ≤ 30 characters.
  String? get captionText {
    if (currentRound == null) return null;
    return switch (agencyStage) {
      AgencyStage.observe => 'Watch where each one goes.',
      AgencyStage.explore =>
        asked == ChordQuality.bright
            ? 'Find the bright one.'
            : 'Find the dark one.',
      AgencyStage.decide => 'Each one to its garden.',
    };
  }

  /// Explore's guidance, six seconds in.
  String? get guidanceText {
    if (!_guidanceVisible ||
        agencyStage != AgencyStage.explore ||
        _status != GameStatus.awaitingInput) {
      return null;
    }
    return 'Listen for the ${asked == ChordQuality.bright ? 'bright' : 'dark'} one.';
  }

  double get setProgress =>
      _status == GameStatus.completed ? 1 : _index / totalPrompts;

  // ---- the session ----

  /// How many pairs Decide's round [i] holds: one, then two, then three,
  /// a third of the set each. ⚠️ A starting value for Cooper.
  int pairsForRound(int i) {
    if (agencyStage != AgencyStage.decide) return 1;
    return 1 + (i * 3 ~/ totalPrompts).clamp(0, 2);
  }

  void startGame() {
    _setLength = _totalPromptsOverride ?? roundSetLength.lengthFor(agencyStage);
    _rounds.clear();
    _asks.clear();
    final half = (totalPrompts + 1) ~/ 2;
    for (var i = 0; i < totalPrompts; i++) {
      _rounds.add(_generator.round(tier, pairCount: pairsForRound(i)));
      // Blocked, as Loud or Quiet: Clef's bright first, then Piper's dark.
      _asks.add(i < half ? ChordQuality.bright : ChordQuality.dark);
    }
    _index = 0;
    _correct = 0;
    _records.clear();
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
    _release();
    _playingSlot = null;
    _heard.clear();
    _tapped.clear();
    _tapSequence.clear();
    _placed.clear();
    _landed.clear();
    _rescue.startRound();
    _burstSlot = null;
    _wiggles.fillRange(0, 6, 0);
    _wrongStreak = 0;
    _wrongAttempts = 0;
    _resolved = false;
    _flying = false;
    _considering = false;
    _guidanceVisible = false;
    _stallSpoken = false;
    _firstCorrect = null;
    _heardBeforeFirst = null;
    _waitedForPlaythrough = true;
    _replays = 0;
    _recorded = false;
    _status = GameStatus.playing;
    notifyListeners();
    unawaited(_prepareAndPlay(token));
  }

  Future<void> _prepareAndPlay(int token) async {
    final round = currentRound;
    if (round == null) return;
    final rendered = <BrightDarkSound>[];
    for (final pair in round.pairs) {
      final (b, d) = await _audio.preparePair(pair);
      rendered.addAll([b, d]);
    }
    if (token != _token || _disposed) {
      rendered.forEach(_audio.release);
      return;
    }
    for (var slot = 0; slot < round.slots.length; slot++) {
      _sounds[slot] = rendered.firstWhere(
        (s) => identical(s.chord, round.slots[slot]),
      );
    }
    await _playAll(token);
  }

  /// Every chord in the portal, in slot order, a breath apart.
  Future<void> _playAll(int token) async {
    final round = currentRound;
    if (round == null) return;
    _status = GameStatus.playing;
    notifyListeners();
    for (var slot = 0; slot < round.slots.length; slot++) {
      if (_placed.containsKey(slot)) continue;
      if (token != _token) return;
      // A SHORT instrument (the xylophone) is presented as three strikes,
      // a beat apart — the app's one figure for it (StrikeFigure).
      await _sound(slot, strikes: round.slots[slot].instrument.introStrikes);
      if (token != _token) return;
      _heard.add(slot);
      await _wait(chordGap);
      if (token != _token) return;
    }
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

  /// Plays [slot]'s chord, ringing its instrument; resolves when it ends.
  /// [strikes] above one plays it that many times, [StrikeFigure.spacing]
  /// apart (each strike cuts the last one's tail).
  Future<void> _sound(int slot, {int strikes = 1}) async {
    final sound = _sounds[slot];
    _playingSlot = slot;
    _ringSerial++;
    notifyListeners();
    final token = _token;
    for (var i = 1; i < strikes && sound != null; i++) {
      unawaited(_audio.play(sound));
      await _wait(StrikeFigure.spacing);
      if (token != _token || _disposed) return;
    }
    if (sound != null) await _audio.play(sound);
    if (_playingSlot == slot && !_disposed) {
      _playingSlot = null;
      notifyListeners();
    }
  }

  Future<void> _wait(Duration d) {
    final done = Completer<void>();
    _timer?.cancel();
    _timer = Timer(d, done.complete);
    return done.future;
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

  void _armStall() {
    _stallTimer?.cancel();
    if (agencyStage != AgencyStage.explore || _stallSpoken) return;
    final token = _token;
    _stallTimer = Timer(stallDelay, () {
      if (token != _token || !bubblesActive) return;
      if (_playingSlot != null || _considering || _speakingLine != null) {
        return;
      }
      _stallSpoken = true;
      unawaited(_speak(SharedVoiceLine.stall(piper: _hostIsPiper)));
    });
  }

  /// "Hmm", from the character on screen, on a pattern only.
  void _nudge() {
    final token = _token;
    _consideringTimer?.cancel();
    _considering = true;
    final minimum = Completer<void>();
    _consideringTimer = Timer(retryMinimum, minimum.complete);
    notifyListeners();
    unawaited(
      Future.wait([
        _speak(SharedVoiceLine.hmm(piper: _hostIsPiper)),
        minimum.future,
      ]).then((_) {
        if (token != _token || !_considering) return;
        _considering = false;
        notifyListeners();
      }),
    );
  }

  // ---- the child ----

  /// A tap plays that instrument's chord — listening at every level, never
  /// an answer. A tap while the round's chords are playing cuts them short:
  /// the child has taken over.
  void tapInstrument(int slot) {
    final round = currentRound;
    if (round == null ||
        _status == GameStatus.notStarted ||
        _status == GameStatus.completed ||
        _placed.containsKey(slot) ||
        _flying ||
        _burstSlot != null) {
      return;
    }
    _audio.stopSpeaking();
    if (_status == GameStatus.playing) {
      _waitedForPlaythrough = false;
      _timer?.cancel();
      _audio.stop();
      _becomeAnswerable(++_token);
    }
    _heard.add(slot);
    if (agencyStage == AgencyStage.observe) {
      _tapped.add(slot);
      _tapSequence.add(slot);
    }
    if (agencyStage == AgencyStage.explore) _armStall();
    // Tapping and tapping with no drag starts the ghost (card 158).
    if (canDrag) _rescue.tap(debugRoundElapsed ?? _roundClock.elapsed);
    unawaited(_sound(slot));
    notifyListeners();
  }

  /// Tapping the character on screen hears every chord again.
  void replay() {
    if (_resolved ||
        _flying ||
        _burstSlot != null ||
        _status == GameStatus.notStarted ||
        _status == GameStatus.completed ||
        _sounds.isEmpty) {
      return;
    }
    _replays++;
    _audio.stop();
    _audio.stopSpeaking();
    _guidanceTimer?.cancel();
    unawaited(_playAll(++_token));
  }

  void _respond({required bool correct}) {
    if (_firstCorrect != null) return;
    _firstCorrect = correct;
    _heardBeforeFirst = _heard.length >= (currentRound?.slots.length ?? 2);
    if (_status == GameStatus.playing) _waitedForPlaythrough = false;
  }

  void _wrong() {
    _wrongAttempts++;
    _wrongStreak++;
    if (_wrongStreak >= nudgeAfterWrong) {
      _wrongStreak = 0;
      _nudge();
    }
  }

  /// Explore's answer: the bubble over [slot].
  void popBubble(int slot) {
    final round = currentRound;
    if (round == null || !bubblesActive) return;
    _audio.stopSpeaking();
    final right = round.slots[slot].quality == asked;
    _respond(correct: right);
    if (right) {
      _stallTimer?.cancel();
      _burstSlot = slot;
      _wrongStreak = 0;
      final token = _token;
      _timer?.cancel();
      _timer = Timer(bubbleBurst, () {
        if (token != _token) return;
        _send(slot, _frontFree(round.slots[slot].quality));
        _finishRound(token);
      });
      notifyListeners();
      return;
    }
    _wiggles[slot]++;
    _wrong();
    _armStall();
    notifyListeners();
  }

  /// Decide: [slot] released in [garden], [nearest] being the free
  /// destination nearest the release (the screen knows where that was).
  void dropInGarden(int slot, ChordQuality garden, int nearest) {
    final round = currentRound;
    if (round == null || !canDrag || _placed.containsKey(slot)) return;
    dragStarted();
    _audio.stopSpeaking();
    final right = round.slots[slot].quality == garden;
    _respond(correct: right);
    if (!right) {
      // Slides home. A single wrong garden says nothing (card 212).
      _returns++;
      _wrong();
      notifyListeners();
      return;
    }
    _wrongStreak = 0;
    _send(slot, nearest);
    if (_placed.length == round.slots.length) _finishRound(_token);
    notifyListeners();
  }

  /// Decide: released in the neutral portal — no answer at all. It goes
  /// home silently: nothing scored, nothing said (card 232).
  void dropInPortal(int slot) {
    if (!canDrag) return;
    dragStarted();
    _returns++;
    notifyListeners();
  }

  int _frontFree(ChordQuality garden) => freeIn(garden).last;

  /// [slot] leaves for destination [dest] in its own garden, and sounds as
  /// it lands, waking that garden's creatures.
  void _send(int slot, int dest) {
    final round = currentRound!;
    final garden = round.slots[slot].quality;
    _placed[slot] = dest;
    _audio.stop();
    notifyListeners();
    final token = _token;
    _landings.add(
      Timer(flight, () {
        if (token != _token && !_resolved) return;
        _landed.add(slot);
        _reactions[garden] = _reactions[garden]! + 1;
        unawaited(_sound(slot));
        notifyListeners();
      }),
    );
  }

  /// The round is answered: chime, count, rest, next.
  void _finishRound(int token) {
    if (_resolved) return;
    _resolved = true;
    _guidanceTimer?.cancel();
    _stallTimer?.cancel();
    _audio.playSfx(SfxType.correct);
    _correct++;
    _record();
    _status = GameStatus.showingFeedback;
    final done = ++_token;
    notifyListeners();
    _timer?.cancel();
    _timer = Timer(flight + ChordTimings.length + celebration, () {
      if (done != _token) return;
      _advance();
    });
  }

  /// Observe's earned arrow: each instrument goes to its own garden in
  /// turn, sounding as it lands.
  void tapArrow() {
    final round = currentRound;
    if (!showArrow || round == null) return;
    _audio.stopSpeaking();
    _audio.stop();
    _flying = true;
    final token = _token;
    notifyListeners();
    unawaited(() async {
      for (var slot = 0; slot < round.slots.length; slot++) {
        if (token != _token) return;
        _send(slot, _frontFree(round.slots[slot].quality));
        await _wait(flight + ChordTimings.length + observeStep);
      }
      if (token != _token) return;
      _finishRound(token);
    }());
  }

  /// The adult's Skip: logged as a skip, never scored.
  ///
  /// [endSet]: in a Journey stone Skip ends this game's part; its unplayed
  /// rounds go to the back of the stone (card 224), as the other games.
  void escape({bool endSet = false}) {
    if (_status == GameStatus.completed) return;
    _audio.stop();
    _audio.stopSpeaking();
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
    _audio.stopSpeaking();
    if (!_recorded) _record(leftSet: true);
  }

  void _record({bool skipped = false, bool leftSet = false}) {
    if (currentRound == null || _recorded) return;
    _recorded = true;
    _records.add(
      RoundInstrumentation(
        durationMs: _roundClock.elapsedMilliseconds,
        promptNumber: _index + 1,
        waitedForPlaythrough: _waitedForPlaythrough,
        firstResponseCorrect: agencyStage == AgencyStage.observe
            ? null
            : _firstCorrect,
        notesHeardBeforeFirstResponse: _heardBeforeFirst,
        listenAgainCount: _replays,
        wrongTapCount: _wrongAttempts,
        observeTapSequence: List.unmodifiable(_tapSequence),
        skipped: skipped,
        leftSet: leftSet,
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
    _cancelTimers();
    _audio.stop();
    _release();
    _status = GameStatus.completed;
    if (reward) _audio.playSfx(SfxType.reward);
    notifyListeners();
  }

  void _release() {
    _sounds.values.forEach(_audio.release);
    _sounds.clear();
  }

  void _cancelTimers() {
    _timer?.cancel();
    _guidanceTimer?.cancel();
    _stallTimer?.cancel();
    _consideringTimer?.cancel();
    for (final t in _landings) {
      t.cancel();
    }
    _landings.clear();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    ++_token;
    _cancelTimers();
    _audio.stop();
    _audio.stopSpeaking();
    _release();
    _rescue.dispose();
    super.dispose();
  }
}

/// How long a rendered chord sounds — the template's.
abstract final class ChordTimings {
  static const length = Duration(milliseconds: 1400);
}
