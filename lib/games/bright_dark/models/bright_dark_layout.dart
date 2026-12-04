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
  ///
  /// Placed against Cooper's reference mockup (2026-12-04): "the owl, night
  /// blooming flower, bluebird all belong on branches. the turtle and bunny
  /// on stones. the tulip ... where the bunny is incorrectly right now in
  /// front of the front stump." Measured on bg_two_gardens with a grid.
  /// The branches sit near the painting's edges, which an SE crops, so
  /// [creatureRect] slides a creature in from the screen's edge rather than
  /// cut it off.
  static const creatures = <String, GardenSpot>{
    // On the left tree's low branch, where it thins (its top edge ~0.28).
    'owl': GardenSpot(0.105, 0.283, 0.055),
    // HANGS from the twig at the branch's tip: its stem top (row 140 of
    // 724 in every frame) at (0.143, 0.266). Feet = stem top + the frame's
    // height below row 140: 0.266 + 0.05 × 1.4 × (3000/1378) × (584/724).
    // Change fw and this fy must be worked out again.
    'bellflower_bloom': GardenSpot(0.143, 0.389, 0.05),
    // On the big mossy rock at the water's left edge (its top ~0.65).
    'turtle': GardenSpot(0.105, 0.66, 0.07),
    // On the right tree's branch (its top ~0.19), between the caption
    // plate's right end and the Skip.
    'bluebird': GardenSpot(0.88, 0.195, 0.05),
    // On the grey rock right of the stumps (its top ~0.45).
    'rabbit': GardenSpot(0.882, 0.455, 0.075),
    // In the grass in front of the front stump, the bunny's old place.
    'flower_bloom': GardenSpot(0.69, 0.83, 0.08),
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
    final r = Rect.fromLTWH(
      feet.dx - w / 2,
      feet.dy - h * (1 - belowFeet),
      w,
      h,
    );
    // Slid in from an edge the screen crops (the SE keeps only fx
    // 0.09–0.91 of the painting), never cut off by it.
    if (r.left < 0) return r.translate(-r.left, 0);
    if (r.right > screen.width) return r.translate(screen.width - r.right, 0);
    return r;
  }
}
