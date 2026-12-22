import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/big_value.dart';
import '../../core/demo/demo_mode.dart';
import '../../core/widgets/connect_prompt.dart';
import '../../core/widgets/usual_range_bar.dart';
import '../../data/daily_metrics.dart';
import '../../data/fitness_test_repository.dart';
import '../../data/profile_repository.dart';
import '../../data/providers.dart';
import '../devices/device_battery_bar.dart';
import '../fitness_test/domain/fitness_tests.dart';
import '../fitness_test/fitness_test_screens.dart';
import '../workouts/ui/workout_today_card.dart';
import 'domain/cardio_fitness.dart';
import 'domain/readiness.dart';
import 'domain/usual.dart';
import 'widgets/readiness_cards.dart';
import 'widgets/sleep_stages.dart';

/// Bumped when the selected Today tab is tapped again.
final todayScrollToTopProvider = NotifierProvider<ScrollToTopRequest, int>(
  ScrollToTopRequest.new,
);

class ScrollToTopRequest extends Notifier<int> {
  @override
  int build() => 0;
  void request() => state++;
}

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});
  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen>
    with WidgetsBindingObserver {
  bool _syncing = false;
  String? _syncMessage;
  bool _syncError = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(todayDateProvider);
    ref.invalidate(connectionProvider);
    ref.invalidate(todayDataProvider);
    ref.invalidate(fitnessTestsProvider);
    try {
      await ref.read(todayDataProvider.future);
    } catch (_) {
      // The provider exposes a recoverable error state in the screen.
    }
  }

  Future<void> _sync() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _syncMessage = null;
      _syncError = false;
    });
    try {
      final result = await ref.read(healthRepositoryProvider).requestSync();
      if (mounted) {
        setState(() {
          _syncError = result.failed > 0;
          _syncMessage = result.failed > 0
              ? 'Some data could not sync. Please try again.'
              : result.remaining > 0
              ? 'More data is waiting to sync. Tap Sync now again shortly.'
              : ref.read(demoModeProvider)
              ? 'Demo mode: nothing was synced.'
              : 'Sync finished.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _syncError = true;
          _syncMessage = 'Could not sync. Check your connection and try again.';
        });
      }
    } finally {
      // Refetch even after a partial failure: some rows may have arrived.
      if (mounted) {
        await _refresh();
        if (mounted) setState(() => _syncing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Tapping the selected Today tab scrolls to the top; nothing else changes.
    ref.listen(todayScrollToTopProvider, (_, _) {
      if (_scroll.hasClients) {
        unawaited(_scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        ));
      }
    });
    final configured = ref.watch(backendConfiguredProvider);
    final data = ref.watch(todayDataProvider);
    final connected = configured && data.value?.connection?.isActive == true;
    return Scaffold(
      appBar: AppBar(
        title: const Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text('Today', overflow: TextOverflow.ellipsis)),
          SizedBox(width: AppSpace.m),
          Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: DeviceBatteryBar.compact())),
        ]),
        actions: [
          if (connected)
            Padding(
              padding: const EdgeInsets.only(right: AppSpace.s),
              child: OutlinedButton.icon(
                onPressed: _syncing ? null : _sync,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                ),
                icon: _syncing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync, size: 18),
                label: Text(_syncing ? 'Syncing…' : 'Sync now'),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppSpace.page,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DateLabel(date: ref.watch(todayDateProvider)),
                    const SizedBox(height: AppSpace.m),
                    ...!configured
                        ? _offline()
                        : data.when(
                            skipLoadingOnRefresh: false,
                            data: _content,
                            loading: _loading,
                            error: (_, _) => [
                              const Text(
                                'Could not load your daily summary. Please try again.',
                              ),
                              const SizedBox(height: AppSpace.m),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton(
                                  onPressed: _refresh,
                                  child: const Text('Retry'),
                                ),
                              ),
                            ],
                          ),
                    const SizedBox(height: AppSpace.xl),
                    const WorkoutTodayCard(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _loading() {
    final scheme = Theme.of(context).colorScheme;
    Widget block(double height) => Container(
      height: height,
      margin: const EdgeInsets.only(bottom: AppSpace.m),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
    );
    return [
      Semantics(
        liveRegion: true,
        label: 'Loading your daily summary…',
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: AppSpace.l),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: 0.8,
                child: block(64),
              ),
              const SizedBox(height: AppSpace.s),
              block(120),
              block(120),
              block(120),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _offline() {
    final palette = MetricColors.of(context);
    return [
      Text(
        'Backend not configured',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: AppSpace.s),
      Text(
        'Your daily summary will appear here when the backend is configured.',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: AppSpace.xl),
      _MetricCard(
        color: palette.sleep,
        title: 'Sleep',
        value: '—',
        comparison: 'No data yet',
      ),
      const SizedBox(height: AppSpace.m),
      _MetricCard(
        color: palette.heart,
        title: 'Heart',
        value: '—',
        comparison: 'No data yet',
      ),
      const SizedBox(height: AppSpace.m),
      _MetricCard(
        color: palette.activity,
        title: 'Activity',
        value: '—',
        comparison: 'No data yet',
      ),
    ];
  }

  /// A recent fitness test first, then Fitbit's score, then the app's own
  /// estimate (a range like Fitbit's from resting heart rate, activity, age,
  /// sex, height and weight, or a rough one from resting heart rate and age
  /// alone), otherwise a nudge to add a birth year.
  List<Widget> _cardioFitness(List<DailyMetrics> rows, DateTime today) {
    final profile = ref.watch(profileProvider).value;
    final birthYear = profile?.birthYear;
    final tests = ref.watch(fitnessTestsProvider).value ?? const <FitnessTest>[];
    final latest = latestCardioFitness(rows, today) ??
        estimateCardioFitness(
          rows,
          today,
          birthYear,
          body: profile?.body ?? const BodyDetails(),
        );
    final other = latest == null
        ? null
        : withNormLevel(
            latest,
            birthYear == null ? null : civilDate(today).year - birthYear,
            profile?.sex,
          );
    final test = latestTestFitness(tests, today);
    final fitness = test ?? other;
    if (fitness == null) {
      if (birthYear != null || estimateWindowEnd(rows, today) == null) return [];
      return [
        const SizedBox(height: AppSpace.m),
        _MetricCard(
          key: const Key('cardio-fitness-card'),
          color: AppColors.points,
          title: 'Cardio fitness',
          value: '—',
          comparison: 'Add your birth year to see an estimate',
          secondary: 'VO2 max from your resting heart rate · Settings',
          onTap: () => context.go('/settings'),
        ),
      ];
    }
    void openTests() => showFitnessTestPicker(context, baseline: fitness);
    // The rough estimate gets closer with sex, height and weight.
    final body = profile?.body;
    final askBody = fitness.estimated &&
        !fitness.isRange &&
        (body?.sex == null || body?.heightCm == null || body?.weightKg == null);
    final retestOn = test?.date.add(const Duration(days: retestAfterDays));
    return [
      const SizedBox(height: AppSpace.m),
      _MetricCard(
        key: const Key('cardio-fitness-card'),
        color: AppColors.points,
        title: 'Cardio fitness',
        value: fitness.isRange
            ? '${_number(fitness.low!)}–${_number(fitness.high!)} ml/kg/min'
            : '${_number(fitness.value)} ml/kg/min',
        comparison: test == null ? _fitnessChange(fitness) : _testChange(test, other),
        secondary: _fitnessDetail(fitness, today, askBody: askBody),
        onTap: askBody ? () => context.go('/settings') : null,
        footer: retestOn != null && retestOn.isAfter(civilDate(today))
            ? _RetestRow(date: retestOn, onTap: openTests)
            : _TestPrompt(
                title: test != null
                    ? 'Time to test again'
                    : 'Measure it with a fitness test',
                subtitle: switch (fitness.source) {
                  FitnessSource.test => '6 weeks since your last test',
                  FitnessSource.fitbit => "Check Fitbit's estimate with a field test",
                  FitnessSource.estimate => 'Much closer than this estimate',
                },
                onTap: openTests,
              ),
      ),
    ];
  }

  List<Widget> _content(TodayData data) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final palette = MetricColors.of(context);
    final connection = data.connection;
    final connected = connection?.isActive == true;
    // Demo rows stand in for a device during development; show them even
    // before Google Health is connected, clearly labelled.
    if (!connected && !data.rows.any((row) => row.isDemo)) {
      return [
        ConnectPrompt(
          status: connection?.status,
          footer: connection?.lastSyncedAt == null ? null : Text(
            _lastSynced(connection!.lastSyncedAt),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
      ];
    }
    final today = civilDate(data.today);
    final start = today.subtract(const Duration(days: 28));
    final rows = data.rows
        .where(
          (row) =>
              !civilDate(row.date).isBefore(start) &&
              !civilDate(row.date).isAfter(today),
        )
        .toList();
    final summary = calculateUsual(rows, today);
    final current = rows
        .where((row) => civilDate(row.date) == today)
        .firstOrNull;
    final others = _othersLine(summary);
    final readiness = assessReadiness(summary);
    // The load check needs the full fetch: 28 days before each of 7 days.
    final load = detectLoadStreak(data.rows, today);
    return [
      if (rows.any((row) => row.isDemo)) ...[
        const DemoDataChip(),
        const SizedBox(height: AppSpace.s),
      ],
      _SleepInsight(sleep: summary.sleep),
      if (others != null) ...[
        const SizedBox(height: AppSpace.s),
        Text(others, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
      ],
      if (!rows.any((row) => row.hasData)) ...[
        const SizedBox(height: AppSpace.s),
        Text(
          'No data yet. Sync your device in Google Health, then tap Sync now.',
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
      ],
      if (readiness != null) ...[
        const SizedBox(height: AppSpace.l),
        ReadinessCard(readiness: readiness),
      ],
      if (load != null) ...[
        const SizedBox(height: AppSpace.m),
        LoadCard(streak: load, today: today),
      ],
      const SizedBox(height: AppSpace.l),
      _MetricCard(
        key: const Key('metric-card-sleep'),
        color: palette.sleep,
        title: 'Sleep',
        value: current?.sleepMinutes == null
            ? '—'
            : _duration(current!.sleepMinutes!),
        comparison: _comparison(summary.sleep, 'min'),
        metric: summary.sleep,
        footer: current == null ? null : SleepStagesView(night: current),
        onTap: () => context.go('/trends?metric=sleep',
          extra: DateTime.now().microsecondsSinceEpoch),
      ),
      const SizedBox(height: AppSpace.m),
      _MetricCard(
        key: const Key('metric-card-heart'),
        color: palette.heart,
        title: 'Heart',
        value: current?.restingHr == null
            ? '—'
            : '${_number(current!.restingHr!)} bpm',
        secondary: current?.hrvMs == null
            ? 'Resting heart rate'
            : 'Resting heart rate · HRV ${_number(current!.hrvMs!)} ms',
        comparison: _comparison(summary.restingHeartRate, 'bpm'),
        metric: summary.restingHeartRate,
        onTap: () => context.go('/trends?metric=heart',
          extra: DateTime.now().microsecondsSinceEpoch),
      ),
      const SizedBox(height: AppSpace.m),
      _MetricCard(
        key: const Key('metric-card-activity'),
        color: palette.activity,
        title: 'Activity',
        value: current?.steps == null
            ? '—'
            : '${NumberFormat.decimalPattern('en').format(current!.steps)} steps',
        secondary: current?.activeZoneMin == null
            ? null
            : '${current!.activeZoneMin} active zone min',
        comparison: _comparison(summary.steps, 'steps'),
        metric: summary.steps,
        onTap: () => context.go('/trends?metric=steps',
          extra: DateTime.now().microsecondsSinceEpoch),
      ),
      ..._cardioFitness(rows, today),
      const SizedBox(height: AppSpace.s),
      if (!connected)
        Row(
          children: [
            Expanded(child: Text('Sample data, not from your device.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted))),
            TextButton(
              onPressed: () => context.go('/connect'),
              child: const Text('Connect Google Health'),
            ),
          ],
        )
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(4, AppSpace.xs, 4, 0),
          child: Text(
            _lastSynced(connection!.lastSyncedAt),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
      if (_syncMessage != null)
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              _syncMessage!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: _syncError ? theme.colorScheme.error : muted,
              ),
            ),
          ),
        ),
    ];
  }
}

/// One line about heart rate and steps under the sleep insight, or null
/// while either is missing or still learning.
String? _othersLine(UsualSummary summary) {
  final heart = summary.restingHeartRate.status;
  final steps = summary.steps.status;
  bool known(UsualStatus s) => s == UsualStatus.steady || s == UsualStatus.changed;
  if (!known(heart) || !known(steps)) return null;
  // "also" only follows a lead sentence that itself reports a change.
  final also = summary.sleep.status == UsualStatus.changed ? 'also ' : '';
  return switch ((heart, steps)) {
    (UsualStatus.steady, UsualStatus.steady) =>
      'Heart rate and steps are within your usual range.',
    (UsualStatus.changed, UsualStatus.changed) =>
      'Heart rate and steps ${also}differ from usual.',
    (UsualStatus.changed, _) =>
      'Heart rate ${also}differs from usual; steps are within your usual range.',
    _ =>
      'Steps ${also}differ from usual; heart rate is within your usual range.',
  };
}

/// The lead sentence. When sleep changed, the difference is highlighted.
class _SleepInsight extends StatelessWidget {
  const _SleepInsight({required this.sleep});
  final MetricComparison sleep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.headlineSmall?.copyWith(fontSize: 24);
    if (sleep.status != UsualStatus.changed) {
      return Text(_sleepInsight(sleep), style: style);
    }
    final direction = sleep.delta! < 0 ? 'less' : 'more';
    return Text.rich(
      TextSpan(children: [
        const TextSpan(text: 'You slept '),
        TextSpan(
          text: '${_delta(sleep.delta!)} min $direction',
          style: TextStyle(
            color: theme.colorScheme.onSurface,
            background: Paint()..color = MetricColors.of(context).sleepTint,
          ),
        ),
        const TextSpan(text: ' than typical.'),
      ]),
      style: style,
    );
  }
}

String _number(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);

/// Differences from a median can be x.5; show whole units, grouped.
String _delta(num value) =>
    NumberFormat.decimalPattern('en').format(value.abs().round());
String _duration(int minutes) =>
    '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')} min';
