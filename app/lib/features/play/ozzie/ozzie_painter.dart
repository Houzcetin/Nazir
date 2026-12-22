import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/game.dart';
import 'svg_path.dart';

/// Ozzie's look. Skin and hair are parameters so other looks can be offered later.
@immutable
class OzzieLook {
  const OzzieLook({
    this.skin = const Color(0xFFE9B994),
    this.skinShade = const Color(0xFFD9A47D),
    this.hair = const Color(0xFF2B1D14),
  });
  final Color skin, skinShade, hair;
}

const _ink = Color(0xFF1B1C1B);
const _mouth = Color(0xFF8A3A34);
const _cheek = Color(0xFFE57E77);
const _band = Color(0xFFC2534D);
const _shirt = Color(0xFF2F6F62);
const _shorts = Color(0xFF3B3A45);
const _shoe = Color(0xFFE0A030);
const _shoeBack = Color(0xFFC88A1E);
const _night = Color(0xFF4F5BC4);
const _nightDeep = Color(0xFF3A45A0);

/// Draws Ozzie in one of his five moods at [seconds] into his idle animation.
/// The drawing uses a 120 x 150 design box, scaled to fit.
class OzziePainter extends CustomPainter {
  OzziePainter({
    required this.mood,
    required this.seconds,
    required this.level,
    this.look = const OzzieLook(),
  });

  final OzzieMood mood;
  final double seconds;
  final int level;
  final OzzieLook look;

  late Canvas _canvas;

