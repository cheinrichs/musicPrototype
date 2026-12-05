import 'package:flutter/material.dart';

import '../games/high_low/widgets/instrument_look_image.dart';
import '../ui/components/circle_icon_button.dart';
import '../ui/components/drifting_notes.dart';
import '../ui/components/glow_wiggle_character.dart';
import '../ui/theme/theme.dart';
import 'concert_state.dart';
import 'song_catalogue.dart';
import 'stem_engine.dart';

/// Concert Grove (Trello card 237): a song's instruments on the stage,
/// each tapped in or out of the performance while the song plays on.
/// Laid out after Cooper's concept art (docs/product/art/
/// concert_grove_concept.png) over his background, ConcertGrove.png.
class ConcertGroveScreen extends StatefulWidget {
  const ConcertGroveScreen({
    super.key,
    required this.songs,
    required this.initial,
    this.engineFactory,
  });

  /// The songs the title bar's arrows move between: open, with stems.
  final List<Song> songs;
  final Song initial;

  /// Tests pass a fake; the app plays through SoLoud.
  final StemEngine Function()? engineFactory;

  @override
  State<ConcertGroveScreen> createState() => _ConcertGroveScreenState();
}

/// Where things stand on the background, in its own pixels (1850 × 850):
/// the bottom centre of each instrument. Picked against ConcertGrove.png:
/// stage left, the centre rock, stage right, the right rock, and the stage
/// front for a fifth part.
const Size _artSize = Size(1850, 850);
const List<Offset> _spots = [
  Offset(560, 575), // stage left
  Offset(865, 420), // the centre rock
  Offset(1110, 560), // stage right
  Offset(1380, 495), // the right rock
  Offset(820, 660), // stage front
];

/// Which spots a song with n parts uses, left to right.
List<int> spotsFor(int parts) => switch (parts) {
  1 => const [1],
  2 => const [0, 3],
  3 => const [0, 1, 3],
  4 => const [0, 1, 2, 3],
  _ => const [0, 1, 4, 2, 3],
};

class _ConcertGroveScreenState extends State<ConcertGroveScreen> {
  late Song _song = widget.initial;
  late ConcertState _concert = _newConcert(_song);

  ConcertState _newConcert(Song song) {
    final c = ConcertState(song, engine: widget.engineFactory?.call());
    c.load();
    return c;
  }

  void _changeSong(int step) {
    final i = widget.songs.indexWhere((s) => s.id == _song.id);
    final next = widget.songs[(i + step) % widget.songs.length];
    final old = _concert;
    setState(() {
      _song = next;
      _concert = _newConcert(next);
    });
    old.dispose();
  }

