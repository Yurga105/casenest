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
  return showDialog<Artifact>(
    context: context,
    builder: (context) => _CreateArtifactDialog(onCreate: onCreate),
  );
}

class _CreateArtifactDialog extends StatefulWidget {
  const _CreateArtifactDialog({required this.onCreate});

  final Future<Artifact?> Function(
          ArtifactType type, String title, Priority priority)
      onCreate;

  @override
  State<_CreateArtifactDialog> createState() => _CreateArtifactDialogState();
}

class _CreateArtifactDialogState extends State<_CreateArtifactDialog> {
  // Контроллер принадлежит State: освобождается после демонтажа маршрута.
  final TextEditingController _title = TextEditingController();
  var _type = ArtifactType.testCase;
  var _priority = Priority.medium;
  var _creating = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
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
            selected: {_type},
            onSelectionChanged: (value) =>
                setState(() => _type = value.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Название'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<Priority>(
            initialValue: _priority,
            decoration: const InputDecoration(labelText: 'Приоритет'),
            items: [
              for (final p in Priority.values)
                DropdownMenuItem(value: p, child: Text(p.label)),
            ],
            onChanged: (value) =>
                setState(() => _priority = value ?? Priority.medium),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _creating
              ? null
              : () async {
                  if (_title.text.trim().isEmpty) return;
                  setState(() => _creating = true);
                  final created = await widget.onCreate(
                      _type, _title.text, _priority);
                  if (context.mounted) Navigator.of(context).pop(created);
                },
          child: const Text('Создать'),
        ),
      ],
    );
  }
}
