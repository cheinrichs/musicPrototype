import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ear_trainer/ui/components/round_dots.dart';
import 'package:ear_trainer/ui/theme/theme.dart';
import 'package:ear_trainer/app/art_registry.dart';
import 'package:ear_trainer/app/config.dart';
import 'package:ear_trainer/app/router.dart';
import 'package:ear_trainer/app/state/dev_settings_state.dart';
import 'package:ear_trainer/app/state/profile_state.dart';
import 'package:ear_trainer/app/state/progress_state.dart';
import 'package:ear_trainer/app/state/skill_state.dart';
import 'package:ear_trainer/models/profile.dart';
import 'package:ear_trainer/games/high_low/models/scene_layout.dart';
import 'package:ear_trainer/games/high_low/ordering/ordering_screen.dart';
import 'package:ear_trainer/games/high_low/screens/high_low_screen.dart';
import 'package:ear_trainer/games/high_low/widgets/instrument_look_image.dart';
import 'package:ear_trainer/games/high_low/services/agency_advancement.dart';
import 'package:ear_trainer/games/high_low/services/prompt_generator.dart';
import 'package:ear_trainer/games/high_low/state/high_low_game_state.dart';
import 'package:ear_trainer/games/high_low/ordering/ordering_slot.dart';
import 'package:ear_trainer/games/high_low/widgets/character_art.dart';
import 'package:ear_trainer/games/high_low/widgets/speaking_pulse.dart';
import 'package:ear_trainer/audio/audio_controller.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/games/high_low/widgets/high_low_caption.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/models/pitch_direction.dart';
import 'package:ear_trainer/models/concept_tier.dart';
import 'package:ear_trainer/games/high_low/models/high_low_prompt.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/models/game_status.dart';
import 'package:ear_trainer/models/round_order.dart';
import 'package:ear_trainer/ui/components/answer_bubble.dart';
import 'package:ear_trainer/ui/components/drop_snap.dart';

