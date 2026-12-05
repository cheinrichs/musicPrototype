import 'dart:math' as math;

import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/audio/shared_voice_line.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/games/bright_dark/audio/bright_dark_audio.dart';
import 'package:ear_trainer/games/bright_dark/models/bright_dark_round.dart';
import 'package:ear_trainer/games/bright_dark/state/bright_dark_game_state.dart';
import 'package:ear_trainer/games/drag_rescue.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/models/game_status.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAudio implements BrightDarkAudio {
  final played = <BrightDarkChord>[];
  final spoken = <SpokenLine>[];
  final sfx = <SfxType>[];

  @override
  Future<(BrightDarkSound, BrightDarkSound)> preparePair(
    BrightDarkPair pair,
  ) async => (
    BrightDarkSound(pair.bright, const Duration(milliseconds: 1400)),
    BrightDarkSound(pair.dark, const Duration(milliseconds: 1400)),
  );

  @override
  Future<void> play(BrightDarkSound sound) async {
    played.add(sound.chord);
    await Future<void>.delayed(sound.length);
  }

  @override
  void stop() {}
  @override
  void release(BrightDarkSound sound) {}
  @override
  Future<void> playSfx(SfxType s) async => sfx.add(s);
  @override
  Future<void> speak(SpokenLine line) async {
    spoken.add(line);
    await Future<void>.delayed(const Duration(milliseconds: 600));
  }

  @override
  void stopSpeaking() {}
}

BrightDarkGameState _game(
  _FakeAudio audio,
  AgencyStage stage, {
  int rounds = 3,
}) => BrightDarkGameState(
  audio: audio,
  random: math.Random(3),
  agencyStage: stage,
  totalPrompts: rounds,
);

/// Lets the round's chords play through.
void _listen(FakeAsync async) => async.elapse(const Duration(seconds: 30));

