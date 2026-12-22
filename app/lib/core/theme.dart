import 'package:flutter/material.dart';

/// The track system: chalk by day, navy at night, volt for "you". Metric
/// accents are shared by cards and charts; use [MetricColors.of] so dark mode
/// gets its own shades. Play's challenge screens add [TrackColors].
class AppColors {
  static const seed = Color(0xFF2346A0);
  static const sleep = Color(0xFF2346A0);
  static const heart = Color(0xFFD9453B);
  static const activity = Color(0xFF1F7A55);
  static const points = Color(0xFFE2A93B);

  static const ink = Color(0xFF11141B);
  static const chalk = Color(0xFFF3F5F9);
  static const night = Color(0xFF0B1638);
  static const navy = Color(0xFF10214F);
  static const volt = Color(0xFFD9F24B);
}

/// Big Shoulders for numbers and titles, Barlow Condensed for labels, Chivo
/// Mono for lists of numbers. Body text is Barlow (the theme default).
class AppType {
  static TextStyle number(double size, {Color? color}) => TextStyle(
    fontFamily: 'BigShoulders',
    fontSize: size,
    height: 1,
    color: color,
    fontWeight: FontWeight.w900,
    fontVariations: const [FontVariation('wght', 900), FontVariation('opsz', 72)],
  );

  static TextStyle label({double size = 13, Color? color}) => TextStyle(
    fontFamily: 'BarlowCondensed',
    fontSize: size,
    fontWeight: FontWeight.w700,
    letterSpacing: size * 0.11,
    color: color,
  );

