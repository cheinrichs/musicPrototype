import 'dart:io';

import 'package:ear_trainer/games/matching_grove/audio/grove_voice_line.dart';
import 'package:flutter_test/flutter_test.dart';

/// Only what is recorded speaks (STANDING_RULES).
void main() {
  test('RECORDED IS EXACTLY THE TAKES ON DISK: a line speaks once its file '
      'is there and it is listed, never before', () {
    for (final line in GroveVoiceLine.values) {
      expect(
        File(line.assetPath).existsSync(),
        GroveVoiceLine.recorded.contains(line),
        reason: '${line.name}: file and list must agree',
      );
    }
  });

  test('every line has both characters\' takes (rule 12)', () {
    final piper = GroveVoiceLine.values.where((l) => l.isPiper).length;
    expect(piper * 2, GroveVoiceLine.values.length);
    for (final l in GroveVoiceLine.values) {
      final twin = l.isPiper
          ? l.name.replaceFirst('grovePiper', 'groveClef')
          : l.name.replaceFirst('groveClef', 'grovePiper');
      expect(GroveVoiceLine.values.map((v) => v.name), contains(twin));
    }
  });
}
