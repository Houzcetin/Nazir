import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'track_style.dart';

/// A 400 m athletics track seen from above: two straights and two bends, run
/// anticlockwise from the start line at the left end of the bottom straight.
class Stadium {
  const Stadium({required this.center, required this.halfStraight});

  final Offset center;
  final double halfStraight;

  double lapLength(double radius) => 4 * halfStraight + 2 * math.pi * radius;

  Path lane(double radius) {
    final c = center, s = halfStraight, r = radius;
    return Path()
      ..moveTo(c.dx - s, c.dy + r)
      ..lineTo(c.dx + s, c.dy + r)
      ..arcTo(Rect.fromCircle(center: Offset(c.dx + s, c.dy), radius: r), math.pi / 2, -math.pi, false)
      ..lineTo(c.dx - s, c.dy - r)
      ..arcTo(Rect.fromCircle(center: Offset(c.dx - s, c.dy), radius: r), -math.pi / 2, -math.pi, false)
      ..close();
  }

  /// The point [fraction] of a lap along the lane, and the direction of travel (radians).
  (Offset, double) pointAt(double fraction, double radius) {
    final c = center, s = halfStraight, r = radius;
    final bend = math.pi * r;
    var d = (fraction % 1) * lapLength(r);
    if (d < 2 * s) return (Offset(c.dx - s + d, c.dy + r), 0);
    d -= 2 * s;
    if (d < bend) {
      final t = d / r;
      return (Offset(c.dx + s + r * math.sin(t), c.dy + r * math.cos(t)), -t);
    }
    d -= bend;
    if (d < 2 * s) return (Offset(c.dx + s - d, c.dy - r), math.pi);
    d -= 2 * s;
    final t = d / r;
    return (Offset(c.dx - s - r * math.sin(t), c.dy - r * math.cos(t)), math.pi - t);
  }
}

/// One runner on the duel track. [fraction] is laps run (1.0 = 400 m).
class TrackRunner {
  const TrackRunner({required this.color, required this.label, required this.fraction, this.me = false});
  final Color color;
  final String label;
  final double fraction;
  final bool me;
}

/// The shared geometry of a track drawn into a box [width] wide.
class _Layout {
  _Layout(Size size)
    : unit = size.width / 390,
      stadium = Stadium(
        center: Offset(size.width / 2, size.height / 2),
        halfStraight: 80 * size.width / 390,
      );

  final double unit;
  final Stadium stadium;

  double get mid => 80 * unit;
  double get band => 44 * unit;
  double get inner => mid - band / 2;
  double get outer => mid + band / 2;
}

/// Height for a track [width] wide.
double trackHeight(double width) => width * 262 / 390;

void _paintGround(Canvas canvas, Size size, _Layout l) {
  final s = l.stadium;
  canvas.drawPath(
    s.lane(l.mid),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = l.band
      ..color = TrackColors.cobalt,
  );
  // Mown infield.
  final infield = s.lane(l.inner - 2 * l.unit);
  canvas.save();
  canvas.clipPath(infield);
  canvas.drawRect(Offset.zero & size, Paint()..color = TrackColors.grass);
  final stripe = Paint()..color = TrackColors.grassLight;
  for (var x = 0.0; x < size.width; x += 28 * l.unit) {
    canvas.drawRect(Rect.fromLTWH(x, 0, 14 * l.unit, size.height), stripe);
  }
  canvas.restore();
}

void _paintLines(Canvas canvas, _Layout l, double reveal, List<double> radii) {
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4 * l.unit
    ..color = Colors.white.withValues(alpha: 0.85);
  for (final r in radii) {
    final path = l.stadium.lane(r);
    if (reveal >= 1) {
      canvas.drawPath(path, line);
    } else {
      for (final metric in path.computeMetrics()) {
        canvas.drawPath(metric.extractPath(0, metric.length * reveal), line);
      }
    }
  }
}

void _paintCrossing(Canvas canvas, _Layout l, double fraction, {required bool checkered}) {
  final (inner, _) = l.stadium.pointAt(fraction, l.inner);
  final (outer, _) = l.stadium.pointAt(fraction, l.outer);
  final across = outer - inner;
  final length = across.distance;
  canvas.save();
  canvas.translate(inner.dx, inner.dy);
  canvas.rotate(math.atan2(across.dy, across.dx));
  final w = 6 * l.unit;
  if (!checkered) {
    canvas.drawRect(Rect.fromLTWH(0, -2 * l.unit, length, 4 * l.unit), Paint()..color = Colors.white);
  } else {
    final cell = w / 2;
    for (var i = 0; i * cell < length; i++) {
      for (var j = 0; j < 2; j++) {
        canvas.drawRect(
          Rect.fromLTWH(i * cell, -w / 2 + j * cell, cell, cell),
          Paint()..color = (i + j).isEven ? Colors.white : TrackColors.ink,
        );
      }
    }
  }
  canvas.restore();
}

