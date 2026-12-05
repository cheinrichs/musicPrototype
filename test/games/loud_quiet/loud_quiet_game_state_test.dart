import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ear_trainer/games/high_low/widgets/high_low_caption.dart';
import 'package:ear_trainer/audio/audio_controller.dart';
import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/audio/strike_figure.dart';
import 'package:ear_trainer/games/drag_rescue.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/games/loud_quiet/models/loud_quiet_round.dart';
import 'package:ear_trainer/games/loud_quiet/state/loud_quiet_game_state.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/games/loud_quiet/models/dynamic_ladder.dart';
import 'package:ear_trainer/models/game_status.dart';
import 'package:ear_trainer/models/round_order.dart';
import 'package:ear_trainer/models/round_set_length.dart';
import 'package:ear_trainer/ui/components/answer_bubble.dart';

import '../../audio/timeline_audio.dart';

/// Records every sound asked for — the path and its gain — and plays nothing.
class _RecordingAudio implements AudioController {
  final List<(String, double)> notes = [];
  final List<String> lines = [];

  /// What every sample measures here — longer than a celebration, so a
  /// test can tell the round waiting for the sound from the timer.
  static const length = Duration(milliseconds: 1700);

  @override
  Future<Duration?> noteLength(String path) async => length;

  @override
  Future<void> playAssetForScale(String path, {double volume = 1.0}) async {
    notes.add((path, volume));
  }

  @override
  Future<void> playVoiceLine(SpokenLine line) async {
    lines.add(line.assetName);
  }

  @override
  Future<void> playVoiceLineAndAwait(SpokenLine line) async {
    lines.add(line.assetName);
  }

  @override
  Future<void> playSfx(SfxType sfx) async {}

