import 'dart:async';

/// When Decide shows its ghosted drag (Trello card 158, "The drag
/// demonstration: shown as a reward at Explore, as a rescue at Drag"): a
/// child who keeps tapping and never tries a drag probably thinks this is
/// still the tapping game, so a translucent copy of the correct instrument
/// is carried to the tree slot along the same arc Explore's flight uses.
///
/// Every game with a Decide drag uses this, so the rule is the same in all
/// of them. It decides when and runs the passes ([pass]); each game draws
/// its own ghost from [pass].
///
/// ⚠️ THE THRESHOLD IS A GATE, NOT A CONVENIENCE. Needing the ghost is
/// recorded ([RoundInstrumentation.ghostShown]) and counts against the
/// child (a ghosted round is a disengaged one, which can move agency down,
/// see `Engagement`). An eager trigger would manufacture that signal in
/// a child who was only thinking, so every choice here leans late:
///
/// - BEHAVIOUR triggers it: [tapsNeeded] taps this round with no drag.
///   Tapping is how a Decide child listens, so a few taps say nothing;
///   eight is a child who has stopped comparing and is just poking.
/// - TIME is only a floor ([floor] since the round began): fast taps during
///   the opening cue can't fire it, and stillness never does. A pause is
///   not confusion.
/// - ANY drag attempt, right, wrong or released short, stops it for the
///   rest of the SET: a child who has dragged once knows the gesture, and
///   tapping afterwards is listening.
/// - It plays [passes] times and stops. It never loops if ignored.
class DragRescue {
  /// Called whenever [pass] changes, for the game to redraw.
  final void Function() onChanged;

  DragRescue(this.onChanged);

  static const int tapsNeeded = 8;
  static const Duration floor = Duration(seconds: 10);
  static const int passes = 2;

  /// One pass: the flight, then a beat with the ghost resting on the slot.
  static const Duration flight = Duration(milliseconds: 1100);
  static const Duration rest = Duration(milliseconds: 600);

  /// How see-through the ghost is.
  static const double opacity = 0.45;

  bool _draggedThisSet = false;
  int _taps = 0;
  bool _shown = false;
  int _pass = 0;
  Timer? _timer;

  /// Which pass of the ghost is showing, counting from 1; 0 when none is.
  /// Each pass is a fresh flight, so a game keys its ghost by it.
  int get pass => _pass;

  /// Whether the ghost has been shown this round.
  bool get shown => _shown;

  /// Whether the child has attempted a drag this set.
  bool get draggedThisSet => _draggedThisSet;

  void startSet() {
    _draggedThisSet = false;
    startRound();
  }

  /// A new round: the count starts again and any ghost goes, silently (the
  /// game redraws for the new round anyway).
  void startRound() {
    _taps = 0;
    _shown = false;
    _timer?.cancel();
    _timer = null;
    _pass = 0;
  }

  /// A tap on an instrument at Decide, [sinceRoundStart] into the round.
  /// Starts the ghost when it is due (once a round at most).
  void tap(Duration sinceRoundStart) {
    if (_draggedThisSet || _shown) return;
    _taps++;
    if (_taps < tapsNeeded || sinceRoundStart < floor) return;
    _shown = true;
    _run(1);
  }

  void _run(int pass) {
    _pass = pass;
    onChanged();
    _timer = Timer(flight + rest, () {
      _timer = null;
      if (pass < passes) {
        _run(pass + 1);
      } else {
        _pass = 0; // Twice, then never again this round.
        onChanged();
      }
    });
  }

  /// The child picked an instrument up, or released one anywhere: any drag
  /// attempt ends the ghost at once and keeps it away for the set.
  void dragStarted() {
    _draggedThisSet = true;
    _timer?.cancel();
    _timer = null;
    if (_pass == 0) return;
    _pass = 0;
    onChanged();
  }

  void dispose() => _timer?.cancel();
}