void main() {
  test('Observe: both chords play, the arrow waits for both taps, then each '
      'goes to its own garden and the creatures wake', () {
    fakeAsync((async) {
      final audio = _FakeAudio();
      final g = _game(audio, AgencyStage.observe)..startGame();
      _listen(async);
      expect(audio.played, hasLength(2));
      expect(g.showArrow, isFalse);
      g.tapInstrument(0);
      expect(g.showArrow, isFalse);
      g.tapInstrument(1);
      async.elapse(const Duration(seconds: 2));
      expect(g.showArrow, isTrue);
      g.tapArrow();
      async.elapse(const Duration(seconds: 10));
      expect(g.reactionsOf(ChordQuality.bright), 1);
      expect(g.reactionsOf(ChordQuality.dark), 1);
      expect(g.currentPromptIndex, 1);
      expect(g.records.single.firstResponseCorrect, isNull);
      g.dispose();
    });
  });

  test('a SHORT instrument (the xylophone) is presented as three strikes, '
      'every other once (Cooper, 2026-12-04)', () {
    var sawXylophone = false;
    for (var seed = 0; seed < 40; seed++) {
      fakeAsync((async) {
        final audio = _FakeAudio();
        final g = BrightDarkGameState(
          audio: audio,
          random: math.Random(seed),
          agencyStage: AgencyStage.observe,
          totalPrompts: 3,
        )..startGame();
        _listen(async);
        final slots = g.currentRound!.slots;
        final expected = slots.fold<int>(
          0,
          (n, c) => n + c.instrument.introStrikes,
        );
        if (slots.any((c) => c.instrument == HighLowInstrument.xylophone)) {
          sawXylophone = true;
          expect(expected, greaterThan(slots.length));
        }
        expect(audio.played, hasLength(expected), reason: 'seed $seed');
        g.dispose();
      });
    }
    expect(sawXylophone, isTrue, reason: 'the draw reached a xylophone');
  });

  test('Explore: only the asking character is on screen, bright is Clef and '
      'dark is Piper', () {
    final g = _game(_FakeAudio(), AgencyStage.explore, rounds: 4)..startGame();
    expect(g.asked, ChordQuality.bright);
    expect(g.showsClef, isTrue);
    expect(g.showsPiper, isFalse);
    g.dispose();
  });

  test('Explore: bubbles sleep until both chords have played; a wrong pop '
      'wiggles, two in a row bring "Hmm", the right one sends it home', () {
    fakeAsync((async) {
      final audio = _FakeAudio();
      final g = _game(audio, AgencyStage.explore)..startGame();
      expect(g.bubblesActive, isFalse);
      // Both chords, and not yet the stall nudge.
      async.elapse(const Duration(seconds: 5));
      expect(g.bubblesActive, isTrue);
      final round = g.currentRound!;
      final right = round.slots.indexWhere((c) => c.quality == g.asked);
      final wrong = 1 - right;
      g.popBubble(wrong);
      expect(g.wigglesOf(wrong), 1);
      expect(audio.spoken, isEmpty, reason: 'never one error');
      g.popBubble(wrong);
      expect(audio.spoken, [SharedVoiceLine.clefHmm]);
      async.elapse(const Duration(seconds: 2));
      g.popBubble(right);
      async.elapse(BrightDarkGameState.bubbleBurst);
      expect(g.placedAt(right), isNotNull);
      expect(g.records.single.firstResponseCorrect, isFalse);
      async.elapse(const Duration(seconds: 6));
      expect(g.currentPromptIndex, 1);
      g.dispose();
    });
  });

  test('Decide: one pair, then two, then three across the set', () {
    final g = _game(_FakeAudio(), AgencyStage.decide, rounds: 9);
    g.startGame();
    expect(
      [for (var i = 0; i < 9; i++) g.pairsForRound(i)],
      [
        1, 1, 1, 2, 2, 2, 3, 3, 3, //
      ],
    );
    g.dispose();
  });

  test('Decide: the wrong garden sends it home and is a wrong answer; the '
      'portal sends it home and is NO answer; every one sorted ends the '
      'round', () {
    fakeAsync((async) {
      final audio = _FakeAudio();
      final g = _game(audio, AgencyStage.decide)..startGame();
      _listen(async);
      final round = g.currentRound!;
      final bright = round.slots.indexWhere(
        (c) => c.quality == ChordQuality.bright,
      );
      final dark = round.slots.indexWhere(
        (c) => c.quality == ChordQuality.dark,
      );

      g.dropInPortal(bright);
      expect(g.placedAt(bright), isNull);
      expect(g.returns, 1);

      g.dropInGarden(bright, ChordQuality.dark, 0);
      expect(g.placedAt(bright), isNull);
      expect(g.returns, 2);

      g.dropInGarden(bright, ChordQuality.bright, 1);
      expect(g.placedAt(bright), 1);
      expect(g.freeIn(ChordQuality.bright), [0, 2]);
      expect(g.resolved, isFalse);
      g.dropInGarden(dark, ChordQuality.dark, 2);
      expect(g.resolved, isTrue);
      expect(g.records.single.firstResponseCorrect, isFalse);
      expect(g.records.single.wrongTapCount, 1, reason: 'portal not counted');
      async.elapse(const Duration(seconds: 6));
      expect(g.currentPromptIndex, 1);
      g.dispose();
    });
  });

  test('Decide: tapping and tapping with no drag shows the ghost carrying '
      'an instrument to its own garden; picking one up ends it (card 158)', () {
    fakeAsync((async) {
      final g = _game(_FakeAudio(), AgencyStage.decide)..startGame();
      _listen(async);
      g.debugRoundElapsed = const Duration(seconds: 20);
      for (var i = 0; i < DragRescue.tapsNeeded; i++) {
        g.tapInstrument(i % g.currentRound!.slots.length);
        async.elapse(const Duration(milliseconds: 200));
      }
      final ghost = g.ghost!;
      expect(g.ghostPass, 1);
      final garden = g.currentRound!.slots[ghost.slot].quality;
      expect(ghost.dest, g.freeIn(garden).last);
      g.dragStarted();
      expect(g.ghost, isNull);
      for (var s = 0; s < g.currentRound!.slots.length; s++) {
        g.dropInGarden(
          s,
          g.currentRound!.slots[s].quality,
          g.freeIn(g.currentRound!.slots[s].quality).last,
        );
      }
      expect(g.records.single.ghostShown, isTrue);
      async.elapse(const Duration(seconds: 6));
      g.dispose();
    });
  });

  test('a set runs to the end and chimes', () {
    fakeAsync((async) {
      final audio = _FakeAudio();
      final g = _game(audio, AgencyStage.decide, rounds: 2)..startGame();
      for (var r = 0; r < 2; r++) {
        _listen(async);
        g.escape();
      }
      expect(g.status, GameStatus.completed);
      expect(audio.sfx.last, SfxType.reward);
      expect(g.records.every((r) => r.skipped), isTrue);
      g.dispose();
    });
  });

  test('IN A STONE, Skip ends the part: one skip logged, the set complete, '
      'no reward chime (card 224)', () {
    fakeAsync((async) {
      final audio = _FakeAudio();
      final g = _game(audio, AgencyStage.decide, rounds: 3)..startGame();
      _listen(async);
      g.escape(endSet: true);
      expect(g.status, GameStatus.completed);
      expect(g.records.single.skipped, isTrue);
      expect(audio.sfx, isNot(contains(SfxType.reward)));
      g.dispose();
    });
  });
}
