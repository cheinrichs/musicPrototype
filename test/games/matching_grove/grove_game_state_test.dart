import 'dart:math' as math;

import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/audio/shared_voice_line.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/games/drag_rescue.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/games/matching_grove/audio/grove_audio.dart';
import 'package:ear_trainer/games/matching_grove/audio/grove_voice_line.dart';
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
  Future<void> speak(SpokenLine line) async => spoken.add(line);
  @override
  void stopSpeaking() {}
  final List<SpokenLine> spoken = [];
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

  testWidgets('Observe: the answering pair lights up once both have played; '
      'tapping IT flies it up under the melody cards, the rows glow, then '
      'the arrow; the other pair only bounces; nothing advances alone', (
    tester,
  ) async {
    final audio = _FakeGrove();
    final game = _game(audio)..startGame();
    await tester.pump();
    expect(game.highlightStump, isNull);
    expect(game.melodyFaceUp, isTrue, reason: 'Observe: face up');
    await tester.pump(_comparison);
    final answer = game.currentRound!.answerStump;
    expect(game.highlightStump, answer);
    for (var i = 0; i < 6; i++) {
      game.tapPair(1 - answer);
    }
    expect(game.bouncesOf(1 - answer), 6);
    expect(game.flownStump, isNull);
    expect(game.showArrow, isFalse);
    game.tapPair(answer);
    expect(game.flownStump, answer);
    expect(game.showArrow, isTrue);
    expect(game.matched, isFalse, reason: 'still flying');
    await tester.pump(GroveGameState.answerFlight);
    expect(game.matched, isTrue);
    await tester.pump(const Duration(seconds: 10));
    expect(game.currentPromptIndex, 0, reason: 'never advances on its own');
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
    expect(audio.sfx, isEmpty, reason: 'a wrong pop makes no sound');
    expect(audio.spoken, [
      SharedVoiceLine.hmm(piper: true),
    ], reason: '"Hmm" on the SECOND wrong in a row, never the first');
    game.popBubble(answer);
    expect(game.burstStump, answer);
    await tester.pump(GroveGameState.bubbleBurst);
    expect(game.flownStump, answer, reason: 'the pair flies up');
    expect(audio.sfx, isEmpty, reason: 'the chime waits for the rows');
    final r = game.records.single;
    expect(
      r.firstResponseCorrect,
      isNull,
      reason: 'face up: an answer by eye is no evidence about hearing',
    );
    expect(r.wrongTapCount, 3);
    expect(r.notesHeardBeforeFirstResponse, isTrue);
    await tester.pump(GroveGameState.answerFlight);
    expect(game.matched, isTrue);
    expect(audio.sfx, [SfxType.correct]);
    expect(game.revealed, isFalse, reason: 'face up already: no turn');
    await tester.pump(GroveGameState.matchedHold);
    expect(game.currentPromptIndex, 1);
    await tester.pump(_comparison);
    game.dispose();
  });

  testWidgets('Decide: face-down melody cards; a tap never answers; a wrong '
      'drop slides back with no word and turns NOTHING over; the right one '
      'completes the pair, then the cards turn and the rows glow', (
    tester,
  ) async {
    final audio = _FakeGrove();
    final game = _game(audio, stage: AgencyStage.decide)..startGame();
    await tester.pump(_comparison);
    expect(game.melodyFaceUp, isFalse);
    final answer = game.currentRound!.answerCandidate;
    game.tapCandidate(0);
    game.tapCandidate(1);
    expect(game.resolved, isFalse);
    game.dropCandidate(1 - answer);
    expect(game.wrongDrops, 1);
    expect(game.placedCandidate, isNull);
    expect(game.melodyFaceUp, isFalse, reason: 'only a right answer turns');
    expect(audio.sfx, isEmpty);
    game.dropCandidate(answer);
    expect(game.placedCandidate, answer);
    expect(game.records.single.firstResponseCorrect, isFalse);
    expect(game.melodyFaceUp, isFalse, reason: 'the card flies in first');
    await tester.pump(GroveGameState.answerFlight);
    expect(game.revealed, isTrue);
    expect(game.melodyFaceUp, isTrue);
    expect(game.matched, isFalse, reason: 'still turning');
    await tester.pump(GroveGameState.flipTime + GroveGameState.flipStagger);
    expect(game.matched, isTrue);
    expect(audio.sfx, [SfxType.correct]);
    await tester.pump(GroveGameState.matchedHold);
    expect(game.currentPromptIndex, 1);
    await tester.pump(_comparison);
    game.dispose();
  });

  testWidgets('Decide: tapping and tapping with no drag shows the ghost of '
      'the right candidate; picking one up ends it (card 158)', (tester) async {
    final game = _game(_FakeGrove(), stage: AgencyStage.decide)..startGame();
    await tester.pump(_comparison);
    game.debugRoundElapsed = const Duration(seconds: 20);
    for (var i = 0; i < DragRescue.tapsNeeded; i++) {
      game.tapCandidate(i % 2);
    }
    final answer = game.currentRound!.answerCandidate;
    expect(game.ghostPass, 1);
    expect(game.ghostCandidate, answer);
    game.dragStarted();
    expect(game.ghostCandidate, isNull);
    game.dropCandidate(answer);
    expect(game.records.single.ghostShown, isTrue);
    await tester.pump(GroveGameState.answerFlight);
    await tester.pump(GroveGameState.flipTime + GroveGameState.flipStagger);
    await tester.pump(GroveGameState.matchedHold);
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
    await tester.pump(
      GroveGameState.celebrationFor(turnsOver: true) + _comparison,
    );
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

  testWidgets('a melody card comes out on its melody\'s LAST NOTE, once a '
      'round: a replay makes no new card', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio)..startGame();
    await tester.pump();
    expect(game.melodyCardShown(0), isFalse);
    await tester.pump(
      GroveGameState.emergeAt - const Duration(milliseconds: 10),
    );
    expect(game.melodyCardShown(0), isFalse);
    await tester.pump(const Duration(milliseconds: 20));
    expect(game.melodyCardShown(0), isTrue);
    expect(game.melodyCardShown(1), isFalse);
    await tester.pump(_comparison);
    expect(game.melodyCardShown(1), isTrue);
    game.replaySide(0);
    await tester.pump(_comparison);
    expect(game.melodyCardShown(0), isTrue);
    game.dispose();
  });

  test('THE MELODY CARDS ARE EXACTLY THE ANSWERING PAIR, in order: the '
      'Observe/Explore pair, and Decide\'s reference + right candidate', () {
    for (var seed = 0; seed < 40; seed++) {
      final game = _game(_FakeGrove(), seed: seed)..startGame();
      final r = game.currentRound!;
      for (final c in [0, 1]) {
        expect(r.pairVariant(r.answerStump, c), r.melodyVariant(c));
      }
      expect(r.referenceVariant, r.melodyVariant(0));
      expect(r.candidateVariant(r.answerCandidate), r.melodyVariant(1));
      // The two pairs differ: one identical, one not.
      expect(r.pairVariant(r.sameStump, 0), r.pairVariant(r.sameStump, 1));
      final other = 1 - r.sameStump;
      expect(r.pairVariant(other, 0) == r.pairVariant(other, 1), isFalse);
      game.dispose();
    }
  });

  testWidgets('IN A STONE, Skip ends the part: the round logged as a skip, '
      'the set complete, no reward chime (card 224)', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio, stage: AgencyStage.decide)..startGame();
    await tester.pump(_comparison);
    game.escape(endSet: true);
    expect(game.status, GameStatus.completed);
    expect(game.records.single.skipped, isTrue);
    expect(audio.sfx, isEmpty);
    game.dispose();
  });

  testWidgets('Explore: the stall nudge once, after the bubbles have been '
      'awake a while with no pop; never at Observe', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio, stage: AgencyStage.explore)..startGame();
    await tester.pump(_comparison);
    await tester.pump(
      GroveGameState.stallDelay - const Duration(milliseconds: 100),
    );
    expect(audio.spoken, isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    expect(audio.spoken, [SharedVoiceLine.stall(piper: true)]);
    await tester.pump(GroveGameState.stallDelay * 2);
    expect(audio.spoken, hasLength(1), reason: 'once a round');
    game.dispose();

    final observeAudio = _FakeGrove();
    final observe = _game(observeAudio)..startGame();
    await tester.pump(_comparison + GroveGameState.stallDelay * 2);
    expect(observeAudio.spoken, isEmpty);
    observe.dispose();
  });

  group('Cooper\'s lines (2026-12-05), heard as if recorded', () {
    setUp(() => GroveVoiceLine.debugRecorded = GroveVoiceLine.values.toSet());
    tearDown(() => GroveVoiceLine.debugRecorded = null);

    List<GroveVoiceLine> groveLines(_FakeGrove a) =>
        a.spoken.whereType<GroveVoiceLine>().toList();

    testWidgets('Observe: the intro BEFORE the melodies on each character\'s '
        'first round; what was heard after them; the cards line once the '
        'pair has flown', (tester) async {
      final audio = _FakeGrove();
      final game = _game(audio)..startGame();
      await tester.pump();
      expect(groveLines(audio), [GroveVoiceLine.grovePiperListen]);
      expect(audio.played, hasLength(1), reason: 'melody A after the intro');
      await tester.pump(_comparison);
      final same = game.currentRound!.same;
      expect(
        groveLines(audio).last,
        GroveVoiceLine.heard(piper: true, same: same),
      );
      game.tapPair(game.highlightStump!);
      await tester.pump(GroveGameState.answerFlight);
      expect(
        groveLines(audio).last,
        GroveVoiceLine.cards(piper: true, same: same),
      );
      // Round 2 is Clef's first: his intro. Round 3 is Piper's second: none.
      game.tapArrow();
      await tester.pump();
      expect(groveLines(audio).last, GroveVoiceLine.groveClefListen);
      await tester.pump(_comparison);
      game.tapPair(game.highlightStump!);
      await tester.pump(GroveGameState.answerFlight);
      final before = groveLines(audio).length;
      game.tapArrow();
      await tester.pump();
      expect(groveLines(audio).length, before, reason: 'no second intro');
      await tester.pump(_comparison);
      game.dispose();
    });

    testWidgets('Explore: the long instruction on each character\'s first '
        'round, the short ask after; a right pop says the cards line', (
      tester,
    ) async {
      final audio = _FakeGrove();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      final asks = <GroveVoiceLine>[];
      for (var i = 0; i < 3; i++) {
        await tester.pump();
        await tester.pump(_comparison);
        asks.add(groveLines(audio).last);
        final round = game.currentRound!;
        game.popBubble(round.answerStump);
        await tester.pump(GroveGameState.bubbleBurst);
        await tester.pump(GroveGameState.answerFlight);
        expect(
          groveLines(audio).last,
          GroveVoiceLine.cards(piper: i.isEven, same: round.same),
        );
        await tester.pump(GroveGameState.matchedHold);
      }
      expect(asks, [
        GroveVoiceLine.grovePiperExploreIntro,
        GroveVoiceLine.groveClefExploreIntro,
        GroveVoiceLine.grovePiperExploreAsk,
      ]);
      await tester.pump(_comparison);
      game.dispose();
    });

    testWidgets('Decide: the intro on each character\'s first round only', (
      tester,
    ) async {
      final audio = _FakeGrove();
      final game = _game(audio, stage: AgencyStage.decide)..startGame();
      final perRound = <List<GroveVoiceLine>>[];
      for (var i = 0; i < 3; i++) {
        final before = groveLines(audio).length;
        await tester.pump();
        await tester.pump(_comparison);
        perRound.add(groveLines(audio).sublist(before));
        game.dropCandidate(game.currentRound!.answerCandidate);
        await tester.pump(
          GroveGameState.celebrationFor(turnsOver: true) +
              const Duration(milliseconds: 20),
        );
      }
      expect(perRound[0], [GroveVoiceLine.grovePiperDecideIntro]);
      expect(perRound[1].first, GroveVoiceLine.groveClefDecideIntro);
      expect(
        perRound[2].where(
          (l) =>
              l == GroveVoiceLine.grovePiperDecideIntro ||
              l == GroveVoiceLine.groveClefDecideIntro,
        ),
        isEmpty,
      );
      await tester.pump(_comparison);
      game.dispose();
    });

    testWidgets('a replay never asks again', (tester) async {
      final audio = _FakeGrove();
      final game = _game(audio, stage: AgencyStage.explore)..startGame();
      await tester.pump();
      await tester.pump(_comparison);
      final n = groveLines(audio).length;
      game.replay();
      await tester.pump(_comparison);
      expect(groveLines(audio).length, n);
      game.dispose();
    });
  });

  testWidgets('UNRECORDED LINES STAY SILENT: no Grove line speaks before its '
      'take exists', (tester) async {
    final audio = _FakeGrove();
    final game = _game(audio)..startGame();
    await tester.pump();
    await tester.pump(_comparison);
    game.tapPair(game.highlightStump!);
    await tester.pump(GroveGameState.answerFlight);
    expect(audio.spoken.whereType<GroveVoiceLine>(), isEmpty);
    game.dispose();
  });

  testWidgets('ANY CARD HEARS BOTH MELODIES AGAIN, right or wrong (Cooper, '
      '2026-12-05): never before the first hearing, never a verdict', (
    tester,
  ) async {
    final audio = _FakeGrove();
    final game = _game(audio, stage: AgencyStage.explore)..startGame();
    await tester.pump();
    game.tapCard();
    game.tapPair(0);
    expect(audio.played, hasLength(1), reason: 'the first hearing runs on');
    await tester.pump(_comparison);
    for (final stump in [0, 1]) {
      final played = audio.played.length;
      game.tapPair(stump);
      await tester.pump();
      expect(game.playingSide, 0);
      await tester.pump(_comparison);
      expect(audio.played.length, played + 2);
    }
    expect(game.resolved, isFalse);
    expect(game.records, isEmpty, reason: 'a tap is not an answer');
    game.dispose();
  });
}
