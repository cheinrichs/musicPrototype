import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ear_trainer/app/state/dev_settings_state.dart';
import 'package:ear_trainer/app/state/profile_state.dart';
import 'package:ear_trainer/app/state/progress_state.dart';
import 'package:ear_trainer/curriculum/curriculum.dart';
import 'package:ear_trainer/games/bright_dark/models/bright_dark_round.dart';
import 'package:ear_trainer/games/game_catalogue.dart';
import 'package:ear_trainer/games/game_levels.dart';
import 'package:ear_trainer/games/matching_grove/models/grove_round.dart';
import 'package:ear_trainer/journey/journey_state.dart';
import 'package:ear_trainer/games/game_session.dart';
import 'package:ear_trainer/games/high_low/models/round_instrumentation.dart';
import 'package:ear_trainer/games/high_low/services/agency_advancement.dart';
import 'package:ear_trainer/games/tier_progression.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/ui/components/round_dots.dart';

RoundInstrumentation _round({bool skipped = false}) => RoundInstrumentation(
  promptNumber: 1,
  waitedForPlaythrough: true,
  firstResponseCorrect: null,
  listenAgainCount: 0,
  skipped: skipped,
);

/// Pumps a context under the app's providers and hands it to [body].
Future<void> _withContext(
  WidgetTester tester,
  ProfileState profiles,
  void Function(BuildContext) body, {
  TierProgressState? tiers,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: profiles),
        ChangeNotifierProvider.value(value: tiers ?? TierProgressState()),
        ChangeNotifierProvider(create: (_) => DevSettingsState()),
        ChangeNotifierProvider(create: (_) => ProgressState()),
      ],
      child: Builder(
        builder: (context) {
          body(context);
          return const SizedBox();
        },
      ),
    ),
  );
}

