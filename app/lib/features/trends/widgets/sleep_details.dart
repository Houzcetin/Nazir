import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_value.dart';
import '../../../data/daily_metrics.dart';
import '../../today/domain/usual.dart';
import '../../today/widgets/sleep_stages.dart';
import '../domain/sleep_trends.dart';
import '../domain/trends.dart';

String _hm(num minutes) {
  final m = minutes.round();
  return m < 60 ? '$m min' : '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';
}

/// One stage per row: its minutes and how they compare with usual.
class _StageRow extends StatelessWidget {
  const _StageRow(this.comparison);
  final StageComparison comparison;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = comparison;
    final change = c.usual == null || c.minutes == null
        ? 'learning'
        : !c.changed
        ? '✓ usual'
        : '${c.delta! < 0 ? '↓' : '↑'} ${c.delta!.abs().round()} min';
    final color = c.usual == null || c.minutes == null
        ? scheme.onSurfaceVariant
        : !c.changed
        ? AppColors.activity
        : const Color(0xFF9A6400);
    final name = sleepStageName(c.stage);
    final value = c.minutes == null ? '—' : _hm(c.minutes!);
    return Semantics(
      label: '$name $value, ${change.replaceAll('✓ ', '')}',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 30),
        child: Row(children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: sleepStageColor(context, c.stage),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: AppSpace.s),
          Expanded(
            flex: 4,
            child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          Expanded(
            flex: 6,
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(value, style: AppType.mono(size: 13)),
                  const SizedBox(width: AppSpace.s),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 84),
                    child: Text(change,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color)),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The period's average minutes per stage against usual. Nothing when no
/// night in the period has stage data.
class SleepStagesCard extends StatelessWidget {
  const SleepStagesCard({super.key, required this.data});
  final TrendsData data;

  @override
  Widget build(BuildContext context) {
    final stages = stageAverages(data.rows, data.start, data.end);
    if (stages.isEmpty) return const SizedBox.shrink();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return AppCard(
      key: const Key('sleep-stages-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('STAGES PER NIGHT · AVERAGE', style: AppType.label(color: muted)),
          const SizedBox(height: AppSpace.s),
          for (final stage in stages) _StageRow(stage),
          const SizedBox(height: AppSpace.xs),
          Text('Compared with your previous 28 nights.',
            style: TextStyle(fontSize: 13, color: muted)),
        ],
      ),
    );
  }
}

/// Average bedtime and wake time, how much they vary, and one bar per night
/// from bedtime to wake time. Nothing when no night has a time.
class BedWakeCard extends StatelessWidget {
  const BedWakeCard({super.key, required this.data});
  final TrendsData data;

