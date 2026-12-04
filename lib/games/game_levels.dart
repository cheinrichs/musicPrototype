/// Pure Dart: each game's own difficulty ladder, as a LEVEL — a 0-based
/// index into that game's ladder (Cooper's rule: agency is global, concept
/// tier is PER GAME).
///
/// - High vs Low: [ConceptTier] T1–T8, level 0–7.
/// - Loud or Quiet: its [DynamicLadder] steps, level 0–9.
/// - Same or Different: [GroveTier] T1–T6, level 0–5.
/// - Bright & Dark: [BrightDarkTier] T1–T4, level 0–3.
///
/// A child's levels live on their profile (`Profile.levels`); a game they
/// have not been moved in is level 0. Nothing is inferred from history:
/// every child starts at level 0 and climbs (Cooper, 2026-11-22).
library;

import '../models/agency_stage.dart';
import '../models/concept_tier.dart';
import 'bright_dark/models/bright_dark_round.dart';
import 'loud_quiet/models/dynamic_ladder.dart';
import 'matching_grove/models/grove_round.dart';

abstract final class GameLevels {
  static const String highLow = 'high_low';
  static const String loudQuiet = 'loud_quiet';

  /// Same or Different (the Matching Grove): its six tiers, level 0–5.
  static const String sameDifferent = 'same_different';

  /// Bright & Dark: its four tiers, level 0–3.
  static const String brightDark = 'bright_dark';

  /// The highest level play may move a child to in [gameId].
  ///
  /// High vs Low: T8, the whole ladder, since the three-note "which is
  /// highest" layout landed (card 233). Only Decide plays T5–T8
  /// ([playableCeiling]), and demotion there is judged against a third,
  /// not a half ([choicesAt]).
  static int ceilingOf(String gameId) => switch (gameId) {
    highLow => 7,
    // T10, the whole ladder: Cooper heard 6 and 4 dB in a noisy room
    // (2026-12-04) and opened the harder tiers to the children.
    loudQuiet => 9,
    // Joined the Journey 2026-12-04, with their whole ladders: every tier
    // plays at every agency.
    sameDifferent => GroveTier.values.length - 1,
    brightDark => BrightDarkTier.values.length - 1,
    _ => 0,
  };

  /// The highest level a child at [agency] can actually PLAY in [gameId],
  /// within [ceilingOf]. Promotion stops here: a level above it would be
  /// played lower, so no round would ever count again and the child could
  /// neither climb nor come back down (High vs Low: Observe plays T1 only,
  /// Explore two notes only; Loud or Quiet: three instruments need Decide).
  static int playableCeiling(String gameId, AgencyStage agency) {
    final ceiling = ceilingOf(gameId);
    final reachable = switch (gameId) {
      highLow => ConceptTier.highestReachableAt(agency).index,
      loudQuiet => DynamicLadder.standard.highestContiguousAt(agency),
      sameDifferent || brightDark => ceiling,
      _ => 0,
    };
    return reachable < ceiling ? reachable : ceiling;
  }

  /// How many options a round at [level] of [gameId] offers — what chance
  /// is measured against (tier demotion: TierAdvancement.chance).
  static int choicesAt(String gameId, int level) => switch (gameId) {
    highLow => ConceptTier.values[level.clamp(0, 7)].noteCount,
    loudQuiet => DynamicLadder.standard[level].instrumentCount,
    _ => 2,
  };

  /// [level] brought onto [gameId]'s playable ladder.
  static int clamp(String gameId, int level) =>
      level.clamp(0, ceilingOf(gameId));

  /// How a level reads to an adult: "T2" for High vs Low, "step 3" for
  /// Loud or Quiet.
  static String label(String gameId, int level) => switch (gameId) {
    highLow || sameDifferent || brightDark => 'T${level + 1}',
    _ => 'step ${level + 1}',
  };
}
