import 'package:ear_trainer/app/art_registry.dart';
import 'package:ear_trainer/app/rail_destination.dart';
import 'package:ear_trainer/journey/journey_state.dart';
import 'package:ear_trainer/journey/reward_catalogue.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('saved on the device, per profile (2026-11-21: it was in memory '
      'only, and reset whenever the app closed)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a fresh JourneyState reads back each child\'s stone, rewards, '
        'plan, parts done and games met', () async {
      final a = JourneyState()..useProfile('delaney');
      a.planFor(AgencyStage.decide);
      a.meet('high_low');
      a.completeStone(a.rewardsForCurrent());
      a.completeStone(a.rewardsForCurrent());
      a.planFor(AgencyStage.decide);
      a.finishPart();
      final delaneyRewards = a.rewards.length;
      a.useProfile('davis');
      a.completeStone(a.rewardsForCurrent());
      await a.saved;

      final b = JourneyState();
      await b.load();
      b.useProfile('delaney');
      expect(b.current, 2);
      expect(b.rewards.length, delaneyRewards);
      expect(b.partsDone, 1);
      expect(b.gamesMet, {'high_low'});
      expect(b.completedAt.length, 2);
      expect(
        b.planFor(AgencyStage.decide).toString(),
        JourneyState.withIntros(
          JourneyState.plan(2, 5),
          agency: AgencyStage.decide,
          met: const {},
        ).toString(),
        reason: 'meeting a game is not the same as its intro rounds',
      );
      b.useProfile('davis');
      expect(b.current, 1);
      expect(b.rewards.length, 1);
    });

    test('nothing saved yet: a new child starts at the first stone', () async {
      final j = JourneyState();
      await j.load();
      j.useProfile('new');
      expect(j.current, 0);
      expect(j.rewards, isEmpty);
    });
  });

  group('milestones and the chest', () {
    test('a chest sits on every sixth stone, claimed by finishing the '
        'stone before it (Cooper, 2026-11-21)', () {
      expect(
        [for (var i = 0; i < 13; i++) JourneyState.isChestStone(i)],
        [for (var i = 0; i < 13; i++) i == 5 || i == 11],
      );
      expect(
        [for (var i = 0; i < 13; i++) JourneyState.isMilestone(i)],
        [for (var i = 0; i < 13; i++) i == 4 || i == 10],
      );
    });

    test('the one chest is always ahead: on stone 6 until it is claimed '
        'from stone 5, then on stone 12', () {
      final j = JourneyState();
      expect(j.chestStone, 5);
      for (var i = 0; i < 4; i++) {
        j.completeStone(j.rewardsForCurrent());
      }
      expect(j.current, 4);
      expect(j.chestStone, 5, reason: 'on the next stone, waiting');
      j.awaitChest();
      expect(j.chestPending, isTrue);
      j.completeStone(j.rewardsForCurrent());
      expect(j.current, 5, reason: 'arrived on the chest\'s stone');
      expect(j.chestPending, isFalse);
      expect(j.chestStone, 11, reason: 'a new chest at the next sixth');
    });

    test('an unclaimed chest is SAVED: a child who leaves before tapping '
        'comes back to it', () async {
      SharedPreferences.setMockInitialValues({});
      final a = JourneyState()..useProfile('delaney');
      for (var i = 0; i < 4; i++) {
        a.completeStone(a.rewardsForCurrent());
      }
      a.awaitChest();
      await a.saved;
      final b = JourneyState();
      await b.load();
      b.useProfile('delaney');
      expect(b.current, 4);
      expect(b.chestPending, isTrue);
    });
  });

  group('rewards', () {
    test('a regular stone earns one rail reward, a milestone two and a '
        'decoration', () {
      final j = JourneyState();
      expect(j.rewardsForCurrent().map((r) => r.typeId), ['song']);
      for (var i = 0; i < 4; i++) {
        j.completeStone(j.rewardsForCurrent());
      }
      final m = j.rewardsForCurrent();
      expect(m.where((r) => !r.type.onMap), hasLength(2));
      expect(m.where((r) => r.type.onMap), hasLength(1));
      expect(m.every((r) => r.stone == 4), isTrue);
    });

    test('songs and new instruments both live in Playground; games and '
        'crafts in theirs; decorations on the map', () {
      RailDestination? to(String id) => rewardTypeOf(id).destination;
      expect(to('song'), RailDestination.playground);
      expect(to('instrument'), RailDestination.playground);
      expect(
        rewardTypes.map((t) => t.id),
        isNot(contains('game_unlock')),
        reason: 'a game joins the library by being met, never as a reward',
      );
      expect(to('craft'), RailDestination.crafts);
      expect(rewardTypeOf('decoration').onMap, isTrue);
    });

    test('each reward of a kind is a different one (the next instrument)', () {
      final j = JourneyState();
      final instruments = <int>[];
      for (var i = 0; i < 12; i++) {
        for (final r in j.rewardsForCurrent()) {
          if (r.typeId == 'instrument') instruments.add(r.index);
        }
        j.completeStone(j.rewardsForCurrent());
      }
      expect(instruments, [for (var i = 0; i < instruments.length; i++) i]);
      expect(instruments.length, greaterThan(1));
    });

    test('decorations go to the map, not the rail', () {
      final j = JourneyState();
      for (var i = 0; i < 5; i++) {
        j.completeStone(j.rewardsForCurrent());
      }
      expect(j.decorations, hasLength(1));
      expect(railRewardRotation, isNot(contains(milestoneDecoration)));
    });
  });

  group('a stone', () {
    test('is 3, 4 or 5 rounds by agency', () {
      for (final (agency, n) in [
        (AgencyStage.observe, 3),
        (AgencyStage.explore, 4),
        (AgencyStage.decide, 5),
      ]) {
        final rounds = JourneyState.plan(
          0,
          JourneyState.stoneLength(agency),
        ).fold(0, (s, p) => s + p.rounds);
        expect(rounds, n);
      }
    });

    test('never plays the same game twice in a row', () {
      for (var stone = 0; stone < 6; stone++) {
        final plan = JourneyState.plan(stone, 5);
        for (var i = 1; i < plan.length; i++) {
          expect(plan[i].gameId, isNot(plan[i - 1].gameId));
        }
      }
    });

    test('keeps its plan and place across leaving, and records the date', () {
      final j = JourneyState();
      final plan = j.planFor(AgencyStage.explore);
      j.finishPart();
      expect(j.planFor(AgencyStage.explore), same(plan));
      expect(j.partsDone, 1);
      final when = DateTime(2026, 11, 12);
      j.completeStone(const [], at: when);
      expect(j.partsDone, 0);
      expect(j.completedAt, [when]);
    });

    test('a skip fills no dot: the skipped game\'s unplayed rounds go to '
        'the back of the stone, so it still ends after its full count of '
        'rounds PLAYED (card 224)', () async {
      SharedPreferences.setMockInitialValues({});
      final j = JourneyState();
      // Every game already introduced, so no intro rounds (card 198)
      // split parts.
      for (final g in JourneyState.games) {
        j.debugIntroduce(g);
      }
      final plan = j.planFor(AgencyStage.decide);
      final total = plan.fold(0, (n, p) => n + p.rounds);
      expect(total, 5);
      final first = plan.first;
      expect(first.rounds, 2);
      // The adult skipped the first round of the first game.
      j.finishPart(played: 0);
      final after = j.planFor(AgencyStage.decide);
      expect(after.first.rounds, 0, reason: 'nothing of it was played');
      expect(after.last.gameId, first.gameId, reason: 'to the back');
      expect(after.last.rounds, 2);
      expect(after.fold(0, (n, p) => n + p.rounds), total);
      expect(j.partsDone, 1);

      // Played one, skipped the second: one round to the back.
      j.finishPart(played: 1);
      final again = j.planFor(AgencyStage.decide);
      expect(again[1].rounds, 1);
      expect(again.last.rounds, 1);
      expect(again.last.gameId, plan[1].gameId);
      expect(again.fold(0, (n, p) => n + p.rounds), total);

      // Saved: leaving the stone and coming back keeps the new order.
      await j.saved;
      final k = JourneyState();
      await k.load();
      expect(k.planFor(AgencyStage.decide).toString(), again.toString());
      expect(k.partsDone, 2);
    });

    test('a part played in full changes nothing in the plan', () {
      final j = JourneyState();
      final plan = j.planFor(AgencyStage.explore).toString();
      j.finishPart(played: 2);
      expect(j.planFor(AgencyStage.explore).toString(), plan);
    });

    test('each profile has its own journey', () {
      final j = JourneyState()..useProfile('a');
      j.completeStone(j.rewardsForCurrent());
      j.useProfile('b');
      expect(j.current, 0);
      j.useProfile('a');
      expect(j.current, 1);
    });
  });

  group('the reward catalogue is data', () {
    test('every type in the schedule exists, ids are unique', () {
      final ids = rewardTypes.map((t) => t.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
      for (final id in [...railRewardRotation, milestoneDecoration]) {
        expect(() => rewardTypeOf(id), returnsNormally, reason: id);
      }
      expect(() => rewardTypeOf('nope'), throwsArgumentError);
    });

    test('a reward is the thing itself: every item is registered art, '
        'and an instrument reward is the instrument', () {
      for (final t in rewardTypes) {
        for (final id in t.items) {
          expect(Art.has(id), isTrue, reason: '${t.id}: $id');
        }
      }
      expect(
        rewardTypeOf(
          'instrument',
        ).items.every((id) => id.startsWith('instrument.')),
        isTrue,
      );
    });

    test('every registered region lies inside its image', () {
      for (final id in Art.ids) {
        final art = Art.of(id);
        final bounds = Offset.zero & art.image;
        expect(
          bounds.contains(art.region.topLeft) &&
              art.region.right <= bounds.right + 0.001 &&
              art.region.bottom <= bounds.bottom + 0.001,
          isTrue,
          reason: id,
        );
      }
    });
  });

  group(
    'a new game opens with one Observe and one Explore round (card 198)',
    () {
      final parts = [
        const StonePart('high_low', 2),
        const StonePart('loud_quiet', 2),
        const StonePart('high_low', 1),
      ];

      test('a Decide child meeting a game: Observe, Explore, then Decide', () {
        final out = JourneyState.withIntros(
          parts,
          agency: AgencyStage.decide,
          met: {'loud_quiet'},
        );
        expect(out.map((p) => p.toString()), [
          'high_low×1(observe)',
          'high_low×1(explore)',
          'loud_quiet×2',
          'high_low×1',
        ], reason: 'only the first meeting gets the intro');
        expect(out.where((p) => p.intro).length, 2);
      });

      test(
        'a game MET before the intros existed still gets them once; '
        'playing them is what retires them (Cooper on device, 2026-12-05)',
        () {
          final j = JourneyState();
          for (final g in JourneyState.games) {
            j.meet(g);
          }
          final plan = j.planFor(AgencyStage.decide);
          expect(plan.first.intro, isTrue, reason: 'met is not introduced');
          final game = plan.first.gameId;
          j.finishPart(played: 1);
          expect(j.introduced(game), isTrue);
          j.completeStone(const []);
          final next = j.planFor(AgencyStage.decide);
          expect(
            next.where((p) => p.gameId == game && p.intro),
            isEmpty,
            reason: 'once only',
          );
        },
      );

      test('an Explore child gets only the Observe round', () {
        final out = JourneyState.withIntros(
          parts,
          agency: AgencyStage.explore,
          met: const {},
        );
        expect(out.map((p) => p.toString()), [
          'high_low×1(observe)',
          'high_low×1',
          'loud_quiet×1(observe)',
          'loud_quiet×1',
          'high_low×1',
        ]);
        expect(
          out.fold(0, (n, p) => n + p.rounds),
          5,
          reason: 'intro rounds are rounds of the stone',
        );
      });

      test('an Observe child, or games already met, change nothing', () {
        expect(
          JourneyState.withIntros(
            parts,
            agency: AgencyStage.observe,
            met: const {},
          ),
          parts,
        );
        expect(
          JourneyState.withIntros(
            parts,
            agency: AgencyStage.decide,
            met: {'high_low', 'loud_quiet'},
          ),
          parts,
        );
      });
    },
  );
}
