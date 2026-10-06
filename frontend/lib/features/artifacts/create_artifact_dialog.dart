import 'package:flutter/material.dart';

import 'models.dart';

/// Диалог создания артефакта: тип, название, приоритет.
/// Возвращает созданный Artifact или null.
Future<Artifact?> showCreateArtifactDialog(
  BuildContext context, {
  required Future<Artifact?> Function(
          ArtifactType type, String title, Priority priority)
      onCreate,
}) {
  var type = ArtifactType.testCase;
  var priority = Priority.medium;
  final title = TextEditingController();

  return showDialog<Artifact>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Новый артефакт'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<ArtifactType>(
              segments: const [
                ButtonSegment(
                    value: ArtifactType.testCase, label: Text('Тест-кейс')),
                ButtonSegment(
                    value: ArtifactType.checklist, label: Text('Чек-лист')),
              ],
              selected: {type},
              onSelectionChanged: (value) => setState(() => type = value.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: title,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Название'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<Priority>(
              initialValue: priority,
              decoration: const InputDecoration(labelText: 'Приоритет'),
              items: [
                for (final p in Priority.values)
                  DropdownMenuItem(value: p, child: Text(p.label)),
              ],
              onChanged: (value) =>
                  setState(() => priority = value ?? Priority.medium),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () async {
              if (title.text.trim().isEmpty) return;
              final created = await onCreate(type, title.text, priority);
              if (context.mounted) Navigator.of(context).pop(created);
            },
            child: const Text('Создать'),
          ),
        ],
      ),
    ),
  );
}
