import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/data/profile_repository.dart';
import 'package:wearable_companion/features/today/domain/cardio_fitness.dart';

void main() {
  final today = DateTime(2026, 11, 30);
  DailyMetrics reading(int daysAgo, double? value, [String? level]) => DailyMetrics(
    date: DateTime(2026, 11, 30 - daysAgo),
    vo2Max: value,
    cardioFitnessLevel: level,
  );

  test('no reading, or only stale or future ones, gives null', () {
    expect(latestCardioFitness([], today), isNull);
    expect(latestCardioFitness([reading(0, null)], today), isNull);
    expect(latestCardioFitness([reading(31, 40)], today), isNull);
    expect(latestCardioFitness([reading(-1, 40)], today), isNull);
  });

  test('the latest reading wins, compared with one at least 14 days earlier', () {
    final fitness = latestCardioFitness(
      [reading(20, 40.1), reading(10, 41), reading(2, 42.3, 'VERY_GOOD'), reading(0, null)],
      today,
    )!;
    expect(fitness.value, 42.3);
    expect(fitness.date, DateTime.utc(2026, 11, 28));
    expect(fitness.level, 'Very good');
    expect(fitness.change, 2.2);
    expect(fitness.since, DateTime.utc(2026, 11, 10));
  });

  test('readings closer than 14 days are not compared', () {
    final fitness = latestCardioFitness([reading(10, 40), reading(0, 41)], today)!;
    expect(fitness.change, isNull);
    expect(fitness.since, isNull);
  });

  test('fitness levels are worded for people and unknown ones dropped', () {
    expect(fitnessLevelText('GOOD'), 'Good');
    expect(fitnessLevelText('VERY_GOOD'), 'Very good');
    expect(fitnessLevelText('CARDIO_FITNESS_LEVEL_UNSPECIFIED'), isNull);
    expect(fitnessLevelText('<b>'), isNull);
    expect(fitnessLevelText(null), isNull);
  });

  group('estimate', () {
    DailyMetrics heart(int daysAgo, double? bpm) =>
        DailyMetrics(date: DateTime(2026, 11, 30 - daysAgo), restingHr: bpm);

    test('needs a birth year, a sensible age and three recent days', () {
      final rows = [heart(0, 60), heart(1, 60), heart(2, 60)];
      expect(estimateCardioFitness(rows, today, null), isNull);
      expect(estimateCardioFitness(rows, today, 2020), isNull);
      expect(estimateCardioFitness(rows.take(2).toList(), today, 1996), isNull);
      expect(estimateCardioFitness([heart(8, 60), heart(9, 60), heart(10, 60)], today, 1996), isNull);
    });

    test('uses 15.3 × (208 − 0.7 × age) ÷ median resting heart rate', () {
      // Age 30: HRmax 187; median of 58, 60, 70 is 60; 15.3 × 187 / 60 = 47.7.
      final fitness = estimateCardioFitness(
        [heart(0, 70), heart(1, 60), heart(2, 58), heart(3, null)],
        today,
        1996,
      )!;
      expect(fitness.value, 48);
      expect(fitness.estimated, isTrue);
      expect(fitness.date, DateTime.utc(2026, 11, 30));
      expect(fitness.change, isNull);
    });

    test('compares with the estimate two weeks earlier', () {
      final fitness = estimateCardioFitness(
        [
          for (var d = 14; d <= 16; d++) heart(d, 66),
          for (var d = 0; d <= 2; d++) heart(d, 60),
        ],
        today,
        1996,
      )!;
      // 15.3 × 187 / 66 = 43.4 -> 43; now 48.
      expect(fitness.change, 5);
      expect(fitness.since, DateTime.utc(2026, 11, 16));
    });

    test('is a single rough number without sex, height and weight', () {
      final fitness = estimateCardioFitness(
        [for (var d = 0; d < 28; d++) active(d, 60, 30)],
        today,
        1996,
        body: const BodyDetails(heightCm: 180, weightKg: 81),
      )!;
      expect(fitness.value, 48);
      expect(fitness.isRange, isFalse);
    });
  });

  group('estimate from the full profile, like Fitbit without GPS', () {
    const man = BodyDetails(sex: Sex.male, heightCm: 180, weightKg: 81);
    const woman = BodyDetails(sex: Sex.female, heightCm: 180, weightKg: 81);

    test('uses the Jurca et al. 2005 model and gives a ±5 range', () {
      // Age 30, BMI 25.0, resting heart rate 60, 210 Active Zone Minutes a week:
      // 3.5 × (18.07 + 2.77 − 3.0 − 4.25 − 1.8 + 3.03) = 51.9 -> 52.
      final fitness = estimateCardioFitness(
        [for (var d = 0; d < 28; d++) active(d, 60, 30)],
        today,
        1996,
        body: man,
      )!;
      expect(fitness.value, 52);
      expect(fitness.low, 47);
      expect(fitness.high, 57);
      expect(fitness.isRange, isTrue);
      expect(fitness.estimated, isTrue);
    });

    test('a woman with no active minutes scores lower', () {
      // 3.5 × (18.07 − 3.0 − 4.25 − 1.8 + 0) = 31.6 -> 32.
      final fitness = estimateCardioFitness(
        [for (var d = 0; d < 28; d++) active(d, 60, 0)],
        today,
        1996,
        body: woman,
      )!;
      expect(fitness.value, 32);
      expect(fitness.low, 27);
    });

    test('falls back to the rough estimate without a week of activity data', () {
      final fitness = estimateCardioFitness(
        [for (var d = 0; d < 28; d++) active(d, 60, d < 6 ? 30 : null)],
        today,
        1996,
        body: man,
      )!;
      expect(fitness.value, 48);
      expect(fitness.isRange, isFalse);
    });

    test('falls back outside the ages the model was built on', () {
      final rows = [for (var d = 0; d < 28; d++) active(d, 60, 30)];
      expect(estimateCardioFitness(rows, today, 2010, body: man)!.isRange, isFalse);
      expect(estimateCardioFitness(rows, today, 1940, body: man)!.isRange, isFalse);
    });

    test('compares with the estimate two weeks earlier', () {
      // Two weeks ago: resting 66 and no activity -> 3.5 × (18.07 + 2.77 −
      // 3.0 − 4.25 − 1.98) = 40.6 -> 41. Now resting 60 and 210 a week -> 52.
      final fitness = estimateCardioFitness(
        [
          for (var d = 14; d < 42; d++) active(d, 66, 0),
          for (var d = 0; d < 14; d++) active(d, 60, 60),
        ],
        today,
        1996,
        body: man,
      )!;
      expect(fitness.value, 52);
      expect(fitness.change, 11);
      expect(fitness.since, DateTime.utc(2026, 11, 16));
    });

    test("activity levels follow the paper's minutes a week", () {
      expect(activityPoints(0), 0);
      expect(activityPoints(9), 0);
      expect(activityPoints(10), 0.32);
      expect(activityPoints(20), 1.06);
      expect(activityPoints(60), 1.76);
      expect(activityPoints(180), 1.76);
      expect(activityPoints(181), 3.03);
    });
  });

  group('norm level', () {
    final fitbit = CardioFitness(
      value: 42,
      date: DateTime.utc(2026, 11, 10),
      level: 'Good',
      change: 1.5,
      since: DateTime.utc(2026, 10, 23),
    );

    test('replaces Fitbit\'s level with the test norms', () {
      final fitness = withNormLevel(fitbit, 30, Sex.female);
      expect(fitness.level, 'Excellent');
      expect(fitness.value, 42);
      expect(fitness.change, 1.5);
      expect(fitness.since, DateTime.utc(2026, 10, 23));
      expect(fitness.source, FitnessSource.fitbit);
    });

    test('keeps Fitbit\'s level without an age or sex', () {
      expect(withNormLevel(fitbit, null, Sex.male).level, 'Good');
      expect(withNormLevel(fitbit, 30, null).level, 'Good');
    });

    test('leaves a test result as it was saved', () {
      final test = CardioFitness(
        value: 42,
        date: DateTime.utc(2026, 11, 10),
        level: 'Good',
        source: FitnessSource.test,
      );
      expect(withNormLevel(test, 30, Sex.female).level, 'Good');
    });
  });
}

DailyMetrics active(int daysAgo, double restingHr, int? activeZoneMin) => DailyMetrics(
  date: DateTime(2026, 11, 30 - daysAgo),
  restingHr: restingHr,
  activeZoneMin: activeZoneMin,
);
