import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../app/art_registry.dart';

/// One of Cooper's five-frame creature sheets for Bright & Dark: frame 0 at
/// rest, frames 1–4 its reaction. Cut at the manifest's points (the
/// Dispatch art folder's SLICE_POINTS.json, 2026-11-21) — NEVER at even
/// fifths: four of the six sheets are not safe to cut evenly.
class CreatureSheet {
  final String name;
  final List<int> cuts;

  /// The row (of [height]) where the creature's feet are AT REST, in frame
  /// 0. The sheets leave room below for the reaction frames, up to a
  /// quarter of the frame, so standing the frame's bottom on a surface left
  /// the turtle, bird, rabbit and owl floating above it (Cooper on device,
  /// 2026-12-04). Measured as frame 0's lowest solid row.
  final int restFoot;
  static const width = 2172, height = 724;

  const CreatureSheet(this.name, this.cuts, {this.restFoot = height});

  /// How far below the feet the frame's bottom hangs, as a share of its
  /// height.
  double get belowFeet => 1 - restFoot / height;

  String get asset => 'assets/images/bright_dark/${name}_x5.png';

  /// Frame [i]'s column, (left, width).
  (int, int) frame(int i) {
    final left = i == 0 ? 0 : cuts[i - 1];
    final right = i == 4 ? width : cuts[i];
    return (left, right - left);
  }

  /// The widest frame's aspect: every frame is drawn in a box this shape,
  /// standing on its bottom, so none is squeezed.
  double get aspect {
    var widest = 0;
    for (var i = 0; i < 5; i++) {
      final (_, w) = frame(i);
      if (w > widest) widest = w;
    }
    return widest / height;
  }

  static const all = <String, CreatureSheet>{
    // The Dark Garden.
    'owl': CreatureSheet('owl', [439, 869, 1295, 1721], restFoot: 670),
    'turtle': CreatureSheet('turtle', [451, 876, 1287, 1710], restFoot: 519),
    // Baselines drift 19 px across frames: to check in motion (manifest).
    'bellflower_bloom': CreatureSheet('bellflower_bloom', [
      380,
      769,
      1209,
      1664,
    ]),
    // The Bright Garden. The rabbit's frame 4 sits 33 px high: the hop,
    // drawn in. Do not correct it.
    'rabbit': CreatureSheet('rabbit', [446, 871, 1306, 1734], restFoot: 623),
    'bluebird': CreatureSheet('bluebird', [
      447,
      849,
      1289,
      1770,
    ], restFoot: 528),
    // Its stem's foot is row 581 in every frame (the tulip floated above
    // the grass when the frame's bottom stood on it).
    'flower_bloom': CreatureSheet('flower_bloom', [
      440,
      859,
      1280,
      1704,
    ], restFoot: 581),
  };
}

/// A creature at rest, playing its reaction each time [reactions] goes up —
/// when an instrument lands in its garden. Both gardens' creatures answer
/// the same way, so neither side is the livelier one (card 232, conflict 2).
class GardenCreature extends StatefulWidget {
  final CreatureSheet sheet;
  final int reactions;

  const GardenCreature({
    super.key,
    required this.sheet,
    required this.reactions,
  });

  /// Each reaction frame's time on screen.
  static const frameTime = Duration(milliseconds: 140);

  @override
  State<GardenCreature> createState() => _GardenCreatureState();
}

class _GardenCreatureState extends State<GardenCreature> {
  int _frame = 0;
  Timer? _timer;

  @override
  void didUpdateWidget(GardenCreature old) {
    super.didUpdateWidget(old);
    if (widget.reactions > old.reactions) _play();
  }

  void _play() {
    _timer?.cancel();
    var step = 1;
    setState(() => _frame = 1);
    _timer = Timer.periodic(GardenCreature.frameTime, (t) {
      step++;
      // 1, 2, 3, 4, a beat on 4, then rest.
      if (step > 5) {
        t.cancel();
        if (mounted) setState(() => _frame = 0);
        return;
      }
      if (mounted) setState(() => _frame = step.clamp(1, 4));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sheet;
    final (left, w) = s.frame(_frame);
    return Align(
      alignment: Alignment.bottomCenter,
      child: AspectRatio(
        aspectRatio: w / CreatureSheet.height,
        child: ImageRegion(
          art: ArtRef(
            s.asset,
            image: const Size(
              CreatureSheet.width * 1.0,
              CreatureSheet.height * 1.0,
            ),
            region: Rect.fromLTWH(
              left.toDouble(),
              0,
              w.toDouble(),
              CreatureSheet.height.toDouble(),
            ),
          ),
        ),
      ),
    );
  }
}
