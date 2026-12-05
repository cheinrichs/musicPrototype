import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../drag_rescue.dart';
import '../../../app/config.dart';
import '../../../app/router.dart';
import '../../../app/state/dev_settings_state.dart';
import '../../../app/state/profile_state.dart';
import '../../../models/agency_stage.dart';
import '../../../models/game_status.dart';
import '../../../ui/components/answer_bubble.dart';
import '../../../ui/components/arc_flight.dart';
import '../../../ui/components/continue_bar.dart';
import '../../../ui/components/dev_setup_overlay.dart';
import '../../../ui/components/drifting_notes.dart';
import '../../../ui/components/drop_snap.dart';
import '../../../ui/components/game_screen_layout.dart';
import '../../../ui/components/round_set_end.dart';
import '../../../ui/theme/theme.dart';
import '../../game_levels.dart';
import '../../../app/state/round_log.dart';
import '../../game_session.dart';
import '../../high_low/models/high_low_instrument.dart';
import '../../high_low/models/scene_layout.dart';
import '../../high_low/ordering/ordering_slot.dart';
import '../../high_low/widgets/character_art.dart';
import '../../high_low/widgets/high_low_header.dart';
import '../../high_low/widgets/instrument_look_image.dart';
import '../../high_low/widgets/speaking_pulse.dart';
import '../../high_low/models/asker_place.dart';
import '../models/loud_quiet_layout.dart';
import '../models/loud_quiet_round.dart';
import '../state/loud_quiet_game_state.dart';
import '../widgets/dial_needle.dart';

/// The Loud or Quiet screen (Trello card 162): Piper at the left, the
/// instruments on stumps through the middle, the dial on the right with Clef
/// on its middle platform. See [LoudQuietLayout] and [LoudQuietGameState].
///
/// **Built directly, not on a shared template** (card 162). Shared with
/// High vs Low: how a set starts and ends ([GameEntry], [GameSession]), the
/// header and caption, the character sprites, the drop slot and tick, the
/// flight arc, the continue bar, the drifting notes, Explore's bubbles. Still
/// duplicated: the stump drawing and the instrument button.
///
/// **No Listen Again button** (card 195): tapping either character replays
/// the round, the character first and then the sounds.
class LoudQuietScreen extends StatefulWidget {
  /// Injected by tests; the screen makes its own otherwise.
  final LoudQuietGameState? gameState;

  /// What set to play (see [GameEntry]); null plays the active child's own
  /// set. Given, it also skips the dev gate.
  final GameEntry? entry;

  const LoudQuietScreen({super.key, this.gameState, this.entry});

  @override
  State<LoudQuietScreen> createState() => _LoudQuietScreenState();
}

class _LoudQuietScreenState extends State<LoudQuietScreen> {
  late final LoudQuietGameState _game;
  late final bool _ownsGame;
  bool _showDevGate = false;
  bool _hovering = false;

  /// The scene's own box, for turning a drag's global position into the
  /// layout's coordinates, and where on the instrument the finger holds it
  /// (card 221: the drop is judged by the instrument, not the finger).
  final GlobalKey _sceneKey = GlobalKey();
  final SpriteGrip _grip = SpriteGrip();

  @override
  void initState() {
    super.initState();
    _ownsGame = widget.gameState == null;
    // The round count comes from the one shared per-agency setting (Trello
    // card 196), read live so the dev screen's change takes effect.
    _game =
        widget.gameState ??
        LoudQuietGameState(
          roundSetLength: _devSettings().roundSetLength,
          totalPrompts: widget.entry?.rounds,
          // Its own ladder (card 220), with any gaps tuned on this device.
          ladder: _devSettings().loudQuietLadder,
        );
    _game.addListener(_onChanged);

    final canUseDevTools = _profileState()?.canUseDevTools ?? devToolsEnabled;
    _showDevGate =
        canUseDevTools && widget.gameState == null && widget.entry == null;
    if (!_showDevGate) {
      if (widget.gameState == null) {
        // The set asked for, or the child's own — as High vs Low does.
        final entry =
            widget.entry ??
            GameEntry.forActiveChild(context, gameId: GameLevels.loudQuiet);
        _game.agencyStage = entry.agency;
        // The child's own step on Loud or Quiet's ladder (card 220) — its
        // level in THIS game, never High vs Low's tier.
        _game.step = GameLevels.clamp(GameLevels.loudQuiet, entry.level ?? 0);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _game.startGame());
    }
  }

