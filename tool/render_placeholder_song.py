"""Renders a PLACEHOLDER Concert Grove song from the app's own note samples
(Trello card 237): one WAV stem per instrument, all the same length and
starting at sample 0, so they stay in sync when played together.

It stands in until Cooper's Logic Pro stems exist. The arrangement passes
the tune between instruments on purpose (the card: "a melody could pass
between instruments throughout a song"): the piano has it first and last,
the flute takes the middle and plays long harmony notes elsewhere, and the
bells add a sparkle at the start of each bar.

Why WAV, not MP3: an MP3 encoder pads the start, by a different amount per
file, which would put stems out of step. Mono 32 kHz keeps them small.

macOS only: decodes the MP3 samples with the built-in `afconvert`.

    python3 tool/render_placeholder_song.py
"""

import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NOTES = os.path.join(ROOT, "assets", "audio", "notes")
OUT = os.path.join(ROOT, "assets", "audio", "songs", "twinkle")
RATE = 32000
BEAT = 0.6  # seconds: 100 bpm
FADE = int(0.03 * RATE)  # a note cut short fades out over 30 ms

_cache = {}


def sample(instrument, note):
    """The note's sample as float mono at RATE."""
    key = (instrument, note)
    if key in _cache:
        return _cache[key]
    folder = NOTES if instrument == "piano_root" else os.path.join(NOTES, instrument)
    src = os.path.join(folder, note + ".mp3")
    with tempfile.TemporaryDirectory() as tmp:
        dst = os.path.join(tmp, "n.wav")
        subprocess.run(
            ["afconvert", "-f", "WAVE", "-d", f"LEI16@{RATE}", "-c", "1", src, dst],
            check=True,
        )
        with wave.open(dst) as w:
            data = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16)
    out = data.astype(np.float32) / 32768.0
    _cache[key] = out
    return out


def render(instrument, events, total_beats, gain):
    """[events]: (start beat, length in beats, note name or None)."""
    # A tail long enough for the last notes to ring out.
    track = np.zeros(int((total_beats * BEAT + 4) * RATE), dtype=np.float32)
    for start, length, note in events:
        if note is None:
            continue
        s = sample(instrument, note)
        # Let it ring to the next note of this stem, then fade.
        keep = min(len(s), int(length * BEAT * RATE) + FADE)
        piece = s[:keep].copy()
        if keep < len(s):
            piece[-FADE:] *= np.linspace(1, 0, FADE, dtype=np.float32)
        at = int(start * BEAT * RATE)
        track[at : at + len(piece)] += piece * gain
    return track


# The tune, in C, line by line: 7 notes of a beat and the last held two.
LINES = [
    "c5 c5 g5 g5 a5 a5 g5",
    "f5 f5 e5 e5 d5 d5 c5",
    "g5 g5 f5 f5 e5 e5 d5",
    "g5 g5 f5 f5 e5 e5 d5",
    "c5 c5 g5 g5 a5 a5 g5",
    "f5 f5 e5 e5 d5 d5 c5",
]
# Chords, one per two beats, two lines at a time.
OUTER = ["C", "C", "F", "C", "F", "C", "G", "C"]
MIDDLE = ["C", "F", "C", "G", "C", "F", "C", "G"]
FLUTE_THIRD = {"C": "e5", "F": "a4", "G": "b4"}
BELL_ROOT = {"C": "c6", "F": "f6", "G": "g6"}


def tune(lines, octave_down=False):
    events = []
    for i, line in enumerate(lines):
        notes = line.split()
        for j, n in enumerate(notes):
            if octave_down:
                n = n[:-1] + str(int(n[-1]) - 1)
            events.append((i * 8 + j, 2 if j == 6 else 1, n))
    return events


def main():
    if sys.platform != "darwin":
        sys.exit("needs macOS (afconvert)")
    total = len(LINES) * 8
    piano, flute, bells = [], [], []
    for i, line in enumerate(LINES):
        middle = i in (2, 3)
        # Each line is four chords of two beats; the lists run two lines.
        half = (i % 2) * 4
        chords = (MIDDLE if middle else OUTER)[half : half + 4]
        if middle:
            flute += [(i * 8 + e[0] % 8, e[1], e[2]) for e in tune([line])]
        else:
            # The tune an octave down on the piano (its samples stop at b5).
            piano += [(i * 8 + e[0] % 8, e[1], e[2]) for e in tune([line], True)]
            flute += [(i * 8 + k * 2, 2, FLUTE_THIRD[c]) for k, c in enumerate(chords)]
        for k in range(0, 8, 4):
            bells.append((i * 8 + k, 4, BELL_ROOT[chords[k // 2]]))
    stems = {
        "piano": render("piano", piano, total, 0.9),
        "flute": render("flute", flute, total, 0.7),
        "bells": render("bells", bells, total, 0.35),
    }
    length = max(len(t) for t in stems.values())
    os.makedirs(OUT, exist_ok=True)
    peak = max(np.abs(t).max() for t in stems.values())
    for name, track in stems.items():
        padded = np.zeros(length, dtype=np.float32)
        padded[: len(track)] = track
        pcm = (np.clip(padded / max(peak, 1.0), -1, 1) * 32767).astype(np.int16)
        with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm.tobytes())
        print(name, f"{length / RATE:.1f} s")


if __name__ == "__main__":
    main()
