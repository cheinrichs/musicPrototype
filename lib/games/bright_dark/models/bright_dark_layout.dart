import 'dart:math' as math;
import 'package:flutter/painting.dart';

import '../../high_low/models/scene_layout.dart';
import 'bright_dark_round.dart';

/// A place in Cooper's two-gardens painting, as fractions of the image
/// (0,0 top-left), so it stays on the painted thing however the image is
/// fitted. Measured by eye from bg_two_gardens (2026-12-04) — ⚠️ starting
/// values, to nudge on a device.
class GardenSpot {
  final double fx, fy;

  /// The painted surface's width, as a fraction of the image's.
  final double fw;
  const GardenSpot(this.fx, this.fy, this.fw);
}

/// Bright & Dark's scene (card 232): the Dark Garden on the LEFT, the
/// Bright Garden on the RIGHT, ALWAYS (the sides never swap; card 232,
/// conflict 5), and the neutral portal between them where the instruments
/// float, two columns by three rows.
class BrightDarkLayout {
  BrightDarkLayout(this.screen, {this.insets = EdgeInsets.zero});

  final Size screen;
  final EdgeInsets insets;

  static const background = 'assets/images/bright_dark/bg_two_gardens.jpg';
  static const imageSize = Size(3000, 1378);

  /// The portal's inner edges, inside the painted glow.
  static const portalLeftF = 0.372;
  static const portalRightF = 0.628;

  /// The three lily pads, back to front.
  static const darkSpots = [
    GardenSpot(0.245, 0.537, 0.090),
    GardenSpot(0.198, 0.607, 0.093),
    GardenSpot(0.274, 0.692, 0.113),
  ];

  /// The three stumps, back to front.
  static const brightSpots = [
    GardenSpot(0.779, 0.479, 0.106),
    GardenSpot(0.866, 0.568, 0.119),
    GardenSpot(0.761, 0.653, 0.155),
  ];

  /// Where each garden's creatures stand (their feet), and how tall.
  static const creatures = <String, GardenSpot>{
    // Each on a painted surface it could stand or perch on (Cooper on
    // device, 2026-12-04: the owl, turtle, bunny and bird were all off),
    // inside fx 0.09–0.91, what an SE's narrower screen keeps of the
    // painting, and clear of the portal (fx 0.35–0.65).
    // The owl on the mossy rock right of the waterfall.
    'owl': GardenSpot(0.318, 0.462, 0.06),
    // The turtle on the big rock at the water's left edge, not the portal.
    'turtle': GardenSpot(0.098, 0.668, 0.07),
    'bellflower_bloom': GardenSpot(0.13, 0.49, 0.06),
    // The bluebird perched on the branch under the top row's Skip.
    'bluebird': GardenSpot(0.845, 0.208, 0.06),
    // The rabbit sitting on the grass in front of the front stump.
    'rabbit': GardenSpot(0.700, 0.880, 0.09),
    'flower_bloom': GardenSpot(0.670, 0.56, 0.07),
  };

  static const darkCreatures = ['owl', 'turtle', 'bellflower_bloom'];
  static const brightCreatures = ['bluebird', 'rabbit', 'flower_bloom'];

  /// The painting, scaled to COVER the screen and centred.
  Rect get imageRect {
    final scale = math.max(
      screen.width / imageSize.width,
      screen.height / imageSize.height,
    );
    final w = imageSize.width * scale, h = imageSize.height * scale;
    return Rect.fromLTWH((screen.width - w) / 2, (screen.height - h) / 2, w, h);
  }

  Offset at(double fx, double fy) {
    final r = imageRect;
    return Offset(r.left + fx * r.width, r.top + fy * r.height);
  }

  double get portalLeft => at(portalLeftF, 0).dx;
  double get portalRight => at(portalRightF, 0).dx;

