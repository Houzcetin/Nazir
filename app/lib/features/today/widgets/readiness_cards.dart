import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/daily_metrics.dart';
import '../domain/readiness.dart';
import '../domain/usual.dart';

const _readinessQuestion =
    'Why do my sleep, resting heart rate and HRV look different from usual today?';
const _loadQuestion =
    'My resting heart rate has been higher and my HRV lower than usual for '
    'the last few days. What changed in my data?';

void _askCoach(BuildContext context, String question) => context.go(
  Uri(path: '/coach', queryParameters: {'q': question}).toString(),
  extra: DateTime.now().microsecondsSinceEpoch,
);

String _whole(num value) => NumberFormat.decimalPattern('en').format(value.abs().round());

/// Today's value of a signal, e.g. "6 h 25", "64 bpm" or "41 ms".
String _value(ReadinessSignal signal) {
  final today = signal.metric.today;
  if (today == null) return '—';
  return switch (signal.kind) {
    ReadinessSignalKind.sleep =>
      '${today.round() ~/ 60} h ${(today.round() % 60).toString().padLeft(2, '0')}',
    ReadinessSignalKind.restingHeartRate => '${_whole(today)} bpm',
    ReadinessSignalKind.hrv => '${_whole(today)} ms',
  };
}

String _unit(ReadinessSignalKind kind) => switch (kind) {
  ReadinessSignalKind.sleep => 'min',
  ReadinessSignalKind.restingHeartRate => 'bpm',
  ReadinessSignalKind.hrv => 'ms',
};

String _name(ReadinessSignalKind kind) => switch (kind) {
  ReadinessSignalKind.sleep => 'Sleep',
  ReadinessSignalKind.restingHeartRate => 'Resting heart rate',
  ReadinessSignalKind.hrv => 'HRV',
};

/// "↓ 65 min" for a change, "✓ usual" inside the range, else why it is unknown.
String _change(ReadinessSignal signal) {
  final metric = signal.metric;
  return switch (metric.status) {
    UsualStatus.noData => 'no data',
    UsualStatus.learning => 'learning',
    UsualStatus.steady => '✓ usual',
    UsualStatus.changed =>
      '${metric.delta! < 0 ? '↓' : '↑'} ${_whole(metric.delta!)} ${_unit(signal.kind)}',
  };
}

String _title(ReadinessLevel level) => switch (level) {
  ReadinessLevel.good => 'Good to go',
  ReadinessLevel.normal => 'Normal day',
  ReadinessLevel.easier => 'Take it easier today',
};

String _summary(Readiness readiness) {
  switch (readiness.level) {
    case ReadinessLevel.good:
      return readiness.knownCount == 3
          ? 'Sleep, resting heart rate and HRV all look like your normal.'
          : 'What we can compare looks like your normal.';
    case ReadinessLevel.easier:
      return 'Your body shows more strain than usual this morning.';
    case ReadinessLevel.normal:
      final off = readiness.firstOff!;
      final delta = _whole(off.metric.delta!);
      return switch (off.kind) {
        ReadinessSignalKind.sleep =>
          'Short night (−$delta min), but your heart looks rested. '
              'An earlier bedtime tonight would help.',
        ReadinessSignalKind.restingHeartRate =>
          'Resting heart rate is up (+$delta bpm). Take it steady if you feel off.',
        ReadinessSignalKind.hrv =>
          'HRV is lower than usual (−$delta ms). Take it steady if you feel off.',
      };
  }
}

String _chip(Readiness readiness) => readiness.offCount == 0
    ? 'All signals in your usual range'
    : '${readiness.offCount} of ${readiness.knownCount} signals off';

/// The morning check on Today: dark when it is a day to take it easier,
/// otherwise a plain card.
class ReadinessCard extends StatelessWidget {
  const ReadinessCard({super.key, required this.readiness});
  final Readiness readiness;

