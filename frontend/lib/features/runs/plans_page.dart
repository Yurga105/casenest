import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'models_runs.dart';
import 'runs_repository.dart';

/// Планы прогонов проекта и словарь конфигураций клиента (W1-5, US-02/03).
/// Создание/правка — tester/manager (`canManageRuns`), admin/viewer — чтение;
/// права всё равно проверяет БД (RLS 00031/00033) — UI лишь прячет действия.
class PlansPage extends ConsumerStatefulWidget {
  const PlansPage({super.key, required this.projectId});

  final String projectId;

  @override
  ConsumerState<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends ConsumerState<PlansPage> {
  @override
  Widget build(BuildContext context) {
    final membership = ref.watch(currentMembershipProvider)!;
    final canEdit = membership.role.canManageRuns;
    final projects = ref.watch(projectsProvider(membership.clientId));
    final project = projects.maybeWhen(
      data: (list) => list.where((p) => p.id == widget.projectId).firstOrNull,
      orElse: () => null,
    );
    if (projects.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (project == null) {
      return const Scaffold(body: Center(child: Text('Проект не найден')));
    }

    final plans = ref.watch(runPlansProvider(widget.projectId));
    final runs = ref.watch(runsProvider(widget.projectId));
    final milestones = ref.watch(milestonesProvider(widget.projectId));
    final milestoneTitle = {
      for (final m in milestones.valueOrNull ?? const <Milestone>[])
        m.id: m.title,
    };
    final configs = ref.watch(configurationsProvider(membership.clientId));

    return Scaffold(
      appBar: AppBar(title: Text('Прогоны — ${project.name}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _sectionHeader(
            context,
            'Планы',
            action: canEdit ? ('Создать план', _createPlan) : null,
          ),
          plans.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Ошибка: $e'),
            data: (list) => list.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                        'Планов нет. План — набор кейсов для прогона: статичная '
                        'выборка и/или динамический фильтр.'),
                  )
                : Card(
                    clipBehavior: Clip.antiAlias,
                    margin: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      children: [
                        for (final plan in list)
                          ListTile(
                            leading: Icon(plan.status.icon),
                            title: Text(plan.title),
                            subtitle: Text([
                              'веха: ${plan.milestoneId == null ? '—' : milestoneTitle[plan.milestoneId] ?? '—'}',
                              'обновлён ${fmtDate(plan.updatedAt)}',
                            ].join(' · ')),
                            trailing: Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(plan.status.label),
                            ),
                            onTap: () => context.go(
                                '/plans/${widget.projectId}/plan/${plan.id}'),
                          ),
                      ],
                    ),
                  ),
          ),
          _sectionHeader(context, 'Прогоны'),
          runs.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Ошибка: $e'),
            data: (list) => list.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                        'Прогонов нет. Запустите ад-хок из списка кейсов модуля '
                        'или прогон из плана (кнопка «Запустить прогон»).'),
                  )
                : Card(
                    clipBehavior: Clip.antiAlias,
                    margin: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      children: [
                        for (final run in list)
                          ListTile(
                            leading: Icon(run.status.icon,
                                color: run.status.color),
                            title: Text(run.title),
                            subtitle: Text([
                              run.planTitle ?? 'ад-хок',
                              'конфигурация: ${run.configName ?? '—'}',
                              fmtDate(run.createdAt),
                            ].join(' · ')),
                            trailing: Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(run.status.label),
                            ),
                            onTap: () => context.go('/runs/${run.id}'),
                          ),
                      ],
                    ),
                  ),
          ),
          _sectionHeader(
            context,
            'Конфигурации',
            action: canEdit ? ('Добавить', _addConfig) : null,
          ),
          Text(
            'Окружения прогона («Chrome / Win 11», «Safari / macOS») — разделяют '
            'результаты планов по средам. Словарь клиента.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          configs.when(
            loading: () => const CircularProgressIndicator(),
            error: (e, _) => Text('Ошибка: $e'),
            data: (list) => list.isEmpty
                ? const Text('Конфигураций нет — прогоны без среды.')
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final config in list)
                        _configChip(config, canEdit: canEdit),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(
    BuildContext context,
    String title, {
    (String, VoidCallback)? action,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          if (action != null)
            TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: Text(action.$1),
              onPressed: action.$2,
            ),
        ],
      ),
    );
  }

  Widget _configChip(Configuration config, {required bool canEdit}) {
    // У Chip нет trailing-меню — действие рядом с чипом (меню модулей дерева
    // устроено так же).
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Chip(
          avatar: const Icon(Icons.devices_other, size: 18),
          label: Text(config.name),
          visualDensity: VisualDensity.compact,
        ),
        if (canEdit)
          PopupMenuButton<String>(
            tooltip: 'Действия с конфигурацией',
            icon: const Icon(Icons.more_vert, size: 18),
            onSelected: (value) => switch (value) {
              'rename' => _renameConfig(config),
              'delete' => _deleteConfig(config),
              _ => null,
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'rename', child: Text('Переименовать')),
              PopupMenuItem(value: 'delete', child: Text('Удалить')),
            ],
          ),
      ],
    );
  }

  Future<void> _createPlan() async {
    final title = await promptDialog(context, title: 'Новый план');
    if (title == null) return;
    try {
      final plan = await createRunPlan(projectId: widget.projectId, title: title);
      ref.invalidate(runPlansProvider(widget.projectId));
      if (mounted) {
        context.go('/plans/${widget.projectId}/plan/${plan.id}');
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Не удалось создать план: $e', error: true);
    }
  }

  Future<void> _addConfig() async {
    final name = await promptDialog(
      context,
      title: 'Новая конфигурация',
      label: 'Название (например, Chrome / Win 11)',
      confirmLabel: 'Добавить',
    );
    if (name == null) return;
    await _mutateConfig(() => createConfiguration(_clientId, name));
  }

  Future<void> _renameConfig(Configuration config) async {
    final name = await promptDialog(
      context,
      title: 'Переименовать конфигурацию',
      initial: config.name,
    );
    if (name == null) return;
    await _mutateConfig(() => renameConfiguration(config.id, name));
  }

  Future<void> _deleteConfig(Configuration config) async {
    final ok = await confirmDialog(
      context,
      title: 'Удалить конфигурацию?',
      text: '«${config.name}» исчезнет из новых прогонов. Прогоны, которые уже '
          'шли под ней, сохранят имя в истории.',
    );
    if (!ok) return;
    await _mutateConfig(() => deleteConfiguration(config.id));
  }

  String get _clientId =>
      ref.read(currentMembershipProvider)!.clientId;

  /// Мутация конфигурации с инвалидацией списка и понятными ошибками
  /// (дубликат имени — unique(client_id, name); FK protect — «есть прогоны»).
  Future<void> _mutateConfig(Future<void> Function() action) async {
    try {
      await action();
      ref.invalidate(configurationsProvider(_clientId));
    } catch (e) {
      final message = e.toString().contains('configurations_client_id_name_key')
          ? 'Конфигурация с таким названием уже есть'
          : 'Не удалось сохранить: $e';
      if (mounted) showSnack(context, message, error: true);
    }
  }
}
