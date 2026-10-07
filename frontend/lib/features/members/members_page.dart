import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'member_row.dart';

/// Управление участниками клиента (только admin).
///
/// Список участников реактивен: membersProvider family по clientId, поэтому
/// при смене клиента в переключателе состав перечитывается автоматически,
/// а изменения и удаления всегда относятся к показанному клиенту
/// (находки e2e №4/№6 — раньше список грузился один раз в initState).
class MembersPage extends ConsumerStatefulWidget {
  const MembersPage({super.key});

  @override
  ConsumerState<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends ConsumerState<MembersPage> {
  String get _myId => Supabase.instance.client.auth.currentUser!.id;

  @override
  Widget build(BuildContext context) {
    final membership = ref.watch(currentMembershipProvider);
    if (membership == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!membership.role.canManageMembers) {
      return const Scaffold(
        body: Center(
            child: Text('Управление участниками доступно только админу')),
      );
    }
    final clientId = membership.clientId;
    final members = ref.watch(membersProvider(clientId));
    return Scaffold(
      appBar: AppBar(title: Text('Участники — ${membership.client.name}')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Добавить'),
        onPressed: () async {
          final added = await showAddMemberDialog(context, clientId);
          if (added && mounted) ref.invalidate(membersProvider(clientId));
        },
      ),
      body: members.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Ошибка: $e')),
        data: (list) => ListView(
          children: [
            for (final m in list)
              ListTile(
                title: Text(m.email),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButton<MemberRole>(
                      value: m.role,
                      items: [
                        for (final r in MemberRole.values)
                          DropdownMenuItem(value: r, child: Text(r.label)),
                      ],
                      onChanged: m.userId == _myId
                          ? null
                          : (value) async {
                              await updateMemberRole(
                                  clientId, m.userId, value!);
                              if (mounted) {
                                ref.invalidate(membersProvider(clientId));
                              }
                            },
                    ),
                    if (m.userId != _myId)
                      IconButton(
                        tooltip: 'Убрать из клиента',
                        icon: const Icon(Icons.person_remove_outlined),
                        onPressed: () async {
                          final ok = await confirmDialog(
                            context,
                            title: 'Убрать участника?',
                            text: '${m.email} потеряет доступ к клиенту.',
                            confirmLabel: 'Убрать',
                          );
                          if (!ok) return;
                          await removeMember(clientId, m.userId);
                          if (mounted) {
                            ref.invalidate(membersProvider(clientId));
                          }
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
