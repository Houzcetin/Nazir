import '../../../data/daily_metrics.dart';
import '../../../data/fitness_test_repository.dart';
import '../../../data/profile_repository.dart';
import '../../fitness_test/domain/fitness_tests.dart';

/// Where a cardio fitness value comes from.
enum FitnessSource { fitbit, estimate, test }

/// Fitbit's cardio fitness score (VO2 max) for the Today card: the latest
/// reading and how it moved since one at least [minSpanDays] earlier.
class CardioFitness {
  const CardioFitness({
    required this.value,
    required this.date,
    this.level,
    this.change,
    this.since,
    this.source = FitnessSource.fitbit,
    this.testKind,
    this.low,
    this.high,
  });

  /// ml/kg/min, as Google sends it.
  final double value;
  final DateTime date;

  /// Google's level, already worded for people ("Very good"), or null.
  final String? level;

  /// [value] minus the reading on [since]; null without an earlier reading.
  final double? change;
  final DateTime? since;

  final FitnessSource source;

  /// The kind of test, for a test result.
  final FitnessTestKind? testKind;

  /// True for the app's own estimate from resting heart rate.
  bool get estimated => source == FitnessSource.estimate;

  /// The likely range around [value], shown instead of one number, as Fitbit
  /// does without GPS runs. Only for the estimate from the full profile.
  final double? low, high;
  bool get isRange => low != null && high != null;
}

/// Readings closer together than this are not compared: VO2 max moves slowly.
const minSpanDays = 14;

/// A reading older than this is too stale for Today.
const maxAgeDays = 30;

/// Null when no reading in [rows] is recent enough.
CardioFitness? latestCardioFitness(List<DailyMetrics> rows, DateTime today) {
  final end = civilDate(today);
  final readings = rows
      .where((row) => row.vo2Max != null && !civilDate(row.date).isAfter(end))
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  if (readings.isEmpty) return null;
  final latest = readings.last;
  final latestDate = civilDate(latest.date);
  if (end.difference(latestDate).inDays > maxAgeDays) return null;
  final earlier = readings
      .where((row) => latestDate.difference(civilDate(row.date)).inDays >= minSpanDays)
      .firstOrNull;
  return CardioFitness(
    value: latest.vo2Max!,
    date: latestDate,
    level: fitnessLevelText(latest.cardioFitnessLevel),
    change: earlier == null
        ? null
        : ((latest.vo2Max! - earlier.vo2Max!) * 10).round() / 10,
    since: earlier == null ? null : civilDate(earlier.date),
  );
}

/// `VERY_GOOD` -> "Very good". Null for a missing or unexpected value.
String? fitnessLevelText(String? level) {
  if (level == null || !RegExp(r'^[A-Z_]{1,40}$').hasMatch(level)) return null;
  if (level.endsWith('UNSPECIFIED')) return null;
  final words = level.toLowerCase().split('_').where((w) => w.isNotEmpty).join(' ');
  return words.isEmpty ? null : words[0].toUpperCase() + words.substring(1);
}

/// Days of resting heart rate behind one estimate, and how many must have data.
const estimateWindowDays = 7, minEstimateDays = 3;

/// Days of Active Zone Minutes behind the activity level, and how many must
/// have data.
const activityWindowDays = 28, minActivityDays = 7;

/// Half the width of the profile estimate's range, in ml/kg/min: the model's
/// standard error of estimate, 1.45 METs (Jurca et al. 2005) × 3.5.
const profileEstimateMargin = 5.0;

