import 'dart:io';
import 'dart:math' as math;

import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/games/matching_grove/audio/grove_audio.dart';
import 'package:ear_trainer/games/matching_grove/state/grove_game_state.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/models/game_status.dart';
import 'package:flutter_test/flutter_test.dart';

const _len = Duration(milliseconds: 1340);

/// Plays nothing; every melody takes the template's length.
class _FakeGrove implements GroveAudio {
  final List<GroveMelody> prepared = [];
  final List<GroveMelody> played = [];
  final List<SfxType> sfx = [];

  @override
  Future<GroveMelody> prepare(HighLowInstrument i, List<int> m) async {
    final melody = GroveMelody(m, _len);
    prepared.add(melody);
    return melody;
  }

  @override
  Future<void> play(GroveMelody m) {
    played.add(m);
    return Future<void>.delayed(m.length);
  }

  @override
  void stop() {}
  @override
  void release(GroveMelody m) {}
  @override
  Future<void> playSfx(SfxType s) async => sfx.add(s);
}

/// Both melodies and the gap between.
const _comparison = Duration(milliseconds: 1340 * 2 + 700 + 20);

GroveGameState _game(
  _FakeGrove audio, {
  AgencyStage stage = AgencyStage.observe,
  int seed = 1,
}) => GroveGameState(
  audio: audio,
  random: math.Random(seed),
  agencyStage: stage,
  totalPrompts: 4,
);

