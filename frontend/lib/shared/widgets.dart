import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../features/artifacts/models.dart';
import '../features/runs/models_runs.dart'
    show ResultStatus, RunPlanStatus, RunStatus;

// ---------------------------------------------------------------------------
// Права ролей (матрица — см. docs/roles.md)
// ---------------------------------------------------------------------------

extension RoleX on MemberRole {
  /// Проекты и модули: создание/правка/удаление структуры.
  /// Ревизия ADR-0004 (2026-10-07): tester — наравне с admin/manager.
  bool get canManageStructure =>
      this == MemberRole.admin ||
      this == MemberRole.manager ||
      this == MemberRole.tester;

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

  /// Планы и конфигурации прогонов: создание/правка (ADR-0006 D6 —
  /// tester и manager; admin/viewer — только чтение, RLS — миграция 00033).
  bool get canManageRuns =>
      this == MemberRole.tester || this == MemberRole.manager;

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

extension RunPlanStatusX on RunPlanStatus {
  /// Иконка статуса плана в списке планов (W1-5).
  IconData get icon => switch (this) {
        RunPlanStatus.draft => Icons.edit_note_outlined,
        RunPlanStatus.active => Icons.play_circle_outline,
        RunPlanStatus.archived => Icons.archive_outlined,
      };
}

extension RunStatusX on RunStatus {
  /// Иконка статуса прогона в списках/на экране прогона (W1-6).
  IconData get icon => switch (this) {
        RunStatus.draft => Icons.edit_note_outlined,
        RunStatus.running => Icons.play_circle_outline,
        RunStatus.done => Icons.task_alt,
      };

  Color get color => switch (this) {
        RunStatus.draft => const Color(0xFF9333EA),
        RunStatus.running => const Color(0xFF2563EB),
        RunStatus.done => const Color(0xFF16A34A),
      };
}

/// Статус результата/сводный worst-of — цвет как у приоритетов артефактов:
/// единая палитра зелёный/красный/янтарный/серый (W1-6, бейджи прогона).
extension ResultStatusX on ResultStatus {
  Color get color => switch (this) {
        ResultStatus.pass => const Color(0xFF16A34A),
        ResultStatus.fail => const Color(0xFFDC2626),
        ResultStatus.blocked => const Color(0xFFD97706),
        ResultStatus.skip => const Color(0xFF64748B),
      };

  IconData get icon => switch (this) {
        ResultStatus.pass => Icons.check_circle_outline,
        ResultStatus.fail => Icons.cancel_outlined,
        ResultStatus.blocked => Icons.block_outlined,
        ResultStatus.skip => Icons.skip_next_outlined,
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
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _PromptDialog(
      title: title,
      initial: initial,
      label: label,
      confirmLabel: confirmLabel,
    ),
  );
}

/// Диалог ввода названия. Контроллер принадлежит State и освобождается в
/// dispose — после полного демонтажа маршрута. Раньше он диспозился сразу
/// после возврата showDialog, а диалог ещё доигрывал анимацию закрытия:
/// первый же rebuild TextField цеплял листенер на dispose'нутый контроллер
/// и ронял кадр («TextEditingController was used after being disposed» →
/// красный экран), при этом сама мутация в БД уже успевала закоммититься.
class _PromptDialog extends StatefulWidget {
  const _PromptDialog({
    required this.title,
    required this.label,
    required this.confirmLabel,
    this.initial,
  });

  final String title;
  final String? initial;
  final String label;
  final String confirmLabel;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(labelText: widget.label),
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
            final value = _controller.text.trim();
            Navigator.of(context).pop(value.isEmpty ? null : value);
          },
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ),
  );
}
