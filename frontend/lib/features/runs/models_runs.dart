/// Доменные модели контура прогонов (волна W1). Рукописные immutable-классы
/// вместо freezed (ADR-0002): значения enum совпадают со значениями в БД
/// (snake_case → camelCase в fromJson/toJson).
///
/// Колонки и формат снапшотов — миграции 20260101000030…00032; ключи
/// JSONB-фильтра [PlanFilter] — 1:1 с RPC `resolve_run_filters`.
library;

import '../artifacts/models.dart'
    show ArtifactStatus, MemberRole, Priority, Profile;

DateTime? _date(Object? v) =>
    v == null ? null : DateTime.tryParse(v as String);

/// Колонки типа `date` (milestones.due_date) — 'yyyy-MM-dd' без времени.
String dateOnly(DateTime v) => v.toIso8601String().substring(0, 10);

// ---------------------------------------------------------------------------
// Enum'ы волны W1
// ---------------------------------------------------------------------------

enum RunPlanStatus {
  draft,
  active,
  archived;

  String get label => switch (this) {
        RunPlanStatus.draft => 'Черновик',
        RunPlanStatus.active => 'Активен',
        RunPlanStatus.archived => 'В архиве',
      };

  static RunPlanStatus fromDb(String v) => RunPlanStatus.values.byName(v);
}

enum RunStatus {
  draft,
  running,
  done;

  String get label => switch (this) {
        RunStatus.draft => 'Черновик',
        RunStatus.running => 'Идёт',
        RunStatus.done => 'Завершён',
      };

  /// Создаётся сразу `running` (микрорешение 5 w1-plan); `draft` зарезервирован,
  /// но для симметрии считается открытым.
  bool get isOpen => this != RunStatus.done;
  bool get isDone => this == RunStatus.done;

  static RunStatus fromDb(String v) => RunStatus.values.byName(v);
}

enum ResultStatus {
  pass,
  fail,
  blocked,
  skip;

  String get label => switch (this) {
        ResultStatus.pass => 'Пройден',
        ResultStatus.fail => 'Провален',
        ResultStatus.blocked => 'Заблокирован',
        ResultStatus.skip => 'Пропущен',
      };

  /// Порядок серьёзности worst-of (ADR-0006 D2): fail > blocked > skip > pass.
  int get severity => switch (this) {
        ResultStatus.fail => 3,
        ResultStatus.blocked => 2,
        ResultStatus.skip => 1,
        ResultStatus.pass => 0,
      };

  /// Worst-of набора статусов (микрорешение 3 w1-plan: по шагам кейса
  /// считается на клиенте; по конфигурациям для сводки плана — SQL, W1-3).
  static ResultStatus? worstOf(Iterable<ResultStatus?> statuses) {
    ResultStatus? worst;
    for (final s in statuses) {
      if (s != null && (worst == null || s.severity > worst.severity)) {
        worst = s;
      }
    }
    return worst;
  }

  static ResultStatus fromDb(String v) => ResultStatus.values.byName(v);
}

/// Кто может закрыть прогон (`status → done`) — ADR-0006 D6: manager — любой
/// прогон клиента; tester — только созданный им **ад-хок** прогон (иначе
/// «прогон для себя» вечно висит running); admin/viewer — никогда.
/// UI лишь прячет кнопку; финальную проверку делает RLS
/// `test_runs_update_close` (миграция 00031).
bool canCloseRun({
  required MemberRole role,
  required bool isAdHoc,
  required bool isCreator,
}) =>
    role == MemberRole.manager ||
    (role == MemberRole.tester && isAdHoc && isCreator);

/// Массовые статусы (US-06) — tester открытого прогона (ADR-0006 D6).
/// UI прячет панель; финальную проверку роли/клиента/принадлежности
/// элементов делает RPC `bulk_set_results` (миграция 00032) — атомарно.
bool canBulkSetResults(MemberRole role, {required bool runOpen}) =>
    role == MemberRole.tester && runOpen;

/// Массовое назначение исполнителей (US-06/US-08) — manager открытого
/// прогона (D6). Проверку делает RPC `bulk_reassign` (миграция 00032).
bool canBulkReassign(MemberRole role, {required bool runOpen}) =>
    role == MemberRole.manager && runOpen;

/// Кандидаты в исполнители для bulk-назначения: только tester/manager
/// клиента — RPC `bulk_reassign` отклоняет остальных (миграция 00032).
List<MemberProfile> assignableMembers(List<MemberProfile> members) => [
      for (final m in members)
        if (m.role == MemberRole.tester || m.role == MemberRole.manager) m,
    ];