  /// The app always provides this; tests without it get the defaults.
  DevSettingsState _devSettings() {
    try {
      return context.read<DevSettingsState>();
    } on ProviderNotFoundException {
      return DevSettingsState();
    }
  }

  ProfileState? _profileState() {
    try {
      return context.read<ProfileState>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _startFromDevGate() {
    final dev = context.read<DevSettingsState>();
    _game
      ..agencyStage = dev.agencyStage
      ..ladder = dev.loudQuietLadder
      ..step = dev.loudQuietStep
      ..roundOrder = dev.roundOrder
      ..roundSetLength = dev.roundSetLength;
    setState(() => _showDevGate = false);
    _game.startGame();
  }

  SetReport get _setReport => SetReport(
    gameType: 'loud_quiet',
    agency: _game.agencyStage,
    rounds: _game.records,
    correctCount: _game.correctCount,
    level: _game.playedStep,
  );

  RoundSource get _logSource =>
      widget.entry?.hosted ?? false ? RoundSource.stone : RoundSource.library;

  void _onChanged() {
    // Once per set — the screen stays up for the full bar's beat.
    if (_game.status == GameStatus.completed && _setEndTimer == null) {
      final report = _setReport;
      RoundLogging.logSet(context, report, source: _logSource);
      // Hosted (a stone): the report goes back to the host, which records
      // it and decides what comes next. Off the listener, and only once.
      final onFinished = widget.entry?.onFinished;
      if (onFinished != null) {
        _setEndTimer = Timer(Duration.zero, () {
          if (mounted) onFinished(report);
        });
        setState(() {});
        return;
      }
      // Counted, and agency advanced, the way every game's set is: the
      // child's agency is one value, whichever game moves it.
      GameSession.recordFinishedSet(context, report);
      // The bar is full: show it so for a beat, then the set really ends
      // (Trello card 196) — to the games screen, never a silent restart.
      _setEndTimer = Timer(RoundSetEnd.beat, () {
        if (mounted) RoundSetEnd.leave(context);
      });
    }
    setState(() {});
  }

  /// Ends the set once its bar has shown full — see [_onChanged].
  Timer? _setEndTimer;

  /// The round dots (card 223), from the source the game was entered with:
  /// its own set (the library), or the stone it is one part of — where a
  /// round of any game is one dot of the stone's total.
  (int, int) get _dots {
    final g = _game;
    final done = g.status == GameStatus.completed
        ? g.records.length
        : g.currentPromptIndex;
    return (widget.entry?.progress ?? const ProgressSource.ownSet()).dots(
      roundsDone: done,
      rounds: g.totalPrompts,
      skipped: g.records.where((r) => r.skipped).length,
    );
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
    if (_showDevGate) {
      return Scaffold(
        body: DevSetupOverlay(onStart: _startFromDevGate, loudQuiet: true),
      );
    }
    final size = MediaQuery.sizeOf(context);
    final insets = MediaQuery.paddingOf(context);
    final layout = LoudQuietLayout(
      size,
      insets: insets,
      // Two or three instruments, fixed for the set (card 220).
      instrumentCount: _game.ladder.instrumentCountAt(_game.playedStep),
      askerOnly: _game.agencyStage != AgencyStage.observe,
    );

    return Stack(
      children: [
        GameScreenLayout(
          dots: _dots,

          background: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/images/backgrounds/MeadowWidescreen.png',
                fit: BoxFit.cover,
              ),
              _buildScene(layout),
            ],
          ),
          header: HighLowHeader(
            onClose: () {
              // Leaving is its own logged event (card 196).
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
            guidanceText: _game.guidanceText,
            skipEnabled: _game.status != GameStatus.completed,
            onSkip: () => _game.escape(endSet: widget.entry?.hosted ?? false),
          ),
          body: const SizedBox.shrink(),
          scrollableBody: false,
        ),
      ],
    );
  }

