import 'package:flutter_test/flutter_test.dart';
import 'package:ear_trainer/audio/strike_figure.dart';
import 'package:ear_trainer/games/drag_rescue.dart';
import 'package:ear_trainer/games/high_low/models/round_instrumentation.dart';
import 'package:ear_trainer/games/high_low/services/agency_advancement.dart';
import 'package:ear_trainer/games/high_low/state/high_low_game_state.dart';
import 'package:ear_trainer/games/tier_progression.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/models/concept_tier.dart';

final _introPlaythrough =
    const Duration(milliseconds: 4700) + StrikeFigure.spacing * 6;
const _late = Duration(seconds: 20);

void main() {
  group('DragRescue (card 158)', () {
    testWidgets('fires on the eighth tap once the floor has passed, once', (
      tester,
    ) async {
      var changes = 0;
      final r = DragRescue(() => changes++)..startSet();
      for (var i = 1; i < DragRescue.tapsNeeded; i++) {
        r.tap(_late);
      }
      expect(r.pass, 0);
      r.tap(_late);
      expect((r.pass, r.shown, changes), (1, true, 1));
      r.tap(_late);
      expect(changes, 1, reason: 'once a round');
      await tester.pump(DragRescue.flight + DragRescue.rest);
      expect(r.pass, 2);
      await tester.pump(DragRescue.flight + DragRescue.rest);
      expect(r.pass, 0);
      await tester.pump(const Duration(seconds: 10));
      expect(r.pass, 0, reason: 'never loops');
    });

    testWidgets('taps before the floor never fire it; the next one after '
        'does', (tester) async {
      final r = DragRescue(() {})..startSet();
      for (var i = 0; i < 20; i++) {
        r.tap(const Duration(seconds: 5));
      }
      expect(r.pass, 0);
      r.tap(DragRescue.floor);
      expect(r.pass, 1);
      r.dispose();
    });

    testWidgets('a drag attempt keeps it away for the rest of the set', (
      tester,
    ) async {
      final r = DragRescue(() {})..startSet();
      r.dragStarted();
      r.startRound();
      for (var i = 0; i < 20; i++) {
        r.tap(_late);
      }
      expect(r.shown, isFalse);
      r.startSet();
      for (var i = 0; i < DragRescue.tapsNeeded; i++) {
        r.tap(_late);
      }
      expect(r.shown, isTrue, reason: 'a new set starts afresh');
      r.dispose();
    });
  });

  group('what a ghosted round counts for', () {
    const ghosted = RoundInstrumentation(
      promptNumber: 1,
      waitedForPlaythrough: true,
      firstResponseCorrect: true,
      notesHeardBeforeFirstResponse: true,
      listenAgainCount: 0,
      ghostShown: true,
    );

    test('it is no tier evidence: the ghost gave the answer', () {
      expect(TierEvidence.slotFor(ghosted, AgencyStage.decide), isNull);
    });

    test('three in a row move agency down from Decide', () {
      final e = AgencyAdvancement.evaluate(
        current: AgencyStage.decide,
        instrumentation: const [ghosted, ghosted, ghosted],
      );
      expect(e.change, AgencyChange.demote);
    });
  });

  group('High vs Low at Decide', () {
    Future<HighLowGameState> start(WidgetTester tester) async {
      final state = HighLowGameState(
        totalPrompts: 2,
        agencyStage: AgencyStage.decide,
        conceptTier: ConceptTier.t1,
      );
      state.startGame();
      await tester.pump();
      await tester.pump(_introPlaythrough);
      return state;
    }

    Future<void> tapMany(WidgetTester tester, HighLowGameState s) async {
      for (var i = 0; i < DragRescue.tapsNeeded; i++) {
        s.tapInstrument(i % 2);
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('tapping with no drag shows the ghost of the correct '
        'instrument twice, then stops', (tester) async {
      final state = await start(tester);
      state.debugRoundElapsed = _late;
      await tapMany(tester, state);
      expect(state.ghostPass, 1);
      expect(state.ghostSide, state.currentPrompt!.answerSide);
      await tester.pump(DragRescue.flight + DragRescue.rest);
      expect(state.ghostPass, 2);
      await tester.pump(DragRescue.flight + DragRescue.rest);
      expect(state.ghostPass, 0);
      expect(state.ghostSide, isNull);

      state.dropInstrument(state.currentPrompt!.answerSide);
      await tester.pump();
      expect(state.instrumentation.single.ghostShown, isTrue);
      await tester.pump(const Duration(seconds: 3));
      state.dispose();
    });

    testWidgets('picking an instrument up ends the ghost at once', (
      tester,
    ) async {
      final state = await start(tester);
      state.debugRoundElapsed = _late;
      await tapMany(tester, state);
      expect(state.ghostPass, 1);
      state.dragStarted();
      expect(state.ghostPass, 0);
      await tester.pump(const Duration(seconds: 5));
      expect(state.ghostPass, 0);
      state.dispose();
    });

    testWidgets('early in the round, the same taps show nothing', (
      tester,
    ) async {
      final state = await start(tester);
      state.debugRoundElapsed = const Duration(seconds: 6);
      await tapMany(tester, state);
      expect(state.ghostPass, 0);
      state.dropInstrument(state.currentPrompt!.answerSide);
      await tester.pump();
      expect(state.instrumentation.single.ghostShown, isFalse);
      await tester.pump(const Duration(seconds: 3));
      state.dispose();
    });
  });
}
