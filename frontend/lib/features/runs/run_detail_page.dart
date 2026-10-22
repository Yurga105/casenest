import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  /// Режим bulk-выбора (US-06): чекбоксы в таблице + панель действий.
  bool _selecting = false;
  final Set<String> _selected = {};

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
    // Bulk-гейты (US-06/D6): статусы — tester, назначение — manager,
    // оба — только на открытом прогоне; финальную проверку делают RPC.
    final canBulkStatus =
        canBulkSetResults(membership.role, runOpen: run.status.isOpen);
    final canBulkAssign =
        canBulkReassign(membership.role, runOpen: run.status.isOpen);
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
      bottomNavigationBar: _selecting
          ? _bulkBar(context, detail, canBulkStatus, canBulkAssign)
          : null,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _summaryCard(context, detail),
          const SizedBox(height: 16),
          _itemsTable(context, detail, canBulkStatus || canBulkAssign),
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

  Widget _itemsTable(
    BuildContext context,
    RunDetail detail,
    bool bulkAvailable,
  ) {
    if (detail.items.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('В прогоне нет элементов (выборка была пуста).'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Элементы (${detail.items.length})',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            // Вход в режим bulk-выбора (US-06): tester — массовые статусы,
            // manager — назначение; закрытый прогон неизменяем (D6).
            if (bulkAvailable && !_selecting)
              TextButton.icon(
                icon: const Icon(Icons.checklist, size: 18),
                label: const Text('Выбрать'),
                onPressed: () => setState(() => _selecting = true),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Card(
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
                  // Вне режима выбора клик по строке — Player с этого
                  // элемента (просмотр снапшота доступен и на закрытом
                  // прогоне); в режиме — отметка для bulk-операций (US-06).
                  selected: _selecting && _selected.contains(item.id),
                  onSelectChanged: _selecting
                      ? (_) => _toggle(item.id)
                      : (selected) {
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
        ),
      ],
    );
  }

  void _toggle(String itemId) {
    setState(() {
      if (!_selected.remove(itemId)) {
        _selected.add(itemId);
      }
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  /// Выход из режима выбора + обновление экрана и списка прогонов:
  /// актуальные статусы/назначения могли измениться (worst-of, прогресс).
  void _afterBulk(RunDetail detail, String message) {
    _exitSelection();
    ref.invalidate(runDetailProvider(widget.runId));
    ref.invalidate(runsProvider(detail.run.projectId));
    if (mounted) showSnack(context, message);
  }

  /// Нижняя панель режима bulk-выбора (US-06): счётчик, отмена и действие
  /// по роли — статусы у tester, назначение у manager (D6); на пустом
  /// выборе кнопки выключены (RPC не применил бы ничего).
  Widget _bulkBar(
    BuildContext context,
    RunDetail detail,
    bool canBulkStatus,
    bool canBulkAssign,
  ) {
    final n = _selected.length;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Выбрано: $n'),
                    if (n == 0)
                      Text(
                        'Отметьте элементы в таблице',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _exitSelection,
                child: const Text('Отмена'),
              ),
              if (canBulkAssign)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.person_search, size: 18),
                    label: const Text('Назначить'),
                    onPressed: n > 0 ? () => _reassignDialog(detail) : null,
                  ),
                ),
              if (canBulkStatus)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.done_all, size: 18),
                    label: const Text('Поставить статус'),
                    onPressed: n > 0 ? () => _statusDialog(detail) : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Массовая установка статуса (US-06): диалог → RPC `bulk_set_results` —
  /// по одному результату на отмеченный элемент, атомарно (миграция 00032).
  Future<void> _statusDialog(RunDetail detail) async {
    final choice = await showDialog<_BulkStatusChoice>(
      context: context,
      builder: (_) => _BulkStatusDialog(count: _selected.length),
    );
    if (choice == null) return;
    try {
      final affected = await bulkSetResults(
        runId: detail.run.id,
        itemIds: _selected.toList(),
        status: choice.status,
        actualMin: choice.actualMin,
        comment: choice.comment,
      );
      _afterBulk(detail, 'Зафиксировано элементов: $affected');
    } catch (e) {
      // RPC атомарный: при ошибке не применилось ничего (пачка целиком).
      if (mounted) {
        showSnack(context, 'Массовая установка не выполнена: $e',
            error: true);
      }
    }
  }

  /// Массовое перепоручение (US-06): диалог → RPC `bulk_reassign` —
  /// исполнитель меняется только у элементов без назначенного.
  Future<void> _reassignDialog(RunDetail detail) async {
    final choice = await showDialog<_ReassignChoice>(
      context: context,
      builder: (_) => _BulkReassignDialog(
        members: assignableMembers(detail.members),
        count: _selected.length,
      ),
    );
    if (choice == null) return;
    try {
      final affected = await bulkReassign(
        runId: detail.run.id,
        itemIds: _selected.toList(),
        assigneeId: choice.assigneeId,
      );
      _afterBulk(
        detail,
        choice.assigneeId == null
            ? 'Снято назначений: $affected'
            : 'Назначено элементов: $affected',
      );
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Перепоручение не выполнено: $e', error: true);
      }
    }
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

/// Выбор в диалоге массовой установки статуса (US-06).
class _BulkStatusChoice {
  const _BulkStatusChoice(this.status, this.actualMin, this.comment);

  final ResultStatus status;
  final int? actualMin;
  final String comment;
}

/// Диалог массовой установки статуса (US-06): по одному новому результату
/// на каждый отмеченный элемент — актуальными станут они, прежние остаются
/// историей перепроверок (D1). Дефолт blocked — типовой сценарий US-06
/// «разобрали что могли, остальное заблокировано». Комментарий/минуты
/// опциональны и общие на пачку.
class _BulkStatusDialog extends StatefulWidget {
  const _BulkStatusDialog({required this.count});

  final int count;

  @override
  State<_BulkStatusDialog> createState() => _BulkStatusDialogState();
}

class _BulkStatusDialogState extends State<_BulkStatusDialog> {
  ResultStatus _status = ResultStatus.blocked;
  final _minutes = TextEditingController();
  final _comment = TextEditingController();

  @override
  void dispose() {
    _minutes.dispose();
    _comment.dispose();
    super.dispose();
  }

  void _submit() {
    final minutes = int.tryParse(_minutes.text.trim());
    Navigator.of(context).pop(_BulkStatusChoice(
      _status,
      (minutes == null || minutes <= 0) ? null : minutes,
      _comment.text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Массовая установка статуса'),
      content: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter): _submit,
        },
        child: Focus(
          autofocus: true,
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Будет создано результатов: ${widget.count}. Актуальными '
                  'станут они; прежние — история перепроверок (D1).',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final s in ResultStatus.values)
                      ChoiceChip(
                        avatar: Icon(s.icon, size: 16, color: s.color),
                        label: Text(s.label),
                        selected: _status == s,
                        onSelected: (_) => setState(() => _status = s),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _minutes,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Фактически, мин (необязательно)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _comment,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Комментарий (необязательно)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.done_all, size: 18),
          label: const Text('Установить (Enter)'),
          onPressed: _submit,
        ),
      ],
    );
  }
}

