import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/theme.dart';
import 'package:wearable_companion/features/coach/widgets/answer_visual.dart';

Map<String, dynamic> dailyFacts({bool missing = false}) => {
  'tools': [
    {
      'name': 'get_daily_metrics',
      'input': {'start_date': '2026-11-27', 'end_date': '2026-12-03'},
      'result': {
        'days': [
          {'date': '2026-11-27', 'steps': 10941, 'sleep_minutes': 356},
          {'date': '2026-11-28', 'steps': 10788, 'sleep_minutes': 420},
          {'date': '2026-11-29', 'steps': 5611},
          if (!missing) {'date': '2026-11-30', 'steps': 1649},
          {'date': '2026-12-01', 'steps': 8321},
          {'date': '2026-12-02', 'steps': 8119, 'sleep_minutes': 508},
          {'date': '2026-12-03', 'steps': 4393},
        ],
      },
    },
  ],
};

Map<String, dynamic> compareFacts({bool enough = true}) => {
  'tools': [
    {
      'name': 'compare_periods',
      'input': {
        'metric': 'sleep_minutes',
        'a_start': '2026-11-26', 'a_end': '2026-12-02',
        'b_start': '2026-11-19', 'b_end': '2026-11-25',
      },
      'result': {
        'a': {'mean': 421, 'nights_with_data': 7},
        'b': {'mean': 424, 'nights_with_data': 7},
        'difference': -3,
        'enough_data': enough,
        'top_contributors': [
          {'date': '2026-12-02', 'value': 508, 'deviation': 84},
          {'date': '2026-11-27', 'value': 356, 'deviation': -68},
        ],
      },
    },
  ],
};

void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 360, child: child))),
    ));
    await tester.pumpAndSettle();
  }

  test('the chart follows the conversation, then falls back to data', () {
    final days = [
      for (final day in (dailyFacts()['tools'] as List).first['result']['days'] as List)
        day as Map,
    ];
    expect(chartMetric('How did I sleep?', days), 'sleep_minutes');
    expect(chartMetric('How many steps this week?', days), 'steps');
    expect(chartMetric('Tell me about my week', days), 'steps');
    expect(chartMetric('How was my heart rate?', days), 'steps', reason: 'no heart data');
    expect(chartMetric('anything', const []), isNull);
  });

  testWidgets('daily chart: one bar per day, highest and lowest labelled', (tester) async {
    await pump(tester, AnswerVisual(facts: dailyFacts(), question: 'How many steps?'));
    final chart = tester.widget<BarChart>(find.byType(BarChart));
    final groups = chart.data.barGroups;
    expect(groups, hasLength(7));
    final labelled = [for (final g in groups) if (g.showingTooltipIndicators.isNotEmpty) g.x];
    expect(labelled, [0, 3]);
    expect(
      find.bySemanticsLabel('Steps, 7 days, highest 10,941 steps on 27 Nov, lowest 1,649 steps on 30 Nov'),
      findsOneWidget,
    );
  });

  testWidgets('missing days stay as empty slots', (tester) async {
    await pump(tester, AnswerVisual(facts: dailyFacts(missing: true), question: 'steps'));
    final groups = tester.widget<BarChart>(find.byType(BarChart)).data.barGroups;
    expect(groups, hasLength(7));
    final empty = groups[3].barRods.single;
    expect(empty.toY, lessThan(400));
  });

  testWidgets('comparison card: both averages, the difference and the days that stood out', (tester) async {
    await pump(tester, AnswerVisual(facts: compareFacts()));
    expect(find.byKey(const Key('coach-compare-card')), findsOneWidget);
    expect(find.text('7 h 01'), findsOneWidget);
    expect(find.text('7 h 04'), findsOneWidget);
    expect(find.text('−3 min'), findsOneWidget);
    expect(find.text('2 Dec · 8h28'), findsOneWidget);
    expect(find.byType(BarChart), findsNothing);
  });

  testWidgets('comparison with too few days says so', (tester) async {
    await pump(tester, AnswerVisual(facts: compareFacts(enough: false)));
    expect(find.byKey(const Key('coach-compare-not-enough')), findsOneWidget);
    expect(find.byKey(const Key('coach-compare-difference')), findsNothing);
  });

  testWidgets('follow-up chips fill the input without sending', (tester) async {
    final filled = <String>[];
    await pump(tester, AnswerVisual(facts: dailyFacts(), question: 'steps', onFollowUp: filled.add));
    await tester.tap(find.text('Compare my steps with last week'));
    expect(filled, ['Compare my steps with last week']);
    expect(find.text('Show my steps this month'), findsOneWidget);
  });

  testWidgets('no tool facts, no picture', (tester) async {
    await pump(tester, const AnswerVisual(facts: {'tools': []}));
    expect(find.byType(BarChart), findsNothing);
    expect(find.byType(ActionChip), findsNothing);
  });

  testWidgets('fits a small screen with large text', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(1.6)),
        child: Scaffold(
          body: ListView(children: [
            SizedBox(width: 280, child: AnswerVisual(facts: compareFacts(), onFollowUp: (_) {})),
            SizedBox(width: 280, child: AnswerVisual(facts: dailyFacts(), question: 'steps', onFollowUp: (_) {})),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
