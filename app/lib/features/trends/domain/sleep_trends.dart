import '../../../data/daily_metrics.dart';
import '../../today/domain/usual.dart';

/// A stage's minutes compared with the user's usual: the median over the
/// 28 nights before [before]. Null [usual] while fewer than seven of those
/// nights have the stage.
class StageComparison {
  const StageComparison({
    required this.stage,
    required this.minutes,
    required this.usual,
  });
  final SleepStage stage;
  final double? minutes, usual;

  double? get delta =>
      minutes == null || usual == null ? null : minutes! - usual!;

  /// At least 5 minutes or 10% away from usual.
  bool get changed {
    final d = delta;
    if (d == null) return false;
    final threshold = usual!.abs() * 0.1;
    return d.abs() >= (threshold < 5 ? 5 : threshold);
  }
}

const stageOrder = [SleepStage.deep, SleepStage.rem, SleepStage.light, SleepStage.awake];

Map<DateTime, DailyMetrics> _byDate(List<DailyMetrics> rows) =>
    {for (final row in rows) civilDate(row.date): row};

/// Nights in [from, to) (civil dates), oldest first.
Iterable<DailyMetrics> _between(List<DailyMetrics> rows, DateTime from, DateTime to) {
  final start = civilDate(from), end = civilDate(to);
  return (rows.where((row) {
    final date = civilDate(row.date);
    return !date.isBefore(start) && date.isBefore(end);
  }).toList()
    ..sort((a, b) => a.date.compareTo(b.date)));
}

double? _usualStage(List<DailyMetrics> rows, DateTime before, SleepStage stage) {
  final values = _between(rows, civilDate(before).subtract(const Duration(days: 28)), before)
      .map((row) => sleepStageTotals(row)[stage])
      .whereType<int>()
      .map((v) => v.toDouble())
      .toList()
    ..sort();
  return values.length >= 7 ? percentile(values, 0.5) : null;
}

/// The average minutes per stage over the nights from [start] to [end]
/// (inclusive) that have the stage, against the usual before [end]. Empty
/// when no night in the period has stage data.
List<StageComparison> stageAverages(
  List<DailyMetrics> rows,
  DateTime start,
  DateTime end,
) {
  final nights = _between(rows, start, civilDate(end).add(const Duration(days: 1)))
      .map(sleepStageTotals)
      .where((totals) => totals.isNotEmpty)
      .toList();
  if (nights.isEmpty) return const [];
  return [
    for (final stage in stageOrder)
      () {
        final values = nights.map((t) => t[stage]).whereType<int>().toList();
        return StageComparison(
          stage: stage,
          minutes: values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length,
          usual: _usualStage(rows, end, stage),
        );
      }(),
  ];
}

/// One night's stages against the usual of the 28 nights before it.
List<StageComparison> nightStages(List<DailyMetrics> rows, DailyMetrics night) {
  final totals = sleepStageTotals(night);
  return [
    for (final stage in stageOrder)
      if (totals[stage] != null)
        StageComparison(
          stage: stage,
          minutes: totals[stage]!.toDouble(),
          usual: _usualStage(rows, night.date, stage),
        ),
  ];
}

/// Minutes after noon, so a night's bedtime and wake time sort and average
/// across midnight: 23:10 is 670, 00:40 is 760, 06:52 is 1132.
int minutesAfterNoon(DateTime time) {
  final local = time.toLocal();
  return (local.hour * 60 + local.minute - 720) % 1440;
}

/// "23:10" from minutes after noon.
String clockFromNoon(num minutes) {
  final m = (minutes.round() + 720) % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

class NightTiming {
  const NightTiming(this.date, this.bed, this.wake);
  final DateTime date;

  /// Minutes after noon; null when the night has no time.
  final int? bed, wake;
}

class TimingSummary {
  const TimingSummary({
    required this.nights,
    required this.bed,
    required this.wake,
    required this.bedSpread,
    required this.wakeSpread,
    required this.usualBed,
  });

  /// One entry per date of the period, oldest first.
  final List<NightTiming> nights;

  /// Averages and the average distance from them, in minutes after noon.
  final double? bed, wake, bedSpread, wakeSpread;

  /// Median bedtime of the 28 nights before the period ends.
  final double? usualBed;

  /// A bedtime this much later than usual is flagged.
  static const lateBy = 45;
  bool isLate(int bed) => usualBed != null && bed > usualBed! + lateBy;
}

NightTiming _timing(DateTime date, DailyMetrics? row) {
  if (row == null) return NightTiming(date, null, null);
  final start = nightStart(row.bedtime, row.sleepStages);
  final end = nightEnd(row.wakeTime, row.sleepStages);
  return NightTiming(
    date,
    start == null ? null : minutesAfterNoon(start),
    end == null ? null : minutesAfterNoon(end),
  );
}

double? _mean(List<int> values) =>
    values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;

double? _spread(List<int> values, double? mean) => mean == null
    ? null
    : values.map((v) => (v - mean).abs()).reduce((a, b) => a + b) / values.length;

/// Usual bedtime before [date]: the median over the previous 28 nights.
double? usualBedtime(List<DailyMetrics> rows, DateTime date) {
  final beds = _between(rows, civilDate(date).subtract(const Duration(days: 28)), date)
      .map((row) => _timing(row.date, row).bed)
      .whereType<int>()
      .map((v) => v.toDouble())
      .toList()
    ..sort();
  return beds.length >= 7 ? percentile(beds, 0.5) : null;
}

/// Null when no night in the period has a time.
TimingSummary? timingSummary(List<DailyMetrics> rows, DateTime start, DateTime end) {
  final byDate = _byDate(rows);
  final first = civilDate(start), last = civilDate(end);
  final nights = [
    for (var d = first; !d.isAfter(last); d = d.add(const Duration(days: 1)))
      _timing(d, byDate[d]),
  ];
  final beds = nights.map((n) => n.bed).whereType<int>().toList();
  final wakes = nights.map((n) => n.wake).whereType<int>().toList();
  if (beds.isEmpty && wakes.isEmpty) return null;
  final bed = _mean(beds), wake = _mean(wakes);
  return TimingSummary(
    nights: nights,
    bed: bed,
    wake: wake,
    bedSpread: _spread(beds, bed),
    wakeSpread: _spread(wakes, wake),
    usualBed: usualBedtime(rows, end),
  );
}
