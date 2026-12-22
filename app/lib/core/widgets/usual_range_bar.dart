import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Your usual range as a running lane: the band is the usual range, a tick
/// marks the typical value (the 28-day median) and a volt runner is today. The
/// runner slides in from the start of the lane when it first appears.
/// Decorative: callers describe the same numbers in text, so the lane is
/// excluded from semantics.
class UsualRangeBar extends StatelessWidget {
  const UsualRangeBar({
    super.key,
    required this.value,
    required this.usual,
    required this.low,
    required this.high,
    required this.color,
    this.height = 26,
  });

  /// [usual] is the typical value (median); [low]–[high] the usual range.
  final double value, usual, low, high;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    var lo = math.min(math.min(low, value), usual);
    var hi = math.max(math.max(high, value), usual);
    final spread = hi - lo;
    final pad = spread == 0 ? math.max(usual.abs() * 0.1, 1.0) : spread * 0.35;
    lo -= pad;
    hi += pad;
    double at(double v) => ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
    final still = MediaQuery.disableAnimationsOf(context);

    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: still ? 1 : 0, end: 1),
          duration: still ? Duration.zero : const Duration(milliseconds: 950),
          curve: const Cubic(0.22, 0.9, 0.28, 1),
          builder: (context, t, _) => CustomPaint(
            size: Size.infinite,
            painter: LanePainter(
              low: at(low),
              high: at(high),
              typical: at(usual),
              value: at(value) * t,
              color: color,
              dark: Theme.of(context).brightness == Brightness.dark,
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints a lane; positions are fractions of the width.
class LanePainter extends CustomPainter {
  LanePainter({
    required this.low,
    required this.high,
    required this.typical,
    required this.value,
    required this.color,
    required this.dark,
  });

  final double low, high, typical, value;
  final Color color;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = h * 0.38;
    final inner = w - 2 * r;
    double x(double f) => r + f * inner;
    final lane = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(7));
    canvas.save();
    canvas.clipRRect(lane);
    canvas.drawRect(Offset.zero & size, Paint()..color = dark ? const Color(0xFF1B2C5E) : const Color(0xFFE4E9F3));
    final band = Rect.fromLTRB(x(low), 0, math.max(x(high), x(low) + 4), h);
    canvas.drawRect(band, Paint()..color = color.withValues(alpha: dark ? 0.32 : 0.22));
    final edge = Paint()..color = color.withValues(alpha: 0.7);
    canvas.drawRect(Rect.fromLTWH(band.left, 0, 1.5, h), edge);
    canvas.drawRect(Rect.fromLTWH(band.right - 1.5, 0, 1.5, h), edge);
    // Chalk lines along the lane.
    final chalk = Paint()..color = dark ? const Color(0xFF5D72B3) : Colors.white;
    canvas.drawRect(Rect.fromLTWH(0, 0, w, 1.5), chalk);
    canvas.drawRect(Rect.fromLTWH(0, h - 1.5, w, 1.5), chalk);
    canvas.restore();
    // Typical.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x(typical) - 1, 4, 2, h - 8), const Radius.circular(1)),
      Paint()..color = (dark ? Colors.white : AppColors.ink).withValues(alpha: 0.55),
    );
    // Today: the runner.
    final c = Offset(x(value), h / 2);
    canvas.drawCircle(c, r + 2.5, Paint()..color = AppColors.ink);
    canvas.drawCircle(c, r, Paint()..color = AppColors.volt);
  }

  @override
  bool shouldRepaint(LanePainter old) =>
      old.value != value || old.low != low || old.high != high ||
      old.typical != typical || old.color != color || old.dark != dark;
}
