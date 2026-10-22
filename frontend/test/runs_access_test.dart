import 'package:casenest/features/artifacts/models.dart'
    show MemberRole, Profile;
import 'package:casenest/features/runs/models_runs.dart';
import 'package:casenest/features/runs/runs_repository.dart' show RunDetail;
import 'package:flutter_test/flutter_test.dart';

/// W1-6: права закрытия прогона (ADR-0006 D6 — зеркалит RLS
/// `test_runs_update_close`, миграция 00031) и агрегаты экрана прогона
/// (прогресс X/Y, worst-of, «перепроверено ×N»).
/// W1-8: bulk-гейты US-06 (зеркалят RPC `bulk_set_results`/`bulk_reassign`,
/// миграция 00032) и кандидаты массового назначения.

void main() {
  group('canCloseRun — кто может завершить прогон (D6)', () {
    test('manager закрывает любой прогон клиента — и из плана, и ад-хок', () {
      expect(
        canCloseRun(
            role: MemberRole.manager, isAdHoc: false, isCreator: false),
        isTrue,
      );
      expect(
        canCloseRun(role: MemberRole.manager, isAdHoc: true, isCreator: false),
        isTrue,
      );
    });

    test('tester закрывает только созданный им ад-хок прогон', () {
      expect(
        canCloseRun(role: MemberRole.tester, isAdHoc: true, isCreator: true),
        isTrue,
      );
    });

    test('tester не закрывает чужой ад-хок и даже свой прогон из плана', () {
      expect(
        canCloseRun(role: MemberRole.tester, isAdHoc: true, isCreator: false),
        isFalse,
      );
      expect(
        canCloseRun(role: MemberRole.tester, isAdHoc: false, isCreator: true),
        isFalse,
      );
    });

    test('admin и viewer не закрывают ничего (только чтение)', () {
      for (final role in [MemberRole.admin, MemberRole.viewer]) {
        expect(
          canCloseRun(role: role, isAdHoc: true, isCreator: true),
          isFalse,
          reason: '$role',
        );
      }
    });
  });

  group('Bulk-гейты US-06 — зеркалят RPC (миграция 00032, D6)', () {
    test('массовые статусы — tester открытого прогона', () {
      expect(canBulkSetResults(MemberRole.tester, runOpen: true), isTrue);
      expect(canBulkSetResults(MemberRole.tester, runOpen: false), isFalse,
          reason: 'закрытый прогон неизменяем (D1/D6)');
    });

    test('массовые статусы недоступны manager/admin/viewer', () {
      for (final role
          in [MemberRole.manager, MemberRole.admin, MemberRole.viewer]) {
        expect(canBulkSetResults(role, runOpen: true), isFalse,
            reason: '$role');
      }
    });

    test('массовое назначение — manager открытого прогона', () {
      expect(canBulkReassign(MemberRole.manager, runOpen: true), isTrue);
      expect(canBulkReassign(MemberRole.manager, runOpen: false), isFalse);
      for (final role
          in [MemberRole.tester, MemberRole.admin, MemberRole.viewer]) {
        expect(canBulkReassign(role, runOpen: true), isFalse,
            reason: '$role');
      }
    });

    test('кандидаты назначения — только tester/manager, порядок сохраняется',
        () {
      MemberProfile member(String id, MemberRole role) => MemberProfile(
            userId: id,
            role: role,
            profile: Profile(id: id, email: '$id@case.test', fullName: id),
          );
      final members = [
        member('adm', MemberRole.admin),
        member('tst', MemberRole.tester),
        member('vw', MemberRole.viewer),
        member('mgr', MemberRole.manager),
      ];
      expect(assignableMembers(members).map((m) => m.userId),
          ['tst', 'mgr']);
      expect(assignableMembers(const []), isEmpty);
    });
  });

  group('RunDetail — агрегаты экрана прогона', () {
    final run = TestRun(
      id: 'r1',
      clientId: 'c1',
      projectId: 'p1',
      title: 'Смоук',
    );

    RunItem item(String id, {String title = 'Кейс'}) => RunItem(
          id: id,
          runId: 'r1',
          titleSnapshot: title,
        );

    RunResult result(
      String itemId,
      ResultStatus status, {
      DateTime? at,
    }) =>
        RunResult(
          id: 'res-$itemId-${at?.millisecondsSinceEpoch ?? 0}',
          runItemId: itemId,
          status: status,
          executedAt: at ?? DateTime(2026, 10, 22, 12),
        );

    test('прогресс X/Y считает только элементы с результатами', () {
      final detail = RunDetail(
        run: run,
        items: [item('i1'), item('i2'), item('i3')],
        results: {
          'i1': [result('i1', ResultStatus.pass)],
        },
        members: const [],
      );
      expect(detail.executedCount, 1);
      expect(detail.items.length, 3);
      expect(detail.latest('i2'), isNull);
    });

    test('worst-of по актуальным результатам: fail доминирует', () {
      final detail = RunDetail(
        run: run,
        items: [item('i1'), item('i2'), item('i3')],
        results: {
          'i1': [result('i1', ResultStatus.pass)],
          'i2': [result('i2', ResultStatus.fail)],
          'i3': [result('i3', ResultStatus.blocked)],
        },
        members: const [],
      );
      expect(detail.overallStatus, ResultStatus.fail);
    });

    test('без результатов worst-of null и прогресс 0', () {
      final detail = RunDetail(
        run: run,
        items: [item('i1')],
        results: const {},
        members: const [],
      );
      expect(detail.executedCount, 0);
      expect(detail.overallStatus, isNull);
    });

    test('перепроверка (D1): актуален последний по executed_at, счётчик ×N', () {
      final detail = RunDetail(
        run: run,
        items: [item('i1')],
        results: {
          // fetchRunDetail отдаёт список в порядке executed_at
          'i1': [
            result('i1', ResultStatus.pass, at: DateTime(2026, 10, 22, 10)),
            result('i1', ResultStatus.fail, at: DateTime(2026, 10, 22, 11)),
          ],
        },
        members: const [],
      );
      expect(detail.latest('i1')!.status, ResultStatus.fail);
      expect(detail.results['i1']!.length, 2); // бейдж «перепроверено ×2»
    });
  });
}
