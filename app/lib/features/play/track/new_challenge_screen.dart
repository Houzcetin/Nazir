import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../data/challenges_repository.dart';
import '../../../data/friends_repository.dart';
import '../../../data/providers.dart';
import '../domain/challenges.dart';
import '../domain/friends.dart';
import 'oval_track.dart';
import 'track_style.dart';

/// Entering a race: pick the event, the length and who runs in the other lanes.
class NewChallengeScreen extends ConsumerStatefulWidget {
  const NewChallengeScreen({super.key});

  @override
  ConsumerState<NewChallengeScreen> createState() => _NewChallengeScreenState();
}

class _NewChallengeScreenState extends ConsumerState<NewChallengeScreen> {
  ChallengeKind _kind = ChallengeKind.duel;
  ChallengeLength _length = ChallengeLength.twoDays;
  final List<String> _picked = [];
  bool _busy = false;

  static const _maxTeamFriends = 4;

  void _setKind(ChallengeKind kind) => setState(() {
    _kind = kind;
    if (kind == ChallengeKind.duel && _picked.length > 1) _picked.removeRange(1, _picked.length);
  });

  void _toggle(String id) => setState(() {
    if (_picked.contains(id)) {
      _picked.remove(id);
    } else if (_kind == ChallengeKind.duel) {
      _picked
        ..clear()
        ..add(id);
    } else if (_picked.length < _maxTeamFriends) {
      _picked.add(id);
    }
  });

  Future<void> _send() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await ref.read(challengesRepositoryProvider).create(_kind, _length, _picked);
      ref.invalidate(challengesProvider);
      messenger.showSnackBar(SnackBar(content: Text(result.message)));
      if (result.status == CreateStatus.ok && mounted) context.pop();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not send the invite. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ground = TrackGround.of(context);
    final board = ref.watch(friendBoardProvider);
    final list = ref.watch(challengesProvider).value;
    final today = ref.watch(todayDateProvider);

    return Scaffold(
      backgroundColor: ground.background,
      appBar: AppBar(
        backgroundColor: ground.background,
        title: Text('New challenge', style: TrackType.body(size: 17, weight: FontWeight.w700, color: ground.text)),
      ),
      body: switch (board.value) {
        final value? => _form(context, ground, value, list, today),
        null when board.isLoading => const Center(child: CircularProgressIndicator()),
        null => _Note(
          text: board.hasError
              ? 'Could not load your friends. Pull down on Play to try again.'
              : 'Challenges need an account and a connection.',
          ground: ground,
        ),
      },
    );
  }

  Widget _form(
    BuildContext context,
    TrackGround ground,
    FriendBoard board,
    ChallengeList? list,
    DateTime today,
  ) {
    if (!board.sharing) {
      return _Note(
        ground: ground,
        text: 'Turn on sharing in the friends league to race friends. They see your points '
            'and closed rings, nothing else.',
        action: 'Open friends league',
        onPressed: () => context.push('/play/league'),
      );
    }
    if (board.friends.isEmpty) {
      return _Note(
        ground: ground,
        text: board.hasFriends
            ? 'Your friends have sharing off right now, so they cannot join a race.'
            : 'Add a friend first, then race each other.',
        action: 'Invite a friend',
        onPressed: () => context.push('/play/invite'),
      );
    }
    if (list?.atLimit ?? false) {
      return _Note(
        ground: ground,
        text: 'You already have ${ChallengeList.maxActive} challenges. Finish or leave one to start another.',
      );
    }

    final (start, end) = challengeDates(_length, today);
    final days = _length.days;
    final dates = start == end
        ? DateFormat.MMMEd().format(start)
        : '${DateFormat.E().format(start)} ${start.day} – ${DateFormat.E().format(end)} ${end.day} '
              '${DateFormat.MMM().format(end)}';
    final duel = _kind == ChallengeKind.duel;
    final ready = duel ? _picked.length == 1 : _picked.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Heading('EVENT', ground),
                Row(
                  children: [
                    Expanded(
                      child: _EventCard(
                        title: 'Duel',
                        body: 'You and one friend. Most points wins.',
                        color: TrackColors.cobalt,
                        selected: duel,
                        onTap: () => _setKind(ChallengeKind.duel),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _EventCard(
                        title: 'Team relay',
                        body: 'Up to 5 of you close rings together.',
                        color: TrackColors.grass,
                        selected: !duel,
                        onTap: () => _setKind(ChallengeKind.team),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _Heading('LENGTH', ground),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final length in ChallengeLength.values)
                      ChoiceChip(
                        label: Text(length.label),
                        selected: _length == length,
                        onSelected: (_) => setState(() => _length = length),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _Distance(
                  duel: duel,
                  days: days,
                  people: _picked.length + 1,
                  dates: dates,
                  ground: ground,
                ),
                const SizedBox(height: 24),
                _Heading(duel ? 'OTHER LANE' : 'TEAM · PICK UP TO $_maxTeamFriends', ground),
                for (final (i, friend) in board.friends.indexed)
                  _LaneChip(
                    lane: i + 2,
                    friend: friend,
                    selected: _picked.contains(friend.userId),
                    enabled: duel || _picked.contains(friend.userId) || _picked.length < _maxTeamFriends,
                    ground: ground,
                    onTap: () => _toggle(friend.userId),
                  ),
                if (board.hiddenFriends > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      board.hiddenFriends == 1
                          ? '1 friend has sharing off and cannot join.'
                          : '${board.hiddenFriends} friends have sharing off and cannot join.',
                      style: TrackType.body(size: 13, color: ground.muted),
                    ),
                  ),
                const SizedBox(height: 24),
                TrackButton(
                  label: _picked.length > 1 ? 'Send invites' : 'Send invite',
                  onPressed: ready && !_busy ? _send : null,
                ),
                const SizedBox(height: 10),
                Text(
                  'Friends see only your points and closed rings during the race.',
                  textAlign: TextAlign.center,
                  style: TrackType.body(size: 13, color: ground.muted),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, this.ground);
  final String text;
  final TrackGround ground;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(header: true, child: Text(text, style: TrackType.label(color: ground.muted))),
  );
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.ground, this.action, this.onPressed});
  final String text;
  final TrackGround ground;
  final String? action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center, style: TrackType.body(size: 16, color: ground.text)),
            if (action != null) ...[
              const SizedBox(height: 18),
              TrackButton(label: action!, onPressed: onPressed),
            ],
          ],
        ),
      ),
    ),
  );
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.title,
    required this.body,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String title, body;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: selected ? TrackColors.volt : Colors.transparent, width: 3),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(title.toUpperCase(), style: TrackType.display(26, color: Colors.white)),
                    ),
                    if (selected) const Icon(Icons.check_circle, color: TrackColors.volt, size: 20),
                  ],
                ),
                const SizedBox(height: 6),
                Text(body, style: TrackType.body(size: 13, color: Colors.white.withValues(alpha: 0.85))),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// How far the race goes: the share of a lap a duel covers, or the relay's ring target.
