import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../app/config.dart';
import '../../../app/router.dart';
import '../../../app/state/profile_state.dart';
import '../../../models/agency_stage.dart';
import '../../../models/game_status.dart';
import '../../../ui/components/answer_bubble.dart';
import '../../../ui/components/arc_flight.dart';
import '../../../ui/components/continue_bar.dart';
import '../../../ui/components/drifting_notes.dart';
import '../../../ui/components/game_screen_layout.dart';
import '../../../ui/components/round_set_end.dart';
import '../../../ui/theme/theme.dart';
import '../../drag_rescue.dart';
import '../../game_levels.dart';
import '../../../app/state/round_log.dart';
import '../../game_session.dart';
import '../../high_low/ordering/ordering_slot.dart';
import '../../high_low/widgets/character_art.dart';
import '../../high_low/widgets/high_low_header.dart';
import '../../high_low/widgets/instrument_look_image.dart';
import '../../high_low/widgets/speaking_pulse.dart';
import '../models/bright_dark_layout.dart';
import '../models/bright_dark_round.dart';
import '../state/bright_dark_game_state.dart';
import '../widgets/garden_creature.dart';

/// The Bright & Dark screen (card 232) — see [BrightDarkGameState] and
/// [BrightDarkLayout]. Cooper's play-test for now: he picks the tier and
/// agency at the gate, and a set is not counted.
class BrightDarkScreen extends StatefulWidget {
  /// Injected by tests; the screen makes its own otherwise.
  final BrightDarkGameState? gameState;

  /// Show the level picker even with an injected game (tests of the picker).
  final bool showPicker;

  /// How a stone (or a child's library tile) opens it; see [GameEntry].
  final GameEntry? entry;

  const BrightDarkScreen({
    super.key,
    this.gameState,
    this.showPicker = false,
    this.entry,
  });

  @override
  State<BrightDarkScreen> createState() => _BrightDarkScreenState();
}

class _BrightDarkScreenState extends State<BrightDarkScreen> {
  late final BrightDarkGameState _game;
  late final bool _ownsGame;
  bool _choosing = true;
  Timer? _setEndTimer;
  final GlobalKey _sceneKey = GlobalKey();

  /// Decide: the garden the dragged instrument is over, lit so the child
  /// can see the invisible line has been crossed (card 232).
  ChordQuality? _hoverGarden;
  Offset? _hoverPoint;

  @override
  void initState() {
    super.initState();
    _ownsGame = widget.gameState == null;
    _game =
        widget.gameState ??
        BrightDarkGameState(totalPrompts: widget.entry?.rounds);
    _game.addListener(_onChanged);
    _choosing = _pickerFor();
    if (!_choosing) {
      if (_ownsGame) {
        final entry =
            widget.entry ??
            GameEntry.forActiveChild(context, gameId: GameLevels.brightDark);
        _game
          ..agencyStage = entry.agency
          ..tier =
              BrightDarkTier.values[GameLevels.clamp(
                GameLevels.brightDark,
                entry.level ?? 0,
              )];
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _game.startGame());
    }
  }

  /// Started from Cooper's picker: a play-test, never recorded.
  bool _picked = false;

  void _start(AgencyStage stage, BrightDarkTier tier) {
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
    gameType: GameLevels.brightDark,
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
    final layout = BrightDarkLayout(
      MediaQuery.sizeOf(context),
      insets: MediaQuery.paddingOf(context),
    );
    return GameScreenLayout(
      dots: _dots,

      background: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fromRect(
            rect: layout.imageRect,
            child: Image.asset(BrightDarkLayout.background, fit: BoxFit.fill),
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
        guidanceText: _game.guidanceText,
        skipEnabled: _game.status != GameStatus.completed,
        onSkip: () => _game.escape(endSet: widget.entry?.hosted ?? false),
      ),
      body: const SizedBox.shrink(),
      scrollableBody: false,
    );
  }