  @override
  void stopCurrentNote() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

LoudQuietGameState _game(
  _RecordingAudio audio, {
  AgencyStage stage = AgencyStage.observe,
  int step = 0,
  int seed = 1,
}) => LoudQuietGameState(
  audio: audio,
  random: math.Random(seed),
  agencyStage: stage,
  step: step,
);

/// Lets the round's two opening sounds finish.
Future<void> _playThrough(WidgetTester tester) => tester.pump(
  LoudQuietGameState.noteGap * 2 + const Duration(milliseconds: 10),
);

void main() {
  testWidgets('every caption fits the top row on an SE: '
      '${HighLowCaption.maxLength} characters at most, written short rather '
      'than set small (card 216)', (tester) async {
    for (final stage in AgencyStage.values) {
      final game = _game(_RecordingAudio(), stage: stage)..startGame();
      await tester.pump();
      for (var i = 0; i < game.totalPrompts - 1; i++) {
        expect(
          game.captionText!.length,
          lessThanOrEqualTo(HighLowCaption.maxLength),
        );
        game.escape();
        await tester.pump();
      }
      game.dispose();
      await tester.pump(const Duration(seconds: 5));
    }
  });

  group('LoudQuietRound', () {
    test('both sides play the same note on the same instrument; only the '
        'level differs, by the step\'s gap (card 220)', () {
      final random = math.Random(3);
      const ladder = DynamicLadder.standard;
      for (var step = 0; step < ladder.length; step++) {
        for (var i = 0; i < 40; i++) {
          final r = LoudQuietRound.generate(
            ladder: ladder,
            step: step,
            asksLoud: i.isEven,
            random: random,
          );
          expect(r.instruments.toSet(), hasLength(1));
          expect(r.leftInstrument.availableMidis, contains(r.midi));
          expect(r.gapDb, ladder.playedGapDbAt(step));
        }
      }
    });

    test('the perceptual trim (card 207) cuts oboe most, flute and guitar '
        'a little, and nothing else; the needle ignores it', () {
      LoudQuietRound round(HighLowInstrument i) => LoudQuietRound(
        leftInstrument: i,
        rightInstrument: i,
        midi: 72,
        loudSide: 0,
        loudDb: 0,
        asksLoud: true,
      );
      double trimDb(HighLowInstrument i) =>
          20 * math.log(round(i).playbackGainOf(0)) / math.ln10;
      expect(trimDb(HighLowInstrument.oboe), closeTo(-3.0, 1e-9));
      expect(trimDb(HighLowInstrument.flute), closeTo(-1.5, 1e-9));
      expect(trimDb(HighLowInstrument.guitar), closeTo(-1.0, 1e-9));
      for (final i in [
        HighLowInstrument.cello,
        HighLowInstrument.piano,
        HighLowInstrument.trumpet,
        HighLowInstrument.violin,
        HighLowInstrument.bells,
      ]) {
        expect(round(i).playbackGainOf(0), 1.0, reason: i.name);
      }
      expect(
        trimDb(HighLowInstrument.oboe),
        lessThan(trimDb(HighLowInstrument.flute)),
        reason: 'oboe cut hardest',
      );
      // The quiet end must survive: no trim pushes a quiet sound more than
      // a few dB below the untrimmed quiet level.
      for (final db in LoudQuietRound.perceptualTrimDb.values) {
        expect(db, inInclusiveRange(-4.0, 0.0));
      }
    });

    test('the tuba is never drawn: too little of it reaches a phone '
        'speaker to survive the quiet end', () {
      final random = math.Random(9);
      for (var step = 0; step < DynamicLadder.standard.length; step++) {
        for (var i = 0; i < 60; i++) {
          final r = LoudQuietRound.generate(
            ladder: DynamicLadder.standard,
            step: step,
            asksLoud: true,
            random: random,
          );
          expect(r.leftInstrument, isNot(HighLowInstrument.tuba));
          expect(r.rightInstrument, isNot(HighLowInstrument.tuba));
        }
      }
    });

    test('the loud side lands on both sides over a session', () {
      final random = math.Random(5);
      final sides = {
        for (var i = 0; i < 30; i++)
          LoudQuietRound.generate(
            ladder: DynamicLadder.standard,
            step: 0,
            asksLoud: true,
            random: random,
          ).loudSide,
      };
      expect(sides, {0, 1});
    });

    test('target is the loud side when asking loud, the other when quiet', () {
      final loud = LoudQuietRound.generate(
        ladder: DynamicLadder.standard,
        step: 0,
        asksLoud: true,
        random: math.Random(1),
      );
      expect(loud.targetSide, loud.loudSide);
      final quiet = LoudQuietRound.generate(
        ladder: DynamicLadder.standard,
        step: 0,
        asksLoud: false,
        random: math.Random(1),
      );
      expect(quiet.targetSide, 1 - quiet.loudSide);
    });

    test('the dial reads up from zero below the quietest (card 208), BY '
        'RANK: in a pair the quiet one a short way and the loud one all the '
        'way, at the TIGHTEST step too (Cooper, 2026-12-02: it stopped at '
        'medium)', () {
      final round = LoudQuietRound.generate(
        ladder: DynamicLadder.standard,
        step: 2, // T3, the 8 dB pair
        asksLoud: true,
        random: math.Random(1),
      );
      expect(round.needlePositionOf(round.loudSide), 1);
      expect(
        round.needlePositionOf(round.quietSide),
        LoudQuietRound.quietPosition,
      );
      expect(LoudQuietRound.quietPosition, greaterThan(0), reason: 'off rest');
    });
  });

  group('LoudQuietGameState', () {
    testWidgets('a round opens by playing both sides at their trimmed '
        'gains', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio)..startGame();
      final round = game.currentRound!;
      await _playThrough(tester);
      expect(audio.notes.map((n) => n.$2).toList(), [
        round.playbackGainOf(0),
        round.playbackGainOf(1),
      ]);
      expect(game.status, GameStatus.awaitingInput);
      game.dispose();
    });

    // Card 208: every sound the dial is free to show sends the needle a
    // complete gesture; the screen plays it out (see dial_needle_test).
    for (final stage in [AgencyStage.observe, AgencyStage.explore]) {
      testWidgets('${stage.name}: each prompt sound sends a swing to its '
          'level, timed to the sample\'s real length', (tester) async {
        final audio = _RecordingAudio();
        final game = _game(audio, stage: stage)..startGame();
        final round = game.currentRound!;
        await tester.pump();
        final first = game.needleSwing!;
        expect(first.position, round.needlePositionOf(0));
        expect(first.length, _RecordingAudio.length);
        await tester.pump(LoudQuietGameState.noteGap);
        final second = game.needleSwing!;
        expect(second.serial, greaterThan(first.serial));
        expect(second.position, round.needlePositionOf(1));
        expect(game.dialLocked, isFalse);
        await _playThrough(tester);
        game.dispose();
      });
    }

    testWidgets('the same instrument tapped four times swings four times — '
        'the bug Cooper found', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await _playThrough(tester);
      final loud = game.currentRound!.loudSide;
      final serials = <int>{};
      for (var i = 0; i < 4; i++) {
        game.tapInstrument(loud);
        await tester.pump();
        serials.add(game.needleSwing!.serial);
        expect(game.needleSwing!.position, 1.0);
      }
      expect(serials, hasLength(4));
      await tester.pump(const Duration(seconds: 2));
      game.dispose();
    });

