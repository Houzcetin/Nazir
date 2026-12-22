import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/features/trends/domain/sleep_trends.dart';
import 'package:wearable_companion/features/trends/trends_screen.dart';

import 'support/fake_repositories.dart';
import 'support/stage5_harness.dart';

final today = civilDate(testToday);
final shortNight = today.subtract(const Duration(days: 2));

/// 60 nights in bed 23:00–06:40 with 80 min deep. The last 7 have 60 min
/// deep, and the night two days ago is short (300 min) from 01:00.
List<DailyMetrics> sleepRows() => [
  for (var ago = 59; ago >= 0; ago--)
    () {
      final date = today.subtract(Duration(days: ago));
      final short = date == shortNight;
      return DailyMetrics(
        date: date,
        sleepMinutes: short ? 300 : 430,
        deepMin: ago < 7 ? 60 : 80,
        remMin: 100,
        lightMin: short ? 110 : 250,
        awakeMin: 30,
        bedtime: DateTime(date.year, date.month, date.day - (short ? 0 : 1), short ? 1 : 23),
        wakeTime: DateTime(date.year, date.month, date.day, 6, 40),
        restingHr: 60,
        steps: 8000,
      );
    }(),
];

void main() {
  group('clock across midnight', () {
    test('minutes after noon and back', () {
      expect(minutesAfterNoon(DateTime(2026, 1, 1, 23, 10)), 670);
      expect(minutesAfterNoon(DateTime(2026, 1, 2, 0, 40)), 760);
      expect(minutesAfterNoon(DateTime(2026, 1, 2, 6, 52)), 1132);
      expect(clockFromNoon(670), '23:10');
      expect(clockFromNoon(760), '00:40');
    });
  });

  group('stage averages', () {
    test('the week against the 28 nights before its last date', () {
      final stages = stageAverages(sleepRows(), today.subtract(const Duration(days: 6)), today);
      expect(stages.map((s) => s.stage), stageOrder);
      final deep = stages.first;
      expect(deep.minutes, 60);
      expect(deep.usual, 80);
      expect(deep.changed, isTrue);
      final rem = stages[1];
      expect(rem.changed, isFalse);
    });

    test('no stage data means no averages', () {
      final rows = [
        for (var i = 0; i < 10; i++)
          DailyMetrics(date: today.subtract(Duration(days: i)), sleepMinutes: 420),
      ];
      expect(stageAverages(rows, today.subtract(const Duration(days: 6)), today), isEmpty);
    });

    test('a changed stage needs 5 minutes or 10%', () {
      expect(const StageComparison(stage: SleepStage.awake, minutes: 34, usual: 30).changed, isFalse);
      expect(const StageComparison(stage: SleepStage.awake, minutes: 35, usual: 30).changed, isTrue);
      expect(const StageComparison(stage: SleepStage.light, minutes: 230, usual: 250).changed, isFalse);
      expect(const StageComparison(stage: SleepStage.light, minutes: 225, usual: 250).changed, isTrue);
    });

    test('one night against its own previous 28 nights', () {
      final rows = sleepRows();
      final night = rows.firstWhere((r) => civilDate(r.date) == shortNight);
      final light = nightStages(rows, night).firstWhere((s) => s.stage == SleepStage.light);
      expect(light.minutes, 110);
      expect(light.usual, 250);
    });
  });

  group('bed and wake times', () {
    test('averages, spread and late nights', () {
      final timing = timingSummary(sleepRows(), today.subtract(const Duration(days: 6)), today)!;
      expect(timing.nights, hasLength(7));
      expect(timing.usualBed, 660);
      expect(timing.wake, 1120);
      expect(timing.wakeSpread, 0);
      expect(timing.bed, closeTo((6 * 660 + 780) / 7, 0.01));
      expect(timing.isLate(780), isTrue);
      expect(timing.isLate(700), isFalse);
    });
  });

  group('Trends › Sleep', () {
    Future<void> openSleep(WidgetTester tester, List<DailyMetrics> rows) async {
      await startStage5(tester, screen: const TrendsScreen(),
        health: FakeHealthRepository(rows: rows));
    }

    List<BarChartRodData> rods(WidgetTester tester) => [
      for (final group in tester.widget<BarChart>(find.byType(BarChart)).data.barGroups)
        ...group.barRods,
    ];

    testWidgets('defaults to Total and switches to stacked stages', (tester) async {
      await openSleep(tester, sleepRows());
      expect(find.byKey(const Key('sleep-chart-mode')), findsOneWidget);
      expect(rods(tester).every((rod) => rod.rodStackItems.isEmpty), isTrue);
      await tester.tap(find.text('Stages'));
      await tester.pumpAndSettle();
      final stacked = rods(tester);
      expect(stacked.every((rod) => rod.rodStackItems.length == 3), isTrue);
      // The stack fills the bar: its top is the night's total.
      for (final rod in stacked) {
        expect(rod.rodStackItems.last.toY, closeTo(rod.toY, 0.001));
      }
      expect(find.text('Deep'), findsWidgets);
    });

    testWidgets('shows stage averages and bed and wake times', (tester) async {
      await openSleep(tester, sleepRows());
      await tester.scrollUntilVisible(find.byKey(const Key('bed-wake-card')), 300);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sleep-stages-card')), findsOneWidget);
      expect(find.text('↓ 20 min'), findsOneWidget);
      expect(find.text('06:40'), findsOneWidget);
      expect(find.text('varies ±0 min'), findsOneWidget);
      expect(find.textContaining('later than your usual 23:00'), findsOneWidget);
    });

    testWidgets('a night outside the usual range opens its detail', (tester) async {
      await openSleep(tester, sleepRows());
      final row = find.textContaining(RegExp(r'^\w{3} \d+ \w{3}$'));
      await tester.scrollUntilVisible(row.first, 300);
      await tester.pumpAndSettle();
      await tester.tap(row.first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('night-sheet')), findsOneWidget);
      expect(find.textContaining('130 min below typical'), findsOneWidget);
      expect(find.text('Bedtime was 120 min later than your usual 23:00.'), findsOneWidget);
      expect(find.text('Ask the coach about this night'), findsOneWidget);
    });

    testWidgets('without stage data there is no switch or stages card', (tester) async {
      await openSleep(tester, [
        for (var i = 0; i < 40; i++)
          DailyMetrics(date: today.subtract(Duration(days: i)), sleepMinutes: 420),
      ]);
      expect(find.byKey(const Key('sleep-chart-mode')), findsNothing);
      expect(find.byKey(const Key('sleep-stages-card')), findsNothing);
      expect(find.byKey(const Key('bed-wake-card')), findsNothing);
    });

    testWidgets('small screen with large text does not overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openSleep(tester, sleepRows());
      await tester.tap(find.text('Stages'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  });
}
