import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets/app_card.dart';
import '../../data/friends_repository.dart';
import '../../data/providers.dart';
import 'domain/friends.dart';
import 'widgets/league_widgets.dart';

/// The weekly friends league: rank by this week's points, today's or streaks,
/// and high-five friends.
class LeagueScreen extends ConsumerStatefulWidget {
  const LeagueScreen({super.key});

  @override
  ConsumerState<LeagueScreen> createState() => _LeagueScreenState();
}

class _LeagueScreenState extends ConsumerState<LeagueScreen> {
  LeagueMetric _metric = LeagueMetric.week;

  /// High-fives sent on this screen, kept across ranking changes until the next load.
  final Set<String> _sent = {};

  Future<void> _refresh() async {
    ref.invalidate(todayDateProvider);
    ref.invalidate(friendBoardProvider);
    try {
      await ref.read(friendBoardProvider.future);
    } catch (_) {
      // The screen shows the error with a retry button.
    }
  }

  Future<void> _remove(FriendRow friend) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${friend.name}?'),
        content: const Text('You leave each other\'s league. You can invite each other again later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(friendsRepositoryProvider).removeFriend(friend.userId);
      ref.invalidate(friendBoardProvider);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not remove the friend. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(friendBoardProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Friends league'),
        actions: [
          IconButton(
            tooltip: 'Invite a friend',
            icon: const Icon(Icons.person_add_alt),
            onPressed: () => context.push('/play/invite'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppSpace.page,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: board.when(
                  skipLoadingOnRefresh: true,
                  loading: () => const Padding(
                    padding: EdgeInsets.only(top: AppSpace.xl),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                  error: (_, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AppSpace.l),
                      const Text('Could not load your friends league. Please try again.'),
                      const SizedBox(height: AppSpace.m),
                      OutlinedButton(onPressed: _refresh, child: const Text('Retry')),
                    ],
                  ),
                  data: (board) => board == null ? const SizedBox.shrink() : _content(board),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(FriendBoard board) {
    final theme = Theme.of(context);
    final table = board.standings(_metric);
    final still = MediaQuery.disableAnimationsOf(context);
    final fives = board.highFivedMe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Monday to Sunday · ${board.timeLeft.toLowerCase()}',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpace.m),
        if (fives.isNotEmpty) ...[
          _HighFiveBanner(names: fives),
          const SizedBox(height: AppSpace.m),
        ],
        SegmentedButton<LeagueMetric>(
          showSelectedIcon: false,
          segments: [
            for (final metric in LeagueMetric.values)
              ButtonSegment(value: metric, label: Text(metric.label)),
          ],
          selected: {_metric},
          onSelectionChanged: (selection) => setState(() => _metric = selection.first),
        ),
        const SizedBox(height: AppSpace.m),
        AppCard(
          padding: const EdgeInsets.all(AppSpace.s),
          child: Column(
            children: [
              for (final (i, row) in table.indexed)
                // Rows slide in one after another whenever the ranking changes.
                TweenAnimationBuilder<double>(
                  key: ValueKey('${_metric.name}-${row.userId}'),
                  tween: Tween(begin: still ? 1 : 0, end: 1),
                  duration: still ? Duration.zero : Duration(milliseconds: 320 + 70 * i),
                  curve: Curves.easeOutCubic,
                  builder: (_, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
                  ),
                  child: LeagueRow(
                    rank: i + 1,
                    row: row,
                    metric: _metric,
                    onLongPress: row.isMe ? null : () => _remove(row),
                    trailing: row.isMe
                        ? const SizedBox(width: 48)
                        : HighFiveButton(
                            key: ValueKey('five-${row.userId}'),
                            friend: _sent.contains(row.userId)
                                ? row.copyWith(highFivedByMe: true)
                                : row,
                            onHighFive: () async {
                              await ref.read(friendsRepositoryProvider).highFive(row.userId);
                              _sent.add(row.userId);
                            },
                          ),
                  ),
                ),
              if (table.length < 2)
                Padding(
                  padding: const EdgeInsets.all(AppSpace.m),
                  child: Text(
                    'No friends on your board yet.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
        if (board.chaseLine case final line? when _metric == LeagueMetric.week) ...[
          const SizedBox(height: AppSpace.m),
          Text(line, style: theme.textTheme.bodyMedium),
        ],
        if (board.hiddenFriends > 0) ...[
          const SizedBox(height: AppSpace.m),
          Text(
            !board.sharing
                ? 'Turn on sharing to see your friends here.'
                : board.hiddenFriends == 1
                ? '1 friend has not turned on sharing yet.'
                : '${board.hiddenFriends} friends have not turned on sharing yet.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: AppSpace.l),
        OutlinedButton.icon(
          onPressed: () => context.push('/play/invite'),
          icon: const Icon(Icons.person_add_alt),
          label: const Text('Invite a friend'),
        ),
        const SizedBox(height: AppSpace.l),
        Text(
          'Friends see points, rings and streaks. Never your sleep, heart rate or steps. '
          'Long-press a friend to remove them.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _HighFiveBanner extends StatelessWidget {
  const _HighFiveBanner({required this.names});
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = switch (names) {
      [final one] => '$one high-fived you today',
      [final one, final two] => '$one and $two high-fived you today',
      [final one, ...final rest] => '$one and ${rest.length} others high-fived you today',
      [] => '',
    };
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0.85, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: Curves.elasticOut,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.l, vertical: AppSpace.m),
        decoration: BoxDecoration(
          color: AppColors.points.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(AppRadius.inset),
        ),
        child: Row(
          children: [
            const ExcludeSemantics(child: Text('🙌', style: TextStyle(fontSize: 22))),
            const SizedBox(width: AppSpace.m),
            Expanded(child: Text(text, style: theme.textTheme.titleSmall)),
          ],
        ),
      ),
    );
  }
}
