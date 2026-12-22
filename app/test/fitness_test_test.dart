import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/theme.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/data/fitness_test_repository.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/fitness_test/domain/fitness_tests.dart';
import 'package:wearable_companion/features/today/domain/cardio_fitness.dart';
import 'package:wearable_companion/features/today/today_screen.dart';

import 'support/fake_repositories.dart';

class _FailingRepository extends InMemoryFitnessTestRepository {
  @override
  Future<void> saveTest(String userId, FitnessTest test) async =>
      throw Exception('offline');
}

void main() {
  group('formulas', () {
    test('12-minute run uses Cooper', () {
      expect(roundedVo2(cooperVo2(2400)), 42.4);
      expect(roundedVo2(cooperVo2(3000)), 55.8);
    });
    test('2.4 km run uses the 1.5-mile formula', () {
      expect(roundedVo2(run2400Vo2(720)), 43.8);
    });
    test('1.6 km walk uses Rockport', () {
      final vo2 = walk1600Vo2(
        seconds: 900, heartRate: 130, weightKg: 75, age: 30, sex: Sex.male,
      );
      expect(roundedVo2(vo2), 45.5);
      final woman = walk1600Vo2(
        seconds: 900, heartRate: 130, weightKg: 75, age: 30, sex: Sex.female,
      );
      expect(vo2 - woman, closeTo(6.315, 1e-9));
    });
    test('unbelievable values are dropped', () {
      expect(roundedVo2(cooperVo2(800)), isNull);
      expect(roundedVo2(double.nan), isNull);
      expect(roundedVo2(95), isNull);
    });
  });

  group('input', () {
    const input = TestInput(
      distanceM: 2450, runSeconds: 660, walkSeconds: 900, heartRate: 132,
      weightKg: 70, age: 28, sex: null,
    );
    test('runs give a value without a sex, the walk does not', () {
      expect(input.vo2For(FitnessTestKind.run12min), 43.5);
      expect(input.vo2For(FitnessTestKind.walk1600m), isNull);
      expect(input.toTest(FitnessTestKind.run12min, testToday), isNull);
    });
    test('a saved row keeps only the inputs its kind used', () {
      final run = input.copyWith(sex: Sex.female).toTest(FitnessTestKind.run12min, testToday)!;
      expect(run.toInsert('u'), {
        'user_id': 'u', 'kind': 'run_12min', 'tested_on': '2026-11-12',
        'sex': 'female', 'vo2_max': 43.5, 'distance_m': 2450, 'age': 28,
      });
      final walk = input.copyWith(sex: Sex.male).toTest(FitnessTestKind.walk1600m, testToday)!;
      expect(walk.toInsert('u'), containsPair('heart_rate', 132));
      expect(walk.toInsert('u'), containsPair('weight_kg', 70.0));
      expect(walk.toInsert('u'), containsPair('duration_s', 900));
      expect(walk.toInsert('u').containsKey('distance_m'), isFalse);
    });
    test('rows round-trip and unknown kinds are skipped', () {
      final row = FitnessTest.fromJson({
        'id': 'a', 'kind': 'run_2400m', 'tested_on': '2026-11-01', 'sex': 'male',
        'vo2_max': 47.4, 'duration_s': 660, 'age': 30,
      })!;
      expect([row.kind, row.testedOn, row.durationS, row.vo2Max],
          [FitnessTestKind.run2400m, civilDate(DateTime(2026, 11, 1)), 660, 47.4]);
      expect(FitnessTest.fromJson({
        'kind': 'swim', 'tested_on': '2026-11-01', 'sex': 'male', 'vo2_max': 40,
      }), isNull);
    });
  });

  group('levels', () {
    test('bands follow age and sex', () {
      final man = LevelBands.forPerson(34, Sex.male);
      expect(man.ageGroup, '30–39');
      expect(man.cuts, [34.8, 40.3, 44.9, 50.9]);
      expect(man.levelOf(43.5), FitnessLevel.good);
      expect(man.levelOf(30), FitnessLevel.poor);
      expect(man.levelOf(60), FitnessLevel.excellent);
      expect(LevelBands.forPerson(34, Sex.female).levelOf(43.5), FitnessLevel.excellent);
      expect(LevelBands.forPerson(16, Sex.male).ageGroup, '20–29');
      expect(LevelBands.forPerson(85, Sex.female).ageGroup, '70+');
    });
    test('positions put each band in its own fifth', () {
      final bands = LevelBands.forPerson(34, Sex.male);
      expect(bands.position(0), 0);
      expect(bands.position(100), 1);
      expect(bands.position(34.8), closeTo(0.2, 1e-9));
      expect(bands.position(50.9), closeTo(0.8, 1e-9));
    });
  });

  group('latest test', () {
    FitnessTest run(int daysAgo, double vo2) => FitnessTest(
      kind: FitnessTestKind.run12min,
      testedOn: testToday.subtract(Duration(days: daysAgo)),
      sex: Sex.male,
      vo2Max: vo2,
      distanceM: 2400,
      age: 30,
    );
    test('compares with the test before it', () {
      final fitness = latestTestFitness([run(3, 44), run(50, 41.2)], testToday)!;
      expect([fitness.value, fitness.change, fitness.since, fitness.level],
          [44, 2.8, civilDate(DateTime(2026, 9, 23)), 'Good']);
      expect(fitness.source, FitnessSource.test);
    });
    test('old tests no longer count', () {
      expect(latestTestFitness([run(maxTestAgeDays + 1, 44)], testToday), isNull);
      expect(latestTestFitness([], testToday), isNull);
    });
  });

  Future<InMemoryFitnessTestRepository> showToday(
    WidgetTester tester, {
    List<FitnessTest> tests = const [],
    InMemoryFitnessTestRepository? repository,
    int? birthYear = 1996,
    double? weightKg,
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final auth = FakeAuthRepository();
    addTearDown(auth.close);
    final repo = repository ?? InMemoryFitnessTestRepository(tests);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(
            FakeProfileRepository(birthYear: birthYear, weightKg: weightKg),
          ),
          healthRepositoryProvider.overrideWithValue(FakeHealthRepository(rows: history())),
          fitnessTestRepositoryProvider.overrideWithValue(repo),
          todayDateProvider.overrideWithValue(testToday),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: TodayScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('cardio-fitness-card')), 200);
    return repo;
  }

  Future<void> openTests(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('fitness-test-prompt')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-prompt')));
    await tester.pumpAndSettle();
  }

  testWidgets('the rough estimate offers a test; the whole flow saves one', (tester) async {
    final repo = await showToday(tester);
    expect(find.text('Measure it with a fitness test'), findsOneWidget);
    await openTests(tester);

    // The sheet lists the three tests, in kilometres.
    expect(find.text('12-minute run'), findsOneWidget);
    expect(find.text('2.4 km run'), findsOneWidget);
    expect(find.text('1.6 km walk'), findsOneWidget);
    expect(find.text('RECOMMENDED'), findsOneWidget);
    await tester.tap(find.byKey(const Key('test-option-run_12min')));
    await tester.pumpAndSettle();

    expect(find.text('COOPER TEST'), findsOneWidget);
    expect(find.text("WHAT YOU'LL DO"), findsOneWidget);
    await tester.tap(find.byKey(const Key('fitness-test-done')));
    await tester.pumpAndSettle();

    // No sex chosen yet: no level and no result.
    expect(find.text('Choose woman or man above'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('fitness-test-see-result'))).onPressed,
      isNull,
    );
    expect(find.text('42.4'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('43.5'), findsOneWidget);
    await tester.tap(find.text('Man'));
    await tester.pumpAndSettle();
    expect(find.text('Good for your age'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fitness-test-see-result')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('fitness-test-result-value'))).data,
      '43.5',
    );
    expect(find.text('men aged 30–39'), findsOneWidget);
    // Age 30, resting heart rate 60: the estimate was 48.
    expect(find.text('4.5 below your rough estimate'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fitness-test-save')));
    await tester.pumpAndSettle();
    final saved = await repo.fetchTests('u');
    expect(saved.single.vo2Max, 43.5);
    expect(saved.single.distanceM, 2450);
    expect(saved.single.sex, Sex.male);
    expect(find.text('Saved. Cardio fitness now shows your test.'), findsOneWidget);

    // Today now shows the test.
    expect(find.text('43.5 ml/kg/min'), findsOneWidget);
    expect(find.text('Down 4.5 from the rough estimate'), findsOneWidget);
    expect(find.text('VO2 max · Your test · 12-minute run · Good'), findsOneWidget);
    expect(find.text('Test again from Thu 24 Dec'), findsOneWidget);
  });

  testWidgets('back steps through the flow before leaving it', (tester) async {
    await showToday(tester);
    await openTests(tester);
    await tester.tap(find.byKey(const Key('test-option-walk_1600m')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-done')));
    await tester.pumpAndSettle();
    // The walk asks for time, heart rate and weight; the age comes from Settings.
    expect(find.byKey(const Key('field-heart-rate')), findsOneWidget);
    expect(find.byKey(const Key('field-weight')), findsOneWidget);
    expect(find.byKey(const Key('field-age')), findsNothing);
    await tester.tap(find.byKey(const Key('fitness-test-back')));
    await tester.pumpAndSettle();
    expect(find.text('ROCKPORT WALK TEST'), findsOneWidget);
    await tester.tap(find.byKey(const Key('fitness-test-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cardio-fitness-card')), findsOneWidget);
    expect(find.text('ROCKPORT WALK TEST'), findsNothing);
  });

  testWidgets('the walk starts from the weight saved in Settings', (tester) async {
    await showToday(tester, weightKg: 61.3);
    await openTests(tester);
    await tester.tap(find.byKey(const Key('test-option-walk_1600m')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-done')));
    await tester.pumpAndSettle();
    // 61.3 kg, on the form's half-kilo steps.
    expect(
      find.descendant(
        of: find.byKey(const Key('field-weight')),
        matching: find.text('61.5 kg', findRichText: true),
      ),
      findsOneWidget,
    );
  });

  testWidgets('without a birth year the form asks for an age', (tester) async {
    // A test from earlier keeps the card visible and fills in the sex.
    await showToday(tester, birthYear: null, tests: [
      FitnessTest(
        kind: FitnessTestKind.run2400m,
        testedOn: testToday.subtract(const Duration(days: 60)),
        sex: Sex.female,
        vo2Max: 38,
        durationS: 800,
        age: 41,
      ),
    ]);
    expect(find.text('Time to test again'), findsOneWidget);
    await openTests(tester);
    await tester.tap(find.byKey(const Key('test-option-run_2400m')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field-age')), findsOneWidget);
    expect(find.text('41 years'), findsOneWidget);
    expect(find.text('12:00 min'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('fitness-test-see-result'))).onPressed,
      isNotNull,
    );
  });

  testWidgets('a failed save stays on the result', (tester) async {
    await showToday(tester, repository: _FailingRepository());
    await openTests(tester);
    await tester.tap(find.byKey(const Key('test-option-run_12min')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Woman'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-see-result')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-save')));
    await tester.pumpAndSettle();
    expect(find.text('Could not save. Check your connection and try again.'), findsOneWidget);
    expect(find.byKey(const Key('fitness-test-save')), findsOneWidget);
  });

  test('a test row with an unknown date is skipped', () {
    expect(FitnessTest.fromJson({
      'kind': 'run_12min', 'tested_on': 'soon', 'sex': 'male', 'vo2_max': 40,
    }), isNull);
  });
}