  Widget _buildScene(LoudQuietLayout layout) {
    final round = _game.currentRound;
    final isDecide = _game.agencyStage == AgencyStage.decide;
    final slotPlatform = layout.slotPlatformFor(loud: _game.asksLoud);
    return Stack(
      key: _sceneKey,
      clipBehavior: Clip.none,
      children: [
        // The tall tree (2026-11-15): its meter drawn exactly over the
        // dial's, its canopy running off the top of the screen. The top
        // row sits above the whole scene (GameScreenLayout's header), so
        // the canopy never covers X, the bar, the caption or Skip.
        Positioned.fromRect(
          rect: layout.treeRect,
          child: Image.asset(LoudQuietLayout.treeAsset, fit: BoxFit.fill),
        ),
        ..._buildNeedle(layout),
        if (round != null)
          for (var side = 0; side < round.sideCount; side++)
            if (round.instrumentOf(side).name != 'piano')
              _buildStump(layout, side),
        if (isDecide && _game.drop != LoudQuietDrop.correct)
          _buildSlot(layout, slotPlatform),
        if (round != null)
          for (var side = 0; side < round.sideCount; side++)
            _buildInstrument(layout, side, slotPlatform),
        if ((isDecide ? _game.ghostSide : null) case final ghost?)
          if (round != null) _buildGhost(layout, round, ghost, slotPlatform),
        _buildPiper(layout),
        _buildClef(layout),
        // The child's earned way on, in the one place every game puts it
        // (Trello card 209). Gone once it has sent the instruments flying.
        if (_game.showArrow)
          Positioned.fromRect(
            rect: ContinueBar.rectFor(layout.screen, layout.insets),
            child: ContinueBar(onTap: _game.tapArrow),
          ),
        // Explore's bubbles (card 231), identical, one just below each
        // instrument's art, in front of its stump — never placed by the answer: nothing about a
        // bubble may tell the loud one from the quiet. Over everything, to be
        // tapped.
        if (round != null && _game.agencyStage == AgencyStage.explore)
          for (var side = 0; side < round.sideCount; side++)
            if (_game.bubblesShown || _game.burstSide == side)
              _buildBubble(layout, side, _bubbleCentreY(layout, side)),
      ],
    );
  }

  /// The bubble art's size and its touch square — High vs Low's (card 231:
  /// about 38 pt, padded to 60 pt for small fingers).
  static const double bubbleSize = 38;
  static const double bubbleHit = 60;

  /// [side]'s bubble: just below its own instrument's feet, in front of the
  /// stump (Cooper, 2026-12-04). Every side of a round here is the same
  /// instrument on the same ground, so the bubbles are level; nothing about
  /// a bubble follows the answer (see `HighLowScreen.bubbleCentreY`).
  double _bubbleCentreY(LoudQuietLayout layout, int side) {
    final round = _game.currentRound!;
    final instrument = round.instrumentOf(side);
    final box =
        layout.instrumentSize *
        LoudQuietLayout.scaleOf(instrument, layout.instrumentCount);
    final feet = layout.screen.height - layout.groundY;
    // Just BELOW the art, in front of the stump (Cooper, 2026-12-04).
    return AnswerBubble.centreBelow(
      artBottom: feet - box * instrument.floatFraction,
      screenHeight: layout.screen.height,
      insets: layout.insets,
      size: bubbleSize,
      hitSize: bubbleHit,
    );
  }

  Widget _buildBubble(LoudQuietLayout layout, int side, double centreY) {
    final x = layout.stumpAnchorX(side);
    return Positioned(
      key: ValueKey('lq-bubble-$side'),
      left: x - bubbleHit / 2,
      top: centreY - bubbleHit / 2,
      child: AnswerBubble(
        size: bubbleSize,
        hitSize: bubbleHit,
        bursting: _game.burstSide == side,
        wiggles: _game.wigglesOf(side),
        // Asleep until every sound has played; then all wake together. A
        // tap on a sleeping bubble does nothing.
        awake: _game.bubblesActive || _game.burstSide == side,
        onPop: _game.bubblesActive ? () => _game.popBubble(side) : null,
      ),
    );
  }

