import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'artifact_card.dart';
import 'artifact_filters_bar.dart';
import 'artifacts_controller.dart';
import 'artifact_repository.dart';
import 'create_artifact_dialog.dart';

/// Список артефактов модуля с поиском и фильтрами.
class ArtifactsListPage extends ConsumerWidget {
  const ArtifactsListPage({super.key, required this.moduleId});

  final String moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membership = ref.watch(currentMembershipProvider)!;
    final state = ref.watch(artifactsProvider(moduleId));
    final tags = ref.watch(tagsProvider(membership.clientId));
    final tagMap = {
      for (final t in tags.valueOrNull ?? const <Tag>[]) t.id: t
    };

    return Scaffold(
      floatingActionButton: membership.role.canWriteArtifacts
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('Создать'),
              onPressed: () => _create(context, ref),
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ArtifactFiltersBar(moduleId: moduleId),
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
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => context.go('/a/${artifact.id}'),
                                child: ArtifactCard(
                                  artifact: artifact,
                                  tags: tagMap,
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final created = await showCreateArtifactDialog(
      context,
      onCreate: (type, title, priority) async {
        try {
          final artifact = await createArtifact(
            moduleId: moduleId,
            type: type,
            title: title,
            priority: priority,
          );
          ref.invalidate(artifactDetailProvider(artifact.id));
          // Страховка к autoDispose: список модуля перезагрузится и в тот
          // момент, когда страница ещё смонтирована (регресс: созданный
          // артефакт не появлялся в списке).
          ref.invalidate(artifactsProvider(moduleId));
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
