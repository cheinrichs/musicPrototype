import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../app/art_registry.dart';
import '../../../app/config.dart';
import '../../../app/router.dart';
import '../../../app/state/profile_state.dart';
import '../../../models/agency_stage.dart';
import '../../../models/game_status.dart';
import '../../../ui/components/answer_bubble.dart';
import '../../../ui/components/arc_flight.dart';
import '../../../ui/components/continue_bar.dart';
import '../../../ui/components/drifting_notes.dart';
import '../../../ui/components/drop_snap.dart';
import '../../../ui/components/game_screen_layout.dart';
import '../../../ui/components/round_set_end.dart';
import '../../../ui/theme/theme.dart';
import '../../drag_rescue.dart';
import '../../game_levels.dart';
import '../../../app/state/round_log.dart';
import '../../game_session.dart';
import '../../high_low/models/high_low_instrument.dart';
import '../../high_low/ordering/ordering_slot.dart';
import '../../high_low/widgets/character_art.dart';
import '../../high_low/widgets/high_low_header.dart';
import '../../high_low/widgets/speaking_pulse.dart';
import '../models/card_sheets.dart';
import '../models/grove_round.dart';
import '../models/grove_layout.dart';
import '../state/grove_game_state.dart';

/// The Matching Grove screen — see [GroveGameState] (and why it is silent)
/// and [GroveLayout].
class GroveScreen extends StatefulWidget {
  /// Injected by tests; the screen makes its own otherwise.
  final GroveGameState? gameState;

  /// Show the level picker even with an injected game (tests of the picker).
  final bool showPicker;

  /// How a stone (or a child's library tile) opens it; see [GameEntry].
  final GameEntry? entry;

  const GroveScreen({
    super.key,
    this.gameState,
    this.showPicker = false,
    this.entry,
  });

  @override
  State<GroveScreen> createState() => _GroveScreenState();
}

