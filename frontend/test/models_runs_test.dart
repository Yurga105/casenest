import 'package:casenest/features/artifacts/models.dart'
    show ArtifactStatus, Priority;
import 'package:casenest/features/runs/models_runs.dart';
import 'package:flutter_test/flutter_test.dart';

/// Round-trip модели волны W1 (DoD W1-4): fromJson разбирает строки БД
/// дословно, toJson даёт формат RPC resolve_run_filters 1:1. Снапшоты и
/// фильтры — реальные значения, которые пишет миграция 20260101000032.

const _t = '2026-10-22T12:00:00+03:00';

void main() {
  group('PlanFilter — типизированная обёртка JSONB', () {
    test('полный фильтр round-trip: toJson → fromJson → тот же фильтр', () {
      const filter = PlanFilter(
        tagIds: ['11111111-1111-1111-1111-111111111111'],
        tagNames: ['smoke', 'regress'],
        priorities: [Priority.critical, Priority.high],
        statuses: [ArtifactStatus.active],
        moduleIds: ['22222222-2222-2222-2222-222222222222'],
        updatedWithinDays: 30,
      );
      final round = PlanFilter.fromJson(filter.toJson());
      expect(round, equals(filter));
      expect(round.hashCode, filter.hashCode);
    });

    test('ключи toJson совпадают с форматом RPC resolve_run_filters', () {
      final json = const PlanFilter(
        tagIds: ['t1'],
        priorities: [Priority.medium],
        statuses: [ArtifactStatus.draft],
        updatedWithinDays: 7,
      ).toJson();
      expect(json.keys.toSet(),
          {'tag_ids', 'priority', 'status', 'updated_within_days'});
      expect(json['priority'], ['medium']);
      expect(json['status'], ['draft']);
    });

    test('пустой фильтр сериализуется в {} (все ключи опциональны)', () {
      const empty = PlanFilter();
      expect(empty.isEmpty, isTrue);
      expect(empty.toJson(), isEmpty);
      expect(PlanFilter.fromJson(const {}), equals(empty));
    });

    test('priority/status строкой (как допускает RPC) разворачивается в список',
        () {
      final filter = PlanFilter.fromJson(
          const {'priority': 'critical', 'status': 'active'});
      expect(filter.priorities, [Priority.critical]);
      expect(filter.statuses, [ArtifactStatus.active]);
    });

    test('copyWith меняет только заданное; избыточные ключи JSON игнорируются',
        () {
      const base = PlanFilter(tagNames: ['smoke'], updatedWithinDays: 3);
      final changed = base.copyWith(updatedWithinDays: 10);
      expect(changed.tagNames, ['smoke']);
      expect(changed.updatedWithinDays, 10);

      final withUnknown = PlanFilter.fromJson(const {
        'tag_names': ['smoke'],
        'no_such_key': 1,
      });
      expect(withUnknown, equals(const PlanFilter(tagNames: ['smoke'])));
    });
  });

  group('Снапшот шагов (единый jsonb-формат, микрорешение 4)', () {
    test('шаг кейса {kind: step}', () {
      final step = SnapshotStep.fromJson(const {
        'kind': 'step',
        'position': 1,
        'action': 'Открыть страницу входа',
        'expected_result': 'Форма видна',
      });
      expect(step.kind, SnapshotKind.step);
      expect(step.isCheck, isFalse);
      expect(step.text, 'Открыть страницу входа');
      expect(step.expectedResult, 'Форма видна');
    });

    test('пункт чек-листа {kind: check}', () {
      final check = SnapshotStep.fromJson(const {
        'kind': 'check',
        'position': 2,
        'content': 'Кнопка «Войти» активна',
      });
      expect(check.isCheck, isTrue);
      expect(check.text, 'Кнопка «Войти» активна');
    });
  });

  group('RunItem — снапшотная строка прогона', () {
    test('разбирает steps_snapshot, который пишет RPC create_test_run', () {
      final item = RunItem.fromJson(const {
        'id': 'ri1',
        'run_id': 'run1',
        'artifact_id': 'a1',
        'title_snapshot': 'Вход по email',
        'steps_snapshot': [
          {
            'kind': 'step',
            'position': 1,
            'action': 'Ввести email',
            'expected_result': null,
          },
          {'kind': 'check', 'position': 2, 'content': 'Пароль скрыт'},
        ],
        'assignee_id': 'u1',
        'estimated_min': 15,
        'position': 0,
      });
      expect(item.titleSnapshot, 'Вход по email');
      expect(item.steps, hasLength(2));
      expect(item.steps.first.kind, SnapshotKind.step);
      expect(item.steps.last.isCheck, isTrue);
      expect(item.estimatedMin, 15);
    });

    test('артефакт удалён после done — artifact_id null, снапшот цел', () {
      final item = RunItem.fromJson(const {
        'id': 'ri2',
        'run_id': 'run1',
        'artifact_id': null,
        'title_snapshot': 'Старый кейс',
        'steps_snapshot': [],
        'position': 1,
      });
      expect(item.artifactId, isNull);
      expect(item.steps, isEmpty);
    });
  });

  group('TestRun / RunPlan / PlanInclude / RunResult / Milestone', () {
    test('TestRun.fromJson разбирает embed плана и конфигурации', () {
      final run = TestRun.fromJson(const {
        'id': 'r1',
        'client_id': 'c1',
        'project_id': 'p1',
        'plan_id': 'pl1',
        'config_id': 'cf1',
        'title': 'Смоук',
        'status': 'running',
        'created_by': 'u1',
        'created_at': _t,
        'updated_at': _t,
        'plan': {'title': 'План приёмки'},
        'config': {'name': 'Chrome 120 / Win 11'},
      });
      expect(run.isAdHoc, isFalse);
      expect(run.status.isOpen, isTrue);
      expect(run.planTitle, 'План приёмки');
      expect(run.configName, 'Chrome 120 / Win 11');

      final adHoc = TestRun.fromJson(const {
        'id': 'r2',
        'client_id': 'c1',
        'project_id': 'p1',
        'title': 'Ад-хок',
        'status': 'done',
        'plan': null,
        'config': null,
      });
      expect(adHoc.isAdHoc, isTrue);
      expect(adHoc.status.isDone, isTrue);
      expect(adHoc.planTitle, isNull);
    });

    test('RunPlan + PlanInclude + RunPlanFilter разбираются из строк БД', () {
      final plan = RunPlan.fromJson(const {
        'id': 'pl1',
        'client_id': 'c1',
        'project_id': 'p1',
        'title': 'План приёмки',
        'milestone_id': 'm1',
        'status': 'active',
        'created_by': 'u1',
        'created_at': _t,
        'updated_at': _t,
      });
      expect(plan.status, RunPlanStatus.active);
      expect(plan.milestoneId, 'm1');

      final include = PlanInclude.fromJson(const {
        'id': 'inc1',
        'plan_id': 'pl1',
        'include_type': 'module',
        'include_id': 'mod1',
      });
      expect(include.type, PlanIncludeType.module);

      final filterRow = RunPlanFilter.fromJson(const {
        'id': 'f1',
        'plan_id': 'pl1',
        'filter': {
          'tag_names': ['smoke'],
          'priority': 'high',
        },
      });
      expect(filterRow.filter.tagNames, ['smoke']);
      expect(filterRow.filter.priorities, [Priority.high]);
    });

    test('RunResult.fromJson — фиксация с actual_min и комментарием', () {
      final result = RunResult.fromJson(const {
        'id': 'res1',
        'run_item_id': 'ri1',
        'status': 'fail',
        'actual_min': 25,
        'comment': 'Кнопка не активна',
        'executed_by': 'u2',
        'executed_at': _t,
      });
      expect(result.status, ResultStatus.fail);
      expect(result.actualMin, 25);
      expect(result.executedAt, isNotNull);
    });

    test('Milestone: date round-trip — fromJson → dateOnly → та же дата', () {
      final milestone = Milestone.fromJson(const {
        'id': 'm1',
        'client_id': 'c1',
        'project_id': 'p1',
        'title': 'Релиз 1.2',
        'due_date': '2026-10-30',
        'created_at': _t,
        'updated_at': _t,
      });
      expect(dateOnly(milestone.dueDate), '2026-10-30');
      expect(milestone.isOverdue, isFalse); // due_date в будущем от 2026-10-22
    });

    test('Configuration.fromJson', () {
      final config = Configuration.fromJson(const {
        'id': 'cf1',
        'client_id': 'c1',
        'name': 'Chrome 120 / Win 11',
        'created_at': _t,
        'updated_at': _t,
      });
      expect(config.name, 'Chrome 120 / Win 11');
    });
  });

  group('worst-of (ADR-0006 D2: fail > blocked > skip > pass)', () {
    test('fail доминирует над всеми остальными', () {
      expect(
        ResultStatus.worstOf([
          ResultStatus.pass,
          ResultStatus.skip,
          ResultStatus.blocked,
          ResultStatus.fail,
        ]),
        ResultStatus.fail,
      );
    });

    test('blocked > skip > pass; null-элементы игнорируются', () {
      expect(ResultStatus.worstOf([ResultStatus.skip, ResultStatus.blocked]),
          ResultStatus.blocked);
      expect(ResultStatus.worstOf([ResultStatus.pass, ResultStatus.skip]),
          ResultStatus.skip);
      expect(ResultStatus.worstOf([null, ResultStatus.pass]),
          ResultStatus.pass);
    });

    test('пустой набор — null (результатов нет)', () {
      expect(ResultStatus.worstOf(const []), isNull);
      expect(ResultStatus.worstOf([null, null]), isNull);
    });
  });

}
