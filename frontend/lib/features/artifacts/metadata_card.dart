import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets.dart';
import 'artifact_repository.dart';
import 'models.dart';

/// Метаданные артефакта: тип, приоритет, статус, название, описание.
class MetadataCard extends ConsumerStatefulWidget {
  const MetadataCard({super.key, required this.artifact, required this.canWrite});

  final Artifact artifact;
  final bool canWrite;

  @override
  ConsumerState<MetadataCard> createState() => _MetadataCardState();
}

class _MetadataCardState extends ConsumerState<MetadataCard> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  bool _dirty = false;

  Artifact get _artifact => widget.artifact;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: _artifact.title);
    _description = TextEditingController(text: _artifact.description ?? '');
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _patch(Map<String, dynamic> values) async {
    try {
      await updateArtifact(_artifact.id, values);
      ref.invalidate(artifactDetailProvider(_artifact.id));
      if (mounted) setState(() => _dirty = false);
    } catch (e) {
      if (mounted) showSnack(context, 'Не удалось сохранить: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Chip(
                label: Text(_artifact.type.label),
                visualDensity: VisualDensity.compact,
              ),
              const Spacer(),
              DropdownButton<Priority>(
                value: _artifact.priority,
                items: [
                  for (final p in Priority.values)
                    DropdownMenuItem(value: p, child: Text(p.label)),
                ],
                onChanged: widget.canWrite
                    ? (value) => _patch({'priority': value!.name})
                    : null,
              ),
              const SizedBox(width: 12),
              DropdownButton<ArtifactStatus>(
                value: _artifact.status,
                items: [
                  for (final s in ArtifactStatus.values)
                    DropdownMenuItem(value: s, child: Text(s.label)),
                ],
                onChanged: widget.canWrite
                    ? (value) => _patch({'status': value!.name})
                    : null,
              ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              enabled: widget.canWrite,
              style: Theme.of(context).textTheme.titleMedium,
              decoration: const InputDecoration(labelText: 'Название'),
              onChanged: (_) => setState(() => _dirty = true),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              enabled: widget.canWrite,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(labelText: 'Описание'),
              onChanged: (_) => setState(() => _dirty = true),
            ),
            if (widget.canWrite && _dirty) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => _patch({
                    'title': _title.text.trim(),
                    'description': _description.text.trim().isEmpty
                        ? null
                        : _description.text.trim(),
                  }),
                  child: const Text('Сохранить'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
