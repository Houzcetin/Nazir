import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme.dart';

/// The picture under a coach answer: a daily bar chart (get_daily_metrics) or a
/// two-period comparison (compare_periods), plus two follow-up questions.
///
/// Everything is drawn from the tool facts stored with the answer, never from
/// the answer text, so the picture can only show numbers the tools returned.
class AnswerVisual extends StatelessWidget {
  const AnswerVisual({
    super.key,
    required this.facts,
    this.answer = '',
    this.question = '',
    this.onFollowUp,
  });

  final Map<String, dynamic> facts;
  final String answer;
  final String question;

  /// Fills the coach input with a follow-up question. Null hides the chips.
  final ValueChanged<String>? onFollowUp;

  @override
  Widget build(BuildContext context) {
    final visual = AnswerVisualData.fromFacts(facts, '$question $answer');
    if (visual == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.m),
        switch (visual) {
          final DailyVisual daily => DailyChart(data: daily),
          final CompareVisual compare => CompareCard(data: compare),
        },
        if (onFollowUp != null) ...[
          const SizedBox(height: AppSpace.m),
          Wrap(
            spacing: AppSpace.s,
            runSpacing: AppSpace.s,
            children: [
              for (final followUp in visual.followUps)
                ActionChip(
                  key: ValueKey('follow-up-$followUp'),
                  label: Text(followUp),
                  shape: const StadiumBorder(),
                  labelStyle: Theme.of(context).textTheme.labelMedium,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onFollowUp!(followUp),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// What to draw for one answer, parsed from its stored tool facts.
sealed class AnswerVisualData {
  const AnswerVisualData(this.metric);
  final String metric;

  List<String> get followUps;

  /// A comparison wins over daily values when an answer used both tools.
  static AnswerVisualData? fromFacts(Map<String, dynamic> facts, String text) {
    final tools = facts['tools'];
    if (tools is! List) return null;
    final maps = [for (final tool in tools) if (tool is Map) tool];
    for (final tool in maps.reversed) {
      if (tool['name'] == 'compare_periods') {
        final compare = CompareVisual.parse(tool);
        if (compare != null) return compare;
      }
    }
    for (final tool in maps.reversed) {
      if (tool['name'] == 'get_daily_metrics') {
        final daily = DailyVisual.parse(tool, text);
        if (daily != null) return daily;
      }
    }
    return null;
  }
}

/// Metrics the chart can draw, in fallback order.
const chartMetrics = ['steps', 'sleep_minutes', 'resting_hr', 'hrv_ms', 'active_zone_min'];

/// Picks the metric the conversation is about, from the question and answer
/// words; otherwise the first metric with at least two values.
String? chartMetric(String text, List<Map<dynamic, dynamic>> days) {
  int count(String metric) => days.where((day) => day[metric] is num).length;
  final words = text.toLowerCase();
  final byWords = <String, List<String>>{
    'sleep_minutes': ['sleep', 'slept', 'night', 'bed'],
    'steps': ['step', 'walk', 'active', 'move'],
    'resting_hr': ['heart', 'bpm', 'pulse', 'resting'],
    'hrv_ms': ['hrv', 'variability'],
  };
  for (final entry in byWords.entries) {
    if (entry.value.any(words.contains) && count(entry.key) > 0) return entry.key;
  }
  for (final metric in chartMetrics) {
    if (count(metric) >= 2) return metric;
  }
  return null;
}

class DailyPoint {
  const DailyPoint(this.date, this.value);
  final DateTime date;
  final num? value;
}

class DailyVisual extends AnswerVisualData {
  DailyVisual(super.metric, this.points);
  final List<DailyPoint> points;

  Iterable<DailyPoint> get present => points.where((point) => point.value != null);
  DailyPoint get highest =>
      present.reduce((a, b) => b.value! > a.value! ? b : a);
  DailyPoint get lowest => present.reduce((a, b) => b.value! < a.value! ? b : a);

  static DailyVisual? parse(Map<dynamic, dynamic> tool, String text) {
    final input = _map(tool['input']);
    final result = _map(tool['result']);
    final rawDays = result['days'];
    if (rawDays is! List) return null;
    final days = [for (final day in rawDays) if (day is Map) day];
    final metric = chartMetric(text, days);
    if (metric == null) return null;
    final byDate = {
      for (final day in days)
        if (DateTime.tryParse('${day['date']}') case final date?) _day(date): day[metric],
    };
    final start = DateTime.tryParse('${input['start_date']}');
    final end = DateTime.tryParse('${input['end_date']}');
    final dates = <DateTime>[];
    if (start != null && end != null && !end.isBefore(start)) {
      for (var d = _day(start); !d.isAfter(_day(end)) && dates.length < 92;
          d = d.add(const Duration(days: 1))) {
        dates.add(d);
      }
    } else {
      dates.addAll(byDate.keys.toList()..sort());
    }
    final points = [
      for (final date in dates)
        DailyPoint(date, byDate[date] is num ? byDate[date] as num : null),
    ];
    if (points.where((point) => point.value != null).isEmpty) return null;
    return DailyVisual(metric, points);
  }

  String get semanticsLabel {
    final count = present.length;
    final label = '${metricName(metric)}, $count ${count == 1 ? 'day' : 'days'}';
    if (count < 2) return '$label, ${formatValue(metric, highest.value!)} on ${_dayLabel(highest.date)}';
    return '$label, highest ${formatValue(metric, highest.value!)} on ${_dayLabel(highest.date)}, '
        'lowest ${formatValue(metric, lowest.value!)} on ${_dayLabel(lowest.date)}';
  }

  @override
  List<String> get followUps => [
    'Compare my ${metricNoun(metric)} with last week',
    'Show my ${metricNoun(metric)} this month',
  ];
}

class CompareVisual extends AnswerVisualData {
  CompareVisual(
    super.metric, {
    required this.aMean,
    required this.bMean,
    required this.aRange,
    required this.bRange,
    required this.difference,
    required this.enoughData,
    required this.contributors,
  });
  final num? aMean, bMean, difference;
  final String aRange, bRange;
  final bool enoughData;
  final List<DailyPoint> contributors;

  static CompareVisual? parse(Map<dynamic, dynamic> tool) {
    final input = _map(tool['input']);
    final result = _map(tool['result']);
    final metric = input['metric'];
    if (metric is! String) return null;
    final a = _map(result['a'] ?? result['period_a']);
    final b = _map(result['b'] ?? result['period_b']);
    final aMean = a['mean'] is num ? a['mean'] as num : null;
    final bMean = b['mean'] is num ? b['mean'] as num : null;
    if (aMean == null && bMean == null) return null;
    final raw = result['top_contributors'];
    return CompareVisual(
      metric,
      aMean: aMean,
      bMean: bMean,
      aRange: _range(input['a_start'], input['a_end']),
      bRange: _range(input['b_start'], input['b_end']),
      difference: result['difference'] is num ? result['difference'] as num : null,
      enoughData: result['enough_data'] != false,
      contributors: [
        if (raw is List)
          for (final item in raw.take(3))
            if (item is Map && DateTime.tryParse('${item['date']}') != null)
              DailyPoint(DateTime.parse('${item['date']}'),
                  item['value'] is num ? item['value'] as num : null),
      ],
    );
  }

  @override
  List<String> get followUps => [
    'Which day stood out most?',
    'Show my ${metricNoun(metric)} day by day',
  ];
}

class DailyChart extends StatelessWidget {
  const DailyChart({super.key, required this.data});
  final DailyVisual data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = metricColor(context, data.metric);
    final present = data.present.toList();
    final top = present.map((point) => point.value!.toDouble()).reduce(math.max);
    final highest = data.highest;
    final lowest = present.length > 1 ? data.lowest : null;
    final many = data.points.length > 10;
    final animate = !MediaQuery.of(context).disableAnimations;
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    bool marked(DailyPoint point) =>
        identical(point, highest) || identical(point, lowest);
    return Semantics(
      container: true,
      label: data.semanticsLabel,
      child: ExcludeSemantics(
        child: Container(
          key: const Key('coach-daily-chart'),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadius.inset),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${metricName(data.metric)} · '
                '${_dayLabel(data.points.first.date)} – ${_dayLabel(data.points.last.date)}',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 110,
                child: BarChart(
                  duration: animate ? const Duration(milliseconds: 250) : Duration.zero,
                  BarChartData(
                    maxY: top * 1.15,
                    minY: 0,
                    alignment: BarChartAlignment.spaceAround,
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    barTouchData: BarTouchData(
                      enabled: true,
                      handleBuiltInTouches: false,
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipColor: (_) => Colors.transparent,
                        tooltipPadding: EdgeInsets.zero,
                        tooltipMargin: 2,
                        getTooltipItem: (group, groupIndex, rod, rodIndex) {
                          final point = data.points[group.x];
                          return BarTooltipItem(
                            formatShort(data.metric, point.value!),
                            theme.textTheme.labelSmall!.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          );
                        },
                      ),
                    ),
                    titlesData: FlTitlesData(
                      leftTitles: const AxisTitles(),
                      rightTitles: const AxisTitles(),
                      topTitles: const AxisTitles(),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 18,
                          getTitlesWidget: (value, meta) {
                            final i = value.toInt();
                            if (i < 0 || i >= data.points.length) return const SizedBox();
                            final date = data.points[i].date;
                            if (many && i % 7 != 0 && i != data.points.length - 1) {
                              return const SizedBox();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                many
                                    ? DateFormat('d/M', 'en_US').format(date)
                                    : DateFormat('E', 'en_US').format(date).substring(0, 2),
                                style: labelStyle,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < data.points.length; i++)
                        BarChartGroupData(
                          x: i,
                          showingTooltipIndicators: marked(data.points[i]) ? [0] : const [],
                          barRods: [
                            BarChartRodData(
                              toY: data.points[i].value?.toDouble() ?? top * 0.02,
                              width: many ? 4 : 14,
                              borderRadius: BorderRadius.circular(many ? 2 : 4),
                              color: data.points[i].value == null
                                  ? scheme.outlineVariant
                                  : marked(data.points[i])
                                  ? color
                                  : color.withValues(alpha: 0.4),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CompareCard extends StatelessWidget {
  const CompareCard({super.key, required this.data});
  final CompareVisual data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = metricColor(context, data.metric);
    final top = math.max(data.aMean ?? 0, data.bMean ?? 0).toDouble();
    Widget bar(String title, String range, num? mean, Color fill) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$title · $range', style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: mean == null || top == 0 ? 0 : mean / top,
                  minHeight: 10,
                  color: fill,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.s),
            SizedBox(
              width: 92,
              child: Text(
                mean == null ? 'No data' : formatValue(data.metric, mean),
                textAlign: TextAlign.end,
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ]),
        ],
      ),
    );
    final diff = data.difference;
    return Semantics(
      container: true,
      label: '${metricName(data.metric)} average: this period '
          '${data.aMean == null ? 'no data' : formatValue(data.metric, data.aMean!)}, '
          'before ${data.bMean == null ? 'no data' : formatValue(data.metric, data.bMean!)}',
      child: ExcludeSemantics(
        child: Container(
          key: const Key('coach-compare-card'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadius.inset),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${metricName(data.metric)} · average per day',
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: AppSpace.s),
              bar('This period', data.aRange, data.aMean, color),
              bar('Before', data.bRange, data.bMean, color.withValues(alpha: 0.4)),
              if (!data.enoughData)
                Text('Not enough days to compare',
                  key: const Key('coach-compare-not-enough'),
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant))
              else if (diff != null)
                Container(
                  key: const Key('coach-compare-difference'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: diff == 0 ? scheme.surfaceContainerHighest : color.withValues(alpha: 0.15),
                  ),
                  child: Text(
                    '${diff > 0 ? '+' : diff < 0 ? '−' : '±'}'
                    '${formatValue(data.metric, diff.abs())}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700, color: diff == 0 ? scheme.onSurface : color),
                  ),
                ),
              if (data.contributors.isNotEmpty) ...[
                const SizedBox(height: AppSpace.s),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final point in data.contributors)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: ShapeDecoration(
                        shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
                      ),
                      child: Text(
                        '${_dayLabel(point.date)} · '
                        '${point.value == null ? '—' : formatShort(data.metric, point.value!)}',
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Color metricColor(BuildContext context, String metric) {
  final colors = MetricColors.of(context);
  return switch (metric) {
    'sleep_minutes' || 'deep_min' || 'rem_min' || 'awake_min' => colors.sleep,
    'resting_hr' || 'hrv_ms' => colors.heart,
    _ => colors.activity,
  };
}

String metricName(String metric) => switch (metric) {
  'sleep_minutes' => 'Sleep',
  'resting_hr' => 'Resting heart rate',
  'hrv_ms' => 'Heart rate variability',
  'steps' => 'Steps',
  'active_zone_min' => 'Active zone minutes',
  'deep_min' => 'Deep sleep',
  'rem_min' => 'REM sleep',
  'awake_min' => 'Time awake',
  _ => metric,
};

String metricNoun(String metric) => switch (metric) {
  'sleep_minutes' => 'sleep',
  'resting_hr' => 'resting heart rate',
  'hrv_ms' => 'HRV',
  'active_zone_min' => 'active minutes',
  'deep_min' => 'deep sleep',
  'rem_min' => 'REM sleep',
  'awake_min' => 'time awake',
  _ => 'steps',
};

bool _isMinutes(String metric) =>
    const {'sleep_minutes', 'deep_min', 'rem_min', 'awake_min'}.contains(metric);

String formatValue(String metric, num value) {
  if (_isMinutes(metric)) {
    final minutes = value.round();
    return minutes >= 60
        ? '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}'
        : '$minutes min';
  }
  final number = NumberFormat('#,##0.#', 'en_US').format(value);
  return switch (metric) {
    'resting_hr' => '$number bpm',
    'hrv_ms' => '$number ms',
    'steps' => '$number steps',
    'active_zone_min' => '$number min',
    _ => number,
  };
}

/// Bar labels: no unit, so they fit above a bar.
String formatShort(String metric, num value) {
  if (_isMinutes(metric)) {
    final minutes = value.round();
    return minutes >= 60
        ? '${minutes ~/ 60}h${(minutes % 60).toString().padLeft(2, '0')}'
        : '${minutes}m';
  }
  return NumberFormat('#,##0', 'en_US').format(value);
}

Map<dynamic, dynamic> _map(dynamic value) => value is Map ? value : const {};
DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);
String _dayLabel(DateTime date) => DateFormat('d MMM', 'en_US').format(date);
String _range(dynamic start, dynamic end) {
  final a = DateTime.tryParse('$start');
  final b = DateTime.tryParse('$end');
  if (a == null || b == null) return '—';
  return '${_dayLabel(a)} – ${_dayLabel(b)}';
}
