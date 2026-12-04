// Renders the Matching Grove at real phone sizes, every stage, so a session
// that cannot drive the simulator can judge the layout.
//
// Off by default (it writes files). Run it with:
//
//   flutter test test/render/grove_render_test.dart --dart-define=RENDER_DIR=/some/dir
//
// Text renders in the test font (solid boxes).
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/games/high_low/models/high_low_instrument.dart';
import 'package:ear_trainer/games/matching_grove/audio/grove_audio.dart';
import 'package:ear_trainer/games/matching_grove/screens/grove_screen.dart';
import 'package:ear_trainer/games/matching_grove/state/grove_game_state.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _outDir = String.fromEnvironment('RENDER_DIR');

/// Melodies take their template length and make no sound.
class _SilentGrove implements GroveAudio {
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
  Future<void> speak(SpokenLine line) async {}
  @override
  void stopSpeaking() {}
  @override
  Future<void> playSfx(SfxType sfx) async {}
}

const _phones = {
  'se': (Size(667, 375), EdgeInsets.zero),
  'iphone17': (Size(874, 402), EdgeInsets.symmetric(horizontal: 62)),
};

Future<void> _frames(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // stage, how long in (ms) before the action, the action, then the wait.
  final scenes =
      <String, (AgencyStage, int, void Function(GroveGameState), int)>{
        'observe_left_playing': (AgencyStage.observe, 600, (g) {}, 0),
        'observe_lit': (AgencyStage.observe, 3600, (g) {}, 0),
        'explore_asleep': (AgencyStage.explore, 300, (g) {}, 0),
        'explore_awake': (AgencyStage.explore, 3600, (g) {}, 0),
        'explore_answered': (
          AgencyStage.explore,
          3600,
          (g) => g.popBubble(g.currentRound!.answerStump),
          1100,
        ),
        'decide_start': (AgencyStage.decide, 3600, (g) {}, 0),
        'decide_placed': (
          AgencyStage.decide,
          3600,
          (g) => g.dropCandidate(g.currentRound!.answerCandidate),
          700,
        ),
      };

  for (final MapEntry(key: phone, value: (size, insets)) in _phones.entries) {
    for (final MapEntry(key: name, value: (stage, before, act, after))
        in scenes.entries) {
      testWidgets('${phone}_grove_$name', skip: _outDir.isEmpty, (
        tester,
      ) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        tester.view.padding = FakeViewPadding(
          left: insets.left * 2,
          right: insets.right * 2,
        );
        addTearDown(tester.view.reset);
        final game = GroveGameState(
          audio: _SilentGrove(),
          random: Random(3),
          agencyStage: stage,
        );
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: GroveScreen(gameState: game),
            ),
          ),
        );
        await _frames(tester, before);
        act(game);
        await _frames(tester, after + 32);
        await tester.runAsync(() async {
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e);
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
        final bytes = await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          return (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
        });
        File('$_outDir/${phone}_grove_$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
        game.dispose();
      });
    }
  }
}
