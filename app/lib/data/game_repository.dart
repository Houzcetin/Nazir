import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/play/domain/game.dart';
import 'daily_metrics.dart';
import 'providers.dart';

/// Reads the Play game layer. The sync worker writes it; the app only reads.
abstract class GameRepository {
  /// Ozzie, the main streak and the last seven days of rings up to [today].
  Future<GameState> fetchGame(String userId, DateTime today);
}

String _isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

class SupabaseGameRepository implements GameRepository {
  SupabaseGameRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<GameState> fetchGame(String userId, DateTime today) async {
    final day = civilDate(today);
    final results = await Future.wait([
      _client
          .from('characters')
          .select('name,level,xp,mood,mood_reason')
          .eq('user_id', userId)
          .maybeSingle(),
      _client
          .from('streaks')
          .select('kind,current,best,freezes_left')
          .eq('user_id', userId)
          .eq('kind', 'any_goal')
          .maybeSingle(),
      _client
          .from('daily_rings')
          .select(
            'date,sleep_progress,move_progress,wind_down_progress,'
            'sleep_goal_min,step_goal,bedtime_target,points',
          )
          .eq('user_id', userId)
          .gte('date', _isoDate(day.subtract(const Duration(days: 6))))
          .lte('date', _isoDate(day))
          .order('date'),
    ]);
    final character = results[0] as Map<String, dynamic>?;
    final streak = results[1] as Map<String, dynamic>?;
    final rings = results[2] as List<dynamic>;
    final name = (character?['name'] as String?)?.trim();
    return GameState(
      today: day,
      name: name == null || name.isEmpty ? 'Ozzie' : name,
      level: (character?['level'] as num?)?.round() ?? 1,
      xp: (character?['xp'] as num?)?.round() ?? 0,
      mood: OzzieMood.parse(character?['mood']),
      moodReason: character?['mood_reason'] as String?,
      streak: (streak?['current'] as num?)?.round() ?? 0,
      bestStreak: (streak?['best'] as num?)?.round() ?? 0,
      freezeAvailable: ((streak?['freezes_left'] as num?) ?? 1) > 0,
      days: [
        for (final row in rings) RingDay.fromJson(Map<String, dynamic>.from(row as Map)),
      ],
    );
  }
}

class NoGameRepository implements GameRepository {
  const NoGameRepository();
  @override
  Future<GameState> fetchGame(String userId, DateTime today) async =>
      GameState(today: civilDate(today));
}

/// Demo mode: a week of rings with today half done, and a 12-day streak.
class DemoGameRepository implements GameRepository {
  const DemoGameRepository();

  @override
  Future<GameState> fetchGame(String userId, DateTime today) async {
    final day = civilDate(today);
    // Oldest first: (sleep, move, wind-down) for the six days before today.
    const week = [
      (1.0, 1.0, 1.0),
      (0.9, 1.0, 1.0),
      (1.0, 0.8, 1.0),
      (1.0, 1.0, 0.6),
      (0.95, 1.0, 1.0),
      (1.0, 1.0, 1.0),
    ];
    RingDay ring(DateTime date, double sleep, double? move, double? windDown) {
      final points = (sleep * 30).floor() + ((move ?? 0) * 30).floor() +
          ((windDown ?? 0) * 20).floor() +
          (sleep >= 1 && (move ?? 0) >= 1 && (windDown ?? 0) >= 1 ? 20 : 0);
      return RingDay(
        date: date,
        sleep: sleep,
        move: move,
        windDown: windDown,
        sleepGoalMinutes: 450,
        stepGoal: 8500,
        bedtimeTarget: '23:30',
        points: points,
      );
    }

    return GameState(
      today: day,
      level: 7,
      xp: 1240,
      mood: OzzieMood.proud,
      moodReason: 'all_rings',
      streak: 12,
      bestStreak: 15,
      days: [
        for (var i = 0; i < week.length; i++)
          ring(day.subtract(Duration(days: week.length - i)), week[i].$1, week[i].$2, week[i].$3),
        ring(day, 1, 0.73, null),
      ],
    );
  }
}

final gameRepositoryProvider = Provider<GameRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? const NoGameRepository() : SupabaseGameRepository(client);
});

/// Play's data. Null until Google Health is connected. Refreshes with
/// [connectionProvider] and [todayDateProvider], like Today.
final gameProvider = FutureProvider<GameState?>((ref) async {
  final today = ref.watch(todayDateProvider);
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (!ref.watch(backendConfiguredProvider) || userId == null) return null;
  final connection = await ref.watch(connectionProvider.future);
  if (connection == null || !connection.isActive) return null;
  return ref.watch(gameRepositoryProvider).fetchGame(userId, today);
});
