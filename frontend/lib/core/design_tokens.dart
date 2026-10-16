import 'package:flutter/material.dart';

/// Дизайн-токены CaseNest — «спецификация v2» (переписка с заказчиком
/// 2026-10-17): ультра-минимализм, Inter, тонкие границы 1px, деликатные
/// микро-анимации. Единый источник правды для темы (`core/theme.dart`)
/// и дерева (`features/tree`).
///
/// JSON-формат заказчика поддержан через [DesignSpec.fromMap]; расхождения
/// согласованы: акцент — индиго-бренд (красный зарезервирован за
/// Fail/удалением), добавлены surface/on_surface (в исходном примере был
/// один `text_color` с неоднозначной семантикой), границы, шрифт и motion.

/// Палитра одной темы. Светлая — slate-гамма из брифа («1px slate-100»),
/// тёмная — те же ступени «наоборот», без серого молока.
@immutable
class AppPalette {
  const AppPalette({
    required this.surface,
    required this.surfaceSidebar,
    required this.onSurface,
    required this.onSurfaceMuted,
    required this.border,
    required this.borderHover,
    required this.accent,
    required this.accentHover,
    required this.accentBg,
    required this.hoverBg,
    required this.danger,
    required this.success,
  });

  final Color surface;
  final Color surfaceSidebar;
  final Color onSurface;
  final Color onSurfaceMuted;
  final Color border;
  final Color borderHover;
  final Color accent;
  final Color accentHover;
  final Color accentBg;
  final Color hoverBg;
  final Color danger;
  final Color success;

  static const AppPalette light = AppPalette(
    surface: Color(0xFFFFFFFF),
    surfaceSidebar: Color(0xFFF8FAFC), // slate-50
    onSurface: Color(0xFF0F172A), // slate-900
    onSurfaceMuted: Color(0xFF475569), // slate-600 — ~7.6:1 на surface
    border: Color(0xFFF1F5F9), // slate-100 — границы «1px» из брифа
    borderHover: Color(0xFFE2E8F0), // slate-200
    accent: Color(0xFF4F46E5), // индиго — бренд и сид темы
    accentHover: Color(0xFF6366F1),
    accentBg: Color(0xFFEEF2FF), // indigo-50 — фон выбранного узла
    hoverBg: Color(0xFFF1F5F9), // «едва заметная подсветка»
    danger: Color(0xFFDC2626),
    success: Color(0xFF059669),
  );

  static const AppPalette dark = AppPalette(
    surface: Color(0xFF0F172A), // slate-900
    surfaceSidebar: Color(0xFF0F172A),
    onSurface: Color(0xFFE2E8F0), // slate-200
    onSurfaceMuted: Color(0xFF94A3B8), // slate-400
    border: Color(0xFF1E293B), // slate-800
    borderHover: Color(0xFF334155), // slate-700
    accent: Color(0xFF6366F1),
    accentHover: Color(0xFF818CF8),
    accentBg: Color(0xFF312E81), // indigo-900
    hoverBg: Color(0xFF1E293B),
    danger: Color(0xFFEF4444),
    success: Color(0xFF10B981),
  );

  /// Палитра активной темы.
  static AppPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// Из JSON-темы спецификации: `{"surface": "#FFFFFF", ...}`.
  /// Отсутствующие ключи наследуют [fallback] — пример заказчика со
  /// старым набором полей разбирается без ошибок.
  factory AppPalette.fromMap(
    Map<String, dynamic> map, {
    AppPalette fallback = AppPalette.light,
  }) =>
      AppPalette(
        surface: _or(map['surface'], fallback.surface),
        surfaceSidebar: _or(map['surface_sidebar'], fallback.surfaceSidebar),
        onSurface: _or(map['on_surface'], fallback.onSurface),
        onSurfaceMuted: _or(map['on_surface_muted'], fallback.onSurfaceMuted),
        border: _or(map['border'], fallback.border),
        borderHover: _or(map['border_hover'], fallback.borderHover),
        accent: _or(map['accent'], fallback.accent),
        accentHover: _or(map['accent_hover'], fallback.accentHover),
        accentBg: _or(map['accent_bg'], fallback.accentBg),
        hoverBg: _or(map['hover_bg'], fallback.hoverBg),
        danger: _or(map['danger'], fallback.danger),
        success: _or(map['success'], fallback.success),
      );

  static Color _or(Object? value, Color fallback) =>
      value == null ? fallback : _hex(value.toString(), fallback);

  @override
  bool operator ==(Object other) =>
      other is AppPalette &&
      surface == other.surface &&
      surfaceSidebar == other.surfaceSidebar &&
      onSurface == other.onSurface &&
      onSurfaceMuted == other.onSurfaceMuted &&
      border == other.border &&
      borderHover == other.borderHover &&
      accent == other.accent &&
      accentHover == other.accentHover &&
      accentBg == other.accentBg &&
      hoverBg == other.hoverBg &&
      danger == other.danger &&
      success == other.success;

  @override
  int get hashCode => Object.hash(
        surface, surfaceSidebar, onSurface, onSurfaceMuted, border,
        borderHover, accent, accentHover, accentBg, hoverBg, danger, success,
      );
}