/// Выбор в диалоге перепоручения: `assigneeId == null` — снять назначение.
class _ReassignChoice {
  const _ReassignChoice(this.assigneeId);

  final String? assigneeId;
}

/// Диалог массового назначения исполнителей (US-06/US-08): только
/// tester/manager клиента (`assignableMembers`); RPC `bulk_reassign`
/// устанавливает исполнителя лишь у неназначенных элементов — уже
/// назначенные не перетираются.
class _BulkReassignDialog extends StatefulWidget {
  const _BulkReassignDialog({required this.members, required this.count});

  final List<MemberProfile> members;
  final int count;

  @override
  State<_BulkReassignDialog> createState() => _BulkReassignDialogState();
}

class _BulkReassignDialogState extends State<_BulkReassignDialog> {
  /// '' — признак «снять назначение»; null — вариант ещё не выбран.
  String? _value;

  void _submit() {
    Navigator.of(context).pop(_ReassignChoice(_value == '' ? null : _value));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Назначить исполнителя'),
      content: SizedBox(
        width: 420,
        child: RadioGroup<String>(
          groupValue: _value,
          onChanged: (v) => setState(() => _value = v),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Отмечено: ${widget.count}. Исполнитель установится только '
                  'у элементов без назначенного.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              for (final m in widget.members)
                RadioListTile<String>(
                  value: m.userId,
                  controlAffinity: ListTileControlAffinity.trailing,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    m.profile.fullName?.isNotEmpty == true
                        ? m.profile.fullName!
                        : m.profile.email,
                  ),
                  subtitle: Text(m.role.label),
                ),
              RadioListTile<String>(
                value: '',
                controlAffinity: ListTileControlAffinity.trailing,
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Снять назначение'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.person_search, size: 18),
          label: const Text('Применить'),
          onPressed: _value == null ? null : _submit,
        ),
      ],
    );
  }
}


