import 'dart:async';

import 'package:flutter_soloud/flutter_soloud.dart';

import '../audio/audio_controller.dart';

/// Plays a song's stems together, in step (Trello card 237).
///
/// The card's warning: starting several ordinary players one after another
/// lets them drift. Here every stem is started PAUSED, all are put in one
/// SoLoud voice group, and the group is unpaused in one call, so they begin
/// on the same audio frame of the same mixer. Turning a stem off fades its
/// volume to zero rather than pausing it, so it keeps its place and comes
/// back in step.
abstract class StemEngine {
  Future<void> load(List<String> assets);

  /// Every stem from the beginning, together, at [volumes] (1 on, 0 off).
  Future<void> start(List<double> volumes);
  void setPaused(bool paused);

  /// A short fade, never a cut, so nothing clicks.
  void setStemOn(int index, bool on);

  Duration get position;
  Duration get length;

  /// Whether the song is still playing (false once it has ended).
  bool get isPlaying;
  Future<void> stop();
  Future<void> dispose();
}

class SoLoudStemEngine implements StemEngine {
  static const Duration fade = Duration(milliseconds: 80);

  SoLoud get _soloud => SoLoud.instance;
  final List<AudioSource> _sources = [];
  List<SoundHandle> _handles = [];
  SoundHandle? _group;
  Duration _length = Duration.zero;

  @override
  Future<void> load(List<String> assets) async {
    await AudioController.instance.init();
    for (final a in assets) {
      final s = await _soloud.loadAsset(a);
      _sources.add(s);
      final l = _soloud.getLength(s);
      if (l > _length) _length = l;
    }
  }

  @override
  Future<void> start(List<double> volumes) async {
    await stop();
    final handles = <SoundHandle>[];
    for (var i = 0; i < _sources.length; i++) {
      handles.add(
        await _soloud.play(_sources[i], volume: volumes[i], paused: true),
      );
    }
    final group = _soloud.createVoiceGroup();
    _soloud.addVoicesToGroup(group, handles);
    _handles = handles;
    _group = group;
    _soloud.setPause(group, false); // all at once
  }

  @override
  void setPaused(bool paused) {
    final g = _group;
    if (g != null) _soloud.setPause(g, paused);
  }

  @override
  void setStemOn(int index, bool on) {
    if (index >= _handles.length) return;
    final h = _handles[index];
    if (!_soloud.getIsValidVoiceHandle(h)) return;
    _soloud.fadeVolume(h, on ? 1 : 0, fade);
  }

  @override
  Duration get position {
    for (final h in _handles) {
      if (_soloud.getIsValidVoiceHandle(h)) return _soloud.getPosition(h);
    }
    return _handles.isEmpty ? Duration.zero : _length;
  }

  @override
  Duration get length => _length;

  @override
  bool get isPlaying => _handles.any(_soloud.getIsValidVoiceHandle);

  @override
  Future<void> stop() async {
    for (final h in _handles) {
      if (_soloud.getIsValidVoiceHandle(h)) await _soloud.stop(h);
    }
    final g = _group;
    if (g != null) _soloud.destroyVoiceGroup(g);
    _handles = [];
    _group = null;
  }

  @override
  Future<void> dispose() async {
    await stop();
    for (final s in _sources) {
      await _soloud.disposeSource(s);
    }
    _sources.clear();
  }
}
