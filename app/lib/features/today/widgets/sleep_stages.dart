import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme.dart';
import '../../../data/daily_metrics.dart';

/// Sleep detail under the Sleep card's comparison: the night's stage timeline
/// when Google sent one, otherwise one bar split by stage totals. Bedtime,
/// wake time and the minutes in each stage come with either. Nothing at all
/// when the night has no stage data or times.
class SleepStagesView extends StatelessWidget {
  const SleepStagesView({super.key, required this.night, this.showTotals = true});
  final DailyMetrics night;

  /// The minutes per stage under the timeline; off where the caller lists
  /// them itself.
  final bool showTotals;

  static const _order = [SleepStage.awake, SleepStage.rem, SleepStage.light, SleepStage.deep];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final colors = _StageColors.of(context);
    final segments = night.sleepStages;
    final totals = sleepStageTotals(night);
    final bed = nightStart(night.bedtime, segments);
    final woke = nightEnd(night.wakeTime, segments);
    if (totals.isEmpty && bed == null && woke == null) return const SizedBox.shrink();

    final small = theme.textTheme.bodySmall?.copyWith(color: muted, fontSize: 13);
    final times = [
      if (bed != null) 'Bed ${_clock(bed)}',
      if (woke != null) 'Woke ${_clock(woke)}',
    ].join(' · ');

    return Semantics(
      container: true,
      label: [
        'Sleep stages',
        for (final stage in _order)
          if (totals[stage] != null) '${_name(stage)} ${_minutes(totals[stage]!)}',
        if (times.isNotEmpty) times,
      ].join(', '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.m),
          if (segments != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // One label per lane; large text shrinks to fit rather than overflow.
                SizedBox(
                  width: 46,
                  child: Column(
                    children: [
                      for (final stage in _order)
                        SizedBox(
                          height: _Timeline.height / _order.length,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(_name(stage), style: small?.copyWith(fontSize: 11)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: CustomPaint(
                    size: const Size.fromHeight(_Timeline.height),
                    painter: _Timeline(segments, colors, _order, theme.dividerColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.xs),
            Padding(
              padding: const EdgeInsets.only(left: 46),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_clock(bed!), style: AppType.mono(size: 11, color: muted)),
                  Text(_clock(woke!), style: AppType.mono(size: 11, color: muted)),
                ],
              ),
            ),
          ] else if (totals.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    for (final stage in [SleepStage.deep, SleepStage.light, SleepStage.rem, SleepStage.awake])
                      if ((totals[stage] ?? 0) > 0)
                        Expanded(
                          flex: totals[stage]!,
                          child: Container(
                            margin: const EdgeInsets.only(right: 2),
                            color: colors[stage],
                          ),
                        ),
                  ],
                ),
              ),
            ),
          if (showTotals && totals.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s),
            Wrap(
              spacing: AppSpace.m,
              runSpacing: AppSpace.xs,
              children: [
                for (final stage in [SleepStage.deep, SleepStage.light, SleepStage.rem, SleepStage.awake])
                  if (totals[stage] != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: colors[stage],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text('${_name(stage)} ', style: small),
                        Text(_minutes(totals[stage]!),
                          style: small?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          )),
                      ],
                    ),
              ],
            ),
          ],
          if (segments == null && times.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(times, style: small),
          ],
        ],
      ),
    );
  }

}

/// The stage's colour, as on Today's sleep card.
Color sleepStageColor(BuildContext context, SleepStage stage) =>
    _StageColors.of(context)[stage];

/// "Deep", "Light", "REM" or "Awake".
String sleepStageName(SleepStage stage) => _name(stage);

String _name(SleepStage stage) => switch (stage) {
  SleepStage.deep => 'Deep',
  SleepStage.light => 'Light',
  SleepStage.rem => 'REM',
  SleepStage.awake => 'Awake',
};

String _minutes(int minutes) =>
    minutes < 60 ? '${minutes}m' : '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';

String _clock(DateTime time) => DateFormat('h:mm a', 'en_US').format(time.toLocal());

/// Stage shades of the sleep colour, darkest for deep; awake stands apart in amber.
class _StageColors {
  const _StageColors(this._colors);
  final Map<SleepStage, Color> _colors;

  Color operator [](SleepStage stage) => _colors[stage]!;

  static _StageColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const _StageColors({
              SleepStage.deep: Color(0xFF4C66D1),
              SleepStage.light: Color(0xFF8FA6EE),
              SleepStage.rem: Color(0xFFD3DDFB),
              SleepStage.awake: Color(0xFFF2B544),
            })
          : const _StageColors({
              SleepStage.deep: Color(0xFF1B3680),
              SleepStage.light: Color(0xFF5F7FD6),
              SleepStage.rem: Color(0xFFA9BCF0),
              SleepStage.awake: Color(0xFFD98A1C),
            });
}

/// One lane per stage, each segment drawn in its lane across the night.
class _Timeline extends CustomPainter {
  _Timeline(this.segments, this.colors, this.lanes, this.lineColor);
  static const height = 88.0;

  final List<SleepSegment> segments;
  final _StageColors colors;
  final List<SleepStage> lanes;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final start = segments.first.start;
    final total = segments.last.end.difference(start).inSeconds;
    if (total <= 0) return;
    final lane = size.height / lanes.length;
    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset.zero, Offset(0, size.height), line);
    for (final segment in segments) {
      final i = lanes.indexOf(segment.stage);
      final left = segment.start.difference(start).inSeconds / total * size.width;
      final right = segment.end.difference(start).inSeconds / total * size.width;
      final rect = Rect.fromLTRB(left, i * lane + lane * 0.15, right, (i + 1) * lane - lane * 0.15);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(2)),
        Paint()..color = colors[segment.stage],
      );
    }
  }

  @override
  bool shouldRepaint(_Timeline old) =>
      old.segments != segments || old.colors != colors || old.lineColor != lineColor;
}
