import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wearable_companion/core/theme.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/today/domain/readiness.dart';
import 'package:wearable_companion/features/today/domain/usual.dart';
import 'package:wearable_companion/features/today/today_screen.dart';

import 'support/fake_repositories.dart';

/// 35 steady days (sleep 450 min, resting HR 60, HRV 45), then today.
/// [strained] earlier days (yesterday first) get resting HR 66 and HRV 35.
List<DailyMetrics> rows({
  int? sleep = 450,
  double? heart = 60,
  double? hrv = 45,
  int strained = 0,
}) => [
  for (var ago = 35; ago >= 1; ago--)
    DailyMetrics(
      date: testToday.subtract(Duration(days: ago)),
      sleepMinutes: 450,
      restingHr: ago <= strained ? 66 : 60,
      hrvMs: ago <= strained ? 35 : 45,
      steps: 8000,
    ),
  DailyMetrics(
    date: testToday,
    sleepMinutes: sleep,
    restingHr: heart,
    hrvMs: hrv,
    steps: 8000,
  ),
];

Readiness? readinessFor(List<DailyMetrics> data) =>
    assessReadiness(calculateUsual(data, testToday));

void main() {
  group('readiness', () {
    test('all signals in the usual range is good to go', () {
      final readiness = readinessFor(rows())!;
      expect(readiness.level, ReadinessLevel.good);
      expect(readiness.offCount, 0);
      expect(readiness.knownCount, 3);
    });

    test('one signal off is a normal day', () {
      final readiness = readinessFor(rows(sleep: 400))!;
      expect(readiness.level, ReadinessLevel.normal);
      expect(readiness.firstOff!.kind, ReadinessSignalKind.sleep);
    });

    test('two or three signals off means take it easier', () {
      expect(readinessFor(rows(sleep: 380, heart: 66))!.level, ReadinessLevel.easier);
      final all = readinessFor(rows(sleep: 380, heart: 66, hrv: 35))!;
      expect(all.level, ReadinessLevel.easier);
      expect(all.offCount, 3);
    });

    test('changes in the restful direction never count as off', () {
      final readiness = readinessFor(rows(sleep: 540, heart: 54, hrv: 60))!;
      expect(readiness.level, ReadinessLevel.good);
      expect(
        readiness.signals.map((s) => s.metric.status),
        everyElement(UsualStatus.changed),
      );
    });

    test('HRV needs at least 3 ms or 10% to leave the usual range', () {
      expect(readinessFor(rows(hrv: 41))!.offCount, 0);
      expect(readinessFor(rows(hrv: 40))!.offCount, 1);
    });

    test('needs two comparable signals', () {
      expect(readinessFor(rows(heart: null, hrv: null)), isNull);
      expect(readinessFor(rows(hrv: null))!.knownCount, 2);
    });
  });

  group('multi-day load', () {
    test('three strained days in a row ending today', () {
      final streak = detectLoadStreak(
        rows(heart: 66, hrv: 35, strained: 2),
        testToday,
      )!;
      expect(streak.days, 3);
      expect(streak.dates.last, civilDate(testToday));
      expect(streak.restingHr.last, 66);
      expect(streak.hrv.first, 45);
      expect(streak.restingHrToday.low, isNotNull);
    });

    test('two days, or a normal today, is not a streak', () {
      expect(detectLoadStreak(rows(heart: 66, hrv: 35, strained: 1), testToday), isNull);
      expect(detectLoadStreak(rows(strained: 3), testToday), isNull);
    });

    test('both signals must be off on each day', () {
      expect(detectLoadStreak(rows(heart: 66, hrv: 45, strained: 2), testToday), isNull);
    });
  });

  group('Today', () {
    Future<void> showToday(WidgetTester tester, List<DailyMetrics> data) async {
      SharedPreferences.setMockInitialValues({});
      final auth = FakeAuthRepository();
      addTearDown(auth.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendConfiguredProvider.overrideWithValue(true),
            authRepositoryProvider.overrideWithValue(auth),
            profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
            healthRepositoryProvider.overrideWithValue(FakeHealthRepository(rows: data)),
            todayDateProvider.overrideWithValue(testToday),
          ],
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            home: const TodayScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the readiness card with each signal', (tester) async {
      await showToday(tester, rows(sleep: 380, heart: 66));
      expect(find.byKey(const Key('readiness-card')), findsOneWidget);
      expect(find.text('Take it easier today'), findsOneWidget);
      expect(find.text('2 of 3 signals off'), findsOneWidget);
      expect(find.text('↓ 70 min'), findsOneWidget);
      expect(find.text('↑ 6 bpm'), findsOneWidget);
      expect(find.text('✓ usual'), findsOneWidget);
      expect(find.text('Ask the coach why'), findsOneWidget);
      expect(find.byKey(const Key('load-card')), findsNothing);
    });

    testWidgets('good to go has no coach button', (tester) async {
      await showToday(tester, rows());
      expect(find.text('Good to go'), findsOneWidget);
      expect(find.text('All signals in your usual range'), findsOneWidget);
      expect(find.text('Ask the coach why'), findsNothing);
    });

    testWidgets('the load card appears and can be hidden for today', (tester) async {
      await showToday(tester, rows(heart: 66, hrv: 35, strained: 2));
      final card = find.byKey(const Key('load-card'));
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      expect(find.text('Your body is under more load'), findsOneWidget);
      expect(find.text('LAST 3 DAYS'), findsOneWidget);
      await tester.tap(find.byTooltip('Hide for today'));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('load_card_hidden_on'), '2026-11-12');
    });

    testWidgets('small screen with large text does not overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await showToday(tester, rows(sleep: 380, heart: 66, hrv: 35, strained: 2));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -1400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