String _sleepInsight(MetricComparison sleep) => switch (sleep.status) {
  UsualStatus.noData => 'No sleep data for last night.',
  UsualStatus.learning =>
    'Still learning your usual range (${sleep.sampleDays} of 7 nights).',
  UsualStatus.steady => 'Your sleep was within your usual range.',
  UsualStatus.changed =>
    'You slept ${_delta(sleep.delta!)} min ${sleep.delta! < 0 ? 'less' : 'more'} than typical.',
};
String _comparison(
  MetricComparison metric,
  String unit,
) => switch (metric.status) {
  UsualStatus.noData => 'No data today',
  UsualStatus.learning =>
    'Learning your usual range (${metric.sampleDays} of 7 days)',
  UsualStatus.steady => metric.delta!.round() == 0
      ? 'In your usual range'
      : 'In your usual range (${_delta(metric.delta!)} $unit '
            '${metric.delta! < 0 ? 'under' : 'over'} typical)',
  UsualStatus.changed => metric.delta! < 0
      ? 'Below your usual range (−${_delta(metric.delta!)} $unit)'
      : 'Above your usual range (+${_delta(metric.delta!)} $unit)',
};
String _shortDate(DateTime date) => DateFormat('EEE d MMM', 'en_US').format(date);

/// "Up 1.2 since Mon 9 Nov", "Steady since Mon 9 Nov" or, with one reading,
/// "Your latest cardio fitness score".
String _fitnessChange(CardioFitness fitness) {
  final change = fitness.change;
  if (change == null) {
    return switch (fitness.source) {
      FitnessSource.estimate => fitness.isRange
          ? 'From your resting heart rate, activity and profile'
          : 'From your resting heart rate and age',
      FitnessSource.fitbit => 'Your latest cardio fitness score',
      FitnessSource.test => 'Your first fitness test',
    };
  }
  final since = _shortDate(fitness.since!);
  if (change.abs() < 0.5) return 'Steady since $since';
  return '${change > 0 ? 'Up' : 'Down'} ${_number(change.abs())} since $since';
}