  static TextStyle mono({double size = 14, Color? color, FontWeight weight = FontWeight.w500}) =>
      TextStyle(
        fontFamily: 'ChivoMono',
        fontSize: size,
        color: color,
        fontWeight: weight,
        fontVariations: [FontVariation('wght', weight == FontWeight.w700 ? 700 : 500)],
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

/// Corner radii and spacing used across screens.
class AppRadius {
  static const card = 18.0;
  static const inset = 14.0;
  static const field = 26.0;
}

class AppSpace {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 20.0;
  static const xxl = 28.0;
  /// Side padding of every screen.
  static const page = EdgeInsets.fromLTRB(20, 8, 20, 24);
}

/// Metric accent colours with a light tint for bands and icon chips.
@immutable
class MetricColors extends ThemeExtension<MetricColors> {
  const MetricColors({
    required this.sleep,
    required this.sleepTint,
    required this.heart,
    required this.heartTint,
    required this.activity,
    required this.activityTint,
  });
  final Color sleep, sleepTint, heart, heartTint, activity, activityTint;

  static const light = MetricColors(
    sleep: AppColors.sleep,
    sleepTint: Color(0xFFE6EBF7),
    heart: AppColors.heart,
    heartTint: Color(0xFFFBE7E4),
    activity: AppColors.activity,
    activityTint: Color(0xFFE2F1EA),
  );

  static const dark = MetricColors(
    sleep: Color(0xFF9DB3F2),
    sleepTint: Color(0xFF223672),
    heart: Color(0xFFF59A8F),
    heartTint: Color(0xFF4A2638),
    activity: Color(0xFF7FD1AC),
    activityTint: Color(0xFF16404A),
  );

  static MetricColors of(BuildContext context) =>
      Theme.of(context).extension<MetricColors>() ?? light;

  @override
  MetricColors copyWith({
    Color? sleep,
    Color? sleepTint,
    Color? heart,
    Color? heartTint,
    Color? activity,
    Color? activityTint,
  }) => MetricColors(
    sleep: sleep ?? this.sleep,
    sleepTint: sleepTint ?? this.sleepTint,
    heart: heart ?? this.heart,
    heartTint: heartTint ?? this.heartTint,
    activity: activity ?? this.activity,
    activityTint: activityTint ?? this.activityTint,
  );

  @override
  MetricColors lerp(MetricColors? other, double t) {
    if (other == null) return this;
    return MetricColors(
      sleep: Color.lerp(sleep, other.sleep, t)!,
      sleepTint: Color.lerp(sleepTint, other.sleepTint, t)!,
      heart: Color.lerp(heart, other.heart, t)!,
      heartTint: Color.lerp(heartTint, other.heartTint, t)!,
      activity: Color.lerp(activity, other.activity, t)!,
      activityTint: Color.lerp(activityTint, other.activityTint, t)!,
    );
  }
}

ColorScheme _scheme(Brightness brightness) {
  final base = ColorScheme.fromSeed(
    seedColor: AppColors.seed,
    brightness: brightness,
  );
  if (brightness == Brightness.light) {
    return base.copyWith(
      primary: AppColors.sleep,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFE4E9F3),
      onPrimaryContainer: AppColors.navy,
      secondary: AppColors.ink,
      onSecondary: AppColors.volt,
      secondaryContainer: const Color(0xFFE4E9F3),
      onSecondaryContainer: AppColors.navy,
      tertiary: AppColors.volt,
      onTertiary: AppColors.ink,
      surface: AppColors.chalk,
      onSurface: AppColors.ink,
      onSurfaceVariant: const Color(0xFF4A5266),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: const Color(0xFFEEF1F7),
      surfaceContainerHigh: const Color(0xFFE4E9F3),
      surfaceContainerHighest: const Color(0xFFDDE3EF),
      outline: const Color(0xFFD6DCE8),
      outlineVariant: const Color(0xFFE4E9F1),
      error: const Color(0xFFB3261E),
      inverseSurface: AppColors.ink,
      onInverseSurface: Colors.white,
    );
  }
  return base.copyWith(
    primary: const Color(0xFF9DB3F2),
    onPrimary: AppColors.navy,
    primaryContainer: const Color(0xFF1B2C5E),
    onPrimaryContainer: const Color(0xFFDCE3F5),
    secondary: AppColors.volt,
    onSecondary: AppColors.ink,
    secondaryContainer: const Color(0xFF1B2C5E),
    onSecondaryContainer: const Color(0xFFDCE3F5),
    tertiary: AppColors.volt,
    onTertiary: AppColors.ink,
    surface: AppColors.night,
    onSurface: Colors.white,
    onSurfaceVariant: const Color(0xFFC9D3F0),
    surfaceContainerLowest: const Color(0xFF13224F),
    surfaceContainerLow: const Color(0xFF13224F),
    surfaceContainer: const Color(0xFF182A5C),
    surfaceContainerHigh: const Color(0xFF1B2C5E),
    surfaceContainerHighest: const Color(0xFF22346A),
    outline: const Color(0xFF2E4278),
    outlineVariant: const Color(0xFF1E2F63),
    error: const Color(0xFFF2B8B5),
    inverseSurface: Colors.white,
    onInverseSurface: AppColors.ink,
  );
}

ThemeData buildTheme(Brightness brightness) {
  final scheme = _scheme(brightness);
  final dark = brightness == Brightness.dark;
  // The main action: ink with volt text by day, volt with ink text at night.
  final actionBg = dark ? AppColors.volt : AppColors.ink;
  final actionFg = dark ? AppColors.ink : AppColors.volt;
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'Barlow');
  TextStyle? big(TextStyle? style, double size) => style?.merge(AppType.number(size));
  final text = base.textTheme.copyWith(
    displayLarge: big(base.textTheme.displayLarge, 64),
    displayMedium: big(base.textTheme.displayMedium, 52),
    displaySmall: big(base.textTheme.displaySmall, 44),
    headlineLarge: big(base.textTheme.headlineLarge, 40),
    headlineMedium: base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.2),
    headlineSmall: base.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w600, letterSpacing: -0.2, height: 1.25,
    ),
    titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.45),
    bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.4),
    labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
  ).apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);

  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  final cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppRadius.card),
    side: dark ? BorderSide.none : BorderSide(color: scheme.outlineVariant),
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: scheme.outline, width: 1.5),
  );

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    extensions: [dark ? MetricColors.dark : MetricColors.light],
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: cardShape,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 20,
      toolbarHeight: 64,
      titleTextStyle: AppType.number(38, color: scheme.onSurface),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xFF0E1B45) : Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: actionBg,
      indicatorShape: const StadiumBorder(),
      elevation: 0,
      height: 72,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
        size: 22,
        color: states.contains(WidgetState.selected) ? actionFg : scheme.onSurfaceVariant,
      )),
      labelTextStyle: WidgetStateProperty.resolveWith((states) =>
        text.labelMedium?.copyWith(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant,
        )),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled) ? null
              : states.contains(WidgetState.selected) ? actionBg : scheme.surfaceContainerHigh),
      thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled) ? null
              : states.contains(WidgetState.selected) ? actionFg : scheme.onSurfaceVariant),
      // An off switch needs a visible outline on dark cards; when disabled
      // the outline fades to the M3 default (onSurface at 12%).
      trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? Colors.transparent
              : states.contains(WidgetState.disabled)
              ? scheme.onSurface.withValues(alpha: 0.12)
              : scheme.outline),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: actionBg,
        foregroundColor: actionFg,
        disabledBackgroundColor: scheme.surfaceContainerHighest,
        disabledForegroundColor: scheme.onSurfaceVariant,
        shape: rounded,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        textStyle: text.labelLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: rounded,
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        foregroundColor: scheme.onSurface,
        backgroundColor: scheme.surfaceContainerLowest,
        side: BorderSide(color: scheme.outline, width: 1.5),
        textStyle: text.labelLarge?.copyWith(fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: rounded,
        minimumSize: const Size(0, 44),
        foregroundColor: scheme.primary,
        textStyle: text.labelLarge?.copyWith(fontSize: 15),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(rounded),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outline, width: 1.5)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? actionBg : scheme.surfaceContainerLowest),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? actionFg : scheme.onSurfaceVariant),
        iconColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? actionFg : scheme.onSurfaceVariant),
        textStyle: WidgetStatePropertyAll(text.labelLarge),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outline, width: 1.5),
      ),
      side: WidgetStateBorderSide.resolveWith((states) => states.contains(WidgetState.selected)
          ? BorderSide(color: actionBg, width: 1.5)
          : BorderSide(color: scheme.outline, width: 1.5)),
      backgroundColor: scheme.surfaceContainerLowest,
      selectedColor: actionBg,
      showCheckmark: false,
      labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600, color: scheme.onSurface),
      secondaryLabelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: actionFg),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLowest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      minVerticalPadding: 10,
      titleTextStyle: text.titleSmall?.copyWith(fontSize: 16),
      subtitleTextStyle: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 13),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant, thickness: 1, space: 1,
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      shape: Border(),
      collapsedShape: Border(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? Colors.white : AppColors.ink,
      contentTextStyle: TextStyle(fontFamily: 'Barlow', fontSize: 15, color: dark ? AppColors.ink : Colors.white),
      actionTextColor: dark ? AppColors.sleep : AppColors.volt,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.inset)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.outlineVariant,
    ),
  );
}