  @override
  Widget build(BuildContext context) {
    final timing = timingSummary(data.rows, data.start, data.end);
    if (timing == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final palette = MetricColors.of(context);
    final week = data.range == TrendRange.week;

    Widget tile(String label, double? average, double? spread) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: palette.sleepTint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: palette.sleep)),
            Text(average == null ? '—' : clockFromNoon(average), style: AppType.number(26)),
            if (spread != null)
              Text('varies ±${spread.round()} min', style: TextStyle(fontSize: 14, color: muted)),
          ],
        ),
      ),
    );

    return AppCard(
      key: const Key('bed-wake-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('BED AND WAKE TIMES', style: AppType.label(color: muted)),
          const SizedBox(height: AppSpace.s),
          Row(children: [
            tile('Bedtime', timing.bed, timing.bedSpread),
            const SizedBox(width: AppSpace.s),
            tile('Wake', timing.wake, timing.wakeSpread),
          ]),
          const SizedBox(height: AppSpace.m),
          Semantics(
            label: [
              for (final n in timing.nights)
                if (n.bed != null && n.wake != null)
                  '${DateFormat('EEE d MMM', 'en_US').format(n.date)}: '
                      'bed ${clockFromNoon(n.bed!)}, woke ${clockFromNoon(n.wake!)}',
            ].join('. '),
            child: ExcludeSemantics(
              child: Column(children: [
                for (final night in timing.nights)
                  Padding(
                    padding: EdgeInsets.only(bottom: week ? 7 : 2),
                    child: Row(children: [
                      SizedBox(
                        width: 40,
                        child: week
                            ? Text(DateFormat('E', 'en_US').format(night.date),
                                style: AppType.mono(size: 12, color: muted))
                            : null,
                      ),
                      Expanded(
                        child: SizedBox(
                          height: week ? 14 : 5,
                          child: CustomPaint(
                            painter: _NightBar(
                              night: night,
                              color: night.bed != null && timing.isLate(night.bed!)
                                  ? AppColors.points
                                  : palette.sleep,
                              track: theme.colorScheme.surfaceContainer,
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 40),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final label in ['21', '00', '03', '06', '09'])
                        Text(label, style: AppType.mono(size: 11, color: muted)),
                    ],
                  ),
                ),
              ]),
            ),
          ),
          if (timing.usualBed != null) ...[
            const SizedBox(height: AppSpace.s),
            Text(
              'Orange: bedtime more than ${TimingSummary.lateBy} min later than your '
              'usual ${clockFromNoon(timing.usualBed!)}.',
              style: TextStyle(fontSize: 13, color: muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// A night from bedtime to wake time on a 21:00–09:00 axis.
class _NightBar extends CustomPainter {
  _NightBar({required this.night, required this.color, required this.track});
  final NightTiming night;
  final Color color, track;

  // 21:00 and 09:00 in minutes after noon.
  static const _from = 540.0, _to = 1260.0;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      Paint()..color = track,
    );
    final bed = night.bed, wake = night.wake;
    if (bed == null || wake == null || wake <= bed) return;
    double x(int m) => ((m - _from) / (_to - _from)).clamp(0.0, 1.0) * size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(x(bed), 0, x(wake), size.height), radius),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_NightBar old) =>
      old.night != night || old.color != color || old.track != track;
}

/// One night's detail in a bottom sheet: its stage timeline, minutes per
/// stage against usual and its bedtime against usual.
Future<void> showNightSheet(BuildContext context, TrendsData data, DateTime date) {
  final night = data.rowFor(date);
  if (night == null || night.sleepMinutes == null) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _NightSheet(data: data, night: night, parent: context),
  );
}

class _NightSheet extends StatelessWidget {
  const _NightSheet({required this.data, required this.night, required this.parent});
  final TrendsData data;
  final DailyMetrics night;
  final BuildContext parent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final date = civilDate(night.date);
    final usual = calculateUsual(data.rows, date).sleep;
    final minutes = night.sleepMinutes!;
    final delta = usual.usual == null ? null : minutes - usual.usual!;
    final stages = nightStages(data.rows, night);
    final start = nightStart(night.bedtime, night.sleepStages);
    final end = nightEnd(night.wakeTime, night.sleepStages);
    final usualBed = usualBedtime(data.rows, date);
    final bed = start == null ? null : minutesAfterNoon(start);
    final bedDelta = bed == null || usualBed == null ? null : bed - usualBed;
    final day = DateFormat('EEE d MMM', 'en_US').format(date);

    final summary = [
      if (delta != null)
        delta.round().abs() < 1
            ? 'Typical length'
            : '${delta.abs().round()} min ${delta < 0 ? 'below' : 'above'} typical',
      if (start != null) 'Bed ${clockFromNoon(minutesAfterNoon(start))}',
      if (end != null) 'Woke ${clockFromNoon(minutesAfterNoon(end))}',
    ].join(' · ');

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.xl),
        child: Column(
          key: const Key('night-sheet'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('NIGHT TO ${DateFormat('EEEE d MMMM', 'en_US').format(date).toUpperCase()}',
              style: AppType.label(color: muted)),
            const SizedBox(height: AppSpace.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: BigValue(TrendMetric.sleep.valueLabel(minutes.toDouble()), size: 40),
            ),
            if (summary.isNotEmpty)
              Text(summary, style: TextStyle(fontSize: 16, color: muted)),
            SleepStagesView(night: night, showTotals: false),
            if (stages.isNotEmpty) ...[
              const SizedBox(height: AppSpace.m),
              const Divider(height: 1),
              const SizedBox(height: AppSpace.s),
              for (final stage in stages) _StageRow(stage),
            ],
            if (bedDelta != null && bedDelta.abs() >= 15) ...[
              const SizedBox(height: AppSpace.m),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Bedtime was ${bedDelta.abs().round()} min '
                  '${bedDelta > 0 ? 'later' : 'earlier'} than your usual '
                  '${clockFromNoon(usualBed!)}.',
                  style: const TextStyle(fontSize: 16, height: 1.3),
                ),
              ),
            ],
            const SizedBox(height: AppSpace.l),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () {
                Navigator.of(context).pop();
                parent.go(Uri(path: '/coach', queryParameters: {
                  'q': 'Why was my sleep on $day different from my usual?',
                }).toString(), extra: DateTime.now().microsecondsSinceEpoch);
              },
              child: const Text('Ask the coach about this night'),
            ),
          ],
        ),
      ),
    );
  }
}
