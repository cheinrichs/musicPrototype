import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../high_low/models/scene_layout.dart';
import '../../high_low/widgets/character_art.dart';
import '../../../ui/components/answer_bubble.dart';

/// Where everything sits in the Matching Grove (MATCHING_GROVE_SPEC.md §2,
/// §5; SAME_OR_DIFFERENT.md A1, A2). Landscape, in logical points.
///
/// Back to front: the far grove, the drifting notes, the near trunks, then
/// stumps, cards, characters and UI — so the notes pass behind the trunks
/// and nothing a child taps is ever behind a tree.
///
/// Observe and Explore: two stumps, a whole PAIR of cards on each, Piper at
/// the left and Clef at the right, both facing in.
///
/// Above the stumps, under the top bar (the Melody Cards redesign, Cooper
/// 2026-12-04): the two MELODY CARDS side by side, and beneath them the
/// row where the answer lands. Decide's reference card and empty place are
/// that row; its two stumps hold one candidate each. The raised pedestal
/// is retired.
///
/// Character size is THIS SCREEN'S (A2: never matched to another game).
class GroveLayout {
  final Size screen;
  final EdgeInsets insets;

  const GroveLayout(this.screen, {this.insets = EdgeInsets.zero});

  /// The smallest card a small child's finger can be expected to hit (the
  /// app's floor, as the other games).
  static const double minTouchTarget = 64;

  /// Width over height of a card (the sheets' cards are 683–769 by 958–964).
  static const double cardAspect = 0.74;

  /// Stump art (StumpA.png): its size, and the share of its width that is
  /// the flat top a card can stand on — measured off the art's top ellipse.
  static const Size stumpArt = Size(1512, 794);
  static const double stumpTopShare = 0.70;

  /// Down from the stump art's top edge to the middle of its flat top, as a
  /// share of its height: where a card's foot stands.
  static const double stumpFootFraction = 0.22;

  double get _margin => screen.width * 0.02;

  // ---- the characters ----

  /// Piper: a share of the height (A2). 0.60 (Cooper, 2026-12-04: "Piper
  /// should be 25% bigger here", from 0.48). The band the stumps share is
  /// still measured from her old 0.48 size ([_piperReserveWidth]), so the
  /// cards keep the touch floor on the SE; her extra size reaches into the
  /// band's margin, where her widest pose's empty canvas is.
  double get piperHeight => screen.height * 0.60;

  /// The room the stumps leave Piper: her widest pose at her old 0.48.
  double get _piperReserveWidth =>
      _widest(CharacterArt.piper, screen.height * 0.48);

  /// Clef: smaller, as on the other screens' platforms.
  double get clefHeight => screen.height * 0.30;

  double _widest(CharacterArt art, double height) {
    final widest = [
      art.frameSize.width,
      art.celebrationSize.width,
      art.thinkingSize.width,
    ].reduce(math.max);
    return widest * height / art.frameSize.height;
  }

  double get piperWidth => _widest(CharacterArt.piper, piperHeight);
  double get clefWidth => _widest(CharacterArt.clef, clefHeight);

  /// Both stand on the ground line, at the outer edges, facing in.
  double get piperCentreX => insets.left + _margin + piperWidth / 2;
  double get _piperReserveRight => insets.left + _margin + _piperReserveWidth;
  double get clefCentreX =>
      screen.width - insets.right - _margin - clefWidth / 2;
  double get feetY => screen.height - screen.height * 0.04;

  // ---- the band the stumps share ----

  double get _bandLeft => _piperReserveRight + _margin;
  double get _bandRight => clefCentreX - clefWidth / 2 - _margin;
  double get bandWidth => _bandRight - _bandLeft;

  /// Between the two stumps.
  double get _stumpGap => screen.width * 0.03;

  /// The ground line: where the stumps' tops sit.
  ///
  /// 0.68 (was 0.62): lower, so the melody cards and the row beneath them
  /// fit above the stumps' cards (the Melody Cards redesign).
  double get stumpTopY => screen.height * 0.68;

  // ---- the cards ----

  /// A card's height: as big as two stumps of two cards each fit the band,
  /// up to a third of the screen's height.
  double get cardHeight {
    // stump = pair / topShare; pair = 2.1 card widths; two stumps + gap.
    final perCardWidth = (bandWidth - _stumpGap) / 2 * stumpTopShare / 2.1;
    return math.min(screen.height * 0.33, perCardWidth / cardAspect);
  }

  double get cardWidth => cardHeight * cardAspect;
  Size get cardSize => Size(cardWidth, cardHeight);

  /// The space between the two cards of a pair.
  double get cardGap => cardWidth * 0.10;

  double get pairWidth => 2 * cardWidth + cardGap;

  // ---- the stumps (Observe, Explore; Decide's lower two) ----

  double get stumpWidth => pairWidth / stumpTopShare;
  double get stumpHeight => stumpWidth * stumpArt.height / stumpArt.width;

  /// The centre of stump [index] (0 left, 1 right).
  double stumpX(int index) {
    final total = 2 * stumpWidth + _stumpGap;
    final left = _bandLeft + (bandWidth - total) / 2 + stumpWidth / 2;
    return left + index * (stumpWidth + _stumpGap);
  }

