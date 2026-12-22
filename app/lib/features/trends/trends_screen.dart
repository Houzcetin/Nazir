import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/big_value.dart';
import '../../core/widgets/connect_prompt.dart';
import '../../data/providers.dart';
import '../../data/daily_metrics.dart';
import 'domain/trends.dart';
import 'widgets/sleep_details.dart';
import 'widgets/trends_chart.dart';

class TrendsScreen extends ConsumerStatefulWidget {
  const TrendsScreen({super.key, this.initialMetric, this.launchId});
  final String? initialMetric;
  final Object? launchId;
  @override
  ConsumerState<TrendsScreen> createState() => _TrendsScreenState();
}

class _TrendsScreenState extends ConsumerState<TrendsScreen> {
  late TrendMetric _metric;
  TrendRange _range = TrendRange.week;

  /// Sleep only: show each night's bar split by stage.
  bool _stages = false;

  @override
  void initState() {
    super.initState();
    _metric = TrendMetric.fromQuery(widget.initialMetric);
  }

  @override
  void didUpdateWidget(covariant TrendsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMetric != widget.initialMetric ||
        oldWidget.launchId != widget.launchId) {
      _metric = TrendMetric.fromQuery(widget.initialMetric);
      _range = TrendRange.week;
    }
  }

  void _retry() {
    ref.invalidate(connectionProvider);
    ref.invalidate(trendsDataProvider((_metric, _range)));
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(trendsDataProvider((_metric, _range)));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trends'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpace.l),
            child: SegmentedButton<TrendRange>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                for (final range in TrendRange.values)
                  ButtonSegment(value: range, label: Text(range.label)),
              ],
              selected: {_range},
              onSelectionChanged: (value) => setState(() => _range = value.first),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: AppSpace.page,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: AppSpace.s,
                    runSpacing: AppSpace.s,
                    children: [
                      for (final metric in TrendMetric.values)
                        ChoiceChip(
                          label: Text(metric.label),
                          selected: _metric == metric,
                          onSelected: (_) => setState(() => _metric = metric),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.l),
                  if (!ref.watch(backendConfiguredProvider))
                    const Text('Backend not configured')
                  else ...data.when(
                    skipLoadingOnRefresh: false,
                    data: _content,
                    loading: () => [
                      const Padding(
                        padding: EdgeInsets.all(AppSpace.xxl),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      const Text('Loading your trends…', textAlign: TextAlign.center),
                    ],
                    error: (_, _) => [
                      const Text('Could not load your trends. Please try again.'),
                      const SizedBox(height: AppSpace.m),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton(onPressed: _retry, child: const Text('Retry')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(TrendsData data) {
    if (data.connection?.isActive != true && !data.isDemo) {
      return [ConnectPrompt(status: data.connection?.status)];
    }
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final average = data.average;
    final outside = data.outsideUsual.take(5).toList();
    final period = '${DateFormat('MMM d', 'en_US').format(data.start)} – '
        '${DateFormat('MMM d', 'en_US').format(data.end)}';
    final sleep = _metric == TrendMetric.sleep;
    final hasStages = sleep &&
        data.days.any((day) {
          final row = data.rowFor(day.date);
          return row != null && sleepStageTotals(row).isNotEmpty;
        });
    void openNight(DateTime date) => showNightSheet(context, data, date);
    return [
      if (data.isDemo) ...[
        const DemoDataChip(),
        const SizedBox(height: AppSpace.s),
      ],
      AppCard(
        padding: const EdgeInsets.fromLTRB(AppSpace.l, AppSpace.l, AppSpace.l, AppSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: average == null ? period : '$period · average',
              child: ExcludeSemantics(
                child: Text((average == null ? period : '$period · average').toUpperCase(),
                  style: AppType.label(color: muted)),
              ),
            ),
            if (average != null) ...[
              const SizedBox(height: AppSpace.xs),
              BigValue(_metric.valueLabel(average), size: 52),
            ],
            const SizedBox(height: AppSpace.xs),
            Text(data.summary, key: const Key('trends-summary'),
              style: theme.textTheme.bodyMedium?.copyWith(color: muted, fontSize: 15)),
            if (data.learning) ...[
              const SizedBox(height: AppSpace.s),
              Text('Still learning your usual range',
                style: theme.textTheme.bodySmall?.copyWith(color: muted)),
            ],
            const SizedBox(height: AppSpace.l),
            if (hasStages) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: SegmentedButton<bool>(
                  key: const Key('sleep-chart-mode'),
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [
                    ButtonSegment(value: false, label: Text('Total')),
                    ButtonSegment(value: true, label: Text('Stages')),
                  ],
                  selected: {_stages},
                  onSelectionChanged: (value) => setState(() => _stages = value.first),
                ),
              ),
              const SizedBox(height: AppSpace.m),
            ] else
              const SizedBox(height: AppSpace.s),
            TrendsChart(
              key: ValueKey((_metric, _range)),
              data: data,
              stages: hasStages && _stages,
              onDayTap: sleep ? openNight : null,
            ),
          ],
        ),
      ),
      if (sleep) ...[
        const SizedBox(height: AppSpace.m),
        SleepStagesCard(data: data),
        const SizedBox(height: AppSpace.m),
        BedWakeCard(data: data),
      ],
      if (outside.isNotEmpty) ...[
        const SizedBox(height: AppSpace.xl),
        SectionHeader(_metric == TrendMetric.sleep
            ? 'Nights outside your usual range'
            : 'Days outside your usual range'),
        // A timing board: ink by day, a deeper navy at night.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.l, vertical: AppSpace.s),
          decoration: BoxDecoration(
            color: theme.brightness == Brightness.dark ? const Color(0xFF070F2A) : AppColors.ink,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(children: [
            for (var i = 0; i < outside.length; i++)
              _OutsideRow(
                day: outside[i],
                metric: _metric,
                usual: data.usual!,
                onTap: sleep ? () => openNight(outside[i].date) : null,
              ),
          ]),
        ),
      ],
      const SizedBox(height: AppSpace.xl),
      FilledButton.icon(
        onPressed: () => context.go(Uri(
          path: '/coach', queryParameters: {'q': _range.question},
        ).toString(), extra: DateTime.now().microsecondsSinceEpoch),
        icon: const Icon(Icons.chat_bubble_outline),
        label: const Text('Ask the coach'),
      ),
    ];
  }
}

