import 'dart:math' as math;

import '../../../audio/strike_figure.dart';
import 'instrument_sheets.dart';

/// Instruments that can appear as the two characters in the High/Low game.
///
/// Each one declares the real MIDI range its own sample library actually
/// covers — [lowestSampleMidi]/[highestSampleMidi] — and [assetPathForMidi]
/// looks its files up directly by that real pitch. This replaced an
/// earlier design (Trello card 44) that forced every instrument's samples
/// into the same fixed C4-B5 slot names as the shared `Note` enum,
/// papering over instruments that don't actually play there with a
/// per-instrument "real pitch offset" applied everywhere the number was
/// used. That offset went uncorrected for guitar for roughly a year —
/// nobody had measured the audio directly, so a copy-by-analogy guess
/// (guitar assumed to be transposed the same two octaves as tuba) shipped
/// as fact. A 2026-09 audit (`tool/measure_note_pitch.py`, committed so
/// this doesn't happen silently again) measured every note file's actual
/// fundamental and found: guitar's real pitch is one octave down, not
/// two, and its 24-file set has four files with bad or duplicate content
/// rather than a labeling problem; tuba's two-octaves-down transposition
/// was correct, but one of its files also had bad content. Both
/// instruments' ranges below reflect the largest gap-free stretch that's
/// left after removing those files — see each constructor call's comment
/// for specifics, and the audit's own report for what would need
/// re-recording to close the gaps.
///
/// This also means an instrument's declared range is no longer always two
/// octaves. [semitoneOverlapWith]/[canPairWith] exist for exactly that: a
/// future cross-instrument round (Trello, tier T3 — not implemented yet;
/// today's [PromptGenerator] still always plays both sides of a round on
/// one instrument) can check two instruments actually have enough shared
/// range for the interval it wants, rather than assuming every instrument
/// can reach every other one.
///
/// Drum is deliberately not among the values below (Trello card 45):
/// a real drum isn't chromatically pitched, which makes it a poor vehicle
/// for teaching high vs. low. The character and its art are still used
/// elsewhere (the rhythm games), just not here — see
/// assets/images/characters/instruments/ for the full SongStone-UI-Kit
/// set, which still includes Drum1/Drum2.
enum HighLowInstrument {
  // Bells (2026-09, Trello card TY1KDwiB): wholesale replacement, not a
  // pitch fix. The original 24-file set that lived here through the
  // audit above was real bell acoustics on the *nominal-vs-prime*
  // question, but Cooper's own ear caught a different, more basic
  // problem the pitch-only audit couldn't see: "the tone of them has
  // sounded gross... more similar to the tones we were using before we
  // had instrument sound files than a true bell." Measurement backed
  // this up — six of those files carried almost no energy above 200Hz,
  // a sub-200Hz component dominating instead (one dropped 93% after a
  // high-pass filter, against ~1% for a healthy file) — the acoustic
  // signature of tubular bells / orchestral chimes (heavy, clangy,
  // strong hum partial well below the note), not hand bells. That old
  // set is gone; recoverable from git history if ever needed
  // (`git log -- assets/audio/notes/bells` from this commit).
  //
  // Replaced with InspectorJ's "Hand Bells, Singles" pack (Freesound,
  // CC BY 4.0 — see assets/audio/notes/bells/ATTRIBUTION.md for the
  // required per-sound credit) — a real, small hand-bell set, field-
  // recorded rather than studio-sampled. Measured fresh rather than
  // trusting the pack's own filenames (`low-c`, `cdb`, `d`, ...): those
  // implied a scale two octaves below where the bells actually ring.
  // All 13 of the pack's sounds form a genuinely clean, well-tuned
  // chromatic run from real C6 to C7 (every consecutive step within a
  // few cents of an exact semitone), confirmed by an FFT peak in the
  // ~50ms-1050ms window after each strike — see the ATTRIBUTION file and
  // this commit for the full methodology. The top file ("high C") reads
  // a hard-clipped sample at its exact strike instant (~0.5ms at the
  // int16 rail) — investigated rather than dropped on sight, since a
  // clip that brief turned out to leave the sustained tone completely
  // clean and correctly tuned once measured past it. [84, 96] (C6-C7) is
  // a full, gap-free octave — no sparse-range model needed here.
  //
  // Expect a real hum tone about an octave below the strike note on some
  // files — that's the instrument (a handbell's hum tone sits a genuine
  // octave below the note a listener names it by), not a defect. Unlike
  // guitar's decay drift, though, plain whole-note autocorrelation
  // doesn't measure bells reliably enough for even a documented octave
  // tolerance to fix: a struck bell's many inharmonic partials trade
  // dominance throughout the note in ways that don't land a clean octave
  // off, they land at arbitrary, non-octave amounts. This library is
  // measured (and --verify-chromatic checks it) with a real detection-
  // side fix instead — an FFT peak in that same early window — see
  // tool/measure_note_pitch.py's SPECTRAL_PEAK_INSTRUMENT_DIRS.
  bells(
    'bell',
    'bells',
    84,
    96,
    // Cooper, on device: "the bells art should be like 50% as large" — the
    // handbell art reads visually larger than every other instrument at
    // the same charSize (every instrument's asset is full-bleed with no
    // transparent padding to trim, so there was no per-asset fix; see
    // [displaySizeScale]'s own doc for why this lives here instead).
    displaySizeScale: 0.5,
    // Cooper, on device: "they should float above them" — a handbell hangs
    // from its ring, so it hovers slightly proud of the stump instead of
    // sitting embedded in the surface. A fraction of its own (already
    // halved) size.
    floatFraction: 0.12,
  ),
  cello('cello', 'cello', 60, 83),
  // Flute and violin reach C7 (2026-11-14, card 148): extended from B5 so
  // the bells (C6-C7) have partners in cross-instrument rounds. Same
  // Philharmonia take as C4-B5 (1 s, mezzo-forte; violin F6, A#6, B6 and
  // C7 use the forte take, as no mezzo-forte exists). Stopped at C7, all
  // the bells need: higher flute risks being piercing on a phone.
  flute('flute', 'flute', 60, 96),
  // Guitar (2026-09 audit): real pitch is one octave below its file names
  // (not two, which is what an uncorrected guess — copied from tuba's own
  // offset without measuring guitar independently — had assumed for
  // roughly a year). Likely cause: the source pack's guitar notation is
  // conventionally written an octave above where it sounds. Renamed the
  // 20 files whose content cleanly matched that one-octave shift; deleted
  // four whose content didn't (two had no clear tonal signal at all, two
  // had real but wrong-octave content each duplicating a note guitar
  // already has elsewhere in its 24).
  //
  // Two of those four (F#3, G#3) were restored later the same month:
  // Cooper listened to the removed files against a pitch app and found
  // both were pulled in error — genuinely in the lower octave, just
  // measuring an octave high on first pass because a plucked string's
  // fundamental decays faster than its harmonics and a whole-note read
  // can lock onto the wrong one as the note dies (see
  // tool/measure_note_pitch.py's PLUCKED_INSTRUMENT_DIRS handling, added
  // for exactly this). A3 and A#4 stay gone — A3's take is just mic
  // clicking on and off, A#4's is a pluck that sounds incongruous next to
  // the rest of the library — so guitar's usable range still isn't fully
  // contiguous. [missingMidis] documents those two remaining holes rather
  // than shrinking the declared range down to whatever contiguous run is
  // left, so the restored notes are actually reachable.
  //
  // A3 restored 2026-11-14: a different Philharmonia take (the piano
  // dynamic, labelled A3) that measures a clean A3 with a normal pluck
  // and no click noise — awaiting Cooper's ear, since an A3 was once
  // rejected by ear for clicking. A#4 has no other take.
  guitar('guitar', 'guitar', 48, 71, missingMidis: {70}),
  oboe('oboe', 'oboe', 60, 83),
  piano('piano', 'piano', 60, 83),
  trumpet('trumpet', 'trumpet', 60, 83),
  // Tuba (Trello card 55, confirmed by the 2026-09 audit): real pitch is
  // two octaves below its file names, exactly as originally sourced — the
  // one instrument the uncorrected guess above happened to get right. One
  // file (real C#3) originally measured ambiguously between C#3 and D3
  // and was deleted rather than guessed at — then restored the same
  // month once Cooper judged the ambiguity harmless by ear ("wiggles
  // between C#3 and D3"; the game never names a note out loud, and
  // ConceptTier's narrowest interval, T4's, is 2 semitones — a 1-semitone
  // wobble shrinks that worst case but doesn't reverse which side of a
  // pair reads higher — see tool/measure_note_pitch.py's
  // KNOWN_ACCEPTABLE_DEVIATIONS). That gave tuba a real, fully contiguous
  // C2-B3 for about a day.
  //
  // Restricted again immediately after, for a different reason (Cooper,
  // live on build 45): a T1 round paired real tuba D#2 (78Hz) against
  // A#2 (117Hz) and he couldn't hear them well enough to compare —
  // "it's too low to hear ... previous instruments guitar and something
  // else [were fine]." tool/measure_speaker_audibility.py confirmed it's
  // not a one-off: every tuba note from C2 through G3 carries well under
  // 50% of its energy above a phone speaker's ~200Hz rolloff (mean 23%,
  // several files under 15%), while G#3 through B3 clear 59-68%. The cut
  // sits exactly at that jump, not at a round number — [56, 59] (G#3-B3)
  // keeps only the notes the previous cut hadn't already excluded from
  // "clean" territory.
  //
  // That leaves a 3-semitone span — narrower than every tier's
  // [ConceptTier.minSemitones] except T4's (2), so tuba can't satisfy
  // T1/T2/T3's own same-instrument interval floor within its remaining
  // range. [PromptGenerator] enforces this as a general rule (any
  // instrument whose own span can't reach a tier's minimum is excluded
  // from that tier, not just tuba) rather than special-casing tuba by
  // name — see its own doc comment and
  // prompt_generator_test.dart's invariant test, added specifically so
  // this class of bug (a real device audibly failing a round the code
  // still happily generated) can't reach a live build silently again.
  // Tuba remains legal wherever a *cross-instrument* round (T3+, not
  // implemented yet) finds a partner via [canPairWith] — guitar's
  // [48, 71] still reaches down to cover it.
  tuba('tuba', 'tuba', 56, 59),
  violin('violin', 'violin', 60, 96),

