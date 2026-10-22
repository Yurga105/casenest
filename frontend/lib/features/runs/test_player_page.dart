import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'models_runs.dart';
import 'player_state.dart';
import 'runs_repository.dart';

/// Test Player (W1-7, US-05): прохождение прогона с клавиатуры —
/// хоткеи P/F/B/S отмечают шаги, после последнего шага задают override
/// и открывают фиксацию; Enter — фиксация с авто-статусом (worst-of
/// отметок, D2). После фиксации — авто-переход к первому незавершённому
/// кейсу (< 300 мс, без промежуточных экранов). Resume: сессия открывается
/// на первом элементе без результата (US-05 «прерывание сессии»).
///
/// Фиксация доступна tester'у в открытом прогоне (RLS 00031); остальные
/// роли и закрытые прогоны — просмотр снапшота без элементов фиксации.
class TestPlayerPage extends ConsumerStatefulWidget {
  const TestPlayerPage({super.key, required this.runId, this.startItemId});

  final String runId;

  /// Тап по строке таблицы прогона — открыть с этого элемента.
  final String? startItemId;

  @override
  ConsumerState<TestPlayerPage> createState() => _TestPlayerPageState();
}

class _TestPlayerPageState extends ConsumerState<TestPlayerPage> {
  PlayerSession? _session;

