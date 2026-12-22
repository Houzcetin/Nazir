import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme.dart';
import '../../../data/challenges_repository.dart';
import '../../../data/friends_repository.dart';
import '../domain/challenges.dart';
import '../ozzie/ozzie_view.dart';
import 'oval_track.dart';
import 'track_style.dart';

/// The colour of a member's runner: volt for the user, then white, mint, gold…
Color runnerColor(Challenge challenge, ChallengeMember member) {
  if (member.isMe) return TrackColors.volt;
  final index = challenge.others.indexWhere((m) => m.userId == member.userId);
  return TrackColors.runners[math.max(0, index) % TrackColors.runners.length];
}

String _weekday(DateTime date) => DateFormat.EEEE().format(date);

/// Play's challenge section: invites as race bibs, new results, and the user's races.
/// Nothing while loading for the first time or without a backend.
class ChallengesSection extends ConsumerWidget {
  const ChallengesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = switch (ref.watch(challengesProvider)) {
      AsyncData(:final value) => value,
      AsyncLoading(:final value) => value,
      _ => null,
    };
    if (list == null) return const SizedBox.shrink();
    final board = ref.watch(friendBoardProvider).value;
    final canStart = (board?.friends.isNotEmpty ?? false) && (board?.sharing ?? false);
    final ground = TrackGround.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final invite in list.invites) ...[
            RaceBib(challenge: invite),
            const SizedBox(height: AppSpace.l),
          ],
          for (final result in list.newResults) ...[
            _ResultCard(challenge: result),
            const SizedBox(height: AppSpace.m),
          ],
          for (final cancelled in list.cancelled) ...[
            _CancelledNote(challenge: cancelled),
            const SizedBox(height: AppSpace.m),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  list.open.isEmpty
                      ? 'RACES'
                      : 'YOUR RACES · ${list.activeCount} OF ${ChallengeList.maxActive}',
                  style: TrackType.label(color: ground.muted),
                ),
              ),
              TextButton(
                onPressed: canStart && !list.atLimit
                    ? () => context.push('/play/challenge/new')
                    : null,
                child: const Text('New challenge'),
              ),
            ],
          ),
          if (list.open.isEmpty)
            Text(
              canStart
                  ? 'Race a friend: a duel over two days, a weekend or a week, or a team relay '
                        'where you close rings together.'
                  : 'Add a friend and turn on sharing to race each other.',
              style: TrackType.body(size: 14, color: ground.muted),
            ),
          for (final race in list.open) ...[
            const SizedBox(height: AppSpace.s),
            race.isDuel ? DuelStrip(challenge: race) : RelayStrip(challenge: race),
          ],
        ],
      ),
    );
  }
}

/// An invite: a race bib pinned to Play. It sways from its pins; Accept stamps it.
class RaceBib extends ConsumerStatefulWidget {
  const RaceBib({super.key, required this.challenge});
  final Challenge challenge;

  @override
  ConsumerState<RaceBib> createState() => _RaceBibState();
}

