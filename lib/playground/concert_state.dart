import 'dart:async';

import 'package:flutter/foundation.dart';

import 'song_catalogue.dart';
import 'stem_engine.dart';

/// Concert Grove's state (Trello card 237): which instruments are playing,
/// and where the song is. Free play: nothing is scored or recorded.
class ConcertState extends ChangeNotifier {
  final Song song;
  final StemEngine _engine;

  ConcertState(this.song, {StemEngine? engine})
    : _engine = engine ?? SoLoudStemEngine(),
      _on = List.filled(song.parts.length, true);

  final List<bool> _on;
  bool _loaded = false;
  bool _started = false;
  bool _paused = false;
  bool _disposed = false;
  Timer? _ticker;

  /// How often the progress and the song's end are checked.
  static const Duration tick = Duration(milliseconds: 100);

  bool get loaded => _loaded;

  /// Whether the song is sounding now.
  bool get playing => _started && !_paused;
  bool isOn(int part) => _on[part];

  Duration get length => _engine.length;

  /// Where the song is (zero before it starts and after it ends).
  Duration get position => _started ? _engine.position : Duration.zero;

  /// 0 to 1 through the song.
  double get progress {
    if (!_started) return 0;
    final l = _engine.length.inMilliseconds;
    if (l == 0) return 0;
    return (_engine.position.inMilliseconds / l).clamp(0.0, 1.0);
  }

  Future<void> load() async {
    await _engine.load([for (final p in song.parts) song.stemAsset(p)]);
    if (_disposed) return;
    _loaded = true;
    notifyListeners();
  }

  /// The play button: starts the song, or pauses and resumes it.
  Future<void> playPause() async {
    if (!_loaded) return;
    if (!_started) return _start();
    _paused = !_paused;
    _engine.setPaused(_paused);
    notifyListeners();
  }

  /// From the top, with whichever instruments are on now.
  Future<void> restart() async {
    if (!_loaded) return;
    await _start();
  }

  Future<void> _start() async {
    await _engine.start([for (final on in _on) on ? 1.0 : 0.0]);
    if (_disposed) return;
    _started = true;
    _paused = false;
    _ticker?.cancel();
    _ticker = Timer.periodic(tick, (_) => _onTick());
    notifyListeners();
  }

  /// A tap on an instrument: in or out of the performance, without
  /// stopping the song or losing its place. Works before the song starts,
  /// too: it decides who plays when it does.
  void toggle(int part) {
    _on[part] = !_on[part];
    if (_started) _engine.setStemOn(part, _on[part]);
    notifyListeners();
  }

  void _onTick() {
    if (_paused) return;
    // The song stops at its end (Cooper, 2026-12-05): no loop. Restart
    // plays it again.
    if (!_engine.isPlaying) {
      _ticker?.cancel();
      _started = false;
      unawaited(_engine.stop());
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    unawaited(_engine.dispose());
    super.dispose();
  }
}