  // LIVE (Cooper, 2026-11-29: "yes push xylophone live"). Was a trial
  // instrument from 2026-11-15, dev profile only, so Cooper could judge its
  // loudness by ear in situ; he approved it. Iowa, rosewood, F4-C8 — its low
  // end measures quieter than the rest (assets/audio/notes/xylophone/
  // PROVENANCE.md). Its notes are short, so the intro plays it as the
  // strike figure ([introStrikes]).
  //
  // 0.6 size (Cooper, on device, 2026-11-20): at full size it was 1.67x the
  // width of its stump. He asked for stumps +25% and the xylophone -25%,
  // which meet at 1.00; the bigger stumps crowd the three-note screens, so
  // this reaches 1.00 on today's stumps instead. If the stumps do grow,
  // this goes to 0.75.
  xylophone('xylophone', 'xylophone', 65, 108, displaySizeScale: 0.6),

  // LIVE (Cooper, 2026-11-29: "let's make electric guitars live"). Was a
  // dev-profile trial from 2026-11-20 so he heard it in a round first; he
  // approved it by ear. Karoryfer's
  // Emilyguitar (CC0), a solid-body electric; Cooper's three-variant
  // sheet (Strat / Les Paul / Tele). A DISTINCT instrument from [guitar]
  // (the acoustic), never a variant of it.
  //
  // ⚠️ SPARSE: sampled every three semitones, E2-D6 (17 real notes), so
  // every other note in the span is missing. Rounds pick only from the
  // notes that exist; nothing is pitch-shifted
  // (assets/audio/notes/electric_guitar/PROVENANCE.md).
  electricGuitar(
    'electric guitar',
    'electric_guitar',
    40,
    86,
    missingMidis: _electricGuitarGaps,
  );

