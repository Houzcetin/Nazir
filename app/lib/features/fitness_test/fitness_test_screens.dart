import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/widgets/app_card.dart';
import '../../data/daily_metrics.dart';
import '../../data/fitness_test_repository.dart';
import '../../data/providers.dart';
import '../today/domain/cardio_fitness.dart';
import 'domain/fitness_tests.dart';

/// Cardio fitness amber, with a tint and a text shade that pass contrast.
class FitnessColors {
  const FitnessColors._(this.tint, this.text);
  static const solid = AppColors.points;
  final Color tint, text;

  static FitnessColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const FitnessColors._(Color(0x29E2A93B), Color(0xFFF0C46A))
      : const FitnessColors._(Color(0xFFFBF0DA), Color(0xFF8A5A00));
}

IconData testIcon(FitnessTestKind kind) => switch (kind) {
  FitnessTestKind.run12min => Icons.timer_outlined,
  FitnessTestKind.run2400m => Icons.directions_run,
  FitnessTestKind.walk1600m => Icons.directions_walk,
};

/// The bottom sheet listing the tests; the chosen one opens full screen.
/// [baseline] is what Today shows now, for the comparison on the result.
Future<void> showFitnessTestPicker(
  BuildContext context, {
  CardioFitness? baseline,
}) async {
  final kind = await showModalBottomSheet<FitnessTestKind>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _TestPicker(),
  );
  if (kind == null || !context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => FitnessTestScreen(kind: kind, baseline: baseline),
    ),
  );
}