  Rect stumpRect(int index) => Rect.fromLTWH(
    stumpX(index) - stumpWidth / 2,
    stumpTopY,
    stumpWidth,
    stumpHeight,
  );

  /// Where a card's foot stands on stump [index].
  double get cardFootY => stumpTopY + stumpHeight * stumpFootFraction;

  /// Card [card] (0 left, 1 right) of stump [stump]'s pair.
  Rect pairCard(int stump, int card) {
    final left = stumpX(stump) - pairWidth / 2 + card * (cardWidth + cardGap);
    return Rect.fromLTWH(left, cardFootY - cardHeight, cardWidth, cardHeight);
  }

  /// Explore's bubbles: ONE height for both (nothing may mark one out),
  /// just BELOW the cards, in front of the stump (Cooper, 2026-12-04).
  static const double bubbleSize = 38;
  static const double bubbleHit = 60;

  double get bubbleCentreY => AnswerBubble.centreBelow(
    artBottom: cardFootY,
    screenHeight: screen.height,
    insets: insets,
    size: bubbleSize,
    hitSize: bubbleHit,
  );

  Offset bubbleCentre(int stump) => Offset(stumpX(stump), bubbleCentreY);

  // ---- the melody cards and the row beneath them (Cooper, 2026-12-04) ----

  /// Where the two rows begin: just under the top bar.
  double get _upperTop => insets.top + SceneLayout.topBarClearance + 4;

  /// Between the melody cards and the row beneath them.
  double get rowGap => screen.height * 0.016;

  /// The two upper rows' card height: the stumps' card size where there is
  /// room, smaller where there isn't (the SE) — never the stump cards'
  /// size bought by pushing them down.
  double get upperCardHeight {
    final room = (cardFootY - cardHeight) - _upperTop - rowGap - rowGap;
    return math.min(cardHeight, room / 2);
  }

  double get upperCardWidth => upperCardHeight * cardAspect;
  Size get upperCardSize => Size(upperCardWidth, upperCardHeight);

  /// Wide enough that the two melody cards' tap areas never overlap, even
  /// where the cards are under the touch floor ([melodyHit]).
  double get _upperGap =>
      math.max(upperCardWidth * 0.12, minTouchTarget - upperCardWidth);

  /// The middle of the band between the characters: the rows' centre.
  double get bandCentreX => (_bandLeft + _bandRight) / 2;

  Rect _upperCard(int place, double top) => Rect.fromLTWH(
    bandCentreX -
        _upperGap / 2 -
        upperCardWidth +
        place * (upperCardWidth + _upperGap),
    top,
    upperCardWidth,
    upperCardHeight,
  );

  /// Melody [side]'s card (0: melody A, from the left grove; 1: melody B).
  Rect melodyCard(int side) => _upperCard(side, _upperTop);

  /// A melody card's tap area: at least the touch floor each way, centred
  /// on the card, however small the SE makes the card itself.
  Rect melodyHit(int side) {
    final c = melodyCard(side);
    return Rect.fromCenter(
      center: c.center,
      width: math.max(c.width, minTouchTarget),
      height: math.max(c.height, minTouchTarget),
    );
  }

  /// The row beneath the melody cards: where the answer pair lands
  /// (Observe, Explore), and Decide's reference card (0) and empty place
  /// (1). Place 0 sits under melody A, so a flip reads left to right.
  Rect answerCard(int place) =>
      _upperCard(place, _upperTop + upperCardHeight + rowGap);

  /// Where melody [side]'s card comes out from among the trunks: its
  /// grove's middle note spot, so the card rises where the notes do.
  Offset emergeFrom(int side) => noteSpots(side)[1];

  /// Decide: candidate [side]'s card, alone in the middle of stump [side].
  Rect candidateCard(int side) => Rect.fromLTWH(
    stumpX(side) - cardWidth / 2,
    cardFootY - cardHeight,
    cardWidth,
    cardHeight,
  );

  // ---- the drifting notes (SAME_OR_DIFFERENT.md: outer thirds only) ----

  /// Where side [side]'s notes rise from, among its trunks: three spots in
  /// the outer third, the same for every melody.
  List<Offset> noteSpots(int side) {
    final w = screen.width, h = screen.height;
    final xs = [0.07, 0.17, 0.26];
    final ys = [0.42, 0.30, 0.48];
    return [
      for (var i = 0; i < 3; i++)
        Offset(side == 0 ? w * xs[i] : w * (1 - xs[i]), h * ys[i]),
    ];
  }

  /// 0.28 (was 0.22), with notes 0.3 of it (were 0.2): about twice the
  /// glyph, for Cooper's "bigger and brighter" (2026-12-04).
  double get noteSize => screen.height * 0.28;
  static const double noteGlyphShare = 0.3;

  /// Grove [side]'s tappable area (0 left, 1 right): the outer third,
  /// from under the top bar down to the ground line. Taps here hear that
  /// grove's melody again. Everything a child answers with (stumps, cards,
  /// bubbles) and the characters sit above it and take their own taps.
  Rect groveRect(int side) {
    final top = insets.top + SceneLayout.topBarClearance;
    final width = screen.width * 0.32;
    final left = side == 0 ? 0.0 : screen.width - width;
    return Rect.fromLTWH(left, top, width, stumpTopY - top);
  }
}
