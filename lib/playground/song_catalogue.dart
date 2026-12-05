import '../games/high_low/models/high_low_instrument.dart';

/// One instrument's part in a [Song]: who plays it, and its stem.
class SongPart {
  final HighLowInstrument instrument;

  /// The stem's file name in the song's folder, without '.wav'.
  final String stem;

  const SongPart(this.instrument, this.stem);
}

/// A Concert Grove song (Trello card 237).
///
/// Every part of a song is a separate stem, all the same length and all
/// starting at the same instant, so they play together in step and any
/// one can be faded out and back in without losing its place.
class Song {
  final String id;
  final String title;
  final List<SongPart> parts;

  /// Open from the start, so Concert Grove is never empty (card 237).
  final bool openByDefault;

  /// Whether its stems exist yet. A song without them still has a tile,
  /// and says so by not opening: assets are by id, and an unrecorded one
  /// is simply absent (STANDING_RULES).
  final bool stemsReady;

  const Song({
    required this.id,
    required this.title,
    required this.parts,
    this.openByDefault = false,
    this.stemsReady = false,
  });

  String stemAsset(SongPart part) => 'assets/audio/songs/$id/${part.stem}.wav';
}

/// The catalogue, in unlock order: the open ones first, then the rest in
/// the order Journey song rewards open them (card 237's illustrative list,
/// arrangements not final).
///
/// ⚠️ Twinkle's stems are a PLACEHOLDER rendered from the app's own note
/// samples (tool/render_placeholder_song.py) until Cooper's Logic Pro
/// stems exist. Drop his files in with the same names and they replace it.
const List<Song> songCatalogue = [
  Song(
    id: 'twinkle',
    title: 'Twinkle, Twinkle, Little Star',
    parts: [
      SongPart(HighLowInstrument.piano, 'piano'),
      SongPart(HighLowInstrument.flute, 'flute'),
      SongPart(HighLowInstrument.bells, 'bells'),
    ],
    openByDefault: true,
    stemsReady: true,
  ),
  Song(
    id: 'mary',
    title: 'Mary Had a Little Lamb',
    parts: [
      SongPart(HighLowInstrument.violin, 'violin'),
      SongPart(HighLowInstrument.guitar, 'guitar'),
      SongPart(HighLowInstrument.flute, 'flute'),
    ],
    openByDefault: true,
  ),
  Song(
    id: 'ode_to_joy',
    title: 'Ode to Joy',
    parts: [
      SongPart(HighLowInstrument.trumpet, 'trumpet'),
      SongPart(HighLowInstrument.cello, 'cello'),
      SongPart(HighLowInstrument.violin, 'violin'),
      SongPart(HighLowInstrument.piano, 'piano'),
    ],
  ),
  Song(
    id: 'frere_jacques',
    title: 'Frère Jacques',
    parts: [
      SongPart(HighLowInstrument.flute, 'flute'),
      SongPart(HighLowInstrument.oboe, 'oboe'),
      SongPart(HighLowInstrument.bells, 'bells'),
      SongPart(HighLowInstrument.cello, 'cello'),
    ],
  ),
  Song(
    id: 'entertainer',
    title: 'The Entertainer',
    parts: [
      SongPart(HighLowInstrument.piano, 'piano'),
      SongPart(HighLowInstrument.tuba, 'tuba'),
      SongPart(HighLowInstrument.trumpet, 'trumpet'),
    ],
  ),
  Song(
    id: 'songstone_theme',
    title: 'The SongStone Theme',
    parts: [
      SongPart(HighLowInstrument.violin, 'violin'),
      SongPart(HighLowInstrument.cello, 'cello'),
      SongPart(HighLowInstrument.flute, 'flute'),
      SongPart(HighLowInstrument.trumpet, 'trumpet'),
      SongPart(HighLowInstrument.piano, 'piano'),
    ],
  ),
];

/// Which songs a child has open: the open-by-default ones, plus one more
/// in catalogue order for every 'song' reward they have earned on the
/// Journey — from a stone's present or a milestone chest alike (Cooper,
/// 2026-12-05).
Set<String> openSongs(int songRewardsEarned) {
  final open = <String>{};
  var extra = songRewardsEarned;
  for (final s in songCatalogue) {
    if (s.openByDefault) {
      open.add(s.id);
    } else if (extra > 0) {
      open.add(s.id);
      extra--;
    }
  }
  return open;
}

Song songById(String id) => songCatalogue.firstWhere((s) => s.id == id);
