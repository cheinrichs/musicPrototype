import 'dart:async';

import 'package:ear_trainer/audio/audio_controller.dart';
import 'package:ear_trainer/audio/sfx_type.dart';
import 'package:ear_trainer/audio/spoken_line.dart';

/// Every recorded line's real length in ms (afinfo, 2026-12-01). A line not
/// here lasts [TimelineAudio.defaultLineMs].
const voiceLineMs = {
  'clefHmm': 1410,
  'piperHmm': 940,
  'clefPopWhenDecided': 2977,
  'piperPopWhenReady': 2011,
  'hlClefThatSoundsHigh': 1959,
  'hlClefAndThatSoundsHigh': 2246,
  'hlClefTapBoth': 6243,
  'hlClefListenPopHigh': 3761,
  'hlClefPutHighOnTop': 2612,
  'hlClefSlideHighUp': 3683,
  'hlClefOrderHighestFirst': 7288,
  'hlClefYouDidIt': 7967,
  'hlPiperThatSoundsLow': 2481,
  'hlPiperAndThatSoundsLow': 2977,
  'hlPiperTapBoth': 2768,
  'hlPiperListenPopLow': 4937,
  'hlPiperPutLowAtBottom': 2847,
  'hlPiperSlideLowDown': 4101,
  'hlPiperOrderLowestFirst': 6295,
  'hlPiperYouDidIt': 6974,
  'lqClefThatsLoud': 2742,
  'lqClefLookItJump': 1697,
  'lqClefTapBoth': 6295,
  'lqClefListenPopLoud': 3657,
  'lqClefPopLoud': 2925,
  'lqClefSlideLoudFar': 3683,
  'lqClefDialLocked': 5328,
  'lqClefYouDidIt': 7157,
  'lqPiperThatsQuiet': 3239,
  'lqPiperBarelyMoved': 2742,
  'lqPiperTapBoth': 2899,
  'lqPiperListenPopQuiet': 4597,
  'lqPiperPopQuiet': 3683,
  'lqPiperSlideQuietNear': 3840,
  'lqPiperDialLocked': 7810,
  'lqPiperYouDidIt': 8045,
};

/// Plays nothing, but keeps time like the real controller, and records
/// every breach of VOICE RULE 4 ("talk in the gaps, never over the sound"):
///
/// - a line starting while a note still sounds (a note sounds for
///   [noteMs], the length every note file is trimmed or padded to);
/// - a note starting while a line plays;
/// - a line starting while another plays (the real controller would cut it).
///
/// A child's own tap stops the line first ([stopCurrentClip]), as the games
/// do, and that is not a breach.
class TimelineAudio implements AudioController {
  static const noteMs = 1650;
  static const defaultLineMs = 2500;

  /// Every line asked for, in order.
  final List<String> lines = [];

  /// Every breach, described.
  final List<String> breaches = [];

  final List<Timer> _notes = [];
  Completer<void>? _line;
  String? _lineName;
  Timer? _lineTimer;

  bool get _lineOn => _line != null && !_line!.isCompleted;
  bool get _noteOn => _notes.any((t) => t.isActive);

  @override
  Future<void> playVoiceLineAndAwait(SpokenLine line) {
    final name = line.assetName;
    if (_lineOn) breaches.add('$name over the line $_lineName');
    if (_noteOn) breaches.add('$name over a sounding note');
    _endLine();
    lines.add(name);
    final done = _line = Completer<void>();
    _lineName = name;
    _lineTimer = Timer(
      Duration(milliseconds: voiceLineMs[name] ?? defaultLineMs),
      () {
        if (!done.isCompleted) done.complete();
      },
    );
    return done.future;
  }

  @override
  Future<void> playVoiceLine(SpokenLine line) => playVoiceLineAndAwait(line);

  void _endLine() {
    _lineTimer?.cancel();
    if (_line != null && !_line!.isCompleted) _line!.complete();
  }

  @override
  void stopCurrentClip() => _endLine();

  @override
  Future<void> playAssetForScale(String path, {double volume = 1.0}) async {
    if (_lineOn) breaches.add('a note over the line $_lineName');
    _notes.add(Timer(const Duration(milliseconds: noteMs), () {}));
  }

  @override
  void stopCurrentNote() {
    for (final t in _notes) {
      t.cancel();
    }
  }

  @override
  Future<Duration?> noteLength(String path) async =>
      const Duration(milliseconds: noteMs);

  @override
  Future<void> playSfx(SfxType sfx) async {}

  /// Cancels every pending timer, so a test ends clean.
  void close() {
    stopCurrentNote();
    _endLine();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
