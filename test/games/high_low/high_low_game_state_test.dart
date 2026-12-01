import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ear_trainer/audio/strike_figure.dart';
import 'package:ear_trainer/games/high_low/services/prompt_generator.dart';
import 'package:ear_trainer/games/high_low/widgets/high_low_caption.dart';
import 'package:ear_trainer/audio/audio_controller.dart';
import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import '../../audio/timeline_audio.dart';
import 'package:ear_trainer/models/concept_tier.dart';
import 'package:ear_trainer/models/game_status.dart';
import 'package:ear_trainer/models/pitch_direction.dart';
import 'package:ear_trainer/models/round_order.dart';
import 'package:ear_trainer/games/high_low/state/high_low_game_state.dart';

// Uses `testWidgets` (not plain `test`) purely to get Flutter's fake-async
// test zone, so `Future.delayed` inside HighLowGameState can be
// fast-forwarded with `tester.pump(duration)` instead of really waiting —
// no widgets are ever pumped. AudioController is left uninitialized
// throughout, which makes every playback call in it an immediate no-op
// (see AudioController.playNoteForScale's `if (!_isInitialized) return;`
// guard), so these tests never touch a real audio plugin.
/// Long enough for any round's intro to play both instruments through —
/// including a short-sounding one (the xylophone, live 2026-11-29) played as
/// the three-strike figure, which adds up to three strike spacings per side
/// (two between strikes, one before Observe's narration). The generator here
/// is unseeded, so any instrument may be dealt.
final _introPlaythrough =
    const Duration(milliseconds: 4700) + StrikeFigure.spacing * 6;