  @override
  void dispose() {
    _concert.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _concert,
      builder: (context, _) => LayoutBuilder(
        builder: (context, c) {
          final screen = c.biggest;
          // The background is cover-fitted; this maps its pixels to the
          // screen's so the instruments stay on their rocks at any shape.
          final scale = [
            screen.width / _artSize.width,
            screen.height / _artSize.height,
          ].reduce((a, b) => a > b ? a : b);
          final dx = (screen.width - _artSize.width * scale) / 2;
          final dy = (screen.height - _artSize.height * scale) / 2;
          Offset at(Offset art) =>
              Offset(dx + art.dx * scale, dy + art.dy * scale);
          final instrumentH = (screen.height * 0.34).clamp(80.0, 300.0);
          final spots = spotsFor(_song.parts.length);
          return Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/images/backgrounds/ConcertGrove.png',
                fit: BoxFit.cover,
              ),
              // Piper conducts from the left rock; Clef listens from the
              // branch. Decoration only.
              _anchored(
                at(const Offset(215, 560)),
                IgnorePointer(
                  child: Image.asset(
                    'assets/images/characters/Piper_1.png',
                    height: instrumentH * 1.1,
                  ),
                ),
              ),
              _anchored(
                at(const Offset(1650, 345)),
                IgnorePointer(
                  child: Image.asset(
                    'assets/images/characters/Clef.png',
                    height: instrumentH * 0.75,
                  ),
                ),
              ),
              for (var i = 0; i < _song.parts.length; i++)
                _anchored(
                  at(_spots[spots[i]]),
                  _StageInstrument(
                    key: Key('stage-${_song.parts[i].stem}'),
                    part: _song.parts[i],
                    height: instrumentH,
                    on: _concert.isOn(i),
                    sounding: _concert.playing && _concert.isOn(i),
                    bobDelay: Duration(milliseconds: i * 300),
                    onTap: () => _concert.toggle(i),
                  ),
                ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Column(
                    children: [_topBar(), const Spacer(), _bottomBar()],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Places [child] with its bottom centre on [point].
  Widget _anchored(Offset point, Widget child) => Positioned(
    left: point.dx,
    top: point.dy,
    child: FractionalTranslation(
      translation: const Offset(-0.5, -1),
      child: child,
    ),
  );

  Widget _topBar() {
    final many = widget.songs.length > 1;
    return Row(
      children: [
        CircleIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          onTap: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: AppSpacing.sm),
        _plate(
          Text(
            'Concert Grove',
            style: AppTypography.heading3.copyWith(color: AppColors.forest),
          ),
        ),
        Expanded(
          child: Center(
            child: _plate(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (many)
                    IconButton(
                      key: const Key('prev-song'),
                      icon: const Icon(Icons.arrow_left_rounded, size: 36),
                      color: AppColors.goldDeep,
                      onPressed: () => _changeSong(-1),
                    ),
                  Flexible(
                    child: Text(
                      '♪ ${_song.title} ♪',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.heading3.copyWith(
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  if (many)
                    IconButton(
                      key: const Key('next-song'),
                      icon: const Icon(Icons.arrow_right_rounded, size: 36),
                      color: AppColors.goldDeep,
                      onPressed: () => _changeSong(1),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _bottomBar() {
    final c = _concert;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: _plate(
          Row(
            children: [
              CircleIconButton(
                key: const Key('restart'),
                icon: Icons.replay_rounded,
                tooltip: 'From the start',
                onTap: c.loaded ? c.restart : null,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: c.progress,
                    minHeight: 12,
                    backgroundColor: AppColors.ivoryDeep,
                    color: AppColors.sage,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Text(
                '${_clock(c.position)} / ${_clock(c.length)}',
                style: AppTypography.bodyMedium.copyWith(color: AppColors.ink),
              ),
              const SizedBox(width: AppSpacing.md),
              Semantics(
                button: true,
                label: c.playing ? 'Pause' : 'Play',
                child: GestureDetector(
                  key: const Key('play-pause'),
                  onTap: c.loaded ? c.playPause : null,
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.forest,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.shadow,
                          blurRadius: 8,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      c.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: AppColors.ivory,
                      size: 40,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _plate(Widget child) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.xs,
    ),
    decoration: BoxDecoration(
      color: AppColors.ivory.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(40),
      border: Border.all(color: AppColors.cardEdge, width: 1.5),
    ),
    child: child,
  );

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

/// One instrument on the stage. On: bright, and glowing with notes while
/// the song plays. Off: dimmed and grey. Its pill shows which, with an
/// icon, not a word (the Playground shows no labels, Cooper 2026-12-04).
class _StageInstrument extends StatelessWidget {
  const _StageInstrument({
    super.key,
    required this.part,
    required this.height,
    required this.on,
    required this.sounding,
    required this.bobDelay,
    required this.onTap,
  });

  final SongPart part;
  final double height;
  final bool on;
  final bool sounding;
  final Duration bobDelay;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = height * part.instrument.displaySizeScale;
    return Semantics(
      button: true,
      toggled: on,
      label: part.instrument.displayName,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                AnimatedOpacity(
                  duration: AppAnimations.fast,
                  opacity: on ? 1 : 0.5,
                  child: ColorFiltered(
                    colorFilter: on
                        ? const ColorFilter.mode(
                            Color(0x00000000),
                            BlendMode.dst,
                          )
                        : const ColorFilter.matrix(_greyscale),
                    child: GlowWiggleCharacter(
                      size: size,
                      isActive: sounding,
                      bobDelay: bobDelay,
                      wiggleWhenIdle: false,
                      child: SizedBox.square(
                        dimension: size,
                        child: InstrumentLookImage(part.instrument.looks[1]),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: -size * 0.15,
                  child: DriftingNotes(size: size, active: sounding),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            AnimatedContainer(
              duration: AppAnimations.fast,
              width: 52,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.ivory,
                borderRadius: BorderRadius.circular(17),
                border: Border.all(
                  color: on ? AppColors.gold : AppColors.warmGray,
                  width: 2,
                ),
              ),
              child: Icon(
                on ? Icons.music_note_rounded : Icons.music_off_rounded,
                color: on ? AppColors.forest : AppColors.warmGray,
                size: 22,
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
