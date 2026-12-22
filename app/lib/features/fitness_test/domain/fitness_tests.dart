import '../../../data/fitness_test_repository.dart';

/// VO2 max (ml/kg/min) for a 12-minute run of [metres] (Cooper 1968).
double cooperVo2(int metres) => (metres - 504.9) / 44.73;

/// VO2 max for a 2.4 km run in [seconds]: the 1.5-mile run formula
/// (George et al. 1993); 1.5 miles is 2.41 km, close enough for a field test.
double run2400Vo2(int seconds) => 483 / (seconds / 60) + 3.5;

/// VO2 max for a brisk 1.6 km walk: the Rockport walk test (Kline et al. 1987).
double walk1600Vo2({
  required int seconds,
  required int heartRate,
  required double weightKg,
  required int age,
  required Sex sex,
}) =>
    132.853 -
    0.0769 * weightKg * 2.20462 -
    0.3877 * age +
    6.315 * (sex == Sex.male ? 1 : 0) -
    3.2649 * (seconds / 60) -
    0.1565 * heartRate;

/// Values outside this range are not believable from a field test.
const minVo2 = 10.0, maxVo2 = 90.0;

/// One decimal, or null when the value is not believable.
double? roundedVo2(double value) {
  if (value.isNaN || value < minVo2 || value > maxVo2) return null;
  return (value * 10).round() / 10;
}

/// What someone entered for one test, before it is saved.
class TestInput {
  const TestInput({
    required this.distanceM,
    required this.runSeconds,
    required this.walkSeconds,
    required this.heartRate,
    required this.weightKg,
    required this.age,
    required this.sex,
  });
  final int distanceM, runSeconds, walkSeconds, heartRate, age;
  final double weightKg;
  final Sex? sex;

  TestInput copyWith({
    int? distanceM,
    int? runSeconds,
    int? walkSeconds,
    int? heartRate,
    double? weightKg,
    int? age,
    Sex? sex,
  }) => TestInput(
    distanceM: distanceM ?? this.distanceM,
    runSeconds: runSeconds ?? this.runSeconds,
    walkSeconds: walkSeconds ?? this.walkSeconds,
    heartRate: heartRate ?? this.heartRate,
    weightKg: weightKg ?? this.weightKg,
    age: age ?? this.age,
    sex: sex ?? this.sex,
  );

  /// VO2 max for [kind], or null without a sex for the walk, or when the
  /// result is not believable.
  double? vo2For(FitnessTestKind kind) => switch (kind) {
    FitnessTestKind.run12min => roundedVo2(cooperVo2(distanceM)),
    FitnessTestKind.run2400m => roundedVo2(run2400Vo2(runSeconds)),
    FitnessTestKind.walk1600m => sex == null
        ? null
        : roundedVo2(walk1600Vo2(
            seconds: walkSeconds,
            heartRate: heartRate,
            weightKg: weightKg,
            age: age,
            sex: sex!,
          )),
  };

  /// The row to save, or null when the VO2 max or the sex is missing.
  FitnessTest? toTest(FitnessTestKind kind, DateTime testedOn) {
    final vo2 = vo2For(kind);
    if (vo2 == null || sex == null) return null;
    final walk = kind == FitnessTestKind.walk1600m;
    return FitnessTest(
      kind: kind,
      testedOn: testedOn,
      sex: sex!,
      vo2Max: vo2,
      distanceM: kind == FitnessTestKind.run12min ? distanceM : null,
      durationS: switch (kind) {
        FitnessTestKind.run12min => null,
        FitnessTestKind.run2400m => runSeconds,
        FitnessTestKind.walk1600m => walkSeconds,
      },
      heartRate: walk ? heartRate : null,
      weightKg: walk ? weightKg : null,
      age: age,
    );
  }
}

enum FitnessLevel {
  poor('Poor'),
  fair('Fair'),
  good('Good'),
  veryGood('Very good'),
  excellent('Excellent');

  const FitnessLevel(this.label);
  final String label;
}

/// Median VO2 max by decade of age (20s to 70s and up), from treadmill tests
/// in the FRIEND registry (Kaminsky et al. 2015). Rounded.
const _maleMedians = [48.0, 42.4, 37.8, 32.6, 28.2, 24.4];
const _femaleMedians = [37.6, 30.9, 27.4, 23.6, 20.4, 18.3];

/// Band edges as a share of the median: roughly the 20th, 40th, 60th and
/// 80th percentiles.
const _bandFactors = [0.82, 0.95, 1.06, 1.2];