void main() {
  testWidgets('every caption fits the top row on an SE: '
      '${HighLowCaption.maxLength} characters at most (card 216)', (
    tester,
  ) async {
    for (final stage in AgencyStage.values) {
      final state = HighLowGameState(
        totalPrompts: 4,
        agencyStage: stage,
        roundOrder: RoundOrder.blocked,
      )..startGame();
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        expect(
          state.captionText!.length,
          lessThanOrEqualTo(HighLowCaption.maxLength),
          reason: state.captionText,
        );
        state.escape();
        await tester.pump();
      }
      state.dispose();
      await tester.pump(const Duration(seconds: 5));
    }
    for (final pole in ['higher', 'lower']) {
      expect(
        'Listen for the $pole one.'.length,
        lessThanOrEqualTo(HighLowCaption.maxLength),
      );
    }
  });

  group('HighLowGameState — Observe (A0)', () {
    testWidgets('a tap never cuts the intro, scores, or advances', (
      tester,
    ) async {
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.observe,
      );
      // Disposed explicitly at the end (this round's own 6-second nudge
      // timer — see HighLowGameState._finishIntro — is still pending once
      // awaitingInput is reached, and addTearDown's dispose only runs
      // after flutter_test's own pending-timer check) rather than via
      // addTearDown — see the matching comment on the "targetCharacterIsPiper"
      // test below.
      state.startGame();
      await tester.pump();
      expect(state.introPlaying, isTrue);

      state.tapInstrument(0);
      await tester.pump();
      expect(
        state.introPlaying,
        isTrue,
        reason: 'Observe never lets a tap interrupt the auto-play',
      );

      await tester.pump(_introPlaythrough);
      expect(state.status, GameStatus.awaitingInput);
      expect(state.correctCount, 0);
      expect(
        state.currentPromptIndex,
        0,
        reason: 'Observe never auto-advances',
      );
      state.dispose();
    });

    testWidgets(
      'targetCharacterIsPiper is meaningful and canDrop is false — Trello '
      'card 1SpHq2la: the target-pole character centers as a visual cue '
      'even here, but there is no drag at this stage',
      (tester) async {
        // RoundOrder.blocked needs at least 3 rounds to produce its
        // deterministic high-block-first sequence (see RoundSequencer) —
        // with that, round 1's target is always "higher", i.e. Clef's
        // pole, so targetCharacterIsPiper is deterministically false here
        // rather than a coin flip.
        final state = HighLowGameState(
          totalPrompts: 3,
          agencyStage: AgencyStage.observe,
          roundOrder: RoundOrder.blocked,
        );
        state.startGame();
        // Let the intro's own scheduled timer run to completion, same
        // reason the other tests in this file that don't otherwise
        // interact with the intro advance past it — but that alone isn't
        // enough any more: reaching awaitingInput schedules a further
        // 6-second nudge timer (Trello card 5tdMOMh3/xpAkja5b), which
        // would still be pending at teardown, so this disposes explicitly
        // at the end instead of via `addTearDown` (which runs *after*
        // flutter_test's own pending-timer assertion).
        await tester.pump();
        await tester.pump(_introPlaythrough);

        expect(state.currentPrompt, isNotNull);
        expect(
          state.targetCharacterIsPiper,
          isFalse,
          reason: 'round 1 targets the high pole, which Clef owns',
        );
        expect(
          state.canDrop,
          isFalse,
          reason: 'Observe has no drag interaction at all',
        );
        state.dispose();
      },
    );
  });

  group('HighLowGameState — Participate (A1)', () {
    testWidgets('a tap cuts the intro short and is never swallowed', (
      tester,
    ) async {
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.explore,
      );
      // Disposed explicitly at the end — see the matching comment on the
      // Observe "a tap never cuts the intro" test above (awaitingInput
      // schedules a 6-second nudge timer still pending at teardown).
      state.startGame();
      await tester.pump();
      expect(state.introPlaying, isTrue);

      state.tapInstrument(0);
      await tester.pump();

      expect(state.introPlaying, isFalse);
      expect(state.status, GameStatus.awaitingInput);
      expect(state.correctCount, 0, reason: 'no question, no wrong answers');
      state.dispose();
    });

    testWidgets(
      'escaping without tapping scores nothing — it is logged as a skip, '
      'its own event, not a completed round (Trello card 173, decided '
      '2026-10-12)',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 1,
          agencyStage: AgencyStage.explore,
        );
        addTearDown(state.dispose);
        state.startGame();
        await tester.pump();
        await tester.pump(_introPlaythrough);

        expect(state.status, GameStatus.awaitingInput);
        state.escape();
        await tester.pump();
        expect(state.status, GameStatus.completed);
        expect(state.results, isEmpty, reason: 'nothing scored');
        expect(state.instrumentation.single.skipped, isTrue);
      },
    );

    testWidgets(
      'targetCharacterIsPiper is meaningful and canDrop is false — Trello '
      'card 1SpHq2la: the target-pole character centers as a visual cue '
      'even here, but there is no drag at this stage',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 3,
          agencyStage: AgencyStage.explore,
          roundOrder: RoundOrder.blocked,
        );
        state.startGame();
        // Disposed explicitly at the end — see the matching comment on
        // the Observe version of this test above.
        await tester.pump();
        await tester.pump(_introPlaythrough);

        expect(state.currentPrompt, isNotNull);
        expect(
          state.targetCharacterIsPiper,
          isFalse,
          reason: 'round 1 targets the high pole, which Clef owns',
        );
        expect(
          state.canDrop,
          isFalse,
          reason: 'Participate has no drag interaction at all',
        );
        state.dispose();
      },
    );
  });

  group('Explore\'s bubbles (Trello card 231): tapping listens, popping '
      'answers', () {
    Future<(HighLowGameState, _OrderAudio)> start(WidgetTester tester) async {
      final audio = _OrderAudio();
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.explore,
        conceptTier: ConceptTier.t1,
        audio: audio,
      );
      state.startGame();
      await tester.pump();
      return (state, audio);
    }

    testWidgets('no bubble can be popped before both sounds have played', (
      tester,
    ) async {
      final (state, _) = await start(tester);
      expect(state.bubblesActive, isFalse);
      state.popBubble(state.currentPrompt!.targetSide);
      expect(state.burstSide, isNull);
      await tester.pump(_introPlaythrough);
      expect(state.bubblesActive, isTrue);
      state.dispose();
    });

    testWidgets('taps only play: however many right taps, the round stays '
        'open and nothing is answered', (tester) async {
      final (state, _) = await start(tester);
      await tester.pump(_introPlaythrough);
      final target = state.currentPrompt!.targetSide;
      for (var i = 0; i < 7; i++) {
        state.tapInstrument(target);
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(state.dragFeedback, DragFeedback.none);
      expect(state.bubblesActive, isTrue);
      expect(state.instrumentation, isEmpty);
      state.dispose();
    });

    testWidgets('a RIGHT pop is the first answer: it bursts, then the '
        'instrument flies and plays its note on landing, and the round '
        'resolves', (tester) async {
      final (state, audio) = await start(tester);
      await tester.pump(_introPlaythrough);
      final prompt = state.currentPrompt!;
      final target = prompt.targetSide;
      final path = (target == 0 ? state.leftInstrument : state.rightInstrument)
          .assetPathForMidi(target == 0 ? prompt.firstMidi : prompt.secondMidi);
      audio.events.clear();
      state.popBubble(target);
      expect(state.burstSide, target);
      expect(state.dragFeedback, DragFeedback.none, reason: 'bursting first');
      await tester.pump(HighLowGameState.bubbleBurst);
      expect(state.dragFeedback, DragFeedback.correct, reason: 'flying');
      expect(audio.events, isNot(contains('note:$path')));
      await tester.pump(HighLowGameState.bubbleFlight);
      expect(audio.events, contains('note:$path'), reason: 'on landing');
      final r = state.instrumentation.single;
      expect(r.firstResponseCorrect, isTrue);
      expect(r.notesHeardBeforeFirstResponse, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(state.currentPromptIndex, 1);
      state.dispose();
    });

    testWidgets('a WRONG pop wiggles and nothing else: no burst, the '
        'instrument never moves, it stays the round\'s first answer, and it '
        'counts as a wrong attempt', (tester) async {
      final (state, _) = await start(tester);
      await tester.pump(_introPlaythrough);
      final target = state.currentPrompt!.targetSide;
      state.popBubble(1 - target);
      await tester.pump(const Duration(seconds: 2));
      expect(state.wigglesOf(1 - target), 1);
      expect(state.burstSide, isNull);
      expect(state.dragFeedback, DragFeedback.none);
      expect(state.bubblesActive, isTrue, reason: 'try again, freely');
      state.popBubble(target);
      await tester.pump(const Duration(seconds: 1));
      final r = state.instrumentation.single;
      expect(r.firstResponseCorrect, isFalse);
      expect(r.wrongTapCount, 1);
      await tester.pump(const Duration(seconds: 2));
      state.dispose();
    });
  });

  group('the round\'s FIRST ANSWER, for tier evidence (Cooper, 2026-11-22): '
      'the first tap at Explore, the first drop at Decide', () {
    testWidgets('Decide: a tap is only listening; the first DROP is the '
        'answer', (tester) async {
      final state = HighLowGameState(
        totalPrompts: 2,
        agencyStage: AgencyStage.decide,
        conceptTier: ConceptTier.t1,
      );
      state.startGame();
      await tester.pump();
      await tester.pump(_introPlaythrough);
      final prompt = state.currentPrompt!;
      state.tapInstrument(1 - prompt.targetSide);
      await tester.pump(const Duration(milliseconds: 300));
      state.dropInstrument(prompt.targetSide);
      await tester.pump();
      expect(state.instrumentation.single.firstResponseCorrect, isTrue);
      await tester.pump(const Duration(seconds: 3));
      state.dispose();
    });
  });

  group('HighLowGameState — Trigger (A2)', () {
    testWidgets(
      'a correct drop records a result, shows correct feedback, and advances',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 2,
          agencyStage: AgencyStage.decide,
          conceptTier: ConceptTier.t1,
        );
        // Disposed explicitly at the end of this test (it starts a new
        // round's intro along the way) rather than via addTearDown — see
        // the comment there.
        state.startGame();
        await tester.pump();
        await tester.pump(_introPlaythrough);

        final prompt = state.currentPrompt!;
        expect(state.canDrop, isTrue);

        state.dropInstrument(prompt.targetSide);
        await tester.pump();

        expect(state.dragFeedback, DragFeedback.correct);
        expect(state.correctCount, 1);
        expect(state.instrumentation, hasLength(1));
        expect(state.instrumentation.single.waitedForPlaythrough, isTrue);
        expect(state.instrumentation.single.firstResponseCorrect, isTrue);
        expect(
          state.instrumentation.single.notesHeardBeforeFirstResponse,
          isTrue,
          reason: 'both notes had time to finish before this drop',
        );

        await tester.pump(const Duration(milliseconds: 1300));
        expect(
          state.currentPromptIndex,
          1,
          reason: 'a correct drop auto-advances',
        );
        // The next round's own intro has already started (with a fresh
        // pending timer of its own) — dispose explicitly rather than
        // leaving it for the test framework to notice as unfinished.
        state.dispose();
      },
    );

    group('the invalid-round rule (Trello card 171): measured against the '
        'NOTES, not the narration', () {
      testWidgets('a drop landing before either note has even started is never '
          'blocked (Trello: "i don\'t think i want to hide the drop targets '
          'ever" — detect and mark, never prevent) but is marked as having '
          'no evidence behind it', (tester) async {
        final state = HighLowGameState(
          totalPrompts: 2,
          agencyStage: AgencyStage.decide,
          conceptTier: ConceptTier.t1,
        );
        state.startGame();
        await tester.pump();

        final prompt = state.currentPrompt!;
        expect(
          state.canDrop,
          isTrue,
          reason: 'never gated on whether the prompt has played at all',
        );
        state.dropInstrument(prompt.targetSide);
        await tester.pump();

        expect(
          state.dragFeedback,
          DragFeedback.correct,
          reason: 'the drop itself is not prevented or judged differently',
        );
        expect(state.instrumentation, hasLength(1));
        expect(
          state.instrumentation.single.notesHeardBeforeFirstResponse,
          isFalse,
          reason: 'no evidence existed yet — this is an invalid measurement',
        );

        await tester.pump(const Duration(milliseconds: 1300));
        state.dispose();
      });

      testWidgets(
        'a drop landing while the second note is still ringing is also '
        'marked invalid — hearing only one of the two notes is not enough '
        'evidence either',
        (tester) async {
          final state = HighLowGameState(
            totalPrompts: 2,
            agencyStage: AgencyStage.decide,
            conceptTier: ConceptTier.t1,
          );
          state.startGame();
          await tester.pump();
          // Past the first note's ring-out, partway into the second's.
          await tester.pump(const Duration(milliseconds: 2600));

          final prompt = state.currentPrompt!;
          state.dropInstrument(prompt.targetSide);
          await tester.pump();

          expect(
            state.instrumentation.single.notesHeardBeforeFirstResponse,
            isFalse,
          );

          await tester.pump(const Duration(milliseconds: 1300));
          state.dispose();
        },
      );

      testWidgets(
        'a drop after both notes have fully rung out is marked valid, even '
        'on a tier with a replay in between',
        (tester) async {
          final state = HighLowGameState(
            totalPrompts: 2,
            agencyStage: AgencyStage.decide,
            conceptTier: ConceptTier.t1,
          );
          state.startGame();
          await tester.pump();
          await tester.pump(_introPlaythrough);
          state.tapCharacter(piper: false);
          await tester.pump();
          await tester.pump(_introPlaythrough);

          final prompt = state.currentPrompt!;
          state.dropInstrument(prompt.targetSide);
          await tester.pump();

          expect(
            state.instrumentation.single.notesHeardBeforeFirstResponse,
            isTrue,
          );

          await tester.pump(const Duration(milliseconds: 1300));
          state.dispose();
        },
      );
    });

    testWidgets(
      'a wrong drop is never a failure state — gentle retry, no score, no advance',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 2,
          agencyStage: AgencyStage.decide,
          conceptTier: ConceptTier.t1,
        );
        state.startGame();
        await tester.pump();
        await tester.pump(_introPlaythrough);

        final prompt = state.currentPrompt!;
        final wrongSide = 1 - prompt.targetSide;

        state.dropInstrument(wrongSide);
        await tester.pump();

        expect(state.dragFeedback, DragFeedback.retry);
        expect(state.correctCount, 0);
        expect(state.currentPromptIndex, 0);
        expect(state.instrumentation, isEmpty);

        // Retry delay, then a fresh listen replays automatically.
        await tester.pump(const Duration(milliseconds: 1500));
        expect(state.status, GameStatus.playing);
        await tester.pump(_introPlaythrough);

        expect(state.status, GameStatus.awaitingInput);
        expect(state.dragFeedback, DragFeedback.none);
        expect(state.canDrop, isTrue, reason: 'a real retry, not stuck');
        // Disposed explicitly (this second awaitingInput scheduled its
        // own fresh 6-second nudge timer, still pending here) rather than
        // via addTearDown — see the matching comment on the Observe "a
        // tap never cuts the intro" test.
        state.dispose();
      },
    );

    testWidgets('a drop always overrides — a new drop cancels a pending retry '
        'instead of being swallowed while its replay/voice line finishes '
        '(Trello card jmuMDPcT)', (tester) async {
      final state = HighLowGameState(
        totalPrompts: 2,
        agencyStage: AgencyStage.decide,
        conceptTier: ConceptTier.t1,
      );
      // Disposed explicitly at the end (the overriding correct drop below
      // starts a fresh advance timer of its own) rather than via
      // addTearDown — see the matching comment on "a correct drop..."
      // above.
      state.startGame();
      await tester.pump();
      await tester.pump(_introPlaythrough);

      final prompt = state.currentPrompt!;
      final wrongSide = 1 - prompt.targetSide;

      state.dropInstrument(wrongSide);
      await tester.pump();
      expect(state.dragFeedback, DragFeedback.retry);

      // Well before the retry's own 1400ms feedback pause (let alone its
      // replay) would naturally let a drop through again — a child's
      // drop right now must still be accepted immediately, not queued
      // behind the animation/sound that's still playing.
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        state.canDrop,
        isTrue,
        reason: 'a drop must always override, never be locked out',
      );

      state.dropInstrument(prompt.targetSide);
      await tester.pump();

      expect(
        state.dragFeedback,
        DragFeedback.correct,
        reason: 'the overriding drop is processed immediately',
      );
      expect(state.correctCount, 1);

      // Let the correct drop's own advance-to-next-round timer (and that
      // next round's fresh intro) run so nothing's left pending.
      await tester.pump(const Duration(milliseconds: 1300));
      state.dispose();
    });

    testWidgets('tapping an instrument explores but never commits an answer', (
      tester,
    ) async {
      final state = HighLowGameState(
        totalPrompts: 1,
        agencyStage: AgencyStage.decide,
      );
      // Disposed explicitly at the end — see the matching comment on the
      // Observe "a tap never cuts the intro" test above.
      state.startGame();
      await tester.pump();
      await tester.pump(_introPlaythrough);

      final prompt = state.currentPrompt!;
      state.tapInstrument(prompt.targetSide);
      await tester.pump();

      expect(
        state.status,
        GameStatus.awaitingInput,
        reason: 'a tap must never commit an answer, even the right side',
      );
      expect(state.correctCount, 0);
      state.dispose();
    });

    testWidgets(
      'the centered target character follows the target pole — Clef for '
      'high, Piper for low (Trello card 101)',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 5,
          agencyStage: AgencyStage.decide,
        );
        // Disposed explicitly at the end (escape below starts a new
        // round's intro along the way) rather than via addTearDown — see
        // the matching comment on the "escape always advances" test.
        state.startGame();
        await tester.pump();

        // Blocked round order (the default) always puts a "higher" target
        // first — see RoundSequencer.sequence.
        expect(state.currentPrompt!.targetDirection, PitchDirection.higher);
        expect(
          state.targetCharacterIsPiper,
          isFalse,
          reason: 'Clef owns the high pole, so she is the one asking',
        );
        // The caption is a slot-on-the-tree instruction, not a character's
        // name, since 2026-09-27 (see HighLowGameState.captionText's doc
        // comment) — it still agrees with the pole, just via direction
        // wording rather than naming Clef/Piper.
        expect(state.captionText!.toLowerCase(), contains('higher'));

        // ...then a "lower" target — this is the branch the reported bug
        // (Trello card 101) was actually in: Piper spoke while Clef stayed
        // centered.
        state.escape();
        await tester.pump();

        expect(state.currentPrompt!.targetDirection, PitchDirection.lower);
        expect(
          state.targetCharacterIsPiper,
          isTrue,
          reason: 'Piper owns the low pole, so she is the one asking',
        );
        expect(state.captionText!.toLowerCase(), contains('lower'));
        state.dispose();
      },
    );
  });

  group('HighLowGameState — the round set (Trello card 196)', () {
    test('the set length comes from the shared per-agency setting: 3 at '
        'Observe, 4 at Explore, 5 at Decide', () {
      for (final (stage, n) in [
        (AgencyStage.observe, 3),
        (AgencyStage.explore, 4),
        (AgencyStage.decide, 5),
      ]) {
        final state = HighLowGameState(agencyStage: stage);
        expect(state.totalPrompts, n, reason: stage.name);
        state.dispose();
      }
    });

    testWidgets('leaving with the close is its own event: the round is '
        'logged as left, not skipped and not scored', (tester) async {
      final state = HighLowGameState(
        agencyStage: AgencyStage.decide,
        audio: _RecordingAudio(),
      );
      state.startGame();
      await tester.pump(const Duration(seconds: 5));
      state.leaveSet();
      expect(state.instrumentation.single.leftSet, isTrue);
      expect(state.instrumentation.single.skipped, isFalse);
      expect(state.correctCount, 0);
      state.dispose();
    });
  });

  group('HighLowGameState — shared controls', () {
    // Trello card 195: tapping a character replays the round, the asking
    // character's cue first, then the notes; the other character never
    // repeats the cue.
    for (final stage in [AgencyStage.explore, AgencyStage.decide]) {
      testWidgets('${stage.name}: the asking character says the cue, then '
          'the notes play; the other character says nothing, never the cue '
          '(the giggle is retired)', (tester) async {
        final audio = _OrderAudio();
        final state = HighLowGameState(
          totalPrompts: 2,
          agencyStage: stage,
          audio: audio,
        );
        state.startGame();
        // Eight: room for the cue and a three-strike intro (the xylophone).
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 1200));
        }
        expect(state.status, GameStatus.awaitingInput);
        final askerIsPiper =
            state.currentPrompt!.targetDirection != PitchDirection.higher;

        audio.events.clear();
        state.tapCharacter(piper: askerIsPiper);
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 1200));
        }
        final cue = audio.events.first;
        expect(cue, startsWith('line:'));
        expect(cue, isNot(contains('giggle')));
        expect(audio.events.skip(1).take(2), everyElement(startsWith('note:')));
        expect(state.status, GameStatus.awaitingInput);

        audio.events.clear();
        state.tapCharacter(piper: !askerIsPiper);
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 1200));
        }
        expect(audio.events.first, startsWith('note:'));
        expect(audio.events.where((e) => e.startsWith('line:')), isEmpty);
        // One note per instrument, or three for a short-sounding one (the
        // strike figure).
        expect(
          audio.events,
          hasLength(
            state.leftInstrument.introStrikes +
                state.rightInstrument.introStrikes,
          ),
        );
        expect(audio.events, everyElement(startsWith('note:')));
        expect(state.instrumentation, isEmpty);
        state.escape();
        expect(state.instrumentation.single.listenAgainCount, 2);
        state.dispose();
      });
    }

    testWidgets('escape always advances immediately, mid-intro, unscored', (
      tester,
    ) async {
      final state = HighLowGameState(
        totalPrompts: 2,
        agencyStage: AgencyStage.decide,
      );
      // Disposed explicitly at the end of this test (it starts a new
      // round's intro along the way) rather than via addTearDown.
      state.startGame();
      await tester.pump();
      expect(state.status, GameStatus.playing);

      state.escape();
      await tester.pump();

      expect(state.currentPromptIndex, 1);
      expect(state.correctCount, 0);
      // The next round's own intro has already started — see the
      // matching comment above.
      state.dispose();
    });

    testWidgets('escape on the last prompt completes the session', (
      tester,
    ) async {
      final state = HighLowGameState(
        totalPrompts: 1,
        agencyStage: AgencyStage.observe,
      );
      addTearDown(state.dispose);
      state.startGame();
      await tester.pump();

      state.escape();
      await tester.pump();

      expect(state.status, GameStatus.completed);
    });

    testWidgets('escape is available at every stage, from the very start, and '
        'never gated on anything the child has or hasn\'t done (Trello '
        'card xpAkja5b, "the adult\'s persistent skip")', (tester) async {
      for (final stage in AgencyStage.values) {
        final state = HighLowGameState(totalPrompts: 2, agencyStage: stage);
        state.startGame();
        await tester.pump();
        expect(state.status, isNot(GameStatus.completed));

        state.escape();
        await tester.pump();

        expect(
          state.currentPromptIndex,
          1,
          reason: '$stage: escape advances immediately, no criterion',
        );
        state.dispose();
      }
    });
  });

  group('HighLowGameState — the earned arrow (Trello card xpAkja5b)', () {
    testWidgets(
      'invisible until both instruments have been tapped, at any elapsed '
      'time — never appears on its own, unlike the timed move-on control '
      'this replaced',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 2,
          agencyStage: AgencyStage.observe,
        );
        state.startGame();
        await tester.pump();
        expect(state.showArrow, isFalse);

        // Well past where the old 6-second nudge would have fired — still
        // invisible, because nothing has been tapped.
        await tester.pump(const Duration(seconds: 10));
        expect(
          state.showArrow,
          isFalse,
          reason: 'time alone must never reveal it',
        );

        state.tapInstrument(0);
        await tester.pump();
        expect(
          state.showArrow,
          isFalse,
          reason: 'only one of the two instruments has been tapped so far',
        );

        state.tapInstrument(1);
        await tester.pump();
        expect(
          state.showArrow,
          isTrue,
          reason: 'both instruments have now been tapped at least once',
        );
        state.dispose();
      },
    );

    testWidgets(
      'tapping the same side twice never earns it — both sides, not one '
      'twice',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 1,
          agencyStage: AgencyStage.observe,
        );
        state.startGame();
        await tester.pump();

        state.tapInstrument(0);
        await tester.pump();
        state.tapInstrument(0);
        await tester.pump();

        expect(state.showArrow, isFalse);
        state.dispose();
      },
    );

    testWidgets('never appears outside Observe', (tester) async {
      for (final stage in [AgencyStage.explore, AgencyStage.decide]) {
        final state = HighLowGameState(totalPrompts: 1, agencyStage: stage);
        state.startGame();
        await tester.pump();
        await tester.pump(_introPlaythrough);

        state.tapInstrument(0);
        await tester.pump();
        state.tapInstrument(1);
        await tester.pump();

        expect(state.showArrow, isFalse, reason: '$stage');
        state.dispose();
      }
    });

    testWidgets(
      'tapArrow records the round as complete and advances — no sparkle, '
      'no note replay, no travel animation, since Observe has no target '
      'to demonstrate',
      (tester) async {
        final state = HighLowGameState(
          observeFlight: false,
          totalPrompts: 2,
          agencyStage: AgencyStage.observe,
        );
        state.startGame();
        await tester.pump();
        state.tapInstrument(0);
        await tester.pump();
        state.tapInstrument(1);
        await tester.pump();
        expect(state.showArrow, isTrue);

        state.tapArrow();
        await tester.pump();

        expect(state.correctCount, 1);
        expect(state.instrumentation, hasLength(1));
        expect(state.currentPromptIndex, 1);
        state.dispose();
      },
    );

    testWidgets('does nothing before showArrow is true', (tester) async {
      final state = HighLowGameState(
        totalPrompts: 1,
        agencyStage: AgencyStage.observe,
      );
      state.startGame();
      await tester.pump();
      expect(state.showArrow, isFalse);

      state.tapArrow();
      await tester.pump();

      expect(
        state.correctCount,
        0,
        reason:
            'not earned yet, and the method guards against being '
            'called anyway',
      );
      state.dispose();
    });
  });

  group('HighLowGameState — captions (Trello card 5tdMOMh3)', () {
    testWidgets(
      'Observe shares one caption for both poles — it must not name which '
      'character owns which pole',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 3,
          agencyStage: AgencyStage.observe,
          roundOrder: RoundOrder.blocked,
        );
        // Disposed explicitly at the end (escape below starts a second
        // round whose own intro is still mid-flight, and the first
        // round's own timers may not have finished either) rather than
        // via addTearDown — see the matching comment on the Observe "a
        // tap never cuts the intro" test.
        state.startGame();
        await tester.pump();

        expect(state.captionText, 'Encourage them to tap both.');
        expect(state.captionText, isNot(contains('Clef')));
        expect(state.captionText, isNot(contains('Piper')));

        state.escape();
        await tester.pump();
        expect(
          state.captionText,
          'Encourage them to tap both.',
          reason: 'the low-pole round gets the identical caption',
        );
        state.dispose();
      },
    );

    testWidgets('Participate names the pole (higher/lower)', (tester) async {
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.explore,
        roundOrder: RoundOrder.blocked,
      );
      // Disposed explicitly at the end — see the matching comment on the
      // Observe caption test above.
      state.startGame();
      await tester.pump();

      expect(state.currentPrompt!.targetDirection, PitchDirection.higher);
      expect(state.captionText, contains('higher one'));

      state.escape();
      await tester.pump();
      expect(state.currentPrompt!.targetDirection, PitchDirection.lower);
      expect(state.captionText, contains('lower one'));
      state.dispose();
    });

    testWidgets(
      'the secondary Participate caption only appears ~6s in, and only '
      'for Participate',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 1,
          agencyStage: AgencyStage.explore,
        );
        state.startGame();
        await tester.pump();
        await tester.pump(_introPlaythrough);

        expect(state.secondaryCaptionText, isNull);

        await tester.pump(const Duration(seconds: 6));
        expect(state.secondaryCaptionText, isNotNull);
        expect(state.secondaryCaptionText, contains('Listen for the'));
        expect(
          state.secondaryCaptionText,
          isNot(contains('tap')),
          reason: 'names no gesture: the bubble replaces tapping (card 231)',
        );
        state.dispose();
      },
    );
  });

  group('HighLowGameState — speaking indicator (Trello card PIm7xE6n)', () {
    testWidgets(
      'nobody speaks before the game starts; the correct character speaks '
      'once a Trigger round prompt begins',
      (tester) async {
        final state = HighLowGameState(
          // RoundOrder.blocked needs at least 3 rounds to produce its
          // deterministic high-block-first sequence (see
          // RoundSequencer.sequence — below that it falls back to a
          // per-round coin flip). This test was checking round 1's
          // direction and used totalPrompts: 1, so it was actually
          // asserting against an unseeded random draw — passed locally by
          // chance, failed on CI when the draw came up "lower" instead.
          totalPrompts: 3,
          agencyStage: AgencyStage.decide,
          roundOrder: RoundOrder.blocked,
        );
        // Disposed explicitly at the end — see the matching comment on
        // the Observe "a tap never cuts the intro" test above.
        expect(state.speakingIsPiper, isNull);
        expect(state.speakingLine, isNull);
        final generationBeforeSpeaking = state.speakingGeneration;

        state.startGame();
        // Checked synchronously, with no `await` in between: [_speak]
        // sets [speakingIsPiper] before its own first `await`, and with
        // AudioController uninitialized in this test environment (see
        // this file's class doc), that `await` resolves on the very next
        // microtask — a `tester.pump()` here would already see it
        // cleared back to null.
        expect(
          state.speakingIsPiper,
          isFalse,
          reason:
              'Round 1 (blocked order) targets "higher", Clef\'s pole, '
              'so Clef speaks the "give me the high one" prompt',
        );
        expect(
          state.speakingLine,
          isNotNull,
          reason:
              'the speaking-pulse widget needs a line to look up its '
              'envelope by',
        );
        expect(
          state.speakingGeneration,
          greaterThan(generationBeforeSpeaking),
          reason:
              'bumped so the speaking-pulse widget can tell a new line '
              'started even when the same character keeps speaking',
        );

        await tester.pump();
        await tester.pump(_introPlaythrough);
        expect(
          state.speakingIsPiper,
          isNull,
          reason: 'nobody is speaking once the line has finished playing',
        );
        expect(state.speakingLine, isNull);
        state.dispose();
      },
    );
  });

  group('HighLowGameState — a tap rings like the scripted playback', () {
    testWidgets(
      'tapping an instrument holds its note effect (playingIndex) for the '
      "same ring the opening cue uses, then clears — playback resolves as "
      'soon as a note *starts*, so without this the notes flashed for a '
      'frame and a tap felt dead next to the scripted cue',
      (tester) async {
        final state = HighLowGameState(
          totalPrompts: 3,
          agencyStage: AgencyStage.explore,
        );
        state.startGame();
        await tester.pump();
        await tester.pump(_introPlaythrough);
        expect(state.status, GameStatus.awaitingInput);
        expect(state.playingIndex, isNull);

        state.tapInstrument(0);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          state.playingIndex,
          0,
          reason: 'the tapped instrument is still ringing shortly after',
        );
        await tester.pump(const Duration(milliseconds: 1500));
        expect(state.playingIndex, 0, reason: 'still inside the 2.3s ring');

        await tester.pump(const Duration(milliseconds: 900));
        expect(state.playingIndex, isNull, reason: 'the ring has ended');

        // A second tap on the other instrument takes over, and the first
        // tap's ring must not clear the second's early.
        state.tapInstrument(0);
        await tester.pump(const Duration(milliseconds: 1500));
        state.tapInstrument(1);
        await tester.pump(const Duration(milliseconds: 1500));
        expect(
          state.playingIndex,
          1,
          reason: "the earlier tap's timer must not cut the newer ring short",
        );
        await tester.pump(const Duration(milliseconds: 1000));
        expect(state.playingIndex, isNull);
        state.dispose();
      },
    );
  });

  group('HighLowGameState — agency bounds the tier (docs/product/'
      'ADVANCEMENT_SIGNALS.md)', () {
    testWidgets(
      'a three-note tier requested below A2 plays as the highest tier that '
      'agency can reach, and never generates a third note',
      (tester) async {
        for (final stage in [AgencyStage.observe, AgencyStage.explore]) {
          final state = HighLowGameState(
            totalPrompts: 3,
            agencyStage: stage,
            conceptTier: ConceptTier.t8,
          );
          expect(
            state.conceptTier,
            stage == AgencyStage.observe ? ConceptTier.t1 : ConceptTier.t4,
            reason: '$stage',
          );
          state.startGame();
          await tester.pump();
          expect(state.currentPrompt!.thirdMidi, isNull, reason: '$stage');
          state.dispose();
        }
      },
    );

    testWidgets('at A2 the requested three-note tier is honored', (
      tester,
    ) async {
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.decide,
        conceptTier: ConceptTier.t5,
      );
      expect(state.conceptTier, ConceptTier.t5);
      state.startGame();
      await tester.pump();
      expect(state.currentPrompt!.thirdMidi, isNotNull);
      state.dispose();
    });
  });

  group('HighLowGameState — Observe tap highlights and tap telemetry (Trello '
      'card: persistent tap highlights, child-controlled advance)', () {
    testWidgets('a tapped instrument stays highlighted for the whole round, '
        'after the momentary playing ring has long since gone', (tester) async {
      final state = HighLowGameState(
        totalPrompts: 2,
        agencyStage: AgencyStage.observe,
      );
      state.startGame();
      await tester.pump();

      expect(state.observeHighlightedSides, isEmpty);
      state.tapInstrument(0);
      await tester.pump(const Duration(seconds: 10));
      expect(state.observeHighlightedSides, {0});
      state.dispose();
    });

    testWidgets('the highlight is Observe-only — every other stage reports no '
        'highlight at all', (tester) async {
      final state = HighLowGameState(
        totalPrompts: 1,
        agencyStage: AgencyStage.explore,
      );
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      await tester.pump();
      expect(state.observeHighlightedSides, isEmpty);
      state.dispose();
    });

    testWidgets('the arrow records every tap in order, repeats included, on '
        'the completed round', (tester) async {
      final state = HighLowGameState(
        observeFlight: false,
        totalPrompts: 2,
        agencyStage: AgencyStage.observe,
      );
      state.startGame();
      await tester.pump();
      state.tapInstrument(1);
      await tester.pump();
      state.tapInstrument(0);
      await tester.pump();
      state.tapInstrument(1);
      await tester.pump();
      state.tapArrow();
      await tester.pump();

      expect(state.instrumentation.last.observeTapSequence, [1, 0, 1]);
      state.dispose();
    });

    testWidgets('a new round starts with an empty sequence — one round\'s taps '
        'never leak into the next', (tester) async {
      final state = HighLowGameState(
        observeFlight: false,
        totalPrompts: 3,
        agencyStage: AgencyStage.observe,
      );
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      state.tapArrow();
      await tester.pump();

      state.tapInstrument(0);
      await tester.pump();
      state.tapInstrument(1);
      await tester.pump();
      state.tapArrow();
      await tester.pump();

      expect(state.instrumentation.last.observeTapSequence, [0, 1]);
      state.dispose();
    });
  });

  group('Drag captions name the destination, never the direction of travel '
      '(2026-10-05: "up the tree" was backwards for the lower pole)', () {
    testWidgets('the higher pole goes up on top; the lower goes down at the '
        'bottom — no caption describes motion', (tester) async {
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.decide,
        roundOrder: RoundOrder.blocked,
      );
      state.startGame();
      await tester.pump();
      expect(state.captionText, 'Higher one goes on top.');
      state.escape();
      await tester.pump();
      expect(state.captionText, 'Lower one goes below.');
      for (final caption in [
        'Higher one goes on top.',
        'Lower one goes below.',
      ]) {
        expect(caption, isNot(contains('drag')));
        expect(caption, isNot(contains('tree')));
      }
      state.dispose();
    });
  });

  group('Observe flight to the tree — state machine (Trello card 173: '
      'instruments fly to the tree one at a time, lowest pitch first; behind '
      'observeFlight, off for children until seen on a device)', () {
    HighLowGameState flightState({int totalPrompts = 2}) => HighLowGameState(
      totalPrompts: totalPrompts,
      agencyStage: AgencyStage.observe,
      roundOrder: RoundOrder.blocked,
      observeFlight: true,
    );

    /// Both flights and the hold after them: the whole sequence.
    final wholeFlight =
        HighLowGameState.observeFlightStepDuration * 2 +
        HighLowGameState.observeFlightHold;

    testWidgets('the arrow starts the flight and the round does NOT advance '
        'until every instrument has landed AND been held there for a beat, '
        'so the child sees the highest one at the top', (tester) async {
      final state = flightState();
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();

      state.tapArrow();
      expect(state.isObserveFlying, isTrue);
      expect(state.currentPromptIndex, 0, reason: 'still in round one');

      await tester.pump(HighLowGameState.observeFlightStepDuration);
      expect(state.isObserveFlying, isTrue, reason: 'first instrument landed');
      expect(state.observeFlightStep, 1);
      expect(state.currentPromptIndex, 0);

      await tester.pump(HighLowGameState.observeFlightStepDuration);
      expect(state.observeFlightStep, 2, reason: 'both landed');
      expect(state.isObserveFlying, isTrue, reason: 'holding on the tree');
      expect(state.currentPromptIndex, 0, reason: 'not swept away yet');
      expect(state.observeFlightOf(0)!.airborne, isTrue);
      expect(state.observeFlightOf(1)!.airborne, isTrue);

      await tester.pump(HighLowGameState.observeFlightHold);
      expect(state.isObserveFlying, isFalse);
      expect(state.currentPromptIndex, 1, reason: 'now advanced');
      state.dispose();
    });

    testWidgets('each side knows its place in the flight: the lowest leaves '
        'first, the other waits on its stump until its turn', (tester) async {
      final state = flightState();
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      expect(state.observeFlightOf(0), isNull, reason: 'no flight yet');

      state.tapArrow();
      final first = state.observeFlightPlan!.first;
      final second = state.observeFlightPlan!.last;
      expect(state.observeFlightOf(first), (order: 0, airborne: true));
      expect(state.observeFlightOf(second), (order: 1, airborne: false));
      await tester.pump(HighLowGameState.observeFlightStepDuration);
      expect(state.observeFlightOf(second), (order: 1, airborne: true));
      await tester.pump(wholeFlight);
      state.dispose();
    });

    testWidgets('the plan is lowest pitch first, so the highest is last and '
        'rises to the top', (tester) async {
      final state = flightState();
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      final prompt = state.currentPrompt!;
      state.tapArrow();

      final expected = prompt.firstMidi <= prompt.secondMidi ? [0, 1] : [1, 0];
      expect(state.observeFlightPlan, expected);
      final lowest = prompt.firstMidi <= prompt.secondMidi ? 0 : 1;
      expect(state.observeFlightPlan!.first, lowest);
      expect(state.observeFlightPlan!.last, isNot(lowest));
      state.dispose();
    });

    testWidgets('the record carries the flight order, and the tap sequence '
        'stops at the arrow — taps during the flight are not logged', (
      tester,
    ) async {
      final state = flightState();
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      final plan =
          (state.currentPrompt!.firstMidi <= state.currentPrompt!.secondMidi)
          ? [0, 1]
          : [1, 0];
      state.tapArrow();
      state.tapInstrument(0); // touching during the flight still plays
      await tester.pump(wholeFlight);

      final record = state.instrumentation.last;
      expect(record.observeFlightOrder, plan);
      expect(record.observeTapSequence, [0, 1]);
      state.dispose();
    });

    testWidgets('a second arrow tap during the flight does nothing — it '
        'cannot skip a landing or advance twice', (tester) async {
      final state = flightState(totalPrompts: 3);
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      state.tapArrow();
      state.tapArrow();
      await tester.pump(HighLowGameState.observeFlightStepDuration);
      expect(state.observeFlightStep, 1, reason: 'one landing, not two');
      await tester.pump(
        HighLowGameState.observeFlightStepDuration +
            HighLowGameState.observeFlightHold,
      );
      expect(state.currentPromptIndex, 1, reason: 'advanced exactly once');
      state.dispose();
    });

    testWidgets('the adult\'s skip mid-flight cancels it, advances once, and '
        'is logged as a skip — exactly one record, carrying the taps the '
        'child made, never a completed round (decided 2026-10-12)', (
      tester,
    ) async {
      final state = flightState(totalPrompts: 3);
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      state.tapArrow();
      await tester.pump(const Duration(milliseconds: 300));
      final before = state.instrumentation.length;

      state.escape();
      expect(state.isObserveFlying, isFalse);
      expect(state.currentPromptIndex, 1);
      expect(state.instrumentation.length, before + 1);
      final record = state.instrumentation.last;
      expect(record.skipped, isTrue);
      expect(record.observeTapSequence, [0, 1]);
      expect(record.observeFlightOrder, isEmpty, reason: 'no flight finished');
      expect(state.results, isEmpty, reason: 'nothing scored');

      // The cancelled flight's timers must not fire into the next round.
      await tester.pump(wholeFlight * 2);
      expect(state.currentPromptIndex, 1);
      state.dispose();
    });

    testWidgets('a skip during the hold, after both have landed, also '
        'advances exactly once and leaves no timer behind', (tester) async {
      final state = flightState(totalPrompts: 3);
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      state.tapArrow();
      await tester.pump(HighLowGameState.observeFlightStepDuration * 2);
      expect(state.observeFlightStep, 2, reason: 'in the hold');

      state.escape();
      expect(state.currentPromptIndex, 1);
      await tester.pump(wholeFlight * 2);
      expect(state.currentPromptIndex, 1, reason: 'the hold did not fire');
      state.dispose();
    });

    testWidgets('a skip after the round is already recorded (a correct drop '
        'celebrating) is not logged a second time', (tester) async {
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.decide,
      );
      state.startGame();
      await tester.pump();
      await tester.pump(_introPlaythrough);
      state.dropInstrument(state.currentPrompt!.targetSide);
      expect(state.instrumentation.length, 1);

      state.escape(); // inside the celebration, before the round turns
      expect(state.instrumentation.length, 1, reason: 'one record per round');
      expect(state.instrumentation.single.skipped, isFalse);
      await tester.pump(const Duration(seconds: 3));
      state.dispose();
    });

    testWidgets('a new round starts with no flight running', (tester) async {
      final state = flightState(totalPrompts: 3);
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      state.tapArrow();
      await tester.pump(wholeFlight);
      expect(state.currentPromptIndex, 1);
      expect(state.isObserveFlying, isFalse);
      expect(state.observeFlightPlan, isNull);
      state.dispose();
    });

    testWidgets('card 231: each instrument plays its note AS IT LANDS, '
        'lowest first; taps during the flight are ignored, not sounded', (
      tester,
    ) async {
      final audio = _OrderAudio();
      final state = HighLowGameState(
        totalPrompts: 2,
        agencyStage: AgencyStage.observe,
        roundOrder: RoundOrder.blocked,
        audio: audio,
      );
      state.startGame();
      await tester.pump(const Duration(seconds: 6));
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump(const Duration(seconds: 3));
      final p = state.currentPrompt!;
      String pathOf(int side) =>
          (side == 0 ? state.leftInstrument : state.rightInstrument)
              .assetPathForMidi(side == 0 ? p.firstMidi : p.secondMidi);
      final low = p.firstMidi < p.secondMidi ? 0 : 1;
      audio.events.clear();
      state.tapArrow();
      state.tapInstrument(0);
      expect(
        audio.events.where((e) => e.startsWith('note:')),
        isEmpty,
        reason: 'a tap during the flight is ignored',
      );
      await tester.pump(HighLowGameState.observeFlightStepDuration);
      expect(audio.events.where((e) => e.startsWith('note:')), [
        'note:${pathOf(low)}',
      ]);
      await tester.pump(HighLowGameState.observeFlightStepDuration);
      expect(audio.events.where((e) => e.startsWith('note:')), [
        'note:${pathOf(low)}',
        'note:${pathOf(1 - low)}',
      ]);
      await tester.pump(const Duration(seconds: 2));
      state.dispose();
    });

    testWidgets('the flight is ON by default since card 231; with it off (a '
        'dev option) the arrow advances at once', (tester) async {
      expect(HighLowGameState().observeFlight, isTrue);
      final state = HighLowGameState(
        observeFlight: false,
        totalPrompts: 2,
        agencyStage: AgencyStage.observe,
        roundOrder: RoundOrder.blocked,
      );
      state.startGame();
      await tester.pump();
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump();
      state.tapArrow();
      expect(state.isObserveFlying, isFalse);
      expect(state.currentPromptIndex, 1);
      expect(state.instrumentation.last.observeFlightOrder, isEmpty);
      state.dispose();
    });
  });

  group('the speaker is the owner of the line playing now (Cooper, on device, '
      '2026-11-21: at A0, when Clef spoke first, Piper\'s mouth never moved '
      'for her own line)', () {
    testWidgets('a tap\'s line names the note AFTER it sounds, by its owner, '
        'and a newer tap takes over: Clef, then Piper', (tester) async {
      final audio = TimelineAudio();
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.observe,
        roundOrder: RoundOrder.blocked,
        audio: audio,
      );
      state.startGame();
      await tester.pump();
      for (var i = 0; i < 40 && state.status != GameStatus.awaitingInput; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.pump(const Duration(seconds: 3));
      expect(state.speakingIsPiper, isNull);

      final high = state.currentPrompt!.higherSide;
      state.tapInstrument(high);
      await tester.pump(const Duration(milliseconds: 100));
      expect(state.speakingIsPiper, isNull, reason: 'the note first');
      await tester.pump(const Duration(milliseconds: 1700));
      expect(
        state.speakingIsPiper,
        isFalse,
        reason: 'Clef: "That sounds high."',
      );
      state.tapInstrument(1 - high);
      await tester.pump(const Duration(milliseconds: 1700));
      expect(
        state.speakingIsPiper,
        isTrue,
        reason: 'Piper: "That sounds low."',
      );
      expect(audio.breaches, isEmpty);
      state.dispose();
      audio.close();
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('THE VOICE LINES, wired 2026-12-01: rule 4 (talk in the gaps), who '
      'says what, and when', () {
    Future<void> settle(WidgetTester tester, HighLowGameState state) async {
      for (var i = 0; i < 80 && state.status != GameStatus.awaitingInput; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    for (var seed = 1; seed <= 10; seed++) {
      testWidgets('A0, seed $seed: the opening, then each note and THEN its '
          'name, then the taps\' names and the sign-off — nothing over a '
          'sound or another line, the xylophone\'s three strikes included', (
        tester,
      ) async {
        final audio = TimelineAudio();
        final state = HighLowGameState(
          totalPrompts: 3,
          agencyStage: AgencyStage.observe,
          roundOrder: RoundOrder.blocked,
          audio: audio,
          generator: PromptGenerator(random: Random(seed)),
        );
        state.startGame();
        await tester.pump();
        await settle(tester, state);
        final p = state.currentPrompt!;
        expect(audio.lines, [
          'hlClefTapBoth',
          p.leftIsHigher ? 'hlClefThatSoundsHigh' : 'hlPiperThatSoundsLow',
          p.leftIsHigher
              ? 'hlPiperAndThatSoundsLow'
              : 'hlClefAndThatSoundsHigh',
        ]);
        audio.lines.clear();
        state.tapInstrument(0);
        await tester.pump(const Duration(seconds: 5));
        state.tapInstrument(1);
        await tester.pump(const Duration(seconds: 12));
        expect(audio.lines, [
          p.leftIsHigher ? 'hlClefThatSoundsHigh' : 'hlPiperThatSoundsLow',
          p.leftIsHigher ? 'hlPiperThatSoundsLow' : 'hlClefThatSoundsHigh',
          'hlPiperYouDidIt',
        ], reason: 'the sign-off by the one who did not open');
        expect(audio.breaches, isEmpty);
        state.tapArrow();
        await tester.pump(const Duration(seconds: 4));
        await settle(tester, state);
        expect(audio.lines.last, isNot('hlClefTapBoth'));
        expect(audio.lines, contains('hlPiperTapBoth'), reason: 'alternates');
        expect(audio.breaches, isEmpty);
        state.dispose();
        audio.close();
        await tester.pump(const Duration(seconds: 10));
      });
    }

    testWidgets('A1: the asker\'s bubble line before the notes; a stall '
        'brings "Pop a bubble…" once, in the asker\'s voice; two wrong pops '
        'bring "Hmm"; nothing overlaps', (tester) async {
      final audio = TimelineAudio();
      final state = HighLowGameState(
        totalPrompts: 6,
        agencyStage: AgencyStage.explore,
        roundOrder: RoundOrder.blocked,
        audio: audio,
      );
      state.startGame();
      await tester.pump();
      await settle(tester, state);
      expect(audio.lines, ['hlClefListenPopHigh'], reason: 'high block first');
      await tester.pump(HighLowGameState.stallDelay);
      expect(audio.lines.last, 'clefPopWhenDecided');
      await tester.pump(const Duration(seconds: 20));
      expect(
        audio.lines.where((l) => l == 'clefPopWhenDecided'),
        hasLength(1),
        reason: 'once a round',
      );
      final wrong = 1 - state.currentPrompt!.targetSide;
      state.popBubble(wrong);
      await tester.pump();
      expect(
        audio.lines.last,
        'clefPopWhenDecided',
        reason: 'one is not a pattern',
      );
      state.popBubble(wrong);
      await tester.pump();
      expect(audio.lines.last, 'clefHmm');
      expect(audio.breaches, isEmpty);
      state.dispose();
      audio.close();
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('A2: each character\'s first ask is the intro line, then the '
        'after line; one wrong drop says nothing, two say "Hmm"; never "Give '
        'me"', (tester) async {
      final audio = TimelineAudio();
      final state = HighLowGameState(
        totalPrompts: 4,
        agencyStage: AgencyStage.decide,
        roundOrder: RoundOrder.blocked,
        audio: audio,
      );
      state.startGame();
      await tester.pump();
      await settle(tester, state);
      expect(audio.lines, ['hlClefSlideHighUp']);
      final wrong = 1 - state.currentPrompt!.targetSide;
      state.dropInstrument(wrong);
      await settle(tester, state);
      expect(audio.lines, [
        'hlClefSlideHighUp',
        'hlClefSlideHighUp',
      ], reason: 'one wrong drop: no "Hmm", the cue again, then the notes');
      state.dropInstrument(wrong);
      await settle(tester, state);
      expect(audio.lines.sublist(2), ['clefHmm', 'hlClefSlideHighUp']);
      // Every later round: a character's first ask is her intro line,
      // her later asks the after line — whatever order the poles come in.
      final asked = <bool>{false};
      state.dropInstrument(state.currentPrompt!.targetSide);
      for (var round = 1; round < 4; round++) {
        for (var i = 0; i < 40 && state.currentPromptIndex < round; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        await settle(tester, state);
        final piper = state.targetCharacterIsPiper;
        final first = asked.add(piper);
        expect(audio.lines.last, switch ((piper, first)) {
          (false, true) => 'hlClefSlideHighUp',
          (false, false) => 'hlClefPutHighOnTop',
          (true, true) => 'hlPiperSlideLowDown',
          (true, false) => 'hlPiperPutLowAtBottom',
        }, reason: 'round $round');
        if (round < 3) state.escape();
      }
      expect(asked, {true, false}, reason: 'both characters asked');
      expect(audio.breaches, isEmpty);
      state.dispose();
      audio.close();
      await tester.pump(const Duration(seconds: 10));
    });
  });
}

/// Records every voice line and note, in the order the game asks for them.
class _OrderAudio implements AudioController {
  final List<String> events = [];

  @override
  Future<void> playVoiceLine(SpokenLine line) async {
    events.add('line:${line.assetName}');
  }

  @override
  Future<void> playVoiceLineAndAwait(SpokenLine line) async {
    events.add('line:${line.assetName}');
  }

  @override
  Future<void> playAssetForScale(String path, {double volume = 1.0}) async {
    events.add('note:$path');
  }

  @override
  Future<void> playSfx(SfxType sfx) async {}

  @override
  void stopCurrentNote() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Records the names of every line the game asks to play, and plays nothing.
/// Lets a test check which line reached audio, not just that some sound did.
class _RecordingAudio implements AudioController {
  final List<String> played = [];

  @override
  Future<void> playVoiceLine(SpokenLine line) async {
    played.add(line.assetName);
  }

  @override
  Future<void> playVoiceLineAndAwait(SpokenLine line) async {
    played.add(line.assetName);
  }

  @override
  Future<void> playAssetForScale(String path, {double volume = 1.0}) async {}

  @override
  Future<void> playSfx(SfxType sfx) async {}

  @override
  void stopCurrentNote() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