  @override
  Widget build(BuildContext context) {
    final easier = readiness.level == ReadinessLevel.easier;
    final scheme = Theme.of(context).colorScheme;
    final palette = MetricColors.of(context);
    final ink = easier ? Colors.white : scheme.onSurface;
    final muted = easier ? const Color(0xFFC9D3F0) : scheme.onSurfaceVariant;
    final rowFill = easier ? const Color(0xFF13224F) : scheme.surfaceContainer;
    final warn = easier ? const Color(0xFFF2B84B) : const Color(0xFF9A6400);
    final good = easier ? const Color(0xFF7FD1AC) : AppColors.activity;
    Color dot(ReadinessSignalKind kind) =>
        kind == ReadinessSignalKind.sleep ? palette.sleep : palette.heart;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Text('READINESS', style: AppType.mono(size: 11, color: muted)),
          const Spacer(),
          Flexible(
            flex: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: readiness.offCount == 0
                    ? palette.activityTint
                    : easier ? const Color(0xFFF2B84B) : const Color(0xFFFDF1DC),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _chip(readiness),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: readiness.offCount == 0
                      ? palette.activity
                      : AppColors.ink,
                ),
              ),
            ),
          ),
        ]),
        const SizedBox(height: AppSpace.m),
        Row(children: [
          _LevelMark(level: readiness.level, onDark: easier),
          const SizedBox(width: AppSpace.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_title(readiness.level), style: AppType.number(28, color: ink)),
                const SizedBox(height: 4),
                Text(_summary(readiness), style: TextStyle(fontSize: 15, height: 1.25, color: muted)),
              ],
            ),
          ),
        ]),
        const SizedBox(height: AppSpace.m),
        for (final signal in readiness.signals) ...[
          Semantics(
            label: '${_name(signal.kind)}: ${_value(signal)}, ${_change(signal).replaceAll('✓ ', '')}',
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(color: rowFill, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot(signal.kind), shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 5,
                  child: Text(_name(signal.kind),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: ink)),
                ),
                const SizedBox(width: AppSpace.s),
                Expanded(
                  flex: 6,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(_value(signal), style: AppType.mono(size: 13, color: ink)),
                        const SizedBox(width: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 76),
                          child: Text(
                            _change(signal),
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: signal.off
                                  ? warn
                                  : signal.metric.status == UsualStatus.steady ? good : muted,
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (readiness.level != ReadinessLevel.normal) ...[
          const SizedBox(height: 4),
          Row(children: [
            Icon(
              easier ? Icons.bedtime_outlined : Icons.bolt_outlined,
              size: 20,
              color: easier ? AppColors.volt : AppColors.activity,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                easier
                    ? 'A lighter day is fine. An earlier bedtime tonight helps you recover.'
                    : 'A good day for your usual activity.',
                style: TextStyle(fontSize: 15, height: 1.25, color: ink),
              ),
            ),
          ]),
        ],
        if (readiness.level != ReadinessLevel.good) ...[
          const SizedBox(height: AppSpace.m),
          easier
              ? FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.volt,
                    foregroundColor: AppColors.ink,
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: () => _askCoach(context, _readinessQuestion),
                  child: const Text('Ask the coach why'),
                )
              : OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: () => _askCoach(context, _readinessQuestion),
                  child: const Text('Ask the coach why'),
                ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        easier
            ? Container(
                key: const Key('readiness-card'),
                padding: const EdgeInsets.all(AppSpace.l),
                decoration: BoxDecoration(
                  color: AppColors.night,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: body,
              )
            : AppCard(key: const Key('readiness-card'), child: body),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(
            'Compared with your usual range from the last 28 days. '
            'Wellness information, not medical advice.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// A ring with a check when all is well, a part-filled ring otherwise.
class _LevelMark extends StatelessWidget {
  const _LevelMark({required this.level, required this.onDark});
  final ReadinessLevel level;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final fill = switch (level) {
      ReadinessLevel.good => 1.0,
      ReadinessLevel.normal => 0.66,
      ReadinessLevel.easier => 0.33,
    };
    final color = level == ReadinessLevel.good
        ? AppColors.volt
        : level == ReadinessLevel.normal ? AppColors.sleep : const Color(0xFFF2B84B);
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(alignment: Alignment.center, children: [
        SizedBox.expand(child: CircularProgressIndicator(
          value: fill,
          strokeWidth: 5,
          strokeCap: StrokeCap.round,
          color: color,
          backgroundColor: onDark
              ? const Color(0xFF223672)
              : Theme.of(context).colorScheme.surfaceContainerHigh,
        )),
        if (level == ReadinessLevel.good)
          Icon(Icons.check, size: 24, color: Theme.of(context).colorScheme.onSurface),
      ]),
    );
  }
}

/// The date the load card was hidden on, so it stays hidden for that day.
final loadCardHiddenProvider = NotifierProvider<LoadCardHidden, DateTime?>(
  LoadCardHidden.new,
);

class LoadCardHidden extends Notifier<DateTime?> {
  static const _key = 'load_card_hidden_on';

  @override
  DateTime? build() {
    unawaited(_restore());
    return null;
  }

  Future<void> _restore() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      final date = saved == null ? null : DateTime.tryParse(saved);
      if (date != null && state == null) state = date;
    } catch (_) {
      // No storage (tests, some web contexts): hiding lasts this session.
    }
  }

  Future<void> hide(DateTime day) async {
    final date = civilDate(day);
    state = date;
    try {
      await (await SharedPreferences.getInstance())
          .setString(_key, DateFormat('yyyy-MM-dd').format(date));
    } catch (_) {}
  }
}