  const HighLowInstrument(
    this.displayName,
    this.sampleInstrument,
    this.lowestSampleMidi,
    this.highestSampleMidi, {
    this.missingMidis = const {},
    this.displaySizeScale = 1.0,
    this.floatFraction = _defaultFloatFraction,
  });

  /// Lowercase singular name for prompt/status copy, e.g. "Which piano
  /// played a higher note?"
  final String displayName;

  /// Directory name under `assets/audio/notes/` holding this instrument's
  /// sample library.
  final String sampleInstrument;

  /// Lowest real MIDI note this instrument's sample library covers, up to
  /// [highestSampleMidi] — see the class doc for how this was measured and
  /// why it isn't always a full two octaves. Usually gap-free across that
  /// whole span; [missingMidis] documents the (currently guitar-only)
  /// exceptions.
  final int lowestSampleMidi;

  /// Highest real MIDI note this instrument's sample library covers.
  final int highestSampleMidi;

  /// Real MIDI notes within [lowestSampleMidi]..[highestSampleMidi] that
  /// have no sample despite sitting inside that span — a hole, not a
  /// boundary. Every other instrument declares its range gap-free and
  /// leaves this empty; guitar has two (see its constructor call's
  /// comment) that would otherwise force shrinking the declared range down
  /// to whatever contiguous run excludes them, making its two restored
  /// 2026-09 notes undeclared and unreachable.
  final Set<int> missingMidis;

