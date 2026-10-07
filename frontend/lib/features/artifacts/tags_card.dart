import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'artifact_repository.dart';

/// Выбор тегов артефакта + быстрое создание нового тега.
class TagsCard extends ConsumerStatefulWidget {
  const TagsCard({
    super.key,
    required this.artifactId,
    required this.clientId,
    required this.selected,
    required this.canTag,
    required this.canManageTags,
  });

  final String artifactId;
  final String clientId;
  final List<String> selected;

  /// Назначение/снятие тегов на артефакте — часть авторинга (tester).
  final bool canTag;

  /// Создание тегов — словарь клиента (admin), см. docs/roles.md (ADR-0004).
  final bool canManageTags;

  @override
  ConsumerState<TagsCard> createState() => _TagsCardState();
}

class _TagsCardState extends ConsumerState<TagsCard> {
  late List<String> _selected;

  @override
  void initState() {
    super.initState();
    _selected = [...widget.selected];
  }

  @override
  Widget build(BuildContext context) {
    final tags = ref.watch(tagsProvider(widget.clientId));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Теги', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final tag in tags.valueOrNull ?? const <Tag>[])
                  FilterChip(
                    label: Text(tag.name),
                    selected: _selected.contains(tag.id),
                    onSelected: widget.canTag
                        ? (value) => _toggle(tag.id, value)
                        : null,
                  ),
                if (widget.canManageTags)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: const Text('Тег'),
                    onPressed: _createTag,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggle(String tagId, bool value) async {
    setState(() => value ? _selected.add(tagId) : _selected.remove(tagId));
    try {
      await setArtifactTags(widget.artifactId, _selected);
      ref.invalidate(artifactDetailProvider(widget.artifactId));
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка тегов: $e', error: true);
    }
  }

  Future<void> _createTag() async {
    final name = await promptDialog(context, title: 'Новый тег', label: 'Имя');
    if (name == null) return;
    try {
      final row = await Supabase.instance.client
          .from('tags')
          .insert({'client_id': widget.clientId, 'name': name})
          .select('id, client_id, name, color')
          .single();
      final tag = Tag.fromJson(row);
      ref.invalidate(tagsProvider(widget.clientId));
      // admin ведёт словарь; tester сразу вешает тег на артефакт.
      if (widget.canTag) await _toggle(tag.id, true);
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось создать тег: $e', error: true);
      }
    }
  }
}
