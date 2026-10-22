/// Репозиторий контура прогонов (W1): PostgREST CRUD + RPC из миграции
/// 20260101000032 (`create_test_run`, `bulk_*`, `preview_run_selection`,
/// `plan_artifact_status`). Права проверяет БД (RLS/RPC) — репозиторий
/// не дублирует роль-чеки, только передаёт ошибки наверх.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models_runs.dart';

SupabaseClient get _db => Supabase.instance.client;

// ---------------------------------------------------------------------------
// Конфигурации — словарь клиента, unique(client_id, name)
// ---------------------------------------------------------------------------

Future<List<Configuration>> fetchConfigurations(String clientId) async {
  final rows = await _db
      .from('configurations')
      .select('id, client_id, name, created_at, updated_at')
      .eq('client_id', clientId)
      .order('name');
  return rows.map<Configuration>(Configuration.fromJson).toList();
}

Future<Configuration> createConfiguration(
    String clientId, String name) async {
  final row = await _db
      .from('configurations')
      .insert({'client_id': clientId, 'name': name.trim()})
      .select()
      .single();
  return Configuration.fromJson(row);
}

Future<void> renameConfiguration(String id, String name) =>
    _db.from('configurations').update({'name': name.trim()}).eq('id', id);

/// Не сработает, пока на конфигурацию есть прогоны (on delete restrict) —
/// ошибка FK пробрасывается в UI как есть.
Future<void> deleteConfiguration(String id) =>
    _db.from('configurations').delete().eq('id', id);

// ---------------------------------------------------------------------------
// Вехи (milestones-lite, US-10)
// ---------------------------------------------------------------------------

Future<List<Milestone>> fetchMilestones(String projectId) async {
  final rows = await _db
      .from('milestones')
      .select('id, client_id, project_id, title, due_date, created_at, '
          'updated_at')
      .eq('project_id', projectId)
      .order('due_date');
  return rows.map<Milestone>(Milestone.fromJson).toList();
}

Future<Milestone> createMilestone({
  required String projectId,
  required String title,
  required DateTime dueDate,
}) async {
  final row = await _db.from('milestones').insert({
    'project_id': projectId,
    'title': title.trim(),
    'due_date': dateOnly(dueDate),
  }).select().single();
  return Milestone.fromJson(row);
}

Future<void> updateMilestone(String id, {String? title, DateTime? dueDate}) =>
    _db.from('milestones').update({
      if (title != null) 'title': title.trim(),
      if (dueDate != null) 'due_date': dateOnly(dueDate),
    }).eq('id', id);

Future<void> deleteMilestone(String id) =>
    _db.from('milestones').delete().eq('id', id);

// ---------------------------------------------------------------------------
// Планы прогонов
// ---------------------------------------------------------------------------

Future<List<RunPlan>> fetchRunPlans(String projectId) async {
  final rows = await _db
      .from('run_plans')
      .select('id, client_id, project_id, title, milestone_id, status, '
          'created_by, created_at, updated_at')
      .eq('project_id', projectId)
      .order('created_at', ascending: false);
  return rows.map<RunPlan>(RunPlan.fromJson).toList();
}

/// План целиком: заголовок + статичная выборка + динамические фильтры.
class PlanDetail {
  const PlanDetail({
    required this.plan,
    required this.includes,
    required this.filters,
  });

  final RunPlan plan;
  final List<PlanInclude> includes;
  final List<RunPlanFilter> filters;
}

Future<PlanDetail> fetchPlanDetail(String planId) async {
  final planRow = await _db
      .from('run_plans')
      .select('id, client_id, project_id, title, milestone_id, status, '
          'created_by, created_at, updated_at')
      .eq('id', planId)
      .single();
  final includeRows = await _db
      .from('run_plan_includes')
      .select('id, plan_id, include_type, include_id')
      .eq('plan_id', planId)
      .order('created_at');
  final filterRows = await _db
      .from('run_plan_filters')
      .select('id, plan_id, filter')
      .eq('plan_id', planId)
      .order('created_at');
  return PlanDetail(
    plan: RunPlan.fromJson(planRow),
    includes: includeRows.map<PlanInclude>(PlanInclude.fromJson).toList(),
    filters: filterRows.map<RunPlanFilter>(RunPlanFilter.fromJson).toList(),
  );
}

Future<RunPlan> createRunPlan({
  required String projectId,
  required String title,
  String? milestoneId,
}) async {
  final row = await _db.from('run_plans').insert({
    'project_id': projectId,
    'title': title.trim(),
    if (milestoneId != null) 'milestone_id': milestoneId,
  }).select().single();
  return RunPlan.fromJson(row);
}

/// Явный `milestoneId: null` снимает привязку к вехе — sentinel
/// [keepMilestone] различает «не меняем» и «очищаем».
const Object keepMilestone = Object();

