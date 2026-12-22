import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../data/challenges_repository.dart';
import '../../../data/friends_repository.dart';
import '../domain/challenges.dart';
import '../ozzie/ozzie_view.dart';
import 'oval_track.dart';
import 'race_cards.dart';
import 'track_style.dart';

/// One challenge, at night under the floodlights: the duel on the oval with the
/// timing board, or the relay's stretches of track.
class ChallengeScreen extends ConsumerWidget {
  const ChallengeScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(challengesProvider);
    final challenge = async.value?.byId(id);
    return Theme(
      data: Theme.of(context).copyWith(brightness: Brightness.dark),
      child: Scaffold(
        backgroundColor: TrackColors.night,
        appBar: AppBar(
          backgroundColor: TrackColors.night,
          foregroundColor: Colors.white,
          title: Text(
            challenge?.title ?? 'Challenge',
            style: TrackType.body(size: 17, weight: FontWeight.w700, color: Colors.white),
          ),
        ),
        body: switch (async) {
          AsyncError() when challenge == null => _Message(
            text: 'Could not load the challenge.',
            action: 'Try again',
            onPressed: () => ref.invalidate(challengesProvider),
          ),
          _ when challenge == null && async.isLoading => const Center(
            child: CircularProgressIndicator(color: TrackColors.volt),
          ),
          _ when challenge == null => const _Message(text: 'This challenge is no longer here.'),
          _ => RefreshIndicator(
            color: TrackColors.night,
            backgroundColor: TrackColors.volt,
            onRefresh: () async {
              ref.invalidate(challengesProvider);
              try {
                await ref.read(challengesProvider.future);
              } catch (_) {}
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 32),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: challenge.isDuel
                        ? _DuelView(challenge: challenge)
                        : _RelayView(challenge: challenge),
                  ),
                ),
              ],
            ),
          ),
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onPressed});
  final String text;
  final String? action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center, style: TrackType.body(size: 16, color: TrackColors.mist)),
          if (action != null) ...[
            const SizedBox(height: 16),
            TrackButton(label: action!, onPressed: onPressed, night: true),
          ],
        ],
      ),
    ),
  );
}

String _weekday(DateTime date) => DateFormat.EEEE().format(date);

/// Plays the opening animation once; instant when animations are off.
class _Opening extends ConsumerStatefulWidget {
  const _Opening({required this.duration, required this.builder, this.loop = false});
  final Duration duration;
  final bool loop;
  final Widget Function(BuildContext context, double t, double wag) builder;

  @override
  ConsumerState<_Opening> createState() => _OpeningState();
}

class _OpeningState extends ConsumerState<_Opening> with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(vsync: this, duration: widget.duration);
  late final AnimationController _wag = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = 1;
      _wag.stop();
    } else {
      if (_open.value == 0) _open.forward();
      if (widget.loop && ref.read(ambientMotionProvider) && !_wag.isAnimating) _wag.repeat();
    }
  }

  @override
  void dispose() {
    _open.dispose();
    _wag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_open, _wag]),
    builder: (context, _) =>
        widget.builder(context, _open.value, math.sin(_wag.value * 2 * math.pi)),
  );
}

class _DuelView extends StatelessWidget {
  const _DuelView({required this.challenge});
  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final me = c.me, them = c.opponent;
    final themName = them?.name ?? 'Friend';
    final lead = c.lead;
    final waiting = them?.status == MemberStatus.invited;
    final (headline, sub) = switch (c.state) {
      ChallengeState.upcoming when waiting => ('ON THE LINE', 'Waiting for $themName to accept'),
      ChallengeState.upcoming => ('ON THE LINE', c.timeLine(_weekday)),
      _ when waiting => ('ON THE LINE', 'Waiting for $themName to accept'),
      _ when lead == null => ('RACING', '$themName is not sharing right now'),
      _ when lead > 0 => ('+$lead M', 'You lead · ${c.timeLine(_weekday).toLowerCase()}'),
      _ when lead < 0 => ('${lead.abs()} M', '$themName leads · ${c.timeLine(_weekday).toLowerCase()}'),
      _ => ('LEVEL', 'Dead even · ${c.timeLine(_weekday).toLowerCase()}'),
    };
    final runners = [
      TrackRunner(color: TrackColors.volt, label: 'Y', fraction: (me?.points ?? 0) / 400, me: true),
      if (them != null && them.points != null)
        TrackRunner(color: Colors.white, label: them.initial, fraction: them.points! / 400),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Track. You ${me?.points ?? 0} metres, $themName '
              '${them?.points == null ? 'hidden' : '${them!.points} metres'}, of ${c.metres}. $sub.',
          excludeSemantics: true,
          child: LayoutBuilder(
            builder: (context, box) => SizedBox(
              height: trackHeight(box.maxWidth),
              child: _Opening(
                duration: const Duration(milliseconds: 2200),
                builder: (context, t, _) => Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: DuelTrackPainter(runners: runners, finish: c.metres / 400, t: t),
                      ),
                    ),
                    Opacity(
                      opacity: ((t - 0.5) / 0.3).clamp(0.0, 1.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(headline, style: TrackType.display(box.maxWidth / 9, color: Colors.white)),
                          const SizedBox(height: 4),
                          Text(
                            '${c.metres} M RACE',
                            style: TrackType.label(size: 12, color: const Color(0xFFD2E6DC)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(sub, textAlign: TextAlign.center, style: TrackType.body(size: 15, color: TrackColors.mist)),
              const SizedBox(height: 20),
              _TimingBoard(challenge: c),
              const SizedBox(height: 16),
              _Tip(text: _duelTip(c)),
              const SizedBox(height: 20),
              if (c.state == ChallengeState.finished)
                TrackButton(
                  label: 'See result',
                  night: true,
                  onPressed: () => context.push('/play/challenge/${c.id}/finish'),
                )
              else if (them != null && them.joined && them.visible)
                _HighFiveButton(friends: [them]),
              _LeaveButton(challenge: c),
            ],
          ),
        ),
      ],
    );
  }
}

