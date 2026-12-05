import 'package:ear_trainer/playground/stem_engine.dart';

/// A [StemEngine] that keeps time by hand.
class FakeStemEngine implements StemEngine {
  List<String> loaded = [];
  List<double> volumes = [];
  bool paused = false;
  bool playingNow = false;
  Duration now = Duration.zero;
  int starts = 0;
  bool disposed = false;

  @override
  Duration length = const Duration(seconds: 30);

  @override
  Future<void> load(List<String> assets) async => loaded = assets;

  @override
  Future<void> start(List<double> v) async {
    volumes = [...v];
    starts++;
    now = Duration.zero;
    paused = false;
    playingNow = true;
  }

  @override
  void setPaused(bool p) => paused = p;

  @override
  void setStemOn(int index, bool on) => volumes[index] = on ? 1 : 0;

  @override
  Duration get position => now;

  @override
  bool get isPlaying => playingNow;

  @override
  Future<void> stop() async => playingNow = false;

  @override
  Future<void> dispose() async => disposed = true;
}
