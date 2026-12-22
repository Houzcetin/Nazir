/// Daily aggregates only. Dates are local civil dates, not UTC instants.
class DailyMetrics {
  const DailyMetrics({
    required this.date,
    this.sleepMinutes,
    this.sleepEfficiency,
    this.deepMin,
    this.remMin,
    this.lightMin,
    this.awakeMin,
    this.bedtime,
    this.wakeTime,
    this.restingHr,
    this.hrvMs,
    this.spo2Avg,
    this.steps,
    this.activeZoneMin,
    this.activeMin,
    this.totalCalories,
    this.exerciseCount,
    this.vo2Max,
    this.cardioFitnessLevel,
    this.sleepStages,
    this.isDemo = false,
    this.updatedAt,
  });

  factory DailyMetrics.fromJson(Map<String, dynamic> json) => DailyMetrics(
    date: DateTime.parse(json['date'] as String),
    sleepMinutes: (json['sleep_minutes'] as num?)?.toInt(),
    sleepEfficiency: (json['sleep_efficiency'] as num?)?.toDouble(),
    deepMin: (json['deep_min'] as num?)?.toInt(),
    remMin: (json['rem_min'] as num?)?.toInt(),
    lightMin: (json['light_min'] as num?)?.toInt(),
    awakeMin: (json['awake_min'] as num?)?.toInt(),
    bedtime: _timestamp(json['bedtime']),
    wakeTime: _timestamp(json['wake_time']),
    restingHr: (json['resting_hr'] as num?)?.toDouble(),
    hrvMs: (json['hrv_ms'] as num?)?.toDouble(),
    spo2Avg: (json['spo2_avg'] as num?)?.toDouble(),
    steps: (json['steps'] as num?)?.toInt(),
    activeZoneMin: (json['active_zone_min'] as num?)?.toInt(),
    activeMin: (json['active_min'] as num?)?.toInt(),
    totalCalories: (json['total_calories'] as num?)?.toDouble(),
    exerciseCount: (json['exercise_count'] as num?)?.toInt(),
    vo2Max: (json['vo2_max'] as num?)?.toDouble(),
    cardioFitnessLevel: json['cardio_fitness_level'] as String?,
    sleepStages: SleepSegment.listFromJson(json['sleep_stages']),
    isDemo: json['is_demo'] as bool? ?? false,
    updatedAt: _timestamp(json['updated_at']),
  );

  final DateTime date;
  final int? sleepMinutes, deepMin, remMin, lightMin, awakeMin;
  final double? sleepEfficiency, restingHr, hrvMs, spo2Avg;
  final int? steps, activeZoneMin, activeMin, exerciseCount;
  final double? totalCalories;

  /// Fitbit's cardio fitness score (VO2 max, ml/kg/min), computed by Google.
  /// Not every day has one.
  final double? vo2Max;

  /// Google's level for [vo2Max], such as `GOOD`, when it sends one.
  final String? cardioFitnessLevel;

  /// The night's stages in time order, or null when Google sent no timeline.
  final List<SleepSegment>? sleepStages;
  final DateTime? bedtime, wakeTime, updatedAt;
  final bool isDemo;

  bool get hasData => [
    sleepMinutes,
    sleepEfficiency,
    deepMin,
    remMin,
    lightMin,
    awakeMin,
    bedtime,
    wakeTime,
    restingHr,
    hrvMs,
    spo2Avg,
    steps,
    activeZoneMin,
    activeMin,
    totalCalories,
    exerciseCount,
    vo2Max,
  ].any((value) => value != null);

  static DateTime? _timestamp(dynamic value) =>
      value == null ? null : DateTime.parse(value as String);
}

enum SleepStage { deep, light, rem, awake }

/// One stretch of the night spent in one [SleepStage].
class SleepSegment {
  const SleepSegment({required this.start, required this.end, required this.stage});

  final DateTime start, end;
  final SleepStage stage;

  Duration get duration => end.difference(start);

  /// Null unless every item reads cleanly, so a damaged list shows no timeline.
  static List<SleepSegment>? listFromJson(dynamic value) {
    if (value is! List || value.isEmpty) return null;
    final segments = <SleepSegment>[];
    for (final item in value) {
      if (item is! Map) return null;
      final start = DateTime.tryParse('${item['start']}');
      final end = DateTime.tryParse('${item['end']}');
      final stage = SleepStage.values.asNameMap()[item['stage']];
      if (start == null || end == null || stage == null || !end.isAfter(start)) return null;
      segments.add(SleepSegment(start: start, end: end, stage: stage));
    }
    return segments..sort((a, b) => a.start.compareTo(b.start));
  }
}

/// Minutes per stage from the synced totals, or from the timeline when a
/// total is missing. Stages with neither are absent.
Map<SleepStage, int> sleepStageTotals(DailyMetrics night) {
  final segments = night.sleepStages;
  final synced = {
    SleepStage.deep: night.deepMin,
    SleepStage.light: night.lightMin,
    SleepStage.rem: night.remMin,
    SleepStage.awake: night.awakeMin,
  };
  return {
    for (final stage in SleepStage.values)
      if (synced[stage] != null)
        stage: synced[stage]!
      else if (segments != null)
        stage: segments
            .where((s) => s.stage == stage)
            .fold(0, (sum, s) => sum + s.duration.inMinutes),
  };
}

/// When the night started and ended: the timeline's edges, else the synced
/// bedtime and wake time.
DateTime? nightStart(DateTime? bedtime, List<SleepSegment>? segments) =>
    segments?.first.start ?? bedtime;
DateTime? nightEnd(DateTime? wakeTime, List<SleepSegment>? segments) =>
    segments?.last.end ?? wakeTime;

/// Use UTC constructors only for civil-date arithmetic, avoiding DST shifts.
DateTime civilDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

String dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