class _RaceBibState extends ConsumerState<RaceBib> with TickerProviderStateMixin {
  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );
  late final AnimationController _stamp = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !ref.read(ambientMotionProvider)) {
      _sway.stop();
    } else if (!_sway.isAnimating) {
      _sway.repeat();
    }
  }

  @override
  void dispose() {
    _sway.dispose();
    _stamp.dispose();
    super.dispose();
  }

  Future<void> _answer(bool accept) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final status = await ref
          .read(challengesRepositoryProvider)
          .respond(widget.challenge.id, accept: accept);
      if (status != RespondStatus.ok) {
        messenger.showSnackBar(SnackBar(content: Text(respondMessage(status))));
      } else if (accept && mounted) {
        if (MediaQuery.disableAnimationsOf(context)) {
          _stamp.value = 1;
        } else {
          await _stamp.forward();
        }
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      ref.invalidate(challengesProvider);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not answer the invite. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.challenge;
    final from = c.creator?.name ?? c.opponent?.name ?? 'A friend';
    final dates = c.startsAt == c.endsAt
        ? DateFormat.MMMd().format(c.startsAt)
        : '${DateFormat.E().format(c.startsAt)} ${c.startsAt.day} – '
              '${DateFormat.E().format(c.endsAt)} ${c.endsAt.day} ${DateFormat.MMM().format(c.endsAt)}';
    final what = c.isDuel ? 'DUEL' : 'TEAM RELAY';
    final big = c.isDuel ? '${c.metres}' : '${teamTarget(c.members.length, c.days)}';
    final unit = c.isDuel ? 'M' : 'RINGS';
    final explain = c.isDuel
        ? 'Most points over ${c.days} days wins. Every point is a metre, up to 100 a day.'
        : 'Close ${teamTarget(c.members.length, c.days)} rings together if everyone joins. '
              'Everyone\'s rings count.';

    final bib = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: const [
          BoxShadow(color: Color(0x2410214F), blurRadius: 24, offset: Offset(0, 10)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: TrackColors.cobalt,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${c.length.label.toUpperCase()} $what',
                        style: TrackType.label(color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(dates.toUpperCase(), style: TrackType.label(color: Colors.white)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('ENTRY FROM', style: TrackType.label(size: 12, color: TrackColors.muted)),
                          Text(
                            from,
                            style: TrackType.body(size: 20, weight: FontWeight.w700, color: TrackColors.ink),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    // The bib number; shrinks rather than crowd out the name on narrow screens.
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 190),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(big, style: TrackType.display(c.isDuel ? 96 : 80, color: TrackColors.ink)),
                              const SizedBox(width: 4),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  unit,
                                  style: TrackType.display(c.isDuel ? 26 : 20, color: TrackColors.ink, weight: 800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: _DashedLine(color: Color(0xFFD6DCE8)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(explain, style: TrackType.body(size: 14, color: TrackColors.muted)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 10,
                          child: SizedBox(
                            height: 46,
                            child: OutlinedButton(
                              onPressed: _busy ? null : () => _answer(false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: TrackColors.ink,
                                backgroundColor: Colors.white,
                                side: const BorderSide(color: TrackColors.ink, width: 2),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                textStyle: TrackType.body(size: 15, weight: FontWeight.w600),
                              ),
                              child: const Text('Decline'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 14,
                          child: SizedBox(
                            height: 46,
                            child: FilledButton(
                              onPressed: _busy ? null : () => _answer(true),
                              style: FilledButton.styleFrom(
                                backgroundColor: TrackColors.ink,
                                foregroundColor: TrackColors.volt,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                textStyle: TrackType.body(size: 15, weight: FontWeight.w700),
                              ),
                              child: const Text('Accept'),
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
          Positioned(
            right: 22,
            top: 56,
            child: AnimatedBuilder(
              animation: _stamp,
              builder: (context, child) {
                final v = _stamp.value;
                if (v == 0) return const SizedBox.shrink();
                final scale = v < 0.6 ? 2.2 - 1.28 * (v / 0.6) * 1.0 : 0.92 + 0.08 * ((v - 0.6) / 0.4);
                return Opacity(
                  opacity: (v / 0.4).clamp(0.0, 1.0),
                  child: Transform.rotate(
                    angle: -14 * math.pi / 180,
                    child: Transform.scale(scale: scale, child: child),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.86),
                  border: Border.all(color: TrackColors.cobalt, width: 4),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('ENTERED', style: TrackType.display(30, color: TrackColors.cobalt)),
              ),
            ),
          ),
        ],
      ),
    );

    return Semantics(
      container: true,
      label: 'Invite from $from: ${c.length.label.toLowerCase()} ${c.isDuel ? 'duel' : 'team relay'}, $dates',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedBuilder(
              animation: _sway,
              builder: (context, child) {
                final s = math.sin(_sway.value * 2 * math.pi);
                return Transform(
                  alignment: Alignment.topCenter,
                  transform: Matrix4.identity()
                    ..rotateZ((-1.0 + 0.6 * s) * math.pi / 180)
                    ..setEntry(0, 1, 0.006 * (s + 1) / 2),
                  child: child,
                );
              },
              child: bib,
            ),
            const Positioned(left: 8, top: -4, child: _SafetyPin()),
            const Positioned(right: 8, top: -4, child: _SafetyPin(flip: true)),
          ],
        ),
      ),
    );
  }
}

class _SafetyPin extends StatelessWidget {
  const _SafetyPin({this.flip = false});
  final bool flip;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Transform.flip(
      flipX: flip,
      child: CustomPaint(size: const Size(26, 14), painter: _PinPainter()),
    ),
  );
}

class _PinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = TrackColors.pin
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(1, 4, 24, 6), const Radius.circular(3)),
      paint,
    );
    canvas.drawCircle(const Offset(4, 7), 2.4, Paint()..color = TrackColors.pin);
  }

  @override
  bool shouldRepaint(_PinPainter oldDelegate) => false;
}

class _DashedLine extends StatelessWidget {
  const _DashedLine({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count = (constraints.maxWidth / 10).floor();
      return Row(
        children: [
          for (var i = 0; i < count; i++)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: color,
              ),
            ),
        ],
      );
    },
  );
}

/// A live or upcoming duel on Play: two lanes, runners sliding in, the scores.
class DuelStrip extends StatelessWidget {
  const DuelStrip({super.key, required this.challenge});
  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final me = c.me, them = c.opponent;
    final still = MediaQuery.disableAnimationsOf(context);
    double share(int? points) => ((points ?? 0) / c.metres).clamp(0.0, 1.0);
    final waiting = them?.status == MemberStatus.invited;
    final themName = them?.name ?? 'Friend';
    final status = waiting
        ? 'Waiting for $themName'
        : c.state == ChallengeState.upcoming
        ? c.timeLine(_weekday)
        : c.timeLine(_weekday).toLowerCase();

