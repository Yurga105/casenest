import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'models_runs.dart';
import 'runs_repository.dart';

/// Экран прогона (W1-6, US-01/02): шапка со сводкой (статус, worst-of,
/// прогресс X/Y, план/конфигурация/создатель) и таблица снапшот-элементов
/// (титул, исполнитель, актуальный статус, «перепроверено ×N» — D1).
/// Закрытие (`status → done`) — manager или создатель ад-хока (ADR-0006 D6).
class RunDetailPage extends ConsumerStatefulWidget {
  const RunDetailPage({super.key, required this.runId});

  final String runId;

  @override
  ConsumerState<RunDetailPage> createState() => _RunDetailPageState();
}

class _RunDetailPageState extends ConsumerState<RunDetailPage> {
  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(runDetailProvider(widget.runId));
    return detail.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Ошибка: $e')),
      data: (d) => _body(context, d),
    );
  }

  Widget _body(BuildContext context, RunDetail detail) {
    final run = detail.run;
    final membership = ref.watch(currentMembershipProvider)!;
    final me = Supabase.instance.client.auth.currentUser?.id;
    final canClose = canCloseRun(
          role: membership.role,
          isAdHoc: run.isAdHoc,
          isCreator: run.createdBy != null && run.createdBy == me,
        ) &&
        run.status.isOpen;

    return Scaffold(
      appBar: AppBar(
        title: Text(run.title),
        actions: [
          // Открыть Test Player (US-05): resume с первого незавершённого.
          if (run.status.isOpen)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('Пройти'),
                onPressed: () => context.go('/runs/${run.id}/player'),
              ),
            ),
          if (canClose)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.done_all, size: 18),
                label: const Text('Завершить'),
                onPressed: () => _closeRun(detail),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _summaryCard(context, detail),
          const SizedBox(height: 16),
          _itemsTable(context, detail),
        ],
      ),
    );
  }

  Widget _summaryCard(BuildContext context, RunDetail detail) {
    final run = detail.run;
    final executed = detail.executedCount;
    final total = detail.items.length;
    final worst = detail.overallStatus;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(run.status.icon, color: run.status.color),
                const SizedBox(width: 8),
                Text(
                  run.status.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(width: 12),
                if (worst != null)
                  Chip(
                    avatar: Icon(worst.icon, size: 16, color: worst.color),
                    label: Text('worst-of: ${worst.label}'),
                    visualDensity: VisualDensity.compact,
                  ),
                const Spacer(),
                Text(
                  'Пройдено $executed из $total',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: total == 0 ? 0 : executed / total,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 12),
            Text(
              [
                if (run.planTitle != null)
                  'план: ${run.planTitle}'
                else
                  'ад-хок прогон (без плана)',
                'конфигурация: ${run.configName ?? '—'}',
                'создал: ${_memberName(detail, run.createdBy)}',
                'создан: ${fmtDate(run.createdAt)}',
              ].join('  ·  '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemsTable(BuildContext context, RunDetail detail) {
    if (detail.items.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('В прогоне нет элементов (выборка была пуста).'),
        ),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Scrollbar(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 24,
            columns: const [
              DataColumn(label: Text('Кейс (снапшот)')),
              DataColumn(label: Text('Исполнитель')),
              DataColumn(label: Text('Статус')),
              DataColumn(label: Text('Перепроверки'), numeric: true),
            ],
            rows: [
              for (final item in detail.items)
                DataRow(
                  // Клик по строке — Player с этого элемента (просмотр
                  // снапшота доступен и на закрытом прогоне).
                  onSelectChanged: (selected) {
                    if (selected == true) {
                      context.go(
                          '/runs/${detail.run.id}/player?item=${item.id}');
                    }
                  },
                  cells: [
                    DataCell(Row(
                      children: [
                        Icon(
                          item.artifactId == null
                              ? Icons.link_off
                              : (item.steps.isNotEmpty &&
                                      item.steps.every((s) => s.isCheck)
                                  ? Icons.checklist_outlined
                                  : Icons.description_outlined),
                          size: 18,
                          color: item.artifactId == null
                              ? Theme.of(context).disabledColor
                              : null,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            item.titleSnapshot,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    )),
                    DataCell(Text(_memberName(detail, item.assigneeId))),
                    DataCell(_statusCell(context, detail.latest(item.id))),
                    DataCell(Text(
                      (detail.results[item.id]?.length ?? 0) > 1
                          ? '×${detail.results[item.id]!.length}'
                          : '—',
                    )),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusCell(BuildContext context, RunResult? result) {
    if (result == null) {
      return Text(
        'не выполнен',
        style: TextStyle(color: Theme.of(context).disabledColor),
      );
    }
    return Chip(
      avatar: Icon(result.status.icon, size: 16, color: result.status.color),
      label: Text(result.status.label),
      visualDensity: VisualDensity.compact,
    );
  }

  /// Имя участника (fullName → email → «—»); userId — uuid на auth.users,
  /// прямого embed нет, имена приходят через fetchClientMembers (RunDetail).
  String _memberName(RunDetail detail, String? userId) {
    if (userId == null) return '—';
    final member = detail.members.where((m) => m.userId == userId).firstOrNull;
    final name = member?.profile.fullName;
    if (name != null && name.isNotEmpty) return name;
    return member?.profile.email ?? '—';
  }

  Future<void> _closeRun(RunDetail detail) async {
    final ok = await confirmDialog(
      context,
      title: 'Завершить прогон?',
      text: 'Статус станет «Завершён», история результатов неизменяема — '
          'изменения только новым прогоном (ADR-0006 D1).',
      confirmLabel: 'Завершить',
    );
    if (!ok) return;
    try {
      final closed = await closeTestRun(widget.runId);
      ref.invalidate(runDetailProvider(widget.runId));
      ref.invalidate(runsProvider(detail.run.projectId));
      if (!mounted) return;
      if (!closed) {
        // Гонка: прогон уже закрыт другим участником — просто перечитываем.
        showSnack(context, 'Прогон уже завершён', error: true);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Не удалось завершить: $e', error: true);
    }
  }
}
