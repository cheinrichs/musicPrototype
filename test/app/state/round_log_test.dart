import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ear_trainer/app/state/round_log.dart';
import 'package:ear_trainer/games/high_low/models/round_instrumentation.dart';
import 'package:ear_trainer/models/agency_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';

RoundLogEntry entry(RoundInstrumentation r, {bool dev = false}) =>
    RoundLogEntry.fromRound(
      r,
      at: DateTime(2026, 12, 4, 10),
      profileId: 'p1',
      dev: dev,
      game: 'high_low',
      agency: AgencyStage.explore,
      level: 2,
      source: RoundSource.stone,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a round says how it ended: completed, skipped or left', () {
    const done = RoundInstrumentation(
      promptNumber: 1,
      waitedForPlaythrough: true,
      firstResponseCorrect: true,
      listenAgainCount: 2,
      durationMs: 4200,
    );
    const skipped = RoundInstrumentation(
      promptNumber: 2,
      waitedForPlaythrough: true,
      firstResponseCorrect: null,
      listenAgainCount: 0,
      skipped: true,
    );
    const left = RoundInstrumentation(
      promptNumber: 3,
      waitedForPlaythrough: false,
      firstResponseCorrect: null,
      listenAgainCount: 0,
      leftSet: true,
      missedDropDistances: [12, 30],
    );
    expect(entry(done).outcome, RoundOutcome.completed);
    expect(entry(skipped).outcome, RoundOutcome.skipped);
    expect(entry(left).outcome, RoundOutcome.left);
    expect(entry(left).missedDrops, 2);
    expect(entry(done).durationMs, 4200);
  });

  test(
    'persists across a reload, and the export leaves dev rounds out',
    () async {
      const r = RoundInstrumentation(
        promptNumber: 1,
        waitedForPlaythrough: true,
        firstResponseCorrect: false,
        listenAgainCount: 1,
        wrongTapCount: 3,
      );
      final log = RoundLog();
      await log.addAll([entry(r), entry(r, dev: true)]);

      final reloaded = RoundLog();
      await reloaded.load();
      expect(reloaded.entries, hasLength(2));
      expect(reloaded.entries.first.wrongTapCount, 3);
      expect(reloaded.entries.first.agency, AgencyStage.explore);

      expect(jsonDecode(reloaded.exportJson()) as List, hasLength(1));
      expect(
        jsonDecode(reloaded.exportJson(includeDev: true)) as List,
        hasLength(2),
      );
    },
  );

  test('the oldest rounds drop off past the cap', () async {
    const r = RoundInstrumentation(
      promptNumber: 1,
      waitedForPlaythrough: true,
      firstResponseCorrect: true,
      listenAgainCount: 0,
    );
    final log = RoundLog();
    await log.addAll(List.filled(RoundLog.cap + 10, entry(r)));
    expect(log.entries, hasLength(RoundLog.cap));
  });
}
