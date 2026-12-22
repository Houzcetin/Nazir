import 'dart:math' as math;

/// Ozzie's five moods, as stored in public.characters.mood.
enum OzzieMood {
  energized,
  content,
  sleepy,
  sluggish,
  proud;

  static OzzieMood parse(Object? value) => OzzieMood.values.firstWhere(
    (mood) => mood.name == value,
    orElse: () => OzzieMood.content,
  );
}

/// One day of rings from public.daily_rings. Progress is 0–1, null without data.
class RingDay {
  const RingDay({
    required this.date,
    this.sleep,
    this.move,
    this.windDown,
    this.sleepGoalMinutes = 420,
    this.stepGoal = 7000,
    this.bedtimeTarget = '23:30',
    this.points = 0,
  });

  factory RingDay.fromJson(Map<String, dynamic> json) {
    double? progress(Object? value) =>
        value is num ? value.toDouble().clamp(0.0, 1.0) : value is String ? double.tryParse(value)?.clamp(0.0, 1.0) : null;
    return RingDay(
      date: DateTime.parse(json['date'] as String),
      sleep: progress(json['sleep_progress']),
      move: progress(json['move_progress']),
      windDown: progress(json['wind_down_progress']),
      sleepGoalMinutes: (json['sleep_goal_min'] as num?)?.round() ?? 420,
      stepGoal: (json['step_goal'] as num?)?.round() ?? 7000,
      bedtimeTarget: json['bedtime_target'] as String? ?? '23:30',
      points: (json['points'] as num?)?.round() ?? 0,
    );
  }

  final DateTime date;
  final double? sleep, move, windDown;
  final int sleepGoalMinutes, stepGoal, points;
  final String bedtimeTarget;

  static bool _closed(double? value) => value != null && value >= 1;
  bool get sleepClosed => _closed(sleep);
  bool get moveClosed => _closed(move);
  bool get windDownClosed => _closed(windDown);
  int get closedCount => [sleepClosed, moveClosed, windDownClosed].where((c) => c).length;
}

/// Level n starts at 25 * n * (n - 1) XP, as public.game_level computes it.
int xpForLevel(int level) => 25 * level * (level - 1);

int levelForXp(int xp) => math.max(1, ((1 + math.sqrt(1 + 0.16 * math.max(xp, 0))) / 2).floor());

/// Ozzie's gear grows with the level; his body never changes.
String gearTitle(int level) => level >= 35
    ? 'Legend'
    : level >= 20
    ? 'Racer'
    : level >= 10
    ? 'Runner'
    : level >= 4
    ? 'Jogger'
    : 'Rookie';

class GameState {
  const GameState({
    this.name = 'Ozzie',
    this.level = 1,
    this.xp = 0,
    this.mood = OzzieMood.content,
    this.moodReason,
    this.streak = 0,
    this.bestStreak = 0,
    this.freezeAvailable = true,
    this.days = const [],
    required this.today,
  });

  final String name;
  final int level, xp, streak, bestStreak;
  final OzzieMood mood;
  final String? moodReason;
  final bool freezeAvailable;

  /// Up to the last seven days of rings, oldest first. Days without rows are absent.
  final List<RingDay> days;
  final DateTime today;

  RingDay? get todayRings {
    for (final day in days) {
      if (_sameDate(day.date, today)) return day;
    }
    return null;
  }

  bool get hasRings => days.isNotEmpty;

  int get weekPoints => days.fold(0, (sum, day) => sum + day.points);

  /// XP into the current level and the XP the level spans.
  (int, int) get levelProgress {
    final start = xpForLevel(level);
    final span = xpForLevel(level + 1) - start;
    return ((xp - start).clamp(0, span), span);
  }

  String get title => switch (mood) {
    OzzieMood.energized => '$name is energized',
    OzzieMood.content => '$name is feeling good',
    OzzieMood.sleepy => '$name is sleepy',
    OzzieMood.sluggish => '$name feels slow',
    OzzieMood.proud => '$name is proud',
  };

  /// What Ozzie says: short, warm, never guilt.
  String get line => switch (mood) {
    OzzieMood.energized => 'Fresh legs today. Race you!',
    OzzieMood.content => 'Easy pace today. That counts too.',
    OzzieMood.sleepy => 'Recovery is training too. Early night?',
    OzzieMood.sluggish => 'Legs feel heavy. Ten-minute walk with me?',
    OzzieMood.proud => 'Three rings yesterday. Podium finish!',
  };

  /// Why Ozzie feels this way, in plain words.
  String get reason => switch (moodReason) {
    'short_sleep' => 'Last night was shorter than your sleep goal.',
    'all_rings' => 'You closed all three rings yesterday.',
    'rested_and_active' => 'You slept well and closed Move yesterday.',
    'quiet_days' => 'The last two days were quieter than usual.',
    'no_data' => '$name needs a day of data to get going.',
    _ => 'Nothing unusual since yesterday.',
  };
}

bool _sameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