  /// The needle — a complete gesture per sound, home to rest at the quiet
  /// end — and, at Decide, the lock over its knob (card 208).
  List<Widget> _buildNeedle(LoudQuietLayout layout) {
    final lockSize = layout.dialHeight * 0.16;
    final hub = layout.hubPoint;
    return [
      Positioned.fromRect(
        rect: layout.needleRect,
        child: IgnorePointer(child: DialNeedle(swing: _game.needleSwing)),
      ),
      if (_game.agencyStage == AgencyStage.decide)
        Positioned(
          left: hub.dx - lockSize / 2,
          top: hub.dy - lockSize / 2,
          child: IgnorePointer(
            child: DialLock(locked: _game.dialLocked, size: lockSize),
          ),
        ),
    ];
  }

  Widget _buildStump(LoudQuietLayout layout, int side) {
    const surface = SceneLayout.stumpSurfaceFraction;
    final width = SceneLayout.stumpWidthFor(
      layout.instrumentSize,
      layout.instrumentCount,
    );
    // Alternating stumps, so neighbours never match.
    final isA = side.isEven;
    final height = width * (isA ? 794 / 1512 : 781 / 1506);
    final groundTop = layout.screen.height - layout.groundY;
    return Positioned(
      left: layout.stumpAnchorX(side) - width / 2,
      top: groundTop - height * surface,
      child: Image.asset(
        isA
            ? 'assets/images/backgrounds/props/StumpA.png'
            : 'assets/images/backgrounds/props/StumpB.png',
        width: width,
        height: height,
      ),
    );
  }

  /// The slot is drawn here, but what lands on it is decided by [DropSnap]
  /// from the dragged instrument's own position (card 221) — see
  /// [_buildInstrument]'s drag callbacks. Its highlight comes from the same
  /// test, so a lit slot always accepts.
  Widget _buildSlot(LoudQuietLayout layout, int platform) {
    return Positioned.fromRect(
      rect: layout.slotRect(platform),
      child: OrderingSlot(
        key: const ValueKey('lq-slot'),
        state: _hovering ? SlotState.hovering : SlotState.empty,
        size: layout.slotRect(platform).size,
      ),
    );
  }

  /// Where the centre of a [box]-sized instrument whose top-left is at
  /// [globalTopLeft] sits, in the layout's coordinates.
  Offset? _sceneCentre(Offset globalTopLeft, double box) {
    final scene = _sceneKey.currentContext?.findRenderObject();
    if (scene is! RenderBox || !scene.hasSize) return null;
    return scene.globalToLocal(globalTopLeft) + Offset(box / 2, box / 2);
  }

  void _setHovering(bool hovering) {
    if (_hovering != hovering) setState(() => _hovering = hovering);
  }

  /// Decide's ghosted drag (card 158): a see-through copy of the correct
  /// instrument carried from its stump to the slot on the same arc as a
  /// correct drop. Takes no touches: the real one is still the one to drag.
  Widget _buildGhost(
    LoudQuietLayout layout,
    LoudQuietRound round,
    int side,
    int slotPlatform,
  ) {
    final instrument = round.instrumentOf(side);
    final box =
        layout.instrumentSize *
        LoudQuietLayout.scaleOf(instrument, layout.instrumentCount);
    return ArcFlight(
      key: ValueKey('lq-ghost-${_game.ghostPass}'),
      from: Offset(
        layout.stumpAnchorX(side),
        layout.screen.height - layout.groundY - box * instrument.floatFraction,
      ),
      to: layout.platform(slotPlatform),
      size: Size.square(box),
      toScale: layout.placedSize / box,
      flying: true,
      duration: DragRescue.flight,
      child: IgnorePointer(
        child: Opacity(
          opacity: DragRescue.opacity,
          child: InstrumentLookImage(
            HighLowInstrument.looksForRound(round.instruments)[side],
          ),
        ),
      ),
    );
  }

