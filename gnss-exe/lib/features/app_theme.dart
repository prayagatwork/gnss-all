import 'package:flutter/material.dart';

/// Client asked for a choice between two theme directions:
///   "Theme red and white, red and white blue ad white and blue and black"
/// Interpreted as two selectable themes:
///   1) Red & White
///   2) Blue, White & Black
/// Exposed as a simple enum so Settings can toggle between them; both use
/// Material 3 with high-contrast text for outdoor/field readability.
enum AppThemeChoice { redWhite, blueBlackWhite }

class AppTheme {
  static ThemeData build(AppThemeChoice choice) {
    switch (choice) {
      case AppThemeChoice.redWhite:
        return _themeFrom(
          seed: const Color(0xFFC62828), // strong red
          surface: Colors.white,
          brightness: Brightness.light,
        );
      case AppThemeChoice.blueBlackWhite:
        return _themeFrom(
          seed: const Color(0xFF1565C0), // strong blue
          surface: const Color(0xFF0D1117), // near-black
          brightness: Brightness.dark,
        );
    }
  }

  static ThemeData _themeFrom({
    required Color seed,
    required Color surface,
    required Brightness brightness,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor:
          brightness == Brightness.light ? Colors.white : surface,
      textTheme: Typography.material2021().black.apply(
            bodyColor: colorScheme.onSurface,
            displayColor: colorScheme.onSurface,
          ),
      appBarTheme: AppBarTheme(
        backgroundColor: seed,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white.withValues(alpha: 0.86),
        indicatorColor: Colors.white,
        labelStyle: const TextStyle(fontWeight: FontWeight.w800),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
      cardTheme: CardThemeData(
        color: brightness == Brightness.light
            ? Colors.white
            : colorScheme.surfaceContainerHigh,
        elevation: 1,
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: brightness == Brightness.light
            ? Colors.white
            : colorScheme.surfaceContainerHighest,
        surfaceTintColor: Colors.transparent,
        elevation: 5,
        textStyle: TextStyle(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        selectedIconTheme: IconThemeData(color: seed),
        indicatorColor: seed.withValues(alpha: 0.15),
      ),
    );
  }
}
