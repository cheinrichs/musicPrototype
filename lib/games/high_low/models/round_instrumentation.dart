/// Per-round behavioral signals recorded (not surfaced to the child) to
/// feed promotion logic later (Trello card 91). Local-only, in-memory for
/// the session — never sent anywhere.
class RoundInstrumentation {
  final int promptNumber;

  /// False if a tap cut the intro playthrough short before it finished —
  /// the narration, not necessarily the notes (see
  /// [notesHeardBeforeFirstResponse] for the narrower, evidentiary
  /// question). Interrupting narration is not itself a problem — see that
  /// field's doc comment.
  final bool waitedForPlaythrough;

  /// Whether the child's first tap/drag this round — made before any
  /// on-screen hint (Participate's sparkle) existed — landed on the
  /// correct side. Null when the stage has no target to be right or wrong
  /// about (Observe), or when no such tap happened.
  final bool? firstResponseCorrect;

  /// Whether both notes of the pair had already finished ringing out by
  /// the time of the round's first response (Trello card 171, "the
  /// invalid-round rule — measure against the notes, not the narration").
  /// Null until a response has happened, same as [firstResponseCorrect].
  ///
  /// **False here means the round is an invalid measurement, not a wrong
  /// answer** — there was no evidence available yet, whatever
  /// [firstResponseCorrect] says. It must not feed tier advancement
  /// (correct or wrong), though it still counts toward agency's own
  /// capability signal (a fast wrong drag still demonstrates the child can
  /// drag). A **false** on [waitedForPlaythrough] alongside a **true**
  /// here is the expected, healthy case: the child skipped the narration
  /// but still heard both notes — the pole is conveyed three ways (which
  /// character speaks, that character's voice pitch, and the slot's
  /// position on the tree), and the spoken sentence is the slowest of the
  /// three, so interrupting it is the designed redundancy working, not
  /// cheating.
  final bool? notesHeardBeforeFirstResponse;

  /// How many times "Listen Again" was pressed this round.
  final int listenAgainCount;

  /// Cumulative correct taps this round, Participate (A1) only (Trello
  /// card RqdPFKLf, "Completion criteria for A0 and A1, and the
  /// correct-tap sparkle") — counts every correct tap toward the
  /// five-in-a-row auto-advance; a wrong tap does *not* subtract from it
  /// (see [wrongTapCount] instead). Deliberately generous as a gate — the
  /// criterion is for progression, this field (with [wrongTapCount]) is
  /// for assessment. Zero at every other stage: Observe's completion
  /// criterion is coverage (tap each instrument), not a tap count, and
  /// Trigger's tapping stays pure exploration.
  final int correctTapCount;

  /// Wrong *responses* this round — wrong taps at Participate (A1; logged
  /// purely for assessment, the gate itself ([correctTapCount] reaching
  /// five) never looks at this) and, since Trello card 172 ("advancement
  /// and demotion"), wrong drags at Trigger (A2) too: "a drag that never
  /// reaches a target is motor difficulty — exactly what agency measures",
  /// one of Drag's own demotion signals (see `AgencyAdvancement`). Zero at
  /// Observe.
  final int wrongTapCount;

  /// Observe only (2026-10-04, Trello card "Observe: persistent tap
  /// highlights..."): every instrument tap this round, in order, as side
  /// indices (0 = left, 1 = right), repeats included — so "how many times"
  /// and "in what order" are both recoverable. Empty at every other stage.
  final List<int> observeTapSequence;

  /// Observe only, with the flight on (see `HighLowGameState.observeFlight`):
  /// the order the instruments flew to the tree, as side indices, lowest
  /// pitch first. Empty when no flight ran.
  final List<int> observeFlightOrder;

  /// Whether the adult's Skip ended this round rather than the child (Trello
  /// card 173's open question, decided 2026-10-12, Cooper may overrule): a
  /// skip is logged as its own event, distinct from a completed round. At
  /// Observe it is the adult's escape valve and evidence of difficulty,
  /// which the tracking-log card wants kept separable from completion. A
  /// skipped round is never scored, and the fields above hold whatever the
  /// child had done before the skip.
  final bool skipped;

  /// Whether the child left the whole set with the close (X) during this
  /// round (Trello card 196) — a third event, distinct from completing the
  /// round and from the adult's [skipped]: the clearest boredom signal the
  /// app has. Never scored. See docs/product/ADVANCEMENT_SIGNALS.md.
  final bool leftSet;

  /// Every drag released this round too far from any slot to land, as its
  /// distance in points from the dragged instrument's centre to the nearest
  /// slot's edge (Trello card 221). Not a wrong answer and never scored —
  /// it is what turns the accept radius (`DropSnap.radiusFor`) from a guess
  /// into a measurement: a cluster just past the radius says it is too
  /// tight.
  final List<double> missedDropDistances;

  /// How long the round ran, in milliseconds, from its start to the moment
  /// it was recorded (finished, skipped or left). Null where a game doesn't
  /// time its rounds. For the per-round log (lib/app/state/round_log.dart):
  /// a round that drags is a signal that a game is going badly.
  final int? durationMs;

  /// Whether Decide's ghosted drag was shown this round (Trello card 158,
  /// see `DragRescue`): the child kept tapping and never tried a drag. It
  /// gives the answer away on purpose, so the round is no tier evidence
  /// either way; needing it is the signal (Cooper: "if they had to get the
  /// translucent hand prompt then that marks them as not ready to
  /// progress"), and it is a disengaged round for card 238's demotion
  /// (see `Engagement`).
  final bool ghostShown;

  const RoundInstrumentation({
    required this.promptNumber,
    required this.waitedForPlaythrough,
    required this.firstResponseCorrect,
    this.notesHeardBeforeFirstResponse,
    required this.listenAgainCount,
    this.correctTapCount = 0,
    this.wrongTapCount = 0,
    this.observeTapSequence = const [],
    this.observeFlightOrder = const [],
    this.skipped = false,
    this.leftSet = false,
    this.missedDropDistances = const [],
    this.durationMs,
    this.ghostShown = false,
  });
}