  /// Multiplier on the screen's shared per-slot instrument size (Trello,
  /// Cooper on device: "the bells art should be like 50% as large"). Every
  /// instrument used to render at the exact same size regardless of
  /// identity — a shared default with no per-instrument override — which
  /// is exactly what let one oversized asset go unnoticed until someone
  /// looked at it next to another instrument. Defaults to 1.0 (the
  /// original shared size) for everyone except [bells]; scaling lives here
  /// rather than by editing the asset so the screen's own depth-position
  /// and playing-instrument-grows scaling (both applied as multiplicative
  /// transforms on top of the base size) keep working unchanged — this is
  /// the base they multiply, not a replacement for them.
  final double displaySizeScale;

  /// How far the instrument hovers above its stump's surface, as a fraction
  /// of its own rendered size. A small default for everything (2026-09-28,
  /// Cooper, on device: "all the instruments sit too low on their stumps —
  /// they read as embedded in the wood rather than standing on it," the
  /// same note the bells got earlier) — enough that every instrument reads
  /// as *standing on* the stump rather than sunk into it, without a visible
  /// stand prop, which would need new art that doesn't exist yet.
  /// [bells] hang and float further, since they hang from a ring rather
  /// than standing at all. Applied where the instrument is placed, not by
  /// editing the asset, so the depth and playing-grows scaling still
  /// multiply on top of it.
  static const double _defaultFloatFraction = 0.06;
  final double floatFraction;

  /// The median length its notes really sound, measured 2026-11-20 by
  /// tool/measure_note_decay.py (onset to the last 10 ms within 20 dB of the
  /// peak). One figure per instrument, so every note of it is treated alike
  /// and a same-instrument round never plays one side three times and the
  /// other once. Re-run the tool when a library changes.
  static const Map<HighLowInstrument, Duration> measuredDecay = {
    HighLowInstrument.bells: Duration(milliseconds: 590),
    HighLowInstrument.cello: Duration(milliseconds: 870),
    HighLowInstrument.flute: Duration(milliseconds: 940),
    HighLowInstrument.guitar: Duration(milliseconds: 1490),
    HighLowInstrument.oboe: Duration(milliseconds: 1405),
    HighLowInstrument.piano: Duration(milliseconds: 705),
    HighLowInstrument.trumpet: Duration(milliseconds: 1390),
    HighLowInstrument.tuba: Duration(milliseconds: 860),
    HighLowInstrument.violin: Duration(milliseconds: 720),
    HighLowInstrument.xylophone: Duration(milliseconds: 110),
    HighLowInstrument.electricGuitar: Duration(milliseconds: 1580),
  };

