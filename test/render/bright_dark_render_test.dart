// Renders Bright & Dark at real phone sizes, every stage, so a session
// that cannot drive the simulator can judge the layout.
//
// Off by default (it writes files). Run it with:
//
//   flutter test test/render/bright_dark_render_test.dart --dart-define=RENDER_DIR=/some/dir
//
// Text renders in the test font (solid boxes).
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/games/bright_dark/audio/bright_dark_audio.dart';
import 'package:ear_trainer/games/bright_dark/models/bright_dark_round.dart';
import 'package:ear_trainer/games/bright_dark/screens/bright_dark_screen.dart';
import 'package:ear_trainer/games/bright_dark/state/bright_dark_game_state.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _outDir = String.fromEnvironment('RENDER_DIR');

class _Silent implements BrightDarkAudio {
  @override
  Future<(BrightDarkSound, BrightDarkSound)> preparePair(
    BrightDarkPair p,
  ) async => (
    BrightDarkSound(p.bright, const Duration(milliseconds: 1400)),
    BrightDarkSound(p.dark, const Duration(milliseconds: 1400)),
  );
  @override
  Future<void> play(BrightDarkSound s) => Future<void>.delayed(s.length);
  @override
  void stop() {}
  @override
  void release(BrightDarkSound s) {}
  @override
  Future<void> playSfx(SfxType sfx) async {}
  @override
  Future<void> speak(SpokenLine line) async {}
  @override
  void stopSpeaking() {}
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

int _slotOf(BrightDarkGameState g, ChordQuality q, [int nth = 0]) {
  final slots = g.currentRound!.slots;
  return [
    for (var i = 0; i < slots.length; i++)
      if (slots[i].quality == q) i,
  ][nth];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // stage, rounds in the set (Decide's last third has three pairs), the
  // round to show, the action, then the wait.
  final scenes =
      <String, (AgencyStage, int, void Function(BrightDarkGameState), int)>{
        'observe_playing': (AgencyStage.observe, 1, (g) {}, 0),
        'observe_landed': (
          AgencyStage.observe,
          1,
          (g) {
            g.tapInstrument(0);
            g.tapInstrument(1);
            g.tapArrow();
          },
          4000,
        ),
        'explore_awake': (AgencyStage.explore, 1, (g) {}, 0),
        'explore_answered': (
          AgencyStage.explore,
          1,
          (g) {
            g.popBubble(_slotOf(g, g.asked!));
          },
          1400,
        ),
        'decide_one_pair': (AgencyStage.decide, 1, (g) {}, 0),
        'decide_three_pairs': (AgencyStage.decide, 3, (g) {}, 0),
        'decide_three_sorting': (
          AgencyStage.decide,
          3,
          (g) {
            for (final q in ChordQuality.values) {
              for (var n = 0; n < 3; n++) {
                if (n == 2 && q == ChordQuality.dark) break;
                g.dropInGarden(_slotOf(g, q, n), q, g.freeIn(q).first);
              }
            }
          },
          1200,
        ),
      };

  for (final MapEntry(key: phone, value: (size, insets)) in _phones.entries) {
    for (final MapEntry(key: name, value: (stage, pairsRound, act, after))
        in scenes.entries) {
      testWidgets('${phone}_bd_$name', skip: _outDir.isEmpty, (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        tester.view.padding = FakeViewPadding(
          left: insets.left * 2,
          right: insets.right * 2,
        );
        addTearDown(tester.view.reset);
        final game = BrightDarkGameState(
          audio: _Silent(),
          random: Random(5),
          agencyStage: stage,
          totalPrompts: 3,
        );
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: BrightDarkScreen(gameState: game),
            ),
          ),
        );
        // Skip forward to the round with [pairsRound] pairs.
        for (var r = 1; r < pairsRound; r++) {
          await _frames(tester, 200);
          game.escape();
        }
        await _frames(tester, name.endsWith('playing') ? 900 : 9000);
        act(game);
        await _frames(tester, after + 32);
        await tester.runAsync(() async {
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e);
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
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
        File('$_outDir/${phone}_bd_$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
        game.dispose();
      });
    }
  }
}
