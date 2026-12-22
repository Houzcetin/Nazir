import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/challenges_repository.dart';
import '../domain/challenges.dart';
import 'track_style.dart';

/// The finish: a medal swings in for a win or a finished relay, a photo-finish strip
/// for a draw, a finisher's stamp otherwise. Opening it marks the result as seen.
class FinishScreen extends ConsumerStatefulWidget {
  const FinishScreen({super.key, required this.id});
  final int id;

  @override
  ConsumerState<FinishScreen> createState() => _FinishScreenState();
}

class _FinishScreenState extends ConsumerState<FinishScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _marked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
    } else if (_in.value == 0) {
      _in.forward();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  void _markSeen(Challenge c) {
    if (_marked || c.resultSeen) return;
    _marked = true;
    ref.read(challengesRepositoryProvider).markSeen(c.id).then(
      (_) => ref.invalidate(challengesProvider),
      onError: (Object _) => _marked = false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(challengesProvider).value;
    final c = list?.byId(widget.id);
    final outcome = c?.myOutcome;
    if (c != null && outcome != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _markSeen(c);
      });
    }
    final wins = list?.all.where((x) => x.myOutcome == ChallengeOutcome.won).length ?? 0;

    return Scaffold(
      backgroundColor: TrackColors.night,
      appBar: AppBar(backgroundColor: TrackColors.night, foregroundColor: Colors.white),
      body: c == null || outcome == null
          ? Center(
              child: Text(
                c == null ? 'This challenge is no longer here.' : 'The result is not in yet.',
                style: TrackType.body(size: 16, color: TrackColors.mist),
              ),
            )
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: AnimatedBuilder(
                      animation: _in,
                      builder: (context, _) => _Result(
                        challenge: c,
                        outcome: outcome,
                        wins: wins,
                        t: _in.value,
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.challenge, required this.outcome, required this.wins, required this.t});
  final Challenge challenge;
  final ChallengeOutcome outcome;
  final int wins;
  final double t;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final me = c.me, them = c.opponent;
    final (headline, line) = switch (outcome) {
      ChallengeOutcome.won => ('YOU WON', 'You beat ${them?.name ?? 'your friend'} by ${(c.lead ?? 0).abs()} m.'),
      ChallengeOutcome.draw => ('DEAD HEAT', 'You and ${them?.name ?? 'your friend'} crossed together.'),
      ChallengeOutcome.lost => (
        'FINISHED',
        me?.status == MemberStatus.left
            ? 'You left this one. There is always the next race.'
            : '${them?.name ?? 'Your friend'} took it by ${(c.lead ?? 0).abs()} m. Rematch?',
      ),
      ChallengeOutcome.done => ('RELAY DONE', 'The team closed ${c.teamRings} of ${c.ringTarget} rings.'),
      ChallengeOutcome.missed => ('SO CLOSE', 'The team closed ${c.teamRings} of ${c.ringTarget} rings.'),
    };
    final medal = outcome == ChallengeOutcome.won || outcome == ChallengeOutcome.done;
    final text = Curves.easeOut.transform(((t - 0.45) / 0.35).clamp(0.0, 1.0));

    return Semantics(
      liveRegion: true,
      label: '$headline. $line',
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 260,
            child: ExcludeSemantics(
              child: medal
                  ? _Medal(t: t, label: c.isDuel ? '1ST' : '${c.teamRings}')
                  : outcome == ChallengeOutcome.draw
                  ? _PhotoFinish(t: t)
                  : _Stamp(t: t),
            ),
          ),
          const SizedBox(height: 12),
          Opacity(
            opacity: text,
            child: Transform.translate(
              offset: Offset(0, 16 * (1 - text)),
              child: Column(
                children: [
                  Text(headline, style: TrackType.display(64, color: Colors.white)),
                  const SizedBox(height: 10),
                  Text(
                    line,
                    textAlign: TextAlign.center,
                    style: TrackType.body(size: 17, color: TrackColors.mist),
                  ),
                  if (c.isDuel && me?.points != null && them?.points != null) ...[
                    const SizedBox(height: 18),
                    Text(
                      '${me!.points}  –  ${them!.points}',
                      style: TrackType.mono(size: 24, color: TrackColors.volt),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Text(
                    wins == 1 ? '1 RACE WON' : '$wins RACES WON',
                    style: TrackType.label(color: TrackColors.medal),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          Opacity(
            opacity: text,
            child: TrackButton(
              label: 'Back to Play',
              night: true,
              onPressed: () => context.go('/play'),
            ),
          ),
        ],
      ),
    );
  }
}

/// A medal on a ribbon, dropping in and swinging to rest.
class _Medal extends StatelessWidget {
  const _Medal({required this.t, required this.label});
  final double t;
  final String label;

  @override
  Widget build(BuildContext context) {
    final drop = Curves.easeOutBack.transform((t / 0.35).clamp(0.0, 1.0));
    final swing = t < 0.2 ? 0.0 : math.exp(-4 * (t - 0.2)) * math.sin((t - 0.2) * 18);
    return Transform.translate(
      offset: Offset(0, -220 * (1 - drop)),
      child: Transform.rotate(
        alignment: Alignment.topCenter,
        angle: swing * 0.35,
        child: Column(
          children: [
            CustomPaint(size: const Size(90, 110), painter: _RibbonPainter()),
            Container(
              width: 128,
              height: 128,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: TrackColors.medal,
                border: Border.all(color: const Color(0xFFF3CF7A), width: 6),
                boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 10))],
              ),
              child: Text(label, style: TrackType.display(44, color: const Color(0xFF5A3D05))),
            ),
          ],
        ),
      ),
    );
  }
}

