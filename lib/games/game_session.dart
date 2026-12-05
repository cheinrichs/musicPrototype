import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../app/state/dev_settings_state.dart';
import '../app/state/profile_state.dart';
import '../app/state/progress_state.dart';
import '../app/state/round_log.dart';
import '../models/agency_stage.dart';
import '../models/round_set_length.dart';
import 'high_low/models/round_instrumentation.dart';
import 'high_low/services/agency_advancement.dart';
import 'game_levels.dart';
import 'tier_progression.dart';

/// How a set of a game is started — the one interface every game takes, so
/// anything that launches games (the games screen today, a Journey stone
/// next) asks for the same three things the same way.
///
/// - [agency] is the child's, and global — one value per child, never per
///   game (decided for the Journey, cards 198/199).
/// - [level] is the child's level in THIS game — an index into the game's
///   own ladder (see `GameLevels`); null leaves it to the game (level 0).
/// - [rounds] is how many rounds the set runs. A stone will ask for exact
///   counts (one Observe round, one Explore round); the games screen asks
///   for the per-agency length (card 196).
/// - [onFinished], when given, is where the set's [SetReport] goes INSTEAD of
///   the game recording it and leaving. A stone hosts games this way: it
///   needs the rounds back, to judge promotion over the whole stone (without
///   its intro rounds) and to choose what comes next.
/// What the progress bar counts — said where the game is entered, never
/// inferred (Cooper on device: inside a stone each game started its own
/// count, and the bar fought the stone).
///
/// - [ProgressSource.ownSet]: entered from the library. The bar counts the
///   game's own round set (card 196's 3/4/5 by agency).
/// - [ProgressSource.stone]: entered from a Journey stone. The bar counts
///   the STONE: [total] is the stone's round count, [doneBefore] the rounds
///   its earlier games already played, and a round of any game moves it
///   exactly one step. Per-game set counting does not apply inside a stone.
@immutable
class ProgressSource {
  final int? total;
  final int doneBefore;

  const ProgressSource.ownSet() : total = null, doneBefore = 0;

  const ProgressSource.stone({
    required int this.total,
    required this.doneBefore,
  }) : assert(doneBefore <= total);

  bool get isStone => total != null;

  /// The bar's fill, 0 to 1, given how far the game is through its own
  /// rounds: [ownFraction] (its own set's fill) and [roundsDone] of
  /// [rounds].
  double fill({
    required double ownFraction,
    required int roundsDone,
    required int rounds,
  }) {
    final t = total;
    if (t == null) return ownFraction;
    if (t == 0) return 1;
    return ((doneBefore + roundsDone.clamp(0, rounds)) / t).clamp(0.0, 1.0);
  }

  /// The round dots (card 223): how many are filled, of how many — the
  /// game's own set, or the whole stone when it is one part of one.
  ///
  /// In a stone a [skipped] round fills no dot (card 224): filled = played.
  /// The game's own set still steps on a skip — its set is a fixed length.
  (int, int) dots({
    required int roundsDone,
    required int rounds,
    int skipped = 0,
  }) {
    final done = roundsDone.clamp(0, rounds);
    final t = total;
    if (t == null) return (done, rounds);
    return ((doneBefore + done - skipped).clamp(0, t), t);
  }

  @override
  bool operator ==(Object other) =>
      other is ProgressSource &&
      other.total == total &&
      other.doneBefore == doneBefore;

  @override
  int get hashCode => Object.hash(total, doneBefore);
}

@immutable
class GameEntry {
  final AgencyStage agency;
  final int? level;
  final int rounds;

  /// What the progress bar counts — required, so every way into a game
  /// says which.
  final ProgressSource progress;
  final void Function(SetReport report)? onFinished;

  /// Where the X goes when something hosts this set, instead of home: a
  /// stone takes the child back to the map, keeping their place so the
  /// stone resumes rather than restarts.
  final VoidCallback? onLeave;

  const GameEntry({
    required this.agency,
    this.level,
    required this.rounds,
    required this.progress,
    this.onFinished,
    this.onLeave,
  });

  /// Whether something hosts this set and takes its report.
  bool get hosted => onFinished != null;

