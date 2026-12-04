import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';

import '../../../audio/audio_controller.dart';
import '../../../audio/sfx_type.dart';
import '../../../audio/spoken_line.dart';
import '../../high_low/models/high_low_instrument.dart';
import 'melody_renderer.dart';

/// One rendered melody, ready to play — as many times as asked. A "same"
/// pair plays ONE of these twice: literally the same audio (§13, guard 2).
class GroveMelody {
  final List<int> midis;

  /// Its length: the template's, the same for every melody.
  final Duration length;

  /// The engine's handle on it; null where there is no engine (tests, or a
  /// failed decode — the melody then plays as silence of the right length).
  final Object? source;

  const GroveMelody(this.midis, this.length, [this.source]);
}

/// What the Grove needs from audio. The game state talks only to this, so
/// tests can stand in for the engine.
abstract class GroveAudio {
  /// Renders [midis] on [instrument] — see [renderMelody].
  Future<GroveMelody> prepare(HighLowInstrument instrument, List<int> midis);

  /// Plays [melody]; resolves when it has finished.
  Future<void> play(GroveMelody melody);

  void stop();
  void release(GroveMelody melody);
  Future<void> playSfx(SfxType sfx);

  /// A recorded line, to its end. Only recorded lines are ever passed.
  Future<void> speak(SpokenLine line);
  void stopSpeaking();
}

/// The real thing: decodes each note sample once, renders with
/// [renderMelody], and plays the buffer through the app's audio engine.
class EngineGroveAudio implements GroveAudio {
  EngineGroveAudio({AudioController? audio})
    : _audio = audio ?? AudioController.instance;

  final AudioController _audio;
  final Map<String, Float32List?> _decoded = {};
  int _serial = 0;

  /// Enough of each sample for the longest note plus a late onset.
  static const _span = Duration(milliseconds: 900);

  Future<Float32List?> _note(String path) async {
    if (_decoded.containsKey(path)) return _decoded[path];
    return _decoded[path] = await _audio.decodeAsset(path, _span);
  }

  @override
  Future<GroveMelody> prepare(
    HighLowInstrument instrument,
    List<int> midis,
  ) async {
    // THE GROVE NEVER SPEAKS: a line still sounding from another screen (a
    // long sign-off, say) stops before any melody is heard here.
    _audio.stopCurrentClip();
    const template = MelodyTemplate.standard;
    final length = template.lengthOf(midis.length);
    final notes = <Float32List>[];
    for (final m in midis) {
      final pcm = await _note(instrument.assetPathForMidi(m));
      if (pcm == null) return GroveMelody(midis, length);
      notes.add(pcm);
    }
    final source = await _audio.loadRendered(
      'grove_melody_${_serial++}.wav',
      wavBytes(renderMelody(notes, template: template)),
    );
    return GroveMelody(midis, length, source);
  }

  @override
  Future<void> play(GroveMelody melody) async {
    final source = melody.source;
    if (source is AudioSource) {
      await _audio.playRenderedAndAwait(source);
    } else {
      await Future<void>.delayed(melody.length);
    }
  }

  @override
  void stop() => _audio.stopRendered();

  @override
  void release(GroveMelody melody) {
    final source = melody.source;
    if (source is AudioSource) _audio.disposeRendered(source);
  }

  @override
  Future<void> playSfx(SfxType sfx) => _audio.playSfx(sfx);

  @override
  Future<void> speak(SpokenLine line) => _audio.playVoiceLineAndAwait(line);

  @override
  void stopSpeaking() => _audio.stopCurrentClip();
}