class _RibbonPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(w * 0.36, 0)
        ..lineTo(w * 0.62, h)
        ..lineTo(w * 0.38, h)
        ..close(),
      Paint()..color = TrackColors.cobalt,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w, 0)
        ..lineTo(w * 0.64, 0)
        ..lineTo(w * 0.38, h)
        ..lineTo(w * 0.62, h)
        ..close(),
      Paint()..color = TrackColors.volt,
    );
  }

  @override
  bool shouldRepaint(_RibbonPainter oldDelegate) => false;
}

/// Two runners' chests at the line: a slit-scan strip that develops in.
class _PhotoFinish extends StatelessWidget {
  const _PhotoFinish({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) => Center(
    child: CustomPaint(size: const Size(280, 200), painter: _PhotoPainter(t)),
  );
}

class _PhotoPainter extends CustomPainter {
  _PhotoPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final develop = (t / 0.6).clamp(0.0, 1.0);
    final frame = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8));
    canvas.drawRRect(frame, Paint()..color = const Color(0xFFE9E4D6));
    canvas.save();
    canvas.clipRRect(frame);
    // Scan lines.
    final scan = Paint()..color = const Color(0x14000000);
    for (var y = 0.0; y < size.height; y += 3) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), scan);
    }
    // The line itself.
    final lineX = size.width / 2;
    canvas.drawRect(Rect.fromLTWH(lineX - 1.5, 0, 3, size.height), Paint()..color = const Color(0xFFB3261E));
    // Two blurred torsos leaning in, reaching the line at the same instant.
    for (final (dy, color) in [(-34.0, TrackColors.volt), (34.0, TrackColors.mint)]) {
      final reach = lineX - 70 + 70 * Curves.easeOutCubic.transform(develop);
      final body = Paint()..color = color.withValues(alpha: develop);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(reach - 90, size.height / 2 + dy - 22, reach, size.height / 2 + dy + 22),
          const Radius.circular(22),
        ),
        body,
      );
      for (var i = 1; i <= 4; i++) {
        canvas.drawRect(
          Rect.fromLTRB(reach - 90 - i * 14, size.height / 2 + dy - 16, reach - 90 - (i - 1) * 14, size.height / 2 + dy + 16),
          Paint()..color = color.withValues(alpha: develop * (0.5 - i * 0.1)),
        );
      }
    }
    canvas.restore();
    final label = TextPainter(
      text: TextSpan(
        text: '0.00 s',
        style: TrackType.mono(size: 14, color: TrackColors.ink.withValues(alpha: develop)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(lineX + 8, size.height - label.height - 8));
  }

  @override
  bool shouldRepaint(_PhotoPainter old) => old.t != t;
}

/// A finisher's stamp, pressed down and slightly crooked.
class _Stamp extends StatelessWidget {
  const _Stamp({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) {
    final press = (t / 0.3).clamp(0.0, 1.0);
    final scale = press < 0.7 ? 2.4 - 1.5 * Curves.easeIn.transform(press / 0.7) : 0.9 + 0.1 * ((press - 0.7) / 0.3);
    return Center(
      child: Opacity(
        opacity: press,
        child: Transform.rotate(
          angle: -10 * math.pi / 180,
          child: Transform.scale(
            scale: scale,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
              decoration: BoxDecoration(
                border: Border.all(color: TrackColors.mist, width: 5),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('FINISHER', style: TrackType.display(52, color: TrackColors.mist)),
                  Text('EVERY METRE COUNTED', style: TrackType.label(size: 12, color: TrackColors.mist)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