  @override
  void paint(Canvas canvas, Size size) {
    _canvas = canvas;
    final scale = math.min(size.width / 120, size.height / 150);
    canvas.save();
    canvas.translate((size.width - 120 * scale) / 2, (size.height - 150 * scale) / 2);
    canvas.scale(scale);
    switch (mood) {
      case OzzieMood.energized:
        _energized();
      case OzzieMood.content:
        _content();
      case OzzieMood.sleepy:
        _sleepy();
      case OzzieMood.sluggish:
        _sluggish();
      case OzzieMood.proud:
        _proud();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(OzziePainter old) =>
      old.mood != mood || old.seconds != seconds || old.level != level || old.look != look;

  // 0 → 1 → 0 once per [period] seconds, eased.
  double _wave(double period, [double offset = 0]) {
    final phase = ((seconds + offset) % period) / period;
    return 0.5 - 0.5 * math.cos(2 * math.pi * phase);
  }

  double _phase(double period, [double offset = 0]) => ((seconds + offset) % period) / period;

  // ---- drawing helpers -------------------------------------------------------

  void _fill(String d, Color color) => _canvas.drawPath(svgPath(d), Paint()..color = color);

  void _stroke(String d, Color color, double width) => _canvas.drawPath(
    svgPath(d),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );

  void _circle(double x, double y, double r, Color color) =>
      _canvas.drawCircle(Offset(x, y), r, Paint()..color = color);

  void _oval(double x, double y, double rx, double ry, Color color) => _canvas.drawOval(
    Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
    Paint()..color = color,
  );

  void _rotated(double degrees, double x, double y, void Function() draw) {
    _canvas.save();
    _canvas.translate(x, y);
    _canvas.rotate(degrees * math.pi / 180);
    _canvas.translate(-x, -y);
    draw();
    _canvas.restore();
  }

  void _shifted(double dx, double dy, void Function() draw) {
    _canvas.save();
    _canvas.translate(dx, dy);
    draw();
    _canvas.restore();
  }

  void _text(String text, double x, double y, double size, Color color, {double opacity = 1}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w700,
          color: color.withValues(alpha: opacity),
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(_canvas, Offset(x - painter.width / 2, y - painter.height / 2));
  }

  /// The race bib shows the user's level.
  void _bib(double x, double y) {
    _canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, 18, 13), const Radius.circular(2)),
      Paint()..color = Colors.white,
    );
    _text('${level.clamp(1, 99)}', x + 9, y + 6.8, level > 9 ? 8 : 9, _ink);
  }

  void _standingLegs(Color shoes) {
    _stroke('M52 110v22M68 110v22', look.skin, 7);
    _fill('M46 130h10q8 0 8 5v2H44v-4q0-3 2-3zM62 130h10q8 0 8 5v2H60v-4q0-3 2-3z', shoes);
  }

  void _headFront({double bandOpacity = 1}) {
    _circle(34, 42, 5, look.skinShade);
    _circle(86, 42, 5, look.skinShade);
    _circle(60, 40, 26, look.skin);
    _fill('M34 38c-2-18 12-28 26-28 16 0 28 10 26 28-8-8-18-10-26-6-10-4-20-2-26 6z', look.hair);
    if (bandOpacity > 0) _stroke('M35 31q25-10 50 0', _band.withValues(alpha: bandOpacity), 5);
  }

  void _cheeks(double y, double opacity) {
    _circle(44, y, 3.6, _cheek.withValues(alpha: opacity));
    _circle(76, y, 3.6, _cheek.withValues(alpha: opacity));
  }

  // ---- moods -----------------------------------------------------------------

  /// Sprinting to the right, seen three-quarter, leaning in.
  void _energized() {
    const period = 0.5;
    final w = _wave(period);
    final drift = _phase(period);
    _shifted(10 - 24 * drift, 0, () {
      _stroke('M8 70h16M4 86h14M10 102h12',
          const Color(0xFF9FC2B9).withValues(alpha: math.sin(drift * math.pi)), 3);
    });
    final puff = _phase(0.6);
    _circle(34 - 18 * puff, 138 - 4 * puff, 5 * (0.6 + 0.8 * puff),
        const Color(0xFFC9CEC9).withValues(alpha: 0.7 * (1 - puff)));

    _shifted(0, -4 * math.sin(_phase(period / 2) * math.pi), () {
      _rotated(10, 60, 106, () {
        _rotated(-40 + 85 * w, 60, 74, () => _stroke('M60 74v13l10-3', look.skinShade, 7));
        _leg(35 - 75 * w, 75 - 60 * w, look.skinShade, _shoeBack);
        _leg(-40 + 75 * w, 15 + 60 * w, look.skin, _shoe);
        _fill('M44 68q16-6 32 0l2 34H42z', _shirt);
        _bib(54, 78);
        _fill('M42 100h36v9q-9 3-18 0-9 3-18 0z', _shorts);
        _rotated(45 - 85 * w, 60, 74, () => _stroke('M60 74v13l10-3', look.skin, 7));
        _canvas.drawRect(const Rect.fromLTWH(57, 60, 10, 10), Paint()..color = look.skinShade);
        _circle(64, 40, 26, look.skin);
        _fill('M38 44c-6-22 8-36 28-34 14 2 24 12 24 22-8-6-18-8-28-4-8 2-16 8-24 16z', look.hair);
        _circle(50, 44, 5, look.skinShade);
        _stroke('M40 31q24-12 50-3', _band, 5);
        _stroke(
          _phase(0.25) < 0.5 ? 'M41 31l-13 1M41 33l-12 6' : 'M41 31l-13-3M41 33l-12 2',
          _band,
          3.4,
        );
        _stroke('M63 35l8 3M87 35l-8 3', look.hair, 2.6);
        _oval(68, 43, 3, 4, _ink);
        _oval(82, 43, 3, 4, _ink);
        _circle(69.2, 41.6, 1, Colors.white);
        _circle(83.2, 41.6, 1, Colors.white);
        _stroke('M89 45q4 2 0 5', look.skinShade, 2);
        _fill('M68 52q8 8 16 0z', Colors.white);
        _stroke('M68 52q8 8 16 0z', _mouth, 1.5);
        _circle(86, 51, 3.4, _cheek.withValues(alpha: 0.5));
      });
    });
  }

  void _leg(double thigh, double shin, Color skin, Color shoe) {
    _rotated(thigh, 60, 106, () {
      _stroke('M60 106v13', skin, 7);
      _rotated(shin, 60, 119, () {
        _stroke('M60 119v13', skin, 7);
        _fill('M55 130h9q8 0 8 5v2H53v-4q0-3 2-3z', shoe);
      });
    });
  }

  /// Standing relaxed and waving.
  void _content() {
    final blink = _phase(4.5) > 0.95;
    _shifted(0, -3 * _wave(1.8), () {
      _standingLegs(_shoe);
      _stroke('M44 72l-6 22', look.skinShade, 7);
      _fill('M42 68q18-6 36 0l2 34H40z', _shirt);
      _bib(51, 78);
      _fill('M40 100h40v10q-10 3-20 0-10 3-20 0z', _shorts);
      _rotated(-25 * _wave(1), 76, 72, () => _stroke('M76 72l14-16 2-10', look.skin, 7));
      _canvas.drawRect(const Rect.fromLTWH(55, 60, 10, 10), Paint()..color = look.skinShade);
      _headFront();
      if (blink) {
        _stroke('M48 43h6M66 43h6', _ink, 2.2);
      } else {
        _oval(51, 43, 3.2, 4.2, _ink);
        _oval(69, 43, 3.2, 4.2, _ink);
      }
      _stroke('M53 52q7 6 14 0', _mouth, 2.2);
      _cheeks(50, 0.4);
    });
  }

  /// Pyjamas and a nightcap, yawning.
  void _sleepy() {
    for (final (offset, x, y, size) in [(0.0, 90.0, 30.0, 14.0), (1.2, 98.0, 20.0, 10.0)]) {
      final p = _phase(2.4, offset);
      final opacity = p < 0.3 ? p / 0.3 : 1 - (p - 0.3) / 0.7;
      _text('z', x + 8 * p, y - 16 * p, size, _night, opacity: opacity);
    }
    final breath = _wave(3.6);
    _canvas.save();
    _canvas.translate(60, 137);
    _canvas.scale(1 + 0.02 * breath, 1 - 0.02 * breath);
    _canvas.translate(-60, -137);
    _stroke('M52 110v22M68 110v22', look.skin, 7);
    _fill(
      'M45 130h12q6 0 6 4v3H43v-4q0-3 2-3zM61 130h12q6 0 6 4v3H59v-4q0-3 2-3z',
      const Color(0xFF9AA4F2),
    );
    _fill('M42 68q18-6 36 0l2 34H40z', _night);
    _fill('M40 100h40v10q-10 3-20 0-10 3-20 0z', _nightDeep);
    _stroke('M44 72l-6 22', look.skinShade, 7);
    _stroke('M76 72l-4 14-12-28', look.skin, 7);
    _canvas.drawRect(const Rect.fromLTWH(55, 60, 10, 10), Paint()..color = look.skinShade);
    _headFront(bandOpacity: 0);
    _fill('M33 28q27-14 54 0l-8-20q-12-8-30 4z', _night);
    _stroke('M49 12q20-12 34 10', _night, 10);
    _circle(88, 26, 5, Colors.white);
    _stroke('M33 28q27-12 54 0', Colors.white, 3);
    _stroke('M46 43q5 3 10 0M64 43q5 3 10 0', _ink, 2.4);
    _oval(60, 54, 4, 5 * (0.8 + 0.2 * breath), _mouth);
    _canvas.restore();
  }

  /// Shoulders down, head low, band slipping.
  void _sluggish() {
    _standingLegsLow();
    _stroke('M44 76l-4 26', look.skinShade, 7);
    _stroke('M76 76l4 26', look.skin, 7);
    _fill('M42 72q18-4 36 0l2 32H40z', const Color(0xFF5E8178));
    _fill('M40 102h40v10q-10 3-20 0-10 3-20 0z', const Color(0xFF55535F));
    _rotated(8 + 2 * math.sin(seconds * 0.8), 60, 66, () {
      _shifted(0, 4, () {
        _canvas.drawRect(const Rect.fromLTWH(55, 60, 10, 10), Paint()..color = look.skinShade);
        _headFront(bandOpacity: 0);
        _stroke('M36 36q22-6 48-2', _band, 5);
        _fill('M46.5 43a4.5 4.5 0 0 0 9 0zM64.5 43a4.5 4.5 0 0 0 9 0z', _ink);
        _stroke('M45 42h11M63 42h11', look.skinShade, 2);
        _stroke('M54 54h12', _mouth, 2.4);
      });
    });
  }

  void _standingLegsLow() {
    _stroke('M52 112v20M68 112v20', look.skin, 7);
    _fill(
      'M46 130h10q8 0 8 5v2H44v-4q0-3 2-3zM62 130h10q8 0 8 5v2H60v-4q0-3 2-3z',
      const Color(0xFFB9A27A),
    );
  }

  /// Arms up, gold medal, confetti.
  void _proud() {
    const confetti = [
      (18.0, 14.0, Color(0xFF4F5BC4), 0.0),
      (98.0, 10.0, Color(0xFFC2534D), 0.5),
      (10.0, 44.0, Color(0xFF2A7F57), 0.9),
      (104.0, 48.0, Color(0xFFE0A030), 1.2),
    ];
    for (final (x, y, color, offset) in confetti) {
      final p = _phase(1.6, offset);
      final opacity = p < 0.3 ? p / 0.3 : 1 - (p - 0.3) / 0.7;
      _rotated(200 * p, x + 2.5, y + 4 + 30 * p, () {
        _canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y + 30 * p, 5, 8),
            const Radius.circular(1),
          ),
          Paint()..color = color.withValues(alpha: opacity),
        );
      });
    }
    _shifted(0, -3 * _wave(1.8), () {
      _standingLegs(_shoe);
      _stroke('M44 72L28 56l-4-12', look.skinShade, 7);
      _stroke('M76 72l16-16 4-12', look.skin, 7);
      _fill('M42 68q18-6 36 0l2 34H40z', _shirt);
      _fill('M40 100h40v10q-10 3-20 0-10 3-20 0z', _shorts);
      _stroke('M52 66l8 14 8-14', _band, 3.4);
      _circle(60, 86, 7, _shoe);
      _canvas.drawCircle(
        const Offset(60, 86),
        7,
        Paint()
          ..color = const Color(0xFFB37712)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      _canvas.drawRect(const Rect.fromLTWH(55, 60, 10, 8), Paint()..color = look.skinShade);
      _headFront();
      _stroke('M46 44q5-6 10 0M64 44q5-6 10 0', _ink, 2.6);
      _fill('M50 50q10 13 20 0z', Colors.white);
      _stroke('M50 50q10 13 20 0z', _mouth, 1.5);
      _cheeks(51, 0.55);
    });
  }
}