String _duelTip(Challenge c) {
  final today = c.me?.today;
  if (c.state == ChallengeState.upcoming) {
    return 'Points count from the first day. Every point is a metre, up to 100 a day.';
  }
  if (c.state == ChallengeState.ended) {
    return 'Late syncs still count today. The result is saved tomorrow.';
  }
  if (c.state == ChallengeState.finished) return 'This race is over.';
  if (today != null && !today.windDown) {
    return 'Close Wind-down tonight to add metres before the day ends.';
  }
  if (today != null && !today.move) return 'A walk now closes Move and adds metres.';
  return 'Every point you earn today is a metre on the track.';
}

/// The timing board: metres per day for each runner, today's still counting.
class _TimingBoard extends StatelessWidget {
  const _TimingBoard({required this.challenge});
  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final runners = [?c.me, ?c.opponent];
    final dates = c.dates;
    TextStyle cell(Color color, {bool dim = false}) =>
        TrackType.mono(size: 15, color: dim ? color.withValues(alpha: 0.55) : color);

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0A1636),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF26386B)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('TIMING BOARD', style: TrackType.label(size: 12, color: TrackColors.mist)),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              children: [
                TableRow(
                  children: [
                    const SizedBox(width: 72),
                    for (final date in dates)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 0, 6),
                        child: Text(
                          DateFormat.E().format(date).toUpperCase(),
                          textAlign: TextAlign.right,
                          style: TrackType.label(size: 12, color: TrackColors.mist),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 0, 6),
                      child: Text('TOTAL', style: TrackType.label(size: 12, color: TrackColors.mist)),
                    ),
                  ],
                ),
                for (final m in runners)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          m.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TrackType.body(
                            size: 15,
                            weight: FontWeight.w600,
                            color: m.isMe ? TrackColors.volt : Colors.white,
                          ),
                        ),
                      ),
                      for (final date in dates)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 4, 0, 4),
                          child: Text(
                            !m.visible
                                ? '··'
                                : date.isAfter(c.today)
                                ? '–'
                                : '${m.days[date] ?? 0}',
                            textAlign: TextAlign.right,
                            style: cell(
                              m.isMe ? TrackColors.volt : Colors.white,
                              dim: c.isCounting(date) && date == c.today,
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 0, 4),
                        child: Text(
                          m.points == null ? 'hidden' : '${m.points} m',
                          textAlign: TextAlign.right,
                          style: cell(m.isMe ? TrackColors.volt : Colors.white),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (c.state == ChallengeState.live) ...[
            const SizedBox(height: 6),
            Text(
              'Today is still counting.',
              style: TrackType.body(size: 12, color: TrackColors.mist),
            ),
          ],
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        margin: const EdgeInsets.only(top: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: TrackColors.volt, borderRadius: BorderRadius.circular(4)),
        child: Text('COACH', style: TrackType.label(size: 11, color: TrackColors.ink)),
      ),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: TrackType.body(size: 15, color: Colors.white))),
    ],
  );
}

class _HighFiveButton extends ConsumerStatefulWidget {
  const _HighFiveButton({required this.friends});
  final List<ChallengeMember> friends;

  @override
  ConsumerState<_HighFiveButton> createState() => _HighFiveButtonState();
}

class _HighFiveButtonState extends ConsumerState<_HighFiveButton> {
  bool _sent = false, _busy = false;

  Future<void> _send() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ref.read(friendsRepositoryProvider);
      for (final friend in widget.friends) {
        await repo.highFive(friend.userId);
      }
      if (mounted) setState(() => _sent = true);
      ref.invalidate(friendBoardProvider);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not send the high-five. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.friends.length == 1
        ? (_sent ? 'High-five sent' : 'High-five ${widget.friends.single.name}')
        : (_sent ? 'High-fives sent' : 'High-five the team');
    return TrackButton(label: label, night: true, onPressed: _sent || _busy ? null : _send);
  }
}

class _LeaveButton extends ConsumerWidget {
  const _LeaveButton({required this.challenge});
  final Challenge challenge;

