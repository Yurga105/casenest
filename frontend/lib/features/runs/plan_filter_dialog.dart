import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../artifacts/models.dart'
    show ArtifactStatus, ModuleNode, Priority, Tag;
import 'models_runs.dart';

/// Конструктор динамического фильтра плана (W1-5, US-03): мультивыбор тегов /
/// приоритетов / статусов / модулей + «обновлён за N дней». Возвращает
/// нормализованный [PlanFilter] (id отсортированы — стабильный `==`/hashCode
/// для dirty-check) или null. Пустой фильтр сохранить нельзя: он означал бы
/// «весь проект», это делает статичная выборка модуля.
Future<PlanFilter?> showPlanFilterDialog(
  BuildContext context, {
  required List<Tag> tags,
  required List<ModuleNode> modules,
}) {
  return showDialog<PlanFilter>(
    context: context,
    builder: (context) => _PlanFilterDialog(tags: tags, modules: modules),
  );
}

class _PlanFilterDialog extends StatefulWidget {
  const _PlanFilterDialog({required this.tags, required this.modules});

  final List<Tag> tags;
  final List<ModuleNode> modules;

  @override
  State<_PlanFilterDialog> createState() => _PlanFilterDialogState();
}

class _PlanFilterDialogState extends State<_PlanFilterDialog> {
  final TextEditingController _days = TextEditingController();
  final Set<String> _tagIds = {};
  final Set<String> _moduleIds = {};
  final Set<Priority> _priorities = {};
  final Set<ArtifactStatus> _statuses = {};

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  bool get _isEmpty =>
      _tagIds.isEmpty &&
      _moduleIds.isEmpty &&
      _priorities.isEmpty &&
      _statuses.isEmpty &&
      (int.tryParse(_days.text) ?? 0) <= 0;

  PlanFilter _build() {
    final days = int.tryParse(_days.text);
    return PlanFilter(
      tagIds: _tagIds.toList()..sort(),
      moduleIds: _moduleIds.toList()..sort(),
      priorities: _priorities.toList()
        ..sort((a, b) => a.index.compareTo(b.index)),
      statuses: _statuses.toList()
        ..sort((a, b) => a.index.compareTo(b.index)),
      updatedWithinDays: (days != null && days > 0) ? days : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Динамический фильтр'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _chipsSection(
                'Теги (любой из отмеченных)',
                [
                  for (final t in widget.tags)
                    (id: t.id, label: t.name, selected: _tagIds.contains(t.id)),
                ],
                (id, selected) => setState(() => selected
                    ? _tagIds.remove(id)
                    : _tagIds.add(id as String)),
              ),
              _chipsSection(
                'Приоритет (любой из отмеченных)',
                [
                  for (final p in Priority.values)
                    (id: p, label: p.label, selected: _priorities.contains(p)),
                ],
                (id, selected) => setState(() => selected
                    ? _priorities.remove(id as Priority)
                    : _priorities.add(id as Priority)),
              ),
              _chipsSection(
                'Статус артефакта',
                [
                  for (final s in ArtifactStatus.values)
                    (id: s, label: s.label, selected: _statuses.contains(s)),
                ],
                (id, selected) => setState(() => selected
                    ? _statuses.remove(id as ArtifactStatus)
                    : _statuses.add(id as ArtifactStatus)),
              ),
              _chipsSection(
                'Модули (с поддеревом)',
                [
                  for (final m in widget.modules)
                    (id: m.id, label: m.name, selected: _moduleIds.contains(m.id)),
                ],
                (id, selected) => setState(() => selected
                    ? _moduleIds.remove(id)
                    : _moduleIds.add(id as String)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _days,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Обновлён за N дней',
                  helperText: 'Артефакты, менявшиеся не раньше чем N дней назад',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _isEmpty ? null : () => Navigator.of(context).pop(_build()),
          child: const Text('Добавить'),
        ),
      ],
    );
  }

  Widget _chipsSection(
    String title,
    List<({Object id, String label, bool selected})> chips,
    void Function(Object id, bool selected) onToggle,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(title, style: Theme.of(context).textTheme.labelMedium),
        ),
        if (chips.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text('— пусто —', style: TextStyle(fontStyle: FontStyle.italic)),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final c in chips)
                FilterChip(
                  label: Text(c.label),
                  selected: c.selected,
                  onSelected: (value) => onToggle(c.id, value),
                ),
            ],
          ),
      ],
    );
  }
}
