import 'dart:math' as math;

import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/games/matching_grove/audio/grove_audio.dart';
import 'package:ear_trainer/games/matching_grove/models/grove_layout.dart';
import 'package:ear_trainer/games/matching_grove/models/grove_round.dart';
import 'package:ear_trainer/games/matching_grove/screens/grove_screen.dart';
import 'package:ear_trainer/games/matching_grove/state/grove_game_state.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/app/art_registry.dart';
import 'package:ear_trainer/app/router.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeGrove implements GroveAudio {
  @override
  Future<GroveMelody> prepare(HighLowInstrument i, List<int> m) async =>
      GroveMelody(m, const Duration(milliseconds: 1340));
  @override
  Future<void> play(GroveMelody m) => Future<void>.delayed(m.length);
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
  Future<void> playSfx(SfxType s) async {}
}

void main() {
  late GroveGameState game;

  Future<void> mount(
    WidgetTester tester,
    AgencyStage stage, {
    Size size = const Size(667, 375),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    game = GroveGameState(
      audio: _FakeGrove(),
      random: math.Random(2),
      agencyStage: stage,
      totalPrompts: 4,
    );
    await tester.pumpWidget(MaterialApp(home: GroveScreen(gameState: game)));
    await tester.pump();
    await tester.pump();
  }

  Future<void> playThrough(WidgetTester tester) async {
    for (var t = 0; t < 3500; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    game.dispose();
    await tester.pump(const Duration(seconds: 6));
  }

  for (final stage in AgencyStage.values) {
    for (final (name, size) in [
      ('SE', const Size(667, 375)),
      ('iPhone 17', const Size(874, 402)),
    ]) {
      testWidgets('${stage.name} lays out on an $name', (tester) async {
        await mount(tester, stage, size: size);
        await playThrough(tester);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('grove-piper')), findsOneWidget);
        expect(find.byKey(const ValueKey('grove-clef')), findsOneWidget);
        await finish(tester);
      });
    }
  }

  for (final stage in AgencyStage.values) {
    testWidgets('${stage.name}: a tap high in either grove plays that grove '
        'again', (tester) async {
      await mount(tester, stage);
      await playThrough(tester);
      final layout = GroveLayout(const Size(667, 375));
      for (final side in [0, 1]) {
        final r = layout.groveRect(side);
        await tester.tapAt(Offset(r.center.dx, r.top + 24));
        await tester.pump();
        expect(game.playingSide, side);
        await playThrough(tester);
      }
      await finish(tester);
    });
  }

  testWidgets('Explore: a tap on a sleeping bubble does nothing; awake, the '
      'right pop answers', (tester) async {
    await mount(tester, AgencyStage.explore);
    final answer = game.currentRound!.answerStump;
    await tester.tap(find.byKey(ValueKey('grove-bubble-$answer')));
    await tester.pump();
    expect(game.burstStump, isNull);
    await playThrough(tester);
    await tester.tap(find.byKey(ValueKey('grove-bubble-$answer')));
    await tester.pump();
    expect(game.burstStump, answer);
    await tester.pump(const Duration(seconds: 3));
    await finish(tester);
  });

  testWidgets('TWO BUBBLES, LEVEL AND DRAWN, EVERY ROUND (Cooper, '
      '2026-12-01: round two showed one): the bubble that burst in a round is '
      'back in the next, asleep, then awake and poppable', (tester) async {
    await mount(tester, AgencyStage.explore);
    for (var round = 0; round < game.totalPrompts; round++) {
      expect(game.currentPromptIndex, round);
      // Present while asleep, not only once awake.
      for (final s in [0, 1]) {
        expect(
          _bubbleDrawn(tester, s),
          isTrue,
          reason: 'round $round, $s asleep',
        );
      }
      await playThrough(tester);
      expect(game.bubblesActive, isTrue);
      final ys = [
        for (final s in [0, 1])
          tester.getCenter(find.byKey(ValueKey('grove-bubble-$s'))).dy,
      ];
      expect(ys[0], ys[1], reason: 'round $round: level');
      for (final s in [0, 1]) {
        expect(_bubbleDrawn(tester, s), isTrue, reason: 'round $round, $s');
      }
      // Both take a tap: the wrong one wiggles, the right one bursts.
      final answer = game.currentRound!.answerStump;
      await tester.tap(find.byKey(ValueKey('grove-bubble-${1 - answer}')));
      await tester.pump();
      expect(game.wigglesOf(1 - answer), 1, reason: 'round $round');
      await tester.tap(find.byKey(ValueKey('grove-bubble-$answer')));
      await tester.pump();
      expect(game.burstStump, answer, reason: 'round $round');
      await tester.pump(
        GroveGameState.bubbleBurst +
            GroveGameState.celebrationFor(turnsOver: false),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await finish(tester);
  });

  testWidgets('Decide: dragging the answer onto the empty place completes '
      'the pair', (tester) async {
    await mount(tester, AgencyStage.decide);
    await playThrough(tester);
    final answer = game.currentRound!.answerCandidate;
    final layout = GroveLayout(const Size(667, 375));
    final from = tester.getCenter(
      find.byKey(ValueKey('grove-candidate-$answer')),
    );
    final to = layout.answerCard(1).center;
    final gesture = await tester.startGesture(from);
    for (var i = 1; i <= 20; i++) {
      await gesture.moveTo(Offset.lerp(from, to, i / 20)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    expect(game.placedCandidate, answer);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('the melody cards: none until each melody\'s last note; then '
      'up in the row above, the card back at Decide, and a tap on one hears '
      'BOTH melodies again (Cooper, 2026-12-05)', (tester) async {
    await mount(tester, AgencyStage.decide);
    expect(find.byKey(const ValueKey('grove-melody-tap-0')), findsNothing);
    await playThrough(tester);
    for (final side in [0, 1]) {
      expect(find.byKey(ValueKey('grove-melody-tap-$side')), findsOneWidget);
    }
    // Face down: the shared back, twice, and no face in the upper row.
    final layout = GroveLayout(const Size(667, 375));
    for (final side in [0, 1]) {
      final c = tester.getCenter(
        find.byKey(ValueKey('grove-melody-tap-$side')),
      );
      expect((c - layout.melodyCard(side).center).distance, lessThan(4));
    }
    expect(
      find.byWidgetPredicate((w) => w is ArtImage && w.id == 'card.back'),
      findsNWidgets(2),
    );
    await tester.tap(find.byKey(const ValueKey('grove-melody-tap-1')));
    await tester.pump();
    expect(game.playingSide, 0, reason: 'melody A first, then B');
    expect(game.melodyFaceUp, isFalse, reason: 'a replay never turns it');
    await playThrough(tester);
    await finish(tester);
  });

  test('THE SAME OR DIFFERENT ROUTE OPENS THE GROVE: one game, one route '
      '(2026-12-01); no /matching-grove of its own', () {
    final routes = appRouter.configuration.routes.whereType<GoRoute>();
    final paths = [for (final r in routes) r.path];
    expect(paths, contains(AppRoutes.sameDifferent));
    expect(paths, isNot(contains('/matching-grove')));
  });

  testWidgets('the level picker starts the chosen tier at the chosen level', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(667, 375);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = GroveGameState(audio: _FakeGrove(), random: math.Random(1));
    await tester.pumpWidget(MaterialApp(home: _PickerHost(game: game)));
    expect(tester.takeException(), isNull, reason: 'six tiers fit an SE');
    await tester.tap(find.byKey(const ValueKey('grove-tier-t6')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('grove-start-explore')));
    await tester.pump();
    expect(game.tier, GroveTier.t6);
    expect(game.agencyStage, AgencyStage.explore);
    await tester.pumpWidget(const SizedBox());
    game.dispose();
    await tester.pump(const Duration(seconds: 6));
  });
}

/// The screen as Cooper meets it: its own picker first. The game is
/// injected only so the test can read it afterwards.
class _PickerHost extends StatelessWidget {
  final GroveGameState game;
  const _PickerHost({required this.game});

  @override
  Widget build(BuildContext context) =>
      GroveScreen(gameState: game, showPicker: true);
}

/// Whether the bubble over [stump] is really there: its art drawn, and a
/// tap on it reaching the game.
bool _bubbleDrawn(WidgetTester tester, int stump) => find
    .descendant(
      of: find.byKey(ValueKey('grove-bubble-$stump')),
      matching: find.byType(ImageRegion),
    )
    .evaluate()
    .isNotEmpty;