  Future<void> _leave(BuildContext context, WidgetRef ref) async {
    final c = challenge;
    final before = c.state == ChallengeState.upcoming;
    final mine = c.creator?.isMe ?? false;
    final what = c.isDuel ? 'duel' : 'relay';
    final body = before && mine
        ? 'The $what is cancelled for everyone.'
        : before
        ? 'You drop out before it starts.'
        : c.isDuel
        ? 'Leaving counts as a loss. Your points so far stay on the board.'
        : 'Your rings so far still count for the team.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(before && mine ? 'Cancel this $what?' : 'Leave this $what?'),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(before && mine ? 'Cancel $what' : 'Leave'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(challengesRepositoryProvider).leave(c.id);
      ref.invalidate(challengesProvider);
      if (context.mounted) context.pop();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not leave the challenge. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!challenge.isOpen || challenge.state == ChallengeState.ended) return const SizedBox.shrink();
    final before = challenge.state == ChallengeState.upcoming && (challenge.creator?.isMe ?? false);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextButton(
        style: TextButton.styleFrom(foregroundColor: TrackColors.leaveDark),
        onPressed: () => _leave(context, ref),
        child: Text(before ? 'Cancel challenge' : 'Leave challenge'),
      ),
    );
  }
}

class _RelayView extends StatelessWidget {
  const _RelayView({required this.challenge});
  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final target = c.ringTarget;
    final fills = relayFills([
      for (final m in c.joined) (m.rings ?? 0, m.isMe ? TrackColors.volt : runnerColor(c, m)),
    ]);
    final left = math.max(0, target - c.teamRings);
    final sub = switch (c.state) {
      ChallengeState.upcoming => c.timeLine(_weekday),
      _ when c.teamDone => 'Target reached · ${c.timeLine(_weekday).toLowerCase()}',
      _ => '$left to go · ${c.timeLine(_weekday).toLowerCase()}',
    };
    final teammates = [for (final m in c.others) if (m.joined && m.visible) m];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Relay track. ${c.teamRings} of $target rings closed. $sub.',
          excludeSemantics: true,
          child: LayoutBuilder(
            builder: (context, box) => SizedBox(
              height: trackHeight(box.maxWidth),
              child: _Opening(
                duration: const Duration(milliseconds: 1800),
                loop: true,
                builder: (context, t, wag) => Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: RelayTrackPainter(fills: fills, segments: target, t: t, wag: wag),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${c.teamRings}/$target',
                          style: TrackType.display(box.maxWidth / 9, color: Colors.white),
                        ),
                        const SizedBox(height: 4),
                        Text('RINGS', style: TrackType.label(size: 12, color: const Color(0xFFD2E6DC))),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(sub, textAlign: TextAlign.center, style: TrackType.body(size: 15, color: TrackColors.mist)),
              const SizedBox(height: 20),
              Text('LEGS', style: TrackType.label(size: 12, color: TrackColors.mist)),
              const SizedBox(height: 6),
              for (final m in c.members.where((m) => m.status != MemberStatus.declined))
                _Leg(challenge: c, member: m),
              const SizedBox(height: 16),
              _Tip(
                text: c.state == ChallengeState.upcoming
                    ? 'Each ring anyone closes fills one stretch of the lap.'
                    : c.teamDone
                    ? 'Target reached. Keep going: every ring still counts.'
                    : 'Two rings a day each gets the team home.',
              ),
              const SizedBox(height: 20),
              if (c.state == ChallengeState.finished)
                TrackButton(
                  label: 'See result',
                  night: true,
                  onPressed: () => context.push('/play/challenge/${c.id}/finish'),
                )
              else if (teammates.isNotEmpty)
                _HighFiveButton(friends: teammates),
              _LeaveButton(challenge: c),
            ],
          ),
        ),
      ],
    );
  }
}

class _Leg extends StatelessWidget {
  const _Leg({required this.challenge, required this.member});
  final Challenge challenge;
  final ChallengeMember member;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final color = m.isMe ? TrackColors.volt : runnerColor(challenge, m);
    final status = switch (m.status) {
      MemberStatus.invited => 'Invited',
      MemberStatus.left => 'Left · ${m.rings ?? 0} rings',
      _ when !m.visible => 'Not sharing',
      _ => '${m.rings ?? 0} rings',
    };
    final today = m.today;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Text(m.initial, style: TrackType.body(size: 13, weight: FontWeight.w700, color: TrackColors.ink)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              m.name,
              style: TrackType.body(size: 16, weight: FontWeight.w600, color: Colors.white),
            ),
          ),
          if (today != null && m.visible && m.status == MemberStatus.accepted) ...[
            for (final (name, closed) in [
              ('Sleep', today.sleep),
              ('Move', today.move),
              ('Wind-down', today.windDown),
            ])
              Semantics(
                label: '$name ${closed ? 'closed' : 'open'} today',
                child: Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: closed ? color : Colors.transparent,
                    border: Border.all(color: color, width: 1.5),
                  ),
                ),
              ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: 92,
            child: Text(
              status,
              textAlign: TextAlign.right,
              style: TrackType.mono(size: 14, color: m.joined ? Colors.white : TrackColors.mist, weight: 500),
            ),
          ),
        ],
      ),
    );
  }
}
