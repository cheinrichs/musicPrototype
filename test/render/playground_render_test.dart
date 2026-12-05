// Renders the Sound Playground landing and Concert Grove at real device
// sizes, for a session that cannot drive the simulator.
//
// Off by default (it writes files). Run it with:
//
//   flutter test test/render/playground_render_test.dart --dart-define=RENDER_DIR=/some/dir
//
// Text renders in the test font (solid boxes).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ear_trainer/journey/journey_state.dart';
import 'package:ear_trainer/playground/concert_grove_screen.dart';
import 'package:ear_trainer/playground/playground_screen.dart';
import 'package:ear_trainer/playground/song_catalogue.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../playground/fake_stem_engine.dart';

const _outDir = String.fromEnvironment('RENDER_DIR');

const _devices = {
  'se': Size(667, 375),
  'iphone14': Size(844, 390),
  'ipad': Size(1180, 820),
};

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  final bytes = await tester.runAsync(() async {
    final render =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  File('$_outDir/$name.png').writeAsBytesSync(bytes!);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final MapEntry(key: device, value: size) in _devices.entries) {
    testWidgets('landing $device', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: JourneyState(),
          child: MaterialApp(
            home: RepaintBoundary(
              key: key,
              child: const Scaffold(body: PlaygroundScreen()),
            ),
          ),
        ),
      );
      await _capture(tester, key, 'playground_landing_$device');
    }, skip: _outDir.isEmpty);

    testWidgets('concert grove $device', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      final engine = FakeStemEngine();
      final twinkle = songById('twinkle');
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: Scaffold(
              body: ConcertGroveScreen(
                songs: [twinkle, songById('ode_to_joy')],
                initial: twinkle,
                engineFactory: () => engine,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('play-pause')));
      await tester.tap(find.byKey(const Key('stage-flute')));
      await _capture(tester, key, 'concert_grove_$device');
      await tester.tap(find.byKey(const Key('next-song')));
      await _capture(tester, key, 'concert_grove_five_$device');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    }, skip: _outDir.isEmpty);
  }
}
