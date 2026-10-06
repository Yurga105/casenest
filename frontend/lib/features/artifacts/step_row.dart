import 'package:flutter/material.dart' hide Step;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets.dart';
import 'artifact_repository.dart';
import 'models.dart';

/// Строка шага: действие + ожидаемый результат + кнопки порядка/удаления.
class StepRow extends ConsumerStatefulWidget {
  const StepRow({
    super.key,
    required this.index,
    required this.step,
    required this.canWrite,
    required this.isFirst,
    required this.isLast,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onDelete,
  });

  final int index;
  final Step step;
  final bool canWrite;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onDelete;

  @override
  ConsumerState<StepRow> createState() => _StepRowState();
}

class _StepRowState extends ConsumerState<StepRow> {
  late final TextEditingController _action;
  late final TextEditingController _expected;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _action = TextEditingController(text: widget.step.action);
    _expected = TextEditingController(text: widget.step.expectedResult ?? '');
  }

  @override
  void dispose() {
    _action.dispose();
    _expected.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await updateStep(Step(
        id: widget.step.id,
        artifactId: widget.step.artifactId,
        position: widget.step.position,
        action: _action.text.trim(),
        expectedResult:
            _expected.text.trim().isEmpty ? null : _expected.text.trim(),
      ));
      if (mounted) setState(() => _dirty = false);
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось сохранить шаг: $e', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: CircleAvatar(
              radius: 12,
              child: Text('${widget.index + 1}',
                  style: const TextStyle(fontSize: 12)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(children: [
              TextField(
                controller: _action,
                enabled: widget.canWrite,
                decoration: const InputDecoration(labelText: 'Действие'),
                onChanged: (_) => setState(() => _dirty = true),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _expected,
                enabled: widget.canWrite,
                decoration:
                    const InputDecoration(labelText: 'Ожидаемый результат'),
                onChanged: (_) => setState(() => _dirty = true),
              ),
            ]),
          ),
          Column(children: [
            if (widget.canWrite && _dirty)
              IconButton(
                tooltip: 'Сохранить шаг',
                icon: const Icon(Icons.check, size: 18),
                onPressed: _save,
              ),
            Row(mainAxisSize: MainAxisSize.min, children: [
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
          ]),
        ],
      ),
    );
  }
}