/// `#RRGGBB` → [Color]; битая строка — [fallback].
Color _hex(String value, Color fallback) {
  final hex = value.trim().replaceFirst('#', '');
  if (hex.length != 6) return fallback;
  final v = int.tryParse(hex, radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}
/// Числовые токены: motion, отступы, контролы, типографика.
/// Плотность «про-тулинга»: компактно, но с воздухом между группами.
abstract final class AppTokens {
  // --- Motion: всё ≤200 мс — мгновенный отклик, ничего не «плывёт». ---
  /// Hover и смена цвета — 120 мс.
  static const Duration durFast = Duration(milliseconds: 120);

  /// Раскрытие узла и фейды — 160 мс.
  static const Duration durBase = Duration(milliseconds: 160);

  /// Быстрый разгон, мягкое торможение (easeOutCubic).
  static const Curve curve = Cubic(0.2, 0.0, 0.0, 1.0);

  // --- Spacing ---
  static const double sp1 = 4;
  static const double sp2 = 8;
  static const double sp3 = 12;
  static const double sp4 = 16;

  // --- Controls ---
  static const double radius = 4; // контролы и строки дерева
  static const double radiusCard = 8; // карточки, диалоги
  static const double borderW = 1;
  static const double iconSm = 16; // иконки в плотных списках
  static const double rowH = 30; // высота строки дерева
  static const double indent = 14; // отступ уровня вложенности

  // --- Typography: 16 / 14 / 13 ---
  static const double fsLarge = 16;
  static const double fsMedium = 14;
  static const double fsSmall = 13;
  static const double lhBody = 1.45;
}

/// Полная спецификация в JSON-формате заказчика (расширение v2): шрифт,
/// motion, светлая/тёмная темы, типографика, контролы. Отсутствующие ключи
/// наследуют дефолты v2. Крючок для клиентской темы (бэклог 012).
@immutable
class DesignSpec {
  const DesignSpec({
    required this.fontFamily,
    required this.light,
    required this.dark,
    required this.durFast,
    required this.durBase,
    required this.curve,
    required this.radius,
    required this.borderW,
    required this.iconSm,
    required this.rowH,
    required this.shadow,
  });

  final String fontFamily;
  final AppPalette light;
  final AppPalette dark;
  final Duration durFast;
  final Duration durBase;
  final Curve curve;
  final double radius;
  final double borderW;
  final double iconSm;
  final double rowH;
  final bool shadow;

  /// Зашитая спецификация v2 — значения совпадают с [AppPalette]/[AppTokens].
  static const DesignSpec v2 = DesignSpec(
    fontFamily: 'Inter',
    light: AppPalette.light,
    dark: AppPalette.dark,
    durFast: AppTokens.durFast,
    durBase: AppTokens.durBase,
    curve: AppTokens.curve,
    radius: AppTokens.radius,
    borderW: AppTokens.borderW,
    iconSm: AppTokens.iconSm,
    rowH: AppTokens.rowH,
    shadow: false,
  );

  factory DesignSpec.fromMap(Map<String, dynamic> map) => DesignSpec(
        fontFamily: map['font']?['family']?.toString() ?? v2.fontFamily,
        light: _theme(map['light_theme'], AppPalette.light),
        dark: _theme(map['dark_theme'], AppPalette.dark),
        durFast: _ms(map['motion']?['duration_fast'], AppTokens.durFast),
        durBase: _ms(map['motion']?['duration_base'], AppTokens.durBase),
        curve: _bezier(map['motion']?['easing']),
        radius: _d(map['controls']?['border_radius'], AppTokens.radius),
        borderW: _d(map['controls']?['border_width'], AppTokens.borderW),
        iconSm: _d(map['controls']?['icon_size'], AppTokens.iconSm),
        rowH: _d(map['typography']?['tree_row_height'], AppTokens.rowH),
        shadow: _shadow(map['controls']?['shadow']),
      );

  static AppPalette _theme(Object? map, AppPalette fallback) =>
      map is Map<String, dynamic>
          ? AppPalette.fromMap(map, fallback: fallback)
          : fallback;
}

Duration _ms(Object? v, Duration d) => v == null
    ? d
    : Duration(
        milliseconds: int.tryParse(v.toString()) ?? d.inMilliseconds);

double _d(Object? v, double d) => v == null ? d : double.tryParse(v.toString()) ?? d;

/// Нет ключа — дефолт v2 (без теней); 'none' — тоже без теней.
bool _shadow(Object? v) => v == null ? DesignSpec.v2.shadow : v.toString() != 'none';

/// `cubic-bezier(a, b, c, d)` → [Cubic]; иначе дефолт спецификации.
Curve _bezier(Object? v) {
  final m = RegExp(
    r'cubic-bezier\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)\s*\)',
  ).firstMatch(v?.toString() ?? '');
  if (m == null) return AppTokens.curve;
  return Cubic(
    double.parse(m.group(1)!),
    double.parse(m.group(2)!),
    double.parse(m.group(3)!),
    double.parse(m.group(4)!),
  );
}