  /// The garden a point is in — the WHOLE garden is the drop zone (card
  /// 232, decided 2026-11-20) — or null in the neutral portal.
  ChordQuality? gardenAt(Offset p) {
    if (p.dx < portalLeft) return ChordQuality.dark;
    if (p.dx > portalRight) return ChordQuality.bright;
    return null;
  }

  // ---- the portal ----

  double get _top => insets.top + SceneLayout.topBarClearance;
  double get _bottom => screen.height - math.max(insets.bottom, 12);
  double get _rowHeight => (_bottom - _top) / 3;
  double get _colWidth => (portalRight - portalLeft) / 2;

  /// One instrument's box in the portal.
  double get instrumentSize =>
      math.min(_colWidth * 0.9, _rowHeight * 0.86).clamp(44.0, 140.0);

  /// Where slot [i] sits (column i % 2, row i ~/ 2). With fewer than six,
  /// the rows used are centred, so two instruments sit mid-portal.
  Offset slotCentre(int i, int count) {
    final rows = (count + 1) ~/ 2;
    final firstRow = (3 - rows) / 2;
    final row = firstRow + i ~/ 2;
    final x = portalLeft + _colWidth * (i % 2 + 0.5);
    final y = _top + _rowHeight * (row + 0.5);
    return Offset(x, y);
  }

  Rect slotRect(int i, int count) => Rect.fromCenter(
    center: slotCentre(i, count),
    width: instrumentSize,
    height: instrumentSize,
  );

  // ---- the destinations ----

  List<GardenSpot> spotsOf(ChordQuality garden) =>
      garden == ChordQuality.bright ? brightSpots : darkSpots;

  /// The surface centre of destination [index] in [garden].
  Offset destination(ChordQuality garden, int index) {
    final s = spotsOf(garden)[index];
    return at(s.fx, s.fy);
  }

  double destinationWidth(ChordQuality garden, int index) =>
      spotsOf(garden)[index].fw * imageRect.width;

  /// An instrument placed on destination [index]: its box, standing on the
  /// surface, sized to the surface so the back ones read as further away.
  Rect placedRect(ChordQuality garden, int index) {
    final size = destinationWidth(garden, index) * 0.62;
    final c = destination(garden, index);
    return Rect.fromLTWH(c.dx - size / 2, c.dy - size * 0.95, size, size);
  }

  /// Of [free] destinations in [garden], the one nearest [p] — where a
  /// release anywhere in the garden snaps to.
  int nearestFree(ChordQuality garden, Offset p, Iterable<int> free) {
    var best = free.first;
    var bestD = double.infinity;
    for (final i in free) {
      final d = (destination(garden, i) - p).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  // ---- the characters and creatures ----

  /// Piper, shoulders up, peeking in at the bottom-left of the Dark Garden
  /// (Cooper, 2026-11-21): drawn at [piperHeight] and cut by the screen's
  /// bottom edge, [piperCrop] of her below it.
  double get piperHeight => screen.height * 0.62;
  static const piperCrop = 0.48;
  double get piperLeft => math.max(insets.left - 8, 0) - piperHeight * 0.08;

  /// Clef, standing in the Bright Garden's bottom-right corner.
  double get clefHeight => screen.height * 0.34;
  Offset get clefFeet => Offset(
    screen.width - math.max(insets.right, 8) - clefHeight * 0.32,
    screen.height - math.max(insets.bottom, 4),
  );

  /// A creature's frame box, its feet on its spot: the frame hangs
  /// [belowFeet] of its height below them, the room its sheet leaves under
  /// the resting pose.
  Rect creatureRect(String name, double frameAspect, {double belowFeet = 0}) {
    final s = creatures[name]!;
    final h = s.fw * imageRect.width * 1.4;
    final w = h * frameAspect;
    final feet = at(s.fx, s.fy);
    return Rect.fromLTWH(feet.dx - w / 2, feet.dy - h * (1 - belowFeet), w, h);
  }
}
