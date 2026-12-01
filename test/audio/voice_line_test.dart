import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ear_trainer/audio/shared_voice_line.dart';
import 'package:ear_trainer/audio/spoken_line.dart';
import 'package:ear_trainer/audio/voice_line.dart';

void main() {
  group('VoiceLine', () {
    test('every value resolves to exactly one speaker via isPiper — a '
        'switch with no default, so an enum addition that forgets to '
        'assign a speaker fails to compile rather than silently '
        'defaulting to one character', () {
      for (final line in VoiceLine.values) {
        // A read is the assertion here: isPiper is a non-nullable bool
        // computed by an exhaustive switch, so this line alone would fail
        // to compile if any value were left unmapped.
        expect(line.isPiper, isA<bool>());
      }
    });

    test('every value resolves to a real, committed mp3 — guards against '
        'a typo in the enum name vs. the file build_voice_lines.py wrote '
        '(the two are independent strings; nothing else catches a '
        'mismatch until the line silently no-ops on a real device)', () {
      for (final line in VoiceLine.values) {
        final file = File(line.assetPath);
        expect(
          file.existsSync(),
          isTrue,
          reason: '${line.assetPath} does not exist on disk',
        );
      }
    });

    test('assetPath is named after the enum value directly, in '
        'assets/audio/voice/', () {
      expect(
        VoiceLine.hlClefPutHighOnTop.assetPath,
        'assets/audio/voice/hlClefPutHighOnTop.mp3',
      );
    });
  });
  group('the 2026-11 batch (tool/voice_batches/2026-11.json)', () {
    final manifest =
        jsonDecode(File('tool/voice_batches/2026-11.json').readAsStringSync())
            as Map<String, dynamic>;
    final lines = (manifest['lines'] as List).cast<Map<String, dynamic>>();
    final keys = [for (final l in lines) l['key'] as String];

    test('42 lines, each key once, each with its mp3 and the line it says', () {
      expect(lines, hasLength(42));
      expect(keys.toSet(), hasLength(keys.length));
      for (final l in lines) {
        expect(
          File('assets/audio/voice/${l['key']}.mp3').existsSync(),
          isTrue,
          reason: '${l['key']} has no mp3',
        );
        expect(l['source'], isNotEmpty);
        expect(l['text'], isNotEmpty);
      }
    });

    test('the two misspelled duplicates are excluded, not imported a second '
        'time under another key', () {
      final excluded = (manifest['excluded'] as Map).keys;
      expect(excluded, hasLength(2));
      for (final name in excluded) {
        expect(name, contains('[enthusiam]'));
        expect(lines.where((l) => l['source'] == name), isEmpty);
      }
      expect(
        lines.where((l) => (l['source'] as String).contains('[enthusiam]')),
        isEmpty,
      );
    });

    test('EVERY WIRED LINE IS FROM THIS BATCH: no older take is still a '
        'line the games can play', () {
      for (final v in <SpokenLine>[
        ...VoiceLine.values,
        ...SharedVoiceLine.values,
      ]) {
        expect(keys, contains(v.assetName), reason: v.assetName);
      }
    });

    test('wired: all 42 but the two lines struck through in the Doc and the '
        'four celebrations (no set-end moment fits them yet)', () {
      final wired = {
        for (final v in <SpokenLine>[
          ...VoiceLine.values,
          ...SharedVoiceLine.values,
        ])
          v.assetName,
      };
      expect(keys.where((k) => !wired.contains(k)).toSet(), {
        'hlClefPopHigh',
        'hlPiperPopLow',
        'clefBrilliant',
        'clefBrilliantAgain',
        'piperGoodEar',
        'piperGoodEarAgain',
      });
      expect(wired, hasLength(36));
    });

    test('THE SPEAKER IS WHO RECORDED IT: every line\'s isPiper matches its '
        'delivered file', () {
      final source = {for (final l in lines) l['key']: l['source'] as String};
      for (final v in <SpokenLine>[
        ...VoiceLine.values,
        ...SharedVoiceLine.values,
      ]) {
        final file = source[v.assetName]!.split('/').last;
        expect(file.startsWith('Piper_'), v.isPiper, reason: v.assetName);
        expect(file.startsWith('Clef_'), !v.isPiper, reason: v.assetName);
      }
    });

    test('CLEF NEVER ASKS FOR PIPER\'S POLE, NOR PIPER FOR CLEF\'S: a line '
        'naming one pole is its owner\'s; only the openings, sign-offs and '
        'the ordering line name both, by design', () {
      final text = {for (final l in lines) l['key']: l['text'] as String};
      for (final v in VoiceLine.values) {
        final t = text[v.name]!.toLowerCase();
        final clefPole = RegExp(r'\b(high|highest|loud)\b').hasMatch(t);
        final piperPole = RegExp(r'\b(low|lowest|quiet)\b').hasMatch(t);
        if (clefPole && piperPole) {
          expect(
            v.name,
            matches(RegExp(r'TapBoth|YouDidIt|Order')),
            reason: '${v.name} names both poles',
          );
        } else if (clefPole) {
          expect(v.isPiper, isFalse, reason: '${v.name}: "$t"');
        } else if (piperPole) {
          expect(v.isPiper, isTrue, reason: '${v.name}: "$t"');
        }
      }
    });

    test('the lines with no pole word have both takes (rule 12)', () {
      for (final speaker in [true, false]) {
        expect(SharedVoiceLine.hmm(piper: speaker).isPiper, speaker);
        expect(SharedVoiceLine.stall(piper: speaker).isPiper, speaker);
      }
    });

    test('every voice mp3 has a mouth envelope', () {
      final env =
          (jsonDecode(
                    File(
                      'assets/audio/voice/envelopes.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, dynamic>)['lines']
              as Map<String, dynamic>;
      for (final k in keys) {
        expect(env.containsKey(k), isTrue, reason: '$k has no envelope');
      }
    });
  });
}
