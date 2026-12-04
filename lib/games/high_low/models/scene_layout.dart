import 'dart:math' as math;

import 'package:flutter/painting.dart';
import '../widgets/character_art.dart';
import 'high_low_instrument.dart';

/// Where everything in the High/Low scene sits, as pure geometry so the rules
/// that keep going wrong on a real device can be tested at real screen sizes
/// (including a notched phone's side insets).
///
/// **The composition (Trello card 187, decided with Cooper 2026-10-04/05):**
/// Piper on the ground at the left edge, the instruments through the middle,
/// and the tree with Clef on the right:
///
/// - the **tree** (`PitchTree_v2.png`) stands at **full screen height, pushed
///   right so a quarter of its width hangs off the right edge**. Smaller does
///   not work, and that was tested at 55%, 65%, 80% and full height: the
///   platforms are about a tenth of the image's width, so at any size where
///   the canopy stays clear of the meadow they are too small to aim an
///   instrument at. What the crop removes is only trunk and a hollow;
/// - **Clef sits on the middle platform with two instruments, on the branch
///   with three** (Trello cards 188, 214) — see [clefOnBranch];
/// - **Piper stands at the left edge, on the ground, at foreground scale**
///   (she used to stand right of the tree; the crop removed that ground);
/// - the **instruments stand on stumps between them**, set back in space —
///   higher up the screen and smaller — on the same floor as the tree's base.
///
/// The high/low reading survives the move: Clef is up the tree, Piper is on
/// the ground.
///
/// **The drop target is a slot on the tree, not a character** (2026-09-27).
/// Dragging to a slot near the top of the tree means *high* because it is
/// physically up there — the action becomes the concept. The high slot is
/// the top platform, the low slot the bottom one — see
/// [slotPlatformFor] and `HighLowScreen._buildTreeSlot`.
///
/// **The tree's platforms are receptacles only where something can be
/// placed.** An empty slot on a screen where nothing can be placed is a false
/// affordance a small child will spend real time failing at, so this class
/// only knows where the platforms are; the screen decides when to draw one.
///
/// **One tree across the whole game** (Trello card 188): the ordering screen
/// uses this same scene, without Piper ([withPiper]).
class SceneLayout {
  // ---- the tree art, measured off PitchTree_v2.png (1536 x 1024) ----

  /// Natural proportions of `PitchTree_v2.png`.
  static const treeAspect = 1536 / 1024;

  /// How much of the tree's width hangs off the right edge of the screen.
  static const treeOffscreenFraction = 0.25;

  /// The middle of each platform's flat top face, top to bottom, as fractions
  /// of the tree's width and height — measured off the art on a grid
  /// (2026-10-06), where a foot belongs. The props README's "44%, 60% and
  /// 76%" are the same platforms, rounded.
  static const platformCentres = [
    Offset(0.531, 0.444),
    Offset(0.554, 0.595),
    Offset(0.566, 0.739),
  ];

  /// Width of each platform's top face, as a fraction of the tree's width.
  static const platformWidths = [0.119, 0.115, 0.111];

  /// Where Clef's feet go when he is on the branch (three instruments): the
  /// top of the bare stretch of the branch reaching left, which runs from about
  /// 0.27 to 0.38 of the tree's width with its top surface at 0.423 of its
  /// height. Nearer the trunk than the middle of that stretch, which leaves the
  /// instruments more room: on an SE the band between Piper and Clef is what
  /// sets their size.
  static const branchPerch = Offset(0.355, 0.423);

  /// The left edge of the platform column, as a fraction of the tree's width
  /// (the top platform's face starts here). Nothing on the ground may reach
  /// right of this, or it covers a slot.
  static const platformColumnLeft = 0.472;

  final Size screen;
  final EdgeInsets insets;

  /// How many instruments stand on stumps (2 or 3).
  final int noteCount;

  /// Instrument box size as a fraction of screen height, before the band
  /// between Piper and the tree caps it (see [instrumentSize]).
  ///
  /// Down from 0.50 (Trello card 187: the stumps move up AND get smaller, so
  /// they sit back in space — further away is both). How far down is set by
  /// the touch-target floor, not by looks: see [minTouchTarget].
  final double instrumentFraction;

