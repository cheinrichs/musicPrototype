import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

import '../widgets/character_art.dart';
import 'scene_layout.dart';

/// Card 222: at Explore and Decide ONLY THE ASKING CHARACTER is on screen,
/// standing in Piper's place at the left — the character present is the
/// question. Piper asks for the low (quiet) one, Clef for the high (loud)
/// one. Observe and ordering keep both.
///
/// Piper's place is Piper's own, unchanged. Clef stands on the same centre
/// line, [clefScale] of the size that place would let her be (no taller
/// than Piper, no wider than Piper at her widest, clear of the top bar),
/// and [clefLift] of the screen up from its bottom, so she reads as a
/// little further back in the scene (Cooper on device, 2026-12-04: "a
/// little smaller and moved up the screen... maybe 75%"). Nothing else on
/// screen moves when they swap (no reflow).
class AskerPlace {
  /// Clef's height in Piper's place.
  final double clefHeight;

  /// Where Clef's feet are: the centre line Piper stands on, at the bottom
  /// of the screen.
  final Offset clefFeet;

  /// How far left either must slide to be fully off the screen.
  final double offLeft;

  const AskerPlace._(this.clefHeight, this.clefFeet, this.offLeft);

  factory AskerPlace({
    required Size screen,
    required EdgeInsets insets,
    required double piperHeight,
    required double piperLeftInset,
    double sceneLift = 0,
  }) {
    final piperFrame = _frameWidth(CharacterArt.piper, piperHeight);
    final piperWidest = widestPose(CharacterArt.piper, piperHeight);
    final centreX = piperLeftInset + piperFrame / 2;
    final feetY = screen.height * (1 - clefLift) - sceneLift;
    const grown = 1 + SceneLayout.maxCharacterGrowth;
    final room = feetY - insets.top - SceneLayout.topBarClearance;
    final height =
        clefScale *
        [
          piperHeight,
          piperWidest / widestPose(CharacterArt.clef, 1),
          room / grown,
        ].reduce(math.min);
    final widest = math.max(piperWidest, widestPose(CharacterArt.clef, height));
    return AskerPlace._(
      height,
      Offset(centreX, feetY),
      centreX + widest * grown,
    );
  }

  /// Clef's size against the largest Piper's place allows, and how far up
  /// the screen her feet sit, as a share of its height.
  static const double clefScale = 0.75;

  ///
  /// 0.02 (was 0.12): Cooper, 2026-12-04, "we just overshot it a bit" —
  /// down by half of her whole rise (0.12 of her own, plus the scene's
  /// 0.08 [sceneLift]), so her feet now sit 0.10 of the screen up in all.
  static const double clefLift = 0.02;

  /// How long the swap takes: the one leaving slides off to the left in the
  /// first half, the one arriving slides in from there in the second, so
  /// they never cross.
  static const Duration swap = Duration(milliseconds: 900);

  static const Curve leaving = Interval(0, 0.5, curve: Curves.easeInCubic);
  static const Curve arriving = Interval(0.5, 1, curve: Curves.easeOutCubic);

  static double _frameWidth(CharacterArt art, double height) =>
      art.frameSize.width * height / art.frameSize.height;

  /// The widest of [art]'s poses at [height].
  static double widestPose(CharacterArt art, double height) {
    final widest = [
      art.frameSize.width,
      art.celebrationSize.width,
      art.thinkingSize.width,
    ].reduce(math.max);
    return widest * height / art.frameSize.height;
  }
}
