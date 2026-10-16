import 'package:flutter/material.dart';

import 'design_tokens.dart';

/// Тема приложения: собирается из дизайн-токенов (спецификация v2).
/// Плоская (теней нет — вместо них границы 1px), компактная, Inter.
class AppTheme {
  static const _seed = Color(0xFF4F46E5);

  static ThemeData light() => _base(AppPalette.light);
  static ThemeData dark() => _base(AppPalette.dark);

  static ThemeData _base(AppPalette p) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness:
          identical(p, AppPalette.dark) ? Brightness.dark : Brightness.light,
      primary: p.accent,
    ).copyWith(
      surface: p.surface,
      surfaceContainerHighest: p.surfaceSidebar,
      onSurface: p.onSurface,
      outline: p.borderHover,
      outlineVariant: p.border,
    );

    final ink = TextStyle(fontFamily: 'Inter', color: p.onSurface);
    final text = TextTheme(
      titleLarge: ink.copyWith(
          fontSize: AppTokens.fsLarge, fontWeight: FontWeight.w600, height: 1.3),
      titleMedium: ink.copyWith(
          fontSize: AppTokens.fsMedium, fontWeight: FontWeight.w600, height: 1.3),
      titleSmall: ink.copyWith(
          fontSize: AppTokens.fsSmall, fontWeight: FontWeight.w500, height: 1.3),
      bodyLarge: ink.copyWith(fontSize: AppTokens.fsMedium, height: AppTokens.lhBody),
      bodyMedium: ink.copyWith(fontSize: AppTokens.fsMedium, height: AppTokens.lhBody),
      bodySmall: ink.copyWith(
          fontSize: AppTokens.fsSmall, height: AppTokens.lhBody, color: p.onSurfaceMuted),
      labelLarge: ink.copyWith(
          fontSize: AppTokens.fsMedium, fontWeight: FontWeight.w500, height: AppTokens.lhBody),
      labelMedium: ink.copyWith(
          fontSize: AppTokens.fsSmall, fontWeight: FontWeight.w500, height: AppTokens.lhBody),
      labelSmall: ink.copyWith(
          fontSize: 12, fontWeight: FontWeight.w500, color: p.onSurfaceMuted),
    );

    final side = BorderSide(width: AppTokens.borderW, color: p.border);
    final radius = BorderRadius.circular(AppTokens.radius);
    final radiusCard = BorderRadius.circular(AppTokens.radiusCard);

    return ThemeData(
      useMaterial3: true,
      visualDensity: VisualDensity.compact,
      colorScheme: scheme,
      fontFamily: 'Inter',
      textTheme: text,
      scaffoldBackgroundColor: p.surface,
      // «Дорого и быстро»: отклик мгновенный — без ряби, hover вместо сплэша.
      splashFactory: NoSplash.splashFactory,
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      cardTheme: CardThemeData(
        elevation: 0,
        color: p.surface,
        shape: RoundedRectangleBorder(borderRadius: radiusCard, side: side),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: radiusCard, side: side),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(borderRadius: radius, borderSide: side),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: side),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(width: AppTokens.borderW, color: p.accent),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.onSurface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(width: AppTokens.borderW, color: p.borderHover),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        elevation: 0,
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: side,
        ),
      ),
      chipTheme: ChipThemeData(
        side: side,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    );
  }
}