class _Distance extends StatelessWidget {
  const _Distance({
    required this.duel,
    required this.days,
    required this.people,
    required this.dates,
    required this.ground,
  });
  final bool duel;
  final int days, people;
  final String dates;
  final TrackGround ground;

  @override
  Widget build(BuildContext context) {
    final metres = days * 100;
    final big = duel ? '$metres M' : '${teamTarget(math.max(2, people), days)} RINGS';
    final detail = duel
        ? (metres < 400 ? '${metres * 100 ~/ 400}% of a lap' : '${(metres / 400).toStringAsFixed(2)} laps')
        : 'if ${math.max(2, people)} of you join: 2 rings a day each';
    return Semantics(
      label: '$big. $detail. $dates.',
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(
            width: 96,
            height: 64,
            child: TweenAnimationBuilder<double>(
              key: ValueKey('$duel$days'),
              tween: Tween(begin: 0, end: duel ? metres / 400 : 1),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, laps, _) => CustomPaint(
                painter: _MiniTrack(
                  laps: laps,
                  color: ground == TrackGround.dark
                      ? (duel ? TrackColors.volt : TrackColors.mint)
                      : (duel ? TrackColors.cobalt : TrackColors.grass),
                  line: ground.line,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(big, style: TrackType.display(30, color: ground.text)),
                const SizedBox(height: 2),
                Text('$detail · $dates', style: TrackType.body(size: 13, color: ground.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniTrack extends CustomPainter {
  _MiniTrack({required this.laps, required this.color, required this.line});
  final double laps;
  final Color color, line;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.height / 2 - 6;
    final stadium = Stadium(center: size.center(Offset.zero), halfStraight: size.width / 2 - radius - 6);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..color = line;
    final lane = stadium.lane(radius);
    canvas.drawPath(lane, base);
    final run = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..color = color;
    // A full lap in the event colour, then whatever is left of the race in volt on top.
    final whole = laps.floor();
    final rest = laps - whole;
    if (whole >= 1) canvas.drawPath(lane, run);
    if (rest > 0) {
      if (whole >= 1) run.color = TrackColors.volt;
      for (final metric in lane.computeMetrics()) {
        canvas.drawPath(metric.extractPath(0, metric.length * rest), run);
      }
    }
  }

  @override
  bool shouldRepaint(_MiniTrack old) => old.laps != laps || old.color != color || old.line != line;
}

class _LaneChip extends StatelessWidget {
  const _LaneChip({
    required this.lane,
    required this.friend,
    required this.selected,
    required this.enabled,
    required this.ground,
    required this.onTap,
  });
  final int lane;
  final FriendRow friend;
  final bool selected, enabled;
  final TrackGround ground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: friend.name,
      excludeSemantics: true,
      child: Material(
        color: selected ? TrackColors.cobalt : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? TrackColors.cobalt : ground.line, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Opacity(
            opacity: enabled ? 1 : 0.45,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Text(
                      '$lane',
                      style: TrackType.display(26, color: selected ? TrackColors.volt : ground.muted),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      friend.name,
                      style: TrackType.body(
                        size: 16,
                        weight: FontWeight.w600,
                        color: selected ? Colors.white : ground.text,
                      ),
                    ),
                  ),
                  Text(
                    '${friend.pointsWeek} pts this week',
                    style: TrackType.body(size: 13, color: selected ? TrackColors.mist : ground.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
