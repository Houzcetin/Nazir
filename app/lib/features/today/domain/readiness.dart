import '../../../data/daily_metrics.dart';
import 'usual.dart';

/// How ready the body looks this morning, from three signals against the
/// user's usual range: last night's sleep, resting heart rate and HRV.
enum ReadinessLevel {
  /// No signal is off.
  good,

  /// One signal is off.
  normal,

  /// Two or three signals are off.
  easier,
}

enum ReadinessSignalKind { sleep, restingHeartRate, hrv }

class ReadinessSignal {
  const ReadinessSignal(this.kind, this.metric);
  final ReadinessSignalKind kind;
  final MetricComparison metric;

  bool get known =>
      metric.status == UsualStatus.steady ||
      metric.status == UsualStatus.changed;

  /// Outside the usual range in the direction that means more strain:
  /// less sleep, a higher resting heart rate or a lower HRV. A long night or
  /// a low resting heart rate is never "off".
  bool get off {
    if (metric.status != UsualStatus.changed || metric.delta == null) {
      return false;
    }
    return kind == ReadinessSignalKind.restingHeartRate
        ? metric.delta! > 0
        : metric.delta! < 0;
  }
}

class Readiness {
  const Readiness(this.signals);

  /// Sleep, resting heart rate and HRV, in that order, known or not.
  final List<ReadinessSignal> signals;

  int get offCount => signals.where((signal) => signal.off).length;
  int get knownCount => signals.where((signal) => signal.known).length;

  ReadinessLevel get level => switch (offCount) {
    0 => ReadinessLevel.good,
    1 => ReadinessLevel.normal,
    _ => ReadinessLevel.easier,
  };

  ReadinessSignal? get firstOff =>
      signals.where((signal) => signal.off).firstOrNull;
}

/// Null until at least two of the three signals can be compared with a
/// usual range, so one lonely number never decides the day.
Readiness? assessReadiness(UsualSummary summary) {
  final readiness = Readiness([
    ReadinessSignal(ReadinessSignalKind.sleep, summary.sleep),
    ReadinessSignal(ReadinessSignalKind.restingHeartRate, summary.restingHeartRate),
    ReadinessSignal(ReadinessSignalKind.hrv, summary.hrv),
  ]);
  return readiness.knownCount >= 2 ? readiness : null;
}

/// Resting heart rate above usual and HRV below usual on several days in a
/// row, ending today.
class LoadStreak {
  const LoadStreak({
    required this.days,
    required this.dates,
    required this.restingHr,
    required this.hrv,
    required this.restingHrToday,
    required this.hrvToday,
  });

  /// Consecutive days, today included, with both signals off.
  final int days;

  /// The last seven dates, oldest first, with the values on those dates
  /// (null when missing).
  final List<DateTime> dates;
  final List<double?> restingHr, hrv;

  /// Today's comparisons, for the usual ranges drawn behind the charts.
  final MetricComparison restingHrToday, hrvToday;
}

/// Each day is judged against the 28 days before it, as Today does. Needs
/// rows reaching back 28 days before the first day of the streak.
LoadStreak? detectLoadStreak(
  List<DailyMetrics> rows,
  DateTime today, {
  int minDays = 3,
}) {
  final end = civilDate(today);
  bool strained(DateTime day) {
    final usual = calculateUsual(rows, day);
    final heart = ReadinessSignal(
      ReadinessSignalKind.restingHeartRate,
      usual.restingHeartRate,
    );
    final hrv = ReadinessSignal(ReadinessSignalKind.hrv, usual.hrv);
    return heart.off && hrv.off;
  }

  var days = 0;
  while (days < 7 && strained(end.subtract(Duration(days: days)))) {
    days++;
  }
  if (days < minDays) return null;

  final byDate = {for (final row in rows) civilDate(row.date): row};
  final dates = [
    for (var ago = 6; ago >= 0; ago--) end.subtract(Duration(days: ago)),
  ];
  final usual = calculateUsual(rows, end);
  return LoadStreak(
    days: days,
    dates: dates,
    restingHr: [for (final d in dates) byDate[d]?.restingHr],
    hrv: [for (final d in dates) byDate[d]?.hrvMs],
    restingHrToday: usual.restingHeartRate,
    hrvToday: usual.hrv,
  );
}