enum PlanIncludeType {
  module,
  artifact,
  tag;

  String get label => switch (this) {
        PlanIncludeType.module => 'Модуль (с поддеревом)',
        PlanIncludeType.artifact => 'Кейс / чек-лист',
        PlanIncludeType.tag => 'Тег',
      };

  static PlanIncludeType fromDb(String v) => PlanIncludeType.values.byName(v);
}

// ---------------------------------------------------------------------------
// JSONB-фильтр плана — типизированная обёртка формата RPC resolve_run_filters
// (W1-3): {"tag_ids": [uuid...], "tag_names": ["smoke"...],
//          "priority": "critical" | ["critical","high"],
//          "status": "active" | ["active","draft"],
//          "module_ids": [uuid...], "updated_within_days": 30}
// Все ключи опциональны, внутри фильтра — AND, между строками — UNION.
// ---------------------------------------------------------------------------

class PlanFilter {
  const PlanFilter({
    this.tagIds = const [],
    this.tagNames = const [],
    this.priorities = const [],
    this.statuses = const [],
    this.moduleIds = const [],
    this.updatedWithinDays,
  });

  final List<String> tagIds;
  final List<String> tagNames;
  final List<Priority> priorities;
  final List<ArtifactStatus> statuses;
  final List<String> moduleIds;
  final int? updatedWithinDays;

  bool get isEmpty =>
      tagIds.isEmpty &&
      tagNames.isEmpty &&
      priorities.isEmpty &&
      statuses.isEmpty &&
      moduleIds.isEmpty &&
      updatedWithinDays == null;

  PlanFilter copyWith({
    List<String>? tagIds,
    List<String>? tagNames,
    List<Priority>? priorities,
    List<ArtifactStatus>? statuses,
    List<String>? moduleIds,
    int? updatedWithinDays,
  }) =>
      PlanFilter(
        tagIds: tagIds ?? this.tagIds,
        tagNames: tagNames ?? this.tagNames,
        priorities: priorities ?? this.priorities,
        statuses: statuses ?? this.statuses,
        moduleIds: moduleIds ?? this.moduleIds,
        updatedWithinDays: updatedWithinDays ?? this.updatedWithinDays,
      );

  /// Из JSONB-строки `run_plan_filters.filter`. `priority`/`status` допускают
  /// и строку, и массив (как и RPC); неизвестные ключи RPC отвергает — здесь
  /// они молча игнорируются (обёртку строит наш же конструктор W1-5).
  factory PlanFilter.fromJson(Map<String, dynamic> j) {
    List<String> strings(String key) => [
          if (j[key] is List)
            for (final v in j[key] as List) v as String,
        ];
        return PlanFilter(
          tagIds: strings('tag_ids'),
          tagNames: strings('tag_names'),
          moduleIds: strings('module_ids'),
          priorities: switch (j['priority']) {
            String v => [Priority.fromDb(v)],
            List v => [for (final p in v) Priority.fromDb(p as String)],
            _ => const [],
          },
          statuses: switch (j['status']) {
            String v => [ArtifactStatus.fromDb(v)],
            List v => [for (final s in v) ArtifactStatus.fromDb(s as String)],
            _ => const [],
          },
          updatedWithinDays: j['updated_within_days'] as int?,
        );
  }

  /// Для записи в `run_plan_filters.filter` и RPC `preview_run_selection`.
  /// Пустые ключи опускаются; `priority`/`status` всегда массивами — RPC
  /// принимает оба варианта, массив однозначен.
  Map<String, dynamic> toJson() => {
        if (tagIds.isNotEmpty) 'tag_ids': tagIds,
        if (tagNames.isNotEmpty) 'tag_names': tagNames,
        if (priorities.isNotEmpty)
          'priority': [for (final p in priorities) p.name],
        if (statuses.isNotEmpty)
          'status': [for (final s in statuses) s.name],
        if (moduleIds.isNotEmpty) 'module_ids': moduleIds,
        if (updatedWithinDays != null) 'updated_within_days': updatedWithinDays,
      };

  @override
  bool operator ==(Object other) =>
      other is PlanFilter &&
        _same(tagIds, other.tagIds) &&
        _same(tagNames, other.tagNames) &&
        _same(priorities, other.priorities) &&
        _same(statuses, other.statuses) &&
        _same(moduleIds, other.moduleIds) &&
        updatedWithinDays == other.updatedWithinDays;