  /// Whether Piper stands at the left edge. The ordering screen has no Piper,
  /// so its instruments may start at the edge instead of beside her.
  final bool withPiper;

  /// Explore and Decide, where only the asking character is on screen (card
  /// 222). The top row holds less than it did (the round dots moved to the
  /// bottom), so there the whole scene sits higher — Piper, the stumps and
  /// the instruments, [askerSceneLift] of the height — and Piper is
  /// [askerPiperGrowth] bigger (Cooper on device, 2026-12-04).
  final bool askerOnly;

  static const double askerSceneLift = 0.08;
  static const double askerPiperGrowth = 1.25;

  const SceneLayout(
    this.screen, {
    this.insets = EdgeInsets.zero,
    required this.noteCount,
    this.instrumentFraction = 0.38,
    this.withPiper = true,
    this.askerOnly = false,
  }) : assert(noteCount == 2 || noteCount == 3);

  /// How far up the whole scene sits, in logical pixels.
  double get sceneLift => askerOnly ? screen.height * askerSceneLift : 0;

  /// The tallest Piper can be with her feet [sceneLift] up and her head
  /// clear of the top row, at the peak of her pulse.
  double get _piperTopCap =>
      (screen.height - sceneLift - insets.top - topBarClearance) /
      (1 + maxCharacterGrowth);

  /// The smallest box a small child's finger can be expected to hit reliably,
  /// in logical pixels. The smallest instrument (the bells, drawn at half
  /// size) must never fall below it. This is the constraint on how far back
  /// the stumps can go.
  static const double minTouchTarget = 64;

  /// Space kept clear at each screen edge beyond the device's own inset.
  double get _margin => screen.width * 0.02;

  // ---- the tree ----

  /// How far the tree runs past the top and the bottom of the screen, as a
  /// fraction of the screen's height (Trello card 190: overscan it, rather
  /// than fit it). The art has a few transparent rows under its roots, so
  /// fitted exactly it left a gap at the bottom; bled past both edges it
  /// reads as scenery bigger than the frame.
  static const treeBleed = 0.02;

  double get treeHeight => screen.height * (1 + 2 * treeBleed);
  double get treeWidth => treeHeight * treeAspect;

  /// The tree's left edge stays where a screen-height tree with a quarter
  /// off the right puts it; the bleed grows it rightwards, upwards and
  /// downwards from there. That keeps the room the instruments have — which
  /// on an SE is exactly what the touch-target floor needs — unchanged.
  Rect get treeRect => Rect.fromLTWH(
    screen.width - (1 - treeOffscreenFraction) * screen.height * treeAspect,
    -screen.height * treeBleed,
    treeWidth,
    treeHeight,
  );

  /// The middle of platform [index]'s top face (0 = top): where feet go.
  Offset platform(int index) => Offset(
    treeRect.left + platformCentres[index].dx * treeWidth,
    treeRect.top + platformCentres[index].dy * treeHeight,
  );

  /// Width of platform [index]'s top face, in screen pixels.
  double platformFaceWidth(int index) => platformWidths[index] * treeWidth;

  /// The screen x at which the platform column begins.
  double get platformColumnLeftX =>
      treeRect.left + platformColumnLeft * treeWidth;

  // ---- the characters ----

  /// Where Clef sits depends on how many instruments are in play (Cooper,
  /// 2026-10-12, Trello card 214, revising card 188):
  ///
  /// - **two:** on the **middle platform**, with the top and bottom free —
  ///   high goes above him, low below him;
  /// - **three:** on the **branch**, freeing all three.
  ///
  /// A clef is a reference pitch: the thing every other note is placed
  /// relative to. Sitting at the midpoint with high above and low below is
  /// the notation he is named after, and the same place he takes over the
  /// Loud or Quiet dial. It also makes "put the higher one up on top" true
  /// of the screen — with him on the top platform it was not.
  bool get clefOnBranch => noteCount == 3;

  /// The platforms an instrument can go on this round, top first: every one
  /// Clef is not sitting on.
  List<int> get freePlatforms => clefOnBranch ? const [0, 1, 2] : const [0, 2];

  /// Clef's feet: the middle platform, or the branch.
  Offset get clefPerch => clefOnBranch
      ? Offset(
          treeRect.left + branchPerch.dx * treeWidth,
          treeRect.top + branchPerch.dy * treeHeight,
        )
      : platform(1);

