import 'package:flutter/material.dart' hide Step;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets.dart';
import 'artifact_repository.dart';
import 'models.dart';
import 'step_row.dart';

/// Редактор шагов тест-кейса: добавление, порядок, удаление.
class StepsEditor extends ConsumerStatefulWidget {
  const StepsEditor({
    super.key,
    required this.artifactId,
    required this.initialSteps,
    required this.canWrite,
  });

  final String artifactId;
  final List<Step> initialSteps;
  final bool canWrite;

  @override
  ConsumerState<StepsEditor> createState() => _StepsEditorState();
}

class _StepsEditorState extends ConsumerState<StepsEditor> {
  late List<Step> _steps;

  @override
  void initState() {
    super.initState();
    _steps = [...widget.initialSteps];
  }

  Future<void> _reload() async {
    try {
      final steps = await fetchSteps(widget.artifactId);
      if (mounted) setState(() => _steps = steps);
      ref.invalidate(artifactDetailProvider(widget.artifactId));
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка загрузки шагов: $e', error: true);
    }
  }

  Future<void> _add() async {
    try {
      await addStep(widget.artifactId, _steps.length);
      await _reload();
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось добавить шаг: $e', error: true);
      }
    }
  }

  Future<void> _move(int index, int delta) async {
    final target = index + delta;
    if (target < 0 || target >= _steps.length) return;
    final a = _steps[index];
    final b = _steps[target];
    final updatedA = a.copyWith(position: b.position);
    final updatedB = b.copyWith(position: a.position);
    setState(() {
      _steps[index] = updatedA;
      _steps[target] = updatedB;
    });
    try {
      await updateStep(updatedA);
      await updateStep(updatedB);
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось переставить: $e', error: true);
      }
    }
  }

  Future<void> _delete(int index) async {
    try {
      await deleteStep(_steps[index].id);
      await _reload();
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось удалить шаг: $e', error: true);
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
              Text('Шаги', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              if (widget.canWrite)
                TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Шаг'),
                  onPressed: _add,
                ),
            ]),
            if (_steps.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Шагов пока нет'),
              ),
            for (var i = 0; i < _steps.length; i++)
              StepRow(
                key: ValueKey(_steps[i].id),
                index: i,
                step: _steps[i],
                canWrite: widget.canWrite,
                isFirst: i == 0,
                isLast: i == _steps.length - 1,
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
