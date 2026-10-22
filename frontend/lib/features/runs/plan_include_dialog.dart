import 'package:flutter/material.dart';

import '../artifacts/models.dart' show ModuleNode, Tag;
import 'models_runs.dart';
import 'runs_repository.dart' show PlanIncludeRef, ProjectArtifact;

/// Диалог редактирования статичной выборки плана (W1-5): табы «Модули /
/// Кейсы / Теги», чекбоксы поверх текущего набора. Возвращает полный новый
/// набор [PlanIncludeRef] (замена целиком через `setPlanIncludes`) или null.
Future<Set<PlanIncludeRef>?> showPlanIncludeDialog(
  BuildContext context, {
  required List<ModuleNode> modules,
  required List<ProjectArtifact> artifacts,
  required List<Tag> tags,
  required Set<PlanIncludeRef> current,
}) {
  return showDialog<Set<PlanIncludeRef>>(
    context: context,
    builder: (context) => _PlanIncludeDialog(
      modules: modules,
      artifacts: artifacts,
      tags: tags,
      current: current,
    ),
  );
}

class _PlanIncludeDialog extends StatefulWidget {
  const _PlanIncludeDialog({
    required this.modules,
    required this.artifacts,
    required this.tags,
    required this.current,
  });

  final List<ModuleNode> modules;
  final List<ProjectArtifact> artifacts;
  final List<Tag> tags;
  final Set<PlanIncludeRef> current;

  @override
  State<_PlanIncludeDialog> createState() => _PlanIncludeDialogState();
}

class _PlanIncludeDialogState extends State<_PlanIncludeDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  late final Set<PlanIncludeRef> _picked = {...widget.current};

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  bool _has(PlanIncludeType type, String id) =>
      _picked.contains((type: type, id: id));

  void _toggle(PlanIncludeType type, String id) => setState(() {
        final ref = (type: type, id: id);
        _picked.contains(ref) ? _picked.remove(ref) : _picked.add(ref);
      });

  /// Путь модуля: «Каталог / Поиск» — по цепочке родителей.
  String _modulePath(ModuleNode module) {
    final byId = {for (final m in widget.modules) m.id: m};
    final parts = <String>[module.name];
    var parent = module.parentModuleId;
    while (parent != null && byId.containsKey(parent)) {
      final node = byId[parent]!;
      parts.insert(0, node.name);
      parent = node.parentModuleId;
    }
    return parts.join(' / ');
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: SizedBox(
        width: 560,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Text('Статичная выборка плана',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: TabBar(
                tabs: [
                  Tab(text: 'Модули'),
                  Tab(text: 'Кейсы и чек-листы'),
                  Tab(text: 'Теги'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  _list(
                    widget.modules,
                    (m) => _has(PlanIncludeType.module, m.id),
                    (m) => _toggle(PlanIncludeType.module, m.id),
                    _modulePath,
                    (m) => 'все артефакты поддерева',
                    (m) => 'module-${m.id}',
                  ),
                  _list(
                    widget.artifacts,
                    (a) => _has(PlanIncludeType.artifact, a.id),
                    (a) => _toggle(PlanIncludeType.artifact, a.id),
                    (a) => a.title,
                    (a) => a.isChecklist ? 'чек-лист' : 'тест-кейс',
                    (a) => 'artifact-${a.id}',
                  ),
                  _list(
                    widget.tags,
                    (t) => _has(PlanIncludeType.tag, t.id),
                    (t) => _toggle(PlanIncludeType.tag, t.id),
                    (t) => t.name,
                    (t) => 'все артефакты с тегом',
                    (t) => 'tag-${t.id}',
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Выбрано: ${_picked.length}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Отмена'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(_picked),
                    child: const Text('Сохранить'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Список чекбоксов вкладки; empty-состояние — когда источники пусты.
  Widget _list<T>(
    List<T> items,
    bool Function(T) selected,
    void Function(T) onTap,
    String Function(T) title,
    String Function(T) subtitle,
    String Function(T) valueKey,
  ) {
    if (items.isEmpty) {
      return const Center(child: Text('Нечего выбирать — список пуст'));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return CheckboxListTile(
          key: ValueKey(valueKey(item)),
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          value: selected(item),
          onChanged: (_) => onTap(item),
          title:
              Text(title(item), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(subtitle(item)),
        );
      },
    );
  }
}