  /// The active child's own set of [gameId]: their agency (Observe with no
  /// profile — the least demanding level) and their level in that game, at
  /// the live per-agency round count.
  factory GameEntry.forActiveChild(
    BuildContext context, {
    required String gameId,
  }) {
    final profile = _read<ProfileState>(context)?.activeProfile;
    final agency = profile?.agencyOverride ?? AgencyStage.observe;
    final lengths =
        _read<DevSettingsState>(context)?.roundSetLength ??
        RoundSetLength.standard;
    return GameEntry(
      agency: agency,
      level: GameSession.levelToPlay(context, gameId),
      rounds: lengths.lengthFor(agency),
      progress: const ProgressSource.ownSet(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GameEntry &&
      other.agency == agency &&
      other.level == level &&
      other.rounds == rounds &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(agency, level, rounds, progress);

  @override
  String toString() => 'GameEntry($agency, level $level, $rounds rounds)';
}

/// What a game reports when its set ends: enough for whatever launched it to
/// count it, move the child's agency, and (for a stone) know how many of its
/// rounds the child actually played.
@immutable
class SetReport {
  /// The game's progress key ('high_low', 'loud_quiet').
  final String gameType;
  final AgencyStage agency;

  /// Every round of the set, skipped ones included.
  final List<RoundInstrumentation> rounds;
  final int correctCount;

  /// The level the set was PLAYED at, on this game's own ladder (see
  /// `GameLevels`) — which agency may hold below the child's own level.
  /// Tier evidence only counts rounds played at the child's level.
  final int? level;

  const SetReport({
    required this.gameType,
    required this.agency,
    required this.rounds,
    required this.correctCount,
    this.level,
  });

  /// Rounds the adult's Skip ended.
  int get skipped => rounds.where((r) => r.skipped).length;

  /// Rounds the child finished.
  int get completed => rounds.length - skipped;
}

/// What happens when any game's set ends, the same in every game.
abstract final class GameSession {
  /// The level the active child's next set of [gameId] plays at: their own,
  /// eased to the easiest tier for the first set after their agency rose
  /// (card 169, [TierAdvancement.easedLevel]). Null with no child.
  static int? levelToPlay(BuildContext context, String gameId) {
    final profile = _read<ProfileState>(context)?.activeProfile;
    if (profile == null) return null;
    final level = profile.levelOf(gameId);
    final tiers = _read<TierProgressState>(context);
    if (tiers == null) return level;
    final record = tiers.recordOf(profile.id);
    return TierAdvancement.easedLevel(
      level: level,
      setsSinceAgencyChange: record.setsSinceAgencyChange,
      agencyRose: record.agencyRose,
    );
  }

  /// Counts the session and runs agency advancement against it, writing a
  /// change back to the active profile. Returns the evaluation, or null with
  /// no active profile (dev-gate sessions and most widget tests) — a session
  /// with no child behind it has nowhere to persist a capability change.
  ///
  /// Agency is the child's, not the game's, so every game updates the same
  /// profile value; a Journey moving a child between games depends on that.
  /// The reason for a change is only [debugPrint]ed until the tracking log
  /// exists to receive it.
  ///
  /// It also records the set's TIER evidence, per game: a stone passes its
  /// games' own reports as [parts] (its [report] merges them for agency,
  /// which is global); a library set is its own one part.
  static AgencyEvaluation? recordFinishedSet(
    BuildContext context,
    SetReport report, {
    List<SetReport>? parts,
  }) {
    _read<ProgressState>(context)?.completeSession(
      gameType: report.gameType,
      correctCount: report.correctCount,
      totalCount: report.rounds.length,
    );

    final profiles = _read<ProfileState>(context);
    final profile = profiles?.activeProfile;
    if (profiles == null || profile == null) return null;
    final current = profile.agencyOverride ?? AgencyStage.observe;
    final evaluation = AgencyAdvancement.evaluate(
      current: current,
      instrumentation: report.rounds,
    );
    var next = switch (evaluation.change) {
      AgencyChange.advance => current.next,
      AgencyChange.demote => current.previous,
      AgencyChange.hold => null,
    };
    final tiers = _read<TierProgressState>(context);
    // Card 238: across sets, a run of rounds without the gesture moves a
    // Decide child down — silently.
    if (next == null &&
        tiers != null &&
        tiers.recordEngagement(
          profile.id,
          agency: report.agency,
          rounds: report.rounds,
        ) &&
        current == AgencyStage.decide) {
      next = current.previous;
      debugPrint(
        'Agency demote (${report.gameType}): ${profile.name} '
        '${current.label} -> ${next!.label} (recent Decide rounds had no '
        'drag attempt, card 238)',
      );
    }
    if (next != null) {
      debugPrint(
        'Agency ${evaluation.change.name} (${report.gameType}): '
        '${profile.name} ${current.label} -> ${next.label} '
        '(${evaluation.reason})',
      );
      profiles.setAgencyOverride(profile, next);
    }

    if (tiers != null) {
      for (final part in parts ?? [report]) {
        tiers.recordRounds(
          profileId: profile.id,
          gameId: part.gameType,
          childLevel: profile.levelOf(part.gameType),
          playedLevel: part.level,
          agency: part.agency,
          rounds: part.rounds,
        );
      }
      tiers.finishSet(
        profile.id,
        agencyChanged: next != null,
        agencyRose: evaluation.change == AgencyChange.advance,
      );
      // Tier: evaluated HERE, once per set, never per round — see
      // TierAdvancement for why.
      final record = tiers.recordOf(profile.id);
      for (final gameId in {
        for (final p in parts ?? [report]) p.gameType,
      }) {
        final game = record.games[gameId];
        if (game == null) continue;
        final level = profile.levelOf(gameId);
        final verdict = TierAdvancement.evaluate(
          record: game,
          level: level,
          // What the child's agency NOW can play — after any agency
          // change this set.
          ceiling: GameLevels.playableCeiling(gameId, next ?? current),
          setsSinceAgencyChange: record.setsSinceAgencyChange,
          label: GameLevels.label(gameId, level),
          choices: GameLevels.choicesAt(gameId, level),
        );
        final moved = switch (verdict.change) {
          TierChange.promote => level + 1,
          TierChange.demote => level - 1,
          TierChange.hold => null,
        };
        tiers.note(
          profile.id,
          '${DateTime.now().toIso8601String().substring(0, 16)} $gameId '
          '${verdict.change.name}: ${verdict.reason}',
        );
        if (moved != null) {
          debugPrint(
            'Tier ${verdict.change.name} ($gameId): ${profile.name} '
            '${GameLevels.label(gameId, level)} -> '
            '${GameLevels.label(gameId, moved)} (${verdict.reason})',
          );
          tiers.startLevel(profile.id, gameId, moved);
          profiles.setLevel(profile, gameId, moved);
        }
      }
    }
    return evaluation;
  }

  /// A set the child LEFT with the X (or a stone left mid-game): nothing is
  /// counted and no tier moves, but its rounds still go to the engagement
  /// record (card 238) — a stuck child's sets are exactly the ones that
  /// never finish. Leaving itself is not the signal; what happened in the
  /// rounds is (see `Engagement`).
  static void recordLeftSet(BuildContext context, SetReport report) {
    final profiles = _read<ProfileState>(context);
    final profile = profiles?.activeProfile;
    final tiers = _read<TierProgressState>(context);
    if (profiles == null || profile == null || tiers == null) return;
    final current = profile.agencyOverride ?? AgencyStage.observe;
    if (current != AgencyStage.decide) return;
    final demote = tiers.recordEngagement(
      profile.id,
      agency: report.agency,
      rounds: report.rounds,
    );
    if (!demote) return;
    final next = AgencyStage.explore;
    debugPrint(
      'Agency demote (${report.gameType}, left): ${profile.name} '
      '${current.label} -> ${next.label} (recent Decide rounds had no drag '
      'attempt, card 238)',
    );
    profiles.setAgencyOverride(profile, next);
    tiers.agencyChangedOutsideSet(profile.id);
  }
}

/// Every set's rounds go to the per-round log, wherever it was played
/// and however it ended — finished, or left with the close (whose rounds
/// so far are kept, the round in progress marked left).
abstract final class RoundLogging {
  static void logSet(
    BuildContext context,
    SetReport report, {
    required RoundSource source,
  }) {
    final log = _read<RoundLog>(context);
    if (log == null || report.rounds.isEmpty) return;
    final profile = _read<ProfileState>(context)?.activeProfile;
    final at = DateTime.now();
    log.addAll([
      for (final r in report.rounds)
        RoundLogEntry.fromRound(
          r,
          at: at,
          profileId: profile?.id,
          // No profile behind it (the dev gate) counts as dev too.
          dev: profile?.isDev ?? true,
          game: report.gameType,
          agency: report.agency,
          level: report.level,
          childLevel: profile?.levelOf(report.gameType),
          source: source,
        ),
    ]);
  }
}

/// The app always provides these; tests without them get null.
T? _read<T>(BuildContext context) {
  try {
    return context.read<T>();
  } on ProviderNotFoundException {
    return null;
  }
}
