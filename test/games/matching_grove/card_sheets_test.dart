import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ear_trainer/games/matching_grove/models/card_sheets.dart';
import 'package:ear_trainer/games/matching_grove/models/grove_round.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Grove's cards are cut where the manifest says, and each card's box is
/// re-measured from its PNG (alpha > 8 within its half). The cuts' own
/// opaque-art check is `instrument_sheets_test.dart`'s, for every manifest
/// sheet.
void main() {
  final manifest =
      jsonDecode(
            File(
              'assets/images/characters/instruments/SLICE_POINTS.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;

  test('every instrument the Grove can deal has a card sheet', () {
    for (final i in GroveGenerator.cardInstruments) {
      expect(cardSheets, contains(i.name));
    }
  });

  for (final MapEntry(key: name, value: sheet) in cardSheets.entries) {
    test('$name: cut where the manifest says; each box re-measures', () async {
      final file = sheet.asset.split('/').last;
      expect([sheet.cut], manifest[file]['slices']);
      final codec = await ui.instantiateImageCodec(
        Uint8List.fromList(File(sheet.asset).readAsBytesSync()),
      );
      final image = (await codec.getNextFrame()).image;
      final px = (await image.toByteData())!;
      int alpha(int x, int y) => px.getUint8((y * image.width + x) * 4 + 3);
      expect(image.width, sheet.width);
      expect(image.height, sheet.height);
      for (final (i, (x0, x1)) in [
        (0, sheet.cut),
        (sheet.cut, sheet.width),
      ].indexed) {
        var l = x1, r = x0, t = sheet.height, b = 0;
        for (var y = 0; y < sheet.height; y++) {
          for (var x = x0; x < x1; x++) {
            if (alpha(x, y) > 8) {
              if (x < l) l = x;
              if (x >= r) r = x + 1;
              if (y < t) t = y;
              if (y >= b) b = y + 1;
            }
          }
        }
        expect(sheet.cards[i], (l, t, r - l, b - t), reason: 'card $i');
      }
    });
  }
}
