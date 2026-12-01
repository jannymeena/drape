import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_palette.dart';
import 'app_typography.dart';

/// The app's light and dark [ThemeData], both built from an [AppPalette]
/// (which widgets read as `context.colors`). The user's choice — Profile →
/// Theme: System / Light / Dark — picks between them (`themeModeProvider`).
class AppTheme {
  AppTheme._();

  static ThemeData get light => _build(AppPalette.light);
  static ThemeData get dark => _build(AppPalette.dark);

  static ThemeData _build(AppPalette c) {
    final isDark = c.isDark;
    final scheme = ColorScheme(
      brightness: c.brightness,
      primary: c.espresso,
      onPrimary: c.onAccent,
      primaryContainer: c.espressoDark,
      onPrimaryContainer: isDark ? c.ivory : c.tan,
      secondary: c.sage,
      onSecondary: c.onAccent,
      secondaryContainer: c.sageDim,
      onSecondaryContainer: c.sageContent,
      tertiary: c.goldDark,
      onTertiary: c.onAccent,
      tertiaryContainer: c.gold,
      onTertiaryContainer: c.goldDark,
      error: c.error,
      onError: c.onAccent,
      errorContainer: c.errorContainer,
      onErrorContainer: c.onErrorContainer,
      surface: c.ivory,
      onSurface: c.ink,
      surfaceContainerLowest: c.white,
      surfaceContainerLow: c.ivoryDim,
      surfaceContainer: c.ivoryWarm,
      surfaceContainerHigh: c.sand,
      surfaceContainerHighest: c.sand,
      onSurfaceVariant: c.inkSoft,
      outline: c.taupe,
      outlineVariant: c.taupeSoft,
      shadow: c.black,
      scrim: c.black,
      inverseSurface: isDark ? const Color(0xFFF4F0EB) : const Color(0xFF31302D),
      onInverseSurface: isDark
          ? const Color(0xFF31302D)
          : const Color(0xFFF4F0EB),
      inversePrimary: isDark ? c.espressoDark : const Color(0xFFF0BBA0),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: c.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.ivory,
      canvasColor: c.ivory,
      textTheme: AppTypography.textTheme(c),
      extensions: [c],
      // A horizontal slide on both platforms: forward comes in from the
      // right, back goes out to the right, so moving between screens reads
      // as next/previous. (Android's default is a fade-and-zoom.)
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.ivory,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: c.taupeSoft,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? c.ivoryHigh : const Color(0xFF31302D),
        contentTextStyle: TextStyle(color: isDark ? c.ink : c.white),
        actionTextColor: isDark ? c.espresso : c.tan,
      ),
      splashFactory: InkRipple.splashFactory,
    );
  }
}
