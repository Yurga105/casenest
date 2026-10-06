import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'member_row.dart';

/// Управление участниками клиента (только admin).
class MembersPage extends ConsumerStatefulWidget {
  const MembersPage({super.key});

  @override
  ConsumerState<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends ConsumerState<MembersPage> {
  late Future<List<MemberRow>> _future;

  String get _clientId => ref.read(currentMembershipProvider)!.clientId;
  String get _myId => Supabase.instance.client.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _future = loadMembers(_clientId);
  }

  Future<void> _refresh() async {
    final members = await loadMembers(_clientId);
    if (mounted) setState(() => _future = Future.value(members));
  }

  @override
  Widget build(BuildContext context) {
    final membership = ref.watch(currentMembershipProvider)!;
    if (!membership.role.canManageMembers) {
      return const Scaffold(
        body: Center(
            child: Text('Управление участниками доступно только админу')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Участники клиента')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Добавить'),
        onPressed: () async {
          final added = await showAddMemberDialog(context, _clientId);
          if (added) await _refresh();
        },
      ),
      body: FutureBuilder<List<MemberRow>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Ошибка: ${snapshot.error}'));
          }
          final members = snapshot.data ?? const [];
          return ListView(
            children: [
              for (final m in members)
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
                                    _clientId, m.userId, value!);
                                await _refresh();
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
                            await removeMember(_clientId, m.userId);
                            await _refresh();
                          },
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
