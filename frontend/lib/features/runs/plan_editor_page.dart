import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'models_runs.dart';
import 'plan_filter_dialog.dart';
import 'plan_filter_text.dart';
import 'plan_include_dialog.dart';
import 'run_launch_dialog.dart';
import 'runs_repository.dart';

/// Редактор плана (W1-5, US-02/03): параметры (статус, веха), статичная
/// выборка (модули/кейсы/теги, замена целиком), динамические фильтры и
/// предпросмотр выборки — тот же SQL, что материализует прогон (00033).
class PlanEditorPage extends ConsumerStatefulWidget {
  const PlanEditorPage({
    super.key,
    required this.projectId,
    required this.planId,
  });

  final String projectId;
  final String planId;

  @override
  ConsumerState<PlanEditorPage> createState() => _PlanEditorPageState();
}

class _PlanEditorPageState extends ConsumerState<PlanEditorPage> {
  /// Инвалидация плана и предпросмотра после мутаций.
  void _refresh() {
    ref.invalidate(planDetailProvider(widget.planId));
    ref.read(planPreviewTickProvider(widget.planId).notifier).state++;
    ref.invalidate(runPlansProvider(widget.projectId));
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(planDetailProvider(widget.planId));
    // Пустая выборка = RPC отклонит создание («Фильтр не вернул кейсов») —
    // кнопка запуска активна только при непустом предпросмотре.
    final preview = ref.watch(
      planPreviewProvider((projectId: widget.projectId, planId: widget.planId)),
    );
    final previewLoaded =
        preview.hasValue && (preview.valueOrNull ?? const []).isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: detail.maybeWhen(
          data: (d) => Text('План: ${d.plan.title}'),
          orElse: () => const Text('План'),
        ),
        actions: [
          if (_canEdit)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.play_arrow, size: 20),
                label: const Text('Запустить прогон'),
                onPressed: (detail.hasValue && previewLoaded)
                    ? () => _launchRun(detail.value!.plan)
                    : null,
              ),
            ),
          detail.maybeWhen(
            data: (d) => IconButton(
              tooltip: 'Переименовать план',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _canEdit ? () => _rename(d.plan) : null,
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Ошибка: $e')),
        data: (d) => _body(context, d),
      ),
    );
  }

  bool get _canEdit =>
      ref.watch(currentMembershipProvider)!.role.canManageRuns;

  /// Прогон из плана (US-02): диалог (конфигурация/название) → RPC
  /// create_test_run (снапшоты материализуются атомарно, W1-3) → экран
  /// прогона.
  Future<void> _launchRun(RunPlan plan) async {
    final clientId = ref.read(currentMembershipProvider)!.clientId;
    final configs = ref.read(configurationsProvider(clientId)).valueOrNull ??
        const <Configuration>[];
    final choice = await showRunLaunchDialog(
      context,
      configs: configs,
      planTitle: plan.title,
    );
    if (choice == null) return;
    try {
      final runId = await createTestRun(
        projectId: widget.projectId,
        planId: widget.planId,
        configId: choice.configId,
        title: choice.title.isEmpty ? null : choice.title,
      );
      ref.invalidate(runsProvider(widget.projectId));
      if (mounted) context.go('/runs/$runId');
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось запустить прогон: $e', error: true);
      }
    }
  }

  Future<void> _rename(RunPlan plan) async {
    final title = await promptDialog(
      context,
      title: 'Переименовать план',
      initial: plan.title,
    );
    if (title == null) return;
    try {
      await updateRunPlan(plan.id, title: title);
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка: $e', error: true);
    }
  }

  Future<void> _setStatus(RunPlan plan, RunPlanStatus status) async {
    try {
      await updateRunPlan(plan.id, status: status);
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка: $e', error: true);
    }
  }

  /// Явный null — снять веху (sentinel `keepMilestone` в репозитории).
  Future<void> _setMilestone(RunPlan plan, String? milestoneId) async {
    try {
      await updateRunPlan(plan.id, milestoneId: milestoneId);
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка: $e', error: true);
    }
  }

  Widget _body(BuildContext context, PlanDetail detail) {
    final membership = ref.watch(currentMembershipProvider)!;
    final canEdit = membership.role.canManageRuns;
    final milestones = ref.watch(milestonesProvider(widget.projectId));
    final milestoneList = milestones.valueOrNull ?? const <Milestone>[];
    final modules = ref.watch(modulesProvider(widget.projectId));
    final moduleList = modules.valueOrNull ?? const <ModuleNode>[];
    final tags = ref.watch(tagsProvider(membership.clientId));
    final tagList = tags.valueOrNull ?? const <Tag>[];
    final artifacts = ref.watch(projectArtifactsProvider(widget.projectId));
    final artifactList =
        artifacts.valueOrNull ?? const <ProjectArtifact>[];

    final moduleNames = {for (final m in moduleList) m.id: m.name};
    final tagNames = {for (final t in tagList) t.id: t.name};
    final artifactTitles = {for (final a in artifactList) a.id: a.title};

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // -- Параметры плана: статус и веха ------------------------------
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<RunPlanStatus>(
              segments: [
                for (final s in RunPlanStatus.values)
                  ButtonSegment(value: s, label: Text(s.label)),
              ],
              selected: {detail.plan.status},
              onSelectionChanged: canEdit
                  ? (value) => _setStatus(detail.plan, value.first)
                  : null,
            ),
            DropdownButton<String?>(
              value: milestoneList.any((m) => m.id == detail.plan.milestoneId)
                  ? detail.plan.milestoneId
                  : null,
              hint: const Text('Без вехи'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Без вехи')),
                for (final m in milestoneList)
                  DropdownMenuItem(value: m.id, child: Text(m.title)),
              ],
              onChanged:
                  canEdit ? (value) => _setMilestone(detail.plan, value) : null,
            ),
          ],
        ),
        if (!canEdit)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Только просмотр: правка планов доступна тестировщику и менеджеру',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 16),

        // -- Статичная выборка ------------------------------------------
        _sectionTitle(
          context,
          'Статичная выборка',
          trailing: canEdit
              ? TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Изменить'),
                  onPressed: () => _editIncludes(detail),
                )
              : null,
        ),
        if (detail.includes.isEmpty)
          const Text('Пусто — отмеченные вручную модули, кейсы и теги.')
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final inc in detail.includes)
                InputChip(
                  label: Text(describePlanInclude(
                    inc.type,
                    inc.refId,
                    moduleNames: moduleNames,
                    tagNames: tagNames,
                    artifactTitles: artifactTitles,
                  )),
                  onDeleted:
                      canEdit ? () => _removeInclude(detail, inc) : null,
                ),
            ],
          ),
        const SizedBox(height: 16),

        // -- Динамические фильтры ---------------------------------------
        _sectionTitle(
          context,
          'Динамические фильтры',
          trailing: canEdit
              ? TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Добавить'),
                  onPressed: _addFilter,
                )
              : null,
        ),
        if (detail.filters.isEmpty)
          const Text('Пусто — фильтры собирают выборку автоматически '
              '(«тег smoke, обновлённые за 30 дней»).')
        else
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final f in detail.filters)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.tune),
                    title: Text(describePlanFilter(
                      f.filter,
                      tagNames: tagNames,
                      moduleNames: moduleNames,
                    )),
                    trailing: canEdit
                        ? IconButton(
                            tooltip: 'Удалить фильтр',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _deleteFilter(f),
                          )
                        : null,
                  ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        _previewSection(context),
      ],
    );
  }

  Widget _sectionTitle(
    BuildContext context,
    String title, {
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _previewSection(BuildContext context) {
    final preview = ref.watch(
      planPreviewProvider(
        (projectId: widget.projectId, planId: widget.planId),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, 'Предпросмотр выборки'),
        preview.when(
          loading: () => const CircularProgressIndicator(),
          error: (e, _) => Text('Ошибка: $e'),
          data: (entries) => entries.isEmpty
              ? Text(
                  'Выборка пуста — прогон из этого плана создать не получится '
                  '(«Фильтр не вернул кейсов»).',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              : ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  title: Text('Кейсов в выборке: ${entries.length}'),
                  subtitle: Text(
                    'Тот же состав, который материализуется при запуске прогона',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  children: [
                    for (final e in entries)
                      ListTile(
                        dense: true,
                        leading: Icon(e.isChecklist
                            ? Icons.checklist_outlined
                            : Icons.description_outlined),
                        title: Text(e.title),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _editIncludes(PlanDetail detail) async {
    final modules = ref.watch(modulesProvider(widget.projectId));
    final artifacts = ref.watch(projectArtifactsProvider(widget.projectId));
    final clientId = ref.read(currentMembershipProvider)!.clientId;
    final tags = ref.watch(tagsProvider(clientId));
    final result = await showPlanIncludeDialog(
      context,
      modules: modules.valueOrNull ?? const <ModuleNode>[],
      artifacts: artifacts.valueOrNull ?? const <ProjectArtifact>[],
      tags: tags.valueOrNull ?? const <Tag>[],
      current: {
        for (final inc in detail.includes) (type: inc.type, id: inc.refId),
      },
    );
    if (result == null) return;
    try {
      await setPlanIncludes(widget.planId, result.toList());
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка: $e', error: true);
    }
  }

  Future<void> _removeInclude(PlanDetail detail, PlanInclude inc) async {
    final refs = [
      for (final i in detail.includes)
        if (i.id != inc.id) (type: i.type, id: i.refId),
    ];
    try {
      await setPlanIncludes(widget.planId, refs);
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка: $e', error: true);
    }
  }

  Future<void> _addFilter() async {
    final clientId = ref.read(currentMembershipProvider)!.clientId;
    final modules = ref.watch(modulesProvider(widget.projectId));
    final tags = ref.watch(tagsProvider(clientId));
    final filter = await showPlanFilterDialog(
      context,
      tags: tags.valueOrNull ?? const <Tag>[],
      modules: modules.valueOrNull ?? const <ModuleNode>[],
    );
    if (filter == null) return;
    try {
      await addPlanFilter(widget.planId, filter);
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка: $e', error: true);
    }
  }

  Future<void> _deleteFilter(RunPlanFilter row) async {
    try {
      await deletePlanFilter(row.id);
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Ошибка: $e', error: true);
    }
  }
}

