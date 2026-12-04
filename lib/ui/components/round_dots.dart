import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// How far through a round set (or a stone) the child is, as a row of dots
/// at the bottom of the screen (card 223, replacing the top-row bar).
///
/// A bar at 0% says nothing; a row of hollow dots states the DENOMINATOR
/// before the child has done anything: "this many, you are on the first".
/// That count is what keeps a child in the set (Cooper's children quit
/// part-way once the bar showed nothing).
///
/// - **Filled = played, hollow = not yet.** Fill versus hollow is the
///   signal; colour is second. No current-dot pulse: nothing idles.
/// - **Quiet, and not a control.** No plate, no shadow, no tap target —
///   peripheral information for a glancing adult, a count for the child.
///   They are not interactive (card 225, swipe pagination, is on hold).
/// - **The count is the real set length** (3, 4 or 5 by agency, or a
///   stone's total), never a hardcoded five.
class RoundDots extends StatelessWidget {
  final int filled;
  final int total;

  const RoundDots({super.key, required this.filled, required this.total});

  /// A dot's diameter and the gap between dots.
  static const double dotSize = 12;
  static const double gap = 9;

  /// Up from the bottom safe-area edge (the home indicator) to the dots.
  static const double bottomGap = 8;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Row(
        key: const ValueKey('round-dots'),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < total; i++)
            Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : gap),
              child: _Dot(filled: i < filled, key: ValueKey('round-dot-$i')),
            ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final bool filled;
  const _Dot({super.key, required this.filled});

  @override
  Widget build(BuildContext context) {
    // A thin dark edge outside the ring keeps a hollow dot legible on pale
    // grass and dark roots alike.
    return AnimatedContainer(
      duration: AppAnimations.dotFill,
      width: RoundDots.dotSize,
      height: RoundDots.dotSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? AppColors.gold : const Color(0x33000000),
        border: Border.all(
          color: filled ? AppColors.goldDeep : AppColors.ivory,
          width: 2,
        ),
        boxShadow: const [BoxShadow(color: Color(0x66000000), spreadRadius: 1)],
      ),
    );
  }
}
