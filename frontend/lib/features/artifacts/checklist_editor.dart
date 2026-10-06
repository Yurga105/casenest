import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets.dart';
import 'artifact_repository.dart';
import 'checklist_row.dart';
import 'models.dart';

/// Редактор пунктов чек-листа.
class ChecklistEditor extends ConsumerStatefulWidget {
  const ChecklistEditor({
    super.key,
    required this.artifactId,
    required this.initialItems,
    required this.canWrite,
  });

  final String artifactId;
  final List<ChecklistItem> initialItems;
  final bool canWrite;

  @override
  ConsumerState<ChecklistEditor> createState() => _ChecklistEditorState();
}

class _ChecklistEditorState extends ConsumerState<ChecklistEditor> {
  late List<ChecklistItem> _items;

  @override
  void initState() {
    super.initState();
    _items = [...widget.initialItems];
  }

  Future<void> _reload() async {
    try {
      final items = await fetchChecklistItems(widget.artifactId);
      if (mounted) setState(() => _items = items);
      ref.invalidate(artifactDetailProvider(widget.artifactId));
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Ошибка загрузки пунктов: $e', error: true);
      }
    }
  }

  Future<void> _add() async {
    try {
      await addChecklistItem(widget.artifactId, _items.length);
      await _reload();
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось добавить пункт: $e', error: true);
      }
    }
  }

  Future<void> _move(int index, int delta) async {
    final target = index + delta;
    if (target < 0 || target >= _items.length) return;
    final a = _items[index];
    final b = _items[target];
    final updatedA = a.copyWith(position: b.position);
    final updatedB = b.copyWith(position: a.position);
    setState(() {
      _items[index] = updatedA;
      _items[target] = updatedB;
    });
    try {
      await updateChecklistItem(updatedA);
      await updateChecklistItem(updatedB);
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось переставить: $e', error: true);
      }
    }
  }

  Future<void> _delete(int index) async {
    try {
      await deleteChecklistItem(_items[index].id);
      await _reload();
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось удалить пункт: $e', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Text('Пункты чек-листа',
                  style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              if (widget.canWrite)
                TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Пункт'),
                  onPressed: _add,
                ),
            ]),
            if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Пунктов пока нет'),
              ),
            for (var i = 0; i < _items.length; i++)
              ChecklistRow(
                key: ValueKey(_items[i].id),
                index: i,
                item: _items[i],
                canWrite: widget.canWrite,
                isFirst: i == 0,
                isLast: i == _items.length - 1,
                onMoveUp: () => _move(i, -1),
                onMoveDown: () => _move(i, 1),
                onDelete: () => _delete(i),
              ),
          ],
        ),
      ),
    );
  }
}
