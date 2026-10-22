import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/design_tokens.dart';
import '../../../shared/widgets.dart';
import 'module_tile.dart';
import 'tree_controller.dart';
import 'tree_row.dart';

/// Узел проекта: строка-раскрывашка (шеврон, 500-й вес) + дерево модулей.
/// Раскрытие — анимацией высоты 160 мс, дети — с отступом уровня 14px.
class ProjectTile extends ConsumerWidget {
  const ProjectTile({
    super.key,
    required this.project,
    required this.expanded,
    required this.selectedModuleId,
    required this.onToggle,
  });

  final Project project;
  final bool expanded;
  final String? selectedModuleId;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membership = ref.watch(currentMembershipProvider)!;
    final modules = ref.watch(modulesProvider(project.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TreeRow(
          label: project.name,
          onTap: onToggle,
          chevron: true,
          expanded: expanded,
          emphasized: true,
          // Прогоны проекта (W1-5): вход в планы и конфигурации. Кнопка
          // постоянная (тач-фолбэк), как контекстное меню модулей.
          trailing: IconButton(
            tooltip: 'Прогоны проекта',
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            color: AppPalette.of(context).onSurfaceMuted,
            icon: const Icon(Icons.play_circle_outline),
            onPressed: () => context.go('/plans/${project.id}'),
          ),
          onQuickAdd: membership.role.canManageStructure
              ? () => _createModule(context, ref)
              : null,
          quickAddTooltip: 'Добавить модуль',
        ),
        // Раскрытие: высота анимируется 160 мс, ClipRect — без «вылезаний».
        ClipRect(
          child: AnimatedSize(
            duration: AppTokens.durBase,
            curve: AppTokens.curve,
            alignment: Alignment.topCenter,
            child: !expanded
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(left: AppTokens.indent),
                    child: modules.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.all(AppTokens.sp3),
                        child: Center(
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                      error: (e, _) => Padding(
                        padding: const EdgeInsets.all(AppTokens.sp3),
                        child: Text('Ошибка: $e',
                            style: Theme.of(context).textTheme.bodySmall),
                      ),
                      data: (items) => ModuleChildren(
                        projectId: project.id,
                        modules: items,
                        parentId: null,
                        membership: membership,
                        selectedModuleId: selectedModuleId,
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  /// Быстрое создание модуля первого уровня (hover-кнопка «+» проекта).
  Future<void> _createModule(BuildContext context, WidgetRef ref) async {
    final name = await promptDialog(context, title: 'Новый модуль');
    if (name == null) return;
    try {
      await createModule(project.id, null, name);
      ref.invalidate(modulesProvider(project.id));
    } catch (e) {
      if (context.mounted) {
        showSnack(context, 'Не удалось создать модуль: $e', error: true);
      }
    }
  }
}

/// Список дочерних модулей + кнопка создания («Модуль»/«Подмодуль» —
/// в т.ч. тач-фолбэк hover-кнопки «+»; по этим меткам кликает e2e).
class ModuleChildren extends ConsumerWidget {
  const ModuleChildren({
    super.key,
    required this.projectId,
    required this.modules,
    required this.parentId,
    required this.membership,
    this.selectedModuleId,
  });

  final String projectId;
  final List<ModuleNode> modules;
  final String? parentId;
  final Membership membership;
  final String? selectedModuleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children = modules.where((m) => m.parentModuleId == parentId).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final module in children)
          ModuleTile(
            key: ValueKey(module.id),
            module: module,
            modules: modules,
            projectId: projectId,
            selectedModuleId: selectedModuleId,
          ),
        if (membership.role.canManageStructure)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, AppTokens.rowH),
              ),
              icon: const Icon(Icons.add, size: AppTokens.iconSm),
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
