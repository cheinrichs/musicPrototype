import 'package:ear_trainer/games/game_session.dart';
import 'package:ear_trainer/games/high_low/models/round_instrumentation.dart';
import 'package:ear_trainer/games/high_low/screens/high_low_screen.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/games/loud_quiet/screens/loud_quiet_screen.dart';
import 'package:ear_trainer/app/config.dart';
import 'package:ear_trainer/app/rail_shell.dart';
import 'package:ear_trainer/app/state/profile_state.dart';
import 'package:ear_trainer/journey/journey_art.dart';
import 'package:ear_trainer/journey/journey_screen.dart';
import 'package:ear_trainer/journey/journey_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Walks both celebrations through the dev shortcut, which celebrates the
/// child's stone without playing it — the flows are the same either way.
Future<void> run(WidgetTester tester, Duration d) async {
  for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 100)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late JourneyState journey;

  setUp(() {
    devToolsEnabled = true;
    journey = JourneyState();
  });
  tearDown(() => devToolsEnabled = false);

  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(844, 390) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: journey,
        child: const MaterialApp(home: RailShell()),
      ),
    );
    // The opening pan: to the chest and back.
    await run(tester, const Duration(seconds: 4));
  }

  for (final dev in [false, true]) {
    testWidgets('the DEV buttons show only on the dev profile, even on an '
        'internal build (Cooper, 2026-11-21: they were on a child\'s journey) '
        '— ${dev ? 'dev profile: shown' : 'child: hidden'}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final profiles = ProfileState();
      await tester.runAsync(() async {
        await profiles.load();
        profiles.selectProfile(
          await profiles.addProfile(dev ? 'Cooper' : 'Delaney', isDev: dev),
        );
      });
      expect(profiles.canUseDevTools, dev);
      tester.view.physicalSize = const Size(844, 390) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: journey),
            ChangeNotifierProvider.value(value: profiles),
          ],
          child: const MaterialApp(home: RailShell()),
        ),
      );
      await run(tester, const Duration(seconds: 4));
      for (final label in [
        'DEV: finish stone',
        'DEV: to milestone',
        'DEV: reset',
      ]) {
        expect(find.text(label), dev ? findsOneWidget : findsNothing);
      }
    });
  }

  RailController rail(WidgetTester tester) => Provider.of<RailController>(
    tester.element(find.byType(JourneyScreen, skipOffstage: false)),
    listen: false,
  );

  testWidgets('the rail is the top level: four destinations, Journey '
      'selected on arrival', (tester) async {
    await mount(tester);
    for (final d in RailDestination.values) {
      expect(find.byKey(ValueKey('rail-${d.name}')), findsOneWidget);
    }
    expect(rail(tester).selected, RailDestination.journey);
    expect(find.byType(JourneyScreen), findsOneWidget);
    // A state pair: the page you are on is the rounded square, the rest
    // circles.
    bool square(RailDestination d) => tester
        .widget<RailIcon>(
          find.descendant(
            of: find.byKey(ValueKey('rail-${d.name}')),
            matching: find.byType(RailIcon),
          ),
        )
        .selected;
    expect(RailDestination.values.where(square), [RailDestination.journey]);

    await tester.tap(find.byKey(const ValueKey('rail-crafts')));
    // Past the icons' crossfade (the map's own loops never settle).
    await run(tester, const Duration(milliseconds: 500));
    expect(rail(tester).selected, RailDestination.crafts);
    expect(RailDestination.values.where(square), [RailDestination.crafts]);
  });

  testWidgets('the iris (card 218): entering a stone shuts it on the stone, '
      'the game is set up behind it, then it opens; the X goes back out '
      'through it, and it is under a second each way', (tester) async {
    await mount(tester);
    expect(find.byKey(const ValueKey('iris')), findsNothing);
    final stone = tester.getCenter(find.byKey(const ValueKey('stone-0')));
    await tester.tap(find.byKey(const ValueKey('stone-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('iris')), findsOneWidget);
    expect(find.byType(HighLowScreen), findsNothing, reason: 'still closing');
    expect(find.byType(LoudQuietScreen), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    // Shut: the next scene is mounted behind it.
    expect(
      find.byType(HighLowScreen).evaluate().length +
          find.byType(LoudQuietScreen).evaluate().length,
      1,
    );
    expect(stone.dx, greaterThan(0));
    await run(tester, const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('iris')), findsNothing, reason: 'open');

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('iris')), findsOneWidget);
    await run(tester, const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('iris')), findsNothing);
    expect(find.byType(HighLowScreen), findsNothing, reason: 'back on the map');
    expect(find.byType(LoudQuietScreen), findsNothing);
    expect(journey.current, 0, reason: 'the stone keeps its place');
    await run(tester, const Duration(seconds: 3));
  });

  testWidgets('finishing a part leaves the game on screen until the iris '
      'has shut on it; only then does the next part appear (Cooper on '
      'device, 2026-12-05: it swapped games before the iris closed)', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.byKey(const ValueKey('stone-0')));
    await run(tester, const Duration(seconds: 1));
    GameEntry entryOf(Element e) => switch (e.widget) {
      HighLowScreen(:final entry) => entry!,
      LoudQuietScreen(:final entry) => entry!,
      _ => throw StateError('no game'),
    };
    Element game() => [
      ...find.byType(HighLowScreen).evaluate(),
      ...find.byType(LoudQuietScreen).evaluate(),
    ].single;
    final first = game();
    final entry = entryOf(first);
    final type = first.widget.runtimeType;
    final plan = journey.planFor(AgencyStage.observe);
    expect(entry.rounds, plan.first.rounds);

    entry.onFinished!(
      SetReport(
        gameType: plan.first.gameId,
        agency: AgencyStage.observe,
        rounds: [
          for (var i = 0; i < entry.rounds; i++)
            RoundInstrumentation(
              promptNumber: i + 1,
              waitedForPlaythrough: true,
              firstResponseCorrect: null,
              listenAgainCount: 0,
            ),
        ],
        correctCount: entry.rounds,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(journey.partsDone, 1);
    expect(game().widget.runtimeType, type, reason: 'still the same game');
    expect(entryOf(game()), entry, reason: 'and the same part of it');

    await run(tester, const Duration(seconds: 3));
    expect(entryOf(game()).rounds, plan[1].rounds);
    expect(
      game().widget.runtimeType,
      isNot(type),
      reason: 'the next part, a different game, once the iris reopens',
    );
    await tester.tap(find.byTooltip('Close'));
    await run(tester, const Duration(seconds: 3));
  });

  testWidgets('regular stone: waits for the tap, then the reward flies to '
      'its destination on the rail and the stone is done', (tester) async {
    await mount(tester);
    await tester.tap(find.text('DEV: finish stone'));
    await run(tester, const Duration(seconds: 5));
    // Nothing moves on until the child taps the gift.
    expect(find.byKey(const ValueKey('gift')), findsOneWidget);
    expect(journey.current, 0);

    await tester.tap(find.byKey(const ValueKey('gift')));
    await run(tester, const Duration(seconds: 6));
    expect(journey.current, 1);
    // The first reward is a song: a note card, landing on Playground.
    expect(rail(tester).pulsesOf(RailDestination.playground), 1);
    expect(rail(tester).flights, isEmpty);
    expect(find.byKey(const ValueKey('gift')), findsNothing);
  });

  testWidgets('milestone: the chest waits for the tap, then rewards go to '
      'the rail and a decoration onto the map, and a new chest is ahead', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text('DEV: to milestone'));
    await run(tester, const Duration(seconds: 2));
    expect(journey.current, 4);

    await tester.tap(find.text('DEV: finish stone'));
    await run(tester, const Duration(seconds: 6));
    expect(journey.current, 4, reason: 'waiting for the chest to be tapped');

    expect(journey.chestPending, isTrue, reason: 'saved before the tap');

    await tester.tap(find.byKey(const ValueKey('chest')));
    await run(tester, const Duration(seconds: 16));
    expect(journey.current, 6, reason: 'onto stone 6, then on to stone 7');
    expect(journey.chestPending, isFalse);
    expect(journey.decorations, hasLength(1));
    expect(journey.chestStone, 11);
  });

  testWidgets('the chest EVENT: it comes forward to nearly fill the screen '
      'and wiggles on arrival, wiggles again while ignored (no voice line), '
      'and nobody travels until the rewards have landed and it has cleared', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text('DEV: to milestone'));
    await run(tester, const Duration(seconds: 2));
    await tester.tap(find.text('DEV: finish stone'));
    await run(tester, const Duration(seconds: 6));
    final chest = tester.getRect(find.byKey(const ValueKey('chest')));
    expect(chest.height, greaterThan(390 * 0.85), reason: 'nearly the screen');
    expect(find.byKey(const ValueKey('chest-invite-1')), findsOneWidget);
    await run(tester, const Duration(seconds: 5));
    expect(
      find.byKey(const ValueKey('chest-invite-2')),
      findsOneWidget,
      reason: 'untapped: it wiggles again',
    );

    await tester.tap(find.byKey(const ValueKey('chest')));
    await run(tester, const Duration(milliseconds: 2500));
    expect(
      journey.current,
      4,
      reason: 'the rewards are still flying: everyone stays on stone 5',
    );
    await run(tester, const Duration(seconds: 16));
    expect(journey.current, 6, reason: 'via stone 6, on to stone 7');
  });

  testWidgets('stone 6 is a REWARD stone, never played: after a beat '
      'everyone moves on to stone 7 by themselves, no tap (Cooper, '
      '2026-11-21)', (tester) async {
    for (var i = 0; i < 5; i++) {
      journey.completeStone(journey.rewardsForCurrent());
    }
    expect(journey.current, 5);
    final rewardsBefore = journey.rewards.length;
    await mount(tester);
    await run(tester, const Duration(seconds: 3));
    expect(journey.current, 6, reason: 'moved on without a tap');
    expect(journey.rewards.length, rewardsBefore, reason: 'nothing earned');
    expect(journey.partsDone, 0, reason: 'stone 7 not started by itself');
  });

  testWidgets('left before tapping the chest: on coming back it is still '
      'there, still theirs, and claiming it moves everyone on', (tester) async {
    for (var i = 0; i < 4; i++) {
      journey.completeStone(journey.rewardsForCurrent());
    }
    journey.awaitChest();
    await mount(tester);
    await run(tester, const Duration(seconds: 3));
    expect(journey.chestPending, isTrue);
    expect(journey.current, 4);
    await tester.tap(find.byKey(const ValueKey('chest')));
    await run(tester, const Duration(seconds: 16));
    expect(journey.chestPending, isFalse);
    expect(journey.current, 6);
    expect(journey.decorations, hasLength(1));
  });

  testWidgets('THE MUTED BACKGROUND (Cooper, 2026-11-29): only the painted '
      'map is filtered, at 60% saturation and 1.02 brightness — nothing '
      'drawn over it is', (tester) async {
    await mount(tester);
    final tone = find.byKey(const ValueKey('journey-backdrop-tone'));
    expect(tone, findsOneWidget);
    expect(
      tester.widget<ColorFiltered>(tone).colorFilter,
      ColorFilter.matrix(JourneyBackdropTone.matrix()),
    );
    expect(JourneyBackdropTone.saturation, 0.60);
    expect(JourneyBackdropTone.brightness, 1.02);
    // Inside the filter: the forest tiles and nothing else.
    final images = tester.widgetList<Image>(
      find.descendant(of: tone, matching: find.byType(Image)),
    );
    expect(images, isNotEmpty);
    for (final image in images) {
      expect(
        (image.image as AssetImage).assetName,
        'assets/images/backgrounds/learning_paths/Forest.png',
      );
    }
    // And the filter holds no other layer: one filter on the whole map.
    expect(find.byType(ColorFiltered), findsOneWidget);
  });

  test('the tone keeps greys grey and only mutes colour', () {
    final m = JourneyBackdropTone.matrix(saturation: 0.6, brightness: 1);
    List<double> apply(List<double> rgb) => [
      for (var r = 0; r < 3; r++)
        m[r * 5] * rgb[0] + m[r * 5 + 1] * rgb[1] + m[r * 5 + 2] * rgb[2],
    ];
    final grey = apply([100, 100, 100]);
    for (final c in grey) {
      expect(c, closeTo(100, 1e-9));
    }
    final green = apply([40, 200, 40]);
    expect(green[1] - green[0], closeTo(0.6 * 160, 1e-9));
  });
}