/// A duel: lane lines draw in, then the runners run from the start to their distance.
class DuelTrackPainter extends CustomPainter {
  DuelTrackPainter({required this.runners, required this.finish, required this.t});

  final List<TrackRunner> runners;

  /// Where the finish line sits, in laps (0.5 = 200 m).
  final double finish;

  /// 0 to 1: the opening animation.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final l = _Layout(size);
    final reveal = Curves.easeOutCubic.transform((t / 0.45).clamp(0.0, 1.0));
    final run = Curves.easeOutCubic.transform(((t - 0.25) / 0.75).clamp(0.0, 1.0));
    _paintGround(canvas, size, l);
    _paintLines(canvas, l, reveal, [l.inner, l.mid, l.outer]);
    _paintCrossing(canvas, l, 0, checkered: false);
    _paintCrossing(canvas, l, finish % 1 == 0 ? 0.999 : finish % 1, checkered: true);

    for (var i = runners.length - 1; i >= 0; i--) {
      final runner = runners[i];
      final radius = i == 0 ? l.mid - l.band / 4 : l.mid + l.band / 4;
      final (point, _) = l.stadium.pointAt(runner.fraction * run, radius);
      final r = (runner.me ? 10.5 : 9.5) * l.unit;
      canvas.drawCircle(point, r + 2.5 * l.unit, Paint()..color = runner.me ? TrackColors.ink : TrackColors.night);
      canvas.drawCircle(point, r, Paint()..color = runner.color);
      final text = TextPainter(
        text: TextSpan(
          text: runner.label,
          style: TextStyle(
            fontFamily: 'Barlow',
            fontWeight: FontWeight.w700,
            fontSize: 11 * l.unit,
            color: TrackColors.ink,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, point - Offset(text.width / 2, text.height / 2));
    }
  }

  @override
  bool shouldRepaint(DuelTrackPainter old) =>
      old.t != t || old.finish != finish || old.runners != runners;
}

/// A relay: one lap split into [segments] stretches; each closed ring fills one, in the
/// colour of whoever closed it, and the baton waits at the front.
class RelayTrackPainter extends CustomPainter {
  RelayTrackPainter({required this.fills, required this.segments, required this.t, this.wag = 0});

  /// The colour of each filled stretch, in order.
  final List<Color> fills;
  final int segments;
  final double t;

  /// -1 to 1: the baton's sway.
  final double wag;

  @override
  void paint(Canvas canvas, Size size) {
    final l = _Layout(size);
    _paintGround(canvas, size, l);
    _paintLines(canvas, l, 1, [l.inner, l.outer]);
    _paintCrossing(canvas, l, 0, checkered: true);
    if (segments <= 0) return;

    final lap = l.stadium.lapLength(l.mid);
    final along = (lap / segments - 3 * l.unit).clamp(2 * l.unit, 22 * l.unit);
    final across = 24 * l.unit;
    final shown = fills.length.clamp(0, segments);
    for (var i = 0; i < segments; i++) {
      final (p, angle) = l.stadium.pointAt((i + 0.5) / segments, l.mid);
      final filled = i < shown;
      final appear = filled ? ((t * (shown + 6) - i) / 6).clamp(0.0, 1.0) : 1.0;
      if (appear <= 0) continue;
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(angle);
      canvas.scale(0.3 + 0.7 * appear);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: along, height: across),
        Radius.circular(3 * l.unit),
      );
      if (filled) {
        canvas.drawRRect(rect, Paint()..color = fills[i].withValues(alpha: appear));
        canvas.drawRRect(
          rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5 * l.unit
            ..color = TrackColors.night.withValues(alpha: appear),
        );
      } else {
        canvas.drawRRect(rect, Paint()..color = Colors.white.withValues(alpha: 0.10));
        canvas.drawRRect(
          rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1 * l.unit
            ..color = Colors.white.withValues(alpha: 0.28),
        );
      }
      canvas.restore();
    }

    if (shown < segments && t > 0.6) {
      final (p, angle) = l.stadium.pointAt(shown / segments, l.mid);
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(angle + wag * 0.18);
      final baton = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 10 * l.unit, height: 34 * l.unit),
        Radius.circular(5 * l.unit),
      );
      canvas.drawRRect(baton.inflate(2.5 * l.unit), Paint()..color = TrackColors.ink);
      canvas.drawRRect(baton, Paint()..color = TrackColors.volt);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(RelayTrackPainter old) =>
      old.t != t || old.wag != wag || old.segments != segments || old.fills != fills;
}

/// Colours for a relay's filled stretches: the members take turns, each as often as
/// the rings they closed (the server has counts, not the order they were closed in).
List<Color> relayFills(List<(int, Color)> ringsAndColors) {
  final left = [for (final (rings, _) in ringsAndColors) rings];
  final out = <Color>[];
  var any = true;
  while (any) {
    any = false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] > 0) {
        left[i]--;
        out.add(ringsAndColors[i].$2);
        any = true;
      }
    }
  }
  return out;
}
