import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets.dart';
import '../artifacts/models.dart';

/// История изменений артефакта: записи audit_log по артефакту,
/// его шагам и пунктам.
class AuditView extends ConsumerStatefulWidget {
  const AuditView({super.key, required this.artifactId});

  final String artifactId;

  @override
  ConsumerState<AuditView> createState() => _AuditViewState();
}

class _AuditViewState extends ConsumerState<AuditView> {
  late Future<List<(AuditEntry, String)>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<(AuditEntry, String)>> _load() async {
    final db = Supabase.instance.client;
    final ids = <String>[widget.artifactId];
    final steps =
        await db.from('steps').select('id').eq('artifact_id', widget.artifactId);
    ids.addAll(steps.map<String>((r) => r['id'] as String));
    final items = await db
        .from('checklist_items')
        .select('id')
        .eq('artifact_id', widget.artifactId);
    ids.addAll(items.map<String>((r) => r['id'] as String));

    final rows = await db
        .from('audit_log')
        .select()
        .inFilter('record_id', ids)
        .order('created_at', ascending: false)
        .limit(200);
    final entries =
        rows.map<AuditEntry>((r) => AuditEntry.fromJson(r)).toList();

    final userIds = entries.map((e) => e.userId).whereType<String>().toSet();
    final users = <String, String>{};
    if (userIds.isNotEmpty) {
      final profiles = await db
          .from('profiles')
          .select('id, email')
          .inFilter('id', userIds.toList());
      for (final p in profiles) {
        users[p['id'] as String] = p['email'] as String;
      }
    }
    return [
      for (final e in entries)
        (e, e.userId == null ? 'система' : users[e.userId!] ?? 'неизвестный'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<(AuditEntry, String)>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('Ошибка: ${snapshot.error}'));
        }
        final items = snapshot.data ?? const [];
        if (items.isEmpty) return const Center(child: Text('Изменений пока нет'));
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: items.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final (entry, user) = items[index];
            return ListTile(
              dense: true,
              leading: Icon(_actionIcon(entry.action)),
              title: Text('${_actionLabel(entry.action)} ${_tableLabel(entry.tableName)}'),
              subtitle: Text(_diffText(entry), maxLines: 6, overflow: TextOverflow.ellipsis),
              isThreeLine: true,
              trailing: Text(
                '${fmtDate(entry.createdAt)}\n$user',
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          },
        );
      },
    );
  }

  IconData _actionIcon(String action) => switch (action) {
        'insert' => Icons.add_circle_outline,
        'update' => Icons.edit_outlined,
        _ => Icons.delete_outline,
      };

  String _actionLabel(String action) => switch (action) {
        'insert' => 'Создан',
        'update' => 'Изменён',
        _ => 'Удалён',
      };

  String _tableLabel(String table) => switch (table) {
        'artifacts' => 'артефакт',
        'steps' => 'шаг',
        'checklist_items' => 'пункт',
        'artifact_tags' => 'тег артефакта',
        'tags' => 'тег',
        'projects' => 'проект',
        'modules' => 'модуль',
        'clients' => 'клиент',
        'client_members' => 'участник',
        _ => table,
      };

  static const _fieldLabels = {
    'title': 'название',
    'description': 'описание',
    'priority': 'приоритет',
    'status': 'статус',
    'action': 'действие',
    'expected_result': 'ожидаемый результат',
    'content': 'пункт',
    'position': 'позиция',
    'name': 'имя',
    'role': 'роль',
    'type': 'тип',
  };

  String _diffText(AuditEntry entry) {
    if (entry.action != 'update') return '';
    final old = (entry.changedData['old'] as Map<String, dynamic>?) ?? {};
    final new_ = (entry.changedData['new'] as Map<String, dynamic>?) ?? {};
    final lines = <String>[];
    for (final key in new_.keys) {
      final label = _fieldLabels[key] ?? key;
      final before = old[key] ?? '—';
      final after = new_[key];
      lines.add('$label: $before → $after');
    }
    return lines.join('\n');
  }
}
