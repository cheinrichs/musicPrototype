# Voice lines — implementation status

**The wording lives in the Google Doc, not here:**
[SongStone — Voice Lines (authoring copy)](https://docs.google.com/document/d/1TFaYuu4gTD9aDDd0QxO_9OTWkRIU1TID1jSoeTc95fY/edit).
Edit wording there. The rules (control of error, talk in the gaps, name the position,
Clef a fifth above Piper, and the rest) live there too.

This file tracks only what the build has: which lines are **recorded**, which are **wired**
(a live round plays them), and **which asset** each maps to. Keeping the two jobs apart is
deliberate: the skill-tree spreadsheet drifted out of sync because one document tried to be
both the design and the build record.

- **Mechanic:** Trello card 231. At A1 Explore, in both games, repeated tapping is retired:
  the child **pops a bubble to commit**.
- **Card 210's hold has expired.** It held off GENERATING audio so nothing was recorded
  twice; Cooper has now recorded the Doc. Whether a human actor replaces these voices later
  is still open, and changes nothing here: a new take replaces a file under the same key.

**Where the build's lines live:** `lib/audio/voice_line.dart` (`VoiceLine`, the games'
lines), `lib/audio/shared_voice_line.dart` (`SharedVoiceLine`, the no-pole lines),
`assets/audio/voice/<enum name>.mp3`, and `tool/voice_batches/2026-11.json` (which delivered
take became which key).

Update this file in the same commit as any line that is recorded, wired, unwired or retired.

Status checked against the code on 2026-12-05.

## ⚠️ One script, no age bands (Cooper, 2026-11-29)

**Age bands are out of the MVP.** There is ONE canonical script for every child, varied by
DELIVERY (pace, warmth, the whisper), never by vocabulary. Nothing in the build picks a line,
level or game by age.

## ✅ WIRED 2026-12-01: 36 of the 42 lines (Cooper: "yeah i want it prioritized")

Every older take was retired in the same change (see Retired, below), so the two never
diverge. **Not wired:** the two High vs Low A1 "after" lines the Doc strikes through
(`hlClefPopHigh`, `hlPiperPopLow`), and the four celebrations: no set-end moment fits them
yet (a Journey stone's set leaves at once, and card 196 removed "play again", which the
"Again?" takes promise). Cooper's call where they go.

**Same or Different (the Matching Grove).** Cooper settled its lines on 2026-12-05 ("matching"
everywhere, never "same"). They are WIRED and NOT RECORDED: each plays once its take is in
`assets/audio/voice/` and listed in `GroveVoiceLine.recorded`
(`lib/games/matching_grove/audio/grove_voice_line.dart`); a test holds the list to exactly the
files on disk. Until then the Grove plays only the shared recorded lines: Explore's stall nudge,
and "Hmm" on two wrong in a row. Piper and Clef take turns by round (Piper first). The long
lines play on each character's FIRST round of a set only, as in the other games.

| Line | When | Takes (file name) |
|---|---|---|
| "Listen to the melodies coming from each side." | Observe, first round per character, BEFORE the melodies | `groveClefListen`, `grovePiperListen` |
| "Those melodies match!" | Observe, after both melodies, when they match | `groveClefTheyMatch`, `grovePiperTheyMatch` |
| "Those melodies sound different!" | Observe, after both melodies, when they differ | `groveClefTheyDiffer`, `grovePiperTheyDiffer` |
| "Matching melodies, matching cards." | The answer joins the melody cards: Observe's fly-up, Explore's right pop, Decide's right card | `groveClefMatchingCards`, `grovePiperMatchingCards` |
| "Different melodies, different cards." | The same, when they differ | `groveClefDifferentCards`, `grovePiperDifferentCards` |
| "Matching melodies get the matching cards, but different melodies get the different cards. Pop the bubble on the correct cards." | Explore, first round per character, after both melodies | `groveClefExploreIntro`, `grovePiperExploreIntro` |
| "Match or different? Pop the bubble on the correct cards." | Explore, later rounds, after both melodies | `groveClefExploreAsk`, `grovePiperExploreAsk` |
| "Complete the set. A matching melody gets a matching card, different melodies get a different card. Slide it up." | Decide, first round per character, after both melodies | `groveClefDecideIntro`, `grovePiperDecideIntro` |

16 takes. A wrong pop or a wrong card says nothing (control of error). A replay never asks
again. A child's pop, drop or tap silences any line. The next round waits for the cards line to
finish. Decide's later rounds have no line (Cooper gave Decide the intro only).

Also 2026-12-05: Observe's answering pair PULSES on its stump until tapped (it replaced the gold
ring), and tapping any card that is not the answer gesture hears both melodies again, at every
level, right card or wrong.

### How the rules are built in

- **Rule 4, talk in the gaps.** Every round's cue plays BEFORE its sounds. A0's narration
  starts once a note has FINISHED (the 1.65 s sample, after the last of three strikes for a
  short sound like the xylophone). A round's next line waits for the last landing note (the
  Observe flight's hold and Explore's post-pop dwell were raised to cover it). A child's tap,
  pop or drop silences whatever is being said. Tests run every stage of both games on a
  clock with each line's real length and fail on any line over a sound or another line.
- **Pole lines belong to the pole's owner**, checked line by line against the recorded
  text. Only the openings, sign-offs and ordering line name both poles, leading with the
  speaker's own.
- **Rule 12, alternate.** A0's opening and sign-off alternate by round (the sign-off by the
  character who did not open). "Hmm" and the stall nudge are recorded by both; at A1 and
  A2 only the asking character is on screen, so she says them, and the asker changes with
  the round's pole: no voice ever comes from an empty stage.
