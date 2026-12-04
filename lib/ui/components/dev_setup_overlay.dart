import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/state/dev_settings_state.dart';
import '../../games/high_low/models/high_low_instrument.dart';
import '../../games/loud_quiet/models/dynamic_ladder.dart';
import '../../models/agency_stage.dart';
import '../../models/concept_tier.dart';
import '../../models/round_order.dart';
import '../../models/round_set_length.dart';
import '../theme/theme.dart';

/// Debug-only pre-game gate: lets a developer pick an [AgencyStage],
/// [ConceptTier], and [RoundOrder] from [DevSettingsState] before an
/// activity starts (Trello card 92). Generic across activities — it only
/// touches the shared, activity-agnostic dev-settings model, never a
/// specific game's own state — so any game screen can drop this in ahead
/// of its normal auto-start the same way [HighLowScreen] does.
///
/// The caller is responsible for only mounting this when `devToolsEnabled`
/// (see app/config.dart) is true — it renders real, tappable UI regardless
/// of build mode if given the chance — that's the actual guarantee that a
/// public App Store build can never present it. Calls [onStart] once the
/// developer confirms.
///
/// Deliberately not wrapped in a scroll view (Trello card "Dev agency
/// setup screen should fit without scrolling") — a `SingleChildScrollView`
/// hit-tests its entire viewport, not just what it paints, which is
/// exactly what once made High/Low's drag-to-answer interaction
/// completely untappable (see `GameScreenLayout.scrollableBody`). This
/// screen has no full-screen gesture layer behind it the way High/Low
/// does, so that specific bug can't recur here today — but the whole
/// point of a debug gate like this is that new controls get bolted onto
/// it later without much scrutiny, so it's safer to just not have a
/// scroll view sitting around waiting to matter. Every row below is sized
/// to comfortably fit the tightest landscape viewport in real use
/// (iPhone SE) with headroom left over for one more settings row (a
/// future player-type control) — if a future addition ever needs more
/// vertical room than that leaves, that's the moment to reach for
/// [Expanded]/[FittedBox] inside this column, not a scroll view.
class DevSetupOverlay extends StatelessWidget {
  final VoidCallback onStart;

  /// In front of Loud or Quiet: its own ladder (card 220) — steps, and a
  /// gap control to tune each by ear — in place of the concept tiers.
  final bool loudQuiet;

  const DevSetupOverlay({
    super.key,
    required this.onStart,
    this.loudQuiet = false,
  });

