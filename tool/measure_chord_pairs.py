#!/usr/bin/env python3
"""Measure Bright & Dark's chord pairs on the REAL note samples (card 232,
conflict 1: "verify by measurement, not by ear").

A chord is three note samples mixed into one buffer. In a matched pair
(C-E-G against C-Eb-G) only the third differs, so if the two thirds start
at different moments relative to the root and fifth, the major chord can
flam where the minor does not, and a child can sort by the flam without
hearing harmony at all.

This renders every pair the app can deal, exactly as
lib/games/bright_dark/audio/chord_renderer.dart does (each note aligned on
its own ARRIVAL: the first 10 ms block whose RMS reaches -6 dB of its
own peak, after a fixed 30 ms pre-roll with a 20 ms fade-in; the pair is
then level-matched), then measures, per chord:

Why arrival and not the Grove's -20 dB sample onset: measured 2026-12-04,
the -20 dB onset left bowed and blown notes arriving up to 450 ms apart
in one chord (cello) because their swells differ, and 76 pairs over the
limit. Anchoring on the -6 dB arrival brought every instrument to
<= 10 ms (the envelope's own resolution).

  spread_ms   how far apart the three notes ARRIVE inside the rendered
              chord, measured independently of the anchor (2 ms RMS
              blocks, at -10 dB and -3 dB of each note's own peak).
              Simultaneity breaks down around 20-30 ms.
  pair_ms     |major spread pattern - minor spread pattern|: how much
              later or earlier the major third arrives than the minor
              third, relative to the shared root. This is the leakage.
  level_db    major RMS minus minor RMS over the whole render (0 by
              construction once level-matched; kept as a check).
  peak        sample peak after the pair's one shared gain (no clipping).

Usage:
    python3 tool/measure_chord_pairs.py             # every instrument
    python3 tool/measure_chord_pairs.py piano flute
    python3 tool/measure_chord_pairs.py --align t6  # try a later anchor

Exits non-zero if any pair's pair_ms exceeds LEAK_LIMIT_MS or its level
differs by more than LEVEL_LIMIT_DB, so a regression shows up in a run.
"""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from measure_note_pitch import decode_to_wav, read_pcm16_mono  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parent.parent
NOTES_DIR = REPO_ROOT / "assets" / "audio" / "notes"
SR = 44100

# Mirrors ChordTemplate.standard in chord_renderer.dart.
CHORD_MS = 1400
FADE_MS = 150
PRE_ROLL_MS = 30
FADE_IN_MS = 20
CEILING = 0.89  # about -1 dBFS

LEAK_LIMIT_MS = 10.0
LEVEL_LIMIT_DB = 1.5
BLOCK_MS = 10

# Mirrors brightDarkInstruments: sample dir and (lowest, highest) MIDI.
# Only struck and plucked instruments pass (measured 2026-12-04). Their
# notes arrive at once and stay put; bowed and blown notes SWELL, each at
# its own rate, so no single alignment point lines a chord up at every
# loudness. Run with --all to see them fail: cello up to 400 ms, flute
# 440 ms, trumpet 180 ms, violin 110 ms, oboe 44 ms of spread.
INSTRUMENTS = {
    "piano": ("piano", 60, 83, set()),
    "guitar": ("guitar", 48, 71, {70}),
    "xylophone": ("xylophone", 65, 108, set()),
}
HELD_BACK = {
    "cello": ("cello", 60, 83, set()),
    "oboe": ("oboe", 60, 83, set()),
    "trumpet": ("trumpet", 60, 83, set()),
    "flute": ("flute", 60, 96, set()),
    "violin": ("violin", 60, 96, set()),
}
# electric_guitar is sampled in minor thirds only: no triad is playable.

NAMES = ["c", "c_sharp_", "d", "d_sharp_", "e", "f", "f_sharp_", "g",
         "g_sharp_", "a", "a_sharp_", "b"]


def filename(midi: int) -> str:
    name = NAMES[midi % 12]
    octave = midi // 12 - 1
    return f"{name}{octave}.mp3"


_cache: dict[Path, np.ndarray] = {}


def load(path: Path, work: Path) -> np.ndarray:
    if path not in _cache:
        wav = work / (path.parent.name + "_" + path.stem + ".wav")
        decode_to_wav(path, wav)
        raw, sr = read_pcm16_mono(wav)
        assert sr == SR, (path, sr)
        _cache[path] = np.asarray(raw, dtype=np.float64) / 32768.0
    return _cache[path]


def onset_frame(pcm: np.ndarray) -> int:
    """Same as onsetFrame() in melody_renderer.dart: first frame at or
    above a tenth (-20 dB) of the sample's own peak."""
    peak = np.abs(pcm).max()
    if peak == 0:
        return 0
    return int(np.flatnonzero(np.abs(pcm) >= peak * 0.1)[0])


