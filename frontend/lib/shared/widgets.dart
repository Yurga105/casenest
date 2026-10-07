import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../features/artifacts/models.dart';

// ---------------------------------------------------------------------------
// Права ролей (матрица — см. docs/roles.md)
// ---------------------------------------------------------------------------

extension RoleX on MemberRole {
  /// Проекты и модули: создание/правка/удаление структуры.
  bool get canManageStructure =>
      this == MemberRole.admin || this == MemberRole.manager;

  /// Кейсы/чек-листы (вкл. шаги, пункты, статус/приоритет): создание/правка.
  /// Основная работа тестировщика (ADR-0004).
  bool get canWriteArtifacts => this == MemberRole.tester;

  /// Удаление кейсов/чек-листов (в т.ч. устаревших) — прерогатива команды
  /// тестирования (ADR-0004).
  bool get canDeleteArtifacts => this == MemberRole.tester;

  /// Словарь тегов клиента: создание/удаление тегов (admin).
  bool get canManageTags => this == MemberRole.admin;

  /// Назначение/снятие тегов на артефакте — часть авторинга (tester).
  bool get canTagArtifacts => this == MemberRole.tester;

  /// Управление участниками клиента.
  bool get canManageMembers => this == MemberRole.admin;
}

extension ArtifactTypeX on ArtifactType {
  String get db =>
      this == ArtifactType.testCase ? 'test_case' : 'checklist';
}

extension PriorityX on Priority {
  Color get color => switch (this) {
        Priority.critical => const Color(0xFFDC2626),
        Priority.high => const Color(0xFFEA580C),
        Priority.medium => const Color(0xFF2563EB),
        Priority.low => const Color(0xFF64748B),
      };
}

extension ArtifactStatusX on ArtifactStatus {
  Color get color => switch (this) {
        ArtifactStatus.draft => const Color(0xFF9333EA),
        ArtifactStatus.active => const Color(0xFF16A34A),
        ArtifactStatus.deprecated => const Color(0xFF94A3B8),
      };
}

// ---------------------------------------------------------------------------
// Форматирование и мелкие UI-хелперы
// ---------------------------------------------------------------------------

final DateFormat _df = DateFormat('dd.MM.yyyy HH:mm');

String fmtDate(DateTime? value) =>
    value == null ? '—' : _df.format(value.toLocal());

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String text,
  String confirmLabel = 'Удалить',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> promptDialog(
  BuildContext context, {
  required String title,
  String? initial,
  String label = 'Название',
  String confirmLabel = 'Сохранить',
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (value) =>
            Navigator.of(context).pop(value.trim().isEmpty ? null : value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            final value = controller.text.trim();
            Navigator.of(context).pop(value.isEmpty ? null : value);
          },
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ),
  );
}