  Widget _buildScene(BrightDarkLayout layout) {
    final round = _game.currentRound;
    return Stack(
      key: _sceneKey,
      clipBehavior: Clip.none,
      children: [
        for (final g in ChordQuality.values) _gardenGlow(layout, g),
        for (final name in BrightDarkLayout.creatures.keys)
          _buildCreature(layout, name),
        // Placed instruments, back to front, then the portal's.
        if (round != null) ..._buildInstruments(layout, round),
        if (round != null && _game.ghost != null)
          _buildGhost(layout, round, _game.ghost!),
        if (_game.showsPiper) _buildPiper(layout),
        if (_game.showsClef) _buildClef(layout),
        if (round != null && _game.agencyStage == AgencyStage.explore)
          for (var slot = 0; slot < round.slots.length; slot++)
            if (_game.bubblesShown || _game.burstSlot == slot)
              _buildBubble(layout, round, slot),
        if (_game.showArrow)
          Positioned.fromRect(
            rect: ContinueBar.rectFor(layout.screen, layout.insets),
            child: ContinueBar(onTap: _game.tapArrow),
          ),
      ],
    );
  }

  /// A garden lit while a dragged instrument is over it, with the free
  /// place it would go to glowing brightest.
  Widget _gardenGlow(BrightDarkLayout layout, ChordQuality garden) {
    final on = _hoverGarden == garden;
    final left = garden == ChordQuality.dark;
    final rect = left
        ? Rect.fromLTRB(0, 0, layout.portalLeft, layout.screen.height)
        : Rect.fromLTRB(
            layout.portalRight,
            0,
            layout.screen.width,
            layout.screen.height,
          );
    final round = _game.currentRound;
    int? target;
    if (on && round != null && _hoverPoint != null) {
      final free = _game.freeIn(garden);
      if (free.isNotEmpty) {
        target = layout.nearestFree(garden, _hoverPoint!, free);
      }
    }
    final glowColour = left ? const Color(0xFFB9A7FF) : const Color(0xFFFFE08A);
    return Positioned.fill(
      key: ValueKey('bd-glow-${garden.name}'),
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: glowColour.withValues(alpha: 0.16),
                  ),
                ),
              ),
              if (target != null)
                Positioned.fromRect(
                  rect: Rect.fromCenter(
                    center: layout.destination(garden, target),
                    width: layout.destinationWidth(garden, target) * 1.1,
                    height: layout.destinationWidth(garden, target) * 0.45,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.rectangle,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: glowColour.withValues(alpha: 0.9),
                          blurRadius: 24,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCreature(BrightDarkLayout layout, String name) {
    final sheet = CreatureSheet.all[name]!;
    final garden = BrightDarkLayout.darkCreatures.contains(name)
        ? ChordQuality.dark
        : ChordQuality.bright;
    return Positioned.fromRect(
      key: ValueKey('bd-creature-$name'),
      rect: layout.creatureRect(name, sheet.aspect, belowFeet: sheet.belowFeet),
      child: IgnorePointer(
        child: GardenCreature(
          sheet: sheet,
          reactions: _game.reactionsOf(garden),
        ),
      ),
    );
  }

  List<Widget> _buildInstruments(
    BrightDarkLayout layout,
    BrightDarkRound round,
  ) {
    final count = round.slots.length;
    final order = [for (var s = 0; s < count; s++) s]
      // Placed ones first (they sit in the painting, behind the portal's),
      // the back destinations before the front.
      ..sort((a, b) {
        final pa = _game.placedAt(a), pb = _game.placedAt(b);
        if (pa == null && pb == null) return a - b;
        if (pa == null) return 1;
        if (pb == null) return -1;
        return pa - pb;
      });
    return [for (final slot in order) _buildInstrument(layout, round, slot)];
  }

  /// Decide's ghosted drag (card 158): a see-through copy of an instrument
  /// still in the portal, carried to where a right drop would put it, on
  /// the arc a hand would take. Takes no touches.
  Widget _buildGhost(
    BrightDarkLayout layout,
    BrightDarkRound round,
    ({int slot, int dest}) ghost,
  ) {
    final chord = round.slots[ghost.slot];
    final from = layout.slotRect(ghost.slot, round.slots.length);
    final to = layout.placedRect(chord.quality, ghost.dest);
    final w = from.width * chord.instrument.displaySizeScale;
    return ArcFlight(
      key: ValueKey('bd-ghost-${_game.ghostPass}'),
      from: from.bottomCenter,
      to: to.bottomCenter,
      size: Size.square(w),
      toScale: to.width / from.width,
      flying: true,
      duration: DragRescue.flight,
      child: IgnorePointer(
        child: Opacity(
          opacity: DragRescue.opacity,
          child: InstrumentLookImage(chord.instrument.looks[chord.variant]),
        ),
      ),
    );
  }

  Widget _buildInstrument(
    BrightDarkLayout layout,
    BrightDarkRound round,
    int slot,
  ) {
    final chord = round.slots[slot];
    final count = round.slots.length;
    final dest = _game.placedAt(slot);
    final full = dest == null
        ? layout.slotRect(slot, count)
        : layout.placedRect(chord.quality, dest);
    // The instrument's own display scale (the xylophone reads large at the
    // shared size), standing on the same feet.
    final w = full.width * chord.instrument.displaySizeScale;
    final rect = Rect.fromLTWH(full.center.dx - w / 2, full.bottom - w, w, w);
    final box = rect.width;
    final look = chord.instrument.looks[chord.variant];
    final playing = _game.playingSlot == slot;
    final landed = _game.landed(slot);

    Widget art = SizedBox.square(
      dimension: box,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedScale(
            scale: playing ? 1.1 : 1.0,
            duration: AppAnimations.medium,
            curve: AppAnimations.bounceCurve,
            child: InstrumentLookImage(look),
          ),
          Positioned(
            top: -box * 0.15,
            child: DriftingNotes(size: box, active: playing),
          ),
          if (landed && _game.agencyStage != AgencyStage.observe)
            Positioned(
              right: -box * 0.04,
              top: box * 0.02,
              child: PlacementTick(size: (box * 0.36).clamp(18.0, 30.0)),
            ),
        ],
      ),
    );

    Widget child = GestureDetector(
      key: ValueKey('bd-instrument-$slot'),
      onTap: () => _game.tapInstrument(slot),
      child: art,
    );

    if (dest == null && _game.canDrag) {
      child = Draggable<int>(
        data: slot,
        // Held by its centre, so the finger IS the instrument's position
        // and the lit garden always agrees with where it lands (card 221).
        dragAnchorStrategy: (_, _, _) => Offset(box / 2, box / 2),
        onDragStarted: _game.dragStarted,
        onDragUpdate: (d) => _hover(layout, d.globalPosition),
        onDragEnd: (d) {
          final centre = _local(d.offset + Offset(box / 2, box / 2));
          setState(() {
            _hoverGarden = null;
            _hoverPoint = null;
          });
          if (centre == null) return;
          final garden = layout.gardenAt(centre);
          if (garden == null) {
            _game.dropInPortal(slot);
            return;
          }
          final free = _game.freeIn(garden);
          _game.dropInGarden(
            slot,
            garden,
            free.isEmpty ? 0 : layout.nearestFree(garden, centre, free),
          );
        },
        feedback: Opacity(
          opacity: 0.9,
          child: SizedBox.square(
            dimension: box,
            child: InstrumentLookImage(look),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: art),
        child: child,
      );
    }

    return AnimatedPositioned.fromRect(
      key: ValueKey('bd-slot-$slot'),
      rect: rect,
      duration: BrightDarkGameState.flight,
      curve: Curves.easeInOutCubic,
      child: child,
    );
  }

  Offset? _local(Offset global) {
    final scene = _sceneKey.currentContext?.findRenderObject();
    if (scene is! RenderBox || !scene.hasSize) return null;
    return scene.globalToLocal(global);
  }

  void _hover(BrightDarkLayout layout, Offset global) {
    final p = _local(global);
    final garden = p == null ? null : layout.gardenAt(p);
    if (garden != _hoverGarden || garden != null) {
      setState(() {
        _hoverGarden = garden;
        _hoverPoint = p;
      });
    }
  }

  static const double bubbleSize = 38;
  static const double bubbleHit = 60;

  /// Identical bubbles, each just BELOW its own instrument (Cooper,
  /// 2026-12-04) — never placed by the answer (card 231).
  Widget _buildBubble(
    BrightDarkLayout layout,
    BrightDarkRound round,
    int slot,
  ) {
    final r = layout.slotRect(slot, round.slots.length);
    final c = Offset(
      r.center.dx,
      AnswerBubble.centreBelow(
        artBottom: r.bottom,
        screenHeight: layout.screen.height,
        insets: layout.insets,
        size: bubbleSize,
        hitSize: bubbleHit,
      ),
    );
    return Positioned(
      key: ValueKey('bd-bubble-$slot'),
      left: c.dx - bubbleHit / 2,
      top: c.dy - bubbleHit / 2,
      child: AnswerBubble(
        size: bubbleSize,
        hitSize: bubbleHit,
        bursting: _game.burstSlot == slot,
        wiggles: _game.wigglesOf(slot),
        awake: _game.bubblesActive || _game.burstSlot == slot,
        onPop: _game.bubblesActive ? () => _game.popBubble(slot) : null,
      ),
    );
  }

  CharacterPose get _pose {
    if (_game.agencyStage == AgencyStage.observe) return CharacterPose.speaking;
    if (_game.resolved) return CharacterPose.celebrating;
    if (_game.isConsidering) return CharacterPose.thinking;
    return CharacterPose.speaking;
  }

  Widget _character(CharacterArt art, double height) => GestureDetector(
    key: ValueKey('bd-${art.name}'),
    // Tap a character to hear every chord again.
    onTap: _game.replay,
    child: SpeakingPulse.builder(
      speaking: _game.speakingIsPiper == (art == CharacterArt.piper),
      line: _game.speakingLine?.assetName,
      generation: _game.speakingGeneration,
      builder: (context, amplitude, mouth) =>
          CharacterSprite(art: art, pose: _pose, mouth: mouth, height: height),
    ),
  );

  /// Piper peeking in from the bottom-left, shoulders up (Cooper,
  /// 2026-11-21): the screen's bottom edge crops her.
  Widget _buildPiper(BrightDarkLayout layout) => Positioned(
    left: layout.piperLeft,
    bottom: -layout.piperHeight * BrightDarkLayout.piperCrop,
    child: _character(CharacterArt.piper, layout.piperHeight),
  );

  Widget _buildClef(BrightDarkLayout layout) {
    final h = layout.clefHeight;
    final feet = layout.clefFeet;
    return Positioned(
      left: feet.dx - h,
      width: h * 2,
      bottom: layout.screen.height - feet.dy,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: _character(CharacterArt.clef, h),
      ),
    );
  }
}

/// Cooper's level picker: Bright & Dark is a dev-profile play-test for now.
class _LevelGate extends StatefulWidget {
  final void Function(AgencyStage stage, BrightDarkTier tier) onStart;
  const _LevelGate({required this.onStart});

  @override
  State<_LevelGate> createState() => _LevelGateState();
}

class _LevelGateState extends State<_LevelGate> {
  BrightDarkTier _tier = BrightDarkTier.t1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.ivory,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Bright & Dark', style: AppTypography.heading2),
              const SizedBox(height: AppSpacing.md),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final t in BrightDarkTier.values)
                      SizedBox(
                        width: 280,
                        child: ChoiceChip(
                          key: ValueKey('bd-tier-${t.name}'),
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
                        key: ValueKey('bd-start-${stage.name}'),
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