- **Rule 2, patterns not errors.** "Hmm" only after two wrong pops (A1) or two wrong drops
  (A2) in a row. A single wrong drop now says nothing (it used to play a "Nearly" nudge
  every time).

### ⚠️ Starting values for Cooper's ear (constants)

- **Intro rounds:** each character's FIRST ask in a set gets the intro line, later asks the
  after line (`introAsksPerCharacter = 1`, both games). The Doc names no number.
- **Stall:** "Pop a bubble when…" once a round, after 8 s with the bubbles awake and nothing
  done; any tap, pop or replay restarts the wait (`stallDelay`).
- **Reactive lines (Loud or Quiet A0):** on a child's SECOND tap of a side in a round; later
  taps say nothing.

### What a child hears, in order

**High vs Low**

| Stage | When | Line |
|---|---|---|
| A0 | Round start, before the notes | Opening, alternating: Clef "Give them both a tap…" / Piper "Tap them both and have a listen." |
| A0 | After each note of the pair | "That sounds high." / "And that sounds low." (owner of each note) |
| A0 | After each tapped note | "That sounds high." / "That sounds low." |
| A0 | After the tap that earns the arrow | Sign-off, the character who did not open: "You did it! … Tap the arrow when you're ready." |
| A1 | Round start | "Listen for the high one, then pop its bubble." (or Piper's low) |
| A1 | 8 s stalled | "Pop a bubble when you've decided." / "…when you're ready." |
| A1 | Two wrong pops | "Hmm" |
| A2 | Round start | First ask: "Slide the high one up to the top." Later: "Put the high one on top." (Piper's pair for low) |
| A2 | Two wrong drops | "Hmm", then the cue again, then the notes |
| Ordering | Round start, alternating | "Put them in order — …", each leading with her own pole |
| any | Tap the asking character | Her cue, then the notes. The other character: the notes only |

**Loud or Quiet**

| Stage | When | Line |
|---|---|---|
| A0 | Round start | Opening, alternating: Clef "Give them both a tap — one sounds loud and one sounds quiet." / Piper "Tap them both and have a listen." |
| A0 | After each sound | "Wow — that one's loud!" / "Ooh, that one's a little quiet." |
| A0 | After a tapped sound | The same; on a second tap of a side, "Look at it jump!" / "See? It barely moved." |
| A0 | After the tap that earns the arrow | Sign-off by the character who did not open |
| A1 | Round start | First ask: "Listen for the loud one, then pop its bubble." Later: "Pop the bubble on the loud one." (Piper's quiet pair) |
| A1 | 8 s stalled / two wrong pops | Stall nudge / "Hmm" |
| A2 | Round start | First ask: "The dial's locked. Help unlock it by sliding the loud one to the far end." Later: "Slide the loud one over to the far end." (Piper: quiet, near end) |
| A2 | Two wrong drops | "Hmm" (a single wrong drop: silent, the lock stays shut) |

---

## Retired

Status as of 2026-12-01: nothing retired is still called. Every replacement was wired in the
same change that unwired the old line.

| Retired line | Why | Asset | Still wired? |
|---|---|---|---|
| A1 keep-going cue, "Try tapping the high one again and again", and its siblings, both games | Taught the dead tapping mechanic (card 231) | none: never recorded, never in the code | no |
| Loud or Quiet stall nudges "Try tapping one", "Go on, give one a poke" | Same | none: never recorded, never in the code | no |
| "Give me the high one" / "Give me the low one" | First person, wrong target | `giveMeHigh`, `giveMeLow` (+ `45` variants) | no (2026-12-01) |
| "Nearly" / "so close" nudges | Untrue with two options; evaluative | `tryAgainClef`, `tryAgainPiper` (+ `45`, `67`, `8plus` variants) | no (2026-12-01) |
| The six-nudge set | Superseded by a single "Hmm" | as above | no (2026-12-01) |
| "Press the arrow when you're done!" | press → tap, done → ready | `pressTheArrowWhenDone` (not recorded) | no (2026-12-01) |
| The giggle | Retired in the doc | `giggleClef`, `gigglePiper` (not recorded) | no (2026-12-01) |
| "Tap Piper Fox / Clef to hear it again" | Nobody to redirect to with one character on screen | none | no |
| All "Pop the…" / "Pop it on the dial" variants of the British idiom | The British "pop" is killed so "pop the bubble" is unambiguous | none | no |
| "over at the far side" | Side-specific; the layout moves | none | no |
| "Ready when you are" | Redundant with the sign-off | none | no |
| "That one was the soft one, have another listen" and that set | Wrong-answer commentary | none | no |
| `putClefOnLow.mp3` | Misnamed: Clef never owns low | none (renamed long ago, commit `4c49ceb`) | no |

**Age-band lines, RETIRED-UNUSED 2026-11-29** (age bands out of the MVP): `listenForHigh45`,
`listenForLow45`, `giveMeHigh45`, `giveMeLow45`, `clefSaysHigher67`, `piperSaysLower67`,
`piperSaysLower67Second`, `listenForLower67`, `whichIsLower67`. Never wired; no longer
`VoiceLine` members; the files stay (`assets/audio/voice/README.md` records each).

The four band nudges (`tryAgainClef45`, `tryAgainPiper45`, `tryAgainPiper67`,
`tryAgainPiper8plus`) left with the rest of the "nearly" set on 2026-12-01.

---

## Captions — not voice lines, do not record

On-screen text for the watching adult: `captionText` and `secondaryCaptionText` in
`HighLowGameState`, `captionText` and `guidanceText` in `LoudQuietGameState`. The Explore
guidance that said "Keep tapping the higher one" (and the loud/quiet equivalent) was changed
on 2026-11-20 to "Listen for the higher one." / "Listen for the loud one.": it names no
gesture, so it is true for today's tapping and for card 231's bubble alike.
