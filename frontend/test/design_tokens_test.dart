import 'dart:math' as math;

import 'package:casenest/core/design_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Спецификация v2 в JSON-формате заказчика — эталон для DesignSpec.fromMap.
const _specV2 = {
  'font': {'family': 'Inter', 'fallback': 'system-ui'},
  'motion': {
    'duration_fast': 120,
    'duration_base': 160,
    'easing': 'cubic-bezier(0.2, 0.0, 0.0, 1.0)',
  },
  'light_theme': {
    'surface': '#FFFFFF',
    'surface_sidebar': '#F8FAFC',
    'on_surface': '#0F172A',
    'on_surface_muted': '#475569',
    'border': '#F1F5F9',
    'border_hover': '#E2E8F0',
    'accent': '#4F46E5',
    'accent_hover': '#6366F1',
    'accent_bg': '#EEF2FF',
    'hover_bg': '#F1F5F9',
    'danger': '#DC2626',
    'success': '#059669',
  },
  'dark_theme': {
    'surface': '#0F172A',
    'surface_sidebar': '#0F172A',
    'on_surface': '#E2E8F0',
    'on_surface_muted': '#94A3B8',
    'border': '#1E293B',
    'border_hover': '#334155',
    'accent': '#6366F1',
    'accent_hover': '#818CF8',
    'accent_bg': '#312E81',
    'hover_bg': '#1E293B',
    'danger': '#EF4444',
    'success': '#10B981',
  },
  'typography': {
    'font_size_large': 16,
    'font_size_medium': 14,
    'font_size_small': 13,
    'line_height': 1.45,
    'tree_row_height': 30,
  },
  'controls': {
    'border_radius': 4,
    'border_width': 1,
    'icon_size': 16,
    'padding_small': 8,
    'padding_medium': 12,
    'padding_large': 16,
    'shadow': 'none',
  },
};

void main() {
  test('DesignSpec.fromMap разбирает спецификацию v2 дословно', () {
    final spec = DesignSpec.fromMap(_specV2);
    expect(spec.fontFamily, 'Inter');
    expect(spec.light, AppPalette.light);
    expect(spec.dark, AppPalette.dark);
    expect(spec.durFast, AppTokens.durFast);
    expect(spec.durBase, AppTokens.durBase);
    expect(spec.curve.toString(), AppTokens.curve.toString());
    expect(spec.radius, AppTokens.radius);
    expect(spec.borderW, AppTokens.borderW);
    expect(spec.iconSm, AppTokens.iconSm);
    expect(spec.rowH, AppTokens.rowH);
    expect(spec.shadow, isFalse);
  });

  test('недостающие ключи наследуют дефолты (исходный пример заказчика)', () {
    // Формат примера заказчика: другой набор ключей,.hex-строки, лишние поля.
    final spec = DesignSpec.fromMap({
      'font': {'family': 'Inter'},
      'light_theme': {
        'primary_color': '#000000',
        'accent_color': '#FF0000',
        'text_color': '#FFFFFF',
      },
    });
    // Разбирается без ошибок; известные ключи применены, остальное — v2.
    expect(spec.light, AppPalette.light);
    expect(spec.dark, AppPalette.dark);
    expect(spec.fontFamily, 'Inter');
    expect(spec.shadow, isFalse); // controls нет → «нет теней»
  });

  test('красный зарезервирован за семантикой: акцент — индиго', () {
    // Согласованное отклонение от примера заказчика (#FF0000):
    // danger/Fail — красный, акцент — индиго-бренд.
    expect(AppPalette.light.danger, const Color(0xFFDC2626));
    expect(AppPalette.light.accent, const Color(0xFF4F46E5));
  });

  test('контраст текста: onSurface ≥ 7:1, onSurfaceMuted ≥ 4.5:1 (обе темы)',
      () {
    for (final p in const [AppPalette.light, AppPalette.dark]) {
      expect(contrast(p.onSurface, p.surface), greaterThan(7));
      expect(contrast(p.onSurfaceMuted, p.surface), greaterThan(4.5));
    }
  });
}

// WCAG-контраст (https://www.w3.org/TR/WCAG21/#dfn-contrast-ratio).
double _channel(double v) =>
    v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

double _lum(Color c) => 0.2126 * _channel(c.r) +
    0.7152 * _channel(c.g) +
    0.0722 * _channel(c.b);

double contrast(Color a, Color b) {
  final l1 = _lum(a);
  final l2 = _lum(b);
  return l1 > l2 ? (l1 + 0.05) / (l2 + 0.05) : (l2 + 0.05) / (l1 + 0.05);
}