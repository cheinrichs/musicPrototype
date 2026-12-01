# Voice lines (Trello card 93)

Recordings for `VoiceLine` (see `lib/audio/voice_line.dart`) go here, one
`.mp3` per enum value, named after it. 23 exist as of 2026-09-07 — see
`lib/audio/voice_line.dart`'s class doc for the full list and what each
one is. (`giveMeHigh`/`giveMeLow` were named `putMeOnHigh`/`putMeOnLow`
until the A2 drag direction reversed 2026-09 — the child now drags an
instrument to the character instead of dragging the character onto an
instrument, so "put me on the high one" read backwards; the recording
itself already said "give me the high one," so only the enum/asset names
needed to catch up. See lib/audio/voice_line.dart's doc comments.)

## Retired-unused, 2026-12-01: every older game line

Replaced, in the same change, by the 2026-11 batch's lines (below). **Kept,
not deleted** (their provenance is in `tool/build_voice_lines.py`); no
code can reach them: they are no longer enum members, and a test fails if
a wired line is not from the 2026-11 batch.

| File | Line | Why retired | Replaced by |
|---|---|---|---|
| `clefSaysHigh.mp3`, `clefSaysHighSecond.mp3` | "Ooh, that one sounds high" (and the "and…" take) | The Doc now says "That sounds high." | `hlClefThatSoundsHigh`, `hlClefAndThatSoundsHigh` |
| `piperSaysLow.mp3`, `piperSaysLowSecond.mp3` | "That one sounds low" | The Doc says "That sounds low." | `hlPiperThatSoundsLow`, `hlPiperAndThatSoundsLow` |
| `listenForHigh.mp3`, `listenForLow.mp3` | "Ooh, listen for the high one" | Superseded by the bubble line | `hlClefListenPopHigh`, `hlPiperListenPopLow` |
| `giveMeHigh.mp3`, `giveMeLow.mp3` | "Give me the high one" | First person, wrong target | `hlClefSlideHighUp` / `hlClefPutHighOnTop`, Piper's pair |
| `tryAgainClef.mp3`, `tryAgainClef45.mp3`, `tryAgainPiper.mp3`, `tryAgainPiper45.mp3`, `tryAgainPiper67.mp3`, `tryAgainPiper8plus.mp3` | "Nearly!" / "So close!" nudges | Untrue with two options; evaluative | `clefHmm`, `piperHmm`, on a pattern only |

Never recorded, and gone from the code: the arrow cue ("Press the arrow
when you're done!", replaced by the A0 sign-off) and the giggle (retired
in the Doc). Both used to play as silence.

## Retired-unused, 2026-11-29: the age-band lines

**Age bands are out of the MVP** (Cooper, 2026-11-29: "i think age bands
should be removed from mvp for now"). One canonical script for every
child, varied by delivery, never vocabulary. The quiz still asks a
child's age and Settings shows it; nothing reads it.

These nine recordings (2026-09-07 batch, below) were never wired and now
never will be under the MVP. **Kept, not deleted**, so nothing has to be
re-recorded if bands come back. They are no longer `VoiceLine` members;
the mapping from upload to file is still in `tool/build_voice_lines.py`.

| File | Band | Line |
|---|---|---|
| `listenForHigh45.mp3` | 4-5 | Clef, "Which one sounds high?" |
| `listenForLow45.mp3` | 4-5 | Piper, "Which one sounds low?" |
| `giveMeHigh45.mp3` | 4-5 | Clef, "Can you give me the high one?" |
| `giveMeLow45.mp3` | 4-5 | Piper, "Can you give me the low one?" |
| `clefSaysHigher67.mp3` | 6-7 | Clef, "That note's higher." |
| `piperSaysLower67.mp3` | 6-7 | Piper, "That one's lower." |
| `piperSaysLower67Second.mp3` | 6-7 | Piper, "And that one's lower." |
| `listenForLower67.mp3` | 6-7 | Piper, "Listen for the lower note." |
| `whichIsLower67.mp3` | 6-7 | Piper, "Which note is lower?" |

The other four band recordings (`tryAgainClef45`, `tryAgainPiper45`,
`tryAgainPiper67`, `tryAgainPiper8plus`) played in the rotating nudge pool
until 2026-12-01, when "Hmm" replaced the pool: retired with the rest of
the "nearly" set (above).

## 2026-11: the bubble and agency lines (42)

Cooper's 42 lines for the voice-line Doc (bubbles, A0/A1/A2 prompts,
ordering, reactive lines, sign-offs, stall nudges, celebrations), in
`tool/voice_batches/2026-11.json`. **That file is the mapping**: asset key
(the mp3 name here, and the `VoiceLine` member it will become) -> the
delivered filename -> the line as spoken. Keys are prefixed `hl`/`lq` for
High vs Low / Loud or Quiet; the eight shared lines have none. Imported
with:

    python3 -E tool/build_voice_lines.py --manifest tool/voice_batches/2026-11.json \
        --batch-dir "<the voice_lines_incoming folder>" --apply --limit-to-target

- The folder held 44 WAVs: two were misspelled first copies
  (`[enthusiam]`) Cooper re-sent renamed, sha256-identical to the
  renamed ones. They are listed under `excluded` with that reason; the
  script refuses to write anything unless every WAV in the folder is
  either imported or excluded, so a duplicate cannot slip in twice.
- **Levels.** Delivered at -23.1 to -13.8 LUFS (9.3 LU apart). Now
  -19.26 to -18.91 as encoded, level with the 23 earlier lines (-19.0 to
  -19.2 encoded; the -18.6 target is pre-encode and the 64k encode takes
  ~0.5 LU off every line alike).
- **Rule 13** (Cooper: loud and soft live in the delivery, never the
  recording level). Piper's whispered "Pop the bubble on the quiet one"
  came in 4.5 LU under the set, with its spoken opening already near full
  scale, so gain alone could not lift it. It, and two lines that were
  0.5-0.9 LU short, were peak-limited (`normalize_loudness.peak_limit`:
  a slow gain, no pitch or timing change): the whisper line by up to
  3.3 dB on its loud opening phrase, the other two by under 1 dB.
- Two High vs Low lines the Doc strikes through were recorded anyway
  (`hlClefPopHigh`, `hlPiperPopLow`). Imported; not wired unless Cooper
  wants them.
- **WIRED 2026-12-01** (Cooper: "yeah i want it prioritized"): 36 of the
  42 are now `VoiceLine` / `SharedVoiceLine` members and play. Not wired:
  the two struck-through lines above, and the four celebrations
  (`clefBrilliant`, `clefBrilliantAgain`, `piperGoodEar`,
  `piperGoodEarAgain`) — no set-end moment fits them yet (a stone's set
  leaves at once, and card 196 removed "play again", which the "Again?"
  takes promise). Where each wired line plays: docs/product/VOICE_LINES.md.

## 2026-09-07: the 4-5 and 6-7 age bands

Seventeen new lines (Trello card "Voice clips for the next age band of
High/Low"), processed through the same `tool/build_voice_lines.py`
pipeline as the batch below. Four of them *replace* existing files
rather than adding new ones — `clefSaysHigh.mp3`, `clefSaysHighSecond.mp3`,
`piperSaysLow.mp3`, `piperSaysLowSecond.mp3` — because Cooper's script
review decided 4-5's slightly fuller wording ("That **one** sounds
high") becomes canonical for both the 2-3 and 4-5 bands, retiring the
2-3-only originals rather than keeping two near-identical recordings
live. The other thirteen are new members, several for a 6-7 band that
isn't complete yet (Clef's 6-7 A1/A2/nudge and the second half of his
A0 pair have no recording yet) and one for 8+ (a single nudge line —
see `lib/audio/voice_line.dart`'s class doc for why the rest of 8+
collapsed into 6-7).

No age-band selector exists in the app yet, so only the four repointed
A0 files are actually reachable in a real session today — the other
thirteen are real, committed, and tested (`test/audio/voice_line_test.dart`
checks every `VoiceLine` resolves to a file that exists), ready for
whenever that selector lands. Not a guess about scope: the age-band
picker is its own separate, unstarted epic (Trello card PqqgLOwF), and
this card's own description already treats "which band plays when" as
outside what it's asking for — same shape as `ConceptTier`'s three-note
tiers landing ahead of their own screen, which Cooper did confirm
explicitly for that case.

Nine re-recorded 2026-09 (`tool/build_voice_lines.py`) from 24kHz mono
WAVs, replacing the original placeholder takes. The tenth,
`listenForLow.mp3` (Piper's "listen for the low one," the counterpart to
Clef's `listenForHigh`), predates that batch — it wasn't part of the
nine but Cooper confirmed the existing take was already fine to use
("there's nothing wrong with the listen for the low one line ... that
line is fine for use"), so it was run through the same pipeline and
folded in rather than left as a gap or re-recorded unnecessarily. Same
24kHz source format as the rest; its measured fundamental (108Hz) sits
inside the other Piper lines' own range (106-142Hz).

**Cross-batch consistency is a standing concern, not a one-off.** Cooper
records against a free Gemini credit allowance and comes back with more
lines whenever a fresh session allows — sometimes a full batch, sometimes
one replacement line. `tool/build_voice_lines.py` supports both: point
`--uploads-dir` at a session's folder to process whatever's mapped and
present there (older mapped files simply not being in a given folder is
normal, not an error), or `--file`/`--voice-line` to drop in a single new
line directly. Either way, always check the new file's own headroom
ceiling against the standing `VOICE_TARGET_LUFS` before trusting it fits
— the script warns if a newly-processed file can't reach target, which
is the signal that a new batch needs the target re-derived rather than
just applied.

All ten files are gain-normalized together (never pitch-shifted — Clef
and Piper's relative pitch is deliberate character design) to their own
target, separate from the note library and derived from the data rather
than picked upfront: an initial attempt at -14.0 LUFS (chosen only to
sit above the notes' -18.0) left most files headroom-limited and
*widened* their spread instead of closing it — a target most files can't
reach isn't a target. Re-derived by forcing every file to its true
post-encode headroom ceiling first (run at an unreachably hot target and
read off where each one actually lands), then targeting the lowest of
those ceilings among files with no recording defect. One 2026-09 line
(`clefSaysHighSecond.mp3`) was investigated for a suspected defect — its
envelope has an unusually loud ~20ms passage that looked like an isolated
click at a coarse (20ms-window) resolution — but a finer (2ms-window)
look at the untouched 24kHz source showed a smooth build-and-decay over
that whole passage, the signature of genuine vocal emphasis, not a
click's instant discontinuity. Nothing was excluded or altered on that
basis; the line's lower ceiling (its performance is simply more dynamic
than the other eight) is real and left as recorded.

Current target: **-18.6 LUFS**, derived from the ten lines above. Nine
land within 0.12 LU of each other; `clefSaysHighSecond.mp3` sits about
2.6 LU quieter, capped by its own loud passage under a flat scalar gain
— not a shortfall to chase further without either accepting it as this
take's character or getting a re-take with less peak dynamics. This ends
up close to, and just under, the note library's -18.0 rather than above
it — correct per Cooper: consistency between the voice lines matters
more than the voice-vs-notes offset, which if it matters can be restored
later with a uniform playback-time gain across the whole voice set
rather than sacrificed here.

True peak is held to ≤-1dBTP no matter what for every file, verified
against the actual *encoded* mp3 (which can overshoot a pre-encode
estimate for speech more than it ever did for the note library — see
`tool/normalize_loudness.py`'s `process_file`, which iterates until the
real encoded peak clears the ceiling). Processing happens in a scratch
dir outside the repo — source WAVs are never committed, only the final
mp3s.
