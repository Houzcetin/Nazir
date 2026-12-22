import 'dart:math' as math;

import 'package:flutter/material.dart';

/// One ring: its colour, its faint track colour and its progress (0–1, null = no data).
class RingSpec {
  const RingSpec({required this.color, required this.track, required this.progress});
  final Color color, track;
  final double? progress;
}

/// Three concentric rings that draw in when shown and when their values change.
class ActivityRings extends StatelessWidget {
  const ActivityRings({
    super.key,
    required this.rings,
    this.size = 124,
    this.semanticLabel,
  });

  final List<RingSpec> rings;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final targets = [for (final ring in rings) ring.progress ?? 0];
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          // A new key restarts the draw-in whenever the values change.
          key: ValueKey(targets.join(',')),
          tween: Tween(begin: still ? 1 : 0, end: 1),
          duration: still ? Duration.zero : const Duration(milliseconds: 1400),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => CustomPaint(
            size: Size.square(size),
            painter: _RingsPainter(rings: rings, t: t),
          ),
        ),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.rings, required this.t});
  final List<RingSpec> rings;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.09;
    final center = size.center(Offset.zero);
    for (var i = 0; i < rings.length; i++) {
      final ring = rings[i];
      final radius = size.width / 2 - stroke / 2 - i * (stroke + size.width * 0.012);
      if (radius <= 0) break;
      final rect = Rect.fromCircle(center: center, radius: radius);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(center, radius, paint..color = ring.track);
      // Each ring starts a little after the one outside it.
      final delay = i * 0.12;
      final local = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      final sweep = (ring.progress ?? 0).clamp(0.0, 1.0) * local;
      if (sweep > 0) {
        canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * sweep, false, paint..color = ring.color);
      }
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.t != t || old.rings != rings;
}