  PlayerSession _sessionOf(RunDetail detail) => _session ??= PlayerSession(
        items: detail.items,
        latestByItem: {
          for (final i in detail.items) i.id: detail.latest(i.id),
        },
        startItemId: widget.startItemId,
      );

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(runDetailProvider(widget.runId));
    return detail.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: const Text('Прогон')),
        body: Center(child: Text('Ошибка: $e')),
      ),
      data: (d) => _body(context, d),
    );
  }

  Widget _body(BuildContext context, RunDetail detail) {
    final session = _sessionOf(detail);
    if (detail.items.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(detail.run.title)),
        body: const Center(child: Text('Прогон пуст')),
      );
    }
    final membership = ref.watch(currentMembershipProvider)!;
    final canFix =
        membership.role == MemberRole.tester && detail.run.status.isOpen;

    return Scaffold(
      appBar: AppBar(
        title: Text(detail.run.title),
        actions: [
          Center(
            child: Text(
              '${session.index + 1} / ${detail.items.length}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Focus(
        autofocus: true,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyP):
                () => _markOrFix(detail, ResultStatus.pass),
            const SingleActivator(LogicalKeyboardKey.keyF):
                () => _markOrFix(detail, ResultStatus.fail),
            const SingleActivator(LogicalKeyboardKey.keyB):
                () => _markOrFix(detail, ResultStatus.blocked),
            const SingleActivator(LogicalKeyboardKey.keyS):
                () => _markOrFix(detail, ResultStatus.skip),
            const SingleActivator(LogicalKeyboardKey.enter):
                () => _openConfirm(detail),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
              setState(() => session.move(-1));
            },
            const SingleActivator(LogicalKeyboardKey.arrowRight): () {
              setState(() => session.move(1));
            },
          },
          child: _itemBody(context, detail, session, canFix),
        ),
      ),
    );
  }

  Widget _itemBody(
    BuildContext context,
    RunDetail detail,
    PlayerSession session,
    bool canFix,
  ) {
    final item = session.current;
    final auto = session.autoStatus(item.id);
    final override = session.proposedStatus(item.id);
    final latest = detail.latest(item.id);
    final rechecks = detail.results[item.id]?.length ?? 0;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.titleSnapshot,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (rechecks > 1)
                    Chip(
                      label: Text('перепроверено ×$rechecks'),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (auto != null)
                    InputChip(
                      avatar: Icon(auto.icon, size: 16, color: auto.color),
                      label: Text('шаги: ${auto.label}'),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (auto != null && override != auto)
                    InputChip(
                      avatar:
                          Icon(override.icon, size: 16, color: override.color),
                      label: Text('итог: ${override.label} (override)'),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (latest != null)
                    InputChip(
                      avatar: Icon(latest.status.icon,
                          size: 16, color: latest.status.color),
                      label: Text('зафиксировано: ${latest.status.label}'),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (item.steps.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      canFix
                          ? 'В кейсе нет шагов — зафиксируйте результат целиком '
                              '(Enter).'
                          : 'В кейсе нет шагов.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                )
              else
                for (var i = 0; i < item.steps.length; i++)
                  _stepTile(context, session, item, i, canFix),
            ],
          ),
        ),
        _bottomBar(context, detail, session, canFix),
      ],
    );
  }

  Widget _stepTile(
    BuildContext context,
    PlayerSession session,
    RunItem item,
    int pos,
    bool canFix,
  ) {
    final step = item.steps[pos];
    final mark = session.markOf(item.id, pos);
    final active = canFix && session.cursor(item.id) == pos;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: active ? scheme.secondaryContainer : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        // Клик по шагу делает его активным (переметка хоткеями/кнопками);
        // уже отмеченный шаг тоже можно переотметить, вернув курсор.
        onTap: canFix
            ? () => setState(() => session.setCursor(item.id, pos))
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 12,
                child: Text('${pos + 1}', style: const TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(step.text, style: Theme.of(context).textTheme.bodyLarge),
                    if (!step.isCheck && step.expectedResult != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Ожидается: ${step.expectedResult}',
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              if (mark != null)
                Chip(
                  avatar: Icon(mark.icon, size: 16, color: mark.color),
                  label: Text(mark.label),
                  visualDensity: VisualDensity.compact,
                )
              else if (active)
                const Icon(Icons.keyboard, size: 18)
              else
                const Icon(Icons.radio_button_unchecked,
                    size: 18, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(
    BuildContext context,
    RunDetail detail,
    PlayerSession session,
    bool canFix,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final role = ref.watch(currentMembershipProvider)!.role;

    return Material(
      color: scheme.surfaceContainerHighest,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!canFix)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    detail.run.status.isDone
                        ? 'Прогон завершён — фиксация недоступна (D1: '
                            'изменения только новым прогоном).'
                        : 'Просмотр: фиксация результатов доступна '
                            'тестировщику в открытом прогоне '
                            '(ваша роль — ${role.label}).',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Предыдущий кейс (←)',
                    onPressed: session.index > 0
                        ? () => setState(() => session.move(-1))
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Следующий кейс (→)',
                    onPressed: !session.isLast
                        ? () => setState(() => session.move(1))
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: canFix
                        ? Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final s in ResultStatus.values)
                                ActionChip(
                                  avatar:
                                      Icon(s.icon, size: 16, color: s.color),
                                  label: Text('${s.label} (${_hotkeyOf(s)})'),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _markOrFix(detail, s),
                                ),
                            ],
                          )
                        : Center(
                            child: Text(
                              '${session.index + 1} из ${detail.items.length}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                  ),
                  const SizedBox(width: 4),
                  if (canFix)
                    FilledButton.icon(
                      icon: const Icon(Icons.check, size: 18),
                      // Enter открывает тот же диалог без override.
                      label: const Text('Зафиксировать'),
                      onPressed: () => _openConfirm(detail),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _hotkeyOf(ResultStatus s) => switch (s) {
        ResultStatus.pass => 'P',
        ResultStatus.fail => 'F',
        ResultStatus.blocked => 'B',
        ResultStatus.skip => 'S',
      };

  /// Хоткей P/F/B/S: пока есть активный шаг — отметить его и двигаться
  /// дальше (US-05 «S1=pass, S2=pass, S3=fail»); когда шаги кончились —
  /// ручной override итога (D2) и сразу диалог фиксации.
  void _markOrFix(RunDetail detail, ResultStatus status) {
    final session = _sessionOf(detail);
    if (session.markCurrentStep(status)) {
      setState(() {});
      return;
    }
    session.setOverride(session.current.id, status);
    _openConfirm(detail, preset: status);
  }

  Future<void> _openConfirm(RunDetail detail, {ResultStatus? preset}) async {
    final role = ref.read(currentMembershipProvider)!.role;
    if (role != MemberRole.tester || !detail.run.status.isOpen) return;
    final session = _sessionOf(detail);
    final item = session.current;
    final choice = await showDialog<_RunResultChoice>(
      context: context,
      builder: (_) => _ResultConfirmDialog(
        initial: preset ?? session.proposedStatus(item.id),
        auto: session.autoStatus(item.id),
        hasOverride: preset != null,
        rechecks: detail.results[item.id]?.length ?? 0,
      ),
    );
    // Override нужен только для предзаполнения диалога — не залипает.
    session.setOverride(item.id, null);
    if (choice == null) return;
    await _fix(detail, choice);
  }

  Future<void> _fix(RunDetail detail, _RunResultChoice choice) async {
    final session = _sessionOf(detail);
    final item = session.current;
    try {
      await saveRunResult(
        clientId: detail.run.clientId,
        runItemId: item.id,
        status: choice.status,
        actualMin: choice.actualMin,
        comment: choice.comment,
      );
      ref.invalidate(runDetailProvider(widget.runId));
      ref.invalidate(runsProvider(detail.run.projectId));
      session.clearMarks(item.id);
      // Авто-переход к первому незавершённому (US-05: < 300 мс) — сессия
      // сама считает «незавершённые», не дожидаясь перечитки прогона.
      final next = session.nextUnfinishedIndex(exceptId: item.id);
      if (!mounted) return;
      if (next != null) {
        session.index = next;
        setState(() {});
      } else {
        showSnack(context, 'Готово: все кейсы прогона зафиксированы');
      }
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось зафиксировать результат: $e',
            error: true);
      }
    }
  }
}

/// Выбор в диалоге фиксации: статус (возможен override авто-статуса, D2),
/// фактическое время и комментарий (actual_min пригодится US-08).
class _RunResultChoice {
  const _RunResultChoice(this.status, this.actualMin, this.comment);

  final ResultStatus status;
  final int? actualMin;
  final String comment;
}

/// Диалог фиксации результата кейса (US-05 «…и подтверждаю»): статус
/// предзаполнен worst-of шагов или override хоткея, выбирается вручную
/// (D2); фактическое время и комментарий опциональны; Enter = зафиксировать.
class _ResultConfirmDialog extends StatefulWidget {
  const _ResultConfirmDialog({
    required this.initial,
    required this.auto,
    required this.hasOverride,
    required this.rechecks,
  });

  final ResultStatus initial;

  /// Авто-статус по шагам — показываем, чем отличается ручной выбор.
  final ResultStatus? auto;
  final bool hasOverride;

  /// Число уже имеющихся результатов — повторная фиксация = перепроверка (D1).
  final int rechecks;

  @override
  State<_ResultConfirmDialog> createState() => _ResultConfirmDialogState();
}

class _ResultConfirmDialogState extends State<_ResultConfirmDialog> {
  late ResultStatus _status = widget.initial;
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
    Navigator.of(context).pop(_RunResultChoice(
      _status,
      (minutes == null || minutes <= 0) ? null : minutes,
      _comment.text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Зафиксировать результат'),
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
                if (widget.rechecks > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Результат перезапишется: актуальным станет этот '
                      '(перепроверка №${widget.rechecks + 1}, D1).',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (widget.auto != null && widget.auto != _status)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Авто-статус по шагам: ${widget.auto!.label}. '
                      'Ручной выбор сильнее (D2).',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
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
          icon: const Icon(Icons.check, size: 18),
          label: const Text('Зафиксировать (Enter)'),
          onPressed: _submit,
        ),
      ],
    );
  }
}
