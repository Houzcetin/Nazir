import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/demo/demo_data.dart';
import 'package:wearable_companion/core/theme.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/features/today/widgets/sleep_stages.dart';

void main() {
  group('SleepSegment.listFromJson', () {
    test('reads segments and sorts them by start', () {
      final segments = SleepSegment.listFromJson([
        {'start': '2026-11-11T01:00:00Z', 'end': '2026-11-11T02:00:00Z', 'stage': 'rem'},
        {'start': '2026-11-10T23:00:00Z', 'end': '2026-11-11T01:00:00Z', 'stage': 'deep'},
      ])!;
      expect(segments.map((s) => s.stage), [SleepStage.deep, SleepStage.rem]);
      expect(segments.first.duration, const Duration(hours: 2));
    });

    test('null, empty or any damaged item gives no timeline', () {
      expect(SleepSegment.listFromJson(null), isNull);
      expect(SleepSegment.listFromJson([]), isNull);
      for (final bad in [
        {'start': 'x', 'end': '2026-11-11T02:00:00Z', 'stage': 'rem'},
        {'start': '2026-11-11T02:00:00Z', 'end': '2026-11-11T02:00:00Z', 'stage': 'rem'},
        {'start': '2026-11-11T01:00:00Z', 'end': '2026-11-11T02:00:00Z', 'stage': 'asleep'},
        'rem',
      ]) {
        expect(SleepSegment.listFromJson([
          {'start': '2026-11-10T23:00:00Z', 'end': '2026-11-11T01:00:00Z', 'stage': 'deep'},
          bad,
        ]), isNull);
      }
    });
  });

  test('demo nights are continuous and their totals match the timeline', () {
    final bed = DateTime(2026, 12, 8, 23, 20);
    final stages = demoSleepStages(bed, 385, awake: 36);
    expect(stages.first.start, bed);
    for (var i = 1; i < stages.length; i++) {
      expect(stages[i].start, stages[i - 1].end);
    }
    int minutes(SleepStage stage) => stages
        .where((s) => s.stage == stage)
        .fold(0, (sum, s) => sum + s.duration.inMinutes);
    expect(minutes(SleepStage.awake), 36);
    expect(minutes(SleepStage.deep) + minutes(SleepStage.light) + minutes(SleepStage.rem), 385);
    expect(stages.last.end, bed.add(const Duration(minutes: 385 + 36)));
  });

  Future<void> pump(WidgetTester tester, DailyMetrics night) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: SleepStagesView(night: night)),
    ),
  );

  final bed = DateTime(2026, 12, 8, 23, 28);
  final wake = DateTime(2026, 12, 9, 6, 39);

  testWidgets('a night with a timeline shows the chart, bed and wake times and totals', (tester) async {
    final night = DailyMetrics(
      date: DateTime(2026, 12, 9),
      deepMin: 70,
      lightMin: 215,
      remMin: 100,
      awakeMin: 46,
      sleepStages: demoSleepStages(bed, 385, awake: 46),
    );
    await pump(tester, night);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('11:28 PM'), findsOneWidget);
    expect(find.text('6:39 AM'), findsOneWidget);
    expect(find.text('1h 10m'), findsOneWidget);
    expect(find.text('46m'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(SleepStagesView)).label,
      contains('Deep 1h 10m'),
    );
  });

  testWidgets('without a timeline it falls back to a stage bar and times', (tester) async {
    await pump(tester, DailyMetrics(
      date: DateTime(2026, 12, 9),
      deepMin: 70,
      lightMin: 215,
      remMin: 100,
      awakeMin: 46,
      bedtime: bed,
      wakeTime: wake,
    ));
    expect(find.text('Bed 11:28 PM · Woke 6:39 AM'), findsOneWidget);
    expect(find.text('3h 35m'), findsOneWidget);
    expect(find.text('Deep'), findsNothing, reason: 'lane labels belong to the timeline only');
  });

  testWidgets('a night with no stages or times shows nothing', (tester) async {
    await pump(tester, DailyMetrics(date: DateTime(2026, 12, 9), sleepMinutes: 400));
    expect(find.byType(Wrap), findsNothing);
    expect(find.textContaining('Bed'), findsNothing);
  });
}
