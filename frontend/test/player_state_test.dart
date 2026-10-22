import 'package:casenest/features/runs/models_runs.dart';
import 'package:casenest/features/runs/player_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Состояние Test Player (W1-7, US-05): чистая логика без Flutter/Supabase.
/// UI-часть (хоткеи, диалог фиксации, авто-переход) покрывается e2e-чеклистом.
void main() {
  RunItem item(
    String id,
    int steps, {
    bool checklist = false,
  }) =>
      RunItem(
        id: id,
        runId: 'run-1',
        artifactId: 'a-$id',
        titleSnapshot: 'Кейс $id',
        steps: [
          for (var i = 0; i < steps; i++)
            SnapshotStep(
              kind: checklist ? SnapshotKind.check : SnapshotKind.step,
              position: i,
              action: checklist ? null : 'Шаг ${i + 1}',
              content: checklist ? 'Пункт ${i + 1}' : null,
            ),
        ],
        position: 0,
      );

  group('resume (US-05 «прерывание сессии»)', () {
    test('открывается на первом элементе без результата', () {
      final items = [item('a', 2), item('b', 2), item('c', 2)];
      final s = PlayerSession(items: items, latestByItem: {
        'a': const RunResult(
            id: 'r1', runItemId: 'a', status: ResultStatus.pass),
        'b': null,
        'c': null,
      });
      expect(s.index, 1); // a пройден — продолжаю с b
    });

    test('все пройдены — последний элемент', () {
      final items = [item('a', 1), item('b', 1)];
      final s = PlayerSession(items: items, latestByItem: {
        'a': const RunResult(
            id: 'r1', runItemId: 'a', status: ResultStatus.fail),
        'b': const RunResult(
            id: 'r2', runItemId: 'b', status: ResultStatus.skip),
      });
      expect(s.index, 1);
    });

    test('startItemId (тап по строке таблицы) важнее resume', () {
      final items = [item('a', 1), item('b', 1), item('c', 1)];
      final s = PlayerSession(
        items: items,
        latestByItem: {'a': null, 'b': null, 'c': null},
        startItemId: 'c',
      );
      expect(s.index, 2);
    });

    test('неизвестный startItemId игнорируется — обычный resume', () {
      final items = [item('a', 1), item('b', 1)];
      final s = PlayerSession(
        items: items,
        latestByItem: {'a': null, 'b': null},
        startItemId: 'nope',
      );
      expect(s.index, 0);
    });
  });

  group('отметки шагов и worst-of (D2)', () {
    test('markCurrentStep отмечает по порядку и двигает курсор', () {
      final s = PlayerSession(
          items: [item('a', 3)], latestByItem: {'a': null});
      expect(s.markCurrentStep(ResultStatus.pass), isTrue);
      expect(s.markCurrentStep(ResultStatus.pass), isTrue);
      expect(s.markCurrentStep(ResultStatus.fail), isTrue);
      expect(s.autoStatus('a'), ResultStatus.fail); // worst-of
      expect(s.cursor('a'), 3); // все отмечены
    });

    test('все шаги отмечены — markCurrentStep = false (пора фиксировать)',
        () {
      final s = PlayerSession(items: [item('a', 1)], latestByItem: {'a': null});
      expect(s.markCurrentStep(ResultStatus.blocked), isTrue);
      expect(s.markCurrentStep(ResultStatus.pass), isFalse);
    });

    test('кейс без шагов — фиксируется сразу', () {
      final s = PlayerSession(items: [item('a', 0)], latestByItem: {'a': null});
      expect(s.markCurrentStep(ResultStatus.pass), isFalse);
      expect(s.autoStatus('a'), isNull); // worst-of пустого набора
      expect(s.allStepsMarked('a'), isTrue);
    });

    test('override сильнее worst-of, сброс — возвращается авто', () {
      final s = PlayerSession(items: [item('a', 2)], latestByItem: {'a': null});
      s.markCurrentStep(ResultStatus.pass);
      s.markCurrentStep(ResultStatus.pass);
      expect(s.proposedStatus('a'), ResultStatus.pass);
      s.setOverride('a', ResultStatus.skip);
      expect(s.proposedStatus('a'), ResultStatus.skip); // D2
      s.setOverride('a', null);
      expect(s.proposedStatus('a'), ResultStatus.pass);
    });

    test('без отметок предложен pass — повод выбрать руками в диалоге', () {
      final s = PlayerSession(items: [item('a', 2)], latestByItem: {'a': null});
      expect(s.proposedStatus('a'), ResultStatus.pass);
    });
  });

  group('отметки переживают листание и перезапуск кейса', () {
    test('move не теряет отметок (вернулся — всё на месте)', () {
      final items = [item('a', 2), item('b', 2)];
      final s = PlayerSession(
          items: items, latestByItem: {'a': null, 'b': null});
      s.markCurrentStep(ResultStatus.fail);
      s.move(1);
      expect(s.current.id, 'b');
      expect(s.cursor('a'), 1); // курсор кейса a не тронут
      s.move(-1);
      expect(s.markOf('a', 0), ResultStatus.fail);
      expect(s.cursor('a'), 1);
    });

    test('setCursor возвращает курсор к отмеченному шагу (переметка)', () {
      final s = PlayerSession(items: [item('a', 2)], latestByItem: {'a': null});
      s.markCurrentStep(ResultStatus.pass);
      s.setCursor('a', 0);
      s.markCurrentStep(ResultStatus.fail); // перезаписали отметку шага 1
      expect(s.markOf('a', 0), ResultStatus.fail);
      expect(s.cursor('a'), 1);
    });

    test('setCursor не выходит за границы числа шагов', () {
      final s = PlayerSession(items: [item('a', 2)], latestByItem: {'a': null});
      s.setCursor('a', 99);
      expect(s.cursor('a'), 2);
      s.setCursor('a', -5);
      expect(s.cursor('a'), 0);
    });

    test('clearMarks обнуляет отметки и курсор (после фиксации)', () {
      final s = PlayerSession(items: [item('a', 2)], latestByItem: {'a': null});
      s.markCurrentStep(ResultStatus.pass);
      s.markCurrentStep(ResultStatus.pass);
      s.setOverride('a', ResultStatus.skip);
      s.clearMarks('a');
      expect(s.autoStatus('a'), isNull);
      expect(s.cursor('a'), 0);
    });
  });

  group('авто-переход после фиксации (US-05: < 300 мс)', () {
    test('nextUnfinishedIndex — первый без результата, кроме текущего', () {
      final items = [item('a', 1), item('b', 1), item('c', 1)];
      final s = PlayerSession(
          items: items,
          latestByItem: {
            'a': const RunResult(
                id: 'r1', runItemId: 'a', status: ResultStatus.pass),
            'b': null,
            'c': null,
          });
      s.index = 0; // перепроверяю a — следом прыгаем в b
      expect(s.nextUnfinishedIndex(exceptId: 'a'), 1);
    });

    test('все зафиксированы — nextUnfinishedIndex = null', () {
      final items = [item('a', 1), item('b', 1)];
      final s = PlayerSession(items: items, latestByItem: {
        'a': const RunResult(
            id: 'r1', runItemId: 'a', status: ResultStatus.pass),
        'b': const RunResult(
            id: 'r2', runItemId: 'b', status: ResultStatus.fail),
      });
      expect(s.nextUnfinishedIndex(), isNull);
    });

    test('без exceptId — вообще первый незавершённый', () {
      final items = [item('a', 1), item('b', 1)];
      final s = PlayerSession(
          items: items, latestByItem: {'a': null, 'b': null});
      expect(s.nextUnfinishedIndex(), 0);
    });
  });

  group('чек-листы в Player (микрорешение 4: единый формат)', () {
    test('пункты чек-листа отмечаются как шаги', () {
      final s = PlayerSession(
          items: [item('cl', 3, checklist: true)],
          latestByItem: {'cl': null});
      expect(s.current.steps.every((st) => st.isCheck), isTrue);
      s.markCurrentStep(ResultStatus.pass);
      s.markCurrentStep(ResultStatus.skip);
      s.markCurrentStep(ResultStatus.pass);
      expect(s.autoStatus('cl'), ResultStatus.skip);
      expect(s.isCleanPass('cl'), isFalse);
    });
  });
}
