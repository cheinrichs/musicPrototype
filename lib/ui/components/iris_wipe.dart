import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The iris (card 218): a cartoon circle that closes on one scene and opens
/// on the next, so a scene change reads as "and now, something else" rather
/// than the app jumping.
///
/// - **The wipe sets the time budget; it never stretches to cover a slow
///   rebuild.** Close and open together are under a second, because a child
///   sees this many times a session. The next scene is mounted while the
///   iris is shut and is simply there when it opens.
/// - **No sound.** A charming noise becomes an obstacle by the fiftieth
///   repetition.
/// - **Input waits while it moves**: a tap can't land on a scene that is
///   leaving or not yet shown.
///
/// Drive it with [closed]: flip it to true to close on [centre] (the
/// screen's centre when null), wait [closeTime], change the scene, flip it
/// back, and it opens.
class IrisWipe extends StatelessWidget {
  final bool closed;
  final Offset? centre;

  const IrisWipe({super.key, required this.closed, this.centre});

  static const Duration closeTime = Duration(milliseconds: 380);
  static const Duration openTime = Duration(milliseconds: 420);

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: closed ? 0 : 1),
      duration: closed ? closeTime : openTime,
      curve: closed ? Curves.easeInCubic : Curves.easeOutCubic,
      builder: (context, open, _) {
        if (open >= 1) return const SizedBox.shrink();
        return AbsorbPointer(
          key: const ValueKey('iris'),
          child: CustomPaint(
            size: Size.infinite,
            painter: _IrisPainter(open, centre),
          ),
        );
      },
    );
  }
}

class _IrisPainter extends CustomPainter {
  /// 1 is fully open, 0 fully shut.
  final double open;
  final Offset? centre;

  _IrisPainter(this.open, this.centre);

  @override
  void paint(Canvas canvas, Size size) {
    final c = centre ?? size.center(Offset.zero);
    // Far enough to clear the farthest corner, so "open" really is open.
    final reach = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((p) => (p - c).distance).reduce(math.max);
    final hole = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: c, radius: reach * open));
    canvas.drawPath(hole, Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(_IrisPainter old) =>
      old.open != open || old.centre != centre;
}