void main() {
  testWidgets('melody A from the left grove, then melody B from the right; '
      'then the round waits', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio)..startGame();
    await tester.pump();
    expect(game.playingSide, 0);
    await tester.pump(_len);
    expect(game.playingSide, isNull, reason: 'the gap');
    await tester.pump(GroveGameState.melodyGap);
    expect(game.playingSide, 1);
    await tester.pump(_len + const Duration(milliseconds: 20));
    expect(game.playingSide, isNull);
    expect(game.heardBoth, isTrue);
    expect(game.status, GameStatus.awaitingInput);
    game.dispose();
  });

  testWidgets('A "SAME" PAIR IS ONE RENDERED MELODY PLAYED TWICE; a '
      'different pair is two (§13, guard 2)', (tester) async {
    for (var seed = 0; seed < 12; seed++) {
      final audio = _FakeGrove();
      final game = _game(audio, seed: seed)..startGame();
      await tester.pump(_comparison);
      final round = game.currentRound!;
      expect(audio.played, hasLength(2));
      if (round.same) {
        expect(audio.prepared, hasLength(1));
        expect(identical(audio.played[0], audio.played[1]), isTrue);
      } else {
        expect(audio.prepared, hasLength(2));
        expect(audio.played[0].midis, round.melodyA);
        expect(audio.played[1].midis, round.melodyB);
      }
      game.dispose();
    }
  });

  testWidgets('THE DRIFTING NOTES CARRY NO ANSWER: which grove sounds, and '
      'when, is identical for matching and different melodies', (tester) async {
    Future<List<(int, int?)>> trace(bool wantSame) async {
      for (var seed = 0; ; seed++) {
        final game = _game(_FakeGrove(), seed: seed)..startGame();
        if (game.currentRound!.same != wantSame) {
          game.dispose();
          await tester.pump(const Duration(seconds: 5));
          continue;
        }
        final out = <(int, int?)>[];
        for (var t = 0; t < 4200; t += 50) {
          out.add((t, game.playingSide));
          await tester.pump(const Duration(milliseconds: 50));
        }
        game.dispose();
        return out;
      }
    }

    expect(await trace(true), await trace(false));
  });

  testWidgets('Observe: the pair that shows the answer lights up once both '
      'have played; the arrow comes once BOTH pairs are touched; no tap '
      'advances', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio)..startGame();
    await tester.pump();
    expect(game.highlightStump, isNull);
    await tester.pump(_comparison);
    expect(game.highlightStump, game.currentRound!.answerStump);
    for (var i = 0; i < 6; i++) {
      game.tapPair(0);
    }
    expect(game.showArrow, isFalse);
    expect(game.currentPromptIndex, 0);
    game.tapPair(1);
    expect(game.showArrow, isTrue);
    game.tapArrow();
    expect(game.currentPromptIndex, 1);
    expect(game.records.single.firstResponseCorrect, isNull);
    game.dispose();
  });

  testWidgets('Explore: bubbles shown at once but ASLEEP; a pop on a '
      'sleeping bubble does nothing; awake together after both melodies', (
    tester,
  ) async {
    final audio = _FakeGrove();
    final game = _game(audio, stage: AgencyStage.explore)..startGame();
    await tester.pump();
    expect(game.bubblesShown, isTrue);
    expect(game.bubblesActive, isFalse);
    game.popBubble(game.currentRound!.answerStump);
    expect(game.burstStump, isNull);
    expect(game.wigglesOf(0) + game.wigglesOf(1), 0);
    await tester.pump(_comparison);
    expect(game.bubblesActive, isTrue);
    game.dispose();
  });

  testWidgets('Explore: a wrong pop wiggles and says NOTHING; the first pop '
      'is the answer; the right one bursts, shows its pair, and moves on', (
    tester,
  ) async {
    final audio = _FakeGrove();
    final game = _game(audio, stage: AgencyStage.explore)..startGame();
    await tester.pump(_comparison);
    final answer = game.currentRound!.answerStump;
    game.popBubble(1 - answer);
    game.popBubble(1 - answer);
    game.popBubble(1 - answer);
    expect(game.wigglesOf(1 - answer), 3);
    expect(audio.sfx, isEmpty, reason: 'silent: no nudge, no sound');
    game.popBubble(answer);
    expect(game.burstStump, answer);
    await tester.pump(GroveGameState.bubbleBurst);
    expect(game.answeredStump, answer);
    expect(audio.sfx, [SfxType.correct]);
    final r = game.records.single;
    expect(r.firstResponseCorrect, isFalse);
    expect(r.wrongTapCount, 3);
    expect(r.notesHeardBeforeFirstResponse, isTrue);
    await tester.pump(GroveGameState.celebration);
    expect(game.currentPromptIndex, 1);
    await tester.pump(_comparison);
    game.dispose();
  });

  testWidgets('Decide: a tap never answers; a wrong drop slides back with '
      'no word; the right one completes the pair', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio, stage: AgencyStage.decide)..startGame();
    await tester.pump(_comparison);
    final answer = game.currentRound!.answerCandidate;
    game.tapCandidate(0);
    game.tapCandidate(1);
    expect(game.resolved, isFalse);
    game.dropCandidate(1 - answer);
    expect(game.wrongDrops, 1);
    expect(game.placedCandidate, isNull);
    expect(audio.sfx, isEmpty);
    game.dropCandidate(answer);
    expect(game.placedCandidate, answer);
    expect(game.records.single.firstResponseCorrect, isFalse);
    await tester.pump(GroveGameState.celebration);
    expect(game.currentPromptIndex, 1);
    await tester.pump(_comparison);
    game.dispose();
  });

  testWidgets('Decide: a drop while the melodies still play is ALLOWED, and '
      'marked as not heard first (card 171: detect, never prevent)', (
    tester,
  ) async {
    final audio = _FakeGrove();
    final game = _game(audio, stage: AgencyStage.decide)..startGame();
    await tester.pump(const Duration(milliseconds: 300));
    game.dropCandidate(game.currentRound!.answerCandidate);
    final r = game.records.single;
    expect(r.notesHeardBeforeFirstResponse, isFalse);
    expect(r.waitedForPlaythrough, isFalse);
    await tester.pump(GroveGameState.celebration + _comparison);
    game.dispose();
  });

  testWidgets('a character tap hears both again; Skip logs a skip; the set '
      'ends', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio)..startGame();
    await tester.pump(_comparison);
    game.replay();
    await tester.pump();
    expect(game.playingSide, 0);
    await tester.pump(_comparison);
    expect(audio.played, hasLength(4));
    for (var i = 0; i < game.totalPrompts; i++) {
      game.escape();
    }
    expect(game.status, GameStatus.completed);
    expect(game.records.every((r) => r.skipped), isTrue);
    await tester.pump(_comparison);
    game.dispose();
  });

  testWidgets('a grove tap hears THAT grove alone again, and only once the '
      'pair has played (Cooper, 2026-12-04)', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio)..startGame();
    await tester.pump();
    game.replaySide(1);
    expect(game.playingSide, 0, reason: 'mid-pair: the tap is ignored');
    await tester.pump(_comparison);
    expect(audio.played, hasLength(2));
    final b = audio.played[1];
    game.replaySide(1);
    await tester.pump();
    expect(game.playingSide, 1);
    expect(game.status, GameStatus.playing);
    await tester.pump(_len + const Duration(milliseconds: 20));
    expect(audio.played, hasLength(3));
    expect(identical(audio.played.last, b), isTrue);
    expect(game.playingSide, isNull);
    expect(game.status, GameStatus.awaitingInput);
    game.dispose();
  });

  test('SILENT MEANS SILENT: no Grove code can reach a voice line, a nudge '
      'or any speech (Cooper, 2026-11-29)', () {
    final banned = RegExp(
      r'VoiceLine|playVoiceLine|NudgePool|NudgeSpeaker|SpokenLine|'
      r'voice_line\.dart|nudges\.dart|playClip',
    );
    for (final f
        in Directory('lib/games/matching_grove')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      // Code only: the docs may say what is NOT here.
      final code = f
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(code.contains(banned), isFalse, reason: f.path);
    }
  });
}