  /// How many times a round's introduction plays this instrument's note: the
  /// short-sound rule ([StrikeFigure.strikesFor]) on its measured length.
  int get introStrikes => StrikeFigure.strikesFor(measuredDecay[this]);

  /// Every real MIDI note this instrument actually has a sample for,
  /// ascending — [lowestSampleMidi]..[highestSampleMidi] with
  /// [missingMidis] filtered out. Use this instead of iterating the raw
  /// range whenever "which notes can this instrument actually play"
  /// matters (see [PromptGenerator]).
  List<int> get availableMidis => [
    for (var midi = lowestSampleMidi; midi <= highestSampleMidi; midi++)
      if (!missingMidis.contains(midi)) midi,
  ];

  /// The three ways this instrument LOOKS, left to right on Cooper's
  /// three-variant sheet (2026-11-20; [instrumentSheets]).
  ///
  /// WHY several: a ONE-instrument, THREE-note tier (High vs Low's T5/T6)
  /// put three identical sprites on three platforms, and a child could not
  /// tell which they had tapped. Same timbre is the point of the tier; same
  /// appearance was a defect. Looks are appearance ONLY — they never touch
  /// the sound, and never which tiers an instrument is eligible for.
  List<InstrumentLook> get looks => [
    for (var i = 0; i < 3; i++) instrumentSheets[name]!.look(i),
  ];

  /// Which of the three variants a round with [count] positions of one
  /// instrument uses, BY INDEX (Cooper, 2026-11-20: "only use the centered
  /// instrument on the 3 sets, and the outer 2 instruments for the 2
  /// sets"). The centre variant (1) NEVER appears in a two-instrument
  /// round. It is the centre by POSITION, not by colour: Cooper called the
  /// centres "the blue instruments", and on half the sheets they are not
  /// blue.
  static List<int> variantsFor(int count) =>
      count >= 3 ? const [0, 1, 2] : const [0, 2];

  /// Whether this is a trial instrument — playable only on the dev profile,
  /// behind the dev gate. See [inPlay].
  ///
  /// ⚠️ NONE NOW: the electric guitar and the xylophone both went live on
  /// 2026-11-29, so [trialsEnabled] and the dev gate's trial switch control
  /// nothing. Kept, not removed, until Cooper decides whether the next
  /// trial instrument will need them.
  bool get isTrial => false;

  /// Whether trial instruments join the rounds. Set at the start of a set:
  /// true ONLY on the dev profile with the dev gate's trial switch on, so a
  /// child never meets one.
  static bool trialsEnabled = false;

  /// The instruments rounds may draw from: every one, less the trials
  /// unless [trialsEnabled].
  static List<HighLowInstrument> get inPlay => [
    for (final i in values)
      if (!i.isTrial || trialsEnabled) i,
  ];

  /// Looks for [count] positions of this instrument in one round, left to
  /// right: the outer pair for two (or one), all three for three — see
  /// [variantsFor].
  List<InstrumentLook> looksFor(int count) {
    final all = looks;
    final order = variantsFor(count);
    return [for (var i = 0; i < count; i++) all[order[i % order.length]]];
  }

  /// Whether [count] positions of this instrument can all look different.
  bool hasDistinctLooksFor(int count) => count <= 3;