/// Where one result sits for a given age and sex.
class LevelBands {
  const LevelBands(this.cuts, this.ageGroup);

  /// Lower edges of Fair, Good, Very good and Excellent.
  final List<double> cuts;

  /// "30–39", or "70+".
  final String ageGroup;

  factory LevelBands.forPerson(int age, Sex sex) {
    final decade = ((age.clamp(20, 79) - 20) ~/ 10).clamp(0, 5);
    final median = (sex == Sex.male ? _maleMedians : _femaleMedians)[decade];
    final start = 20 + decade * 10;
    return LevelBands(
      [for (final factor in _bandFactors) (median * factor * 10).round() / 10],
      decade == 5 ? '70+' : '$start–${start + 9}',
    );
  }

  FitnessLevel levelOf(double vo2) =>
      FitnessLevel.values[cuts.where((cut) => vo2 >= cut).length];

  /// Ends of the scale drawn under a result.
  double get scaleMin => cuts.first - (cuts[1] - cuts.first) * 2;
  double get scaleMax => cuts.last + (cuts.last - cuts[2]) * 2;

  /// [vo2] as 0–1 along the scale, where each band takes a fifth.
  double position(double vo2) {
    final edges = [scaleMin, ...cuts, scaleMax];
    if (vo2 <= edges.first) return 0;
    if (vo2 >= edges.last) return 1;
    final band = cuts.where((cut) => vo2 >= cut).length;
    final low = edges[band], high = edges[band + 1];
    return (band + (vo2 - low) / (high - low)) / 5;
  }
}

/// Words and limits for one kind of test.
class TestGuide {
  const TestGuide({
    required this.kind,
    required this.title,
    required this.kicker,
    required this.summary,
    required this.about,
    required this.meta,
    required this.chips,
    required this.steps,
  });
  final FitnessTestKind kind;
  final String title, kicker, summary, about, meta;
  final List<String> chips, steps;
}

const testGuides = [
  TestGuide(
    kind: FitnessTestKind.run12min,
    title: '12-minute run',
    kicker: 'Cooper test',
    summary: 'Run as far as you can in 12 minutes.',
    about: 'Run as far as you can in 12 minutes. The best choice if you can '
        'run for that long.',
    meta: 'Cooper test · about 25 min',
    chips: ['About 25 min', 'Any watch or app', 'Flat route'],
    steps: [
      'Find a flat route you can measure: a 400 m track is ideal.',
      'Warm up for 10 minutes with easy jogging.',
      'Start your watch or running app and run as far as you can in 12 '
          'minutes. A steady pace beats a fast start.',
      'Note the distance when the 12 minutes are up.',
    ],
  ),
  TestGuide(
    kind: FitnessTestKind.run2400m,
    title: '2.4 km run',
    kicker: '2.4 km run test',
    summary: 'Run 2.4 km as fast as you can.',
    about: 'Run 2.4 km as fast as you can. Good if you prefer a fixed '
        'distance to a fixed time.',
    meta: '6 track laps · 20–30 min',
    chips: ['20–30 min', 'Any watch or app', 'Track: 6 laps'],
    steps: [
      'Measure 2.4 km on a track (6 laps) or a flat route.',
      'Warm up for 10 minutes with easy jogging.',
      'Run the distance as fast as you can hold.',
      'Note your time at the finish.',
    ],
  ),
  TestGuide(
    kind: FitnessTestKind.walk1600m,
    title: '1.6 km walk',
    kicker: 'Rockport walk test',
    summary: 'Walk 1.6 km briskly, then check your heart rate.',
    about: 'Walk 1.6 km as fast as you can, without running. The gentlest '
        'test, and a good start if running is hard.',
    meta: 'Rockport · gentlest · about 20 min',
    chips: ['About 20 min', 'Heart rate at the end', 'Gentlest'],
    steps: [
      'Find a flat 1.6 km route: 4 laps of a track.',
      'Walk it as fast as you can without breaking into a run.',
      'At the finish, note your time.',
      'Right away, note your heart rate from your watch, or count your pulse '
          'for 15 seconds and multiply by 4.',
    ],
  ),
];

TestGuide guideFor(FitnessTestKind kind) =>
    testGuides.firstWhere((guide) => guide.kind == kind);

/// VO2 max moves slowly; a retest sooner shows mostly noise.
const retestAfterDays = 42;

/// "12:05" for 725 seconds.
String minutesSeconds(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
