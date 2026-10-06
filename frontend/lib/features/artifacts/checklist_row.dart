import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets.dart';
import 'artifact_repository.dart';
import 'models.dart';

/// Строка пункта чек-листа.
class ChecklistRow extends ConsumerStatefulWidget {
  const ChecklistRow({
    super.key,
    required this.index,
    required this.item,
    required this.canWrite,
    required this.isFirst,
    required this.isLast,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onDelete,
  });

  final int index;
  final ChecklistItem item;
  final bool canWrite;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onDelete;

  @override
  ConsumerState<ChecklistRow> createState() => _ChecklistRowState();
}

class _ChecklistRowState extends ConsumerState<ChecklistRow> {
  late final TextEditingController _content;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _content = TextEditingController(text: widget.item.content);
  }

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await updateChecklistItem(ChecklistItem(
        id: widget.item.id,
        artifactId: widget.item.artifactId,
        position: widget.item.position,
        content: _content.text.trim(),
      ));
      if (mounted) setState(() => _dirty = false);
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось сохранить пункт: $e', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Text('${widget.index + 1}.'),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: _content,
            enabled: widget.canWrite,
            decoration: const InputDecoration(labelText: 'Пункт'),
            onChanged: (_) => setState(() => _dirty = true),
          ),
        ),
        if (widget.canWrite && _dirty)
          IconButton(
            tooltip: 'Сохранить пункт',
            icon: const Icon(Icons.check, size: 18),
            onPressed: _save,
          ),
        if (widget.canWrite) ...[
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_upward, size: 18),
            onPressed: widget.isFirst ? null : widget.onMoveUp,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_downward, size: 18),
            onPressed: widget.isLast ? null : widget.onMoveDown,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_outline, size: 18),
            onPressed: widget.onDelete,
          ),
        ],
      ]),
    );
  }
}
