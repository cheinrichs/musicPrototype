import 'package:ear_trainer/app/art_registry.dart';
import 'package:ear_trainer/app/state/profile_state.dart';
import 'package:ear_trainer/games/game_library.dart';
import 'package:ear_trainer/journey/journey_state.dart';
import 'package:ear_trainer/models/profile.dart';
import 'package:ear_trainer/ui/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Games library: one screen, gated by profile (Cooper, 2026-11).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(ProfileState, JourneyState)> mount(
    WidgetTester tester, {
    required bool adult,
  }) async {
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final profiles = ProfileState();
    final journey = JourneyState();
    late Profile profile;
    await tester.runAsync(() async {
      profile = await profiles.addProfile('Kid', isDev: adult);
    });
    profiles.selectProfile(profile);
    journey.useProfile(profile.id);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: profiles),
          ChangeNotifierProvider.value(value: journey),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    return (profiles, journey);
  }

  Finder tile(String id) => find.byKey(ValueKey('game-$id'));

  testWidgets('the adult profile sees every REBUILT game, as the dev door; '
      'no old prototype gets a placeholder tile (Cooper, 2026-12-04)', (
    tester,
  ) async {
    await mount(tester, adult: true);
    for (final id in GameLibrary.rebuilt) {
      expect(tile(id), findsOneWidget, reason: id);
      expect(Art.has('game.$id'), isTrue, reason: '$id has painted art');
    }
    for (final id in [
      'scale_direction',
      'match_note',
      'interval_id',
      'timbre_id',
      'rhythm_id',
      'pitch_name',
    ]) {
      expect(tile(id), findsNothing, reason: id);
    }
    // ONE tile per skill, named for the skill (2026-12-01): the Matching
    // Grove is where Same or Different is played, never a tile of its own.
    expect(tile('matching_grove'), findsNothing);
    expect(find.text('Matching Grove'), findsNothing);
    expect(find.text('Same or Different'), findsOneWidget);
  });

  testWidgets("Bright & Dark's tile shows Cooper's card art, not an icon", (
    tester,
  ) async {
    await mount(tester, adult: true);
    expect(Art.has('game.bright_dark'), isTrue);
    expect(
      find.descendant(of: tile('bright_dark'), matching: find.byType(ArtImage)),
      findsOneWidget,
    );
  });

  testWidgets("a child sees High vs Low only; locked games are HIDDEN, not "
      "shown locked; a game met in the Journey joins", (tester) async {
    final (_, journey) = await mount(tester, adult: false);
    expect(tile('high_low'), findsOneWidget);
    expect(tile('loud_quiet'), findsNothing);
    expect(tile('same_different'), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsNothing);

    journey.meet('loud_quiet');
    await tester.pump();
    expect(tile('loud_quiet'), findsOneWidget);
    // The new tile's entrance animation.
    await tester.pump(const Duration(seconds: 2));
  });

  test("the library's gate never reaches the Journey's pool: a stone still "
      'mixes both built games for a child who has met neither', () {
    final journey = JourneyState();
    expect(
      GameLibrary.available(
        'loud_quiet',
        gated: true,
        metInJourney: journey.gamesMet,
      ),
      isFalse,
    );
    expect(JourneyState.games, containsAll(['high_low', 'loud_quiet']));
    final plan = JourneyState.plan(0, 4);
    expect(plan.map((p) => p.gameId).toSet(), {'high_low', 'loud_quiet'});
  });

  test('the unlock condition is swappable', () {
    final original = GameLibrary.unlock;
    addTearDown(() => GameLibrary.unlock = original);
    GameLibrary.unlock = (_, _) => true;
    expect(
      GameLibrary.available('bright_dark', gated: true, metInJourney: const {}),
      isTrue,
    );
  });
}