  /// Each position's look in a round whose positions play [instruments]
  /// (left to right): every instrument's positions take its [looksFor]
  /// that many, in order — so one instrument on three platforms wears
  /// three looks where it has them, and two instruments keep theirs apart.
  static List<InstrumentLook> looksForRound(
    List<HighLowInstrument> instruments,
  ) {
    final counts = <HighLowInstrument, int>{};
    for (final i in instruments) {
      counts[i] = (counts[i] ?? 0) + 1;
    }
    final looks = {
      for (final e in counts.entries) e.key: e.key.looksFor(e.value),
    };
    final used = <HighLowInstrument, int>{};
    return [
      for (final i in instruments)
        looks[i]![used.update(i, (n) => n + 1, ifAbsent: () => 0)],
    ];
  }

  /// Asset path for the sample that sounds at real MIDI [midi]. The file's
  /// name is that real pitch directly — no separate logical slot to
  /// translate through. [midi] must be one of [availableMidis].
  String assetPathForMidi(int midi) {
    assert(
      midi >= lowestSampleMidi &&
          midi <= highestSampleMidi &&
          !missingMidis.contains(midi),
      '$name has no sample at MIDI $midi '
      '(range is $lowestSampleMidi-$highestSampleMidi, '
      'missing: $missingMidis)',
    );
    return 'assets/audio/notes/$sampleInstrument/${_sampleFilenameForMidi(midi)}.mp3';
  }

  /// Every asset path this instrument actually has, for preloading.
  List<String> get allAssetPaths => [
    for (final midi in availableMidis) assetPathForMidi(midi),
  ];

  /// Whether this instrument's own available notes span at least
  /// [minSemitones] — the room a same-instrument round needs to place
  /// two real notes that far apart. Not every instrument has enough:
  /// tuba's post-2026-09 speaker-audibility cut (Trello — a real device
  /// couldn't reproduce its lowest range clearly enough to compare) left
  /// it only 3 semitones wide, narrower than every [ConceptTier]'s
  /// [ConceptTier.minSemitones] except T4's own 2. [PromptGenerator]
  /// uses this to exclude an instrument from a tier's round pool
  /// entirely rather than silently generating a narrower-than-requested
  /// interval — the bug that let a real round pair two tuba notes a
  /// child (and the device) couldn't tell apart. General on purpose, not
  /// tuba-specific: whatever instrument next ends up with a narrow
  /// range, this catches it the same way.
  bool hasRangeFor(int minSemitones) =>
      availableMidis.last - availableMidis.first >= minSemitones;

  /// Semitones [lowestSampleMidi]..[highestSampleMidi] overlaps with
  /// [other]'s own range. Zero or negative means no usable overlap at
  /// all — e.g. tuba (G#3-B3) and flute (C4-B5) don't share any range. This
  /// checks the coarse [lowestSampleMidi]/[highestSampleMidi] span, not
  /// [availableMidis] — fine for now since it's unused in production and
  /// guitar's two holes are single semitones, not enough to matter for a
  /// range-overlap estimate.
  int semitoneOverlapWith(HighLowInstrument other) {
    final overlapLow = math.max(lowestSampleMidi, other.lowestSampleMidi);
    final overlapHigh = math.min(highestSampleMidi, other.highestSampleMidi);
    return overlapHigh - overlapLow;
  }

  /// Whether this instrument and [other] can be paired for a cross-
  /// instrument round needing at least [minSemitones] of interval room —
  /// typically a [ConceptTier]'s `minSemitones`. True exactly when their
  /// ranges overlap by that much, which is also exactly enough for a round
  /// generator to place either instrument as the higher note (pick any
  /// note at the bottom of the overlap for one side and [minSemitones]
  /// above it, within the overlap, for the other — swap which instrument
  /// gets which to flip who's higher). Tuba vs. flute is never pairable
  /// (no overlap at all); tuba vs. guitar overlaps by 3 semitones (tuba's
  /// own [56, 59] sits entirely within guitar's [48, 71]) — enough for
  /// T4's 2-semitone floor but not T1-T3's 4+, so which tiers can pair
  /// them depends on which tier's asking, same as any other pair.
  /// Deliberately not modeled as register "families" —
  /// register is a property of the measured samples, not a fixed trait of
  /// the instrument, and cello/piano/guitar all span whatever boundary a
  /// family list would try to draw.
  bool canPairWith(HighLowInstrument other, {required int minSemitones}) =>
      semitoneOverlapWith(other) >= minSemitones;
}