  // ---- A0 (Observe): a big Clef on the bottom platform ----
  //
  // Cooper (Trello card 222): at Observe nothing is draggable, so the
  // tree's platforms are an affordance not on offer. Clef stands on the
  // BOTTOM platform and is herself what stops them reading as places to put
  // something. 2026-11-20: the criterion is an OUTCOME, not a multiplier —
  // she should be big enough that the platforms MOSTLY disappear behind her
  // ("or at least mostly block"), judged by eye on a device. So she is as
  // large as the screen allows. Piper stays where she is, unmirrored.
  //
  // WHAT LIMITS HER (and it is not the screen's height): the tree is pushed
  // right with a quarter of it off-screen, so the bottom platform sits near
  // the RIGHT edge (x = 777 of 874 on an iPhone 17), and she grows sideways
  // as well as up. Her arm stops at the SCREEN EDGE less a corner margin —
  // NOT at the safe-area inset. Cooper, 2026-11-20: one fixed size in both
  // orientations; when the Dynamic Island is on that side it covers most of
  // one hand (he will judge it on a device). A character that changed size
  // when the phone turned would look broken in a way that a hand partly
  // behind the island does not. Her head stops under the top bar.

  /// Where Clef's feet go at A0: ON THE GROUND below the bottom platform,
  /// where its stem meets the roots (Cooper, 2026-12-02: "on the ground at
  /// the same scale ... slightly lower so she also covers that first
  /// platform"). Standing on it left its top face showing under her feet —
  /// a slot still on offer. Her SIZE is still set from the platform
  /// ([observeClefHeight]), so lowering her never changes her scale.
  Offset get observeClefPerch => Offset(
    _observeClefSizingFeet.dx,
    treeRect.top + observeClefGround * treeHeight,
  );

  /// Where the bottom platform's stem meets the roots, as a fraction of the
  /// tree art's height (the platform's top face is at 0.739), read off the
  /// art.
  static const double observeClefGround = 0.845;

  /// The bottom platform: what her size is measured from.
  Offset get _observeClefSizingFeet => platform(platformCentres.length - 1);

  /// How far short of the screen's right edge her arm stops: clear of the
  /// rounded corner (the same margin as `CutoutInsets.cornerMargin`).
  static const double observeClefEdgeMargin = 16;

  /// Room kept clear at the top for the game's top bar (close, progress,
  /// caption, skip), measured off the renders.
  static const double topBarClearance = 56;

  /// How far her speaking pose — the only pose A0 shows — reaches right of
  /// her feet and up from them, per unit of her height.
  static ({double right, double up}) get _clefSpeakingReach {
    final art = CharacterArt.clef;
    final box = art.mouthFrames
        .map((i) => i.box)
        .reduce((a, b) => a.expandToInclude(b));
    final h = art.frameSize.height;
    return (
      right: (box.right - art.frameSize.width / 2) / h,
      up: (h - box.top) / h,
    );
  }

  /// Clef's height at A0: as large as fits, at the peak of
  /// [maxCharacterGrowth] — her arm short of the screen's right edge (less
  /// [observeClefEdgeMargin]; deliberately NOT the safe-area inset, so she is
  /// the same size whichever way the phone is turned), her head short of the
  /// top bar.
  double get observeClefHeight {
    final grown = 1 + maxCharacterGrowth;
    final reach = _clefSpeakingReach;
    final right =
        screen.width - observeClefEdgeMargin - _observeClefSizingFeet.dx;
    final up = _observeClefSizingFeet.dy - insets.top - topBarClearance;
    return math.min(right / reach.right, up / reach.up) / grown;
  }

  /// [observeClefHeight] as a multiple of her usual tree size.
  double get observeClefScale => observeClefHeight / characterHeight;

  /// Everywhere A0's Clef can be drawn, speaking, at the peak of [pulse].
  Rect observeClefBounds({double pulse = 0}) {
    final reach = _clefSpeakingReach;
    final h = observeClefHeight * (1 + pulse);
    final feet = observeClefPerch;
    return Rect.fromLTRB(
      feet.dx - reach.right * h,
      feet.dy - reach.up * h,
      feet.dx + reach.right * h,
      feet.dy,
    );
  }

