import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../artifacts/models.dart';
import '../auth/auth_controller.dart';

// Реэкспорт моделей: файлы дерева (и экспорт) используют Project/ModuleNode/
// Membership без прямого импорта models.dart.
export '../artifacts/models.dart';

// ---------------------------------------------------------------------------
// Текущий клиент и данные дерева Client → Project → Module
// ---------------------------------------------------------------------------

/// Выбранный клиент — по id членства (а не по индексу в списке: список
/// сортируется по client_id, и uuid нового клиента может встать в середину,
/// из-за чего при индексной привязке текущий клиент молча «уезжал» на другого
/// после создания клиента). null — берём первый элемент списка.
final currentClientIdProvider = StateProvider<String?>((ref) => null);

final currentMembershipProvider = Provider<Membership?>((ref) {
  final memberships = ref.watch(authControllerProvider).memberships;
  if (memberships.isEmpty) return null;
  final selectedId = ref.watch(currentClientIdProvider);
  return memberships.firstWhere(
    (m) => m.clientId == selectedId,
    orElse: () => memberships.first,
  );
});

final projectsProvider =
    FutureProvider.family<List<Project>, String>((ref, clientId) async {
  final rows = await Supabase.instance.client
      .from('projects')
      .select('id, client_id, name, description')
      .eq('client_id', clientId)
      .order('name');
  return rows.map<Project>((r) => Project.fromJson(r)).toList();
});

final modulesProvider =
    FutureProvider.family<List<ModuleNode>, String>((ref, projectId) async {
  final rows = await Supabase.instance.client
      .from('modules')
      .select('id, project_id, parent_module_id, name, position')
      .eq('project_id', projectId)
      .order('position');
  return rows.map<ModuleNode>((r) => ModuleNode.fromJson(r)).toList();
});

final tagsProvider =
    FutureProvider.family<List<Tag>, String>((ref, clientId) async {
  final rows = await Supabase.instance.client
      .from('tags')
      .select('id, client_id, name, color')
      .eq('client_id', clientId)
      .order('name');
  return rows.map<Tag>((r) => Tag.fromJson(r)).toList();
});

// ---------------------------------------------------------------------------
// CRUD операций дерева. Вызывающий код инвалидирует соответствующие
// провайдеры после успешной мутации.
// ---------------------------------------------------------------------------

Future<void> createProject(String clientId, String name) async {
  await Supabase.instance.client
      .from('projects')
      .insert({'client_id': clientId, 'name': name.trim()});
}

Future<void> renameProject(String projectId, String name) async {
  await Supabase.instance.client
      .from('projects')
      .update({'name': name.trim()}).eq('id', projectId);
}

Future<void> deleteProject(String projectId) async {
  await Supabase.instance.client.from('projects').delete().eq('id', projectId);
}

Future<void> createModule(
  String projectId,
  String? parentModuleId,
  String name,
) async {
  await Supabase.instance.client.from('modules').insert({
    'project_id': projectId,
    if (parentModuleId != null) 'parent_module_id': parentModuleId,
    'name': name.trim(),
  });
}

Future<void> renameModule(String moduleId, String name) async {
  await Supabase.instance.client
      .from('modules')
      .update({'name': name.trim()}).eq('id', moduleId);
}

Future<void> deleteModule(String moduleId) async {
  await Supabase.instance.client.from('modules').delete().eq('id', moduleId);
}
