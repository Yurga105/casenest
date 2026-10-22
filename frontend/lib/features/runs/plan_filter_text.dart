/// Человекочитаемые подписи планов (W1-5): описание JSONB-фильтра в списке
/// фильтров плана и подписи строк статичной выборки. Чистые функции —
/// покрываются юнит-тестом `plan_filter_text_test.dart`.
library;

import 'models_runs.dart';

String _shortId(String id) => id.length <= 8 ? id : id.substring(0, 8);

/// Описание фильтра плана: условия через « · », например
/// «теги: smoke, regression · приоритет: Критический · обновлён за 30 дн.».
/// Имена тегов/модулей подставляет вызывающий (словари клиента/проекта);
/// неизвестный id показывается обрезанным uuid — артефакт отсутствия права
/// или удаления цели (полиморфная ссылка без FK).
String describePlanFilter(
  PlanFilter f, {
  Map<String, String> tagNames = const {},
  Map<String, String> moduleNames = const {},
}) {
  final parts = <String>[];
  if (f.tagNames.isNotEmpty) {
    parts.add('теги: ${f.tagNames.join(', ')}');
  }
  if (f.tagIds.isNotEmpty) {
    final named = [
      for (final id in f.tagIds) tagNames[id] ?? '#${_shortId(id)}',
    ];
    parts.add('теги: ${named.join(', ')}');
  }
  if (f.priorities.isNotEmpty) {
    parts.add('приоритет: ${[for (final p in f.priorities) p.label].join(', ')}');
  }
  if (f.statuses.isNotEmpty) {
    parts.add('статус: ${[for (final s in f.statuses) s.label].join(', ')}');
  }
  if (f.moduleIds.isNotEmpty) {
    final named = [
      for (final id in f.moduleIds) moduleNames[id] ?? _shortId(id),
    ];
    parts.add('модули: ${named.join(', ')}');
  }
  if (f.updatedWithinDays != null) {
    parts.add('обновлён за ${f.updatedWithinDays} дн.');
  }
  return parts.isEmpty ? 'любые кейсы проекта' : parts.join(' · ');
}

/// Подпись строки статичной выборки плана: «Модуль: Каталог (с поддеревом)»,
/// «Кейс: Поиск футболки», «Тег: smoke».
String describePlanInclude(
  PlanIncludeType type,
  String refId, {
  Map<String, String> moduleNames = const {},
  Map<String, String> tagNames = const {},
  Map<String, String> artifactTitles = const {},
}) {
  switch (type) {
    case PlanIncludeType.module:
      final name = moduleNames[refId] ?? _shortId(refId);
      return 'Модуль: $name (с поддеревом)';
    case PlanIncludeType.artifact:
      final title = artifactTitles[refId] ?? 'артефакт ${_shortId(refId)}';
      return 'Кейс: $title';
    case PlanIncludeType.tag:
      final name = tagNames[refId] ?? _shortId(refId);
      return 'Тег: $name';
  }
}