  /// The most a character's drawn box ever grows past its resting size: the
  /// celebration pose's scale-up (8%), which is more than the speaking
  /// pulse's.
  static const double maxCharacterGrowth = 0.08;

  /// Clef's size, in the tree: **as tall as fits between the middle platform
  /// and the top one's slot**, at the peak of [maxCharacterGrowth] (card 214).
  ///
  /// The shelves are about a sixth of the screen apart and he used to be a
  /// quarter of it tall, so on the middle shelf at his old size his head
  /// stood inside the top slot — where the high instrument lands and where a
  /// drag counts. He is one size wherever he sits, so the branch has the same
  /// Clef.
  double get characterHeight {
    final room = platform(1).dy - slotRect(0).bottom;
    return room / (1 + maxCharacterGrowth);
  }

  /// Drawn width of a character sprite of [art] at [height].
  double spriteWidth(CharacterArt art, double height) =>
      art.frameSize.width * height / art.frameSize.height;

  /// Half Clef's drawn width, at his widest pose.
  double get _clefHalfWidth =>
      _widestPose(CharacterArt.clef, characterHeight) / 2;

  /// Piper's height, standing at the left edge — a clearly larger,
  /// "foreground" scale than [characterHeight], so she reads as closer to the
  /// viewer than anything on the tree.
  ///
  /// Three-quarters of the screen's height (Trello card 192, Cooper: 50%
  /// bigger, up from half), **capped where the touch-target floor would
  /// break**. Her width comes out of the instruments' room, and on a phone as
  /// narrow as an SE the full size would shrink the smallest instrument below
  /// [minTouchTarget]; the floor is the hard constraint, so there she is as
  /// big as it allows (about 0.6 of the height). The cap is worked out for
  /// two instruments, the play screens' count, so a three-instrument scene
  /// has the same Piper.
  double get piperHeight {
    const ideal = 0.75;
    final widestPerHeight = _widestPose(CharacterArt.piper, 1);
    final neededForInstruments = 2 * minTouchTarget / _smallestInstrumentScale;
    final room =
        _bandRightFor(clefOnBranch: false) -
        insets.left -
        _margin -
        _gap -
        neededForInstruments;
    final base = math.min(screen.height * ideal, room / widestPerHeight);
    if (!askerOnly) return base;
    // Bigger, but never past the touch-target floor's room or the top row.
    return [
      base * askerPiperGrowth,
      room / widestPerHeight,
      _piperTopCap,
    ].reduce(math.min);
  }

  /// The smallest any instrument is drawn, as a fraction of the instrument
  /// box: the bells, at half size.
  static final double _smallestInstrumentScale = HighLowInstrument.values
      .map((i) => i.displaySizeScale)
      .reduce(math.min);

  /// Where Piper's feet sit: past the bottom of the screen by a sliver of her
  /// own height, so her ankles at most are cropped (Cooper: "we should only
  /// cut off her feet at most").
  double get piperFeetY => screen.height + piperHeight * 0.05 - sceneLift;

  /// Piper's `Positioned.left`: her WIDEST pose touches the true screen
  /// edge (Cooper, on device, 2026-11-21: "Piper could be moved farther to
  /// the left and also made not to move with the buffer"). Her celebration
  /// and thinking art is wider than her mouth frames and drawn centred on
  /// them, so the frame sits in by half the difference; and she is placed
  /// for her largest, at the peak of [maxCharacterGrowth] (she grows about
  /// her feet), so the edge touches her and never crops her.
  ///
  /// ⚠️ DELIBERATELY NOT INSET BY THE SAFE AREA, AND NO MARGIN. Piper is a
  /// DECORATIVE character: she may bleed to the edge, and the Dynamic Island
  /// may cover part of her when it is on her side (Cooper accepted the same
  /// for Clef's hand at A0, 2026-11-21). INTERACTIVE CHROME is the opposite:
  /// the rail, buttons and anything a child must tap respect the safe area
  /// (card 226, `lib/app/cutout_insets.dart`). Both are right. A later sweep
  /// must not "fix" Piper back inside the inset. (Her height is unchanged:
  /// [piperHeight] still budgets her room from the inset.)
  double get piperLeftInset {
    final frame = spriteWidth(CharacterArt.piper, piperHeight);
    final widest = _widestPose(CharacterArt.piper, piperHeight);
    return (widest * (1 + maxCharacterGrowth) - frame) / 2;
  }

