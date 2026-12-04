import 'package:ear_trainer/games/game_levels.dart';
import 'package:ear_trainer/games/loud_quiet/models/dynamic_ladder.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:ear_trainer/models/concept_tier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  playableCeilingTests();
  test('High vs Low opens all eight tiers now the three-note layout exists '
      '(card 233); Loud or Quiet opens all ten (Cooper heard 6 and 4 dB in a '
      'noisy room, 2026-12-04)', () {
    expect(GameLevels.ceilingOf(GameLevels.highLow), ConceptTier.t8.index);
    expect(GameLevels.clamp(GameLevels.highLow, 9), ConceptTier.t8.index);
    expect(GameLevels.choicesAt(GameLevels.highLow, 4), 3, reason: 'T5');
    expect(GameLevels.ceilingOf(GameLevels.loudQuiet), 9);
    expect(DynamicLadder.standard.length, 10);
    expect(GameLevels.clamp(GameLevels.loudQuiet, -2), 0);
  });

  test('labels read as an adult would say them', () {
    expect(GameLevels.label(GameLevels.highLow, 0), 'T1');
    expect(GameLevels.label(GameLevels.loudQuiet, 2), 'step 3');
  });
}

void playableCeilingTests() {
  test(
    'promotion stops at what the child\'s agency can PLAY: Loud or Quiet '
    'needs Decide for three instruments; High vs Low needs Explore past T1',
    () {
      expect(
        GameLevels.playableCeiling(GameLevels.loudQuiet, AgencyStage.explore),
        2,
      );
      expect(
        GameLevels.playableCeiling(GameLevels.loudQuiet, AgencyStage.decide),
        9,
      );
      expect(
        GameLevels.playableCeiling(GameLevels.highLow, AgencyStage.observe),
        0,
      );
      expect(
        GameLevels.playableCeiling(GameLevels.highLow, AgencyStage.explore),
        3,
      );
      expect(
        GameLevels.playableCeiling(GameLevels.highLow, AgencyStage.decide),
        7,
        reason: 'Decide plays three notes',
      );
    },
  );
}