Future<void> updateRunPlan(
  String id, {
  String? title,
  RunPlanStatus? status,
  Object? milestoneId = keepMilestone,
}) =>
    _db.from('run_plans').update({
      if (title != null) 'title': title.trim(),
      if (status != null) 'status': status.name,
      if (!identical(milestoneId, keepMilestone)) 'milestone_id': milestoneId,
    }).eq('id', id);

/// Прогоны плана не удаляются вместе с ним (plan_id → set null, история
/// живёт на снапшотах) — W1-3.
Future<void> deleteRunPlan(String id) =>
    _db.from('run_plans').delete().eq('id', id);

/// Ссылка статичной выборки при создании/правке плана: что включить.
typedef PlanIncludeRef = ({PlanIncludeType type, String id});

/// Заменяет статичную выборку плана целиком (по образцу setArtifactTags).
Future<void> setPlanIncludes(String planId, List<PlanIncludeRef> refs) async {
  await _db.from('run_plan_includes').delete().eq('plan_id', planId);
  if (refs.isNotEmpty) {
    await _db.from('run_plan_includes').insert([
      for (final r in refs)
        {'plan_id': planId, 'include_type': r.type.name, 'include_id': r.id},
    ]);
  }
}

Future<RunPlanFilter> addPlanFilter(String planId, PlanFilter filter) async {
  final row = await _db.from('run_plan_filters').insert({
    'plan_id': planId,
    'filter': filter.toJson(),
  }).select().single();
  return RunPlanFilter.fromJson(row);
}

Future<void> deletePlanFilter(String filterRowId) =>
    _db.from('run_plan_filters').delete().eq('id', filterRowId);

// ---------------------------------------------------------------------------
// Прогоны: списки и экран прогона
// ---------------------------------------------------------------------------

/// project_id модуля — ад-хок запуск из списка артефактов (US-01):
/// `create_test_run` привязывает прогон к проекту, а страница списка знает
/// только moduleId (маршрут /m/:moduleId).
Future<String> fetchModuleProjectId(String moduleId) async {
  final row = await _db
      .from('modules')
      .select('project_id')
      .eq('id', moduleId)
      .single();
  return row['project_id'] as String;
}

Future<List<TestRun>> fetchRuns(String projectId) async {
  final rows = await _db
      .from('test_runs')
      .select('id, client_id, project_id, plan_id, config_id, title, status, '
          'created_by, created_at, updated_at, '
          'plan:run_plans(title), config:configurations(name)')
      .eq('project_id', projectId)
      .order('created_at', ascending: false);
  return rows.map<TestRun>(TestRun.fromJson).toList();
}

/// Экран прогона: элементы-снапшоты + все результаты (актуальный — последний
/// по executed_at, D1) + участники клиента (имена исполнителей/создателя).
class RunDetail {
  const RunDetail({
    required this.run,
    required this.items,
    required this.results,
    required this.members,
  });

  final TestRun run;
  final List<RunItem> items;

  /// Все результаты прогона по run_item_id в порядке фиксации.
  final Map<String, List<RunResult>> results;
  final List<MemberProfile> members;

  /// Актуальный результат элемента (последний по executed_at) или null.
  RunResult? latest(String itemId) {
    final list = results[itemId];
    return list == null || list.isEmpty ? null : list.last;
  }

  /// Число элементов с актуальным результатом — прогресс «X/Y» (US-01).
  int get executedCount =>
      items.where((i) => latest(i.id) != null).length;

  /// Сводный worst-of прогона по актуальным результатам (для бейджа списка).
  ResultStatus? get overallStatus =>
      ResultStatus.worstOf(items.map((i) => latest(i.id)?.status));
}

Future<RunDetail> fetchRunDetail(String runId) async {
  final runRow = await _db
      .from('test_runs')
      .select('id, client_id, project_id, plan_id, config_id, title, status, '
          'created_by, created_at, updated_at, '
          'plan:run_plans(title), config:configurations(name)')
      .eq('id', runId)
      .single();
  final run = TestRun.fromJson(runRow);

  final itemRows = await _db
      .from('run_items')
      .select('id, run_id, artifact_id, title_snapshot, steps_snapshot, '
          'assignee_id, estimated_min, position')
      .eq('run_id', runId)
      .order('position');
  final items = itemRows.map<RunItem>(RunItem.fromJson).toList();

  final results = <String, List<RunResult>>{};
  if (items.isNotEmpty) {
    final resultRows = await _db
        .from('run_results')
        .select('id, run_item_id, status, actual_min, comment, executed_by, '
            'executed_at')
        .inFilter('run_item_id', items.map((i) => i.id).toList())
        .order('executed_at');
    for (final r in resultRows) {
      final res = RunResult.fromJson(r);
      results.putIfAbsent(res.runItemId, () => []).add(res);
    }
  }

  final members = await fetchClientMembers(run.clientId);
  return RunDetail(
    run: run,
    items: items,
    results: results,
    members: members,
  );
}

