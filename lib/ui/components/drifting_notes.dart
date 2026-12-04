import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/theme.dart';

/// Two small music notes that drift up and fade while a character's note
/// is sounding — shared between the High/Low game and the Sound Playground
/// (Trello card 96) so tapping/playing an instrument reads the same way
/// everywhere. Deliberately understated: this is a listening game for young
/// children, so the motion must read as a light echo of the sound, not
/// compete with it for attention.
///
/// [glyphShare] and [glow] let a screen whose notes must carry more — the
/// Grove's, where the notes are the only sign of which grove is singing
/// (Cooper, 2026-12-04: "bigger and brighter") — turn them up without
/// changing them anywhere else.
class DriftingNotes extends StatelessWidget {
  final double size;
  final bool active;

  /// A note's height, as a share of [size].
  final double glyphShare;

  /// A vivid, glowing note, instead of the plain gold one.
  final bool glow;

  const DriftingNotes({
    super.key,
    required this.size,
    required this.active,
    this.glyphShare = 0.2,
    this.glow = false,
  });

  /// The lit note: a vivid gold, a white glow round it, and a faint warm
  /// rim so it still reads against the Grove's pale birches and sky.
  static const glowColour = Color(0xFFFFC21F);
  static const _halo = [
    Shadow(color: Color(0x994A3524), blurRadius: 3),
    Shadow(color: Color(0xE6FFFFFF), blurRadius: 10),
    Shadow(color: Color(0xFFFFE27A), blurRadius: 20),
  ];

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: active ? 1 : 0,
        duration: AppAnimations.fast,
        child: SizedBox(
          width: size,
          height: size * 0.6,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              _note(left: size * 0.12, delay: Duration.zero, dx: -size * 0.12),
              _note(
                left: size * 0.58,
                delay: const Duration(milliseconds: 400),
                dx: size * 0.12,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _note({
    required double left,
    required Duration delay,
    required double dx,
  }) {
    return Positioned(
      left: left,
      bottom: 0,
      child:
          Text(
                '♪',
                style: TextStyle(
                  fontSize: size * glyphShare,
                  color: glow ? glowColour : AppColors.gold,
                  shadows: glow ? _halo : null,
                ),
              )
              .animate(onPlay: (c) => c.repeat())
              .fadeIn(delay: delay, duration: const Duration(milliseconds: 250))
              .moveY(
                begin: 0,
                end: -size * 0.5,
                delay: delay,
                duration: const Duration(milliseconds: 1100),
                curve: Curves.easeOut,
              )
              .moveX(
                begin: 0,
                end: dx,
                delay: delay,
                duration: const Duration(milliseconds: 1100),
                curve: Curves.easeOut,
              )
              .fadeOut(
                delay: delay + const Duration(milliseconds: 700),
                duration: const Duration(milliseconds: 400),
              ),
    );
  }
}
