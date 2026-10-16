import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/design_tokens.dart';
import '../../../shared/widgets.dart';
import 'project_tile.dart';
import 'tree_controller.dart';
import 'tree_row.dart';

/// Строка модуля: переход к артефактам; подсветка выбранного маршрутом
/// `/m/<id>`, при наведении — быстрый «+» (подмодуль); контекстное меню
/// видно всегда (тач-фолбэк).
class ModuleTile extends ConsumerWidget {
  const ModuleTile({
    super.key,
    required this.module,
    required this.modules,
    required this.projectId,
    this.selectedModuleId,
  });

  final ModuleNode module;
  final List<ModuleNode> modules;
  final String projectId;
  final String? selectedModuleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membership = ref.watch(currentMembershipProvider)!;
    final hasChildren = modules.any((m) => m.parentModuleId == module.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TreeRow(
          label: module.name,
          onTap: () => context.go('/m/${module.id}'),
          selected: selectedModuleId == module.id,
          leading: Icon(
              hasChildren ? Icons.folder_outlined : Icons.description_outlined),
          onQuickAdd: membership.role.canManageStructure
              ? () => _addChild(context, ref)
              : null,
          quickAddTooltip: 'Добавить подмодуль',
          trailing: membership.role.canManageStructure
              ? PopupMenuButton<String>(
                  tooltip: 'Действия с модулем',
                  icon: Icon(Icons.more_vert,
                      size: 18, color: AppPalette.of(context).onSurfaceMuted),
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
            padding: const EdgeInsets.only(left: AppTokens.indent),
            child: ModuleChildren(
              projectId: projectId,
              modules: modules,
              parentId: module.id,
              membership: membership,
              selectedModuleId: selectedModuleId,
            ),
          ),
      ],
    );
  }

  /// Быстрое создание подмодуля (hover-кнопка «+» и пункт меню).
  Future<void> _addChild(BuildContext context, WidgetRef ref) async {
    final name = await promptDialog(context, title: 'Новый подмодуль');
    if (name == null) return;
    try {
      await createModule(projectId, module.id, name);
      ref.invalidate(modulesProvider(projectId));
    } catch (e) {
      if (context.mounted) {
        showSnack(context, 'Не удалось создать модуль: $e', error: true);
      }
    }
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