/// A test compares with the one before it, or else with the value it
/// replaces on the card.
String _testChange(CardioFitness test, CardioFitness? other) {
  if (test.change != null || other == null) return _fitnessChange(test);
  final change = test.value - other.value;
  final name = other.estimated ? 'the rough estimate' : "Fitbit's estimate";
  if (change.abs() < 0.5) return 'Close to $name';
  return '${change > 0 ? 'Up' : 'Down'} ${_number((change.abs() * 10).round() / 10)} from $name';
}

/// "VO2 max · Fitbit estimate · Good", "VO2 max · Your test · 12-minute run",
/// or for the app's own "VO2 max · Estimated range" or "VO2 max · Rough
/// estimate", with the reading's date when it is not today. With [askBody],
/// it ends by saying what makes the rough estimate closer.
String _fitnessDetail(
  CardioFitness fitness,
  DateTime today, {
  bool askBody = false,
}) => [
  'VO2 max',
  switch (fitness.source) {
    FitnessSource.estimate => fitness.isRange ? 'Estimated range' : 'Rough estimate',
    FitnessSource.fitbit => 'Fitbit estimate',
    FitnessSource.test => 'Your test · ${guideFor(fitness.testKind!).title}',
  },
  ?fitness.level,
  if (fitness.date != civilDate(today)) 'from ${_shortDate(fitness.date)}',
  if (askBody) 'Add sex, height and weight in Settings',
].join(' · ');
String _lastSynced(DateTime? timestamp) => timestamp == null
    ? 'Last synced: never'
    : 'Last synced: ${DateFormat('MMM d, h:mm a', 'en_US').format(timestamp.toLocal())}';

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    super.key,
    required this.color,
    required this.title,
    required this.value,
    required this.comparison,
    this.secondary,
    this.metric,
    this.footer,
    this.onTap,
  });
  final Color color;
  final String title, value, comparison;
  final String? secondary;
  final MetricComparison? metric;

  /// Extra detail at the bottom of the card, such as sleep stages.
  final Widget? footer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final m = metric;
    final delta = m?.delta;
    // A value outside the usual range gets a direction arrow, one inside a check.
    final arrow = m?.status == UsualStatus.changed && delta != null;
    final inRange = m?.status == UsualStatus.steady;
    final showRange = m != null && m.today != null && m.usual != null &&
        m.low != null && m.high != null;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(AppSpace.l, 12, AppSpace.l, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: MetricLabel(text: title, color: color),
                ),
              ),
              const SizedBox(width: AppSpace.s),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: BigValue(value),
                  ),
                ),
              ),
            ],
          ),
          if (showRange) ...[
            const SizedBox(height: 10),
            UsualRangeBar(
              value: m.today!, usual: m.usual!, low: m.low!, high: m.high!,
              color: color,
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (arrow || inRange) ...[
                Icon(
                  inRange ? Icons.check : delta! < 0 ? Icons.arrow_downward : Icons.arrow_upward,
                  size: 16,
                  color: color,
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(comparison, style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600, fontSize: 15)),
              ),
            ],
          ),
          if (secondary != null) ...[
            const SizedBox(height: 2),
            Padding(
              padding: EdgeInsets.only(left: arrow || inRange ? 22 : 0),
              child: Text(
                secondary!,
                style: theme.textTheme.bodySmall?.copyWith(color: muted, fontSize: 13),
              ),
            ),
          ],
          ?footer,
        ],
      ),
    );
  }
}