    testWidgets('Decide: the dial is locked — the prompt and taps never move '
        'it, a wrong drop leaves it shut — and the correct drop opens it: '
        'the instrument plays, the needle sweeps, and the round waits for '
        'the sound', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.decide)..startGame();
      await _playThrough(tester);
      expect(game.dialLocked, isTrue);
      expect(game.needleSwing, isNull, reason: 'prompt never moved it');
      final round = game.currentRound!;
      game.tapInstrument(round.loudSide);
      await tester.pump();
      expect(game.needleSwing, isNull, reason: 'taps never move it');

      game.dropInstrument(1 - round.targetSide);
      await tester.pump();
      expect(game.dialLocked, isTrue, reason: 'a wrong drop leaves it shut');
      await tester.pump(LoudQuietGameState.retryMinimum);

      audio.notes.clear();
      game.dropInstrument(round.targetSide);
      expect(game.dialLocked, isFalse);
      await tester.pump(LoudQuietGameState.dialOpenBeat);
      await tester.pump();
      expect(
        audio.notes.single.$1,
        contains(round.instrumentOf(round.targetSide).name),
      );
      expect(
        game.needleSwing!.position,
        round.needlePositionOf(round.targetSide),
      );
      expect(game.currentPromptIndex, 0);
      await tester.pump(LoudQuietGameState.celebration);
      expect(game.currentPromptIndex, 0, reason: 'the sound is still playing');
      await tester.pump(_RecordingAudio.length);
      expect(game.currentPromptIndex, 1);
      expect(game.dialLocked, isTrue, reason: 'locked again for the next');
      await tester.pump(const Duration(seconds: 6));
      game.dispose();
    });

    testWidgets('tapping the character who is not asking goes straight to '
        'the sounds (the giggle is retired); the asking one repeats her cue, '
        'then the sounds (card 195)', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await _playThrough(tester);
      final askerIsPiper = !game.asksLoud;
      final cue = audio.lines.single;
      audio.lines.clear();
      audio.notes.clear();
      game.tapCharacter(piper: !askerIsPiper);
      await _playThrough(tester);
      expect(audio.lines, isEmpty);
      expect(audio.notes, hasLength(2));
      audio.notes.clear();
      game.tapCharacter(piper: askerIsPiper);
      await _playThrough(tester);
      expect(audio.lines, [cue]);
      expect(audio.notes, hasLength(2));
      game.dispose();
    });

    testWidgets('a replay during a wrong drop\'s "not that one" does not '
        'strand it on screen', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.decide)..startGame();
      await _playThrough(tester);
      game.dropInstrument(1 - game.currentRound!.targetSide);
      expect(game.drop, LoudQuietDrop.retry);
      game.tapCharacter(piper: true);
      await tester.pump(LoudQuietGameState.retryMinimum);
      expect(game.drop, LoudQuietDrop.none);
      await _playThrough(tester);
      game.dispose();
    });

    testWidgets('a tap plays at that side\'s gain', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio)..startGame();
      await _playThrough(tester);
      audio.notes.clear();
      final round = game.currentRound!;
      game.tapInstrument(1 - round.loudSide);
      expect(audio.notes.single.$2, round.playbackGainOf(1 - round.loudSide));
      game.dispose();
    });

    testWidgets('Observe: the arrow comes once both are heard; tapping it '
        'sends both flying onto the meter, quiet one first, each sounding '
        'as it lands, then logs the round and moves on (card 231)', (
      tester,
    ) async {
      final audio = _RecordingAudio();
      final game = _game(audio)..startGame();
      await _playThrough(tester);
      game.tapInstrument(0);
      expect(game.showArrow, isFalse);
      game.tapInstrument(0);
      expect(game.showArrow, isFalse);
      game.tapInstrument(1);
      expect(game.showArrow, isTrue);
      final round = game.currentRound!;
      final loud = round.loudSide;
      audio.notes.clear();
      game.tapArrow();
      expect(game.observeFlightPlan, [1 - loud, loud]);
      expect(game.showArrow, isFalse, reason: 'its job is done');
      expect(game.currentPromptIndex, 0, reason: 'the flight is watched');
      expect(audio.notes, isEmpty, reason: 'nothing sounds until a landing');

      await tester.pump(LoudQuietGameState.observeFlightStepDuration);
      expect(audio.notes.single.$2, round.playbackGainOf(1 - loud));
      expect(game.needleSwing!.position, lessThan(1), reason: 'the quiet one');
      final quietSwing = game.needleSwing!.position;
      await tester.pump(LoudQuietGameState.observeFlightStepDuration);
      expect(audio.notes, hasLength(2));
      expect(audio.notes.last.$2, round.playbackGainOf(loud));
      expect(game.needleSwing!.position, greaterThan(quietSwing));

      // They rest there — for the loud one's whole sound — then move on.
      await tester.pump(LoudQuietGameState.observeFlightHold);
      expect(game.currentPromptIndex, 0);
      await tester.pump(
        _RecordingAudio.length - LoudQuietGameState.observeFlightHold,
      );
      expect(game.currentPromptIndex, 1);
      expect(game.isObserveFlying, isFalse);
      expect(game.records.single.observeTapSequence, [0, 0, 1]);
      expect(game.records.single.observeFlightOrder, [1 - loud, loud]);
      expect(game.records.single.firstResponseCorrect, isNull);
      expect(game.correctCount, 1);
      game.dispose();
    });

    testWidgets('Observe: during the flight, taps are IGNORED — not sounded, '
        'not queued — a character tap replays nothing, and Skip still '
        'works', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio)..startGame();
      await _playThrough(tester);
      game
        ..tapInstrument(0)
        ..tapInstrument(1)
        ..tapArrow();
      audio.notes.clear();
      for (var i = 0; i < 10; i++) {
        game.tapInstrument(i % 2);
        await game.tapCharacter(piper: i.isEven);
      }
      expect(audio.notes, isEmpty);
      expect(game.observeFlightPlan, isNotNull, reason: 'still flying');
      await tester.pump(LoudQuietGameState.observeFlightStepDuration * 2);
      expect(audio.notes, hasLength(2), reason: 'only the two landings');
      game.escape();
      expect(game.currentPromptIndex, 1);
      expect(game.records.single.skipped, isTrue);
      expect(game.records, hasLength(1), reason: 'the hold never re-records');
      await tester.pump(const Duration(seconds: 5));
      expect(game.records, hasLength(1));
      expect(game.currentPromptIndex, 1);
      game.dispose();
    });

    testWidgets('Observe: tapping after both are heard stays fully live — '
        'nothing is underway until the arrow', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio)..startGame();
      await _playThrough(tester);
      for (var i = 0; i < 20; i++) {
        game.tapInstrument(i % 2);
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(game.showArrow, isTrue);
      expect(game.advanceUnderway, isFalse);
      expect(game.currentPromptIndex, 0, reason: 'the child decides when');
      game.tapArrow();
      expect(game.advanceUnderway, isTrue);
      game.dispose();
    });

    testWidgets('Explore: the bubbles are shown from the start but ASLEEP; '
        'a pop on a sleeping bubble does nothing; they wake together once '
        'both sounds have played (Cooper, 2026-11-27)', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await tester.pump();
      expect(game.bubblesShown, isTrue);
      expect(game.bubblesActive, isFalse);
      game.popBubble(game.currentRound!.targetSide);
      expect(game.burstSide, isNull);
      expect(game.wigglesOf(0) + game.wigglesOf(1), 0, reason: 'no wiggle');
      await tester.pump(LoudQuietGameState.noteGap);
      expect(game.bubblesActive, isFalse, reason: 'one sound is not both');
      await tester.pump(LoudQuietGameState.noteGap);
      expect(game.bubblesActive, isTrue);
      game.dispose();
    });

    testWidgets('Explore: a tap during the opening sounds cuts them short, '
        'but the bubbles sleep until the child has heard BOTH', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await tester.pump();
      game.tapInstrument(0);
      expect(game.status, GameStatus.awaitingInput);
      expect(game.bubblesActive, isFalse);
      game.tapInstrument(0);
      expect(game.bubblesActive, isFalse);
      game.tapInstrument(1);
      expect(game.bubblesActive, isTrue);
      game.dispose();
    });

    testWidgets('Explore: a tap only listens; the FIRST POP is the answer — '
        'right bursts, flies, sounds as it lands, and the round moves on', (
      tester,
    ) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await _playThrough(tester);
      final round = game.currentRound!;
      final target = round.targetSide;
      for (var i = 0; i < 7; i++) {
        game.tapInstrument(i % 2);
      }
      expect(game.status, GameStatus.awaitingInput, reason: 'taps answer none');
      expect(game.records, isEmpty);
      audio.notes.clear();
      game.popBubble(target);
      expect(game.burstSide, target);
      expect(game.bubblesShown, isFalse);
      expect(game.bubblesActive, isFalse, reason: 'one answer');
      await tester.pump(LoudQuietGameState.bubbleBurst);
      expect(game.drop, LoudQuietDrop.correct);
      expect(game.records.single.firstResponseCorrect, isTrue);
      expect(game.records.single.notesHeardBeforeFirstResponse, isTrue);
      expect(game.records.single.wrongTapCount, 0, reason: 'taps are free');
      expect(audio.notes, isEmpty, reason: 'still in the air');
      await tester.pump(LoudQuietGameState.bubbleFlight);
      expect(audio.notes.single.$2, round.playbackGainOf(target));
      await tester.pump(_RecordingAudio.length);
      expect(game.currentPromptIndex, 1);
      game.dispose();
    });

    testWidgets('Explore: a wrong pop wiggles and never bursts, and is the '
        'first answer; two in a row bring one nudge in the asking '
        'character\'s voice, with the thinking pose', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await _playThrough(tester);
      audio.lines.clear(); // the round's cue
      final target = game.currentRound!.targetSide;
      game.popBubble(1 - target);
      expect(game.wigglesOf(1 - target), 1);
      expect(game.burstSide, isNull);
      expect(audio.lines, isEmpty, reason: 'one is never a pattern');
      game.popBubble(1 - target);
      expect(audio.lines.single, game.asksLoud ? 'clefHmm' : 'piperHmm');
      expect(game.isConsidering, isTrue);
      await tester.pump(LoudQuietGameState.retryMinimum);
      expect(game.isConsidering, isFalse);
      game.popBubble(target);
      await tester.pump(LoudQuietGameState.bubbleBurst);
      expect(game.records.single.firstResponseCorrect, isFalse);
      expect(game.records.single.wrongTapCount, 2);
      await tester.pump(const Duration(seconds: 3));
      game.dispose();
    });

    // Every interaction must behave correctly when tapped as fast as a child
    // can tap (docs/product/STANDING_RULES.md).
    testWidgets('Explore, popped and tapped as fast as a child can: one '
        'answer, recorded once, and the round still advances', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await _playThrough(tester);
      final target = game.currentRound!.targetSide;
      for (var i = 0; i < 60; i++) {
        game.popBubble(i.isEven ? target : 1 - target);
        game.tapInstrument(i % 2);
        if (i % 7 == 0) unawaited(game.tapCharacter(piper: i.isEven));
        await tester.pump(const Duration(milliseconds: 20));
        if (game.currentPromptIndex == 1) break;
      }
      await tester.pump(const Duration(seconds: 3));
      expect(game.currentPromptIndex, 1, reason: 'the round still advances');
      expect(game.records, hasLength(1), reason: 'recorded once');
      expect(game.records.single.firstResponseCorrect, isTrue);
      expect(game.correctCount, 1, reason: 'counted once');
      game.dispose();
    });

    testWidgets('Explore: guidance joins after six seconds', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await _playThrough(tester);
      expect(game.guidanceText, isNull);
      await tester.pump(LoudQuietGameState.guidanceDelay);
      expect(game.guidanceText, isNotNull);
      expect(game.captionText, isNotNull);
      game.dispose();
    });

    testWidgets('Decide: a tap only plays — nothing is answered', (
      tester,
    ) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.decide)..startGame();
      await _playThrough(tester);
      final target = game.currentRound!.targetSide;
      for (var i = 0; i < 6; i++) {
        game.tapInstrument(target);
      }
      expect(game.status, GameStatus.awaitingInput);
      expect(game.records, isEmpty);
      game.dispose();
    });

    testWidgets('Decide: tapping and tapping with no drag shows the ghost of '
        'the correct instrument; picking one up ends it (card 158)', (
      tester,
    ) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.decide)..startGame();
      await _playThrough(tester);
      game.debugRoundElapsed = const Duration(seconds: 20);
      for (var i = 0; i < DragRescue.tapsNeeded; i++) {
        game.tapInstrument(i % 2);
      }
      expect(game.ghostPass, 1);
      expect(game.ghostSide, game.currentRound!.targetSide);
      game.dragStarted();
      expect(game.ghostSide, isNull);
      game.dropInstrument(game.currentRound!.targetSide);
      expect(game.records.single.ghostShown, isTrue);
      game.dispose();
    });

    testWidgets('Decide: a wrong drop settles back with a nudge; the right '
        'one lands and scores', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.decide)..startGame();
      await _playThrough(tester);
      final target = game.currentRound!.targetSide;
      game.dropInstrument(1 - target);
      expect(game.drop, LoudQuietDrop.retry);
      expect(audio.lines, hasLength(1));
      await tester.pump(LoudQuietGameState.retryMinimum);
      expect(game.drop, LoudQuietDrop.none);
      game.dropInstrument(target);
      expect(game.drop, LoudQuietDrop.correct);
      expect(game.canDrop, isFalse);
      expect(game.correctCount, 1);
      expect(game.records.single.firstResponseCorrect, isFalse);
      // The lock opens and the instrument plays out before the next round.
      await tester.pump(LoudQuietGameState.dialOpenBeat);
      await tester.pump(_RecordingAudio.length);
      expect(game.currentPromptIndex, 1);
      expect(game.drop, LoudQuietDrop.none);
      game.dispose();
    });

    testWidgets('blocked order asks loud first, then quiet', (tester) async {
      final audio = _RecordingAudio();
      final game = LoudQuietGameState(
        audio: audio,
        random: math.Random(2),
        roundOrder: RoundOrder.blocked,
        totalPrompts: 5,
      )..startGame();
      final asks = <bool>[];
      for (var i = 0; i < game.totalPrompts; i++) {
        asks.add(game.asksLoud);
        game.escape();
      }
      expect(asks, [true, true, true, false, false]);
      game.dispose();
    });

    testWidgets('Skip logs the round as skipped, unscored, and a skip during '
        'the celebration is not logged twice', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio, stage: AgencyStage.decide)..startGame();
      await _playThrough(tester);
      game.escape();
      expect(game.records.single.skipped, isTrue);
      expect(game.correctCount, 0);
      await _playThrough(tester);
      game.dropInstrument(game.currentRound!.targetSide);
      game.escape();
      expect(game.records, hasLength(2));
      expect(game.records.last.skipped, isFalse);
      game.dispose();
    });

    test('the set length comes from the shared per-agency setting (card '
        '196): 3 at Observe, 4 at Explore, 5 at Decide', () {
      final audio = _RecordingAudio();
      for (final (stage, n) in [
        (AgencyStage.observe, 3),
        (AgencyStage.explore, 4),
        (AgencyStage.decide, 5),
      ]) {
        final game = _game(audio, stage: stage);
        expect(game.totalPrompts, n, reason: stage.name);
        game.dispose();
      }
    });

    testWidgets('a changed setting is what the set runs, fixed when the set '
        'starts', (tester) async {
      final audio = _RecordingAudio();
      final game = LoudQuietGameState(
        audio: audio,
        random: math.Random(1),
        agencyStage: AgencyStage.explore,
        roundSetLength: RoundSetLength.standard.withLength(
          AgencyStage.explore,
          2,
        ),
      )..startGame();
      expect(game.totalPrompts, 2);
      game.agencyStage = AgencyStage.decide;
      expect(game.totalPrompts, 2, reason: 'fixed for this set');
      game.escape();
      game.escape();
      expect(game.status, GameStatus.completed);
      game.dispose();
    });

    testWidgets('a short sound (the xylophone, live 2026-11-29) plays as '
        'the strike figure in the intro, three a side, and ONCE on a '
        'child\'s tap', (tester) async {
      // A set at T2 whose rounds deal the xylophone.
      LoudQuietGameState? game;
      late _RecordingAudio audio;
      for (var seed = 0; seed < 500 && game == null; seed++) {
        audio = _RecordingAudio();
        final g = _game(audio, stage: AgencyStage.explore, step: 1, seed: seed)
          ..startGame();
        if (g.currentRound!.instrumentOf(0) == HighLowInstrument.xylophone) {
          game = g;
        } else {
          g.dispose();
        }
      }
      expect(game, isNotNull, reason: 'T2 deals the xylophone');
      expect(HighLowInstrument.xylophone.introStrikes, 3);
      await tester.pump(
        LoudQuietGameState.noteGap * 2 + StrikeFigure.spacing * 4,
      );
      expect(audio.notes, hasLength(6), reason: 'three strikes, two sides');
      game!.tapInstrument(0);
      expect(audio.notes, hasLength(7), reason: 'a tap plays once');
      game.dispose();
    });

    test('the burst the game waits for is the bubble\'s own animation', () {
      expect(LoudQuietGameState.bubbleBurst, AnswerBubble.burstDuration);
    });

    testWidgets('the session completes after the last round', (tester) async {
      final audio = _RecordingAudio();
      final game = _game(audio)..startGame();
      for (var i = 0; i < game.totalPrompts; i++) {
        game.escape();
      }
      expect(game.status, GameStatus.completed);
      expect(game.records, hasLength(game.totalPrompts));
      game.dispose();
    });
  });

  group('THE VOICE LINES, wired 2026-12-01: rule 4 (talk in the gaps), who '
      'says what, and when', () {
    LoudQuietGameState make(
      TimelineAudio audio,
      AgencyStage stage, {
      int seed = 1,
      int step = 0,
      int rounds = 4,
    }) => LoudQuietGameState(
      audio: audio,
      random: math.Random(seed),
      agencyStage: stage,
      step: step,
      totalPrompts: rounds,
      roundOrder: RoundOrder.blocked,
    );

    Future<void> settle(WidgetTester tester, LoudQuietGameState game) async {
      for (var i = 0; i < 80 && game.status != GameStatus.awaitingInput; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> close(
      WidgetTester tester,
      LoudQuietGameState game,
      TimelineAudio audio,
    ) async {
      game.dispose();
      audio.close();
      await tester.pump(const Duration(seconds: 12));
    }

    for (var seed = 1; seed <= 8; seed++) {
      testWidgets('A0, seed $seed: the opening, each sound THEN its name, the '
          'taps\' names, the reactive line on a second tap, the sign-off — '
          'nothing over a sound or another line, three strikes included', (
        tester,
      ) async {
        final audio = TimelineAudio();
        final game = make(audio, AgencyStage.observe, seed: seed)..startGame();
        await tester.pump();
        await settle(tester, game);
        final loud = game.currentRound!.loudSide;
        String name(int side) =>
            side == loud ? 'lqClefThatsLoud' : 'lqPiperThatsQuiet';
        expect(audio.lines, ['lqClefTapBoth', name(0), name(1)]);
        audio.lines.clear();
        game.tapInstrument(0);
        await tester.pump(const Duration(seconds: 6));
        game.tapInstrument(1);
        await tester.pump(const Duration(seconds: 14));
        expect(audio.lines, [name(0), name(1), 'lqPiperYouDidIt']);
        audio.lines.clear();
        game.tapInstrument(loud);
        await tester.pump(const Duration(seconds: 5));
        expect(audio.lines, ['lqClefLookItJump'], reason: 'a second tap');
        game.tapInstrument(loud);
        await tester.pump(const Duration(seconds: 5));
        expect(audio.lines, ['lqClefLookItJump'], reason: 'occasional: once');
        game.tapArrow();
        await tester.pump(const Duration(seconds: 5));
        await settle(tester, game);
        expect(audio.lines, contains('lqPiperTapBoth'), reason: 'alternates');
        expect(audio.breaches, isEmpty);
        await close(tester, game, audio);
      });
    }

    testWidgets('A1: the intro line for each character\'s first ask, then the '
        'after line; a stall brings "Pop a bubble…" once; two wrong pops '
        'bring "Hmm"; nothing overlaps', (tester) async {
      final audio = TimelineAudio();
      final game = make(audio, AgencyStage.explore)..startGame();
      final cues = <String>[];
      for (var round = 0; round < 4; round++) {
        await tester.pump();
        await settle(tester, game);
        cues.add(audio.lines.last);
        if (round == 0) {
          await tester.pump(LoudQuietGameState.stallDelay);
          expect(audio.lines.last, 'clefPopWhenDecided');
          final wrong = 1 - game.currentRound!.targetSide;
          game.popBubble(wrong);
          game.popBubble(wrong);
          await tester.pump();
          expect(audio.lines.last, 'clefHmm');
          await tester.pump(const Duration(seconds: 10));
          expect(
            audio.lines.where((l) => l == 'clefPopWhenDecided'),
            hasLength(1),
          );
        }
        game.popBubble(game.currentRound!.targetSide);
        for (var i = 0; i < 40 && game.currentPromptIndex == round; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
      }
      expect(cues, [
        'lqClefListenPopLoud',
        'lqClefPopLoud',
        'lqPiperListenPopQuiet',
        'lqPiperPopQuiet',
      ]);
      expect(audio.breaches, isEmpty);
      await close(tester, game, audio);
    });

    for (final step in [0, 3, 5]) {
      testWidgets('A2 at step $step: the lock line for each character\'s '
          'first ask, then "Slide the … one over to the … end"; one wrong drop '
          'says nothing, two say "Hmm"; nothing overlaps, three instruments '
          'included', (tester) async {
        final audio = TimelineAudio();
        final game = make(audio, AgencyStage.decide, step: step)..startGame();
        final cues = <String>[];
        for (var round = 0; round < 4; round++) {
          await tester.pump();
          await settle(tester, game);
          cues.add(audio.lines.last);
          if (round == 0) {
            final wrong =
                (game.currentRound!.targetSide + 1) %
                game.currentRound!.sideCount;
            game.dropInstrument(wrong);
            await tester.pump(const Duration(seconds: 2));
            expect(audio.lines.last, 'lqClefDialLocked', reason: 'silent');
            game.dropInstrument(wrong);
            await tester.pump();
            expect(audio.lines.last, 'clefHmm');
            await tester.pump(const Duration(seconds: 2));
          }
          game.dropInstrument(game.currentRound!.targetSide);
          for (var i = 0; i < 40 && game.currentPromptIndex == round; i++) {
            await tester.pump(const Duration(milliseconds: 250));
          }
        }
        expect(cues, [
          'lqClefDialLocked',
          'lqClefSlideLoudFar',
          'lqPiperDialLocked',
          'lqPiperSlideQuietNear',
        ]);
        expect(audio.breaches, isEmpty);
        await close(tester, game, audio);
      });
    }
  });
}