void main() {
  // Only the new "dev gate scoped to the adult profile" group below
  // actually constructs a ProfileState; harmless for every other test in
  // this file.
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  // iPhone SE in landscape — the tightest realistic viewport this screen
  // has to fit into.
  const tightViewport = Size(667, 375);
  // iPhone 14 landscape — a roomier, more typical viewport, so the drag
  // path is proven to reach the scene at more than just the tight extreme.
  const roomyViewport = Size(844, 390);

  /// The state behind the screen [pumpAndFinishIntro] mounted — tests read
  /// progress (rounds completed, current round) from it directly now that the
  /// on-screen progress indicator is gone.
  late HighLowGameState screenState;

  Future<void> pumpAndFinishIntro(
    WidgetTester tester, {
    Size viewport = tightViewport,
  }) async {
    final originalSize = tester.view.physicalSize;
    final originalRatio = tester.view.devicePixelRatio;
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.physicalSize = originalSize;
      tester.view.devicePixelRatio = originalRatio;
    });

    final state = HighLowGameState();
    screenState = state;
    await tester.pumpWidget(
      MaterialApp(home: HighLowScreen(gameState: state, ownsGameState: true)),
    );

    // Advance past the postFrameCallback that starts the game and both
    // 2300ms note-ring waits the intro holds — one between the two notes,
    // one after the second so its wiggle/glow is actually visible for a
    // frame before the round hands off to awaitingInput (Trello card
    // 57/58/97 — was 800ms/single-wait, too short for the ~1.65s note
    // samples and too fast to paint the second instrument as playing at
    // all). Not pumpAndSettle — Clef and the glow/wiggle treatment use
    // repeating animations that never settle (same reason
    // test/widget_test.dart avoids it).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 1200));
    // The last pump's frame rebuilds a status/caption widget with a new
    // ValueKey, which remounts its Animate wrapper and schedules a fresh
    // zero-duration startup Timer (flutter_animate's `Animate._restart`)
    // *during* that pump's own frame — too late for that same call's
    // `elapse()` to fire it. A bare `pump()` (null duration) skips
    // `elapse()` entirely and would never fire it either, so this needs
    // one more pump with an explicit (if zero) duration to actually
    // process it.
    await tester.pump(Duration.zero);

    // Piper/Clef are sized only by `height:` (see _buildPiper/_buildClef),
    // so their actual on-screen width comes from the *decoded* image's
    // aspect ratio and reads as zero until that decode finishes. That
    // decode is real async I/O (disk read + dart:ui codec), which doesn't
    // run on flutter_test's simulated pump clock — normally invisible since
    // paint alone doesn't need it, but a hit test against a still-zero-width
    // box always misses, so anything that hit-tests or drags the narrator
    // needs the decode to have actually finished first. `runAsync` steps
    // outside the fake clock to let that real Future resolve; the pump
    // after it picks up the now-correct layout.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  testWidgets('lays out cleanly on a tight landscape viewport without overflow '
      '(regression test for Trello card 46 — a FittedBox wrapping a Stack '
      'whose children are all Positioned silently collapses to zero width, '
      'which release builds render as garbled/misplaced content instead of '
      'throwing, so this needs an explicit check rather than eyeballing a '
      'screenshot)', (tester) async {
    await pumpAndFinishIntro(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(HighLowScreen), findsOneWidget);
  });

  testWidgets(
    'defaults to Trigger: round 1 is always a "higher" target (blocked '
    'order), so both instruments are draggable and a caption asking for '
    'the higher one is shown once the intro finishes (Trello card 101 — '
    'Clef owns the high pole; Trello, "reverse the A2 drag interaction" — '
    'the instruments are what get dragged, not a character)',
    (tester) async {
      await pumpAndFinishIntro(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(Draggable<int>), findsNWidgets(2));
      expect(
        find.textContaining(RegExp('higher', caseSensitive: false)),
        findsOneWidget,
      );
    },
  );

  testWidgets('on an SE the one-line caption sits clear of the close and fits '
      'whole — written short, never cut (cards 216, 223, hIKjobsB)', (
    tester,
  ) async {
    await pumpAndFinishIntro(tester, viewport: tightViewport);
    final bar = tester.getRect(find.byKey(const ValueKey('close-plate')));
    final plate = tester.getRect(
      find
          .descendant(
            of: find.byType(HighLowCaption),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(plate.left - bar.right, greaterThanOrEqualTo(4.0));
    // The test font draws every glyph a full em wide, so measure against
    // the real face instead: Nunito at 15 px averages well under 0.55 em a
    // character. The longest caption either game shows must fit the plate's
    // inside at that width.
    final inner = plate.width - 2 * AppSpacing.md;
    expect(inner, greaterThan(HighLowCaption.maxLength * 15 * 0.55));
  });

  testWidgets('the skip pill is always enabled, even mid-intro', (
    tester,
  ) async {
    final originalSize = tester.view.physicalSize;
    final originalRatio = tester.view.devicePixelRatio;
    tester.view.physicalSize = const Size(667, 375);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.physicalSize = originalSize;
      tester.view.devicePixelRatio = originalRatio;
    });

    final state = HighLowGameState();
    screenState = state;
    await tester.pumpWidget(
      MaterialApp(home: HighLowScreen(gameState: state, ownsGameState: true)),
    );
    await tester.pump(); // still mid-intro here — no time has advanced

    final skipPill = find.byTooltip('Skip');
    expect(skipPill, findsOneWidget);
    // The close (X) button should also always be present per the shared
    // game-screen control layout.
    expect(find.byTooltip('Close'), findsOneWidget);

    await tester.tap(skipPill);
    await tester.pump();
    // Advancing rebuilds caption/status widgets with new ValueKeys, which
    // remounts their Animate wrappers and schedules a fresh zero-duration
    // startup Timer (flutter_animate's `Animate._restart`) — see the
    // matching comment on pumpAndFinishIntro above.
    await tester.pump(Duration.zero);

    expect(
      screenState.currentPromptIndex,
      1,
      reason:
          'a tiring child needs Move On to work even mid-intro, not just '
          'once a round happens to reach awaitingInput',
    );
  });

  for (final entry in {
    'tight landscape (iPhone SE)': tightViewport,
    'roomier landscape (iPhone 14)': roomyViewport,
  }.entries) {
    testWidgets('both draggable instruments are hit-testable, and the single '
        'drop slot is shown, on a ${entry.key} viewport — regression test for '
        'the '
        "body's SingleChildScrollView sitting in front of the scene in "
        "GameScreenLayout's background layer and silently absorbing every "
        'touch before it reached the drag interaction (a Scrollable '
        'hit-tests its whole viewport, not just where it paints)', (
      tester,
    ) async {
      await pumpAndFinishIntro(tester, viewport: entry.value);

      expect(
        find.byType(Draggable<int>).hitTestable(),
        findsNWidgets(2),
        reason: 'both draggable instruments must be reachable by touch',
      );
      // The slot itself takes no touches: a drop is judged from where the
      // dragged instrument is (card 221, DropSnap), so only the
      // instruments have to be reachable.
      expect(find.byKey(const ValueKey('tree-slot')), findsOneWidget);
    });
  }

  group('three-note "which is highest" at Decide (card 233)', () {
    Future<HighLowGameState> pumpThree(WidgetTester tester, Size view) async {
      tester.view.physicalSize = view;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.decide,
        conceptTier: ConceptTier.t5,
      );
      await tester.pumpWidget(
        MaterialApp(home: HighLowScreen(gameState: state, ownsGameState: true)),
      );
      await tester.pump();
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 1200));
        if (i >= 4 && state.status == GameStatus.awaitingInput) break;
      }
      return state;
    }

    for (final entry in {
      'SE': tightViewport,
      'iPhone 14': roomyViewport,
    }.entries) {
      testWidgets('three instruments, all draggable, one slot at the top, '
          'Clef asking, on an ${entry.key}', (tester) async {
        final state = await pumpThree(tester, entry.value);
        expect(tester.takeException(), isNull);
        expect(state.currentPrompt!.isThreeNote, isTrue);
        expect(
          state.status,
          GameStatus.awaitingInput,
          reason:
              'all three '
              'played',
        );
        expect(find.byType(Draggable<int>).hitTestable(), findsNWidgets(3));
        expect(find.byKey(const ValueKey('tree-slot')), findsOneWidget);
        expect(state.targetCharacterIsPiper, isFalse, reason: 'highest');
      });
    }

    testWidgets('only the HIGHEST is right; another slides back as a retry', (
      tester,
    ) async {
      final state = await pumpThree(tester, roomyViewport);
      final highest = state.currentPrompt!.highestIndex;
      final wrong = (highest + 1) % 3;
      state.dropInstrument(wrong);
      await tester.pump();
      expect(state.dragFeedback, DragFeedback.retry);
      expect(state.results, isEmpty);
      await tester.pump(const Duration(seconds: 8));
      state.dropInstrument(highest);
      await tester.pump();
      expect(state.dragFeedback, DragFeedback.correct);
      expect(state.results, hasLength(1));
      expect(state.instrumentation.single.firstResponseCorrect, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  });

  testWidgets(
    'dragging an instrument onto the tree slot and releasing completes a '
    'round — proves the drop actually lands on the slot end-to-end, '
    "not just that the widgets are hit-testable in isolation. The round's "
    "target side is unseeded/random, so this drags one instrument and, if "
    "that wasn't the target (a gentle retry, not a failure state), "
    'immediately retries with the other instrument — one of the two is '
    'guaranteed correct, so completedCount reaching 1 proves a drop was '
    'accepted.',
    (tester) async {
      await pumpAndFinishIntro(tester);

      final instruments = find.byType(Draggable<int>);
      final target = find.byKey(const ValueKey('tree-slot'));
      expect(instruments, findsNWidgets(2));
      expect(target, findsOneWidget);

      Future<void> dragOnto(Finder instrument) async {
        final start = tester.getCenter(instrument);
        final end = tester.getCenter(target);
        final gesture = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 20));
        const steps = 10;
        for (var i = 1; i <= steps; i++) {
          await gesture.moveTo(Offset.lerp(start, end, i / steps)!);
          await tester.pump(const Duration(milliseconds: 20));
        }
        await gesture.up();
        await tester.pump();
        // The drop rebuilds caption/status widgets with new ValueKeys,
        // remounting their Animate wrappers and scheduling a fresh
        // zero-duration startup Timer (flutter_animate's `Animate._restart`)
        // — see the matching comment on pumpAndFinishIntro above.
        await tester.pump(Duration.zero);
      }

      await dragOnto(instruments.at(0));

      var completedCount = screenState.results.length;

      if (completedCount == 0) {
        // First instrument was wrong — a gentle retry, not a failure state
        // (see HighLowGameState.dropInstrument) — so the round is still
        // live and a second drop is accepted immediately. The other
        // instrument is then guaranteed correct.
        await dragOnto(instruments.at(1));
        completedCount = screenState.results.length;
      }

      expect(tester.takeException(), isNull);
      expect(
        completedCount,
        1,
        reason: 'a completed drag-and-drop must record the round as answered',
      );
    },
  );

  // Card 221: held anywhere on the instrument, released anywhere around the
  // slot — a drop counts (right or wrong) exactly when the slot lit up, and
  // when it doesn't the miss is recorded with its distance. Before this, the
  // finger had to be inside the slot, so an instrument held by its base could
  // cover the slot and still spring back.
  group('card 221: where a drop on the tree lands', () {
    Future<({bool lit, bool counted, List<double> misses})> release(
      WidgetTester tester, {
      required int side,
      required Offset grip,
      required Offset Function(Rect slot, double radius) at,
    }) async {
      await pumpAndFinishIntro(tester);
      final layout = SceneLayout(tightViewport, noteCount: 2);
      final slot = layout.slotRect(
        layout.slotPlatformFor(
          isPiperTarget: screenState.targetCharacterIsPiper,
        ),
      );
      final box = tester.getRect(find.byType(Draggable<int>).at(side));
      final radius = DropSnap.radiusFor(box.width);
      final g = Offset(grip.dx * box.width, grip.dy * box.height);
      final from = box.center + g;
      final to = at(slot, radius) + g;
      final gesture = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 20));
      for (var i = 1; i <= 10; i++) {
        await gesture.moveTo(Offset.lerp(from, to, i / 10)!);
        await tester.pump(const Duration(milliseconds: 20));
      }
      final lit =
          tester
              .widget<OrderingSlot>(
                find.descendant(
                  of: find.byKey(const ValueKey('tree-slot')),
                  matching: find.byType(OrderingSlot),
                ),
              )
              .state ==
          SlotState.hovering;
      await gesture.up();
      await tester.pump();
      await tester.pump(Duration.zero);
      return (
        lit: lit,
        counted: screenState.dragFeedback != DragFeedback.none,
        misses: screenState.missedDrops,
      );
    }

    const grips = {
      'by the middle': Offset.zero,
      'by the base': Offset(0, 0.4),
      'by the top': Offset(0, -0.4),
      'low and off-centre': Offset(0.12, 0.3),
    };
    for (final side in [0, 1]) {
      for (final MapEntry(key: name, value: grip) in grips.entries) {
        testWidgets('instrument $side held $name, centred on the slot: lit, '
            'and counted', (tester) async {
          final r = await release(
            tester,
            side: side,
            grip: grip,
            at: (s, _) => s.center,
          );
          expect(r.lit, isTrue);
          expect(r.counted, isTrue);
          expect(r.misses, isEmpty);
        });
      }
    }

    final near = <String, Offset Function(Rect, double)>{
      'just left of it': (s, r) => s.centerLeft - Offset(r * 0.9, 0),
      'just below it': (s, r) => s.bottomCenter + Offset(0, r * 0.9),
      'off its lower left corner': (s, r) =>
          s.bottomLeft + Offset(-r * 0.6, r * 0.6),
    };
    for (final MapEntry(key: name, value: at) in near.entries) {
      testWidgets('held by the base, released $name: lit, and counted', (
        tester,
      ) async {
        final r = await release(
          tester,
          side: 1,
          grip: const Offset(0, 0.4),
          at: at,
        );
        expect(r.lit, isTrue);
        expect(r.counted, isTrue);
      });
    }

    testWidgets('released past the radius: never lit, not counted, and the '
        'miss is logged with its distance', (tester) async {
      final r = await release(
        tester,
        side: 1,
        grip: const Offset(0, 0.4),
        at: (s, r) => s.centerLeft - Offset(r * 1.2, 0),
      );
      expect(r.lit, isFalse);
      expect(r.counted, isFalse);
      expect(r.misses, hasLength(1));
      expect(r.misses.single, greaterThan(0));
    });
  });

  testWidgets(
    'the tree slot\'s hitbox is generous — wider than the platform\'s own '
    'face, matching the A4 ordering screen\'s slots, so a four-year-old\'s '
    'imprecise aim still lands it — but it is no longer the *whole play '
    'area* now that the target is a positioned slot rather than a '
    'screen-spanning zone (2026-09-27, superseding "forgiving drop '
    'targets" — a slot the child can genuinely miss is the point: a miss '
    'must not silently count)',
    (tester) async {
      await pumpAndFinishIntro(tester, viewport: roomyViewport);

      final target = find.byKey(const ValueKey('tree-slot'));
      expect(target, findsOneWidget);
      final targetSize = tester.getSize(target);

      expect(
        targetSize.width,
        lessThan(roomyViewport.width * 0.5),
        reason: 'not the whole screen any more',
      );
      expect(
        targetSize.height,
        lessThan(roomyViewport.height * 0.5),
        reason: 'not the whole screen any more',
      );
      expect(targetSize.width, greaterThan(20));
      expect(targetSize.height, greaterThan(20));
    },
  );

  testWidgets(
    'a drop that misses the slot does nothing — no wrongness recorded, the '
    'instrument simply stays where it was, and the round is not resolved '
    '(2026-09-27: now that the target is one positioned slot rather than '
    'the whole screen, a genuine miss is possible, and must not silently '
    'count the way any old screen-spanning drop used to)',
    (tester) async {
      await pumpAndFinishIntro(tester, viewport: roomyViewport);

      final instruments = find.byType(Draggable<int>);
      expect(instruments, findsNWidgets(2));

      // Top-left corner: far from the slot (which sits up near the tree,
      // on the right) and far from the stumps too.
      const end = Offset(20, 20);
      final start = tester.getCenter(instruments.at(0));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 20));
      const steps = 10;
      for (var i = 1; i <= steps; i++) {
        await gesture.moveTo(Offset.lerp(start, end, i / steps)!);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await gesture.up();
      await tester.pump();
      await tester.pump(Duration.zero);

      expect(tester.takeException(), isNull);
      expect(
        screenState.results.length,
        0,
        reason: 'a miss must not be recorded as an attempt at all',
      );
      expect(
        screenState.dragFeedback,
        DragFeedback.none,
        reason: 'a miss is not a wrong answer — nothing marks it',
      );
    },
  );

  group('the characters frame the scene, at every agency level', () {
    tearDown(() {
      devToolsEnabled = false;
    });

    /// The rendered rect of each character's resting (mouth) frame.
    Rect frameRect(WidgetTester tester, String layer) =>
        tester.getRect(find.byKey(ValueKey(layer)));

    Future<void> startAt(WidgetTester tester, String agencyChip) async {
      devToolsEnabled = true;
      tester.view.physicalSize = roomyViewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // A fresh element tree each call: reusing the same MaterialApp shape
      // across two calls in one test (see the "NO tree slot" test, which
      // calls this twice) would let Flutter reconcile it as an update to
      // the SAME State rather than a new screen, so `_showDevGate` (already
      // false from the first call) would stay false and the dev gate would
      // never reappear.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider(
            create: (_) => DevSettingsState(),
            child: const HighLowScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text(agencyChip));
      await tester.pump();
      await tester.tap(find.text('Start'));
      await tester.pump();
      await tester.pump(Duration.zero);
    }

    for (final chip in ['A1 · Explore', 'A2 · Decide']) {
      testWidgets('$chip: ONLY THE ASKING CHARACTER IS ON SCREEN, in Piper\'s '
          'place at the left; the other is off the left edge (card 222)', (
        tester,
      ) async {
        await startAt(tester, chip);
        final screen = Offset.zero & roomyViewport;
        final clef = frameRect(tester, 'clef-mouth-0');
        final piper = frameRect(tester, 'piper-mouth-0');
        final onScreen = [clef, piper].where(screen.overlaps).toList();
        expect(onScreen, hasLength(1), reason: 'one character, never two');
        final asker = onScreen.single;
        expect(asker.center.dx, lessThan(roomyViewport.width * 0.25));
        // The scene sits higher at Explore and Decide, and Clef a little
        // higher again, further back (Cooper, 2026-12-04).
        expect(asker.bottom, greaterThan(roomyViewport.height * 0.7));
        expect(asker.height, greaterThan(roomyViewport.height * 0.3));
      });
    }

    testWidgets('A0 · Observe: Clef stands BIG on the bottom platform, so the '
        'platforms mostly disappear behind her (card 222) — bigger than her '
        'tree size elsewhere, her feet on the GROUND below the bottom platform '
        '(Cooper, 2026-12-02)', (tester) async {
      await startAt(tester, 'A0 · Observe');
      final big = frameRect(tester, 'clef-mouth-0');
      final layout = SceneLayout(roomyViewport, noteCount: 2);
      expect(big.height, greaterThan(layout.characterHeight * 2.5));
      expect(big.bottom, closeTo(layout.observeClefPerch.dy, 1));
      expect(big.bottom, greaterThan(layout.platform(2).dy + 20));
    });

    testWidgets(
      'A0 · Observe and A1 · Explore show NO tree slot — nothing can be '
      'placed at either stage, and an empty receptacle is a false '
      'affordance a two-year-old would spend real time failing at',
      (tester) async {
        for (final chip in ['A0 · Observe', 'A1 · Explore']) {
          await startAt(tester, chip);
          expect(find.byType(OrderingSlot), findsNothing, reason: chip);
          expect(find.text('?'), findsNothing, reason: chip);
        }
      },
    );

    testWidgets(
      'A2 · Decide shows exactly one tree slot — the drop target, now that '
      'something can actually be placed',
      (tester) async {
        await startAt(tester, 'A2 · Decide');
        expect(find.byType(OrderingSlot), findsOneWidget);
      },
    );
  });

  testWidgets(
    'the character who is not speaking is never made transparent — reduced '
    'opacity reads as "unavailable", which is wrong for a character who is '
    'simply present and not the one talking (Cooper: "i don\'t like that"). '
    'Dimming was an opacity wrapper around the sprite, so no such wrapper '
    'may exist at all (speaking cannot be observed here: with no audio a '
    'spoken line finishes before the next frame)',
    (tester) async {
      await pumpAndFinishIntro(tester, viewport: roomyViewport);

      expect(find.byType(CharacterSprite), findsNWidgets(2));
      for (final sprite in find.byType(CharacterSprite).evaluate()) {
        final wrappers = find.ancestor(
          of: find.byWidget(sprite.widget),
          matching: find.byWidgetPredicate(
            (w) => w is Opacity || w is AnimatedOpacity,
          ),
        );
        expect(
          wrappers,
          findsNothing,
          reason: 'nothing may fade a character as a whole',
        );
      }
    },
  );

  group('a tap or a short accidental drag never answers at Trigger '
      '(Trello card L00pxs7q)', () {
    testWidgets(
      'a plain tap on either instrument plays it but never resolves the round',
      (tester) async {
        await pumpAndFinishIntro(tester, viewport: roomyViewport);
        final instruments = find.byType(Draggable<int>);

        for (final i in [0, 1]) {
          await tester.tap(instruments.at(i));
          await tester.pump();
          await tester.pump(Duration.zero);
        }

        expect(tester.takeException(), isNull);
        expect(
          screenState.results.length,
          0,
          reason: 'a tap is exploration — only a drag answers at Trigger',
        );
      },
    );

    testWidgets(
      'a short drag that barely clears the touch slop — a finger that slid '
      'during a tap — never resolves the round, on either instrument',
      (tester) async {
        await pumpAndFinishIntro(tester, viewport: roomyViewport);
        final instruments = find.byType(Draggable<int>);

        for (final i in [0, 1]) {
          final start = tester.getCenter(instruments.at(i));
          final gesture = await tester.startGesture(start);
          await tester.pump(const Duration(milliseconds: 20));
          // 30px: past the ~18px touch slop that starts a Draggable, but a
          // fraction of the trip to the tree slot (at least 96px from any
          // instrument on any phone — see scene_layout_test.dart's "A TAP
          // NEVER ANSWERS").
          await gesture.moveTo(start + const Offset(30, 0));
          await tester.pump(const Duration(milliseconds: 20));
          await gesture.up();
          await tester.pump();
          await tester.pump(Duration.zero);
        }

        expect(tester.takeException(), isNull);
        expect(
          screenState.results.length,
          0,
          reason:
              'one of the two instruments is the correct one — a 30px slide '
              'must not be read as the answer',
        );
      },
    );
  });

  group('the earned arrow (Trello card xpAkja5b)', () {
    tearDown(() {
      devToolsEnabled = false;
    });

    testWidgets(
      'appears only once both instruments have been tapped, never on a '
      'timer, and resolves the round when tapped',
      (tester) async {
        tester.view.physicalSize = roomyViewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Observe (A0) — the earned arrow only ever appears there.
        final state = HighLowGameState(
          agencyStage: AgencyStage.observe,
          observeFlight: false,
        );
        screenState = state;
        await tester.pumpWidget(
          MaterialApp(
            home: HighLowScreen(gameState: state, ownsGameState: true),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pump(Duration.zero);

        // Same real-decode wait as pumpAndFinishIntro (see its comment):
        // a hit test against a not-yet-sized image box always misses, so
        // without this the taps below race the asset decode — this test
        // passed on CI and locally only by winning that race.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();

        // Observe's instruments aren't Draggable (that's Trigger-only), so
        // find them by their private button type rather than by
        // hard-coded coordinates copied from _buildScene's layout math.
        final instruments = find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_InstrumentButton',
        );
        expect(instruments, findsNWidgets(2));
        final leftInstrument = tester.getCenter(instruments.at(0));
        final rightInstrument = tester.getCenter(instruments.at(1));

        // Long past where the old timed move-on control would have
        // appeared — still nothing, because nothing's been tapped yet.
        await tester.pump(const Duration(seconds: 10));
        expect(
          find.byIcon(Icons.arrow_forward_rounded),
          findsNothing,
          reason: 'time alone must never reveal it',
        );

        await tester.tapAt(leftInstrument);
        await tester.pump();
        expect(
          find.byIcon(Icons.arrow_forward_rounded),
          findsNothing,
          reason: 'only one of the two instruments has been tapped so far',
        );

        await tester.tapAt(rightInstrument);
        await tester.pump();
        final arrow = find.byIcon(Icons.arrow_forward_rounded);
        expect(arrow, findsOneWidget);

        await tester.tap(arrow);
        await tester.pump();
        await tester.pump(Duration.zero);

        expect(
          screenState.results.length,
          1,
          reason: 'tapping the earned arrow resolves the round as complete',
        );
      },
    );
  });

  group('"Report this round" button (Trello card on0EymSu)', () {
    tearDown(() {
      // devToolsEnabled is a mutable, session-wide flag (see
      // app/config.dart) — reset it so one test's override never leaks
      // into the next.
      devToolsEnabled = false;
    });

    testWidgets('is absent for a public build (devToolsEnabled false)', (
      tester,
    ) async {
      devToolsEnabled = false;

      await tester.pumpWidget(const MaterialApp(home: HighLowScreen()));
      await tester.pump();
      // Flushes flutter_animate's zero-duration startup timer — see the
      // matching comment on pumpAndFinishIntro above.
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.ios_share_rounded), findsNothing);
    });

    testWidgets(
      'appears in the header once the dev gate is dismissed, gated the '
      'same way as the rest of the dev tools',
      (tester) async {
        devToolsEnabled = true;

        await tester.pumpWidget(
          MaterialApp(
            home: ChangeNotifierProvider(
              create: (_) => DevSettingsState(),
              child: const HighLowScreen(),
            ),
          ),
        );
        await tester.pump();

        // devToolsEnabled true means the debug-only setup gate (Trello
        // card 92) shows first — same guard as the report button.
        expect(find.byIcon(Icons.ios_share_rounded), findsNothing);

        await tester.tap(find.text('Start'));
        await tester.pump();
        // Flushes flutter_animate's zero-duration startup timer — see the
        // matching comment on pumpAndFinishIntro above.
        await tester.pump(Duration.zero);

        expect(find.byIcon(Icons.ios_share_rounded), findsOneWidget);
      },
    );

    testWidgets(
      'tapping it gives an immediate spinner and, when sharing fails (as it '
      "always will in a widget test — there's no real platform to hand the "
      'share sheet to), surfaces that failure instead of silently doing '
      'nothing (Cooper: "when I click the send button, nothing appears to '
      'happen")',
      (tester) async {
        devToolsEnabled = true;

        await tester.pumpWidget(
          MaterialApp(
            home: ChangeNotifierProvider(
              create: (_) => DevSettingsState(),
              child: const HighLowScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Start'));
        await tester.pump();
        await tester.pump(Duration.zero);

        // Advance past the intro so there's a current prompt to report.
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pump(Duration.zero);

        final shareButton = find.byIcon(Icons.ios_share_rounded);
        expect(shareButton, findsOneWidget);

        await tester.tap(shareButton);
        // One frame, no time elapsed — proves the spinner is *immediate*,
        // not something that only shows up once the capture/share work
        // (which hasn't had a chance to run at all yet) finishes.
        await tester.pump();
        expect(
          find.byType(CircularProgressIndicator),
          findsOneWidget,
          reason:
              'a tap needs a visible response before the slow work even '
              'starts, not just once it finishes',
        );

        // Let the actual capture/share run. There's no platform channel
        // implementation in a widget test, so this fails for real — a
        // genuine (if incidental) exercise of the error path, not a stub.
        // Not pumpAndSettle: this screen's idle-bob animations repeat
        // forever and never settle (same reason pumpAndFinishIntro above
        // avoids it) — and BuildInfo/file-I/O/Share are real async work,
        // not fake-clock timers, so runAsync is what actually lets them
        // run and fail rather than just pumping fake frames.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 6)),
        );
        await tester.pump();

        expect(
          find.byType(CircularProgressIndicator),
          findsNothing,
          reason:
              'the spinner must clear once the attempt finishes, '
              'success or failure',
        );
        expect(
          find.text("Couldn't share this round's report."),
          findsOneWidget,
          reason:
              'a failure must be visible, not swallowed the way it was '
              'before (Cooper\'s report)',
        );
      },
    );
  });

  group('three-note tier placeholder (Trello card "Rebuild the tier ladder as '
      'eight tiers (2x2x2)")', () {
    tearDown(() {
      devToolsEnabled = false;
    });

    testWidgets(
      'picking a three-note tier (T5) at Decide starts the real three-note '
      'game (card 233)',
      (tester) async {
        devToolsEnabled = true;
        tester.view.physicalSize = roomyViewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: ChangeNotifierProvider(
              create: (_) => DevSettingsState(),
              child: const HighLowScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('A2 · Decide'));
        await tester.pump();
        await tester.tap(find.text('T5'));
        await tester.pump();
        await tester.tap(find.text('Start'));
        await tester.pump();
        await tester.pump(Duration.zero);
        expect(find.text('Dev: agency setup'), findsNothing);
        expect(find.byKey(const ValueKey('tree-slot')), findsOneWidget);
        expect(find.byType(Draggable<int>), findsNWidgets(3));
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 20));
      },
    );

    testWidgets(
      'a two-note tier (the T1 default) starts the real game, not the '
      'placeholder',
      (tester) async {
        devToolsEnabled = true;
        await tester.pumpWidget(
          MaterialApp(
            home: ChangeNotifierProvider(
              create: (_) => DevSettingsState(),
              child: const HighLowScreen(),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Start'));
        await tester.pump();
        await tester.pump(Duration.zero);

        expect(find.textContaining("aren't built yet"), findsNothing);
      },
    );
  });

  group('the ordering skill hands off to the ordering screen', () {
    tearDown(() {
      devToolsEnabled = false;
    });

    for (final chip in ['T1', 'T5']) {
      testWidgets('picking the Ordering skill with $chip in the dev gate opens '
          'ordering — including a three-note tier, which the placeholder no '
          'longer covers here. Ordering is a separate skill, not a fourth '
          'AgencyStage (Trello card 168), so it is its own toggle rather than '
          'a chip in the Agency row', (tester) async {
        devToolsEnabled = true;
        tester.view.physicalSize = roomyViewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: ChangeNotifierProvider(
              create: (_) => DevSettingsState(),
              child: const HighLowScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Order'));
        await tester.pump();
        await tester.tap(find.text(chip));
        await tester.pump();
        await tester.tap(find.text('Start'));
        await tester.pump();
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);

        expect(find.byType(OrderingScreen), findsOneWidget);
        expect(find.textContaining('not built'), findsNothing);

        // Unmount so the screen's opening playback timers are cancelled
        // with it rather than left pending.
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('poses, prominence and the layout pass (Cooper, on device)', () {
    /// Asset names of every character image currently showing (opacity 1).
    /// The sprite layers showing, by key ('clef-thinking', 'piper-mouth-0').
    Set<String> showing(WidgetTester tester) {
      final result = <String>{};
      for (final o
          in find
              .descendant(
                of: find.byType(CharacterSprite),
                matching: find.byType(Opacity),
              )
              .evaluate()) {
        if ((o.widget as Opacity).opacity != 1.0) continue;
        final layer = o.findAncestorWidgetOfExactType<Positioned>()!;
        result.add((layer.key! as ValueKey<String>).value);
      }
      return result;
    }

    /// A round whose answer is known: seeded generator, Trigger, blocked.
    Future<HighLowGameState> pumpKnownRound(
      WidgetTester tester, {
      AgencyStage? stage,
      Size viewport = roomyViewport,
    }) async {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final state = stage == null
          ? HighLowGameState(
              totalPrompts: 3,
              generator: PromptGenerator(random: Random(1)),
            )
          : HighLowGameState(
              totalPrompts: 3,
              agencyStage: stage,
              generator: PromptGenerator(random: Random(1)),
            );
      await tester.pumpWidget(
        MaterialApp(home: HighLowScreen(gameState: state)),
      );
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 1200));
      }
      await tester.pump(Duration.zero);
      // Same real-decode wait as pumpAndFinishIntro: a hit test against a
      // not-yet-sized image box always misses, so a drag would never start.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      return state;
    }

    Future<void> dragSide(WidgetTester tester, int side) async {
      final start = tester.getCenter(find.byType(Draggable<int>).at(side));
      final end = tester.getCenter(find.byKey(const ValueKey('tree-slot')));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 20));
      for (var i = 1; i <= 8; i++) {
        await gesture.moveTo(Offset.lerp(start, end, i / 8)!);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await gesture.up();
      await tester.pump();
      await tester.pump(Duration.zero);
    }

    testWidgets('a wrong drop makes the drop target think — and only the '
        'target changes pose', (tester) async {
      final state = await pumpKnownRound(tester);
      await dragSide(tester, 1 - state.currentPrompt!.targetSide);

      final shown = showing(tester);
      expect(shown.where((n) => n.endsWith('thinking')).length, 1);
      expect(shown.where((n) => n.endsWith('celebration')), isEmpty);
      expect(
        shown.where((n) => n.contains('-mouth-')).length,
        1,
        reason: 'the one standing by just speaks',
      );
      state.dispose();
    });

    testWidgets('a correct drop makes the drop target celebrate — the payoff '
        'moment — and only the target changes pose', (tester) async {
      final state = await pumpKnownRound(tester);
      await dragSide(tester, state.currentPrompt!.targetSide);

      final shown = showing(tester);
      expect(shown.where((n) => n.endsWith('celebration')).length, 1);
      expect(shown.where((n) => n.endsWith('thinking')), isEmpty);
      expect(shown.where((n) => n.contains('-mouth-')).length, 1);
      state.dispose();
    });

    testWidgets('the celebrating character is painted in front of the '
        'instrument that lands on it — otherwise the payoff pose is hidden '
        '(caught in an offscreen render: the piano covered Clef)', (
      tester,
    ) async {
      final state = await pumpKnownRound(tester);
      final side = state.currentPrompt!.targetSide;
      final instrument = side == 0
          ? state.leftInstrument.looksFor(2)[0]
          : state.rightInstrument.looksFor(2)[1];
      await dragSide(tester, side);
      await tester.pump(const Duration(milliseconds: 600));

      final order = tester.allElements.toList();
      final instrumentAt = order.indexWhere(
        (e) =>
            e.widget is InstrumentLookImage &&
            (e.widget as InstrumentLookImage).look == instrument,
      );
      // The celebrating layer that is showing, painted after the instrument.
      final celebrationAt = order.indexWhere((e) {
        final w = e.widget;
        if (w is! Positioned) return false;
        final key = w.key;
        if (key is! ValueKey<String> || !key.value.endsWith('celebration')) {
          return false;
        }
        final opacity =
            find
                    .descendant(
                      of: find.byWidget(w),
                      matching: find.byType(Opacity),
                    )
                    .evaluate()
                    .first
                    .widget
                as Opacity;
        return opacity.opacity == 1.0;
      });
      expect(instrumentAt, isNonNegative);
      expect(celebrationAt, isNonNegative);
      expect(celebrationAt, greaterThan(instrumentAt));
      state.dispose();
    });

    testWidgets('after a wrong drop she goes back to speaking, and a right '
        'one can follow it', (tester) async {
      final state = await pumpKnownRound(tester);
      final right = state.currentPrompt!.targetSide;
      await dragSide(tester, 1 - right);
      await dragSide(tester, right);

      expect(showing(tester).where((n) => n.endsWith('celebration')).length, 1);
      state.dispose();
    });

    // Device bug (Cooper): "the listening pose fires on a CORRECT tap at
    // Explore". It was never the tap — the six-second guidance caption drove
    // the pose, and its timer runs from round start whatever the child does.
    testWidgets('at Explore, correct taps after the six-second caption never '
        'get the thinking pose', (tester) async {
      final state = await pumpKnownRound(tester, stage: AgencyStage.explore);
      await tester.pump(const Duration(seconds: 7));
      expect(state.secondaryCaptionText, isNotNull, reason: 'caption is up');
      expect(showing(tester).where((n) => n.endsWith('thinking')), isEmpty);

      for (var tap = 1; tap <= 4; tap++) {
        state.tapInstrument(state.currentPrompt!.targetSide);
        await tester.pump();
        expect(
          showing(tester).where((n) => n.endsWith('thinking')),
          isEmpty,
          reason: 'correct tap $tap',
        );
        await tester.pump(const Duration(milliseconds: 1000));
      }
      state.dispose();
    });

    testWidgets('at Explore, two wrong bubble pops in a row (a pattern, '
        'never one) make the target think, for the nudge line or the retry '
        'minimum', (tester) async {
      final state = await pumpKnownRound(tester, stage: AgencyStage.explore);
      final wrong = 1 - state.currentPrompt!.targetSide;
      state.popBubble(wrong);
      await tester.pump();
      expect(
        showing(tester).where((n) => n.endsWith('thinking')),
        isEmpty,
        reason: 'one wrong pop gets nothing',
      );
      state.popBubble(wrong);
      await tester.pump();
      expect(showing(tester).where((n) => n.endsWith('thinking')).length, 1);
      // The test audio resolves lines at once, so the minimum dwell governs.
      await tester.pump(const Duration(milliseconds: 1500));
      expect(showing(tester).where((n) => n.endsWith('thinking')), isEmpty);
      state.dispose();
    });

    testWidgets('at Explore, a correct pop during the nudge ends the thinking '
        'pose at once — a right answer is never met with doubt', (
      tester,
    ) async {
      final state = await pumpKnownRound(tester, stage: AgencyStage.explore);
      final target = state.currentPrompt!.targetSide;
      state.popBubble(1 - target);
      state.popBubble(1 - target);
      await tester.pump();
      expect(showing(tester).where((n) => n.endsWith('thinking')).length, 1);
      state.popBubble(target);
      await tester.pump();
      expect(showing(tester).where((n) => n.endsWith('thinking')), isEmpty);
      // Burst, then the flight; disposed before the next round's intro.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      state.dispose();
    });

    testWidgets('A0 (card 231): when the arrow sends the instruments flying, '
        'Clef slides off the screen to the right, revealing the platforms', (
      tester,
    ) async {
      final state = await pumpKnownRound(tester, stage: AgencyStage.observe);
      final before = tester.getRect(find.byKey(const ValueKey('clef-mouth-0')));
      expect(before.left, lessThan(roomyViewport.width));
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump(const Duration(seconds: 3));
      state.tapArrow();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      final after = tester.getRect(find.byKey(const ValueKey('clef-mouth-0')));
      expect(after.left, greaterThan(roomyViewport.width), reason: 'off right');
      state.dispose();
    });

    testWidgets('the bubbles are there from the start, ASLEEP (Cooper, '
        '2026-11-27); a tap on a sleeping bubble does nothing; both wake in '
        'the same frame once both sounds have played', (tester) async {
      tester.view.physicalSize = roomyViewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.explore,
        generator: PromptGenerator(random: Random(1)),
      );
      await tester.pumpWidget(
        MaterialApp(home: HighLowScreen(gameState: state)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      List<AnswerBubble> bubbles() =>
          tester.widgetList<AnswerBubble>(find.byType(AnswerBubble)).toList();
      expect(bubbles(), hasLength(2), reason: 'present on load');
      expect(bubbles().every((b) => !b.awake), isTrue, reason: 'asleep');
      await tester.tap(find.byKey(const ValueKey('bubble-0')));
      await tester.tap(find.byKey(const ValueKey('bubble-1')));
      await tester.pump();
      expect(state.wigglesOf(0) + state.wigglesOf(1), 0, reason: 'no wiggle');
      expect(state.burstSide, isNull);
      expect(state.instrumentation, isEmpty);
      var wokeAt = <bool>[];
      for (var i = 0; i < 40 && !bubbles().first.awake; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        wokeAt = bubbles().map((b) => b.awake).toList();
        expect(
          wokeAt.toSet(),
          hasLength(1),
          reason: 'never one before the other',
        );
      }
      expect(bubbles().every((b) => b.awake), isTrue);
      expect(state.bubblesActive, isTrue);
      state.dispose();
    });

    testWidgets('TWO BUBBLES, LEVEL AND DRAWN, EVERY ROUND: the bubble that '
        'burst in one round is whole again in the next (the Grove\'s '
        'round-two bug, 2026-12-01, came from the shared bubble)', (
      tester,
    ) async {
      tester.view.physicalSize = roomyViewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final state = HighLowGameState(
        totalPrompts: 5,
        agencyStage: AgencyStage.explore,
        generator: PromptGenerator(random: Random(2)),
      );
      await tester.pumpWidget(
        MaterialApp(home: HighLowScreen(gameState: state)),
      );
      await tester.pump();
      bool drawn(int side) => find
          .descendant(
            of: find.byKey(ValueKey('bubble-$side')),
            matching: find.byType(ImageRegion),
          )
          .evaluate()
          .isNotEmpty;
      for (var round = 0; round < state.totalPrompts - 1; round++) {
        expect(state.currentPromptIndex, round);
        for (final side in [0, 1]) {
          expect(drawn(side), isTrue, reason: 'round $round, side $side');
        }
        for (var i = 0; i < 100 && !state.bubblesActive; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(state.bubblesActive, isTrue, reason: 'round $round');
        final target = state.currentPrompt!.targetSide;
        await tester.tap(find.byKey(ValueKey('bubble-$target')));
        await tester.pump();
        expect(state.burstSide, target, reason: 'round $round');
        for (var i = 0; i < 40 && state.currentPromptIndex == round; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      state.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('EACH BUBBLE SITS JUST BELOW ITS OWN INSTRUMENT, in front of '
        'its stump (Cooper, 2026-12-04); swapping which side is high never '
        'moves a bubble — position follows the art, never the answer (card '
        '231)', (tester) async {
      Future<(Rect, Rect, Rect, Rect)> round(
        HighLowInstrument a,
        HighLowInstrument b, {
        bool leftHigh = false,
      }) async {
        tester.view.physicalSize = roomyViewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final state = HighLowGameState(
          totalPrompts: 3,
          agencyStage: AgencyStage.explore,
          generator: _Pair(a, b, leftHigh: leftHigh),
        );
        await tester.pumpWidget(
          MaterialApp(home: HighLowScreen(gameState: state)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final b0 = tester.getRect(find.byKey(const ValueKey('bubble-0')));
        final b1 = tester.getRect(find.byKey(const ValueKey('bubble-1')));
        final i0 = tester.getRect(find.byKey(ValueKey('0-${a.name}')));
        final i1 = tester.getRect(find.byKey(ValueKey('1-${b.name}')));
        state.dispose();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
        return (b0, b1, i0, i1);
      }

      final (x0, v1, xBox, vBox) = await round(
        HighLowInstrument.xylophone,
        HighLowInstrument.violin,
      );
      // The bubble art (38 of the 60 pt square) starts just under the feet.
      const inset = (60 - 38) / 2; // the 60 pt square around the 38 pt art
      for (final (bubble, box, name) in [
        (x0, xBox, 'xylophone'),
        (v1, vBox, 'violin'),
      ]) {
        expect(bubble.top + inset, greaterThan(box.bottom), reason: name);
        expect(bubble.top + inset, lessThan(box.bottom + 10), reason: name);
        expect(bubble.center.dx, closeTo(box.center.dx, 4), reason: name);
      }
      expect(
        x0.bottom,
        lessThan(roomyViewport.height - 30),
        reason: 'clear of the round dots',
      );
      final (s0, s1, _, _) = await round(
        HighLowInstrument.xylophone,
        HighLowInstrument.violin,
        leftHigh: true,
      );
      expect(s0, x0, reason: 'the high side changed; the bubble did not');
      expect(s1, v1);
    });

    testWidgets('the bubbles (card 231): one over each instrument, a 60 pt '
        'touch square each, never touching', (tester) async {
      for (final viewport in [roomyViewport, const Size(667, 375)]) {
        final state = await pumpKnownRound(
          tester,
          stage: AgencyStage.explore,
          viewport: viewport,
        );
        final a = tester.getRect(find.byKey(const ValueKey('bubble-0')));
        final b = tester.getRect(find.byKey(const ValueKey('bubble-1')));
        expect(a.width, 60);
        expect(b.left - a.right, greaterThan(20), reason: '$viewport');
        state.dispose();
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Piper has her own mouth frames — the stopgap sheet — and '
        'Clef has hers', (tester) async {
      await pumpAndFinishIntro(tester, viewport: roomyViewport);
      expect(find.byKey(const ValueKey('piper-mouth-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('clef-mouth-0')), findsOneWidget);
    });

    testWidgets('on a notched phone Piper stands at the TRUE left edge, not '
        'inset by the safe area (Cooper, 2026-11-21: decorative, she may '
        'bleed; the island may cover part of her), and Clef never runs off '
        'the screen — Clef\'s right hand used to', (tester) async {
      tester.view.physicalSize = roomyViewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: const EdgeInsets.symmetric(horizontal: 47)),
            child: child!,
          ),
          home: const HighLowScreen(),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 1200));
      }
      await tester.pump(Duration.zero);

      final piper = tester.getRect(find.byKey(const ValueKey('piper-mouth-0')));
      expect(piper.left, greaterThanOrEqualTo(0));
      expect(piper.left, lessThan(47), reason: 'not held inside the inset');
      // Clef is held only to the SCREEN, not the inset: at A0 she is one
      // size in both orientations and may reach into the band where the
      // Dynamic Island sits on one side (Cooper, 2026-11-20). Never past
      // the corner margin, though.
      final clef = tester.getRect(find.byKey(const ValueKey('clef-mouth-0')));
      expect(clef.left, greaterThanOrEqualTo(0));
      expect(
        clef.right,
        lessThanOrEqualTo(
          roomyViewport.width - SceneLayout.observeClefEdgeMargin + 0.5,
        ),
      );
    });

    testWidgets('the top row (Trello card 216): close on its plate, the '
        'one-line caption, then Skip — all in one row at the top, no game '
        'title; the round count is dots at the bottom (card 223)', (
      tester,
    ) async {
      await pumpAndFinishIntro(tester, viewport: roomyViewport);
      final size = roomyViewport;

      final close = tester.getRect(find.byTooltip('Close'));
      final skip = tester.getRect(find.byTooltip('Skip'));
      final plate = tester.getRect(
        find
            .descendant(
              of: find.byType(HighLowCaption),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );

      expect(close.left, lessThan(size.width * 0.1));
      expect(close.center.dy, lessThan(size.height * 0.2));
      expect(skip.right, greaterThan(size.width * 0.9));
      expect(skip.height, lessThanOrEqualTo(44));
      // Left to right, one row.
      expect(plate.left, greaterThan(close.right));
      expect(skip.left, greaterThan(plate.right));
      for (final r in [plate, skip]) {
        expect((r.center.dy - close.center.dy).abs(), lessThan(4));
      }
      expect(find.text('High vs Low'), findsNothing, reason: 'no title');
      expect(
        find.byKey(const ValueKey('round-set-progress')),
        findsNothing,
        reason: 'the bar is gone; the dots replace it (card 223)',
      );
      final dots = tester.getRect(find.byKey(const ValueKey('round-dots')));
      expect((dots.center.dx - size.width / 2).abs(), lessThan(1));
      expect(dots.bottom, greaterThan(size.height * 0.9));
      expect(find.text('I want something new'), findsNothing);

      // Close and Skip stay out of the bottom band (adult/escape controls,
      // up top per the thumb-reach principle).
      final bottomBand = Rect.fromLTWH(
        0,
        size.height * 0.88,
        size.width,
        size.height * 0.12,
      );
      for (final r in [close, skip]) {
        expect(r.overlaps(bottomBand), isFalse);
      }
    });
  });

  group('the dev gate is scoped to the adult profile (Trello card 170: an '
      'internal build a child is using must not show dev tools either)', () {
    tearDown(() => devToolsEnabled = false);

    Future<void> pumpWithProfile(WidgetTester tester, Profile? profile) async {
      devToolsEnabled = true;
      final profileState = ProfileState();
      await profileState.load();
      if (profile != null) profileState.selectProfile(profile);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: profileState),
            ChangeNotifierProvider(create: (_) => DevSettingsState()),
          ],
          child: const MaterialApp(home: HighLowScreen()),
        ),
      );
      await tester.pump();
      // Flushes flutter_animate's zero-duration startup timer — see the
      // matching comment on pumpAndFinishIntro above.
      await tester.pump(Duration.zero);
    }

    testWidgets('shows for the adult profile', (tester) async {
      await pumpWithProfile(
        tester,
        const Profile(id: 'p1', name: 'Cooper', isDev: true),
      );
      expect(find.text('Dev: agency setup'), findsOneWidget);
    });

    testWidgets('does not show for a child profile — the game auto-starts '
        'instead, same as a public build', (tester) async {
      await pumpWithProfile(
        tester,
        const Profile(id: 'p2', name: 'Davis', isDev: false),
      );
      expect(find.text('Dev: agency setup'), findsNothing);
      // The game auto-started (correct) and its intro is now mid-flight
      // with its own pending timers — unmount rather than leave the test
      // to notice them as unfinished.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('does not show with no profile selected at all', (
      tester,
    ) async {
      await pumpWithProfile(tester, null);
      expect(find.text('Dev: agency setup'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('agency comes from the active profile, not a hard-coded default '
      '(Trello card 172)', () {
    tearDown(() => devToolsEnabled = false);

    testWidgets(
      'a fresh child profile with no override starts the game at Observe, '
      'not Drag — proven via Observe\'s own caption, since the screen '
      'exposes no other way to read its internal game state from outside',
      (tester) async {
        devToolsEnabled = false; // the real, public-build auto-start path
        final profileState = ProfileState();
        await profileState.load();
        profileState.selectProfile(await profileState.addProfile('Davis'));

        await tester.pumpWidget(
          MultiProvider(
            providers: [ChangeNotifierProvider.value(value: profileState)],
            child: const MaterialApp(home: HighLowScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(Duration.zero);

        expect(find.text('Encourage them to tap both.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'a profile with an existing override starts the game at that stage '
      'instead',
      (tester) async {
        devToolsEnabled = false;
        final profileState = ProfileState();
        await profileState.load();
        final davis = await profileState.addProfile('Davis');
        await profileState.setAgencyOverride(davis, AgencyStage.decide);
        profileState.selectProfile(
          profileState.profiles.firstWhere((p) => p.id == davis.id),
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [ChangeNotifierProvider.value(value: profileState)],
            child: const MaterialApp(home: HighLowScreen()),
          ),
        );
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 1200));
        }
        await tester.pump(Duration.zero);

        // Drag is the only stage with a drop target.
        expect(find.byKey(const ValueKey('tree-slot')), findsOneWidget);
      },
    );

    testWidgets(
      'completing enough Observe rounds writes Explore back to the active '
      'profile, with a reason recorded (debugPrint, until a real tracking '
      'log exists)',
      (tester) async {
        final profileState = ProfileState();
        await profileState.load();
        final davis = await profileState.addProfile('Davis');
        profileState.selectProfile(davis);

        final state = HighLowGameState(
          totalPrompts: AgencyAdvancement.roundsRequired,
          agencyStage: AgencyStage.observe,
          observeFlight: false,
        );
        final router = GoRouter(
          initialLocation: AppRoutes.highLow,
          routes: [
            GoRoute(
              path: AppRoutes.highLow,
              builder: (context, _) =>
                  HighLowScreen(gameState: state, ownsGameState: true),
            ),
            GoRoute(
              path: AppRoutes.reward,
              builder: (context, _) => const Scaffold(body: Text('REWARD')),
            ),
          ],
        );
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: profileState),
              ChangeNotifierProvider(create: (_) => ProgressState()),
              ChangeNotifierProvider(create: (_) => SkillState()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pump();

        // Complete every round directly on the game state — proving the
        // write-back only needs to observe [HighLowGameState.status]/
        // [HighLowGameState.instrumentation], not simulate every tap
        // through the UI (already covered elsewhere for the interaction
        // itself).
        for (
          var round = 0;
          round < AgencyAdvancement.roundsRequired - 1;
          round++
        ) {
          state.tapInstrument(0);
          state.tapInstrument(1);
          state.tapArrow();
          await tester.pump();
        }
        // The last round completes the session, which both writes the
        // agency change back (a real SharedPreferences save) and navigates
        // to the reward screen (its own flutter_animate startup timer) —
        // let both actually resolve before the test ends.
        state.tapInstrument(0);
        state.tapInstrument(1);
        state.tapArrow();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(Duration.zero);

        expect(
          profileState.profiles
              .firstWhere((p) => p.id == davis.id)
              .agencyOverride,
          AgencyStage.explore,
        );
      },
    );
  });

  group('the round set has an end (Trello card 196)', () {
    testWidgets('a dot fills per round from the shared per-agency count '
        '(card 223), and the last dot ends the set on the games screen — never '
        'the reward screen, never a silent restart', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = roomyViewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final state = HighLowGameState(
        agencyStage: AgencyStage.observe,
        observeFlight: false,
      );
      expect(state.totalPrompts, 3, reason: 'Observe: the shared setting');
      final router = GoRouter(
        initialLocation: AppRoutes.highLow,
        routes: [
          GoRoute(
            path: AppRoutes.highLow,
            builder: (context, _) =>
                HighLowScreen(gameState: state, ownsGameState: true),
          ),
          GoRoute(
            path: AppRoutes.reward,
            builder: (context, _) => const Scaffold(body: Text('REWARD')),
          ),
          GoRoute(
            path: AppRoutes.home,
            builder: (context, _) => const Scaffold(body: Text('GAMES')),
          ),
        ],
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ProgressState()),
            ChangeNotifierProvider(create: (_) => SkillState()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('round-dots')), findsOneWidget);
      expect(tester.widget<RoundDots>(find.byType(RoundDots)).total, 3);
      expect(tester.widget<RoundDots>(find.byType(RoundDots)).filled, 0);
      expect(state.setProgress, 0);
      for (var round = 0; round < 3; round++) {
        state.tapInstrument(0);
        state.tapInstrument(1);
        state.tapArrow();
        await tester.pump();
        expect(
          tester.widget<RoundDots>(find.byType(RoundDots)).filled,
          round + 1,
        );
      }
      expect(state.setProgress, 1);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('GAMES'), findsNothing, reason: 'shown full first');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('GAMES'), findsOneWidget);
      expect(find.text('REWARD'), findsNothing);
    });
  });

  group('speaking never moves a character (device bug, build 75: Piper and/or '
      'Clef briefly jumping to the top-left corner while talking)', () {
    // Settled-frame tests passed while this shipped, so this one samples
    // every frame of the voice lines instead. Explore and Drag both speak
    // from the round prompt, so both are covered; Observe only speaks on a
    // tap, so it is not sampled here.
    for (final stage in [AgencyStage.explore, AgencyStage.decide]) {
      testWidgets('each character\'s feet stay put on every frame, at '
          '${stage.label}', (tester) async {
        tester.view.physicalSize = roomyViewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // The real AudioController resolves a voice line instantly under
        // test, so the speaking flag is set and cleared inside one pump and
        // the pulse never runs. This fake holds each line for a real
        // duration on the fake clock so the animation actually plays.
        final state = HighLowGameState(
          totalPrompts: 3,
          agencyStage: stage,
          roundOrder: RoundOrder.blocked,
          audio: _LongVoiceAudio(),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: HighLowScreen(gameState: state, ownsGameState: true),
          ),
        );
        await tester.pump(Duration.zero);

        Offset feetOf(CharacterArt art) => tester
            .getRect(
              find.byWidgetPredicate(
                (w) => w is CharacterSprite && w.art == art,
              ),
            )
            .bottomCenter;

        final piperSamples = <Offset>[];
        final clefSamples = <Offset>[];
        var sawSpeaking = false;
        for (var frame = 0; frame < 320; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          // Read off the widget that actually drives the pulse, so this
          // checks what a child sees rather than the game state's flag.
          if (find
              .byWidgetPredicate((w) => w is SpeakingPulse && w.speaking)
              .evaluate()
              .isNotEmpty) {
            sawSpeaking = true;
          }
          piperSamples.add(feetOf(CharacterArt.piper));
          clefSamples.add(feetOf(CharacterArt.clef));
        }
        expect(sawSpeaking, isTrue, reason: 'the intro must actually speak');

        for (final (name, samples) in [
          ('Piper', piperSamples),
          ('Clef', clefSamples),
        ]) {
          final settled = samples.last;
          for (var i = 0; i < samples.length; i++) {
            expect(
              (samples[i] - settled).distance,
              lessThan(2.0),
              reason:
                  '$name\'s feet jumped on frame $i to ${samples[i]} '
                  '(settled at $settled)',
            );
          }
          // Nowhere near the top-left corner the bug threw them to: at
          // Explore and Decide both stand at the bottom of the screen, in
          // Piper's place or off its left edge (card 222).
          expect(
            samples.every((o) => o.dy > roomyViewport.height * 0.7),
            isTrue,
            reason: '$name was sampled away from where they stand',
          );
        }
        // Not disposed here: the screen owns it (ownsGameState: true).
      });
    }
  });

  group('device feedback on build 87 (Trello cards 191, 193)', () {
    Future<HighLowGameState> pumpAt(
      WidgetTester tester,
      AgencyStage stage,
    ) async {
      tester.view.physicalSize = roomyViewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final state = HighLowGameState(totalPrompts: 3, agencyStage: stage);
      await tester.pumpWidget(
        MaterialApp(home: HighLowScreen(gameState: state, ownsGameState: true)),
      );
      await tester.pump();
      // Until the intro has played, however long this round's instruments
      // take (a three-strike one takes longer) — never more than 12 s.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 1200));
        if (i >= 3 && state.status == GameStatus.awaitingInput) break;
      }
      return state;
    }

    testWidgets('no Listen Again button: tapping the character replays the '
        'round instead (Trello card 195); only the asking one is there to '
        'tap (card 222)', (tester) async {
      final state = await pumpAt(tester, AgencyStage.decide);
      expect(find.text('Listen Again'), findsNothing);
      expect(state.status, GameStatus.awaitingInput);
      final asker = state.targetCharacterIsPiper ? 'hl-piper' : 'hl-clef';
      for (final key in [asker]) {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pump();
        expect(state.status, GameStatus.playing, reason: key);
        // The cue, then the intro, however long this round's instruments
        // take (a three-strike one takes longer) — never more than 12 s.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 1200));
          if (state.status == GameStatus.awaitingInput) break;
        }
        expect(state.status, GameStatus.awaitingInput, reason: key);
      }
    });

    testWidgets('the instruction stays put when the six-second guidance '
        'arrives; the guidance joins it beneath, it does not replace it', (
      tester,
    ) async {
      final state = await pumpAt(tester, AgencyStage.explore);
      final instruction = state.captionText!;
      expect(find.text(instruction), findsOneWidget);
      expect(find.byKey(const ValueKey('caption-guidance')), findsNothing);

      await tester.pump(const Duration(seconds: 7));
      expect(state.secondaryCaptionText, isNotNull);
      expect(find.text(instruction), findsOneWidget, reason: 'stays put');
      final guidance = find.byKey(const ValueKey('caption-guidance'));
      expect(guidance, findsOneWidget);
      expect(
        tester.getRect(guidance).top,
        greaterThan(tester.getRect(find.text(instruction)).bottom - 0.5),
        reason: 'beneath it',
      );
    });
  });

  group('Observe: heard-it rings and the flight to the tree (Trello card '
      '173)', () {
    Future<HighLowGameState> pumpObserve(
      WidgetTester tester, {
      Size viewport = roomyViewport,
    }) async {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.observe,
        observeFlight: true,
        generator: PromptGenerator(random: Random(3)),
      );
      await tester.pumpWidget(
        MaterialApp(home: HighLowScreen(gameState: state, ownsGameState: true)),
      );
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 1200));
      }
      return state;
    }

    final ring = find.byKey(const ValueKey('heard-ring'));

    /// Frame by frame, as a phone draws it.
    Future<void> frames(WidgetTester tester, Duration d) async {
      for (
        var t = Duration.zero;
        t < d;
        t += const Duration(milliseconds: 16)
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Rect instrumentRect(WidgetTester tester, HighLowGameState state, int side) {
      final asset = side == 0
          ? state.leftInstrument.looksFor(2)[0]
          : state.rightInstrument.looksFor(2)[1];
      return tester.getRect(
        find.byWidgetPredicate(
          (w) => w is InstrumentLookImage && w.look == asset,
        ),
      );
    }

    testWidgets('a ring marks each instrument once it has been heard, and '
        'stays — none before, one after the first tap, two after both', (
      tester,
    ) async {
      final state = await pumpObserve(tester);
      expect(ring, findsNothing);
      state.tapInstrument(0);
      await tester.pump(const Duration(seconds: 2));
      expect(ring, findsOneWidget);
      state.tapInstrument(1);
      await tester.pump(const Duration(seconds: 2));
      expect(ring, findsNWidgets(2));
      await tester.pump(const Duration(seconds: 10));
      expect(ring, findsNWidgets(2), reason: 'persistent, never decays');
    });

    testWidgets('the ring never appears outside Observe', (tester) async {
      tester.view.physicalSize = roomyViewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final state = HighLowGameState(
        totalPrompts: 3,
        agencyStage: AgencyStage.explore,
      );
      await tester.pumpWidget(
        MaterialApp(home: HighLowScreen(gameState: state, ownsGameState: true)),
      );
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 1200));
      }
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump(const Duration(seconds: 2));
      expect(ring, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the arrow goes once it has sent the instruments flying; '
        'each lands on a free platform, lowest on the bottom, highest on the '
        'top — Clef has the middle with two instruments (card 214) — and '
        'both rest there before the round turns', (tester) async {
      final state = await pumpObserve(tester);
      state.tapInstrument(0);
      state.tapInstrument(1);
      await tester.pump(const Duration(seconds: 2));
      final layout = SceneLayout(roomyViewport, noteCount: 2);
      final arrow = find.byTooltip('Tap when ready');
      expect(arrow, findsOneWidget, reason: 'earned by hearing both');

      state.tapArrow();
      await tester.pump();
      final low = state.observeFlightPlan!.first;
      final high = state.observeFlightPlan!.last;
      expect(arrow, findsNothing, reason: 'its job is done');

      await frames(tester, HighLowGameState.observeFlightStepDuration * 2);
      expect(state.isObserveFlying, isTrue, reason: 'in the hold');
      expect(ring, findsNothing, reason: 'nothing left on the stumps');
      for (final (side, platform) in [(low, 2), (high, 0)]) {
        final feet = instrumentRect(tester, state, side).bottomCenter;
        expect(
          (feet - layout.platform(platform)).distance,
          lessThan(2.0),
          reason: 'side $side on platform $platform',
        );
      }
      await tester.pump(HighLowGameState.observeFlightHold);
      expect(state.currentPromptIndex, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    for (final (name, viewport) in [
      ('iPhone 14', roomyViewport),
      ('SE', tightViewport),
    ]) {
      testWidgets('no flying instrument ever crosses Clef, on any frame — '
          'with two instruments he sits on the middle platform, between '
          'where the two land (Trello card 214) ($name)', (tester) async {
        final state = await pumpObserve(tester, viewport: viewport);
        state.tapInstrument(0);
        state.tapInstrument(1);
        await tester.pump(const Duration(seconds: 2));
        final layout = SceneLayout(viewport, noteCount: 2);
        final clef = layout.clefBounds();

        state.tapArrow();
        await tester.pump();
        for (var f = 0; f < 120; f++) {
          await tester.pump(const Duration(milliseconds: 16));
          for (final side in [0, 1]) {
            if (!(state.observeFlightOf(side)?.airborne ?? false)) continue;
            expect(
              instrumentRect(tester, state, side).overlaps(clef),
              isFalse,
              reason: 'side $side over Clef at frame $f',
            );
          }
        }
        await tester.pump(HighLowGameState.observeFlightHold);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      });
    }
  });
}

/// Stands in for [AudioController] in the speaking regression test: voice
/// lines take a real amount of time (on the fake clock), everything else is
/// a no-op. Only the members the High/Low game state actually calls are
/// overridden; the rest fall through to [noSuchMethod] as null.
class _LongVoiceAudio implements AudioController {
  @override
  Future<void> playVoiceLineAndAwait(SpokenLine line) =>
      Future<void>.delayed(const Duration(milliseconds: 1500));

  @override
  Future<void> playVoiceLine(SpokenLine line) => Future<void>.value();

  @override
  Future<void> playAssetForScale(String path, {double volume = 1.0}) =>
      Future<void>.value();

  @override
  Future<void> playSfx(SfxType sfx) => Future<void>.value();

  @override
  void stopCurrentNote() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Every round: [a] on the left, [b] on the right, a fifth apart; the
/// right one higher unless [leftHigh].
class _Pair extends PromptGenerator {
  final HighLowInstrument a;
  final HighLowInstrument b;
  final bool leftHigh;
  _Pair(this.a, this.b, {this.leftHigh = false}) : super(random: Random(1));

  @override
  HighLowPrompt generatePrompt({
    required int promptNumber,
    required ConceptTier tier,
    required PitchDirection targetDirection,
  }) => HighLowPrompt(
    firstMidi: leftHigh ? 79 : 72,
    secondMidi: leftHigh ? 72 : 79,
    firstInstrument: a,
    secondInstrument: b,
    promptNumber: promptNumber,
    targetDirection: targetDirection,
  );
}
