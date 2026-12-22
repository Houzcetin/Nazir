import 'package:flutter/material.dart';

/// The look of challenges: an athletics track. Cobalt track, night sky, infield grass,
/// chalk lines and volt for "you". Used only inside Play's challenge screens.
class TrackColors {
  static const cobalt = Color(0xFF2346A0);
  static const cobaltLane = Color(0xFF2E55B5);
  static const night = Color(0xFF10214F);
  static const grass = Color(0xFF1F5E46);
  static const grassLight = Color(0xFF246A50);
  static const chalk = Color(0xFFF3F5F9);
  static const ink = Color(0xFF11141B);
  static const muted = Color(0xFF4A5266);
  static const mist = Color(0xFFC9D3F0);
  static const volt = Color(0xFFD9F24B);
  static const medal = Color(0xFFE2A93B);
  static const mint = Color(0xFF8FD3B2);
  static const pin = Color(0xFF8C95A8);
  static const leave = Color(0xFFB3261E);
  static const leaveDark = Color(0xFFF2B8B5);

  /// Runner colours after the user's volt: white, mint, gold, then two more.
  static const runners = [Color(0xFFFFFFFF), mint, medal, Color(0xFFF09B96), Color(0xFF9AA4F2)];
}

/// Big Shoulders for titles and numbers (stadium signage), Barlow for text,
/// Barlow Condensed for labels, Chivo Mono for the timing board.
class TrackType {
  static TextStyle display(double size, {Color? color, double weight = 900}) => TextStyle(
    fontFamily: 'BigShoulders',
    fontSize: size,
    height: 1,
    color: color,
    fontWeight: FontWeight.w900,
    fontVariations: [FontVariation.weight(weight), const FontVariation('opsz', 72)],
  );

  static TextStyle label({double size = 14, Color? color}) => TextStyle(
    fontFamily: 'BarlowCondensed',
    fontSize: size,
    fontWeight: FontWeight.w700,
    letterSpacing: size * 0.1,
    color: color,
  );

  static TextStyle body({double size = 15, Color? color, FontWeight weight = FontWeight.w400}) =>
      TextStyle(fontFamily: 'Barlow', fontSize: size, height: 1.4, fontWeight: weight, color: color);

  static TextStyle mono({double size = 15, Color? color, double weight = 700}) => TextStyle(
    fontFamily: 'ChivoMono',
    fontSize: size,
    color: color,
    fontWeight: weight >= 600 ? FontWeight.w700 : FontWeight.w500,
    fontVariations: [FontVariation.weight(weight)],
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// Light or dark ground for the chalk parts of a challenge screen.
class TrackGround {
  const TrackGround._(this.background, this.text, this.muted, this.line, this.accent);

  final Color background, text, muted, line, accent;

  static const light = TrackGround._(
    TrackColors.chalk,
    TrackColors.ink,
    TrackColors.muted,
    Color(0xFFD6DCE8),
    TrackColors.cobalt,
  );
  static const dark = TrackGround._(
    Color(0xFF0B1638),
    Color(0xFFFFFFFF),
    TrackColors.mist,
    Color(0xFF34477E),
    Color(0xFF9DB3F2),
  );

  static TrackGround of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// The main action: ink with volt text on chalk, volt with ink text at night.
class TrackButton extends StatelessWidget {
  const TrackButton({super.key, required this.label, required this.onPressed, this.night = false});

  final String label;
  final VoidCallback? onPressed;
  final bool night;

  @override
  Widget build(BuildContext context) {
    final dark = night || Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: 54,
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: dark ? TrackColors.volt : TrackColors.ink,
          foregroundColor: dark ? TrackColors.ink : TrackColors.volt,
          disabledBackgroundColor: dark ? const Color(0xFF5B6478) : const Color(0xFF8A93A6),
          disabledForegroundColor: dark ? TrackColors.ink : TrackColors.chalk,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TrackType.body(size: 16, weight: FontWeight.w700),
        ),
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}
