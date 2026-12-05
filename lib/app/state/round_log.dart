import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../games/high_low/models/round_instrumentation.dart';
import '../../models/agency_stage.dart';

/// Where a set was played from.
enum RoundSource { library, stone, picker }

/// How a round ended.
enum RoundOutcome { completed, skipped, left }

/// One round of play, as the per-round log keeps it (Trello "Per-round
/// tracking log, on-device only").
@immutable
class RoundLogEntry {
  final DateTime at;
  final String? profileId;

  /// Rounds played on the dev profile (Cooper's play-testing). Kept, but
  /// left out of the export by default so they don't pass for a child's.
  final bool dev;
  final String game;
  final AgencyStage agency;

  /// The level the round was PLAYED at.
  final int? level;

  /// The child's own level in the game when it was played. Below it
  /// ([eased]) means the set was deliberately made easier (an agency rise,
  /// card 169, or an intro round), not that the child slipped back: the
  /// log must tell those apart.
  final int? childLevel;
  final RoundSource source;
  final RoundOutcome outcome;
  final int promptNumber;
  final bool? firstResponseCorrect;
  final bool? notesHeardBeforeFirstResponse;
  final int listenAgainCount;
  final int correctTapCount;
  final int wrongTapCount;
  final int missedDrops;
  final int? durationMs;

  /// Decide's ghosted drag was shown (card 158).
  final bool ghostShown;

  const RoundLogEntry({
    required this.at,
    required this.profileId,
    required this.dev,
    required this.game,
    required this.agency,
    required this.level,
    this.childLevel,
    required this.source,
    required this.outcome,
    required this.promptNumber,
    required this.firstResponseCorrect,
    required this.notesHeardBeforeFirstResponse,
    required this.listenAgainCount,
    required this.correctTapCount,
    required this.wrongTapCount,
    required this.missedDrops,
    required this.durationMs,
    this.ghostShown = false,
  });

  factory RoundLogEntry.fromRound(
    RoundInstrumentation r, {
    required DateTime at,
    required String? profileId,
    required bool dev,
    required String game,
    required AgencyStage agency,
    required int? level,
    int? childLevel,
    required RoundSource source,
  }) => RoundLogEntry(
    at: at,
    profileId: profileId,
    dev: dev,
    game: game,
    agency: agency,
    level: level,
    childLevel: childLevel,
    source: source,
    outcome: r.leftSet
        ? RoundOutcome.left
        : r.skipped
        ? RoundOutcome.skipped
        : RoundOutcome.completed,
    promptNumber: r.promptNumber,
    firstResponseCorrect: r.firstResponseCorrect,
    notesHeardBeforeFirstResponse: r.notesHeardBeforeFirstResponse,
    listenAgainCount: r.listenAgainCount,
    correctTapCount: r.correctTapCount,
    wrongTapCount: r.wrongTapCount,
    missedDrops: r.missedDropDistances.length,
    durationMs: r.durationMs,
    ghostShown: r.ghostShown,
  );

  bool get eased => level != null && childLevel != null && level! < childLevel!;

  Map<String, Object?> toJson() => {
    'at': at.toIso8601String(),
    'profile': profileId,
    'dev': dev,
    'game': game,
    'agency': agency.name,
    'level': level,
    'childLevel': childLevel,
    'eased': eased,
    'source': source.name,
    'outcome': outcome.name,
    'round': promptNumber,
    'firstCorrect': firstResponseCorrect,
    'heardFirst': notesHeardBeforeFirstResponse,
    'replays': listenAgainCount,
    'correctTaps': correctTapCount,
    'wrongTaps': wrongTapCount,
    'missedDrops': missedDrops,
    'ms': durationMs,
    'ghost': ghostShown,
  };

  static RoundLogEntry? fromJson(Map<String, Object?> j) {
    try {
      return RoundLogEntry(
        at: DateTime.parse(j['at'] as String),
        profileId: j['profile'] as String?,
        dev: j['dev'] as bool? ?? false,
        game: j['game'] as String,
        agency: AgencyStage.values.byName(j['agency'] as String),
        level: j['level'] as int?,
        childLevel: j['childLevel'] as int?,
        source: RoundSource.values.byName(j['source'] as String),
        outcome: RoundOutcome.values.byName(j['outcome'] as String),
        promptNumber: j['round'] as int? ?? 0,
        firstResponseCorrect: j['firstCorrect'] as bool?,
        notesHeardBeforeFirstResponse: j['heardFirst'] as bool?,
        listenAgainCount: j['replays'] as int? ?? 0,
        correctTapCount: j['correctTaps'] as int? ?? 0,
        wrongTapCount: j['wrongTaps'] as int? ?? 0,
        missedDrops: j['missedDrops'] as int? ?? 0,
        durationMs: j['ms'] as int?,
        ghostShown: j['ghost'] as bool? ?? false,
      );
    } catch (_) {
      return null; // A malformed entry is dropped, never fatal.
    }
  }
}

/// Every round every child plays, kept on the device and nowhere else.
/// It leaves only through the share sheet an adult drives from Settings,
/// behind the reading gate. Nothing in here touches the network.
///
/// The log is what turns tuning guesses (set lengths, thresholds, which
/// game is going badly) into measurements.
class RoundLog extends ChangeNotifier {
  static const String _key = 'round_log_v1';

  /// Oldest rounds drop off past this, so the log can never grow without
  /// bound. A few months of daily play.
  static const int cap = 5000;

  final List<RoundLogEntry> _entries = [];
  List<RoundLogEntry> get entries => List.unmodifiable(_entries);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      final list = jsonDecode(raw) as List;
      _entries
        ..clear()
        ..addAll(
          list
              .map((e) => RoundLogEntry.fromJson(Map<String, Object?>.from(e)))
              .whereType<RoundLogEntry>(),
        );
      notifyListeners();
    } catch (_) {
      // A corrupt log is started afresh rather than crashing the app.
    }
  }

  /// Appends a set's rounds and saves.
  Future<void> addAll(Iterable<RoundLogEntry> rounds) async {
    _entries.addAll(rounds);
    if (_entries.length > cap) {
      _entries.removeRange(0, _entries.length - cap);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([for (final e in _entries) e.toJson()]),
    );
  }

  /// The log as JSON, dev rounds left out unless [includeDev].
  String exportJson({bool includeDev = false}) =>
      const JsonEncoder.withIndent('  ').convert([
        for (final e in _entries)
          if (includeDev || !e.dev) e.toJson(),
      ]);

  /// Writes the export to a temp file and opens the share sheet.
  /// [sharePositionOrigin] anchors the sheet on iPad, where it is required.
  Future<void> share({
    bool includeDev = false,
    Rect? sharePositionOrigin,
  }) async {
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/songstone_play_log_$stamp.json');
    await file.writeAsString(exportJson(includeDev: includeDev));
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'SongStone play log',
      sharePositionOrigin: sharePositionOrigin,
    );
  }
}