  /// The right edge of Piper at her widest pose. Her celebration and thinking
  /// art is wider than her mouth frames and is drawn centred on them, so it
  /// reaches past the sprite's own box on both sides.
  double get piperRight {
    final frame = spriteWidth(CharacterArt.piper, piperHeight);
    final widest = _widestPose(CharacterArt.piper, piperHeight);
    return piperLeftInset + frame / 2 + widest / 2;
  }

  /// The widest of [art]'s poses, drawn at [height] — they share one scale
  /// (see `CharacterSprite`), so this is the frame-height scale applied to
  /// the widest image.
  static double _widestPose(CharacterArt art, double height) {
    final scale = height / art.frameSize.height;
    final widest = [
      art.frameSize.width,
      art.celebrationSize.width,
      art.thinkingSize.width,
    ].reduce(math.max);
    return widest * scale;
  }

  // ---- the tree slot (the drop target — see the class doc) ----

  /// The platform this round's slot sits on: the top platform for a high
  /// round, the bottom one for a low round — with two instruments, above
  /// Clef or below him (card 214). Still one slot per round, never two: two
  /// would quietly become an ordering task.
  int slotPlatformFor({required bool isPiperTarget}) =>
      isPiperTarget ? freePlatforms.last : freePlatforms.first;

  /// Where the instrument that flies [order]th lands after Observe's arrow
  /// (Trello card 173): they fly lowest pitch first, filling the free
  /// platforms from the bottom up, so the last one the child watches rises
  /// highest. With two instruments Clef has the middle (card 214), so they
  /// land below him and then above him — the same two platforms a low and a
  /// high round put their slot on; with three, all three.
  int observeLandingPlatform(int order) =>
      freePlatforms[freePlatforms.length - 1 - order];

  /// A slot's footprint on its platform: the narrowest face, so one size fits
  /// every platform.
  Size get slotSize =>
      Size(platformWidths.reduce(math.min) * treeWidth, treeHeight * 0.06);

  /// Height of an instrument standing on a platform — just under the smaller
  /// gap between platforms, so placed instruments never sit on each other.
  double get placedSize =>
      math.min(
        platformCentres[1].dy - platformCentres[0].dy,
        platformCentres[2].dy - platformCentres[1].dy,
      ) *
      treeHeight *
      0.95;

  /// The drop target over platform [index]: wider than the face so a small
  /// child's imprecise aim still lands, and tall enough to take an
  /// instrument's whole drawn height (it sits mostly above the face).
  Rect slotRect(int index) {
    final c = platform(index);
    final w = slotSize.width * 1.35;
    final h = placedSize;
    return Rect.fromLTWH(c.dx - w / 2, c.dy - h * 0.8, w, h);
  }

  /// Everywhere Clef can be drawn: his widest pose, at the peak of the
  /// speaking pulse [pulse] (a scale delta), standing on [clefPerch].
  Rect clefBounds({double pulse = 0}) {
    final w = _widestPose(CharacterArt.clef, characterHeight) * (1 + pulse);
    final h = characterHeight * (1 + pulse);
    return Rect.fromLTWH(clefPerch.dx - w / 2, clefPerch.dy - h, w, h);
  }

  /// Everywhere Piper can be drawn, at her widest pose and the peak of the
  /// speaking pulse [pulse].
  Rect piperBounds({double pulse = 0}) {
    final frame = spriteWidth(CharacterArt.piper, piperHeight);
    final centre = piperLeftInset + frame / 2;
    final w = _widestPose(CharacterArt.piper, piperHeight) * (1 + pulse);
    final h = piperHeight * (1 + pulse);
    return Rect.fromLTWH(centre - w / 2, piperFeetY - h, w, h);
  }

  // ---- the instruments ----

  /// Distance from the bottom of the screen up to every stump's surface.
  ///
  /// **One floor:** the stumps' ground line agrees with the tree's base — its
  /// bottom platform sits just above where its roots meet the grass. 0.775 of
  /// the height is where the root flare begins in the art, 0.036 below the
  /// bottom platform. Raised from 0.84 (Trello card 187: the stumps move up).
  /// The earlier attempt to raise them was reverted because the old tree's
  /// bottom platform could not move; this tree's base is where the stumps now
  /// stand.
  double get groundY => screen.height * 0.225 + sceneLift;

