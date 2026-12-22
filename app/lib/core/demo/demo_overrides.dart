import 'package:flutter_riverpod/misc.dart' show Override;

import '../../data/challenges_repository.dart';
import '../../data/device_repository.dart';
import '../../data/fitness_test_repository.dart';
import '../../data/friends_repository.dart';
import '../../data/game_repository.dart';
import '../../data/providers.dart';
import 'demo_mode.dart';
import '../../features/workouts/data/workout_repository.dart';
import '../../features/workouts/domain/activity_sample.dart';
import '../../features/workouts/domain/workout_session.dart';
import '../../features/workouts/workout_provider.dart';
import 'demo_repositories.dart';

/// Replaces the backend with built-in sample data. No request leaves the app.
/// Used only when `Env.demoMode` is true; nothing else changes.
///
/// [clock], when given, drives the demo workouts. Tests pass a fixed time:
/// just after midnight the demo walk has not ended yet, so there is nothing
/// to confirm. Without it, the workout clock keeps its own default.
List<Override> demoOverrides({DateTime Function()? clock}) {
  final now = clock ?? DateTime.now;
  final auth = DemoAuthRepository();
  final history = DemoMotionHistory(now);
  return [
    demoModeProvider.overrideWithValue(true),
    backendConfiguredProvider.overrideWithValue(true),
    supabaseClientProvider.overrideWithValue(null),
    authRepositoryProvider.overrideWithValue(auth),
    profileRepositoryProvider.overrideWithValue(DemoProfileRepository()),
    healthRepositoryProvider.overrideWithValue(DemoHealthRepository()),
    coachRepositoryProvider.overrideWithValue(DemoCoachRepository()),
    deviceRepositoryProvider.overrideWithValue(DemoDeviceRepository()),
    fitnessTestRepositoryProvider.overrideWithValue(InMemoryFitnessTestRepository()),
    gameRepositoryProvider.overrideWithValue(const DemoGameRepository()),
    friendsRepositoryProvider.overrideWithValue(DemoFriendsRepository()),
    challengesRepositoryProvider.overrideWithValue(DemoChallengesRepository()),
    motionHistorySourceProvider.overrideWithValue(history),
    if (clock != null) workoutClockProvider.overrideWithValue(clock),
    workoutRepositoryProvider.overrideWith((ref) {
      final repository = InMemoryWorkoutRepository();
      ref.onDispose(repository.dispose);
      // One workout from earlier today, so "Today's workouts" is not empty.
      final at = now();
      final day = DateTime(at.year, at.month, at.day);
      var start = at.subtract(const Duration(hours: 6));
      if (start.isBefore(day)) start = day;
      final end = start.add(const Duration(minutes: 30));
      repository.save(
        WorkoutSession(
          type: ExerciseType.walk,
          source: WorkoutSource.auto,
          startedAt: start,
          measuredAt: end,
          endedAt: end,
          steps: 3600,
        ),
      );
      return repository;
    }),
  ];
}
