import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets.dart';
import '../artifacts/models.dart';

class MemberRow {
  MemberRow({required this.userId, required this.role, required this.email});

  final String userId;
  final MemberRole role;
  final String email;
}

/// Список участников клиента с их ролями.
/// `profile(email)` — computed relationship (миграция 20260101000005):
/// FK client_members → profiles нет (оба ссылаются на auth.users), поэтому
/// embed-целью выступает имя функции public.profile(client_members).
Future<List<MemberRow>> loadMembers(String clientId) async {
  final db = Supabase.instance.client;
  final rows = await db
      .from('client_members')
      .select('user_id, role, profile(email)')
      .eq('client_id', clientId);
  return [
    for (final r in rows)
      MemberRow(
        userId: r['user_id'] as String,
        role: MemberRole.fromDb(r['role'] as String),
        email:
            (r['profile'] as Map<String, dynamic>?)?['email'] as String? ?? '—',
      ),
  ];
}

/// Реактивный источник списка участников: family по clientId.
/// При смене клиента в переключателе страницы автоматически перечитывают
/// состав участников (находки e2e №4/№6 — раньше список грузился один раз
/// в initState и «застывал»); после мутаций провайдер инвалидируется —
/// тот же паттерн, что projectsProvider/tagsProvider в tree_controller.
final membersProvider =
    FutureProvider.family<List<MemberRow>, String>((ref, clientId) {
  return loadMembers(clientId);
});

Future<void> updateMemberRole(
    String clientId, String userId, MemberRole role) async {
  await Supabase.instance.client
      .from('client_members')
      .update({'role': role.name})
      .eq('client_id', clientId)
      .eq('user_id', userId);
}

Future<void> removeMember(String clientId, String userId) async {
  await Supabase.instance.client
      .from('client_members')
      .delete()
      .eq('client_id', clientId)
      .eq('user_id', userId);
}

/// Диалог добавления участника: выбор из уже зарегистрированных
/// пользователей (profiles) + роль. Возвращает true, если добавлен.
Future<bool> showAddMemberDialog(BuildContext context, String clientId) async {
  final db = Supabase.instance.client;
  try {
    final profiles = await db.from('profiles').select('id, email');
    final members = await loadMembers(clientId);
    final memberIds = members.map((m) => m.userId).toSet();
    final candidates = [
      for (final p in profiles)
        if (!memberIds.contains(p['id'])) p,
    ];
    if (!context.mounted) return false;
    if (candidates.isEmpty) {
      showSnack(context,
          'Все зарегистрированные пользователи уже участники клиента. '
          'Приглашения по email вне MVP: новый пользователь должен '
          'сначала зарегистрироваться сам (sign up).');
      return false;
    }
    var role = MemberRole.viewer;
    String? picked;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Добавить участника'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(labelText: 'Пользователь'),
                items: [
                  for (final p in candidates)
                    DropdownMenuItem(
                      value: p['id'] as String,
                      child:
                          Text(p['email'] as String? ?? p['id'] as String),
                    ),
                ],
                onChanged: (value) => setState(() => picked = value),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<MemberRole>(
                initialValue: role,
                decoration: const InputDecoration(labelText: 'Роль'),
                items: [
                  for (final r in MemberRole.values)
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (value) => setState(() => role = value!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: picked == null
                  ? null
                  : () => Navigator.of(context).pop(picked),
              child: const Text('Добавить'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return false;
    await db.from('client_members').insert({
      'client_id': clientId,
      'user_id': result,
      'role': role.name,
    });
    return true;
  } catch (e) {
    if (context.mounted) showSnack(context, 'Ошибка: $e', error: true);
    return false;
  }
}