  /// The space the instruments have: from just right of Piper to just left
  /// of whichever comes first — Clef, who sits on the branch above them, or
  /// the platform column, which they must never cover. The gaps are between
  /// objects, not against the bezel, so they are half the edge margin; on an
  /// SE that difference is what keeps the smallest instrument above
  /// [minTouchTarget].
  double get _gap => _margin / 2;
  double get _bandLeft => withPiper ? piperRight + _gap : insets.left + _margin;

  /// The band ends a clear column short of the platforms, and — when Clef is
  /// on the branch above them — before Clef.
  double get _bandRight => _bandRightFor(clefOnBranch: clefOnBranch);

  double _bandRightFor({required bool clefOnBranch}) {
    final beforeTree = platformColumnLeftX - treeClearance - 2 * _gap;
    final edge = clefOnBranch
        ? math.min(clefPerch.dx - _clefHalfWidth, beforeTree)
        : beforeTree;
    return edge - _gap;
  }

  /// The clear column between the last instrument and the platforms. It was
  /// reserved for Observe's earned arrow, which has moved to the bottom of
  /// the screen (Trello card 209); kept, so nothing reflows, and because it
  /// is what keeps every instrument a finger's slip away from a drop slot
  /// (card L00pxs7q).
  static const double treeClearance = 72;

  /// Instrument box size: [instrumentFraction] of the height, capped so the
  /// instruments fit the band without their boxes overlapping (which would
  /// make which one a touch picks up ambiguous).
  double get instrumentSize => math.min(
    screen.height * instrumentFraction,
    (_bandRight - _bandLeft) / noteCount,
  );

  /// Distance between neighbouring stump centres: a little air between the
  /// instruments where the band allows, never less than touching.
  double get _pitch {
    final fit = (_bandRight - _bandLeft - instrumentSize) / (noteCount - 1);
    final airy = instrumentSize * 1.12;
    return fit < airy ? fit : airy;
  }

  /// Horizontal centre of instrument [index]'s stump. The group is centred in
  /// the band. Depends only on the index and the count, never on what else
  /// has moved — the layout must not reflow.
  double stumpAnchorX(int index) {
    final groupWidth = instrumentSize + (noteCount - 1) * _pitch;
    final groupLeft = (_bandLeft + _bandRight - groupWidth) / 2;
    return groupLeft + instrumentSize / 2 + index * _pitch;
  }

  /// Where instrument [index] stands (feet, screen coordinates, y down).
  Offset stumpFeet(int index) =>
      Offset(stumpAnchorX(index), screen.height - groundY);

  /// The right-hand edge of the last instrument's box.
  double get instrumentsRight =>
      stumpAnchorX(noteCount - 1) + instrumentSize / 2;

  /// The stump's width as a share of the instrument's box, before
  /// [stumpGrowthFor]. About half as tall as it is wide; its top surface is
  /// [stumpSurfaceFraction] of the way down it (see `_buildStump` in each
  /// game).
  static const stumpWidthOfInstrument = 0.95;

  /// How much bigger the stumps are drawn than [stumpWidthOfInstrument],
  /// by how many stand in a row (Cooper, 2026-11-23, after renders at
  /// +25/40/55%): **+40% with two, +20% with three**. Every game that
  /// stands instruments on stumps (High vs Low, ordering, Loud or Quiet).
  /// Three cannot take more: their bases already touch at about +8–20%,
  /// and at +40% three stumps merge into one clump. The instruments do NOT
  /// grow with them.
  static double stumpGrowthFor(int count) => count >= 3 ? 1.2 : 1.4;

  /// The stump's width for [instrumentSize], with [count] in the row.
  static double stumpWidthFor(double instrumentSize, int count) =>
      instrumentSize * stumpWidthOfInstrument * stumpGrowthFor(count);
  static const stumpAspect = 794 / 1512;

  /// Fraction of the stump art's height, from the top, down to the front rim
  /// of its flat top surface — read directly off StumpA.png/StumpB.png (both
  /// are cropped/composed the same way). Below this line is bark and grass;
  /// above it is the disc an instrument stands on.
  static const stumpSurfaceFraction = 0.37;
}