  @override
  int get hashCode => Object.hash(
        Object.hashAll(tagIds),
        Object.hashAll(tagNames),
        Object.hashAll(priorities),
        Object.hashAll(statuses),
        Object.hashAll(moduleIds),
        updatedWithinDays,
      );
}

bool _same(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// Снапшот шага run_items.steps_snapshot — единый формат (микрорешение 4):
// шаги кейса {kind:'step', position, action, expected_result} и пункты
// чек-листа {kind:'check', position, content} живут в одном jsonb.
// ---------------------------------------------------------------------------

enum SnapshotKind {
  step,
  check;

  String get db => this == SnapshotKind.step ? 'step' : 'check';

  static SnapshotKind fromDb(String v) =>
      v == 'check' ? SnapshotKind.check : SnapshotKind.step;
}

class SnapshotStep {
  const SnapshotStep({
    required this.kind,
    required this.position,
    this.action,
    this.expectedResult,
    this.content,
  });

  final SnapshotKind kind;
  final int position;
  final String? action;
  final String? expectedResult;
  final String? content;

  bool get isCheck => kind == SnapshotKind.check;

  /// Шаг или пункт как одна строка — удобно для списков и Player.
  String get text => isCheck ? (content ?? '') : (action ?? '');

  factory SnapshotStep.fromJson(Map<String, dynamic> j) => SnapshotStep(
        kind: SnapshotKind.fromDb(j['kind'] as String? ?? 'step'),
        position: (j['position'] as int?) ?? 0,
        action: j['action'] as String?,
        expectedResult: j['expected_result'] as String?,
        content: j['content'] as String?,
      );
}

// ---------------------------------------------------------------------------
// Сущности таблиц волны W1 (миграция 20260101000030)
// ---------------------------------------------------------------------------

class RunPlan {
  const RunPlan({
    required this.id,
    required this.clientId,
    required this.projectId,
    required this.title,
    this.milestoneId,
    this.status = RunPlanStatus.active,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String clientId;
  final String projectId;
  final String title;
  final String? milestoneId;
  final RunPlanStatus status;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory RunPlan.fromJson(Map<String, dynamic> j) => RunPlan(
        id: j['id'] as String,
        clientId: j['client_id'] as String,
        projectId: j['project_id'] as String,
        title: j['title'] as String,
        milestoneId: j['milestone_id'] as String?,
        status: RunPlanStatus.fromDb((j['status'] as String?) ?? 'active'),
        createdBy: j['created_by'] as String?,
        createdAt: _date(j['created_at']),
        updatedAt: _date(j['updated_at']),
      );
}

/// Строка статичной выборки плана (модуль/артефакт/тег, полиморфная ссылка).
class PlanInclude {
  const PlanInclude({
    required this.id,
    required this.planId,
    required this.type,
    required this.refId,
  });

  final String id;
  final String planId;
  final PlanIncludeType type;
  final String refId;

  factory PlanInclude.fromJson(Map<String, dynamic> j) => PlanInclude(
        id: j['id'] as String,
        planId: j['plan_id'] as String,
        type: PlanIncludeType.fromDb(j['include_type'] as String),
        refId: j['include_id'] as String,
      );
}

/// Строка `run_plan_filters`: id строки + типизированный фильтр.
class RunPlanFilter {
  const RunPlanFilter({
    required this.id,
    required this.planId,
    required this.filter,
  });

  final String id;
  final String planId;
  final PlanFilter filter;

  factory RunPlanFilter.fromJson(Map<String, dynamic> j) => RunPlanFilter(
        id: j['id'] as String,
        planId: j['plan_id'] as String,
        filter: PlanFilter.fromJson(
          Map<String, dynamic>.from((j['filter'] as Map?) ?? const {}),
        ),
      );
}

class Configuration {
  const Configuration({
    required this.id,
    required this.clientId,
    required this.name,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String clientId;
  final String name;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory Configuration.fromJson(Map<String, dynamic> j) => Configuration(
        id: j['id'] as String,
        clientId: j['client_id'] as String,
        name: j['name'] as String,
        createdAt: _date(j['created_at']),
        updatedAt: _date(j['updated_at']),
      );
}

class TestRun {
  const TestRun({
    required this.id,
    required this.clientId,
    required this.projectId,
    required this.title,
    this.planId,
    this.configId,
    this.status = RunStatus.running,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.planTitle,
    this.configName,
  });

  final String id;
  final String clientId;
  final String projectId;

  /// null — ад-хок прогон (US-01).
  final String? planId;
  final String? configId;
  final String title;
  final RunStatus status;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Embed `plan:run_plans(title)` — заголовок плана мог измениться/удалиться,
  /// история живёт на снапшотах самого прогона.
  final String? planTitle;

  /// Embed `config:configurations(name)`.
  final String? configName;

  /// null → ад-хок прогон без плана.
  bool get isAdHoc => planId == null;

  factory TestRun.fromJson(Map<String, dynamic> j) => TestRun(
        id: j['id'] as String,
        clientId: j['client_id'] as String,
        projectId: j['project_id'] as String,
        planId: j['plan_id'] as String?,
        configId: j['config_id'] as String?,
        title: j['title'] as String,
        status: RunStatus.fromDb((j['status'] as String?) ?? 'running'),
        createdBy: j['created_by'] as String?,
        createdAt: _date(j['created_at']),
        updatedAt: _date(j['updated_at']),
        planTitle: (j['plan'] as Map<String, dynamic>?)?['title'] as String?,
        configName: (j['config'] as Map<String, dynamic>?)?['name'] as String?,
      );
}

/// Снапшотная строка прогона. Правка/удаление кейса после старта не меняет
/// снапшот (US-04); после done артефакт можно удалить — `artifactId → null`.
class RunItem {
  const RunItem({
    required this.id,
    required this.runId,
    required this.titleSnapshot,
    this.artifactId,
    this.steps = const [],
    this.assigneeId,
    this.estimatedMin,
    this.position = 0,
  });

  final String id;
  final String runId;
  final String? artifactId;
  final String titleSnapshot;
  final List<SnapshotStep> steps;
  final String? assigneeId;
  final int? estimatedMin;
  final int position;

  factory RunItem.fromJson(Map<String, dynamic> j) => RunItem(
        id: j['id'] as String,
        runId: j['run_id'] as String,
        artifactId: j['artifact_id'] as String?,
        titleSnapshot: j['title_snapshot'] as String,
        steps: [
          if (j['steps_snapshot'] is List)
            for (final s in j['steps_snapshot'] as List)
              SnapshotStep.fromJson(s as Map<String, dynamic>),
        ],
        assigneeId: j['assignee_id'] as String?,
        estimatedMin: j['estimated_min'] as int?,
        position: (j['position'] as int?) ?? 0,
      );
}

/// Результат по элементу прогона. Актуальный = последний по `executed_at`
/// (перепроверки до done — новые строки, ADR-0006 D1).
class RunResult {
  const RunResult({
    required this.id,
    required this.runItemId,
    required this.status,
    this.actualMin,
    this.comment,
    this.executedBy,
    this.executedAt,
  });

  final String id;
  final String runItemId;
  final ResultStatus status;
  final int? actualMin;
  final String? comment;
  final String? executedBy;
  final DateTime? executedAt;

  factory RunResult.fromJson(Map<String, dynamic> j) => RunResult(
        id: j['id'] as String,
        runItemId: j['run_item_id'] as String,
        status: ResultStatus.fromDb(j['status'] as String),
        actualMin: j['actual_min'] as int?,
        comment: j['comment'] as String?,
        executedBy: j['executed_by'] as String?,
        executedAt: _date(j['executed_at']),
      );
}

class Milestone {
  const Milestone({
    required this.id,
    required this.clientId,
    required this.projectId,
    required this.title,
    required this.dueDate,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String clientId;
  final String projectId;
  final String title;

  /// Колонка `date` — парсим/пишем без времени ([dateOnly]).
  final DateTime dueDate;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isOverdue {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return dueDate.isBefore(today);
  }

  factory Milestone.fromJson(Map<String, dynamic> j) => Milestone(
        id: j['id'] as String,
        clientId: j['client_id'] as String,
        projectId: j['project_id'] as String,
        title: j['title'] as String,
        dueDate: DateTime.parse(j['due_date'] as String),
        createdAt: _date(j['created_at']),
        updatedAt: _date(j['updated_at']),
      );
}

/// Участник клиента с профилем — исполнители/создатели прогонов это uuid на
/// auth.users, прямой PostgREST-embed недоступен; имена берём через
/// `client_members → profile(...)` (computed relationship, миграция 00005).
class MemberProfile {
  const MemberProfile({
    required this.userId,
    required this.role,
    required this.profile,
  });

  final String userId;
  final MemberRole role;
  final Profile profile;

  factory MemberProfile.fromJson(Map<String, dynamic> j) => MemberProfile(
        userId: j['user_id'] as String,
        role: MemberRole.fromDb(j['role'] as String),
        profile: Profile.fromJson(
          j['profile'] as Map<String, dynamic>? ?? const {'id': '', 'email': ''},
        ),
      );
}



