import 'package:ear_trainer/games/bright_dark/models/bright_dark_layout.dart';
import 'package:ear_trainer/games/bright_dark/widgets/garden_creature.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const devices = {
    'iPhone SE': Size(667, 375),
    'iPhone 14': Size(844, 390),
    'iPhone 17': Size(874, 402),
    'Pro Max': Size(932, 430),
    'iPad': Size(1180, 820),
  };

  for (final MapEntry(key: name, value: size) in devices.entries) {
    test('$name: every creature is whole on screen, in its own garden '
        '(Cooper, 2026-12-04: the branches and rocks sit near the edges an '
        'SE crops)', () {
      final l = BrightDarkLayout(size);
      for (final MapEntry(key: n, value: sheet) in CreatureSheet.all.entries) {
        final r = l.creatureRect(n, sheet.aspect, belowFeet: sheet.belowFeet);
        expect(r.left, greaterThanOrEqualTo(0), reason: n);
        expect(r.right, lessThanOrEqualTo(size.width + 0.001), reason: n);
        final dark = BrightDarkLayout.darkCreatures.contains(n);
        expect(
          dark ? r.right <= l.portalLeft : r.left >= l.portalRight,
          isTrue,
          reason: '$n stays out of the portal',
        );
      }
    });
  }

  test('the bellflower hangs: its stem top is on the twig at fy 0.266', () {
    final l = BrightDarkLayout(const Size(844, 390));
    final sheet = CreatureSheet.all['bellflower_bloom']!;
    final r = l.creatureRect(
      'bellflower_bloom',
      sheet.aspect,
      belowFeet: sheet.belowFeet,
    );
    final stemTop = r.top + r.height * 140 / CreatureSheet.height;
    expect(stemTop, closeTo(l.at(0, 0.266).dy, 1.0));
  });
}
