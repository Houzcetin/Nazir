import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/friends_repository.dart';
import '../domain/friends.dart';
import '../domain/game.dart';
import 'activity_rings.dart';

const _avatarColors = [
  Color(0xFF2F6F62),
  Color(0xFF4F5BC4),
  Color(0xFFC2534D),
  Color(0xFFB7791F),
  Color(0xFF7A4FB0),
  Color(0xFF2B7A9E),
];

/// A round initial in a colour that stays the same for each person.
class FriendAvatar extends StatelessWidget {
  const FriendAvatar({super.key, required this.row, this.size = 36});
  final FriendRow row;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = row.isMe
        ? AppColors.volt
        : _avatarColors[row.userId.codeUnits.fold(0, (a, b) => a + b) % _avatarColors.length];
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Text(
          row.initial,
          style: AppType.number(size * 0.55, color: row.isMe ? AppColors.ink : Colors.white),
        ),
      ),
    );
  }
}

/// A friend's (or the user's) three rings, small.
class MiniRings extends StatelessWidget {
  const MiniRings({super.key, required this.row, this.size = 30});
  final FriendRow row;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = MetricColors.of(context);
    return ActivityRings(
      size: size,
      rings: [
        RingSpec(color: palette.sleep, track: palette.sleepTint, progress: row.sleep),
        RingSpec(color: palette.activity, track: palette.activityTint, progress: row.move),
        RingSpec(color: palette.heart, track: palette.heartTint, progress: row.windDown),
      ],
    );
  }
}

/// One place in the league.
class LeagueRow extends StatelessWidget {
  const LeagueRow({
    super.key,
    required this.rank,
    required this.row,
    required this.metric,
    this.trailing,
    this.onLongPress,
  });

  final int rank;
  final FriendRow row;
  final LeagueMetric metric;
  final Widget? trailing;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final medal = switch (rank) {
      1 => AppColors.points,
      2 => const Color(0xFF9AA3AD),
      3 => const Color(0xFFB0794A),
      _ => theme.colorScheme.onSurfaceVariant,
    };
    final detail = [
      'Lv ${row.level} · ${gearTitle(row.level)}',
      if (metric == LeagueMetric.today && row.pointsToday == 0) 'Rest day so far',
    ].join(' · ');
    return Semantics(
      label: '$rank. ${row.name}, ${row.valueLabel(metric)}, $detail',
      onLongPressHint: onLongPress == null ? null : 'Remove friend',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.inset),
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.s, vertical: AppSpace.s),
          decoration: row.isMe
              ? BoxDecoration(
                  color: AppColors.volt.withValues(
                    alpha: theme.brightness == Brightness.dark ? 0.14 : 0.32,
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.inset),
                )
              : null,
          child: Row(
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  width: 22,
                  child: Text(
                    '$rank',
                    style: AppType.number(24, color: medal),
                  ),
                ),
              ),
              FriendAvatar(row: row),
              const SizedBox(width: AppSpace.m),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: row.isMe ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ExcludeSemantics(child: MiniRings(row: row)),
              const SizedBox(width: AppSpace.m),
              ExcludeSemantics(
                child: Text(
                  row.valueLabel(metric),
                  style: AppType.mono(size: 14, weight: FontWeight.w700, color: theme.colorScheme.onSurface),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// High-five a friend: once a day. Bounces and sends a 🙌 floating up.
class HighFiveButton extends StatefulWidget {
  const HighFiveButton({super.key, required this.friend, required this.onHighFive});
  final FriendRow friend;

  /// Sends the high-five; throws on failure.
  final Future<void> Function() onHighFive;

  @override
  State<HighFiveButton> createState() => _HighFiveButtonState();
}

class _HighFiveButtonState extends State<HighFiveButton> {
  late bool _sent = widget.friend.highFivedByMe;
  int _bursts = 0;

  @override
  void didUpdateWidget(HighFiveButton old) {
    super.didUpdateWidget(old);
    if (widget.friend.highFivedByMe) _sent = true;
  }

  Future<void> _send() async {
    setState(() {
      _sent = true;
      _bursts++;
    });
    try {
      await widget.onHighFive();
    } catch (_) {
      if (!mounted) return;
      setState(() => _sent = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not send the high-five. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final name = widget.friend.name;
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            key: ValueKey(_bursts),
            tween: Tween(begin: _bursts == 0 || still ? 1 : 0.6, end: 1),
            duration: still ? Duration.zero : const Duration(milliseconds: 600),
            curve: Curves.elasticOut,
            builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
            child: IconButton(
              tooltip: _sent ? 'You high-fived $name today' : 'High-five $name',
              onPressed: _sent ? null : _send,
              // Colour emoji ignore text colour, so the states differ by their surface:
              // outlined to send, filled once sent.
              style: IconButton.styleFrom(
                side: _sent ? null : BorderSide(color: theme.colorScheme.outlineVariant),
                disabledBackgroundColor: AppColors.points.withValues(alpha: 0.22),
              ),
              icon: const Text('🙌', style: TextStyle(fontSize: 20)),
            ),
          ),
          if (_bursts > 0 && !still)
            IgnorePointer(
              child: TweenAnimationBuilder<double>(
                key: ValueKey('burst$_bursts'),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, t, child) => Transform.translate(
                  offset: Offset(0, -34 * t),
                  child: Opacity(opacity: (1 - t).clamp(0.0, 1.0), child: child),
                ),
                child: const Text('🙌', style: TextStyle(fontSize: 22)),
              ),
            ),
        ],
      ),
    );
  }
}