class _GroveScreenState extends State<GroveScreen> {
  late final GroveGameState _game;
  late final bool _ownsGame;
  bool _choosing = true;
  bool _hovering = false;
  Timer? _setEndTimer;
  final GlobalKey _sceneKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _ownsGame = widget.gameState == null;
    _game =
        widget.gameState ?? GroveGameState(totalPrompts: widget.entry?.rounds);
    _game.addListener(_onChanged);
    _choosing = _pickerFor();
    if (!_choosing) {
      if (_ownsGame) {
        final entry =
            widget.entry ??
            GameEntry.forActiveChild(context, gameId: GameLevels.sameDifferent);
        _game
          ..agencyStage = entry.agency
          ..tier =
              GroveTier.values[GameLevels.clamp(
                GameLevels.sameDifferent,
                entry.level ?? 0,
              )];
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _game.startGame());
    }
  }

  /// Started from Cooper's picker: a play-test, never recorded.
  bool _picked = false;

  void _start(AgencyStage stage, GroveTier tier) {
    _game
      ..agencyStage = stage
      ..tier = tier;
    _picked = true;
    setState(() => _choosing = false);
    _game.startGame();
  }

  /// Cooper's level picker: the dev profile's door from the library only.
  /// A stone, or a child's library tile, opens straight into the child's
  /// own level.
  bool _pickerFor() {
    if (widget.entry != null) return false;
    if (widget.gameState != null) return widget.showPicker;
    ProfileState? profiles;
    try {
      profiles = context.read<ProfileState>();
    } on ProviderNotFoundException {
      profiles = null;
    }
    return profiles?.canUseDevTools ?? devToolsEnabled;
  }

  /// The round dots: the game's own set, or the stone it is part of.
  (int, int) get _dots {
    final done = _game.status == GameStatus.completed
        ? _game.records.length
        : _game.currentPromptIndex;
    return (widget.entry?.progress ?? const ProgressSource.ownSet()).dots(
      roundsDone: done,
      rounds: _game.totalPrompts,
      skipped: _game.records.where((r) => r.skipped).length,
    );
  }

  SetReport get _setReport => SetReport(
    gameType: GameLevels.sameDifferent,
    agency: _game.agencyStage,
    rounds: _game.records,
    correctCount: _game.correctCount,
    level: _game.tier.index,
  );

  RoundSource get _logSource => widget.entry?.hosted ?? false
      ? RoundSource.stone
      : _picked
      ? RoundSource.picker
      : RoundSource.library;

  void _onChanged() {
    if (_game.status == GameStatus.completed && _setEndTimer == null) {
      final report = _setReport;
      RoundLogging.logSet(context, report, source: _logSource);
      // Hosted (a stone): the report goes back to the host. Only once.
      final onFinished = widget.entry?.onFinished;
      if (onFinished != null) {
        _setEndTimer = Timer(Duration.zero, () {
          if (mounted) onFinished(report);
        });
      } else {
        // Cooper's picker sets are his play-test: not recorded against
        // the dev profile's levels.
        if (!_picked) GameSession.recordFinishedSet(context, report);
        _setEndTimer = Timer(RoundSetEnd.beat, () {
          if (mounted) RoundSetEnd.leave(context);
        });
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _setEndTimer?.cancel();
    _game.removeListener(_onChanged);
    if (_ownsGame) _game.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_choosing) return _LevelGate(onStart: _start);
    final layout = GroveLayout(
      MediaQuery.sizeOf(context),
      insets: MediaQuery.paddingOf(context),
    );
    return GameScreenLayout(
      dots: _dots,

      background: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/grove/grove_background_far.png',
            fit: BoxFit.cover,
          ),
          // The notes pass BEHIND the near trunks (the layer order).
          ..._buildNotes(layout),
          Image.asset(
            'assets/images/grove/grove_foreground_trunks.png',
            fit: BoxFit.cover,
          ),
          // Tap a grove: hear its melody again. Under the scene, so the
          // stumps, cards and characters keep their own taps.
          for (final side in [0, 1])
            Positioned.fromRect(
              rect: layout.groveRect(side),
              child: GestureDetector(
                key: ValueKey('grove-tap-$side'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _game.replaySide(side),
              ),
            ),
          _buildScene(layout),
        ],
      ),
      header: HighLowHeader(
        onClose: () {
          _game.leaveSet();
          if (_game.status != GameStatus.completed) {
            RoundLogging.logSet(context, _setReport, source: _logSource);
            // Card 238: its rounds still tell whether the child can do
            // Decide. Never Cooper's picker play-tests.
            if (_logSource != RoundSource.picker) {
              GameSession.recordLeftSet(context, _setReport);
            }
          }
          final onLeave = widget.entry?.onLeave;
          if (onLeave != null) return onLeave();
          context.go(AppRoutes.home);
        },
        captionText: _game.captionText,
        skipEnabled: _game.status != GameStatus.completed,
        onSkip: () => _game.escape(endSet: widget.entry?.hosted ?? false),
      ),
      body: const SizedBox.shrink(),
      scrollableBody: false,
    );
  }

  /// Notes from among the trunks of the side that is sounding. ⚠️ The SAME
  /// pattern whatever plays: only WHICH SIDE is tied to the music, never
  /// the pitches, the contour or whether the melodies match.
  List<Widget> _buildNotes(GroveLayout layout) {
    final size = layout.noteSize;
    return [
      for (final side in [0, 1])
        for (final (i, spot) in layout.noteSpots(side).indexed)
          Positioned(
            key: ValueKey('grove-notes-$side-$i'),
            left: spot.dx - size / 2,
            top: spot.dy - size * 0.3,
            child: DriftingNotes(
              size: size,
              active: _game.playingSide == side,
              glyphShare: GroveLayout.noteGlyphShare,
              glow: true,
            ),
          ),
    ];
  }

  Widget _buildScene(GroveLayout layout) {
    final round = _game.currentRound;
    final decide = _game.agencyStage == AgencyStage.decide;
    return Stack(
      key: _sceneKey,
      clipBehavior: Clip.none,
      children: [
        for (final s in [0, 1])
          _stump(layout.stumpRect(s), s == 0 ? 'A' : 'B', 'grove-stump-$s'),
        if (round != null)
          for (final s in [0, 1])
            if (_game.melodyCardShown(s)) _buildMelodyCard(layout, s),
        if (round != null && !decide)
          for (final s in [0, 1]) ..._buildPair(layout, s),
        if (round != null && decide) ..._buildDecide(layout),
        _buildCharacter(layout, piper: true),
        _buildCharacter(layout, piper: false),
        if (round != null && _game.agencyStage == AgencyStage.explore)
          for (final s in [0, 1])
            if (_game.bubblesShown || _game.burstStump == s)
              _buildBubble(layout, s),
        if (_game.showArrow)
          Positioned.fromRect(
            rect: ContinueBar.rectFor(layout.screen, layout.insets),
            child: ContinueBar(onTap: _game.tapArrow),
          ),
      ],
    );
  }

  Widget _stump(Rect rect, String which, String key) => Positioned.fromRect(
    key: ValueKey(key),
    rect: rect,
    child: Image.asset(
      'assets/images/backgrounds/props/Stump$which.png',
      fit: BoxFit.fill,
    ),
  );

  /// Melody [side]'s card: out of its grove on the melody's last note, up
  /// to its place, then a gentle bob — the SAME bob for both, whatever was
  /// heard. Tapping it hears that melody again; it never turns it over.
  /// It shows exactly the answering pair's card for its place.
  Widget _buildMelodyCard(GroveLayout layout, int side) {
    final round = _game.currentRound!;
    final rect = layout.melodyCard(side);
    final hit = layout.melodyHit(side);
    final from = layout.emergeFrom(side) - rect.center;
    final face = _GroveCard(
      instrument: round.instrument,
      variant: round.melodyVariant(side),
      glow: _game.matched,
    );
    return Positioned.fromRect(
      key: ValueKey('grove-melody-$side-${_game.currentPromptIndex}'),
      rect: hit,
      child: GestureDetector(
        key: ValueKey('grove-melody-tap-$side'),
        behavior: HitTestBehavior.opaque,
        // Any card hears BOTH melodies again (Cooper, 2026-12-05); a grove
        // still hears its own.
        onTap: _game.tapCard,
        child: Center(
          child:
              SizedBox.fromSize(
                    size: rect.size,
                    child: _FlipCard(
                      key: ValueKey('grove-flip-$side'),
                      faceUp: _game.melodyFaceUp,
                      delay: side == 0
                          ? Duration.zero
                          : GroveGameState.flipStagger,
                      front: face,
                      back: const _CardBack(),
                    ),
                  )
                  .animate(
                    delay: GroveGameState.emergeFlight,
                    onPlay: (c) => c.repeat(reverse: true),
                  )
                  .moveY(
                    begin: 0,
                    end: -layout.upperCardHeight * 0.03,
                    duration: const Duration(milliseconds: 1400),
                    curve: Curves.easeInOut,
                  )
                  .animate()
                  .move(
                    begin: from,
                    end: Offset.zero,
                    duration: GroveGameState.emergeFlight,
                    curve: Curves.easeOutCubic,
                  )
                  .scaleXY(
                    begin: 0.3,
                    end: 1,
                    duration: GroveGameState.emergeFlight,
                    curve: Curves.easeOutCubic,
                  )
                  .fadeIn(duration: const Duration(milliseconds: 200)),
        ),
      ),
    );
  }

  /// Stump [stump]'s pair: identical on the round's same-stump, different
  /// on the other. The identical pair is ONE card region drawn twice. The
  /// answering pair flies up under the melody cards; the other stays and
  /// fades back.
  List<Widget> _buildPair(GroveLayout layout, int stump) {
    final round = _game.currentRound!;
    final lit = _game.highlightStump == stump;
    final flown = _game.flownStump == stump;
    final aside = _game.flownStump != null && !flown;
    return [
      for (final card in [0, 1])
        _placed(
          key: 'grove-card-$stump-$card',
          rect: flown ? layout.answerCard(card) : layout.pairCard(stump, card),
          child: AnimatedOpacity(
            opacity: aside ? 0.4 : 1,
            duration: GroveGameState.answerFlight,
            child: GestureDetector(
              onTap: () => _game.tapPair(stump),
              child: _bouncing(
                _game.bouncesOf(stump),
                // Observe's answering pair PULSES on its stump until it is
                // tapped (Cooper, 2026-12-05: "grow slightly bigger and
                // smaller, until the child taps it"); it replaced the gold
                // ring. A deliberate exception to "no idle looping motion":
                // it marks the one thing to tap, and stops on the tap.
                _Pulse(
                  key: ValueKey('grove-pulse-$stump-$card'),
                  active: lit && !flown,
                  child: _GroveCard(
                    instrument: round.instrument,
                    variant: round.pairVariant(stump, card),
                    // Glows with the melody cards once the rows agree.
                    glow: flown && _game.matched,
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  List<Widget> _buildDecide(GroveLayout layout) {
    final round = _game.currentRound!;
    final placed = _game.placedCandidate;
    return [
      // The reference, and the empty place beside it: the row under the
      // melody cards, the reference under melody A.
      _placed(
        key: 'grove-reference',
        rect: layout.answerCard(0),
        child: _GroveCard(
          instrument: round.instrument,
          variant: round.referenceVariant,
          glow: _game.matched,
        ),
      ),
      if (placed == null)
        Positioned.fromRect(
          rect: layout.answerCard(1),
          child: OrderingSlot(
            key: const ValueKey('grove-slot'),
            state: _hovering ? SlotState.hovering : SlotState.empty,
            size: layout.upperCardSize,
          ),
        ),
      for (final side in [0, 1]) _buildCandidate(layout, side),
      if (_game.ghostCandidate case final ghost?)
        _buildGhost(layout, round, ghost),
    ];
  }

  /// Decide's ghosted drag (card 158): a see-through copy of the right
  /// candidate carried from its stump to the empty place. Takes no touches:
  /// the real card is still the one to drag.
  Widget _buildGhost(GroveLayout layout, GroveRound round, int side) {
    final from = layout.candidateCard(side);
    final to = layout.answerCard(1);
    return ArcFlight(
      key: ValueKey('grove-ghost-${_game.ghostPass}'),
      from: from.bottomCenter,
      to: to.bottomCenter,
      size: from.size,
      toScale: to.width / from.width,
      flying: true,
      duration: DragRescue.flight,
      child: IgnorePointer(
        child: Opacity(
          opacity: DragRescue.opacity,
          child: _GroveCard(
            instrument: round.instrument,
            variant: round.candidateVariant(side),
            glow: false,
          ),
        ),
      ),
    );
  }

  Widget _buildCandidate(GroveLayout layout, int side) {
    final round = _game.currentRound!;
    final placed = _game.placedCandidate;
    final card = _GroveCard(
      instrument: round.instrument,
      variant: round.candidateVariant(side),
      glow: placed == side && _game.matched,
    );
    if (placed == side) {
      return _placed(
        key: 'grove-candidate-$side',
        rect: layout.answerCard(1),
        child: card,
      );
    }
    if (placed != null) {
      // The one not chosen stays on its stump and fades back.
      return _placed(
        key: 'grove-candidate-$side',
        rect: layout.candidateCard(side),
        child: AnimatedOpacity(
          opacity: 0.4,
          duration: GroveGameState.answerFlight,
          child: card,
        ),
      );
    }
    final rect = layout.candidateCard(side);
    // The place to land is judged by the slot's centre, with the
    // stump card's generous radius: the whole space under melody B.
    final slot = {0: layout.answerCard(1)};
    final radius = DropSnap.radiusFor(layout.cardWidth);
    int? landsOn(Offset globalTopLeft) {
      final scene = _sceneKey.currentContext?.findRenderObject();
      if (scene is! RenderBox) return null;
      final centre =
          scene.globalToLocal(globalTopLeft) +
          Offset(layout.cardWidth / 2, layout.cardHeight / 2);
      return DropSnap.resolve(centre, slot, radius);
    }

    final tappable = GestureDetector(
      onTap: () => _game.tapCandidate(side),
      child: _bouncing(_game.bouncesOf(2 + side), card),
    );
    return _placed(
      key: 'grove-candidate-$side',
      rect: rect,
      child: !_game.canDrop
          ? tappable
          : Draggable<int>(
              data: side,
              // The card is held by its centre, so the lit slot (judged
              // from the finger) and the landing (judged from the card)
              // always agree: a lit slot always accepts (card 221).
              dragAnchorStrategy: (_, _, _) =>
                  Offset(layout.cardWidth / 2, layout.cardHeight / 2),
              onDragStarted: _game.dragStarted,
              onDragUpdate: (d) {
                final topLeft =
                    d.globalPosition -
                    Offset(layout.cardWidth / 2, layout.cardHeight / 2);
                final hover = landsOn(topLeft) != null;
                if (hover != _hovering) setState(() => _hovering = hover);
              },
              onDragEnd: (d) {
                setState(() => _hovering = false);
                if (landsOn(d.offset) != null) {
                  _game.dropCandidate(side);
                } else {
                  final scene =
                      _sceneKey.currentContext?.findRenderObject()
                          as RenderBox?;
                  if (scene == null) return;
                  final centre =
                      scene.globalToLocal(d.offset) +
                      Offset(layout.cardWidth / 2, layout.cardHeight / 2);
                  final miss = DropSnap.nearest(centre, slot);
                  if (miss != null) _game.missDrop(miss.distance);
                }
              },
              feedback: SizedBox.fromSize(size: layout.cardSize, child: card),
              childWhenDragging: Opacity(opacity: 0.3, child: card),
              child: tappable,
            ),
    );
  }

  /// A card at [rect], sliding there when it moves.
  Widget _placed({
    required String key,
    required Rect rect,
    required Widget child,
  }) => AnimatedPositioned.fromRect(
    key: ValueKey(key),
    rect: rect,
    duration: GroveGameState.answerFlight,
    curve: Curves.easeOutBack,
    child: child,
  );

  /// A little bounce each time [count] goes up — a tap acknowledged, nothing
  /// answered.
  Widget _bouncing(int count, Widget child) => count == 0
      ? child
      : child
            .animate(key: ValueKey(count))
            .scaleXY(
              begin: 1,
              end: 1.08,
              duration: const Duration(milliseconds: 120),
            )
            .then()
            .scaleXY(
              begin: 1.08,
              end: 1,
              duration: const Duration(milliseconds: 180),
            );

  Widget _buildBubble(GroveLayout layout, int stump) {
    final c = layout.bubbleCentre(stump);
    const hit = GroveLayout.bubbleHit;
    return Positioned(
      key: ValueKey('grove-bubble-$stump'),
      left: c.dx - hit / 2,
      top: c.dy - hit / 2,
      child: AnswerBubble(
        size: GroveLayout.bubbleSize,
        hitSize: hit,
        bursting: _game.burstStump == stump,
        wiggles: _game.wigglesOf(stump),
        // Asleep until both melodies have played; then both wake together.
        awake: _game.bubblesActive || _game.burstStump == stump,
        onPop: _game.bubblesActive ? () => _game.popBubble(stump) : null,
      ),
    );
  }

  Widget _buildCharacter(GroveLayout layout, {required bool piper}) {
    final art = piper ? CharacterArt.piper : CharacterArt.clef;
    final height = piper ? layout.piperHeight : layout.clefHeight;
    final width = piper ? layout.piperWidth : layout.clefWidth;
    final centre = piper ? layout.piperCentreX : layout.clefCentreX;
    return Positioned(
      key: ValueKey(piper ? 'grove-piper' : 'grove-clef'),
      left: centre - width / 2,
      width: width,
      bottom: layout.screen.height - layout.feetY,
      child: GestureDetector(
        // Hear both melodies again.
        onTap: _game.replay,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SpeakingPulse.builder(
            speaking: _game.speakingIsPiper == piper,
            line: _game.speakingLine?.assetName,
            generation: _game.speakingGeneration,
            builder: (context, amplitude, mouth) => CharacterSprite(
              art: art,
              pose: _game.resolved && _game.agencyStage != AgencyStage.observe
                  ? CharacterPose.celebrating
                  : CharacterPose.speaking,
              mouth: mouth,
              height: height,
            ),
          ),
        ),
      ),
    );
  }
}

/// A gentle grow-and-shrink while [active]; at rest otherwise.
class _Pulse extends StatefulWidget {
  const _Pulse({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  /// One swell (grow, then shrink back), and how far it grows.
  static const Duration period = Duration(milliseconds: 1400);
  static const double grow = 0.07;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _Pulse.period,
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat();
  }

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.active && _c.isAnimating) {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, child) => Transform.scale(
      // 0 → 1 → 0 over a period, eased at both ends.
      scale: 1 + _Pulse.grow * (1 - math.cos(_c.value * 2 * math.pi)) / 2,
      child: child,
    ),
    child: widget.child,
  );
}

/// One card: [variant] (0 or 1) of [instrument]'s sheet, fitted to its box.
class _GroveCard extends StatelessWidget {
  final HighLowInstrument instrument;
  final int variant;
  final bool glow;

  const _GroveCard({
    required this.instrument,
    required this.variant,
    this.glow = false,
  });

  @override
  Widget build(BuildContext context) {
    final sheet = cardSheets[instrument.name]!;
    final (l, t, w, h) = sheet.cards[variant];
    // Lit: a gold ring and glow round the card — the same on both cards of
    // a pair, and the same for a matching pair as a different one. Drawn
    // on the card's OWN box at its own corner (Cooper, 2026-12-04: the ring
    // must follow the card's real outline), never the cell around it.
    return Center(
      child: AspectRatio(
        aspectRatio: w / h,
        child: LayoutBuilder(
          builder: (context, c) {
            final radius = BorderRadius.circular(c.maxWidth * cardCornerShare);
            return AnimatedContainer(
              duration: AppAnimations.medium,
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: glow
                    ? [
                        BoxShadow(
                          color: AppColors.gold.withValues(alpha: 0.9),
                          blurRadius: 22,
                          spreadRadius: 3,
                        ),
                      ]
                    : const [],
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: glow ? AppColors.gold : const Color(0x00000000),
                  width: 3,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: ImageRegion(
                art: ArtRef(
                  sheet.asset,
                  image: Size(sheet.width.toDouble(), sheet.height.toDouble()),
                  region: Rect.fromLTWH(
                    l.toDouble(),
                    t.toDouble(),
                    w.toDouble(),
                    h.toDouble(),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// The cards' corner radius as a share of their width, measured off the
  /// sheets' alpha (17–21% across the twelve; this is their middle).
  static const double cardCornerShare = 0.19;
}

/// The universal card back (Cooper, 2026-12-04): ONE picture for every
/// face-down card, so no back can say what is under it. His sheet holds
/// the design twice; only the left one is used.
class _CardBack extends StatelessWidget {
  const _CardBack();

  @override
  Widget build(BuildContext context) => const ArtImage('card.back');
}

/// A card that turns over: its [back] while [faceUp] is false, then a turn
/// about the vertical axis to its [front], [delay] after [faceUp] goes
/// true. Never turns back within a round (a fresh key each round).
class _FlipCard extends StatefulWidget {
  final bool faceUp;
  final Duration delay;
  final Widget front;
  final Widget back;

  const _FlipCard({
    super.key,
    required this.faceUp,
    required this.delay,
    required this.front,
    required this.back,
  });

  @override
  State<_FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<_FlipCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: GroveGameState.flipTime,
    value: widget.faceUp ? 1 : 0,
  );
  Timer? _delay;

  @override
  void didUpdateWidget(_FlipCard old) {
    super.didUpdateWidget(old);
    if (widget.faceUp && !old.faceUp) {
      _delay?.cancel();
      _delay = Timer(widget.delay, () {
        if (mounted) _turn.forward();
      });
    } else if (!widget.faceUp && old.faceUp) {
      _delay?.cancel();
      _turn.value = 0;
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _turn,
    builder: (context, _) {
      final t = Curves.easeInOut.transform(_turn.value);
      final angle = t * math.pi;
      final showFront = angle > math.pi / 2;
      return Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0015)
          ..rotateY(showFront ? angle - math.pi : angle),
        child: KeyedSubtree(
          key: ValueKey(showFront ? 'front' : 'back'),
          child: showFront ? widget.front : widget.back,
        ),
      );
    },
  );
}

/// Cooper's level picker: the Grove is a dev-profile play-test for now.
class _LevelGate extends StatefulWidget {
  final void Function(AgencyStage stage, GroveTier tier) onStart;
  const _LevelGate({required this.onStart});

  @override
  State<_LevelGate> createState() => _LevelGateState();
}

class _LevelGateState extends State<_LevelGate> {
  GroveTier _tier = GroveTier.t1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.ivory,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Same or Different', style: AppTypography.heading2),
              const SizedBox(height: AppSpacing.md),
              // The tier: which kind of difference the "different" pairs
              // have (MATCHING_GROVE_SPEC.md §13).
              // Six tiers in two rows of three, so they fit an SE.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Wrap(
                  key: const ValueKey('grove-tier'),
                  alignment: WrapAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final t in GroveTier.values)
                      SizedBox(
                        width: 200,
                        child: ChoiceChip(
                          key: ValueKey('grove-tier-${t.name}'),
                          visualDensity: VisualDensity.compact,
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(t.pickerLabel),
                          ),
                          selected: _tier == t,
                          onSelected: (_) => setState(() => _tier = t),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final stage in AgencyStage.values)
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: FilledButton(
                        key: ValueKey('grove-start-${stage.name}'),
                        onPressed: () => widget.onStart(stage, _tier),
                        child: Text(stage.label),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                onPressed: () => context.go(AppRoutes.home),
                child: const Text('Back'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