def env_t6(pcm: np.ndarray) -> int:
    """Frame where a 10 ms RMS envelope first reaches -6 dB of its peak."""
    block = SR * BLOCK_MS // 1000
    usable = (len(pcm) // block) * block
    env = np.sqrt((pcm[:usable].reshape(-1, block) ** 2).mean(axis=1))
    if env.max() == 0:
        return 0
    return int(np.flatnonzero(env >= env.max() * 0.5)[0]) * block


def arrival_ms(pcm: np.ndarray, rel_db: float, block_ms: int = 2) -> float:
    """An INDEPENDENT arrival measure (finer blocks, its own threshold), so
    the check is not just the anchor measured back against itself."""
    block = SR * block_ms // 1000
    usable = (len(pcm) // block) * block
    env = np.sqrt((pcm[:usable].reshape(-1, block) ** 2).mean(axis=1))
    if env.max() == 0:
        return 0.0
    level = env.max() * 10 ** (rel_db / 20)
    return float(np.flatnonzero(env >= level)[0]) * block_ms


def place(pcm: np.ndarray, align: str) -> np.ndarray:
    frames = SR * CHORD_MS // 1000
    fade = SR * FADE_MS // 1000
    pre = SR * PRE_ROLL_MS // 1000
    anchor = onset_frame(pcm) if align == "t20" else env_t6(pcm)
    start = anchor - pre
    out = np.zeros(frames)
    src = pcm[max(start, 0):max(start, 0) + frames - max(-start, 0)]
    out[max(-start, 0):max(-start, 0) + len(src)] = src
    fade_in = SR * FADE_IN_MS // 1000
    out[:fade_in] *= np.linspace(0, 1, fade_in)
    out[frames - fade:] *= np.linspace(1, 0, fade)
    return out


def measure_pair(notes_dir: Path, root: int, work: Path, align: str):
    triads = {"major": (0, 4, 7), "minor": (0, 3, 7)}
    placed = {
        q: [place(load(notes_dir / filename(root + i), work), align)
            for i in ivs]
        for q, ivs in triads.items()
    }
    mixes = {q: sum(p) for q, p in placed.items()}
    # Level-matched: the minor chord is scaled to the major's RMS, so the
    # pair differs in the third and nothing else a child could use.
    rms0 = {q: np.sqrt(np.mean(m ** 2)) for q, m in mixes.items()}
    if rms0["minor"] > 0:
        mixes["minor"] = mixes["minor"] * (rms0["major"] / rms0["minor"])
    peak = max(np.abs(m).max() for m in mixes.values())
    gain = min(1.0, CEILING / peak) if peak else 1.0
    spread = {"major": 0.0, "minor": 0.0}
    pair = 0.0
    # Measured at two thresholds on 2 ms blocks; the worst is reported.
    for rel_db in (-10.0, -3.0):
        arrivals = {q: [arrival_ms(p, rel_db) for p in ps]
                    for q, ps in placed.items()}
        for q, a in arrivals.items():
            spread[q] = max(spread[q], max(a) - min(a))
        # Third's arrival relative to the root, major vs minor.
        rel = {q: a[1] - a[0] for q, a in arrivals.items()}
        pair = max(pair, abs(rel["major"] - rel["minor"]))
    rms = {q: np.sqrt(np.mean((m * gain) ** 2)) for q, m in mixes.items()}
    return {
        "spread_major": spread["major"],
        "spread_minor": spread["minor"],
        "pair_ms": pair,
        "level_db": 20 * np.log10(rms["major"] / rms["minor"]),
        "peak": peak * gain,
        "gain": gain,
    }


def available(name: str):
    sample_dir, lo, hi, missing = INSTRUMENTS[name]
    d = NOTES_DIR / sample_dir
    if lo is None:
        midis = []
        for f in d.glob("*.mp3"):
            stem = f.stem
            for i, n in enumerate(NAMES):
                n = n.rstrip("_")
                if stem.startswith(n) and stem[len(n):].lstrip("_").isdigit() \
                        and (("sharp" in n) == ("sharp" in stem)):
                    midis.append((int(stem[len(n):].lstrip("_")) + 1) * 12 + i)
        avail = set(midis)
    else:
        avail = set(range(lo, hi + 1)) - missing
    return d, avail


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("instruments", nargs="*")
    ap.add_argument("--all", action="store_true",
                    help="also measure the held-back sustained instruments")
    ap.add_argument("--align", choices=["t20", "t6"], default="t6")
    args = ap.parse_args()
    INSTRUMENTS.update(HELD_BACK if args.all else {})
    if not args.instruments:
        args.instruments = list(INSTRUMENTS)
    else:
        INSTRUMENTS.update(HELD_BACK)
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        for name in args.instruments:
            d, avail = available(name)
            roots = [r for r in sorted(avail)
                     if {r, r + 3, r + 4, r + 7} <= avail]
            rows = [measure_pair(d, r, work, args.align) for r in roots]
            if not rows:
                print(f"{name:16s} no playable triads")
                continue
            worst_spread = max(max(r["spread_major"], r["spread_minor"])
                               for r in rows)
            worst_pair = max(r["pair_ms"] for r in rows)
            worst_level = max(abs(r["level_db"]) for r in rows)
            worst_peak = max(r["peak"] for r in rows)
            bad = [(roots[i], r) for i, r in enumerate(rows)
                   if r["pair_ms"] > LEAK_LIMIT_MS
                   or abs(r["level_db"]) > LEVEL_LIMIT_DB]
            failures += len(bad)
            print(f"{name:16s} roots={len(roots):2d}  "
                  f"spread<={worst_spread:5.0f}ms  pair<={worst_pair:4.0f}ms  "
                  f"level<={worst_level:4.1f}dB  peak<={worst_peak:.2f}  "
                  f"bad={len(bad)}")
            for root, r in bad:
                print(f"    root {root}: pair {r['pair_ms']:.0f}ms "
                      f"level {r['level_db']:+.1f}dB "
                      f"spread {r['spread_major']:.0f}/{r['spread_minor']:.0f}")
    print(f"\n{failures} pair(s) over the limits "
          f"({LEAK_LIMIT_MS:.0f} ms, {LEVEL_LIMIT_DB} dB)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