class _TestPicker extends StatelessWidget {
  const _TestPicker();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Stagger(
          children: [
            Text('Fitness test', style: AppType.number(34)),
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.s, bottom: AppSpace.l),
              child: Text(
                'Do a short test with any watch or running app, then enter your '
                'result. It gives a much closer VO2 max than the estimate from '
                'your resting heart rate.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            for (final (i, guide) in testGuides.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _TestOption(
                  guide: guide,
                  recommended: i == 0,
                  onTap: () => Navigator.of(context).pop(guide.kind),
                ),
              ),
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Not now'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TestOption extends StatelessWidget {
  const _TestOption({
    required this.guide,
    required this.recommended,
    required this.onTap,
  });
  final TestGuide guide;
  final bool recommended;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final amber = FitnessColors.of(context);
    return AppCard(
      key: Key('test-option-${guide.kind.code}'),
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: recommended ? FitnessColors.solid : amber.tint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              testIcon(guide.kind),
              size: 22,
              color: recommended ? AppColors.ink : amber.text,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpace.s,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(guide.title, style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700)),
                    if (recommended)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: scheme.secondary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'RECOMMENDED',
                          style: AppType.label(size: 11, color: scheme.onSecondary),
                        ),
                      ),
                  ],
                ),
                Text(guide.summary, style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant)),
                const SizedBox(height: 3),
                Text(guide.meta, style: AppType.mono(size: 11, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

enum _Step { guide, enter, result }

/// How to do one test, entering the result, and the VO2 max it gives.
class FitnessTestScreen extends ConsumerStatefulWidget {
  const FitnessTestScreen({super.key, required this.kind, this.baseline});
  final FitnessTestKind kind;
  final CardioFitness? baseline;

  @override
  ConsumerState<FitnessTestScreen> createState() => _FitnessTestScreenState();
}

class _FitnessTestScreenState extends ConsumerState<FitnessTestScreen> {
  var _step = _Step.guide;
  var _forward = true;
  var _saving = false;
  late DateTime _date;
  late TestInput _input;

  /// True when the age comes from the birth year in Settings.
  var _ageKnown = false;

  TestGuide get _guide => guideFor(widget.kind);

  @override
  void initState() {
    super.initState();
    final today = civilDate(ref.read(todayDateProvider));
    _date = today;
    final profile = ref.read(profileProvider).value;
    final birthYear = profile?.birthYear;
    final tests = ref.read(fitnessTestsProvider).value ?? const <FitnessTest>[];
    final lastWalk = tests.where((t) => t.weightKg != null).firstOrNull;
    // The weight in Settings first, on the form's half-kilo steps and range.
    final savedWeight = profile?.weightKg == null
        ? null
        : ((profile!.weightKg! * 2).round() / 2).clamp(35.0, 180.0);
    _ageKnown = birthYear != null;
    _input = TestInput(
      distanceM: 2400,
      runSeconds: 720,
      walkSeconds: 900,
      heartRate: 130,
      weightKg: savedWeight ?? lastWalk?.weightKg ?? 75,
      age: birthYear == null
          ? tests.map((t) => t.age).nonNulls.firstOrNull ?? 30
          : (today.year - birthYear).clamp(10, 110),
      sex: profile?.sex ?? tests.firstOrNull?.sex,
    );
  }

  void _go(_Step step, {bool forward = true}) => setState(() {
    _step = step;
    _forward = forward;
  });

  void _back() => switch (_step) {
    _Step.guide => Navigator.of(context).pop(),
    _Step.enter => _go(_Step.guide, forward: false),
    _Step.result => _go(_Step.enter, forward: false),
  };

  Future<void> _save() async {
    final test = _input.toTest(widget.kind, _date);
    final userId = ref.read(currentUserProvider)?.id;
    if (test == null || userId == null || _saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(fitnessTestRepositoryProvider).saveTest(userId, test);
      ref.invalidate(fitnessTestsProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(
        content: Text('Saved. Cardio fitness now shows your test.'),
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(const SnackBar(
        content: Text('Could not save. Check your connection and try again.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final page = switch (_step) {
      _Step.guide => _GuidePage(guide: _guide, onDone: () => _go(_Step.enter)),
      _Step.enter => _EnterPage(
        guide: _guide,
        input: _input,
        ageKnown: _ageKnown,
        date: _date,
        today: civilDate(ref.read(todayDateProvider)),
        onInput: (input) => setState(() => _input = input),
        onDate: (date) => setState(() => _date = date),
        onDone: () => _go(_Step.result),
      ),
      _Step.result => _ResultPage(
        guide: _guide,
        input: _input,
        date: _date,
        baseline: widget.baseline,
        saving: _saving,
        onSave: _save,
        onDiscard: () => Navigator.of(context).pop(),
      ),
    };
    return PopScope(
      canPop: _step == _Step.guide,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: Row(
                  mainAxisAlignment: _step == _Step.result
                      ? MainAxisAlignment.end
                      : MainAxisAlignment.start,
                  children: [
                    IconButton.filledTonal(
                      key: const Key('fitness-test-back'),
                      tooltip: _step == _Step.result ? 'Back to your result' : 'Back',
                      onPressed: _back,
                      icon: Icon(_step == _Step.result ? Icons.close : Icons.arrow_back),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 420),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final incoming = child.key == ValueKey(_step);
                    final from = (incoming == _forward) ? 0.12 : -0.12;
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(begin: Offset(from, 0), end: Offset.zero)
                            .animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(key: ValueKey(_step), child: page),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A scrolling page with its main action pinned at the bottom.
class _Page extends StatelessWidget {
  const _Page({required this.children, required this.actions});
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Stagger(children: children),
        ),
      ),
      Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: actions,
        ),
      ),
    ],
  );
}

class _Kicker extends StatelessWidget {
  const _Kicker(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: AppType.label(color: FitnessColors.of(context).text),
  );
}

class _GuidePage extends StatelessWidget {
  const _GuidePage({required this.guide, required this.onDone});
  final TestGuide guide;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final amber = FitnessColors.of(context);
    final palette = MetricColors.of(context);
    return _Page(
      actions: [
        FilledButton(
          key: const Key('fitness-test-done'),
          onPressed: onDone,
          child: const Text("I've done it, enter my result"),
        ),
      ],
      children: [
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: FitnessColors.solid,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(testIcon(guide.kind), size: 28, color: AppColors.ink),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Kicker(guide.kicker),
                  Text(guide.title, style: AppType.number(40)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(guide.about, style: theme.textTheme.bodyLarge?.copyWith(
          color: scheme.onSurfaceVariant)),
        const SizedBox(height: 14),
        Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          children: [
            for (final chip in guide.chips)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: scheme.outline, width: 1.5),
                ),
                child: Text(chip, style: theme.textTheme.labelLarge),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.l),
        const SectionHeader("What you'll do"),
        for (final (i, step) in guide.steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: amber.tint, shape: BoxShape.circle),
                  child: Text('${i + 1}', style: AppType.mono(
                    size: 13, color: amber.text, weight: FontWeight.w700)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(step, style: theme.textTheme.bodyLarge),
                  ),
                ),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: palette.heartTint,
            borderRadius: BorderRadius.circular(AppRadius.inset),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 20, color: palette.heart),
              const SizedBox(width: AppSpace.m),
              Expanded(
                child: Text(
                  'Stop if you feel dizzy, have chest pain or get unusually short '
                  'of breath. With a heart condition, check with your doctor first.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EnterPage extends StatelessWidget {
  const _EnterPage({
    required this.guide,
    required this.input,
    required this.ageKnown,
    required this.date,
    required this.today,
    required this.onInput,
    required this.onDate,
    required this.onDone,
  });
  final TestGuide guide;
  final TestInput input;
  final bool ageKnown;
  final DateTime date, today;
  final ValueChanged<TestInput> onInput;
  final ValueChanged<DateTime> onDate;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final amber = FitnessColors.of(context);
    final vo2 = input.vo2For(guide.kind);
    final sex = input.sex;
    final level = vo2 == null || sex == null
        ? null
        : LevelBands.forPerson(input.age, sex).levelOf(vo2);
    final walk = guide.kind == FitnessTestKind.walk1600m;
    final fields = <Widget>[
      if (guide.kind == FitnessTestKind.run12min)
        _NumberField(
          key: const Key('field-distance'),
          label: 'Distance in 12 minutes',
          value: input.distanceM.toDouble(),
          min: 1000,
          max: 4500,
          step: 10,
          bump: 50,
          unit: 'm',
          format: (v) => NumberFormat.decimalPattern('en').format(v.round()),
          onChanged: (v) => onInput(input.copyWith(distanceM: v.round())),
        ),
      if (guide.kind == FitnessTestKind.run2400m)
        _NumberField(
          key: const Key('field-time'),
          label: 'Time for 2.4 km',
          value: input.runSeconds.toDouble(),
          min: 420,
          max: 1800,
          step: 1,
          bump: 5,
          unit: 'min',
          format: (v) => minutesSeconds(v.round()),
          onChanged: (v) => onInput(input.copyWith(runSeconds: v.round())),
        ),
      if (walk) ...[
        _NumberField(
          key: const Key('field-time'),
          label: 'Time for 1.6 km',
          value: input.walkSeconds.toDouble(),
          min: 600,
          max: 1800,
          step: 1,
          bump: 5,
          unit: 'min',
          format: (v) => minutesSeconds(v.round()),
          onChanged: (v) => onInput(input.copyWith(walkSeconds: v.round())),
        ),
        _NumberField(
          key: const Key('field-heart-rate'),
          label: 'Heart rate at the finish',
          value: input.heartRate.toDouble(),
          min: 60,
          max: 220,
          step: 1,
          bump: 1,
          unit: 'bpm',
          format: (v) => '${v.round()}',
          onChanged: (v) => onInput(input.copyWith(heartRate: v.round())),
        ),
        _NumberField(
          key: const Key('field-weight'),
          label: 'Your weight',
          value: input.weightKg,
          min: 35,
          max: 180,
          step: 0.5,
          bump: 0.5,
          unit: 'kg',
          format: (v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1),
          onChanged: (v) => onInput(input.copyWith(weightKg: (v * 2).round() / 2)),
        ),
      ],
      if (!ageKnown)
        _NumberField(
          key: const Key('field-age'),
          label: 'Your age',
          value: input.age.toDouble(),
          min: 13,
          max: 100,
          step: 1,
          bump: 1,
          unit: 'years',
          format: (v) => '${v.round()}',
          onChanged: (v) => onInput(input.copyWith(age: v.round())),
        ),
    ];
    return _Page(
      actions: [
        FilledButton(
          key: const Key('fitness-test-see-result'),
          onPressed: vo2 == null || sex == null ? null : onDone,
          child: const Text('See my VO2 max'),
        ),
      ],
      children: [
        _Kicker(guide.title),
        Text('Your result', style: AppType.number(40)),
        const SizedBox(height: 14),
        for (final field in fields) ...[field, const SizedBox(height: AppSpace.m)],
        AppCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('SEX', style: AppType.label(size: 15, color: scheme.onSurfaceVariant)),
              const SizedBox(height: AppSpace.s),
              SegmentedButton<Sex>(
                key: const Key('field-sex'),
                emptySelectionAllowed: true,
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: Sex.female, label: Text('Woman')),
                  ButtonSegment(value: Sex.male, label: Text('Man')),
                ],
                selected: {?sex},
                onSelectionChanged: (s) {
                  if (s.isNotEmpty) onInput(input.copyWith(sex: s.first));
                },
              ),
              const SizedBox(height: 6),
              Text(
                walk
                    ? 'The walk formula and the level bands differ for women and men.'
                    : 'The level bands differ for women and men.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.m),
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: amber.tint,
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('VO2 MAX', style: AppType.label(color: amber.text)),
                    Text(
                      level != null
                          ? '${level.label} for your age'
                          : sex == null
                          ? 'Choose woman or man above'
                          : 'Check the numbers you entered',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Text(
                vo2 == null ? '—' : vo2.toStringAsFixed(1),
                key: const Key('fitness-test-live-value'),
                style: AppType.mono(size: 26, weight: FontWeight.w700),
              ),
              Text(' ml/kg/min', style: AppType.label(size: 13, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s),
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text('Test date', style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant)),
              ),
            ),
            TextButton(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: today.subtract(const Duration(days: 60)),
                  lastDate: today,
                );
                if (picked != null) onDate(civilDate(picked));
              },
              child: Text(date == today
                  ? 'Today, ${DateFormat('d MMM', 'en_US').format(date)}'
                  : DateFormat('EEE d MMM', 'en_US').format(date)),
            ),
          ],
        ),
      ],
    );
  }
}

