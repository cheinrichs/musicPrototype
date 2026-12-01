import 'dart:math' as math;

import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/games/matching_grove/audio/grove_audio.dart';
import 'package:ear_trainer/games/matching_grove/models/grove_layout.dart';
import 'package:ear_trainer/games/matching_grove/models/grove_round.dart';
import 'package:ear_trainer/games/matching_grove/screens/grove_screen.dart';
import 'package:ear_trainer/games/matching_grove/state/grove_game_state.dart';
import 'package:ear_trainer/models/agency_stage.dart';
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

  testWidgets('Decide: dragging the answer onto the empty place completes '
      'the pair', (tester) async {
    await mount(tester, AgencyStage.decide);
    await playThrough(tester);
    final answer = game.currentRound!.answerCandidate;
    final layout = GroveLayout(const Size(667, 375));
    final from = tester.getCenter(
      find.byKey(ValueKey('grove-candidate-$answer')),
    );
    final to = layout.pedestalCard(1).center;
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
