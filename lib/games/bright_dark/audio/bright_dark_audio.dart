import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';

import '../../../audio/audio_controller.dart';
import '../../../audio/sfx_type.dart';
import '../../../audio/spoken_line.dart';
import '../../matching_grove/audio/melody_renderer.dart' show wavBytes;
import '../models/bright_dark_round.dart';
import 'chord_renderer.dart';

/// One rendered chord, ready to play as many times as asked.
class BrightDarkSound {
  final BrightDarkChord chord;

  /// The template's length, the same for every chord.
  final Duration length;

  /// The engine's handle; null where there is no engine (tests, or a failed
  /// decode — the chord then "plays" as silence of the right length).
  final Object? source;

  const BrightDarkSound(this.chord, this.length, [this.source]);
}

/// What Bright & Dark needs from audio. The game state talks only to this,
/// so tests can stand in for the engine.
abstract class BrightDarkAudio {
  /// Renders both chords of [pair] TOGETHER (see [renderChordPair]): one
  /// alignment, one level, one gain. Returns (bright, dark).
  Future<(BrightDarkSound, BrightDarkSound)> preparePair(BrightDarkPair pair);

  /// Plays [sound], stopping any chord still sounding; resolves when done.
  Future<void> play(BrightDarkSound sound);

  void stop();
  void release(BrightDarkSound sound);
  Future<void> playSfx(SfxType sfx);

  /// A recorded line, to its end. Only lines that exist are ever passed.
  Future<void> speak(SpokenLine line);
  void stopSpeaking();
}

class EngineBrightDarkAudio implements BrightDarkAudio {
  EngineBrightDarkAudio({AudioController? audio})
    : _audio = audio ?? AudioController.instance;

  final AudioController _audio;
  final Map<String, Float32List?> _decoded = {};
  int _serial = 0;

  /// Enough of each sample for a whole chord plus a late arrival.
  static const _span = Duration(milliseconds: 2200);

  Future<Float32List?> _note(String path) async {
    if (_decoded.containsKey(path)) return _decoded[path];
    return _decoded[path] = await _audio.decodeAsset(path, _span);
  }

  Future<List<Float32List>?> _notes(BrightDarkChord chord) async {
    final out = <Float32List>[];
    for (final m in chord.midis) {
      final pcm = await _note(chord.instrument.assetPathForMidi(m));
      if (pcm == null) return null;
      out.add(pcm);
    }
    return out;
  }

  @override
  Future<(BrightDarkSound, BrightDarkSound)> preparePair(
    BrightDarkPair pair,
  ) async {
    const length = Duration(milliseconds: 1400);
    final bright = await _notes(pair.bright);
    final dark = await _notes(pair.dark);
    if (bright == null || dark == null) {
      return (
        BrightDarkSound(pair.bright, length),
        BrightDarkSound(pair.dark, length),
      );
    }
    final (b, d) = renderChordPair(bright, dark);
    final bs = await _audio.loadRendered(
      'bright_dark_${_serial++}.wav',
      wavBytes(b),
    );
    final ds = await _audio.loadRendered(
      'bright_dark_${_serial++}.wav',
      wavBytes(d),
    );
    return (
      BrightDarkSound(pair.bright, ChordTemplate.standard.length, bs),
      BrightDarkSound(pair.dark, ChordTemplate.standard.length, ds),
    );
  }

  @override
  Future<void> play(BrightDarkSound sound) async {
    final source = sound.source;
    if (source is AudioSource) {
      await _audio.playRenderedAndAwait(source);
    } else {
      await Future<void>.delayed(sound.length);
    }
  }

  @override
  void stop() => _audio.stopRendered();

  @override
  void release(BrightDarkSound sound) {
    final source = sound.source;
    if (source is AudioSource) _audio.disposeRendered(source);
  }

  @override
  Future<void> playSfx(SfxType sfx) => _audio.playSfx(sfx);

  @override
  Future<void> speak(SpokenLine line) => _audio.playVoiceLineAndAwait(line);

  @override
  void stopSpeaking() => _audio.stopCurrentClip();
}
