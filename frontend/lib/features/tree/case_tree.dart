import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design_tokens.dart';
import 'project_tile.dart';
import 'tree_controller.dart';

/// Изолированный компонент дерева тест-менеджмента (спецификация v2):
/// проекты → модули. Самодостаточен — данные тянет через tree_controller,
/// сам рисует состояния загрузки/ошибки и держит раскрытие уровней;
/// визуал — дизайн-токены. Хостится панелью [TreePanel], но от неё
/// не зависит: можно перенести в любой контейнер.
class CaseTree extends ConsumerStatefulWidget {
  const CaseTree({super.key, required this.membership});

  final Membership membership;

  @override
  ConsumerState<CaseTree> createState() => _CaseTreeState();
}

class _CaseTreeState extends ConsumerState<CaseTree> {
  final Set<String> _expanded = {};

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(projectsProvider(widget.membership.clientId));
    // routerDelegate — Listenable: перестраиваемся при смене маршрута,
    // чтобы подсветка выбранного модуля (маршрут /m/<id>) была реактивной.
    return ListenableBuilder(
      listenable: GoRouter.of(context).routerDelegate,
      builder: (context, _) => projects.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Padding(
          padding: const EdgeInsets.all(AppTokens.sp3),
          child: Text('Ошибка: $e', style: Theme.of(context).textTheme.bodySmall),
        ),
        data: (items) => ListView(
          padding: const EdgeInsets.symmetric(vertical: AppTokens.sp1),
          children: [
            for (final project in items)
              ProjectTile(
                key: ValueKey(project.id),
                project: project,
                expanded: _expanded.contains(project.id),
                selectedModuleId: _selectedModuleId(context),
                onToggle: () => setState(() => _expanded.contains(project.id)
                    ? _expanded.remove(project.id)
                    : _expanded.add(project.id)),
              ),
          ],
        ),
      ),
    );
  }

  /// Идентификатор выбранного модуля, если открыт маршрут `/m/<id>`.
  static String? _selectedModuleId(BuildContext context) {
    final segments = GoRouter.of(context)
        .routerDelegate
        .currentConfiguration
        .uri
        .pathSegments;
    return segments.length == 2 && segments.first == 'm' ? segments.last : null;
  }
}