  @override
  Widget build(BuildContext context) {
    final devSettings = context.watch<DevSettingsState>();
    return ColoredBox(
      color: AppColors.background,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            // Wider for Loud or Quiet, whose ten steps (2026-12-04) share a
            // row with the round count; still inside an SE's 667 pt.
            constraints: BoxConstraints(maxWidth: loudQuiet ? 640 : 520),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The title, and the trial switch beside it (on the
                  // title line, so the gate still fits an SE).
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Dev: agency setup',
                          style: AppTypography.bodyLarge,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      _TrialSwitch(
                        on: devSettings.xylophoneTrial,
                        onChanged: devSettings.setXylophoneTrial,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Internal build only — never shown on the App Store.',
                    style: AppTypography.label.copyWith(fontSize: 11),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _SettingRow<AgencyStage>(
                    title: 'Agency',
                    values: AgencyStage.values,
                    labelOf: (s) => '${s.code} · ${s.label}',
                    selected: devSettings.agencyStage,
                    onSelected: devSettings.setAgencyStage,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  // Tier, and the round-set length beside it on the same
                  // row so the column still fits an SE.
                  Row(
                    children: [
                      Expanded(
                        child: loudQuiet
                            ? _SettingRow<int>(
                                title: 'Tier',
                                values: [
                                  for (
                                    var i = 0;
                                    i < devSettings.loudQuietLadder.length;
                                    i++
                                  )
                                    i,
                                ],
                                // Short ("T4"): the full names stacked one
                                // chip per line and the gate overflowed an
                                // SE. The gap stepper says "Gap ×3" on a
                                // three-instrument step, and the table
                                // beneath it reads off each step's dB.
                                labelOf: (i) =>
                                    devSettings.loudQuietLadder.shortLabelAt(i),
                                // As tiers: steps the agency can't reach are
                                // shown disabled.
                                isEnabled: (i) => devSettings.loudQuietLadder
                                    .isReachableAt(i, devSettings.agencyStage),
                                selected: devSettings.loudQuietStep,
                                onSelected: devSettings.setLoudQuietStep,
                                // Narrow and dense, so all ten steps keep
                                // to one line on an SE.
                                titleWidth: 40,
                                dense: true,
                              )
                            : _SettingRow<ConceptTier>(
                                title: 'Tier',
                                values: ConceptTier.values,
                                labelOf: (t) => t.label,
                                selected: devSettings.conceptTier,
                                onSelected: devSettings.setConceptTier,
                                // Tiers the chosen agency stage can't reach are
                                // shown but disabled — see
                                // ConceptTier.isReachableAt.
                                isEnabled: (t) =>
                                    t.isReachableAt(devSettings.agencyStage),
                              ),
                      ),
                      // The round-set length for the agency picked above
                      // (Trello card 196) — one shared setting per agency,
                      // which every game reads; changing it here changes it
                      // for that agency only.
                      _RoundsStepper(
                        rounds: devSettings.roundSetLength.lengthFor(
                          devSettings.agencyStage,
                        ),
                        onChanged: (n) => devSettings.setRoundSetLength(
                          devSettings.agencyStage,
                          n,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Expanded(
                        child: _SettingRow<RoundOrder>(
                          title: 'Order',
                          values: RoundOrder.values,
                          labelOf: (o) => o.label,
                          selected: devSettings.roundOrder,
                          onSelected: devSettings.setRoundOrder,
                          // Narrow, as the toggles below, so its chips keep
                          // to one line beside Loud or Quiet's gap column.
                          titleWidth: 40,
                        ),
                      ),
                      // The selected step's gap, tuned by ear (card 220);
                      // kept on this device.
                      if (loudQuiet)
                        _GapStepper(
                          ladder: devSettings.loudQuietLadder,
                          step: devSettings.loudQuietStep,
                          onChanged: (db) => devSettings.setLoudQuietGap(
                            devSettings.loudQuietStep,
                            db,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  // Loud or Quiet: the quiet sound's lift above the
                  // audibility floor, in the row High vs Low's two toggles
                  // take — neither does anything in Loud or Quiet.
                  if (loudQuiet)
                    Row(
                      children: [
                        // Each instrument's own ceiling above full, tuned
                        // down by ear from its clipping room.
                        _RoomStepper(
                          ladder: devSettings.loudQuietLadder,
                          step: devSettings.loudQuietStep,
                          instrument: devSettings.roomInstrument,
                          onNext: devSettings.nextRoomInstrument,
                          onChanged: (db) => devSettings.setLoudQuietHeadroom(
                            devSettings.roomInstrument,
                            db,
                          ),
                        ),
                        const Spacer(),
                        _LiftStepper(
                          liftDb: devSettings.loudQuietLadder.liftDb,
                          onChanged: devSettings.setLoudQuietLift,
                        ),
                      ],
                    )
                  else
                    // Two two-way toggles share one row, so the column still
                    // fits an SE without scrolling.
                    Row(
                      children: [
                        // Ordering is a separate skill, not a fourth
                        // AgencyStage (Trello card 168) — this toggle stands in
                        // for a real skill picker that doesn't exist yet.
                        Expanded(
                          child: _SettingRow<bool>(
                            title: 'Skill',
                            values: const [false, true],
                            labelOf: (o) => o ? 'Order' : 'Pair',
                            selected: devSettings.orderingSelected,
                            onSelected: devSettings.setOrderingSelected,
                            titleWidth: 40,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        // Trello card 173: off until the flight has been seen on
                        // a device; this is how it gets seen.
                        Expanded(
                          child: _SettingRow<bool>(
                            title: 'Arrow',
                            values: const [false, true],
                            labelOf: (o) => o ? 'Fly' : 'Next',
                            selected: devSettings.observeFlight,
                            onSelected: devSettings.setObserveFlight,
                            titleWidth: 40,
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(
                    height: 40,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: onStart,
                      child: const Text('Start'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Gap − n dB +": the selected Loud or Quiet step's gap, a decibel at a
/// time, with the whole table beneath so the tuned values can be read off.
class _GapStepper extends StatelessWidget {
  final DynamicLadder ladder;
  final int step;
  final ValueChanged<double> onChanged;

  const _GapStepper({
    required this.ladder,
    required this.step,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    // What the selected tier plays: the target's gap from its nearest
    // competitor, at most what the span holds beside the extra instruments.
    final count = ladder.instrumentCountAt(step);
    final three = count >= 3;
    final gap = ladder.playedGapDbAt(step);
    final most = ladder.maxGapDbFor(count);
    Widget button(String key, IconData icon, double to, bool enabled) =>
        _stepButton(key, icon, enabled ? () => onChanged(to) : null);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              three ? 'Gap ×3' : 'Gap',
              style: AppTypography.label.copyWith(fontSize: 12),
            ),
            button(
              'gap-minus',
              Icons.remove_rounded,
              gap - 1,
              gap > DynamicLadder.minGapDb,
            ),
            Text(
              '${_db(gap)} dB',
              key: const ValueKey('gap-value'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            button('gap-plus', Icons.add_rounded, gap + 1, gap < most),
          ],
        ),
        Text(
          // Per tier, the gap actually played, starred where the span would
          // not hold the figure (the stepper above shows the selected
          // step's "16→12"). Short and steady in length, so the column
          // stays narrow enough for the Order chips to keep to one line on
          // an SE whatever is tuned.
          ladder.playedGapsShortLabel(),
          key: const ValueKey('gap-table'),
          style: AppTypography.label.copyWith(fontSize: 10),
        ),
      ],
    );
  }
}

Widget _stepButton(String key, IconData icon, VoidCallback? onPressed) =>
    IconButton(
      key: ValueKey(key),
      icon: Icon(icon, size: 18),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      onPressed: onPressed,
    );

String _db(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// "Quiet − +n +": how far Loud or Quiet's quiet sound sits above the
/// audibility floor, a decibel at a time. Every gap is kept; the span above
/// shrinks with it, and the gap table shows what gets compressed.
class _LiftStepper extends StatelessWidget {
  final double liftDb;
  final ValueChanged<double> onChanged;

  const _LiftStepper({required this.liftDb, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text('Quiet', style: AppTypography.label.copyWith(fontSize: 12)),
      _stepButton(
        'lift-minus',
        Icons.remove_rounded,
        liftDb > 0 ? () => onChanged(liftDb - 1) : null,
      ),
      Text(
        '+${_db(liftDb)}',
        key: const ValueKey('lift-value'),
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      _stepButton(
        'lift-plus',
        Icons.add_rounded,
        liftDb < DynamicLadder.maxLiftDb ? () => onChanged(liftDb + 1) : null,
      ),
    ],
  );
}

/// "[Oboe] − +12 + 6/8": how far above full one instrument's loud sound may
/// play (tap the name for the next instrument), and how many of the pool
/// can play the selected tier — so the pool shrinking is seen as it is
/// tuned.
class _RoomStepper extends StatelessWidget {
  final DynamicLadder ladder;
  final int step;
  final HighLowInstrument instrument;
  final VoidCallback onNext;
  final ValueChanged<double> onChanged;

  const _RoomStepper({
    required this.ladder,
    required this.step,
    required this.instrument,
    required this.onNext,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final room = ladder.headroomOf(instrument);
    final most = DynamicLadder.measuredHeadroomDb[instrument] ?? 0;
    final playing = ladder.eligibleAt(step).length;
    final pool = DynamicLadder.poolFor(ladder.instrumentCountAt(step)).length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          key: const ValueKey('room-instrument'),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(56, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          onPressed: onNext,
          child: Text(
            instrument.displayName,
            style: const TextStyle(fontSize: 12),
          ),
        ),
        _stepButton(
          'room-minus',
          Icons.remove_rounded,
          room > 0 ? () => onChanged(room - 1) : null,
        ),
        Text(
          '+${_db(room)}',
          key: const ValueKey('room-value'),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        _stepButton(
          'room-plus',
          Icons.add_rounded,
          room < most ? () => onChanged(room + 1) : null,
        ),
        Text(
          '$playing/$pool',
          key: const ValueKey('room-playing'),
          style: AppTypography.label.copyWith(fontSize: 11),
        ),
      ],
    );
  }
}

/// "Trials": brings the trial instruments (xylophone, electric guitar) into
/// this set, so their
/// loudness can be judged by ear against the real ones. Dev gate only.
class _TrialSwitch extends StatelessWidget {
  final bool on;
  final ValueChanged<bool> onChanged;
  const _TrialSwitch({required this.on, required this.onChanged});

  @override
  Widget build(BuildContext context) => InkWell(
    key: const ValueKey('xylophone-trial'),
    onTap: () => onChanged(!on),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            on
                ? Icons.check_box_rounded
                : Icons.check_box_outline_blank_rounded,
            size: 18,
          ),
          const SizedBox(width: 2),
          Text('Trials', style: AppTypography.label.copyWith(fontSize: 12)),
        ],
      ),
    ),
  );
}

/// "Rounds − n +": the round-set length for the selected agency, within
/// [RoundSetLength.min]–[RoundSetLength.max].
class _RoundsStepper extends StatelessWidget {
  final int rounds;
  final ValueChanged<int> onChanged;

  const _RoundsStepper({required this.rounds, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget step(String key, IconData icon, int to, bool enabled) => IconButton(
      key: ValueKey(key),
      icon: Icon(icon, size: 18),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      onPressed: enabled ? () => onChanged(to) : null,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Rounds', style: AppTypography.label.copyWith(fontSize: 12)),
        step(
          'rounds-minus',
          Icons.remove_rounded,
          rounds - 1,
          rounds > RoundSetLength.min,
        ),
        Text(
          '$rounds',
          key: const ValueKey('rounds-value'),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        step(
          'rounds-plus',
          Icons.add_rounded,
          rounds + 1,
          rounds < RoundSetLength.max,
        ),
      ],
    );
  }
}

/// One setting's label and its options, sharing a single row (Trello card
/// "Dev agency setup screen should fit without scrolling": the label used
/// to sit on its own line above a [Wrap] of full-size chips, which — being
/// too wide to all fit on one line at this column's width — wrapped onto a
/// second line and left the agency row with a lot of empty space to the
/// right of its last chip). Giving the options [Expanded] width on the
/// same row as the label both removes that stacked label line (tightening
/// the vertical rhythm) and, combined with the chips' own smaller sizing
/// below, keeps every row's options on one line with no leftover gap.
class _SettingRow<T> extends StatelessWidget {
  final String title;
  final List<T> values;
  final String Function(T) labelOf;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool Function(T)? isEnabled;

  /// Width of the title column. Narrower for the half-width rows that share
  /// a line, so their two chips still fit on one line on an SE.
  final double titleWidth;

  const _SettingRow({
    required this.title,
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
    this.isEnabled,
    this.titleWidth = 56,
    this.dense = false,
  });

  /// No padding around each chip's label: for one-character labels.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: titleWidth,
          child: Text(title, style: AppTypography.label.copyWith(fontSize: 12)),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Wrap(
            // Tighter when dense: Loud or Quiet's ten steps (T9–T10 since
            // 2026-12-04) keep to one line on an SE.
            spacing: dense ? 2 : AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final value in values)
                ChoiceChip(
                  label: Text(labelOf(value)),
                  labelStyle: const TextStyle(fontSize: 12),
                  labelPadding: dense
                      ? EdgeInsets.zero
                      : const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  // The fill already marks the selection; the checkmark's
                  // width is what lets three toggles share one row on an SE.
                  showCheckmark: false,
                  selected: value == selected,
                  onSelected: (isEnabled?.call(value) ?? true)
                      ? (_) => onSelected(value)
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