class _OutsideRow extends StatelessWidget {
  const _OutsideRow({
    required this.day,
    required this.metric,
    required this.usual,
    this.onTap,
  });
  final TrendDay day;
  final TrendMetric metric;
  final double usual;

  /// Opens the night's detail; sleep only.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetricColors.dark;
    final delta = day.value! - usual;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onTap == null ? 40 : 44),
      child: Row(children: [
        Expanded(child: Text(DateFormat('EEE d MMM', 'en_US').format(day.date),
          style: AppType.mono(color: Colors.white))),
        // Large text shrinks the value and difference rather than overflow.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(metric.valueLabel(day.value!),
                style: AppType.mono(color: Colors.white, weight: FontWeight.w700)),
              const SizedBox(width: AppSpace.m),
              SizedBox(
                width: 84,
                child: Text('${delta < 0 ? '−' : '+'}${metric.differenceLabel(delta)}',
                  textAlign: TextAlign.right,
                  style: AppType.mono(size: 13, color: delta < 0 ? palette.sleep : palette.heart)),
              ),
            ]),
          ),
        ),
        if (onTap != null)
          const Padding(
            padding: EdgeInsets.only(left: AppSpace.s),
            child: Icon(Icons.chevron_right, size: 20, color: Color(0xFFC9D3F0)),
          ),
      ]),
    );
    return onTap == null
        ? row
        : InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Semantics(button: true, hint: 'Show this night', child: row),
          );
  }
}