/// The electric guitar's MISSING notes: every note from E2 (40) to D6 (86)
/// except the 17 Karoryfer sampled.
const _electricGuitarGaps = {
  41, 43, 44, 46, 47, 49, 50, 52, 53, 55, 56, 58, 59, 61, 62, 64, 65, //
  67, 68, 70, 71, 73, 74, 76, 77, 79, 80, 82, 83, 85,
};

const _sampleNoteNames = [
  'c',
  'c_sharp',
  'd',
  'd_sharp',
  'e',
  'f',
  'f_sharp',
  'g',
  'g_sharp',
  'a',
  'a_sharp',
  'b',
];

String _sampleFilenameForMidi(int midi) {
  final name = _sampleNoteNames[midi % 12];
  final octave = midi ~/ 12 - 1;
  // Sharps carry an underscore before the octave digit too (c_sharp_4),
  // naturals don't (c4) — matches the existing asset naming convention.
  return name.contains('_sharp') ? '${name}_$octave' : '$name$octave';
}

/// One of Cooper's three-variant instrument sheets (2026-11-20): where
/// each variant is, from tool/measure_sheet_slices.py ([instrumentSheets]).
///
/// [cuts] are the manifest's column boundaries
/// (assets/images/characters/instruments/SLICE_POINTS.json) — NEVER equal
/// thirds, which cut through the art on most sheets. [boxes] are each
/// variant's own tight box (alpha > 8) inside its column, as (left, top,
/// width, height): drawn from that box, a narrow instrument fills its slot
/// and its feet are the box's bottom.
class InstrumentSheet {
  final String asset;
  final int width, height;
  final List<int> cuts;
  final List<(int, int, int, int)> boxes;

  const InstrumentSheet(
    this.asset, {
    required this.width,
    required this.height,
    required this.cuts,
    required this.boxes,
  });

  /// Variant [index] (0 left, 1 centre, 2 right).
  InstrumentLook look(int index) {
    final (left, top, w, h) = boxes[index];
    return InstrumentLook(
      asset,
      LookRegion(
        sheetWidth: width.toDouble(),
        sheetHeight: height.toDouble(),
        left: left.toDouble(),
        top: top.toDouble(),
        width: w.toDouble(),
        height: h.toDouble(),
      ),
    );
  }
}

/// One way an instrument looks: a whole image file, or a [region] of a
/// sheet. Pure Dart (no dart:ui) — the curriculum generator reaches this
/// file through the Loud or Quiet ladder.
class InstrumentLook {
  final String asset;
  final LookRegion? region;
  const InstrumentLook(this.asset, [this.region]);

  @override
  bool operator ==(Object other) =>
      other is InstrumentLook && other.asset == asset && other.region == region;

  @override
  int get hashCode => Object.hash(asset, region);

  @override
  String toString() => region == null ? asset : '$asset@${region!.left}';

  /// How much of its square box this look's art fills, top to bottom: a
  /// region STANDS ON THE BOTTOM of its box at its own aspect
  /// (`InstrumentLookImage`), so a wide one (the xylophone, 849x606) is
  /// shorter than the box. 1 for a whole file, which fills it.
  double get heightFraction {
    final r = region;
    if (r == null || r.height >= r.width) return 1;
    return r.height / r.width;
  }
}

/// A look's box in its sheet, in pixels, and the sheet's size.
class LookRegion {
  final double sheetWidth, sheetHeight, left, top, width, height;
  const LookRegion({
    required this.sheetWidth,
    required this.sheetHeight,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  @override
  bool operator ==(Object other) =>
      other is LookRegion &&
      other.sheetWidth == sheetWidth &&
      other.sheetHeight == sheetHeight &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode =>
      Object.hash(sheetWidth, sheetHeight, left, top, width, height);
}
