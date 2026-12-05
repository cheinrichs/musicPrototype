import 'package:ear_trainer/playground/concert_state.dart';
import 'package:ear_trainer/playground/song_catalogue.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_stem_engine.dart';

/// Concert Grove's free play (Trello card 237).
void main() {
  final twinkle = songById('twinkle');

  test('loads one stem per part, from the song\'s folder', () async {
    final engine = FakeStemEngine();
    final c = ConcertState(twinkle, engine: engine);
    await c.load();
    expect(engine.loaded, [
      'assets/audio/songs/twinkle/piano.wav',
      'assets/audio/songs/twinkle/flute.wav',
      'assets/audio/songs/twinkle/bells.wav',
    ]);
    expect(c.loaded, isTrue);
  });

  test('play starts every stem together; a tap fades one out and back in '
      'without stopping the song', () async {
    final engine = FakeStemEngine();
    final c = ConcertState(twinkle, engine: engine);
    await c.load();
    await c.playPause();
    expect(c.playing, isTrue);
    expect(engine.volumes, [1, 1, 1]);
    c.toggle(1);
    expect(c.isOn(1), isFalse);
    expect(engine.volumes, [1, 0, 1]);
    expect(engine.starts, 1);
    c.toggle(1);
    expect(engine.volumes, [1, 1, 1]);
    c.dispose();
  });

  test('an instrument turned off before play starts silent', () async {
    final engine = FakeStemEngine();
    final c = ConcertState(twinkle, engine: engine);
    await c.load();
    c.toggle(2);
    await c.playPause();
    expect(engine.volumes, [1, 1, 0]);
    c.dispose();
  });

  test('play pauses and resumes', () async {
    final engine = FakeStemEngine();
    final c = ConcertState(twinkle, engine: engine);
    await c.load();
    await c.playPause();
    await c.playPause();
    expect(c.playing, isFalse);
    expect(engine.paused, isTrue);
    await c.playPause();
    expect(c.playing, isTrue);
    expect(engine.paused, isFalse);
    c.dispose();
  });

  test('the song stops at its end, no loop (Cooper, 2026-12-05), and '
      'restart plays it again', () {
    fakeAsync((async) {
      final engine = FakeStemEngine();
      final c = ConcertState(twinkle, engine: engine);
      c.load();
      async.flushMicrotasks();
      c.playPause();
      async.flushMicrotasks();
      engine.now = const Duration(seconds: 15);
      async.elapse(ConcertState.tick);
      expect(c.progress, closeTo(0.5, 0.01));
      engine.playingNow = false; // the stems ran out
      async.elapse(ConcertState.tick);
      expect(c.playing, isFalse);
      expect(c.progress, 0);
      expect(engine.starts, 1);
      c.restart();
      async.flushMicrotasks();
      expect(c.playing, isTrue);
      expect(engine.starts, 2);
      c.dispose();
      expect(engine.disposed, isTrue);
    });
  });

  test('songs open by default, then one per Journey song reward', () {
    expect(openSongs(0), {'twinkle', 'mary'});
    expect(openSongs(1), {'twinkle', 'mary', 'ode_to_joy'});
    expect(openSongs(99).length, songCatalogue.length);
  });
}
