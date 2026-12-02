import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../app/router.dart';
import '../../../app/state/progress_state.dart';
import '../../../app/state/skill_state.dart';
import '../../../models/concept_tier.dart';
import '../../../models/game_status.dart';
import '../../../models/musical_skill.dart';
import '../../../ui/components/drifting_notes.dart';
import '../../../ui/components/drop_snap.dart';
import '../../../ui/components/game_screen_layout.dart';
import '../../../ui/theme/theme.dart';
import '../models/scene_layout.dart';
import '../models/high_low_instrument.dart';
import '../widgets/high_low_header.dart';
import '../widgets/instrument_look_image.dart';
import '../widgets/character_art.dart';
import '../widgets/speaking_pulse.dart';
import '../widgets/retry_settle.dart';
import 'ordering_game_state.dart';
import 'ordering_layout.dart';
import 'ordering_slot.dart';

/// High/Low's A4 ordering screen (Trello card 11, Panel 3): drag each
/// instrument from its stump onto a platform of the tree, highest at the
/// top.
///
/// - An instrument **sounds as it lands**.
/// - **Nothing is checked until every platform in play is filled.** No
///   confirm button.
/// - Right placements get a **green tick that stays**. Wrong ones **wiggle
///   and travel back to their stumps** — the same [RetrySettle] a wrong drag
///   uses at A2, deliberately not a second wobble. **Nothing at all marks a
///   wrong one**: no cross, no red, no colour change ("describe the answer,
///   not the attempt").
/// - **The layout never reflows.** An instrument that leaves its stump leaves
///   a greyed ghost there, so children can re-find things by position.
class OrderingScreen extends StatefulWidget {
  /// The persistent hint for the adult (the reference app keeps one on
  /// screen the whole time — it is not triggered by a mistake).
  /// How visible the greyed ghost is on a stump whose instrument is away —
  /// enough to read against the meadow and bark, since it exists as a
  /// position cue for a child re-finding an instrument.
  static const ghostOpacity = 0.35;

  static const caption = 'Order them, highest on top.';

  final ConceptTier tier;

  /// Supplied by tests; otherwise the screen makes and disposes its own.
  final OrderingGameState? state;

  const OrderingScreen({super.key, required this.tier, this.state});

  @override
  State<OrderingScreen> createState() => _OrderingScreenState();
}

/// How an instrument is getting back to its stump: from the platform it was
/// sent back from, or from wherever a missed drop was released.
class _Journey {
  final int serial;
  final int? slot;
  final Offset? releasedFrom;
  const _Journey.fromSlot(this.serial, int this.slot) : releasedFrom = null;
  const _Journey.fromRelease(this.serial, Offset this.releasedFrom)
    : slot = null;
}

class _OrderingScreenState extends State<OrderingScreen> {
  late final OrderingGameState _state;
  late final bool _ownsState;
  late final ConfettiController _confetti;

  final GlobalKey _sceneKey = GlobalKey();
  int? _hoverSlot;
  final Set<int> _dragging = {};
  final Map<int, _Journey> _journeys = {};
  int _journeySerial = 0;
  int _lastReturnSerial = 0;
  GameStatus _lastStatus = GameStatus.notStarted;