/// Закрытие прогона (US-01/02): однократный переход running → done; права
/// (manager / создатель ад-хока) и неизменяемость после done проверяет RLS
/// `test_runs_update_close` (00031). Возвращает false, если строка не
/// обновилась — прогон уже закрыт кем-то другим или чужой.
Future<bool> closeTestRun(String runId) async {
  final rows = await _db
      .from('test_runs')
      .update({'status': 'done'})
      .eq('id', runId)
      .select('id');
  return rows.isNotEmpty;
}

/// Фиксация результата в Test Player (US-05): новая строка `run_results` —
/// перезапись до done это повторы (D1). Права проверяет RLS
/// `run_results_insert_tester` (00031): tester, открытый прогон,
/// `executed_by = auth.uid()` (колонка без default — передаём явно).
Future<RunResult> saveRunResult({
  required String clientId,
  required String runItemId,
  required ResultStatus status,
  int? actualMin,
  String? comment,
}) async {
  final row = await _db.from('run_results').insert({
    'client_id': clientId,
    'run_item_id': runItemId,
    'status': status.name,
    if (actualMin != null && actualMin > 0) 'actual_min': actualMin,
    if (comment != null && comment.trim().isNotEmpty)
      'comment': comment.trim(),
    'executed_by': _db.auth.currentUser?.id,
  }).select().single();
  return RunResult.fromJson(row);
}

// ---------------------------------------------------------------------------
// Участники клиента — имена исполнителей, списки для назначения (US-08)
// ---------------------------------------------------------------------------
Future<List<MemberProfile>> fetchClientMembers(String clientId) async {
  final rows = await _db
      .from('client_members')
      .select('user_id, role, profile:profile(id, email, full_name)')
      .eq('client_id', clientId)
      .order('email', referencedTable: 'profile');
  return rows.map<MemberProfile>(MemberProfile.fromJson).toList();
}

// ---------------------------------------------------------------------------
// RPC (миграция 20260101000032, W1-3). Роль/клиент/принадлежность входов
// проверяет БД; тексты ошибок («Фильтр не вернул кейсов» и т.п.) приходят
// из exception'ов функций и показываются пользователю как есть.
// ---------------------------------------------------------------------------

/// Создание прогона с атомарной материализацией (US-01/03): ад-хок-выборка
/// (в порядке отметки) и/или план; возвращает id нового прогона.
Future<String> createTestRun({
  required String projectId,
  String? planId,
  List<String>? artifactIds,
  String? configId,
  String? title,
}) async {
  final id = await _db.rpc('create_test_run', params: {
    'p_project_id': projectId,
    if (planId != null) 'p_plan_id': planId,
    if (artifactIds != null) 'p_artifact_ids': artifactIds,
    if (configId != null) 'p_config_id': configId,
    if (title != null && title.trim().isNotEmpty) 'p_title': title.trim(),
  });
  return id as String;
}

/// Массовая фиксация статуса (US-06): атомарна — чужой/несуществующий элемент
/// откатывает всю пачку. Возвращает число затронутых строк.
Future<int> bulkSetResults({
  required String runId,
  required List<String> itemIds,
  required ResultStatus status,
  String? comment,
  int? actualMin,
}) async {
  final affected = await _db.rpc('bulk_set_results', params: {
    'p_run_id': runId,
    'p_item_ids': itemIds,
    'p_status': status.name,
    if (comment != null && comment.trim().isNotEmpty) 'p_comment': comment.trim(),
    if (actualMin != null) 'p_actual_min': actualMin,
  });
  return (affected as num?)?.toInt() ?? 0;
}

/// Массовое назначение исполнителей (US-08): `assigneeId: null` снимает
/// назначение; уже назначенные не трогаются. Возвращает affected.
Future<int> bulkReassign({
  required String runId,
  required List<String> itemIds,
  String? assigneeId,
}) async {
  final affected = await _db.rpc('bulk_reassign', params: {
    'p_run_id': runId,
    'p_item_ids': itemIds,
    'p_assignee_id': assigneeId,
  });
  return (affected as num?)?.toInt() ?? 0;
}

/// Лёгкая карточка артефакта проекта: диалог выбора кейсов в статичную
/// выборку плана и подписи include'ов в редакторе (W1-5).
class ProjectArtifact {
  const ProjectArtifact({
    required this.id,
    required this.moduleId,
    required this.type,
    required this.title,
  });

  final String id;
  final String moduleId;

  /// 'test_case' | 'checklist'.
  final String type;
  final String title;

