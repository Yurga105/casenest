import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets.dart';
import '../audit/audit_view.dart';
import '../tree/tree_controller.dart';
import 'artifact_repository.dart';
import 'artifacts_controller.dart';
import 'checklist_editor.dart';
import 'metadata_card.dart';
import 'steps_editor.dart';
import 'tags_card.dart';

/// Карточка артефакта: метаданные, теги, редактор и история.
class ArtifactDetailPage extends ConsumerWidget {
  const ArtifactDetailPage({super.key, required this.artifactId});

  final String artifactId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membership = ref.watch(currentMembershipProvider)!;
    final detailAsync = ref.watch(artifactDetailProvider(artifactId));

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: () {
              final artifact = detailAsync.valueOrNull?.artifact;
              context.go(artifact != null ? '/m/${artifact.moduleId}' : '/');
            },
          ),
          title: Text(
            detailAsync.valueOrNull?.artifact.title ?? 'Артефакт',
            overflow: TextOverflow.ellipsis,
          ),
          bottom: const TabBar(tabs: [
            Tab(text: 'Содержание'),
            Tab(text: 'История'),
          ]),
        ),
        body: detailAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Ошибка загрузки: $e')),
          data: (detail) => TabBarView(children: [
            ContentTab(detail: detail, membership: membership),
            AuditView(artifactId: artifactId),
          ]),
        ),
      ),
    );
  }
}

/// Вкладка «Содержание»: метаданные, теги, шаги/пункты, удаление.
class ContentTab extends ConsumerWidget {
  const ContentTab({super.key, required this.detail, required this.membership});

  final ArtifactDetail detail;
  final Membership membership;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artifact = detail.artifact;
    final canWrite = membership.role.canWriteArtifacts;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        MetadataCard(artifact: artifact, canWrite: canWrite),
        const SizedBox(height: 8),
        TagsCard(
          artifactId: artifact.id,
          clientId: membership.clientId,
          selected: detail.tagIds,
          canTag: membership.role.canTagArtifacts,
          canManageTags: membership.role.canManageTags,
        ),
        const SizedBox(height: 8),
        if (artifact.type == ArtifactType.testCase)
          StepsEditor(
            artifactId: artifact.id,
            initialSteps: detail.steps,
            canWrite: canWrite,
          )
        else
          ChecklistEditor(
            artifactId: artifact.id,
            initialItems: detail.checklistItems,
            canWrite: canWrite,
          ),
        if (membership.role.canDeleteArtifacts) ...[
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Удалить артефакт'),
              onPressed: () => _delete(context, ref),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final artifact = detail.artifact;
    final ok = await confirmDialog(
      context,
      title: 'Удалить артефакт?',
      text: '«${artifact.title}» будет удалён безвозвратно.',
    );
    if (!ok || !context.mounted) return;
    try {
      await deleteArtifact(artifact.id);
      // Список модуля перезагрузится свежим (регресс: удалённый артефакт
      // оставался в списке).
      ref.invalidate(artifactsProvider(artifact.moduleId));
      if (context.mounted) context.go('/m/${artifact.moduleId}');
    } catch (e) {
      if (context.mounted) {
        showSnack(context, 'Не удалось удалить: $e', error: true);
      }
    }
  }
}