/// The app's own estimate when Fitbit has no score. Null without a birth year
/// or enough days of resting heart rate. The change compares with the same
/// estimate two weeks earlier.
///
/// With sex, height and weight too (and enough Active Zone Minutes), it works
/// like Fitbit's cardio fitness score without GPS runs: resting heart rate,
/// age, sex, body size and activity give a range rather than one number. See
/// [_profileVo2Max]. Otherwise it falls back to the rougher heart-rate ratio,
/// [_heartRateVo2Max].
CardioFitness? estimateCardioFitness(
  List<DailyMetrics> rows,
  DateTime today,
  int? birthYear, {
  BodyDetails body = const BodyDetails(),
}) {
  final end = civilDate(today);
  if (birthYear == null) return null;
  final age = end.year - birthYear;
  if (age < 13 || age > 100) return null;
  final now = estimateWindowEnd(rows, end);
  if (now == null) return null;

  final bmi = _bmi(body);
  final useProfile = body.sex != null &&
      bmi != null &&
      age >= 18 &&
      age <= 80 &&
      _weeklyActiveZoneMinutes(rows, now) != null;

  double? estimateEnding(DateTime last) {
    final heartRate = _medianRestingHr(rows, last);
    if (heartRate == null) return null;
    final double? vo2;
    if (useProfile) {
      final weekly = _weeklyActiveZoneMinutes(rows, last);
      vo2 = weekly == null
          ? null
          : _profileVo2Max(
              male: body.sex == Sex.male,
              age: age,
              bmi: bmi,
              restingHr: heartRate,
              weeklyActiveZoneMinutes: weekly,
            );
    } else {
      vo2 = _heartRateVo2Max(age: age, restingHr: heartRate);
    }
    return vo2 == null || vo2 < 15 || vo2 > 90 ? null : vo2.roundToDouble();
  }

  final value = estimateEnding(now);
  if (value == null) return null;
  final sinceDate = now.subtract(const Duration(days: minSpanDays));
  final earlier = estimateEnding(sinceDate);
  return CardioFitness(
    value: value,
    date: now,
    change: earlier == null ? null : value - earlier,
    since: earlier == null ? null : sinceDate,
    source: FitnessSource.estimate,
    low: useProfile ? value - profileEstimateMargin : null,
    high: useProfile ? value + profileEstimateMargin : null,
  );
}

/// The heart-rate ratio method (Uth et al. 2004): VO2 max ≈ 15.3 × HRmax /
/// HRrest, with HRmax = 208 − 0.7 × age (Tanaka et al. 2001), and HRrest the
/// median resting heart rate of the last [estimateWindowDays] days.
double _heartRateVo2Max({required int age, required double restingHr}) =>
    15.3 * (208 - 0.7 * age) / restingHr;

/// The non-exercise model of Jurca et al. 2005 (Am J Prev Med 29:185, Table 5,
/// NASA cohort, R = 0.81, SEE 1.45 METs), in ml/kg/min:
/// 3.5 × (18.07 + 2.77 × male − 0.10 × age − 0.17 × BMI − 0.03 × HRrest
/// + activity), where activity is 0, 0.32, 1.06, 1.76 or 3.03 by
/// [activityPoints].
double _profileVo2Max({
  required bool male,
  required int age,
  required double bmi,
  required double restingHr,
  required double weeklyActiveZoneMinutes,
}) =>
    3.5 *
    (18.07 +
        (male ? 2.77 : 0) -
        0.10 * age -
        0.17 * bmi -
        0.03 * restingHr +
        activityPoints(weeklyActiveZoneMinutes));

/// The paper asks people for their usual activity on a five-level scale; the
/// app reads it from Active Zone Minutes instead. The NASA scale's levels 3 to 5
/// are aerobic exercise for 20 to 60 minutes, 1 to 3 hours and over 3 hours a
/// week; under 20 minutes counts as level 2 ("some regular activity") from 10
/// minutes and level 1 below that.
double activityPoints(double weeklyActiveZoneMinutes) {
  if (weeklyActiveZoneMinutes > 180) return 3.03;
  if (weeklyActiveZoneMinutes >= 60) return 1.76;
  if (weeklyActiveZoneMinutes >= 20) return 1.06;
  if (weeklyActiveZoneMinutes >= 10) return 0.32;
  return 0;
}

double? _bmi(BodyDetails body) {
  final height = body.heightCm, weight = body.weightKg;
  if (height == null || weight == null || height <= 0) return null;
  final bmi = weight / ((height / 100) * (height / 100));
  return bmi < 12 || bmi > 70 ? null : bmi;
}

