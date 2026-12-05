import '../models/agency_stage.dart';
import 'high_low/models/round_instrumentation.dart';

/// What one round says about whether the child can do Decide (Trello card
/// 238: everyone starts at Decide, and demotion finds a misplaced child).
enum RoundEngagement {
  /// The child tried the gesture: a drop landed, right or wrong.
  engaged,

  /// The round gave the child a fair chance and they did not do Decide:
  /// they needed the ghosted drag (card 158), or kept letting go short,
  /// or never tried in a long round.
  disengaged,

  /// Says nothing either way: too short, or not a Decide round.
  unknown,
}

/// Reads each Decide round's engagement, and decides from a child's recent
/// rounds, across sets, whether Decide is beyond them.
///
/// ⚠️ A CHILD WHO CAN'T DO DECIDE PRODUCES SILENCE, NOT MISTAKES (Cooper,
/// 2026-11-29). Wrong answers are tier's business. This reads only whether
/// the gesture happened.
///
/// ⚠️ LEAVING IS NEVER A SIGNAL ON ITS OWN. A round is judged by what
/// happened in it, never by how it ended: finished, skipped by the adult,
/// or left with the X. A round left a few seconds in is [unknown], not
/// disengaged. That is also why left and skipped rounds are read at all:
/// a stuck child's rounds never finish, so a rule that read only finished
/// ones would never see them.
abstract final class Engagement {
  /// A round with no drag attempt this long counts as disengaged. Long on
  /// purpose: a pause is listening, not confusion (card 158).
  static const Duration noAttemptLimit = Duration(seconds: 45);

  /// Drags let go short of any target, with none landing, before the
  /// round counts as one the child can't land.
  static const int missesWithoutLanding = 2;

  /// Fast early, slower later (Cooper, 2026-11-29): until a child has this
  /// many engaged rounds at their agency, [demoteAfterEarly] disengaged
  /// rounds in a row move them down; after it, [demoteAfterSettled].
  static const int probationRounds = 6;
  static const int demoteAfterEarly = 2;
  static const int demoteAfterSettled = 3;

  /// How many classified rounds a child's record keeps.
  static const int window = 10;

  static RoundEngagement classify(RoundInstrumentation r, AgencyStage agency) {
    if (agency != AgencyStage.decide) return RoundEngagement.unknown;
    // Needing the ghost marks a child not ready (card 158), whatever
    // happened after it.
    if (r.ghostShown) return RoundEngagement.disengaged;
    if (r.firstResponseCorrect != null) return RoundEngagement.engaged;
    if (r.missedDropDistances.length >= missesWithoutLanding) {
      return RoundEngagement.disengaged;
    }
    final ms = r.durationMs;
    if (r.missedDropDistances.isEmpty &&
        ms != null &&
        ms >= noAttemptLimit.inMilliseconds) {
      return RoundEngagement.disengaged;
    }
    return RoundEngagement.unknown;
  }

  /// Whether [recent] (oldest first, [RoundEngagement.unknown] already
  /// left out) says Decide is beyond the child, given [engagedSoFar]
  /// engaged rounds since their agency last changed.
  static bool shouldDemote(List<RoundEngagement> recent, int engagedSoFar) {
    final need = engagedSoFar < probationRounds
        ? demoteAfterEarly
        : demoteAfterSettled;
    if (recent.length < need) return false;
    return recent
        .sublist(recent.length - need)
        .every((e) => e == RoundEngagement.disengaged);
  }
}