/// Shown while resting heart rate has been above usual and HRV below usual
/// for several days in a row.
class LoadCard extends ConsumerWidget {
  const LoadCard({super.key, required this.streak, required this.today});
  final LoadStreak streak;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(loadCardHiddenProvider);
    if (hidden != null && hidden == civilDate(today)) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final palette = MetricColors.of(context);
    String range(MetricComparison m) => m.low == null
        ? ''
        : ' · usual ${_whole(m.low!)}–${_whole(m.high!)}';
    final heartNow = streak.restingHr.last;
    final hrvNow = streak.hrv.last;
    return Container(
      key: const Key('load-card'),
      padding: const EdgeInsets.fromLTRB(AppSpace.l, 6, 6, AppSpace.l),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: const Color(0xFFE2A93B), width: 2),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.only(right: AppSpace.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Text('LAST ${streak.days} DAYS',
                style: AppType.mono(size: 11, color: scheme.onSurfaceVariant)),
              const Spacer(),
              IconButton(
                tooltip: 'Hide for today',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => ref.read(loadCardHiddenProvider.notifier).hide(today),
              ),
            ]),
            Text('Your body is under more load',
              style: AppType.number(26, color: scheme.onSurface)),
            const SizedBox(height: 6),
            Text(
              'Resting heart rate higher and HRV lower than usual, '
              '${streak.days} days in a row. This often comes with stress, '
              'short sleep, hard training or getting ill.',
              style: const TextStyle(fontSize: 15, height: 1.3),
            ),
            const SizedBox(height: AppSpace.m),
            _Spark(
              label: 'Resting heart rate',
              detail: '${heartNow == null ? '—' : '${_whole(heartNow)} bpm'}'
                  '${range(streak.restingHrToday)}',
              values: streak.restingHr,
              low: streak.restingHrToday.low,
              high: streak.restingHrToday.high,
              highlight: streak.days,
              color: palette.heart,
              tint: palette.heartTint,
            ),
            const SizedBox(height: AppSpace.s),
            _Spark(
              label: 'HRV',
              detail: '${hrvNow == null ? '—' : '${_whole(hrvNow)} ms'}'
                  '${range(streak.hrvToday)}',
              values: streak.hrv,
              low: streak.hrvToday.low,
              high: streak.hrvToday.high,
              highlight: streak.days,
              color: palette.heart,
              tint: palette.heartTint,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final date in streak.dates)
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(DateFormat('E', 'en_US').format(date),
                          style: AppType.mono(size: 11, color: scheme.onSurfaceVariant)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.m),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('What may help', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  SizedBox(height: 4),
                  Text('• Go to bed a bit earlier tonight', style: TextStyle(fontSize: 15)),
                  Text('• Keep today light', style: TextStyle(fontSize: 15)),
                  Text('• Feel unwell? Rest. If it lasts, see a doctor.', style: TextStyle(fontSize: 15)),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.m),
            Row(children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: () => _askCoach(context, _loadQuestion),
                  child: const Text('Ask the coach'),
                ),
              ),
              const SizedBox(width: AppSpace.s),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: () => context.go('/trends?metric=heart',
                    extra: DateTime.now().microsecondsSinceEpoch),
                  child: const Text('See in Trends'),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Text('An observation from your data, not a diagnosis.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// A 7-day line with the usual range shaded and the streak days highlighted.
class _Spark extends StatelessWidget {
  const _Spark({
    required this.label,
    required this.detail,
    required this.values,
    required this.low,
    required this.high,
    required this.highlight,
    required this.color,
    required this.tint,
  });
  final String label, detail;
  final List<double?> values;
  final double? low, high;
  final int highlight;
  final Color color, tint;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: AppSpace.s,
        children: [
          Text(label,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color)),
          Text(detail, style: AppType.mono(size: 12)),
        ],
      ),
      const SizedBox(height: 4),
      Semantics(
        label: '$label over the last 7 days: $detail',
        child: SizedBox(
          height: 52,
          child: CustomPaint(
            painter: _SparkPainter(
              values: values,
              low: low,
              high: high,
              highlight: highlight,
              color: color,
              band: tint,
              streak: const Color(0x33E2A93B),
            ),
          ),
        ),
      ),
    ],
  );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter({
    required this.values,
    required this.low,
    required this.high,
    required this.highlight,
    required this.color,
    required this.band,
    required this.streak,
  });
  final List<double?> values;
  final double? low, high;
  final int highlight;
  final Color color, band, streak;

  @override
  void paint(Canvas canvas, Size size) {
    final known = [...values.whereType<double>(), ?low, ?high];
    if (known.isEmpty) return;
    var min = known.reduce((a, b) => a < b ? a : b);
    var max = known.reduce((a, b) => a > b ? a : b);
    final pad = (max - min) * 0.15 + 0.5;
    min -= pad;
    max += pad;
    const inset = 6.0;
    double x(int i) => inset + (size.width - 2 * inset) * i / (values.length - 1);
    double y(double v) => size.height - (v - min) / (max - min) * size.height;

    final step = (size.width - 2 * inset) / (values.length - 1);
    final first = values.length - highlight;
    canvas.drawRect(
      Rect.fromLTRB(x(first) - step / 2, 0, size.width, size.height),
      Paint()..color = streak,
    );
    if (low != null && high != null) {
      canvas.drawRect(
        Rect.fromLTRB(0, y(high!), size.width, y(low!)),
        Paint()..color = band,
      );
    }
    final line = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    var started = false;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        started = false;
        continue;
      }
      started ? path.lineTo(x(i), y(v)) : path.moveTo(x(i), y(v));
      started = true;
    }
    canvas.drawPath(path, line);
    for (var i = first; i < values.length; i++) {
      final v = values[i];
      if (v != null) canvas.drawCircle(Offset(x(i), y(v)), 3.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.values != values || old.low != low || old.high != high || old.highlight != highlight;
}