  bool get isChecklist => type == 'checklist';
}

/// Все артефакты проекта (по модулям проекта; RLS отсекает чужое).
Future<List<ProjectArtifact>> fetchProjectArtifacts(String projectId) async {
  final moduleRows = await _db
      .from('modules')
      .select('id')
      .eq('project_id', projectId);
  final moduleIds = [for (final r in moduleRows) r['id'] as String];
  if (moduleIds.isEmpty) return const [];
  final rows = await _db
      .from('artifacts')
      .select('id, module_id, type, title')
      .inFilter('module_id', moduleIds)
      .order('title');
  return [
    for (final r in rows)
      ProjectArtifact(
        id: r['id'] as String,
        moduleId: r['module_id'] as String,
        type: r['type'] as String,
        title: r['title'] as String,
      ),
  ];
}

/// Строка предпросмотра `preview_run_selection` (W1-5: конструктор планов).
class PreviewEntry {
  const PreviewEntry({
    required this.artifactId,
    required this.title,
    required this.type,
  });

  final String artifactId;
  final String title;
  final String type; // 'test_case' | 'checklist'

  bool get isChecklist => type == 'checklist';
}

/// Dry-run выборки: ад-хок-список и/или фильтр и/или план целиком (`p_plan` —
/// includes ∪ фильтры через общее ядро `plan_selection`, миграция 00033 —
/// предпросмотр совпадает с материализацией прогона). Под RLS вызывающего.
Future<List<PreviewEntry>> previewRunSelection({
  required String projectId,
  PlanFilter? filter,
  List<String>? artifactIds,
  String? planId,
}) async {
  final rows = await _db.rpc('preview_run_selection', params: {
    'p_project': projectId,
    if (filter != null && !filter.isEmpty) 'p_filter': filter.toJson(),
    if (artifactIds != null) 'p_artifact_ids': artifactIds,
    if (planId != null) 'p_plan': planId,
  }) as List;
  return [
    for (final r in rows)
      PreviewEntry(
        artifactId: r['artifact_id'] as String,
        title: r['title'] as String,
        type: r['type'] as String,
      ),
  ];
}

/// Сводный worst-of статуса кейса в плане по всем прогонам плана (US-02):
/// fail > blocked > skip > pass; null — результатов нет.
Future<ResultStatus?> planArtifactStatus({
  required String planId,
  required String artifactId,
}) async {
  final status = await _db.rpc('plan_artifact_status', params: {
    'p_plan': planId,
    'p_artifact': artifactId,
  });
  return status == null ? null : ResultStatus.fromDb(status as String);
}

// ---------------------------------------------------------------------------
// Riverpod-провайдеры (по образцу projectsProvider/tagsProvider).
// autoDispose + family: данные живут, пока открыт экран; после мутаций
// вызывающий код делает ref.invalidate(...) — свежие снапшоты на заход.
// ---------------------------------------------------------------------------

final configurationsProvider = FutureProvider.autoDispose
    .family<List<Configuration>, String>(
  (ref, clientId) => fetchConfigurations(clientId),
);

final milestonesProvider =
    FutureProvider.autoDispose.family<List<Milestone>, String>(
  (ref, projectId) => fetchMilestones(projectId),
);

final runPlansProvider =
    FutureProvider.autoDispose.family<List<RunPlan>, String>(
  (ref, projectId) => fetchRunPlans(projectId),
);

final planDetailProvider =
    FutureProvider.autoDispose.family<PlanDetail, String>(
  (ref, planId) => fetchPlanDetail(planId),
);

final runsProvider = FutureProvider.autoDispose.family<List<TestRun>, String>(
  (ref, projectId) => fetchRuns(projectId),
);

final runDetailProvider =
    FutureProvider.autoDispose.family<RunDetail, String>(
  (ref, runId) => fetchRunDetail(runId),
);

final projectArtifactsProvider = FutureProvider.autoDispose
    .family<List<ProjectArtifact>, String>(
  (ref, projectId) => fetchProjectArtifacts(projectId),
);

/// Тик обновления предпросмотра плана: редактор инкрементирует после каждой
/// правки (includes/фильтры) — провайдер ниже перечитывает выборку.
final planPreviewTickProvider =
    StateProvider.autoDispose.family<int, String>((ref, _) => 0);

/// Предпросмотр выборки плана (preview_run_selection с `p_plan`): то же
/// ядро `plan_selection`, что материализует `create_test_run`.
final planPreviewProvider = FutureProvider.autoDispose
    .family<List<PreviewEntry>, ({String projectId, String planId})>(
  (ref, args) {
    ref.watch(planPreviewTickProvider(args.planId));
    return previewRunSelection(projectId: args.projectId, planId: args.planId);
  },
);



