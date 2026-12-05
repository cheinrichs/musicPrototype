import 'package:ear_trainer/journey/journey_state.dart';
import 'package:ear_trainer/playground/concert_grove_screen.dart';
import 'package:ear_trainer/playground/playground_screen.dart';
import 'package:ear_trainer/playground/song_catalogue.dart';
import 'package:ear_trainer/ui/screens/instrument_garden_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_stem_engine.dart';

/// The Sound Playground's landing and Concert Grove (Trello card 237).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void landscape(WidgetTester tester) {
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('the landing shows the Garden and every song; locked songs '
      'carry a padlock and hide their title', (tester) async {
    landscape(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: JourneyState(),
        child: const MaterialApp(home: Scaffold(body: PlaygroundScreen())),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('garden-tile')), findsOneWidget);
    expect(find.text('Twinkle, Twinkle, Little Star'), findsOneWidget);
    expect(find.text('Ode to Joy'), findsNothing);
    final locked = songCatalogue.where((s) => !s.openByDefault).length;
    expect(find.byIcon(Icons.lock_rounded), findsNWidgets(locked));
  });

  testWidgets('the Garden tile opens the Instrument Garden, and its back '
      'button returns', (tester) async {
    landscape(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: JourneyState(),
        child: const MaterialApp(home: Scaffold(body: PlaygroundScreen())),
      ),
    );
    await tester.tap(find.byKey(const Key('garden-tile')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(InstrumentGardenScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(InstrumentGardenScreen), findsNothing);
  });

  testWidgets('Concert Grove: one instrument per part; a tap turns it off '
      'and on; play and pause', (tester) async {
    landscape(tester);
    final engine = FakeStemEngine();
    final twinkle = songById('twinkle');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConcertGroveScreen(
            songs: [twinkle],
            initial: twinkle,
            engineFactory: () => engine,
          ),
        ),
      ),
    );
    await tester.pump();
    for (final p in twinkle.parts) {
      expect(find.byKey(Key('stage-${p.stem}')), findsOneWidget);
    }
    // One song: no arrows.
    expect(find.byKey(const Key('next-song')), findsNothing);
    await tester.tap(find.byKey(const Key('play-pause')));
    await tester.pump();
    expect(engine.playingNow, isTrue);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    await tester.tap(find.byKey(const Key('stage-flute')));
    await tester.pump();
    expect(engine.volumes, [1, 0, 1]);
    expect(find.byIcon(Icons.music_off_rounded), findsOneWidget);
    await tester.tap(find.byKey(const Key('play-pause')));
    await tester.pump();
    expect(engine.paused, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  test('every song fits the stage: a spot per part, none twice', () {
    for (final s in songCatalogue) {
      final spots = spotsFor(s.parts.length);
      expect(spots.length, s.parts.length, reason: s.id);
      expect(spots.toSet().length, spots.length, reason: s.id);
    }
  });
}