/// Median resting heart rate of the [estimateWindowDays] days ending [last].
double? _medianRestingHr(List<DailyMetrics> rows, DateTime last) {
  final first = last.subtract(const Duration(days: estimateWindowDays - 1));
  final values = rows
      .where((row) {
        final date = civilDate(row.date);
        return row.restingHr != null &&
            row.restingHr! >= 30 &&
            row.restingHr! <= 120 &&
            !date.isBefore(first) &&
            !date.isAfter(last);
      })
      .map((row) => row.restingHr!)
      .toList()
    ..sort();
  if (values.length < minEstimateDays) return null;
  final mid = values.length ~/ 2;
  return values.length.isOdd ? values[mid] : (values[mid - 1] + values[mid]) / 2;
}

/// Average Active Zone Minutes a week over the [activityWindowDays] days
/// ending [last], from the days that have a value; null with too few.
double? _weeklyActiveZoneMinutes(List<DailyMetrics> rows, DateTime last) {
  final first = last.subtract(const Duration(days: activityWindowDays - 1));
  final values = rows
      .where((row) {
        final date = civilDate(row.date);
        return row.activeZoneMin != null &&
            row.activeZoneMin! >= 0 &&
            !date.isBefore(first) &&
            !date.isAfter(last);
      })
      .map((row) => row.activeZoneMin!)
      .toList();
  if (values.length < minActivityDays) return null;
  return values.reduce((a, b) => a + b) / values.length * 7;
}

/// The latest day with a resting heart rate, up to [today]; null if none in
/// the last [estimateWindowDays] days.
DateTime? estimateWindowEnd(List<DailyMetrics> rows, DateTime today) {
  final dates = rows
      .where((row) => row.restingHr != null && !civilDate(row.date).isAfter(today))
      .map((row) => civilDate(row.date))
      .toList()
    ..sort();
  if (dates.isEmpty) return null;
  return today.difference(dates.last).inDays < estimateWindowDays ? dates.last : null;
}

/// A test result counts on Today for this long; then Fitbit's score or the
/// estimate takes over again, with a nudge to retest.
const maxTestAgeDays = 120;

/// The latest test within [maxTestAgeDays], or null. Its change compares
/// with the test before it, when there is one.
CardioFitness? latestTestFitness(List<FitnessTest> tests, DateTime today) {
  final end = civilDate(today);
  final sorted = tests.where((test) => !civilDate(test.testedOn).isAfter(end)).toList()
    ..sort((a, b) => civilDate(b.testedOn).compareTo(civilDate(a.testedOn)));
  if (sorted.isEmpty) return null;
  final latest = sorted.first;
  final latestDate = civilDate(latest.testedOn);
  if (end.difference(latestDate).inDays > maxTestAgeDays) return null;
  final earlier = sorted
      .skip(1)
      .where((test) => civilDate(test.testedOn).isBefore(latestDate))
      .firstOrNull;
  return CardioFitness(
    value: latest.vo2Max,
    date: latestDate,
    change: earlier == null ? null : ((latest.vo2Max - earlier.vo2Max) * 10).round() / 10,
    since: earlier == null ? null : civilDate(earlier.testedOn),
    level: latest.age == null
        ? null
        : LevelBands.forPerson(latest.age!, latest.sex).levelOf(latest.vo2Max).label,
    source: FitnessSource.test,
    testKind: latest.kind,
  );
}

/// [fitness] with its level from [LevelBands] for [age] and [sex], the norms
/// the fitness tests use, so the card gives one verdict on one scale. Fitbit's
/// own level stays without an age or sex. A test keeps the level from the age
/// and sex it was taken with.
CardioFitness withNormLevel(CardioFitness fitness, int? age, Sex? sex) {
  if (age == null || sex == null || fitness.source == FitnessSource.test) {
    return fitness;
  }
  return CardioFitness(
    value: fitness.value,
    date: fitness.date,
    level: LevelBands.forPerson(age, sex).levelOf(fitness.value).label,
    change: fitness.change,
    since: fitness.since,
    source: fitness.source,
    testKind: fitness.testKind,
    low: fitness.low,
    high: fitness.high,
  );
}
