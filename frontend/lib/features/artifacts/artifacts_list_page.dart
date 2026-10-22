import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets.dart';
import '../runs/models_runs.dart';
import '../runs/run_launch_dialog.dart';
import '../runs/runs_repository.dart';
import '../tree/tree_controller.dart';
import 'artifact_card.dart';
import 'artifact_filters_bar.dart';
import 'artifacts_controller.dart';
import 'artifact_repository.dart';
import 'create_artifact_dialog.dart';

/// Список артефактов модуля с поиском и фильтрами. Режим выбора (W1-6,
/// US-01): long-press по кейсу включает мультивыбор, нижняя панель «Запустить
/// прогон» создаёт ад-хок прогон из отмеченных (tester/manager; порядок
/// отметки сохраняется — `create_test_run` материализует снапшоты в нём).
class ArtifactsListPage extends ConsumerStatefulWidget {
  const ArtifactsListPage({super.key, required this.moduleId});

  final String moduleId;

  @override
  ConsumerState<ArtifactsListPage> createState() => _ArtifactsListPageState();
}

class _ArtifactsListPageState extends ConsumerState<ArtifactsListPage> {
  bool _selecting = false;

  /// LinkedHashSet — порядок отметки; RPC создаёт run_items именно в нём.
  final Set<String> _selected = {};

  @override
  Widget build(BuildContext context) {
    final membership = ref.watch(currentMembershipProvider)!;
    final canRun = membership.role.canManageRuns;
    final state = ref.watch(artifactsProvider(widget.moduleId));
    final tags = ref.watch(tagsProvider(membership.clientId));
    final tagMap = {
      for (final t in tags.valueOrNull ?? const <Tag>[]) t.id: t
    };

    return Scaffold(
      floatingActionButton: (membership.role.canWriteArtifacts && !_selecting)
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('Создать'),
              onPressed: () => _create(context),
            )
          : null,
      bottomNavigationBar: _selecting
          ? _selectionBar(context, canRun, state.items)
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ArtifactFiltersBar(moduleId: widget.moduleId),
          Expanded(
            child: state.loading
                ? const Center(child: CircularProgressIndicator())
                : state.error != null
                    ? Center(child: Text('Ошибка: ${state.error}'))
                    : state.items.isEmpty
                        ? const Center(
                            child: Text('Артефактов нет. Создайте первый!'))
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: state.items.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 4),
                            itemBuilder: (context, index) {
                              final artifact = state.items[index];
                              final checked = _selected.contains(artifact.id);
                              if (!_selecting) {
                                return InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => context.go('/a/${artifact.id}'),
                                  onLongPress: canRun
                                      ? () => setState(() {
                                            _selecting = true;
                                            _selected.add(artifact.id);
                                          })
                                      : null,
                                  child: ArtifactCard(
                                    artifact: artifact,
                                    tags: tagMap,
                                  ),
                                );
                              }
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _toggle(artifact.id),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: checked,
                                      onChanged: (_) => _toggle(artifact.id),
                                    ),
                                    Expanded(
                                      child: ArtifactCard(
                                        artifact: artifact,
                                        tags: tagMap,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }

  void _toggle(String artifactId) {
    setState(() {
      if (!_selected.remove(artifactId)) {
        _selected.add(artifactId);
      }
    });
  }

  /// Нижняя панель режима выбора: US-01 — кнопка запуска недоступна при
  /// пустом выборе, рядом подсказка «Отметьте хотя бы один кейс».
  Widget _selectionBar(
    BuildContext context,
    bool canRun,
    List<Artifact> items,
  ) {
    final n = _selected.length;
    final titles = [
      for (final a in items)
        if (_selected.contains(a.id)) a.title,
    ];
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Выбрано: $n'),
                    if (n == 0)
                      Text(
                        'Отметьте хотя бы один кейс',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _selecting = false;
                  _selected.clear();
                }),
                child: const Text('Отмена'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: const Text('Запустить прогон'),
                onPressed: (canRun && n > 0)
                    ? () => _launchAdHocRun(titles)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Ад-хок прогон (US-01): диалог (конфигурация/название) → RPC
  /// `create_test_run` (снапшоты title+шаги, атомарно, W1-3) → экран прогона.
  Future<void> _launchAdHocRun(List<String> titles) async {
    final ids = _selected.toList();
    if (ids.isEmpty) return;
    final clientId = ref.read(currentMembershipProvider)!.clientId;
    final configs = ref.read(configurationsProvider(clientId)).valueOrNull ??
        const <Configuration>[];
    final choice = await showRunLaunchDialog(
      context,
      configs: configs,
      artifactTitles: titles,
    );
    if (choice == null) return;
    try {
      // create_test_run привязывает прогон к проекту, а страница знает
      // только модуль (маршрут /m/:moduleId).
      final projectId = await fetchModuleProjectId(widget.moduleId);
      final runId = await createTestRun(
        projectId: projectId,
        artifactIds: ids,
        configId: choice.configId,
        title: choice.title.isEmpty ? null : choice.title,
      );
      if (!mounted) return;
      setState(() {
        _selecting = false;
        _selected.clear();
      });
      // US-01 AC: после ад-хок запуска — сразу в Test Player (W1-7).
      context.go('/runs/$runId/player');
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось запустить прогон: $e', error: true);
      }
    }
  }

  Future<void> _create(BuildContext context) async {
    final created = await showCreateArtifactDialog(
      context,
      onCreate: (type, title, priority) async {
        try {
          final artifact = await createArtifact(
            moduleId: widget.moduleId,
            type: type,
            title: title,
            priority: priority,
          );
          ref.invalidate(artifactDetailProvider(artifact.id));
          // Страховка к autoDispose: список модуля перезагрузится и в тот
          // момент, когда страница ещё смонтирована (регресс: созданный
          // артефакт не появлялся в списке).
          ref.invalidate(artifactsProvider(widget.moduleId));
          return artifact;
        } catch (e) {
          if (context.mounted) {
            showSnack(context, 'Не удалось создать: $e', error: true);
          }
          return null;
        }
      },
    );
    if (created != null && context.mounted) {
      context.go('/a/${created.id}');
    }
  }
}