  Widget _buildInstrument(LoudQuietLayout layout, int side, int slotPlatform) {
    final round = _game.currentRound!;
    final instrument = round.instrumentOf(side);
    final box =
        layout.instrumentSize *
        LoudQuietLayout.scaleOf(instrument, layout.instrumentCount);
    final lift = box * instrument.floatFraction;
    // Every side its own look where the art allows — three sides of one
    // instrument are three tellable-apart sprites (see
    // HighLowInstrument.looksFor). Appearance only: which instruments may
    // play a step is the ladder's room rule, never this.
    final look = HighLowInstrument.looksForRound(round.instruments)[side];
    final feet = Offset(
      layout.stumpAnchorX(side),
      layout.screen.height - layout.groundY - lift,
    );
    final playing = _game.playingIndex == side;

    Widget button = GestureDetector(
      key: ValueKey('lq-instrument-$side'),
      onTap: () => _game.tapInstrument(side),
      child: SizedBox.square(
        dimension: box,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            AnimatedScale(
              scale: playing ? 1.12 : 1.0,
              duration: AppAnimations.medium,
              curve: AppAnimations.bounceCurve,
              child: InstrumentLookImage(look),
            ),
            Positioned(
              top: -box * 0.15,
              child: DriftingNotes(size: box, active: playing),
            ),
          ],
        ),
      ),
    );

    // Observe's flight onto the meter (card 231): once this side's turn
    // comes it is carried along the shared arc to its own end of the dial —
    // the loud one to the loud end, the quiet one to the quiet end — and
    // stays there until the round turns.
    final flight = _game.observeFlightOf(side);
    if (flight != null && flight.airborne) {
      return ArcFlight(
        key: ValueKey('lq-observe-flight-$side'),
        from: feet,
        to: layout.platform(
          layout.slotPlatformFor(loud: side == round.loudSide),
        ),
        size: Size.square(box),
        toScale: layout.placedSize / box,
        flying: true,
        duration: LoudQuietGameState.observeFlightStepDuration,
        child: button,
      );
    }

    // A correct answer flies to the asked-for end: Decide's drop, and
    // Explore's popped bubble (card 231) once its burst has played.
    final landed =
        _game.drop == LoudQuietDrop.correct && _game.lastDropSide == side;
    if (landed && _game.agencyStage != AgencyStage.observe) {
      return ArcFlight(
        key: ValueKey('lq-flight-$side'),
        from: feet,
        to: layout.platform(slotPlatform),
        size: Size.square(box),
        toScale: layout.placedSize / box,
        flying: true,
        duration: _game.agencyStage == AgencyStage.explore
            ? LoudQuietGameState.bubbleFlight
            : const Duration(milliseconds: 600),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            button,
            Positioned(
              right: -box * 0.06,
              top: box * 0.02,
              child: PlacementTick(size: (box * 0.4).clamp(20.0, 34.0)),
            ),
          ],
        ),
      );
    }

    if (_game.canDrop) {
      final slots = {slotPlatform: layout.slotRect(slotPlatform)};
      final radius = DropSnap.radiusFor(box);
      int? landsOn(Offset globalTopLeft) {
        final centre = _sceneCentre(globalTopLeft, box);
        return centre == null ? null : DropSnap.resolve(centre, slots, radius);
      }

      button = Draggable<int>(
        data: side,
        dragAnchorStrategy: _grip.anchor,
        onDragStarted: _game.dragStarted,
        onDragUpdate: (d) =>
            _setHovering(landsOn(_grip.topLeftFor(d.globalPosition)) != null),
        onDragEnd: (d) {
          _setHovering(false);
          if (landsOn(d.offset) != null) {
            _game.dropInstrument(side);
            return;
          }
          final centre = _sceneCentre(d.offset, box);
          final miss = centre == null ? null : DropSnap.nearest(centre, slots);
          if (miss != null) _game.missDrop(side, miss.distance);
        },
        feedback: Opacity(
          opacity: 0.85,
          child: SizedBox.square(
            dimension: box,
            child: InstrumentLookImage(look),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: button),
        child: button,
      );
    }

    return Positioned(
      left: feet.dx - box / 2,
      top: feet.dy - box,
      child: button,
    );
  }

  /// Which pose a character shows: only the one whose pole this round asks
  /// about changes — celebrating a correct answer, thinking while a nudge
  /// plays or a wrong drop settles back.
  CharacterPose _poseFor({required bool asking}) {
    if (!asking || _game.agencyStage == AgencyStage.observe) {
      return CharacterPose.speaking;
    }
    if (_game.drop == LoudQuietDrop.correct) return CharacterPose.celebrating;
    if (_game.isConsidering || _game.drop == LoudQuietDrop.retry) {
      return CharacterPose.thinking;
    }
    return CharacterPose.speaking;
  }

  Widget _character({
    required String key,
    required CharacterArt art,
    required CharacterPose pose,
    required double height,
  }) => GestureDetector(
    key: ValueKey(key),
    // Tap a character to hear the round again (card 195).
    onTap: () => _game.tapCharacter(piper: art == CharacterArt.piper),
    // The speaker's mouth follows her line's envelope, as on High vs Low.
    child: SpeakingPulse.builder(
      speaking: _game.speakingIsPiper == (art == CharacterArt.piper),
      line: _game.speakingLine?.assetName,
      generation: _game.speakingGeneration,
      builder: (context, amplitude, mouth) =>
          CharacterSprite(art: art, pose: pose, mouth: mouth, height: height),
    ),
  );

  /// Card 222: at Explore and Decide only the asking character is on
  /// screen, in Piper's place (see [AskerPlace]) — Clef for loud, Piper for
  /// quiet. Null at Observe, where both stay.
  AskerPlace? _askerPlace(LoudQuietLayout layout) =>
      _game.agencyStage == AgencyStage.observe
      ? null
      : AskerPlace(
          screen: layout.screen,
          insets: layout.insets,
          piperHeight: layout.piperHeight,
          piperLeftInset: layout.piperLeftInset,
          sceneLift: layout.sceneLift,
        );

  Widget _buildPiper(LoudQuietLayout layout) {
    final asker = _askerPlace(layout);
    final present = asker == null || !_game.asksLoud;
    return AnimatedPositioned(
      key: const ValueKey('lq-piper-slot'),
      duration: AskerPlace.swap,
      curve: present ? AskerPlace.arriving : AskerPlace.leaving,
      left: layout.piperLeftInset - (present ? 0 : asker.offLeft),
      bottom: layout.screen.height - layout.piperFeetY,
      child: IgnorePointer(
        ignoring: !present,
        child: _character(
          key: 'lq-piper',
          art: CharacterArt.piper,
          pose: _poseFor(asking: !_game.asksLoud),
          height: layout.piperHeight,
        ),
      ),
    );
  }

  /// Clef: on the dial's middle platform at Observe; at Explore and Decide
  /// in Piper's place when she asks, off the left edge when she doesn't.
  Widget _buildClef(LoudQuietLayout layout) {
    final asker = _askerPlace(layout);
    final present = asker == null || _game.asksLoud;
    final h = asker?.clefHeight ?? layout.characterHeight;
    final feet = asker?.clefFeet ?? layout.clefPerch;
    return AnimatedPositioned(
      key: const ValueKey('lq-clef-slot'),
      duration: AskerPlace.swap,
      curve: present ? AskerPlace.arriving : AskerPlace.leaving,
      left: feet.dx - h - (present ? 0 : asker.offLeft),
      width: h * 2,
      bottom: layout.screen.height - feet.dy,
      child: IgnorePointer(
        ignoring: !present,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: _character(
            key: 'lq-clef',
            art: CharacterArt.clef,
            pose: _poseFor(asking: _game.asksLoud),
            height: h,
          ),
        ),
      ),
    );
  }
}
