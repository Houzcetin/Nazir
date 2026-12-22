import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme.dart';
import '../../../data/daily_metrics.dart';
import '../../today/widgets/sleep_stages.dart';
import '../domain/trends.dart';

class TrendsChart extends StatefulWidget {
  const TrendsChart({super.key, required this.data, this.stages = false, this.onDayTap});
  final TrendsData data;

  /// Sleep only: split each night's bar into deep, REM and light.
  final bool stages;

  /// Called with a bar's date when it is tapped.
  final ValueChanged<DateTime>? onDayTap;
  @override
  State<TrendsChart> createState() => _TrendsChartState();
}

class _TrendsChartState extends State<TrendsChart> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final days = data.days;
    final metric = data.metric;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = MetricColors.of(context);
    final (color, tint) = switch (metric) {
      TrendMetric.sleep => (palette.sleep, palette.sleepTint),
      TrendMetric.heart => (palette.heart, palette.heartTint),
      TrendMetric.steps => (palette.activity, palette.activityTint),
    };
    // With a usual range, days inside it are muted so the off days stand out.
    final hasRange = data.usualLow != null && data.usualHigh != null;
    // Dark surfaces need a stronger tint for the same visual separation.
    final dark = theme.brightness == Brightness.dark;
    final muted = Color.alphaBlend(
      color.withValues(alpha: dark ? 0.5 : 0.32), scheme.surfaceContainerLowest);
    final band = color.withValues(alpha: dark ? 0.22 : 0.12);
    final usual = data.usual;
    final maxValue = [
      1.0,
      if (usual != null) metric.chartValue(usual),
      ...days.map((day) => day.value).whereType<double>().map(metric.chartValue),
    ].reduce(math.max);
    final still = MediaQuery.disableAnimationsOf(context);
    final lastIndex = days.length - 1;
    final ink = dark ? Colors.white : AppColors.ink;
    final stacked = widget.stages && metric == TrendMetric.sleep;
    final stageColors = {
      for (final stage in SleepStage.values) stage: sleepStageColor(context, stage),
    };
    // Deep at the bottom, then REM and light, scaled to the night's total so
    // the bar keeps its height against the usual range. Null without stages.
    List<BarChartRodStackItem>? stackFor(int i, double toY) {
      if (!stacked) return null;
      final row = data.rowFor(days[i].date);
      if (row == null) return null;
      final totals = sleepStageTotals(row);
      const order = [SleepStage.deep, SleepStage.rem, SleepStage.light];
      final sum = order.fold(0, (total, stage) => total + (totals[stage] ?? 0));
      if (sum == 0) return null;
      var y = 0.0;
      return [
        for (final stage in order)
          if ((totals[stage] ?? 0) > 0)
            BarChartRodStackItem(y, y += toY * totals[stage]! / sum, stageColors[stage]!),
      ];
    }
    String dayLabel(TrendDay day) =>
        '${DateFormat('MMM d, yyyy', 'en_US').format(day.date)}: '
        '${day.value == null ? 'no data' : metric.valueLabel(day.value!)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          key: const Key('trends-chart-semantics'),
          label: [data.summary, ...days.map(dayLabel)].join(' '),
          child: ExcludeSemantics(
            child: SizedBox(
              height: 220,
              // Bars grow in from the baseline, left to right; instant with
              // Reduce Motion.
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: still ? 1 : 0, end: 1),
                duration: still ? Duration.zero : const Duration(milliseconds: 900),
                builder: (context, t, _) => BarChart(
                BarChartData(
                  minY: 0,
                  maxY: maxValue * 1.2,
                  alignment: BarChartAlignment.spaceAround,
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: scheme.outlineVariant, strokeWidth: 1,
                    ),
                  ),
                  rangeAnnotations: RangeAnnotations(horizontalRangeAnnotations: [
                    if (hasRange)
                      HorizontalRangeAnnotation(
                        y1: metric.chartValue(data.usualLow!),
                        y2: metric.chartValue(data.usualHigh!),
                        color: band,
                      ),
                  ]),
                  barGroups: [
                    for (var i = 0; i < days.length; i++)
                      BarChartGroupData(
                        x: i,
                        // An empty group reserves this date without a zero rod.
                        barRods: [
                          if (days[i].value != null)
                            () {
                            final toY = metric.chartValue(days[i].value!) * _grow(t, i, days.length);
                            final stack = stackFor(i, toY);
                            final outside = hasRange && data.isOutsideUsual(days[i].value!);
                            return BarChartRodData(
                              toY: toY,
                              rodStackItems: stack,
                              // Stacked: stages fill the bar; a night without
                              // them stays muted. Outlines mark today and
                              // nights outside the usual range.
                              color: stacked
                                  ? muted
                                  : i == lastIndex
                                  ? AppColors.volt
                                  : !hasRange || outside
                                  ? color : muted,
                              borderSide: stacked
                                  ? i == lastIndex
                                      ? const BorderSide(color: AppColors.volt, width: 3)
                                      : outside
                                      ? BorderSide(color: ink, width: 1.5)
                                      : BorderSide.none
                                  : i == lastIndex
                                  ? const BorderSide(color: AppColors.ink, width: 1.5)
                                  : BorderSide.none,
                              width: data.range == TrendRange.week ? 24 : 6,
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(data.range == TrendRange.week ? 6 : 3),
                                bottom: const Radius.circular(2)),
                            );
                            }(),
                        ],
                      ),
                  ],
                  extraLinesData: ExtraLinesData(horizontalLines: [
                    // The usual range drawn as a lane: a line along each edge.
                    if (hasRange)
                      for (final edge in [data.usualLow!, data.usualHigh!])
                        HorizontalLine(
                          y: metric.chartValue(edge),
                          color: color.withValues(alpha: 0.55),
                          strokeWidth: 1.5,
                        ),
                    if (usual != null)
                      HorizontalLine(
                        y: metric.chartValue(usual),
                        color: ink.withValues(alpha: 0.6),
                        strokeWidth: 1.5,
                        dashArray: [6, 4],
                      ),
                  ]),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 44,
                        // The top edge (max * 1.2) is rarely a round value; skip
                        // its label so the axis only shows interval steps.
                        getTitlesWidget: (value, meta) =>
                            value == meta.max && value % meta.appliedInterval != 0
                            ? const SizedBox.shrink()
                            : Text(
                                NumberFormat.compact(locale: 'en').format(value),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant),
                              ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true, reservedSize: 44, interval: 1,
                        getTitlesWidget: (value, _) {
                          final i = value.toInt();
                          if (i < 0 || i >= days.length) return const SizedBox.shrink();
                          final day = days[i];
                          // The last day is always labelled, unless a weekly
                          // label is right next to it and would collide.
                          final last = days.length - 1;
                          final labelDate = data.range == TrendRange.week ||
                              (i % 7 == 0 && last - i >= 3) || i == last;
                          // Large text shrinks rather than overflow the axis.
                          return FittedBox(fit: BoxFit.scaleDown, child: Column(children: [
                            if (day.value == null)
                              Tooltip(
                                key: ValueKey('missing-${dateKey(day.date)}'),
                                message: 'no data',
                                child: Icon(Icons.remove, size: 10,
                                  color: scheme.onSurfaceVariant),
                              )
                            else
                              const SizedBox(height: 10),
                            if (data.range == TrendRange.week)
                              Text(DateFormat('E', 'en_US').format(day.date).toUpperCase(),
                                style: AppType.label(size: 11,
                                  color: i == last ? scheme.onSurface : scheme.onSurfaceVariant)),
                            if (labelDate)
                              Text('${day.date.day}',
                                style: AppType.label(size: 12,
                                  color: i == last ? scheme.onSurface : scheme.onSurfaceVariant)),
                          ]));
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchCallback: (event, response) {
                      final spot = response?.spot;
                      if (event is FlTapUpEvent && spot != null) {
                        final day = days[spot.touchedBarGroupIndex];
                        setState(() => _selected = dayLabel(day));
                        widget.onDayTap?.call(day.date);
                      }
                    },
                    touchTooltipData: BarTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipColor: (_) => scheme.inverseSurface,
                      getTooltipItem: (group, _, _, _) => BarTooltipItem(
                        dayLabel(days[group.x]),
                        TextStyle(color: scheme.onInverseSurface),
                      ),
                    ),
                  ),
                ),
                duration: Duration.zero,
              ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        DefaultTextStyle.merge(
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          child: Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              if (stacked)
                for (final stage in [SleepStage.deep, SleepStage.rem, SleepStage.light])
                  _LegendItem(
                    swatch: Container(width: 10, height: 10, decoration: BoxDecoration(
                      color: stageColors[stage], borderRadius: BorderRadius.circular(3))),
                    label: sleepStageName(stage),
                  ),
              if (hasRange)
                _LegendItem(
                  swatch: Container(width: 14, height: 10, decoration: BoxDecoration(
                    color: band, borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: color.withValues(alpha: 0.3)))),
                  label: 'Usual range',
                ),
              if (usual != null)
                _LegendItem(
                  swatch: SizedBox(width: 16, child: CustomPaint(
                    size: const Size(16, 1),
                    painter: _DashPainter(scheme.onSurfaceVariant))),
                  label: 'Typical ${metric.valueLabel(usual)}',
                ),
              if (hasRange)
                _LegendItem(
                  swatch: Container(width: 10, height: 10, decoration: BoxDecoration(
                    color: stacked ? null : color,
                    border: stacked ? Border.all(color: ink, width: 1.5) : null,
                    borderRadius: BorderRadius.circular(3))),
                  label: 'Outside usual range',
                ),
              if (days.isNotEmpty && days.last.value != null)
                _LegendItem(
                  swatch: Container(width: 10, height: 10, decoration: BoxDecoration(
                    color: stacked ? null : AppColors.volt, borderRadius: BorderRadius.circular(3),
                    border: Border.all(
                      color: stacked ? AppColors.volt : AppColors.ink,
                      width: stacked ? 2.5 : 1.5))),
                  label: 'Today',
                ),
              if (data.missingDays > 0)
                const _LegendItem(swatch: Text('−'), label: 'No data'),
            ],
          ),
        ),
        if (_selected != null) ...[
          const SizedBox(height: 8),
          Semantics(liveRegion: true, child: Text(_selected!,
            key: const Key('selected-trend-day'),
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
        ],
      ],
    );
  }
}

/// How far bar [i] of [n] has grown at time [t]: each starts a little after the one before.
double _grow(double t, int i, int n) {
  if (t >= 1) return 1;
  final start = n <= 1 ? 0.0 : 0.45 * i / (n - 1);
  return Curves.easeOutCubic.transform(((t - start) / 0.55).clamp(0.0, 1.0));
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.swatch, required this.label});
  final Widget swatch;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [swatch, const SizedBox(width: 6), Flexible(child: Text(label))],
  );
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0), Offset(math.min(x + 4, size.width), 0), paint);
    }
  }
  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}
