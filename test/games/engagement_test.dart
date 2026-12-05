import 'package:ear_trainer/games/engagement.dart';
import 'package:ear_trainer/games/high_low/models/round_instrumentation.dart';
import 'package:ear_trainer/games/tier_progression.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

RoundInstrumentation round({
  bool? correct,
  int ms = 8000,
  List<double> misses = const [],
  bool ghost = false,
  bool skipped = false,
  bool left = false,
}) => RoundInstrumentation(
  promptNumber: 1,
  waitedForPlaythrough: true,
  firstResponseCorrect: correct,
  listenAgainCount: 0,
  durationMs: ms,
  missedDropDistances: misses,
  ghostShown: ghost,
  skipped: skipped,
  leftSet: left,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const decide = AgencyStage.decide;
  const engaged = RoundEngagement.engaged;
  const disengaged = RoundEngagement.disengaged;
  const unknown = RoundEngagement.unknown;

  group('a Decide round is judged by what happened in it (card 238)', () {
    test('any landed drop is engagement, right or wrong', () {
      expect(Engagement.classify(round(correct: true), decide), engaged);
      expect(Engagement.classify(round(correct: false), decide), engaged);
    });

    test('needing the ghost, drags that never land, or a long round with '
        'no attempt are disengaged', () {
      expect(Engagement.classify(round(ghost: true), decide), disengaged);
      expect(
        Engagement.classify(round(misses: const [40, 60]), decide),
        disengaged,
      );
      expect(
        Engagement.classify(round(ms: 50000, skipped: true), decide),
        disengaged,
      );
    });

    test('LEAVING IS NEVER THE SIGNAL: a round left or skipped early says '
        'nothing; left after a long silence, the silence does', () {
      expect(Engagement.classify(round(ms: 3000, left: true), decide), unknown);
      expect(
        Engagement.classify(round(ms: 3000, skipped: true), decide),
        unknown,
      );
      expect(
        Engagement.classify(round(ms: 50000, left: true), decide),
        disengaged,
      );
    });

    test('a pause is not confusion: under the limit with no attempt is '
        'unknown', () {
      expect(Engagement.classify(round(ms: 30000), decide), unknown);
    });

    test('only Decide rounds are read', () {
      expect(
        Engagement.classify(round(ghost: true), AgencyStage.explore),
        unknown,
      );
    });
  });

  group('fast early, slower later', () {
    test('in probation two disengaged rounds in a row demote; after it, '
        'three', () {
      expect(Engagement.shouldDemote([disengaged], 0), isFalse);
      expect(Engagement.shouldDemote([disengaged, disengaged], 0), isTrue);
      final settled = Engagement.probationRounds;
      expect(
        Engagement.shouldDemote([disengaged, disengaged], settled),
        isFalse,
      );
      expect(
        Engagement.shouldDemote([disengaged, disengaged, disengaged], settled),
        isTrue,
      );
      expect(
        Engagement.shouldDemote([disengaged, engaged, disengaged], 0),
        isFalse,
        reason: 'in a row',
      );
    });

    test('the record carries across sets, and saves', () async {
      final tiers = TierProgressState();
      expect(
        tiers.recordEngagement(
          'p',
          agency: decide,
          rounds: [round(ms: 50000, left: true)],
        ),
        isFalse,
      );
      // A second set, left after one long silent round.
      expect(
        tiers.recordEngagement(
          'p',
          agency: decide,
          rounds: [round(ghost: true, left: true)],
        ),
        isTrue,
      );
      final record = tiers.recordOf('p');
      final back = ChildTierRecord.fromJson(record.toJson());
      expect(back.engagement, [disengaged, disengaged]);
    });

    test('an agency change starts the record afresh', () {
      final tiers = TierProgressState();
      tiers.recordEngagement('p', agency: decide, rounds: [round(ghost: true)]);
      tiers.finishSet('p', agencyChanged: true);
      expect(tiers.recordOf('p').engagement, isEmpty);
    });
  });
}