    return Semantics(
      button: true,
      label: '${c.title}. ${c.timeLine(_weekday)}. You ${me?.points ?? 0} points, '
          '$themName ${them?.points ?? 'hidden'}.',
      excludeSemantics: true,
      child: Material(
        color: TrackColors.cobalt,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/play/challenge/${c.id}'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        c.title,
                        style: TrackType.body(size: 17, weight: FontWeight.w700, color: Colors.white),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(status, style: TrackType.body(size: 13, color: TrackColors.mist)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: LayoutBuilder(
                          builder: (context, box) => TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: still ? Duration.zero : const Duration(milliseconds: 1600),
                            curve: Curves.easeOutCubic,
                            builder: (context, t, _) => CustomPaint(
                              painter: _StripPainter(
                                lanes: [
                                  (share(me?.points) * t, TrackColors.volt),
                                  (share(them?.points) * t, Colors.white),
                                ],
                                width: box.maxWidth,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 86,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('You ${me?.points ?? 0}', style: TrackType.mono(color: TrackColors.volt)),
                          const SizedBox(height: 4),
                          Text(
                            '${themName.length > 6 ? '${themName.substring(0, 5)}…' : themName} '
                            '${them?.points ?? '–'}',
                            style: TrackType.mono(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter({required this.lanes, required this.width});
  final List<(double, Color)> lanes;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6));
    canvas.save();
    canvas.clipRRect(rect);
    canvas.drawRect(Offset.zero & size, Paint()..color = TrackColors.cobaltLane);
    final line = Paint()..color = Colors.white.withValues(alpha: 0.7);
    final laneHeight = size.height / lanes.length;
    for (var i = 0; i <= lanes.length; i++) {
      canvas.drawRect(Rect.fromLTWH(0, (i * laneHeight).clamp(0, size.height - 1), size.width, 1), line);
    }
    // Finish: a checkered strip at the right.
    const cell = 4.0;
    for (var y = 0.0; y < size.height; y += cell) {
      for (var x = 0; x < 2; x++) {
        final dark = ((y / cell).floor() + x).isOdd;
        canvas.drawRect(
          Rect.fromLTWH(size.width - 8 + x * cell, y, cell, cell),
          Paint()..color = dark ? TrackColors.ink : Colors.white,
        );
      }
    }
    for (var i = 0; i < lanes.length; i++) {
      final (share, color) = lanes[i];
      final r = laneHeight * 0.36;
      final center = Offset(r + 3 + share * (size.width - 2 * r - 14), laneHeight * (i + 0.5));
      canvas.drawCircle(center, r + 2, Paint()..color = i == 0 ? TrackColors.ink : TrackColors.night);
      canvas.drawCircle(center, r, Paint()..color = color);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.lanes != lanes || old.width != width;
}

/// A team relay on Play: one lane of stretches, coloured by who closed each ring.
class RelayStrip extends StatelessWidget {
  const RelayStrip({super.key, required this.challenge});
  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final still = MediaQuery.disableAnimationsOf(context);
    final fills = relayFills([
      for (final m in c.joined) (m.rings ?? 0, runnerColor(c, m)),
    ]);
    final target = c.ringTarget;
    return Semantics(
      button: true,
      label: '${c.title}. ${c.teamRings} of $target rings. ${c.timeLine(_weekday)}.',
      excludeSemantics: true,
      child: Material(
        color: TrackColors.grass,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/play/challenge/${c.id}'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.title,
                        style: TrackType.body(size: 17, weight: FontWeight.w700, color: Colors.white),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text('${c.teamRings}/$target', style: TrackType.mono(size: 14, color: Colors.white)),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 22,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: still ? Duration.zero : const Duration(milliseconds: 1400),
                    builder: (context, t, _) => Row(
                      children: [
                        for (var i = 0; i < target; i++)
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              decoration: BoxDecoration(
                                color: i < fills.length && t * target > i
                                    ? fills[i]
                                    : Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    for (final m in c.joined)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: runnerColor(c, m),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${m.name} ${m.rings ?? '–'}',
                            style: TrackType.body(size: 13, color: const Color(0xFFD2E6DC)),
                          ),
                        ],
                      ),
                    Text(c.timeLine(_weekday), style: TrackType.body(size: 13, color: const Color(0xFFD2E6DC))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.challenge});
  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    return Material(
      color: TrackColors.night,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/play/challenge/${c.id}/finish'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('RESULTS ARE IN', style: TrackType.label(color: TrackColors.volt)),
                    const SizedBox(height: 2),
                    Text(c.title, style: TrackType.body(size: 16, weight: FontWeight.w700, color: Colors.white)),
                  ],
                ),
              ),
              Text('See result', style: TrackType.body(size: 15, weight: FontWeight.w700, color: TrackColors.volt)),
              const Icon(Icons.chevron_right, color: TrackColors.volt),
            ],
          ),
        ),
      ),
    );
  }
}

class _CancelledNote extends StatelessWidget {
  const _CancelledNote({required this.challenge});
  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final ground = TrackGround.of(context);
    final names = [for (final m in challenge.others) m.name];
    final who = names.length == 1 ? names.single : 'Nobody';
    return Text(
      names.length == 1
          ? '$who did not join your ${challenge.length.adjective} ${challenge.isDuel ? 'duel' : 'relay'}, so it was cancelled.'
          : '$who joined your ${challenge.length.adjective} relay in time, so it was cancelled.',
      style: TrackType.body(size: 14, color: ground.muted),
    );
  }
}
