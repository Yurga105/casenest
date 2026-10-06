import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../shared/widgets.dart';
import 'project_tile.dart';
import 'tree_controller.dart';

/// Плитка модуля: переход к артефактам + меню правки.
class ModuleTile extends ConsumerWidget {
  const ModuleTile({
    super.key,
    required this.module,
    required this.modules,
    required this.projectId,
  });

  final ModuleNode module;
  final List<ModuleNode> modules;
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membership = ref.watch(currentMembershipProvider)!;
    final hasChildren = modules.any((m) => m.parentModuleId == module.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.only(left: hasChildren ? 4 : 20, right: 4),
          leading: Icon(
            hasChildren
                ? Icons.folder_outlined
                : Icons.insert_drive_file_outlined,
            size: 20,
          ),
          title: Text(module.name),
          onTap: () => context.go('/m/${module.id}'),
          trailing: membership.role.canManageStructure
              ? PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 18),
                  onSelected: (value) => _onMenu(context, ref, value),
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                        value: 'rename', child: Text('Переименовать')),
                    PopupMenuItem(
                        value: 'add_child', child: Text('Добавить подмодуль')),
                    PopupMenuItem(value: 'delete', child: Text('Удалить')),
                  ],
                )
              : null,
        ),
        if (hasChildren)
          Padding(
            padding: const EdgeInsets.only(left: 20),
            child: ModuleChildren(
              projectId: projectId,
              modules: modules,
              parentId: module.id,
              membership: membership,
            ),
          ),
      ],
    );
  }

  Future<void> _onMenu(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) async {
    if (action == 'rename') {
      final name = await promptDialog(context,
          title: 'Переименовать модуль', initial: module.name);
      if (name == null) return;
      await renameModule(module.id, name);
      ref.invalidate(modulesProvider(projectId));
    } else if (action == 'add_child') {
      final name = await promptDialog(context, title: 'Новый подмодуль');
      if (name == null) return;
      await createModule(projectId, module.id, name);
      ref.invalidate(modulesProvider(projectId));
    } else if (action == 'delete') {
      final ok = await confirmDialog(context,
          title: 'Удалить модуль?',
          text: '«${module.name}» и всё его содержимое (подмодули, артефакты) '
              'будут удалены безвозвратно.');
      if (!ok) return;
      try {
        await deleteModule(module.id);
        ref.invalidate(modulesProvider(projectId));
      if (context.mounted) {
        final location = GoRouter.of(context)
            .routerDelegate
            .currentConfiguration
            .uri
            .toString();
        if (location == '/m/${module.id}') context.go('/');
      }
      } catch (e) {
        if (context.mounted) {
          showSnack(context, 'Не удалось удалить модуль: $e', error: true);
        }
      }
    }
  }
}
