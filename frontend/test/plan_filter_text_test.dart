import 'package:casenest/features/artifacts/models.dart'
    show ArtifactStatus, Priority;
import 'package:casenest/features/runs/models_runs.dart';
import 'package:casenest/features/runs/plan_filter_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// Подписи планов для UI W1-5: описание JSONB-фильтра и строк статичной
/// выборки — чистые функции, имя подставляется по словарям клиента/проекта,
/// неизвестный id деградирует в обрезанный uuid.

void main() {
  group('describePlanFilter', () {
    test('пустой фильтр — «любые кейсы проекта»', () {
      expect(describePlanFilter(const PlanFilter()), 'любые кейсы проекта');
    });

    test('имена тегов из фильтра', () {
      const f = PlanFilter(tagNames: ['smoke', 'regression']);
      expect(describePlanFilter(f), 'теги: smoke, regression');
    });

    test('id тегов резолвятся по словарю, неизвестный — обрезанный uuid', () {
      const f = PlanFilter(tagIds: ['11111111-2222-3333-4444-555555555555']);
      expect(
        describePlanFilter(f, tagNames: {
          '11111111-2222-3333-4444-555555555555': 'smoke',
        }),
        'теги: smoke',
      );
      expect(describePlanFilter(f), 'теги: #11111111');
    });

    test('приоритеты и статусы — метки enum', () {
      const f = PlanFilter(
        priorities: [Priority.critical, Priority.high],
        statuses: [ArtifactStatus.active],
      );
      expect(
        describePlanFilter(f),
        'приоритет: Критический, Высокий · статус: Активный',
      );
    });

    test('модули и «обновлён за N дней»', () {
      const f = PlanFilter(moduleIds: ['m1'], updatedWithinDays: 30);
      expect(
        describePlanFilter(f, moduleNames: {'m1': 'Каталог'}),
        'модули: Каталог · обновлён за 30 дн.',
      );
    });

    test('все условия вместе, разделитель « · »', () {
      const f = PlanFilter(
        tagIds: ['t1'],
        priorities: [Priority.low],
        moduleIds: ['m2'],
        updatedWithinDays: 7,
      );
      expect(
        describePlanFilter(
          f,
          tagNames: {'t1': 'smoke'},
          moduleNames: {'m2': 'Поиск'},
        ),
        'теги: smoke · приоритет: Низкий · модули: Поиск · обновлён за 7 дн.',
      );
    });
  });

  group('describePlanInclude', () {
    test('модуль — имя и «с поддеревом»; неизвестный id — обрезанный uuid', () {
      expect(
        describePlanInclude(
          PlanIncludeType.module,
          'm1',
          moduleNames: {'m1': 'Каталог'},
        ),
        'Модуль: Каталог (с поддеревом)',
      );
      expect(
        describePlanInclude(PlanIncludeType.module, '9999aaaa-bbbb-cccc-dddd-eeeeffff0000'),
        'Модуль: 9999aaaa (с поддеревом)',
      );
    });

    test('артефакт — заголовок или фолбэк', () {
      expect(
        describePlanInclude(
          PlanIncludeType.artifact,
          'a1',
          artifactTitles: {'a1': 'Поиск футболки'},
        ),
        'Кейс: Поиск футболки',
      );
      expect(
        describePlanInclude(PlanIncludeType.artifact, 'a1'),
        'Кейс: артефакт a1',
      );
    });

    test('тег — имя или фолбэк', () {
      expect(
        describePlanInclude(
          PlanIncludeType.tag,
          't1',
          tagNames: {'t1': 'smoke'},
        ),
        'Тег: smoke',
      );
      expect(describePlanInclude(PlanIncludeType.tag, 't1'), 'Тег: t1');
    });
  });
}