  @override
  void initState() {
    super.initState();
    _ownsState = widget.state == null;
    _state = widget.state ?? OrderingGameState(tier: widget.tier);
    _state.addListener(_onChanged);
    _confetti = ConfettiController(duration: AppAnimations.confettiBurst);
    if (_state.status == GameStatus.notStarted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _state.startGame();
      });
    }
  }

  @override
  void dispose() {
    _state.removeListener(_onChanged);
    if (_ownsState) _state.dispose();
    _confetti.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (_state.returnSerial != _lastReturnSerial) {
      _lastReturnSerial = _state.returnSerial;
      for (final entry in _state.returnedFrom.entries) {
        _journeys[entry.key] = _Journey.fromSlot(++_journeySerial, entry.value);
      }
    }
    // Back on the tree again: the journey home is over.
    _journeys.removeWhere((note, _) => _state.isPlaced(note));

    final status = _state.status;
    if (status == GameStatus.showingFeedback &&
        _lastStatus != GameStatus.showingFeedback) {
      _confetti.play();
    }
    _lastStatus = status;

    if (status == GameStatus.completed) {
      _finishSession();
      return;
    }
    if (mounted) setState(() {});
  }

  void _finishSession() {
    context.read<ProgressState>().completeSession(
      gameType: 'high_low',
      correctCount: _state.correctCount,
      totalCount: _state.totalPrompts,
    );
    if (_state.correctCount >= 4) {
      context.read<SkillState>().awardXp(
        MusicalSkill.pitchAwareness,
        _state.correctCount * 10,
      );
    }
    final routeExtra = GoRouterState.of(context).extra as Map<String, dynamic>?;
    context.go(
      AppRoutes.reward,
      extra: {
        'correctCount': _state.correctCount,
        'totalCount': _state.totalPrompts,
        'gameType': 'high_low',
        'fromPath': routeExtra?['fromPath'] ?? false,
        'nodeId': routeExtra?['nodeId'],
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return GameScreenLayout(
      background: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/backgrounds/MeadowWidescreen.png',
            fit: BoxFit.cover,
          ),
          LayoutBuilder(
            builder: (context, constraints) =>
                _buildScene(constraints.biggest, MediaQuery.paddingOf(context)),
          ),
          IgnorePointer(
            child: Align(
              alignment: Alignment.center,
              child: ConfettiWidget(
                confettiController: _confetti,
                blastDirectionality: BlastDirectionality.explosive,
                shouldLoop: false,
                colors: const [
                  AppColors.primary,
                  AppColors.secondary,
                  AppColors.gold,
                  AppColors.correct,
                ],
                numberOfParticles: 20,
                gravity: 0.3,
              ),
            ),
          ),
        ],
      ),
      header: HighLowHeader(
        onClose: () => context.go(AppRoutes.home),
        captionText: OrderingScreen.caption,
        skipEnabled: _state.status != GameStatus.completed,
        onSkip: _state.escape,
        below: _buildReplay(),
      ),
      body: const SizedBox.shrink(),
      scrollableBody: false,
    );
  }

  // ---- scene ----

  Widget _buildScene(Size screen, EdgeInsets insets) {
    final round = _state.round;
    if (round == null) return const SizedBox.shrink();
    final layout = OrderingLayout(
      screen,
      insets: insets,
      noteCount: round.notes.length,
    );
    final n = round.notes.length;

    return Stack(
      key: _sceneKey,
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < n; i++) _buildStump(layout, i),
        Positioned.fromRect(
          rect: layout.treeRect,
          child: Image.asset(
            'assets/images/backgrounds/props/PitchTree_v2.png',
            fit: BoxFit.fill,
          ),
        ),
        _buildClef(layout),
        for (final slot in round.activeSlots) _buildSlot(layout, slot),
        for (var i = 0; i < n; i++) _buildGhost(layout, i),
        for (var i = 0; i < n; i++) _buildInstrument(layout, i),
      ],
    );
  }

  Widget _buildStump(OrderingLayout layout, int note) {
    final feet = layout.stumpFeet(note);
    final width = SceneLayout.stumpWidthFor(
      layout.stumpInstrumentSize,
      layout.noteCount,
    );
    final isA = note.isEven;
    final height = width * (isA ? 794 / 1512 : 781 / 1506);
    return Positioned(
      left: feet.dx - width / 2,
      top: feet.dy - height * SceneLayout.stumpSurfaceFraction,
      child: Image.asset(
        isA
            ? 'assets/images/backgrounds/props/StumpA.png'
            : 'assets/images/backgrounds/props/StumpB.png',
        width: width,
        height: height,
      ),
    );
  }

  Widget _buildClef(OrderingLayout layout) {
    final feet = layout.clefFeet;
    final h = layout.clefHeight;
    return Positioned(
      left: feet.dx - h,
      width: h * 2,
      top: feet.dy - h,
      height: h,
      child: Center(
        // Her mouth follows her line, as on High vs Low.
        child: SpeakingPulse.builder(
          speaking: _state.speakingLine != null,
          line: _state.speakingLine?.assetName,
          generation: _state.speakingGeneration,
          builder: (context, amplitude, mouth) => CharacterSprite(
            art: CharacterArt.clef,
            // She celebrates when the round comes out right.
            pose: _state.status == GameStatus.showingFeedback
                ? CharacterPose.celebrating
                : CharacterPose.speaking,
            mouth: mouth,
            height: h,
          ),
        ),
      ),
    );
  }

  SlotState _slotState(int slot) {
    final occupant = _state.occupantOf(slot);
    if (_hoverSlot == slot && occupant == null) return SlotState.hovering;
    if (occupant == null) return SlotState.empty;
    return _state.lockedNotes.contains(occupant)
        ? SlotState.confirmed
        : SlotState.filled;
  }

  /// Platform [slot]'s drawn outline and drop area — the band belonging to
  /// this platform, wider than its face. What lands on it is decided by
  /// [DropSnap] from the dragged instrument's own position (card 221), see
  /// [_slotFor].
  Rect _slotRect(OrderingLayout layout, int slot) =>
      layout.slotRect(layout.freePlatforms[slot]);

  Widget _buildSlot(OrderingLayout layout, int slot) {
    final rect = _slotRect(layout, slot);
    return Positioned.fromRect(
      rect: rect,
      child: OrderingSlot(
        key: ValueKey('slot-$slot'),
        state: _slotState(slot),
        size: rect.size,
      ),
    );
  }

  /// The platform an instrument [size] wide with its top-left at
  /// [globalTopLeft] would land on, or null. Judged among ALL this round's
  /// platforms, so a release nearest an occupied one is refused rather than
  /// snapped to a neighbour the child didn't aim at; the highlight uses the
  /// same answer, so a lit platform always accepts.
  int? _slotFor(OrderingLayout layout, Offset globalTopLeft, double size) {
    final hit = _nearestSlot(layout, globalTopLeft, size);
    if (hit == null || hit.distance > DropSnap.radiusFor(size)) return null;
    return _state.occupantOf(hit.index) == null ? hit.index : null;
  }

  ({int index, double distance})? _nearestSlot(
    OrderingLayout layout,
    Offset globalTopLeft,
    double size,
  ) {
    final scene = _sceneKey.currentContext?.findRenderObject();
    final round = _state.round;
    if (scene is! RenderBox || !scene.hasSize || round == null) return null;
    final centre =
        scene.globalToLocal(globalTopLeft) + Offset(size / 2, size / 2);
    return DropSnap.nearest(centre, {
      for (final s in round.activeSlots) s: _slotRect(layout, s),
    });
  }

  /// [note]'s look: every instrument's positions in the round wear
  /// DIFFERENT looks where its art allows — one instrument on three
  /// platforms is three tellable-apart sprites (see
  /// HighLowInstrument.looksFor).
  InstrumentLook _lookFor(int note) => HighLowInstrument.looksForRound([
    for (final n in _state.round!.notes) n.instrument,
  ])[note];

  double _scaleOf(int note) =>
      _state.round!.notes[note].instrument.displaySizeScale;

  /// How far this instrument hovers above whatever it stands on, as a
  /// fraction of its size (bells hang from their ring and float).
  double _floatOf(int note) =>
      _state.round!.notes[note].instrument.floatFraction;

  /// A greyed ghost left on a stump while its instrument is away, so the
  /// layout never reflows and small children can find where it lives.
  Widget _buildGhost(OrderingLayout layout, int note) {
    final away = _state.isPlaced(note) || _dragging.contains(note);
    final feet = layout.stumpFeet(note);
    final size = layout.stumpInstrumentSize * _scaleOf(note);
    return Positioned(
      left: feet.dx - size / 2,
      top: feet.dy - size - _floatOf(note) * size,
      width: size,
      height: size,
      child: IgnorePointer(
        child: AnimatedOpacity(
          key: ValueKey('ghost-$note'),
          opacity: away ? OrderingScreen.ghostOpacity : 0.0,
          duration: AppAnimations.fast,
          child: ColorFiltered(
            colorFilter: const ColorFilter.matrix(<double>[
              0.33, 0.33, 0.33, 0, 0, //
              0.33, 0.33, 0.33, 0, 0,
              0.33, 0.33, 0.33, 0, 0,
              0, 0, 0, 1, 0,
            ]),
            child: InstrumentLookImage(_lookFor(note)),
          ),
        ),
      ),
    );
  }

  Widget _buildInstrument(OrderingLayout layout, int note) {
    final placed = _state.placements[note];
    final locked = _state.lockedNotes.contains(note);
    final scale = _scaleOf(note);
    final stumpSize = layout.stumpInstrumentSize * scale;
    final placedSize = layout.placedSize * scale;
    final size = placed == null ? stumpSize : placedSize;
    final feet = placed == null
        ? layout.stumpFeet(note)
        : layout.slotCentre(placed);
    final look = _lookFor(note);
    final glowing = _state.playingIndex == note;

    Widget art = InstrumentLookImage(look);

    // Home again after being sent back or missing a platform: the shared
    // wrong-drag return, plus a shrink-to-grow so it doesn't pop in size.
    final journey = placed == null ? _journeys[note] : null;
    if (journey != null) {
      final from = journey.slot != null
          ? layout.slotCentre(journey.slot!) - layout.stumpFeet(note)
          : journey.releasedFrom!;
      art = RetrySettle(
        key: ValueKey('journey-$note-${journey.serial}'),
        from: from,
        child: journey.slot != null
            ? TweenAnimationBuilder<double>(
                tween: Tween(begin: placedSize / stumpSize, end: 1),
                duration: RetrySettle.duration,
                curve: Curves.easeOut,
                builder: (context, s, child) => Transform.scale(
                  scale: s,
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
                child: art,
              )
            : art,
      );
    } else if (placed != null && !locked) {
      // Landing: a small pop as it settles onto the platform.
      art = art
          .animate(key: ValueKey('land-$note-$placed'))
          .scale(
            begin: const Offset(1.18, 1.18),
            end: const Offset(1, 1),
            duration: AppAnimations.fast,
            curve: Curves.easeOutBack,
          );
    }

    Widget body = SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned.fill(child: art),
          Positioned(
            top: -size * 0.15,
            child: DriftingNotes(size: size, active: glowing),
          ),
          if (locked)
            Positioned(
              right: -size * 0.04,
              top: size * 0.02,
              child: PlacementTick(
                key: ValueKey('tick-$note'),
                size: (size * 0.36).clamp(20.0, 34.0),
              ),
            ),
        ],
      ),
    );

    body = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _state.tapInstrument(note),
      child: body,
    );

    if (!locked) {
      body = Draggable<int>(
        data: note,
        // The finger holds the instrument by its middle, whether it came
        // off a stump or off a platform.
        dragAnchorStrategy: (draggable, context, position) =>
            Offset(stumpSize / 2, stumpSize / 2),
        feedback: Opacity(
          opacity: 0.9,
          child: SizedBox(
            width: stumpSize,
            height: stumpSize,
            child: InstrumentLookImage(look),
          ),
        ),
        childWhenDragging: const SizedBox.shrink(),
        onDragStarted: () {
          setState(() => _dragging.add(note));
          _state.lift(note);
        },
        // The finger holds the middle, so the pointer IS the sprite's
        // centre here — but the drop is still judged by [DropSnap], with the
        // same answer lighting the platform as landing on it (card 221).
        onDragUpdate: (d) {
          final topLeft =
              d.globalPosition - Offset(stumpSize / 2, stumpSize / 2);
          final slot = _slotFor(layout, topLeft, stumpSize);
          if (_hoverSlot != slot) setState(() => _hoverSlot = slot);
        },
        onDragEnd: (details) {
          final slot = _slotFor(layout, details.offset, stumpSize);
          setState(() {
            _dragging.remove(note);
            _hoverSlot = null;
          });
          if (slot != null && _state.dropOnSlot(note, slot)) return;
          final miss = _nearestSlot(layout, details.offset, stumpSize);
          if (miss != null) {
            debugPrint(
              'Missed drop: ordering, note $note, '
              '${miss.distance.toStringAsFixed(0)} pt from platform '
              '${miss.index}'
              '${_state.occupantOf(miss.index) != null ? ' (occupied)' : ''}',
            );
          }
          _returnMissed(layout, note, details.offset);
        },
        child: body,
      );
    }

    return Positioned(
      key: ValueKey('instrument-$note'),
      left: feet.dx - size / 2,
      top: feet.dy - size - _floatOf(note) * size,
      child: body,
    );
  }

  /// A drag that ended nowhere a platform accepted it: the instrument goes
  /// home the way a wrong drop does — one spring back to its stump.
  void _returnMissed(OrderingLayout layout, int note, Offset feedbackTopLeft) {
    final scene = _sceneKey.currentContext?.findRenderObject();
    if (scene is! RenderBox) return;
    final local = scene.globalToLocal(feedbackTopLeft);
    final size = layout.stumpInstrumentSize * _scaleOf(note);
    final feet = layout.stumpFeet(note);
    final boxTopLeft = Offset(feet.dx - size / 2, feet.dy - size);
    setState(() {
      _journeys[note] = _Journey.fromRelease(
        ++_journeySerial,
        local - boxTopLeft,
      );
    });
  }

  Widget _buildReplay() {
    final used = _state.replaysUsed;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: 'Listen again',
          child: GestureDetector(
            onTap: _state.replay,
            child: Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: AppColors.paper,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(Icons.replay_rounded, color: AppColors.ink),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        // Three offered; the pips fill as they're used. Past three, replays
        // still work — the count is the signal, not a cap.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < OrderingGameState.freeReplays; i++)
              Container(
                key: ValueKey('replay-pip-$i'),
                width: 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < used ? AppColors.warmGray : AppColors.paper,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
