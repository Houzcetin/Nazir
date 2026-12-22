import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/widgets/app_card.dart';
import '../../data/challenges_repository.dart';
import '../../data/friends_repository.dart';
import '../../data/game_repository.dart';
import '../../data/providers.dart';
import 'domain/game.dart';
import 'ozzie/ozzie_view.dart';
import 'track/race_cards.dart';
import 'widgets/activity_rings.dart';
import 'widgets/league_widgets.dart';

/// Play: Ozzie, today's three rings, the streak and the week's points.
class PlayScreen extends ConsumerWidget {
  const PlayScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(todayDateProvider);
    ref.invalidate(connectionProvider);
    ref.invalidate(gameProvider);
    ref.invalidate(friendBoardProvider);
    ref.invalidate(challengesProvider);
    try {
      await ref.read(gameProvider.future);
    } catch (_) {
      // The screen shows the error state with a retry button.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final game = ref.watch(gameProvider);
    final streak = game.value?.streak ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Play'),
        actions: [
          if (streak > 0)
            Padding(
              padding: const EdgeInsets.only(right: AppSpace.l),
              child: _StreakPill(days: streak),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppSpace.page,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: game.when(
                  skipLoadingOnRefresh: false,
                  loading: () => const Padding(
                    padding: EdgeInsets.only(top: AppSpace.xl),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                  error: (_, _) => _Problem(onRetry: () => _refresh(ref)),
                  data: (state) => state == null
                      ? const _NotConnected()
                      : _Content(state: state),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.state});
  final GameState state;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _OzzieCard(state: state),
      const SizedBox(height: AppSpace.m),
      if (state.hasRings) ...[
        _RingsCard(state: state),
        const SizedBox(height: AppSpace.m),
        const _League(),
        const ChallengesSection(),
        _WeekCard(state: state),
      ] else ...[
        AppCard(
          child: Text(
            'Your rings appear after your next sync. Close them to earn points '
            'and help ${state.name} level up.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        const SizedBox(height: AppSpace.m),
        const _League(),
        const ChallengesSection(),
      ],
    ],
  );
}

/// The league card with the gap below it; nothing while the board loads or without a backend.
class _League extends ConsumerWidget {
  const _League();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = switch (ref.watch(friendBoardProvider)) {
      AsyncData(value: null) || AsyncLoading(hasValue: false) => true,
      _ => false,
    };
    if (hidden) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.only(bottom: AppSpace.m),
      child: LeagueCard(),
    );
  }
}

class _StreakPill extends StatelessWidget {
  const _StreakPill({required this.days});
  final int days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Semantics(
      label: '$days-day streak',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF3A2E14) : const Color(0xFFFFF4DF),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: dark ? const Color(0xFF5A4620) : const Color(0xFFF1DDB4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.local_fire_department, size: 18, color: AppColors.points),
            const SizedBox(width: 4),
            Text(
              '$days-day streak',
              style: theme.textTheme.labelLarge?.copyWith(
                color: dark ? const Color(0xFFF3D9A4) : const Color(0xFF7A5208),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OzzieCard extends StatelessWidget {
  const _OzzieCard({required this.state});
  final GameState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (into, span) = state.levelProgress;
    return AppCard(
      child: Row(
        children: [
          OzzieView(
            mood: state.mood,
            level: state.level,
            size: 96,
            semanticLabel: '${state.name}, your running buddy, ${state.mood.name}',
          ),
          const SizedBox(width: AppSpace.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(state.title, style: AppType.number(28, color: theme.colorScheme.onSurface)),
                const SizedBox(height: AppSpace.xs),
                Text(
                  state.reason,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpace.s),
                Text(
                  '“${state.line}”',
                  style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
                ),
                const SizedBox(height: AppSpace.m),
                Semantics(
                  label: 'Level ${state.level}, ${gearTitle(state.level)}, '
                      '$into of $span XP to the next level',
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpace.s,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Lv ${state.level} · ${gearTitle(state.level)}',
                            style: AppType.label(size: 14, color: theme.colorScheme.primary),
                          ),
                          Text(
                            '$into/$span XP',
                            style: AppType.mono(size: 12, color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: theme.colorScheme.onSurface, width: 1.5),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: span == 0 ? 0 : into / span),
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 1200),
                            curve: Curves.easeOutCubic,
                            builder: (_, value, _) => LinearProgressIndicator(
                              value: value,
                              minHeight: 9,
                              color: AppColors.volt,
                              backgroundColor: theme.colorScheme.surfaceContainerHighest,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _percent(double? value) => value == null ? '—' : '${(value * 100).round()}%';

class _RingsCard extends StatelessWidget {
  const _RingsCard({required this.state});
  final GameState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MetricColors.of(context);
    final today = state.todayRings ?? RingDay(date: state.today);
    final steps = NumberFormat.decimalPattern();
    final sleepGoal = today.sleepGoalMinutes;
    final sleepGoalText = sleepGoal % 60 == 0
        ? '${sleepGoal ~/ 60} h'
        : '${sleepGoal ~/ 60} h ${sleepGoal % 60} min';
    final stepsLeft = ((1 - (today.move ?? 0)) * today.stepGoal / 100).round() * 100;

    Widget legend(String label, String status, String detail, Color color) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label · $status',
            style: AppType.label(size: 16, color: color),
          ),
          Text(
            detail,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );

    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ActivityRings(
            size: 124,
            semanticLabel: 'Today\'s rings: sleep ${_percent(today.sleep)}, '
                'move ${_percent(today.move)}, wind-down '
                '${today.windDown == null ? 'tonight' : _percent(today.windDown)}',
            rings: [
              RingSpec(color: palette.sleep, track: palette.sleepTint, progress: today.sleep),
              RingSpec(color: palette.activity, track: palette.activityTint, progress: today.move),
              RingSpec(color: palette.heart, track: palette.heartTint, progress: today.windDown),
            ],
          ),
          const SizedBox(width: AppSpace.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Today',
                  style: AppType.label(color: theme.colorScheme.onSurfaceVariant),
                ),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: '${today.points}',
                      style: AppType.number(48, color: theme.colorScheme.onSurface),
                    ),
                    TextSpan(
                      text: ' / 100 pts',
                      style: AppType.label(size: 15, color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ]),
                ),
                legend(
                  'Sleep',
                  today.sleep == null ? 'no data' : today.sleepClosed ? 'closed' : _percent(today.sleep),
                  'Goal: $sleepGoalText',
                  palette.sleep,
                ),
                legend(
                  'Move',
                  today.move == null ? 'no data' : today.moveClosed ? 'closed' : _percent(today.move),
                  today.moveClosed || today.move == null
                      ? 'Goal: ${steps.format(today.stepGoal)} steps'
                      : 'About ${steps.format(stepsLeft)} steps to go',
                  palette.activity,
                ),
                legend(
                  'Wind-down',
                  today.windDown == null
                      ? 'tonight'
                      : today.windDownClosed
                      ? 'closed'
                      : _percent(today.windDown),
                  'In bed by ${today.bedtimeTarget}',
                  palette.heart,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.state});
  final GameState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byDay = {for (final day in state.days) DateUtils.dateOnly(day.date): day};
    final days = [
      for (var back = 6; back >= 0; back--)
        DateUtils.dateOnly(state.today.subtract(Duration(days: back))),
    ];
    final weekday = DateFormat.E();
    final still = MediaQuery.disableAnimationsOf(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Last 7 days',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.number(26, color: theme.colorScheme.onSurface),
                ),
              ),
              Text(
                '${state.weekPoints} pts',
                style: AppType.mono(size: 15, weight: FontWeight.w700, color: theme.colorScheme.primary),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.m),
          Semantics(
            label: [
              for (final date in days) '${weekday.format(date)} ${byDay[date]?.points ?? 0} points',
            ].join(', '),
            excludeSemantics: true,
            child: SizedBox(
              height: 96,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final date in days)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: (byDay[date]?.points ?? 0) / 100),
                            duration: still ? Duration.zero : const Duration(milliseconds: 900),
                            curve: Curves.easeOutCubic,
                            builder: (_, value, _) => Container(
                              width: 22,
                              height: 4 + 64 * value,
                              decoration: BoxDecoration(
                                color: date == days.last
                                    ? AppColors.volt
                                    : theme.colorScheme.primary.withValues(alpha: 0.35),
                                border: date == days.last
                                    ? Border.all(color: AppColors.ink, width: 1.5)
                                    : null,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpace.xs),
                          Text(
                            weekday.format(date).substring(0, 1),
                            style: AppType.label(
                              size: 12,
                              color: date == days.last
                                  ? theme.colorScheme.onSurface
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.m),
          Text(
            [
              if (state.bestStreak > 0) 'Best streak: ${state.bestStreak} days.',
              state.freezeAvailable
                  ? 'Streak freeze ready: one missed day a week is forgiven.'
                  : 'Streak freeze used this week.',
            ].join(' '),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _NotConnected extends StatelessWidget {
  const _NotConnected();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Column(
        children: [
          const OzzieView(
            mood: OzzieMood.content,
            level: 1,
            size: 110,
            semanticLabel: 'Ozzie, your running buddy, waving',
          ),
          const SizedBox(height: AppSpace.l),
          Text(
            'Meet Ozzie, your running buddy',
            style: AppType.number(32, color: theme.colorScheme.onSurface),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpace.s),
          Text(
            'Connect Google Health and Ozzie turns your sleep, movement and bedtime '
            'into three daily rings, points and streaks.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpace.xl),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => context.go('/connect'),
              child: const Text('Connect Google Health'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: AppSpace.l),
      const Text('Could not load Play. Please try again.'),
      const SizedBox(height: AppSpace.m),
      OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
    ],
  );
}
