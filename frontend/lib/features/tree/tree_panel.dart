import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../shared/widgets.dart';
import '../auth/auth_controller.dart';
import 'project_tile.dart';
import 'tree_controller.dart';

/// Панель слева: выбор клиента, дерево проектов и модулей, сервисные кнопки.
class TreePanel extends ConsumerStatefulWidget {
  const TreePanel({super.key});

  @override
  ConsumerState<TreePanel> createState() => _TreePanelState();
}

class _TreePanelState extends ConsumerState<TreePanel> {
  final Set<String> _expanded = {};

  @override
  Widget build(BuildContext context) {
    final membership = ref.watch(currentMembershipProvider);
    if (membership == null) return const SizedBox.shrink();
    final projects = ref.watch(projectsProvider(membership.clientId));
    return SizedBox(
      width: 300,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ClientHeader(membership: membership),
            const Divider(height: 1),
            Expanded(
              child: projects.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(child: Text('Ошибка: $e')),
                data: (items) => ListView(
                  children: [
                    for (final project in items)
                      ProjectTile(
                        key: ValueKey(project.id),
                        project: project,
                        expanded: _expanded,
                        onToggle: (id) => setState(() => _expanded.contains(id)
                            ? _expanded.remove(id)
                            : _expanded.add(id)),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (membership.role.canManageStructure)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.create_new_folder_outlined),
                      label: const Text('Новый проект'),
                      onPressed: () => _createProject(membership.clientId),
                    ),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.import_export),
                        label: const Text('Импорт/Экспорт'),
                        onPressed: () => context.go('/import'),
                      ),
                    ),
                    if (membership.role.canManageMembers) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Участники',
                        icon: const Icon(Icons.group_outlined),
                        onPressed: () => context.go('/members'),
                      ),
                    ],
                  ]),
                ],
              ),
            ),
            const Divider(height: 1),
            // Текущий пользователь + выход (фикс e2e №1: logout был доступен
            // только на экране «нет доступа ни к одному клиенту»).
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      Supabase.instance.client.auth.currentUser?.email ?? '—',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Выйти',
                    icon: const Icon(Icons.logout),
                    onPressed: () => ref
                        .read(authControllerProvider.notifier)
                        .signOut(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createProject(String clientId) async {
    final name = await promptDialog(context, title: 'Новый проект');
    if (name == null || !mounted) return;
    try {
      await createProject(clientId, name);
      ref.invalidate(projectsProvider(clientId));
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось создать проект: $e', error: true);
      }
    }
  }
}

class _ClientHeader extends ConsumerWidget {
  const _ClientHeader({required this.membership});

  final Membership membership;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memberships = ref.watch(authControllerProvider).memberships;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: DropdownButton<String>(
                // Привязка по id клиента: значение всегда есть в items,
                // и смена состава/порядка списка не «уводит» выбор.
                value: membership.clientId,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: [
                  for (final m in memberships)
                    DropdownMenuItem(
                      value: m.clientId,
                      child: Text(m.client.name,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                ],
                onChanged: (value) {
                  ref.read(currentClientIdProvider.notifier).state = value;
                  // Модуль/артефакт в правой панели принадлежат прежнему
                  // клиенту — возвращаемся на стартовую страницу (регресс:
                  // список артефактов предыдущего клиента не очищался).
                  context.go('/');
                },
              ),
            ),
            // Клиентский цикл — компетенция admin (ревизия ADR-0004).
            if (memberships.any((m) => m.role == MemberRole.admin))
              IconButton(
                tooltip: 'Создать клиента',
                icon: const Icon(Icons.add_business_outlined),
                onPressed: () => _createClient(context, ref),
              ),
          ]),
          Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              label: Text(membership.role.label),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _createClient(BuildContext context, WidgetRef ref) async {
    final name = await promptDialog(context, title: 'Новый клиент');
    if (name == null) return;
    try {
      final newId =
          await ref.read(authControllerProvider.notifier).createClient(name);
      // Сразу переключаемся на созданного клиента — пользователь ожидает
      // увидеть его в переключателе и в дереве.
      if (newId != null) {
        ref.read(currentClientIdProvider.notifier).state = newId;
        // Новый клиент пуст — уходим со страницы модуля прежнего клиента.
        if (context.mounted) context.go('/');
      }
      if (context.mounted) {
        showSnack(context, 'Клиент «$name» создан, вы его админ');
      }
    } catch (e) {
      if (context.mounted) {
        showSnack(context, 'Не удалось создать клиента: $e', error: true);
      }
    }
  }
}
