import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../journey/journey_state.dart';
import '../ui/components/circle_icon_button.dart';
import '../ui/screens/instrument_garden_screen.dart';
import '../ui/theme/theme.dart';
import 'concert_grove_screen.dart';
import 'song_catalogue.dart';

/// The Sound Playground's landing screen (Trello card 237): the Instrument
/// Garden on the left, then Concert Grove's songs, scrolling sideways.
/// Free play: nothing here is scored or recorded.
class PlaygroundScreen extends StatelessWidget {
  const PlaygroundScreen({super.key});

  /// Journey 'song' rewards open songs (Cooper, 2026-12-05: from stone
  /// presents as well as milestones).
  static const String songRewardType = 'song';

  @override
  Widget build(BuildContext context) {
    final journey = context.watch<JourneyState?>();
    final open = openSongs(journey?.countOf(songRewardType) ?? 0);
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset('assets/images/backgrounds/Meadow.png', fit: BoxFit.cover),
        SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  0,
                ),
                child: Row(
                  children: [
                    const BackHomeButton(),
                    const SizedBox(width: AppSpacing.md),
                    _Plaque('Sound Playground'),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) => _Shelf(
                    height: c.maxHeight,
                    width: c.maxWidth,
                    open: open,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({required this.height, required this.width, required this.open});

  final double height;
  final double width;
  final Set<String> open;

  @override
  Widget build(BuildContext context) {
    const gap = AppSpacing.md;
    // Heading, a gap under it, and two rows each with a gap below.
    final tileH = ((height - AppSpacing.lg * 2 - 40 - gap * 3) / 2).clamp(
      40.0,
      220.0,
    );
    final tileW = tileH * 1.25;
    final gardenW = (width / 3).clamp(tileW, 420.0);
    // Two rows of song tiles, filled column by column.
    final columns = <List<Song>>[];
    for (var i = 0; i < songCatalogue.length; i += 2) {
      columns.add(
        songCatalogue.sublist(i, (i + 2).clamp(0, songCatalogue.length)),
      );
    }
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        SizedBox(
          width: gardenW,
          child: _Tile(
            key: const Key('garden-tile'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: InstrumentGardenScreen()),
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  'assets/images/backgrounds/Meadow.png',
                  fit: BoxFit.cover,
                ),
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.sm),
                    child: _Plaque('Instrument Garden'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xl),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 40, child: _Plaque('Concert Grove')),
            const SizedBox(height: gap),
            Expanded(
              child: Row(
                children: [
                  for (final col in columns)
                    Padding(
                      padding: const EdgeInsets.only(right: gap),
                      child: Column(
                        children: [
                          for (final s in col)
                            Padding(
                              padding: const EdgeInsets.only(bottom: gap),
                              child: SizedBox(
                                width: tileW,
                                height: tileH,
                                child: _SongTile(
                                  song: s,
                                  open: open.contains(s.id),
                                  playable: open
                                      .where((id) => songById(id).stemsReady)
                                      .toList(),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SongTile extends StatelessWidget {
  const _SongTile({
    required this.song,
    required this.open,
    required this.playable,
  });

  final Song song;
  final bool open;

  /// The songs Concert Grove can move between with its arrows.
  final List<String> playable;

  @override
  Widget build(BuildContext context) {
    // Locked: subdued with a gold padlock (card 237), and the tile does
    // not say which song it is beyond its title (STANDING_RULES: locked
    // content never reveals what it is, so no instruments are shown).
    // Open but not yet recorded: subdued, no padlock, and it does not open.
    final canOpen = open && song.stemsReady;
    return Semantics(
      button: canOpen,
      label: open ? song.title : 'Locked song',
      child: _Tile(
        key: Key('song-tile-${song.id}'),
        onTap: canOpen
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: ConcertGroveScreen(
                      songs: [for (final id in playable) songById(id)],
                      initial: song,
                    ),
                  ),
                ),
              )
            : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: canOpen ? 1 : 0.45,
              child: ColorFiltered(
                colorFilter: canOpen
                    ? const ColorFilter.mode(Color(0x00000000), BlendMode.dst)
                    : const ColorFilter.matrix(_greyscale),
                child: Image.asset(
                  'assets/images/backgrounds/ConcertGrove.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Text(
                  open ? song.title : '',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.ivory,
                    fontWeight: FontWeight.w700,
                    shadows: const [
                      Shadow(color: Color(0xCC000000), blurRadius: 4),
                    ],
                  ),
                ),
              ),
            ),
            if (!open)
              const Center(
                child: Icon(
                  Icons.lock_rounded,
                  color: AppColors.gold,
                  size: 44,
                  shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static const List<double> _greyscale = [
    0.33, 0.33, 0.33, 0, 0, //
    0.33, 0.33, 0.33, 0, 0, //
    0.33, 0.33, 0.33, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
}

/// A rounded card the whole of which takes the tap (card 237).
class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.ivory, width: 3),
          boxShadow: const [
            BoxShadow(
              color: AppColors.shadow,
              blurRadius: 8,
              offset: Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// A parchment plaque for a heading over painted art.
class _Plaque extends StatelessWidget {
  const _Plaque(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.ivory.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardEdge, width: 1.5),
      ),
      child: Text(
        text,
        style: AppTypography.heading3.copyWith(color: AppColors.forest),
      ),
    );
  }
}