/// A big number with − and + buttons and a slider under it.
class _NumberField extends StatelessWidget {
  const _NumberField({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.bump,
    required this.unit,
    required this.format,
    required this.onChanged,
  });
  final String label, unit;
  final double value, min, max, step, bump;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  void _set(double v) => onChanged(v.clamp(min, max));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label.toUpperCase(), style: AppType.label(size: 15, color: muted)),
          const SizedBox(height: 6),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'Less',
                onPressed: value <= min ? null : () => _set(value - bump),
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: format(value), style: AppType.number(60)),
                      TextSpan(text: ' $unit', style: AppType.label(size: 20, color: muted)),
                    ]),
                    semanticsLabel: '$label: ${format(value)} $unit',
                  ),
                ),
              ),
              IconButton.outlined(
                tooltip: 'More',
                onPressed: value >= max ? null : () => _set(value + bump),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: FitnessColors.solid,
              thumbColor: FitnessColors.solid,
              inactiveTrackColor: scheme.outlineVariant,
              overlayColor: FitnessColors.solid.withValues(alpha: 0.16),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: ((max - min) / step).round(),
              label: format(value),
              onChanged: _set,
            ),
          ),
          Row(
            children: [
              Text(format(min), style: AppType.mono(size: 11, color: muted)),
              const Spacer(),
              Text(format(max), style: AppType.mono(size: 11, color: muted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultPage extends StatelessWidget {
  const _ResultPage({
    required this.guide,
    required this.input,
    required this.date,
    required this.baseline,
    required this.saving,
    required this.onSave,
    required this.onDiscard,
  });
  final TestGuide guide;
  final TestInput input;
  final DateTime date;
  final CardioFitness? baseline;
  final bool saving;
  final VoidCallback onSave, onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final amber = FitnessColors.of(context);
    final value = input.vo2For(guide.kind) ?? 0;
    final bands = LevelBands.forPerson(input.age, input.sex ?? Sex.female);
    final level = bands.levelOf(value);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final base = baseline;
    final delta = base == null ? null : value - base.value;
    final retest = date.add(const Duration(days: retestAfterDays));
    return _Page(
      actions: [
        FilledButton(
          key: const Key('fitness-test-save'),
          onPressed: saving ? null : onSave,
          child: saving
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
              : const Text('Save to Cardio fitness'),
        ),
        const SizedBox(height: AppSpace.xs),
        TextButton(onPressed: saving ? null : onDiscard, child: const Text('Discard')),
      ],
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value),
          duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 1200),
          curve: Curves.easeOutCubic,
          builder: (context, shown, _) => Column(
            children: [
              Center(child: _Kicker('Your VO2 max · ${guide.title}')),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  shown.toStringAsFixed(1),
                  key: const Key('fitness-test-result-value'),
                  semanticsLabel: '${value.toStringAsFixed(1)} millilitres per kilogram per minute',
                  style: AppType.number(104),
                ),
              ),
              Center(child: Text('ml/kg/min', style: AppType.label(size: 16, color: muted))),
              const SizedBox(height: AppSpace.l),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(level.label, style: AppType.number(30, color: amber.text)),
                        const SizedBox(width: AppSpace.s),
                        Expanded(
                          child: Text(
                            '${input.sex == Sex.male ? 'men' : 'women'} aged ${bands.ageGroup}',
                            textAlign: TextAlign.end,
                            style: theme.textTheme.bodySmall?.copyWith(color: muted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _LevelScale(
                      position: bands.position(shown),
                      filled: level.index,
                      animate: !reduceMotion,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final l in FitnessLevel.values)
                          Expanded(
                            child: Text(
                              l.label,
                              textAlign: TextAlign.center,
                              style: AppType.label(size: 12, color: muted).copyWith(
                                letterSpacing: 0.4,
                                fontWeight: l == level ? FontWeight.w700 : FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.l),
        if (base != null && delta != null) ...[
          _InfoRow(
            icon: delta.abs() < 0.5
                ? Icons.drag_handle
                : delta > 0
                ? Icons.arrow_upward
                : Icons.arrow_downward,
            iconColor: amber.text,
            iconBackground: amber.tint,
            title: delta.abs() < 0.5
                ? 'Close to ${_baselineName(base)}'
                : '${delta.abs().toStringAsFixed(1)} ${delta > 0 ? 'above' : 'below'} '
                      '${_baselineName(base)}',
            body: switch (base.source) {
              FitnessSource.estimate =>
                'Your resting heart rate suggested ${_short(base.value)}. A field test '
                    'is much closer to what a lab would measure, so Today will show '
                    'this number from now on.',
              FitnessSource.fitbit =>
                'Fitbit estimated ${_short(base.value)}. Today will show your test '
                    'for the next few months.',
              FitnessSource.test =>
                'Your last test gave ${_short(base.value)}.',
            },
          ),
          const SizedBox(height: AppSpace.l),
        ],
        _InfoRow(
          icon: Icons.event_outlined,
          iconColor: muted,
          iconBackground: scheme.surfaceContainerHigh,
          title: 'Test again in 6 weeks',
          body: 'Around ${DateFormat('EEE d MMM', 'en_US').format(retest)}. VO2 max '
              'moves slowly: same test, same route, and you will see real progress.',
        ),
      ],
    );
  }
}

String _short(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

String _baselineName(CardioFitness base) => switch (base.source) {
  FitnessSource.estimate => 'your rough estimate',
  FitnessSource.fitbit => "Fitbit's estimate",
  FitnessSource.test => 'your last test',
};

/// Five bands that fill in one after another, and a marker at [position].
class _LevelScale extends StatelessWidget {
  const _LevelScale({required this.position, required this.filled, required this.animate});
  final double position;
  final int filled;
  final bool animate;

  static const _colors = [
    Color(0xFF6F7A99),
    Color(0xFFB58E4A),
    AppColors.points,
    Color(0xFFE8BE5E),
    AppColors.volt,
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 22,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 6,
                height: 10,
                child: Row(
                  children: [
                    for (var i = 0; i < 5; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: animate ? 0 : 1, end: 1),
                          duration: Duration(milliseconds: animate ? 600 + i * 90 : 0),
                          curve: Interval(i * 90 / (600 + i * 90), 1, curve: Curves.easeOutCubic),
                          builder: (_, t, _) => Transform.scale(
                            scaleX: t,
                            alignment: Alignment.centerLeft,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: i <= filled ? _colors[i] : scheme.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Positioned(
                left: math.max(0, math.min(width - 22, position * width - 11)),
                top: 0,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: scheme.secondary,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.surfaceContainerLowest, width: 4),
                    boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 2))],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.title,
    required this.body,
  });
  final IconData icon;
  final Color iconColor, iconBackground;
  final String title, body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: iconBackground, borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: AppSpace.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(body, style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Children rise and fade in one after another when first shown.
class Stagger extends StatefulWidget {
  const Stagger({super.key, required this.children});
  final List<Widget> children;

  @override
  State<Stagger> createState() => _StaggerState();
}

class _StaggerState extends State<Stagger> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating && _controller.value == 0) {
      _controller.forward();
    }
  }

  final _curves = <CurvedAnimation>[];

  CurvedAnimation _curve(int i) {
    while (_curves.length <= i) {
      final start = math.min(_curves.length, 8) * 0.05;
      _curves.add(CurvedAnimation(
        parent: _controller,
        curve: Interval(start, math.min(1, start + 0.6), curve: Curves.easeOutCubic),
      ));
    }
    return _curves[i];
  }

  @override
  void dispose() {
    for (final curve in _curves) {
      curve.dispose();
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, child) in widget.children.indexed)
        FadeTransition(
          opacity: _curve(i),
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(_curve(i)),
            child: child,
          ),
        ),
    ],
  );
}
