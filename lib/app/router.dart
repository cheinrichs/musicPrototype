import 'package:go_router/go_router.dart';
import 'rail_shell.dart';
import '../ui/screens/credits_screen.dart';
import '../ui/screens/songstone_home_screen.dart';
import '../games/high_low/screens/high_low_screen.dart';
import '../games/loud_quiet/screens/loud_quiet_screen.dart';
import '../games/scale_direction/screens/scale_direction_screen.dart';
import '../games/match_note/screens/match_note_screen.dart';
import '../games/interval_id/screens/interval_screen.dart';
import '../games/chord_id/screens/chord_screen.dart';
import '../games/bright_dark/screens/bright_dark_screen.dart';
import '../games/matching_grove/screens/grove_screen.dart';
import '../games/timbre_id/screens/timbre_screen.dart';
import '../games/rhythm_id/screens/rhythm_screen.dart';
import '../games/pitch_name/screens/pitch_name_screen.dart';
import '../rewards/screens/reward_screen.dart';
import '../ui/screens/skill_profile_screen.dart';

/// App routes configuration
class AppRoutes {
  /// The SongStone logo page: choose your player. The first screen.
  static const String profilePicker = '/profile';

  /// The old landing page's address — the same screen now.
  static const String landing = profilePicker;
  static const String home = '/';
  static const String highLow = '/high-low';
  static const String loudQuiet = '/loud-quiet';
  static const String scaleDirection = '/scale-direction';
  static const String matchNote = '/match-note';
  static const String intervalId = '/interval-id';
  static const String chordId = '/chord-id';

  /// Same or Different: the Matching Grove, rebuilt on the agency ladder
  /// (2026-12-01). One game, named for the skill; the grove is its place.
  static const String sameDifferent = '/same-different';
  static const String brightDark = '/bright-dark';
  static const String timbreId = '/timbre-id';
  static const String rhythmId = '/rhythm-id';
  static const String pitchName = '/pitch-name';
  static const String reward = '/reward';
  static const String skillProfile = '/skill-profile';
  static const String credits = '/credits';
  static const String journey = '/journey';
}

/// Create the app router
final GoRouter appRouter = GoRouter(
  // Choose your player at launch (card 170): the SongStone logo page is
  // the picker, and picking goes HOME — the Journey.
  initialLocation: AppRoutes.profilePicker,
  routes: [
    GoRoute(
      path: AppRoutes.profilePicker,
      builder: (context, state) => const SongStoneHomeScreen(),
    ),
    GoRoute(
      path: AppRoutes.home,
      builder: (context, state) {
        // The rail is the top level now (Cooper's composite). The old tab
        // indices still arrive from the landing screen and from games
        // leaving: 0 Games, 1 the path (now the Journey), 2 Playground.
        final extra = state.extra as Map<String, dynamic>?;
        return RailShell(
          initial: switch (extra?['initialTab'] as int? ?? 0) {
            1 => RailDestination.journey,
            2 => RailDestination.playground,
            _ => RailDestination.games,
          },
        );
      },
    ),
    GoRoute(
      path: AppRoutes.highLow,
      builder: (context, state) => const HighLowScreen(),
    ),
    GoRoute(
      path: AppRoutes.loudQuiet,
      builder: (context, state) => const LoudQuietScreen(),
    ),
    GoRoute(
      path: AppRoutes.scaleDirection,
      builder: (context, state) => const ScaleDirectionScreen(),
    ),
    GoRoute(
      path: AppRoutes.matchNote,
      builder: (context, state) => const MatchNoteScreen(),
    ),
    GoRoute(
      path: AppRoutes.intervalId,
      builder: (context, state) => const IntervalScreen(),
    ),
    GoRoute(
      path: AppRoutes.chordId,
      builder: (context, state) => const ChordScreen(),
    ),
    GoRoute(
      path: AppRoutes.sameDifferent,
      builder: (context, state) => const GroveScreen(),
    ),
    GoRoute(
      path: AppRoutes.brightDark,
      builder: (context, state) => const BrightDarkScreen(),
    ),
    GoRoute(
      path: AppRoutes.timbreId,
      builder: (context, state) => const TimbreScreen(),
    ),
    GoRoute(
      path: AppRoutes.rhythmId,
      builder: (context, state) => const RhythmScreen(),
    ),
    GoRoute(
      path: AppRoutes.pitchName,
      builder: (context, state) => const PitchNameScreen(),
    ),
    GoRoute(
      path: AppRoutes.skillProfile,
      builder: (context, state) => const SkillProfileScreen(),
    ),
    GoRoute(
      path: AppRoutes.journey,
      builder: (context, state) => const RailShell(),
    ),
    GoRoute(
      path: AppRoutes.credits,
      builder: (context, state) => const CreditsScreen(),
    ),
    GoRoute(
      path: AppRoutes.reward,
      builder: (context, state) {
        // Extract parameters from extra
        final extra = state.extra as Map<String, dynamic>?;
        return RewardScreen(
          correctCount: extra?['correctCount'] ?? 0,
          totalCount: extra?['totalCount'] ?? 0,
          gameType: extra?['gameType'] ?? 'high_low',
          fromPath: extra?['fromPath'] ?? false,
          nodeId: extra?['nodeId'] as String?,
        );
      },
    ),
  ],
);