/// "THURSDAY 3 DECEMBER" above Today's summary.
class _DateLabel extends StatelessWidget {
  const _DateLabel({required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context) => Text(
    DateFormat('EEEE d MMMM', 'en_US').format(date).toUpperCase(),
    style: AppType.label(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

/// Inside the Cardio fitness card: opens the fitness tests.
class _TestPrompt extends StatelessWidget {
  const _TestPrompt({required this.title, required this.subtitle, required this.onTap});
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amber = FitnessColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.m),
      child: Material(
        color: amber.tint,
        borderRadius: BorderRadius.circular(AppRadius.inset),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('fitness-test-prompt'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: FitnessColors.solid,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.timer_outlined, size: 20, color: AppColors.ink),
                ),
                const SizedBox(width: AppSpace.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 15, fontWeight: FontWeight.w700)),
                      Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13, color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Under a recent test: when to test again, and a way to the tests.
class _RetestRow extends StatelessWidget {
  const _RetestRow({required this.date, required this.onTap});
  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Container(
      margin: const EdgeInsets.only(top: AppSpace.m),
      padding: const EdgeInsets.only(top: AppSpace.xs),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(Icons.event_outlined, size: 18, color: muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Test again from ${_shortDate(date)}',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 13, color: muted),
            ),
          ),
          TextButton(
            key: const Key('fitness-test-tests'),
            onPressed: onTap,
            child: const Text('Tests'),
          ),
        ],
      ),
    );
  }
}