void main() {
  group('a skip fills no dot in a stone (card 224)', () {
    test('in a stone, a skipped round stays hollow', () {
      const stone = ProgressSource.stone(total: 5, doneBefore: 2);
      expect(stone.dots(roundsDone: 1, rounds: 2, skipped: 1), (2, 5));
      expect(stone.dots(roundsDone: 2, rounds: 2, skipped: 1), (3, 5));
    });

    test('a game\'s own set still steps on a skip — its length is fixed', () {
      const own = ProgressSource.ownSet();
      expect(own.dots(roundsDone: 1, rounds: 3, skipped: 1), (1, 3));
    });
  });

  group('the progress bar counts what it was entered with', () {
    test("own set: the game's own fill, untouched", () {
      const own = ProgressSource.ownSet();
      expect(own.fill(ownFraction: 0.25, roundsDone: 1, rounds: 4), 0.25);
    });

    test('a stone of 2 + 2 + 1 rounds across games: one step per round of '
        'any game, never restarting at a new game', () {
      final fills = <double>[];
      var before = 0;
      for (final part in [2, 2, 1]) {
        final source = ProgressSource.stone(total: 5, doneBefore: before);
        for (var done = 0; done <= part; done++) {
          fills.add(
            source.fill(
              ownFraction: done / part,
              roundsDone: done,
              rounds: part,
            ),
          );
        }
        before += part;
      }
      expect(fills, [0, 0.2, 0.4, 0.4, 0.6, 0.8, 0.8, 1.0]);
    });
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('with no child chosen, a set opens at Observe with the '
      'Observe-length set — the least demanding level', (tester) async {
    late GameEntry entry;
    await _withContext(
      tester,
      ProfileState(),
      (c) => entry = GameEntry.forActiveChild(c, gameId: 'high_low'),
    );
    expect(entry.agency, AgencyStage.observe);
    expect(entry.rounds, 3);
    expect(entry.level, isNull);
  });

  testWidgets('the active child\'s set opens at THEIR agency, at that '
      'agency\'s length', (tester) async {
    final profiles = ProfileState();
    await tester.runAsync(() async {
      await profiles.load();
      final davis = await profiles.addProfile('Davis');
      profiles.selectProfile(davis);
      await profiles.setAgencyOverride(davis, AgencyStage.explore);
    });
    late GameEntry entry;
    await _withContext(
      tester,
      profiles,
      (c) => entry = GameEntry.forActiveChild(c, gameId: 'high_low'),
    );
    expect(entry.agency, AgencyStage.explore);
    expect(entry.rounds, 4);
    expect(entry.level, 0, reason: 'every child starts at T1');
  });

  testWidgets('a child\'s level is PER GAME (agency is global, tier is per '
      'game): each game\'s entry carries that game\'s own level, saved', (
    tester,
  ) async {
    final profiles = ProfileState();
    await tester.runAsync(() async {
      await profiles.load();
      final davis = await profiles.addProfile('Davis');
      profiles.selectProfile(davis);
      await profiles.setLevel(davis, 'high_low', 2);
      await profiles.setLevel(profiles.activeProfile!, 'loud_quiet', 1);
    });
    late GameEntry hl, lq;
    await _withContext(tester, profiles, (c) {
      hl = GameEntry.forActiveChild(c, gameId: 'high_low');
      lq = GameEntry.forActiveChild(c, gameId: 'loud_quiet');
    });
    expect(hl.level, 2);
    expect(lq.level, 1);
    final reloaded = ProfileState();
    await tester.runAsync(reloaded.load);
    final davis = reloaded.profiles.firstWhere((p) => p.name == 'Davis');
    expect(davis.levelOf('high_low'), 2);
    expect(davis.levelOf('loud_quiet'), 1);
  });

  testWidgets('card 238: a Decide child who leaves two sets after long '
      'silent rounds moves down to Explore; a set left quickly does not', (
    tester,
  ) async {
    final profiles = ProfileState();
    await tester.runAsync(() async {
      await profiles.load();
      final davis = await profiles.addProfile('Davis');
      profiles.selectProfile(davis);
      await profiles.setAgencyOverride(davis, AgencyStage.decide);
    });
    SetReport left(int ms) => SetReport(
      gameType: 'high_low',
      agency: AgencyStage.decide,
      rounds: [
        RoundInstrumentation(
          promptNumber: 1,
          waitedForPlaythrough: true,
          firstResponseCorrect: null,
          listenAgainCount: 0,
          durationMs: ms,
          leftSet: true,
        ),
      ],
      correctCount: 0,
    );
    late BuildContext context;
    await _withContext(tester, profiles, (c) => context = c);
    GameSession.recordLeftSet(context, left(2000));
    GameSession.recordLeftSet(context, left(2000));
    expect(profiles.activeProfile!.agencyOverride, AgencyStage.decide);
    GameSession.recordLeftSet(context, left(60000));
    GameSession.recordLeftSet(context, left(60000));
    expect(profiles.activeProfile!.agencyOverride, AgencyStage.explore);
  });

  testWidgets('a finished set moves the CHILD\'s agency, whichever game it '
      'was — Loud or Quiet now advances as High vs Low does', (tester) async {
    final profiles = ProfileState();
    await tester.runAsync(() async {
      await profiles.load();
      profiles.selectProfile(await profiles.addProfile('Davis'));
    });
    late BuildContext context;
    await _withContext(tester, profiles, (c) => context = c);
    AgencyEvaluation? result;
    await tester.runAsync(() async {
      result = GameSession.recordFinishedSet(
        context,
        SetReport(
          gameType: 'loud_quiet',
          agency: AgencyStage.observe,
          rounds: [_round(), _round(skipped: true), _round()],
          correctCount: 0,
        ),
      );
    });
    expect(result?.change, AgencyChange.advance);
    expect(profiles.activeProfile?.agencyOverride, AgencyStage.explore);
  });

  testWidgets('EVERY GAME MOVES AGENCY (Cooper, 2026-12-04): the Grove\'s '
      'face-up Explore rounds, which are no TIER evidence, still move an '
      'Explore child on to Decide', (tester) async {
    final profiles = ProfileState();
    await tester.runAsync(() async {
      await profiles.load();
      final child = await profiles.addProfile('Davis');
      profiles.selectProfile(child);
      await profiles.setAgencyOverride(child, AgencyStage.explore);
    });
    late BuildContext context;
    await _withContext(tester, profiles, (c) => context = c);
    for (final id in [GameLevels.sameDifferent, GameLevels.brightDark]) {
      expect(profiles.activeProfile?.agencyOverride, AgencyStage.explore);
      await tester.runAsync(() async {
        GameSession.recordFinishedSet(
          context,
          SetReport(
            gameType: id,
            agency: AgencyStage.explore,
            rounds: [_round(), _round(), _round(), _round()],
            correctCount: 4,
          ),
        );
      });
      expect(profiles.activeProfile?.agencyOverride, AgencyStage.decide);
      await tester.runAsync(
        () => profiles.setAgencyOverride(
          profiles.activeProfile!,
          AgencyStage.explore,
        ),
      );
    }
  });

  testWidgets('a STONE records tier evidence PER GAME from its parts, each '
      'at its own level, while agency reads the merged set', (tester) async {
    final profiles = ProfileState();
    final tiers = TierProgressState();
    await tester.runAsync(() async {
      await profiles.load();
      final d = await profiles.addProfile('Delaney');
      profiles.selectProfile(d);
      await profiles.setAgencyOverride(d, AgencyStage.decide);
    });
    late BuildContext context;
    await _withContext(tester, profiles, (c) => context = c, tiers: tiers);
    RoundInstrumentation answered(bool correct) => RoundInstrumentation(
      promptNumber: 1,
      waitedForPlaythrough: true,
      firstResponseCorrect: correct,
      notesHeardBeforeFirstResponse: true,
      listenAgainCount: 0,
    );
    final hl = SetReport(
      gameType: 'high_low',
      agency: AgencyStage.decide,
      rounds: [answered(true), answered(false)],
      correctCount: 1,
      level: 0,
    );
    final lq = SetReport(
      gameType: 'loud_quiet',
      agency: AgencyStage.decide,
      rounds: [answered(true)],
      correctCount: 1,
      level: 0,
    );
    await tester.runAsync(() async {
      GameSession.recordFinishedSet(
        context,
        SetReport(
          gameType: 'journey_stone',
          agency: AgencyStage.decide,
          rounds: [...hl.rounds, ...lq.rounds],
          correctCount: 2,
        ),
        parts: [hl, lq],
      );
    });
    final id = profiles.activeProfile!.id;
    expect(tiers.gameRecord(id, 'high_low')!.slots, [
      TierSlot.right,
      TierSlot.wrong,
    ]);
    expect(tiers.gameRecord(id, 'loud_quiet')!.slots, [TierSlot.right]);
    expect(tiers.gameRecord(id, 'journey_stone'), isNull);
  });

  group('tier progression end to end, through the set\'s end', () {
    RoundInstrumentation answered(bool correct) => RoundInstrumentation(
      promptNumber: 1,
      waitedForPlaythrough: true,
      firstResponseCorrect: correct,
      notesHeardBeforeFirstResponse: true,
      listenAgainCount: 0,
    );

    Future<(ProfileState, TierProgressState, BuildContext)> setUpChild(
      WidgetTester tester,
      AgencyStage agency,
    ) async {
      final profiles = ProfileState();
      final tiers = TierProgressState();
      await tester.runAsync(() async {
        await profiles.load();
        final d = await profiles.addProfile('Delaney');
        profiles.selectProfile(d);
        await profiles.setAgencyOverride(d, agency);
      });
      late BuildContext context;
      await _withContext(tester, profiles, (c) => context = c, tiers: tiers);
      return (profiles, tiers, context);
    }

    Future<void> playSet(
      WidgetTester tester,
      BuildContext context,
      ProfileState profiles,
      List<bool> answers,
    ) => tester.runAsync(() async {
      final p = profiles.activeProfile!;
      GameSession.recordFinishedSet(
        context,
        SetReport(
          gameType: 'high_low',
          agency: p.agencyOverride!,
          rounds: [for (final a in answers) answered(a)],
          correctCount: answers.where((a) => a).length,
          level: p.levelOf('high_low'),
        ),
      );
    });

    testWidgets('8 right of 10 at A2 moves High vs Low from T1 to T2 at a '
        'set\'s end — and Loud or Quiet stays where it was', (tester) async {
      final (profiles, tiers, context) = await setUpChild(
        tester,
        AgencyStage.decide,
      );
      await playSet(tester, context, profiles, [true, true, true, true, false]);
      expect(profiles.activeProfile!.levelOf('high_low'), 0);
      await playSet(tester, context, profiles, [true, true, false, true, true]);
      expect(profiles.activeProfile!.levelOf('high_low'), 1);
      expect(profiles.activeProfile!.levelOf('loud_quiet'), 0);
      final id = profiles.activeProfile!.id;
      expect(tiers.gameRecord(id, 'high_low')!.slots, isEmpty);
      expect(tiers.recordOf(id).log.last, contains('promote'));
    });

    testWidgets('LOCKOUT: a set that moves agency holds the tier; the next '
        'set still waits; the one after promotes', (tester) async {
      final (profiles, tiers, context) = await setUpChild(
        tester,
        AgencyStage.explore,
      );
      // 4 rounds at Explore, all clean and right: agency promotes to A2.
      await playSet(tester, context, profiles, [true, true, true, true]);
      expect(profiles.activeProfile!.agencyOverride, AgencyStage.decide);
      await playSet(tester, context, profiles, List.filled(6, true));
      final id = profiles.activeProfile!.id;
      expect(tiers.gameRecord(id, 'high_low')!.rights, 10);
      expect(
        profiles.activeProfile!.levelOf('high_low'),
        0,
        reason: '10 right of 10, but agency changed last set',
      );
      expect(tiers.recordOf(id).log.last, contains('waiting: agency changed'));
      await playSet(tester, context, profiles, [true]);
      expect(profiles.activeProfile!.levelOf('high_low'), 1);
    });

    testWidgets('an Explore child at Loud or Quiet step 3 holds there, '
        'however well they do: step 4 needs three instruments, which only '
        'Decide plays (else they would be stranded with no evidence)', (
      tester,
    ) async {
      final (profiles, tiers, context) = await setUpChild(
        tester,
        AgencyStage.explore,
      );
      await tester.runAsync(
        () => profiles.setLevel(profiles.activeProfile!, 'loud_quiet', 2),
      );
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() async {
          GameSession.recordFinishedSet(
            context,
            SetReport(
              gameType: 'loud_quiet',
              agency: AgencyStage.explore,
              rounds: [
                for (var r = 0; r < 4; r++)
                  RoundInstrumentation(
                    promptNumber: 1,
                    waitedForPlaythrough: true,
                    firstResponseCorrect: true,
                    listenAgainCount: 0,
                    wrongTapCount: 5,
                  ),
              ],
              correctCount: 4,
              level: 2,
            ),
          );
        });
      }
      expect(profiles.activeProfile!.agencyOverride, AgencyStage.explore);
      expect(profiles.activeProfile!.levelOf('loud_quiet'), 2);
    });

    testWidgets('DEMOTION: 40% or fewer of the last 10 answered, back down '
        'a tier, with no lockout', (tester) async {
      final (profiles, tiers, context) = await setUpChild(
        tester,
        AgencyStage.decide,
      );
      await tester.runAsync(
        () => profiles.setLevel(profiles.activeProfile!, 'high_low', 2),
      );
      await playSet(tester, context, profiles, [
        true,
        false,
        true,
        false,
        false,
      ]);
      expect(profiles.activeProfile!.levelOf('high_low'), 2);
      await playSet(tester, context, profiles, [
        false,
        true,
        false,
        true,
        false,
      ]);
      expect(profiles.activeProfile!.levelOf('high_low'), 1, reason: '4 of 10');
    });
  });

  test('a report counts what the child finished and what the adult '
      'skipped', () {
    final report = SetReport(
      gameType: 'high_low',
      agency: AgencyStage.observe,
      rounds: [_round(), _round(skipped: true), _round()],
      correctCount: 0,
    );
    expect(report.completed, 2);
    expect(report.skipped, 1);
  });

  for (final id in gameScreens.keys) {
    testWidgets("HOSTED in a stone, $id shows the stone's progress, not its "
        "own set's", (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: gameScreens[id]!(
            GameEntry(
              agency: AgencyStage.observe,
              rounds: 2,
              progress: const ProgressSource.stone(total: 5, doneBefore: 2),
              onFinished: (_) {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      final dots = tester.widget<RoundDots>(find.byType(RoundDots));
      expect(
        dots.total,
        5,
        reason: "the stone's five rounds, not the game's two",
      );
      expect(
        dots.filled,
        2,
        reason: "two of the stone's rounds already played",
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('HOSTED, $id hands its report back and neither records the '
        'set nor leaves — a stone decides what comes next', (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reports = <SetReport>[];
      await tester.pumpWidget(
        MaterialApp(
          home: gameScreens[id]!(
            GameEntry(
              agency: AgencyStage.observe,
              rounds: 1,
              progress: const ProgressSource.ownSet(),
              onFinished: reports.add,
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.tap(find.byTooltip('Skip'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(reports, hasLength(1));
      expect(reports.single.gameType, id);
      expect(reports.single.rounds, hasLength(1));
      expect(reports.single.skipped, 1);
      expect(find.byType(MaterialApp), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('HOSTED, a skip in $id ends its share of the stone at once '
        'and fills no dot — the stone sends the rest to the back (card 224)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reports = <SetReport>[];
      await tester.pumpWidget(
        MaterialApp(
          home: gameScreens[id]!(
            GameEntry(
              agency: AgencyStage.observe,
              rounds: 2,
              progress: const ProgressSource.stone(total: 5, doneBefore: 1),
              onFinished: reports.add,
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.tap(find.byTooltip('Skip'));
      await tester.pump();
      final dots = tester.widget<RoundDots>(find.byType(RoundDots));
      expect(dots.filled, 1, reason: 'the skipped round stays hollow');
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(reports, hasLength(1), reason: 'one skip ends this game\'s share');
      expect(reports.single.rounds, hasLength(1));
      expect(reports.single.completed, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  test('the catalogue opens exactly the built games', () {
    expect(gameScreens.keys.toSet(), {for (final g in builtGames) g.id});
  });

  test('EVERY BUILT GAME IS IN THE JOURNEY (Cooper, 2026-12-04), and each '
      'one\'s curriculum ladder is its own tier count', () {
    expect(JourneyState.games.toSet(), gameScreens.keys.toSet());
    int tiers(String id) => builtGames.firstWhere((g) => g.id == id).tierCount;
    expect(tiers(GameLevels.sameDifferent), GroveTier.values.length);
    expect(tiers(GameLevels.brightDark), BrightDarkTier.values.length);
    for (final id in [GameLevels.sameDifferent, GameLevels.brightDark]) {
      expect(GameLevels.ceilingOf(id), tiers(id) - 1);
    }
  });
}
