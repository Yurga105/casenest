import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../shared/widgets.dart';
import 'module_tile.dart';
import 'tree_controller.dart';

/// Плитка проекта: раскрывается в дерево модулей.
class ProjectTile extends ConsumerWidget {
  const ProjectTile({
    super.key,
    required this.project,
    required this.expanded,
    required this.onToggle,
  });

  final Project project;
  final Set<String> expanded;
  final void Function(String id) onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membership = ref.watch(currentMembershipProvider)!;
    final modules = ref.watch(modulesProvider(project.id));
    return ExpansionTile(
      initiallyExpanded: expanded.contains(project.id),
      onExpansionChanged: (_) => onToggle(project.id),
      title: Text(project.name),
      childrenPadding: const EdgeInsets.only(left: 12),
      children: [
        modules.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(12),
            child: CircularProgressIndicator(),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Ошибка: $e'),
          ),
          data: (items) => ModuleChildren(
            projectId: project.id,
            modules: items,
            parentId: null,
            membership: membership,
          ),
        ),
      ],
    );
  }
}

/// Список дочерних модулей + кнопка создания модуля.
class ModuleChildren extends ConsumerWidget {
  const ModuleChildren({
    super.key,
    required this.projectId,
    required this.modules,
    required this.parentId,
    required this.membership,
  });

  final String projectId;
  final List<ModuleNode> modules;
  final String? parentId;
  final Membership membership;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children =
        modules.where((m) => m.parentModuleId == parentId).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final module in children)
          ModuleTile(module: module, modules: modules, projectId: projectId),
        if (membership.role.canManageStructure)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: Text(parentId == null ? 'Модуль' : 'Подмодуль'),
              onPressed: () => _createModule(context, ref),
            ),
          ),
      ],
    );
  }

  Future<void> _createModule(BuildContext context, WidgetRef ref) async {
    final name = await promptDialog(
      context,
      title: parentId == null ? 'Новый модуль' : 'Новый подмодуль',
    );
    if (name == null) return;
    try {
      await createModule(projectId, parentId, name);
      ref.invalidate(modulesProvider(projectId));
    } catch (e) {
      if (context.mounted) {
        showSnack(context, 'Не удалось создать модуль: $e', error: true);
      }
    }
  }
}