/// The league on the Play tab: top three this week, the race and the time left.
class LeagueCard extends ConsumerWidget {
  const LeagueCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(friendBoardProvider);
    final theme = Theme.of(context);
    return board.when(
      skipLoadingOnRefresh: true,
      loading: () => const SizedBox.shrink(),
      error: (_, _) => AppCard(
        child: Row(
          children: [
            const Expanded(child: Text('Could not load your friends league.')),
            TextButton(
              onPressed: () => ref.invalidate(friendBoardProvider),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (board) {
        if (board == null) return const SizedBox.shrink();
        if (!board.hasFriends || !board.sharing || board.friends.isEmpty) {
          return _InviteCta(board: board);
        }
        final table = board.standings(LeagueMetric.week);
        final mine = table.indexWhere((row) => row.isMe);
        final shown = {...table.take(3), if (mine >= 3) table[mine]};
        return AppCard(
          onTap: () => context.push('/play/league'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Friends league',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.number(26, color: theme.colorScheme.onSurface),
                    ),
                  ),
                  Text(
                    board.timeLeft,
                    style: AppType.label(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const Icon(Icons.chevron_right, size: 20),
                ],
              ),
              const SizedBox(height: AppSpace.s),
              for (final row in shown)
                LeagueRow(rank: table.indexOf(row) + 1, row: row, metric: LeagueMetric.week),
              if (board.chaseLine case final line?) ...[
                const SizedBox(height: AppSpace.s),
                Text(
                  line,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _InviteCta extends StatelessWidget {
  const _InviteCta({required this.board});
  final FriendBoard board;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (title, body, action) = switch (board) {
      FriendBoard(hasFriends: false) => (
        'Play with friends',
        'Invite a friend to a weekly league and high-five each other. Friends see '
            'points, rings and streaks, never your health numbers.',
        'Invite a friend',
      ),
      FriendBoard(sharing: false) => (
        'Your friends league is waiting',
        'Turn on sharing to see your friends and show up on their boards.',
        'Turn on sharing',
      ),
      _ => (
        'Your friends league is waiting',
        board.hiddenFriends == 1
            ? '1 friend has not turned on sharing yet.'
            : '${board.hiddenFriends} friends have not turned on sharing yet.',
        'Invite another friend',
      ),
    };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🙌', style: TextStyle(fontSize: 22)),
              const SizedBox(width: AppSpace.s),
              Expanded(child: Text(title, style: AppType.number(26, color: theme.colorScheme.onSurface))),
            ],
          ),
          const SizedBox(height: AppSpace.s),
          Text(
            body,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpace.m),
          FilledButton(
            onPressed: () => context.push('/play/invite'),
            child: Text(action),
          ),
        ],
      ),
    );
  }
}
