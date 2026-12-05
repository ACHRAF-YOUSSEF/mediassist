import 'package:flutter/material.dart';

/// Custom clinical design tokens & visual surfaces registered as a [ThemeExtension].
@immutable
class MediAssistColors extends ThemeExtension<MediAssistColors> {
  final Color canvasBackground;
  final Color sidebarBackground;
  final Color cardBackground;
  final Color subtleBorder;
  final Color heroGradientStart;
  final Color heroGradientEnd;
  final Color accentGlow;
  final Color successContainer;
  final Color onSuccessContainer;

  const MediAssistColors({
    required this.canvasBackground,
    required this.sidebarBackground,
    required this.cardBackground,
    required this.subtleBorder,
    required this.heroGradientStart,
    required this.heroGradientEnd,
    required this.accentGlow,
    required this.successContainer,
    required this.onSuccessContainer,
  });

  LinearGradient get heroGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [heroGradientStart, heroGradientEnd],
  );

  static const MediAssistColors light = MediAssistColors(
    canvasBackground: Color(0xFFF2F7F6),
    sidebarBackground: Color(0xFFEAF2F0),
    cardBackground: Color(0xFFFFFFFF),
    subtleBorder: Color(0xFFD0E0DC),
    heroGradientStart: Color(0xFF064E3B),
    heroGradientEnd: Color(0xFF0F6CBD),
    accentGlow: Color(0xFF14B8A6),
    successContainer: Color(0xFFD1FAE5),
    onSuccessContainer: Color(0xFF064E3B),
  );

  static const MediAssistColors dark = MediAssistColors(
    canvasBackground: Color(0xFF0A1214),
    sidebarBackground: Color(0xFF0F1B1E),
    cardBackground: Color(0xFF142327),
    subtleBorder: Color(0xFF243B41),
    heroGradientStart: Color(0xFF064E3B),
    heroGradientEnd: Color(0xFF0C4A6E),
    accentGlow: Color(0xFF2DD4BF),
    successContainer: Color(0xFF064E3B),
    onSuccessContainer: Color(0xFFD1FAE5),
  );

  @override
  MediAssistColors copyWith({
    Color? canvasBackground,
    Color? sidebarBackground,
    Color? cardBackground,
    Color? subtleBorder,
    Color? heroGradientStart,
    Color? heroGradientEnd,
    Color? accentGlow,
    Color? successContainer,
    Color? onSuccessContainer,
  }) {
    return MediAssistColors(
      canvasBackground: canvasBackground ?? this.canvasBackground,
      sidebarBackground: sidebarBackground ?? this.sidebarBackground,
      cardBackground: cardBackground ?? this.cardBackground,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      heroGradientStart: heroGradientStart ?? this.heroGradientStart,
      heroGradientEnd: heroGradientEnd ?? this.heroGradientEnd,
      accentGlow: accentGlow ?? this.accentGlow,
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
    );
  }

  @override
  MediAssistColors lerp(ThemeExtension<MediAssistColors>? other, double t) {
    if (other is! MediAssistColors) return this;
    return MediAssistColors(
      canvasBackground: Color.lerp(
        canvasBackground,
        other.canvasBackground,
        t,
      )!,
      sidebarBackground: Color.lerp(
        sidebarBackground,
        other.sidebarBackground,
        t,
      )!,
      cardBackground: Color.lerp(cardBackground, other.cardBackground, t)!,
      subtleBorder: Color.lerp(subtleBorder, other.subtleBorder, t)!,
      heroGradientStart: Color.lerp(
        heroGradientStart,
        other.heroGradientStart,
        t,
      )!,
      heroGradientEnd: Color.lerp(heroGradientEnd, other.heroGradientEnd, t)!,
      accentGlow: Color.lerp(accentGlow, other.accentGlow, t)!,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      onSuccessContainer: Color.lerp(
        onSuccessContainer,
        other.onSuccessContainer,
        t,
      )!,
    );
  }
}

/// Inherited notifier allowing any screen to read or cycle the app [ThemeMode].
class ThemeModeController extends ValueNotifier<ThemeMode> {
  ThemeModeController([super.value = ThemeMode.system]);

  void cycle() {
    switch (value) {
      case ThemeMode.system:
        value = ThemeMode.light;
      case ThemeMode.light:
        value = ThemeMode.dark;
      case ThemeMode.dark:
        value = ThemeMode.system;
    }
  }
}

class ThemeModeScope extends InheritedNotifier<ThemeModeController> {
  const ThemeModeScope({
    super.key,
    required ThemeModeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeModeController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<ThemeModeScope>()
        ?.notifier;
  }
}

abstract final class AppTheme {
  static const Color seedTeal = Color(0xFF0B6B63);

  static ThemeData get lightTheme => _buildTheme(Brightness.light);

  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static MediAssistColors colorsOf(BuildContext context) {
    return Theme.of(context).extension<MediAssistColors>() ??
        (Theme.of(context).brightness == Brightness.dark
            ? MediAssistColors.dark
            : MediAssistColors.light);
  }

  static ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final tokens = isDark ? MediAssistColors.dark : MediAssistColors.light;
    final baseScheme = ColorScheme.fromSeed(
      seedColor: seedTeal,
      secondary: const Color(0xFF0284C7),
      tertiary: const Color(0xFFD97706),
      brightness: brightness,
    );
    final scheme = isDark
        ? baseScheme.copyWith(
            surface: tokens.cardBackground,
            surfaceContainerLowest: tokens.canvasBackground,
            surfaceContainerLow: tokens.sidebarBackground,
          )
        : baseScheme.copyWith(
            primary: const Color(0xFF0B6B63),
            onPrimary: Colors.white,
            surface: tokens.cardBackground,
            surfaceContainerLowest: tokens.canvasBackground,
            surfaceContainerLow: tokens.sidebarBackground,
          );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: tokens.canvasBackground,
      extensions: <ThemeExtension<dynamic>>[tokens],
      dividerTheme: DividerThemeData(
        color: tokens.subtleBorder,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.cardBackground,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: tokens.cardBackground,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: tokens.subtleBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF0D181B) : const Color(0xFFF7FBFA),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.subtleBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          side: BorderSide(color: tokens.subtleBorder, width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: tokens.subtleBorder),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 8,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.14),
        valueIndicatorColor: scheme.primary,
        valueIndicatorTextStyle: TextStyle(
          color: scheme.onPrimary,
          fontWeight: FontWeight.w700,
        ),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.cardBackground,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: tokens.subtleBorder),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
