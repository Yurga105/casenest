import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';

SupabaseClient get _db => Supabase.instance.client;

// ---------------------------------------------------------------------------
// CRUD артефактов, шагов, пунктов, тегов
// ---------------------------------------------------------------------------

Future<Artifact> createArtifact({
  required String moduleId,
  required ArtifactType type,
  required String title,
  Priority priority = Priority.medium,
}) async {
  final row = await _db.from('artifacts').insert({
    'module_id': moduleId,
    'type': type.db,
    'title': title.trim(),
    'priority': priority.name,
  }).select().single();
  return Artifact.fromJson(row);
}

Future<void> updateArtifact(String id, Map<String, dynamic> values) =>
    _db.from('artifacts').update(values).eq('id', id);

Future<void> deleteArtifact(String id) =>
    _db.from('artifacts').delete().eq('id', id);

Future<List<Step>> fetchSteps(String artifactId) async {
  final rows = await _db
      .from('steps')
      .select('id, artifact_id, position, action, expected_result')
      .eq('artifact_id', artifactId)
      .order('position');
  return rows.map<Step>((r) => Step.fromJson(r)).toList();
}

Future<Step> addStep(String artifactId, int position) async {
  final row = await _db.from('steps').insert({
    'artifact_id': artifactId,
    'position': position,
    'action': 'Новый шаг',
  }).select().single();
  return Step.fromJson(row);
}

Future<void> updateStep(Step step) => _db.from('steps').update({
      'position': step.position,
      'action': step.action,
      'expected_result': step.expectedResult,
    }).eq('id', step.id);

Future<void> deleteStep(String id) => _db.from('steps').delete().eq('id', id);

Future<List<ChecklistItem>> fetchChecklistItems(String artifactId) async {
  final rows = await _db
      .from('checklist_items')
      .select('id, artifact_id, position, content')
      .eq('artifact_id', artifactId)
      .order('position');
  return rows.map<ChecklistItem>((r) => ChecklistItem.fromJson(r)).toList();
}

Future<ChecklistItem> addChecklistItem(String artifactId, int position) async {
  final row = await _db.from('checklist_items').insert({
    'artifact_id': artifactId,
    'position': position,
    'content': 'Новый пункт',
  }).select().single();
  return ChecklistItem.fromJson(row);
}

Future<void> updateChecklistItem(ChecklistItem item) =>
    _db.from('checklist_items').update({
      'position': item.position,
      'content': item.content,
    }).eq('id', item.id);

Future<void> deleteChecklistItem(String id) =>
    _db.from('checklist_items').delete().eq('id', id);

Future<List<String>> artifactTagIds(String artifactId) async {
  final rows = await _db
      .from('artifact_tags')
      .select('tag_id')
      .eq('artifact_id', artifactId);
  return rows.map<String>((r) => r['tag_id'] as String).toList();
}

/// Заменяет набор тегов артефакта целиком.
Future<void> setArtifactTags(String artifactId, List<String> tagIds) async {
  await _db.from('artifact_tags').delete().eq('artifact_id', artifactId);
  if (tagIds.isNotEmpty) {
    await _db.from('artifact_tags').insert([
      for (final tagId in tagIds)
        {'artifact_id': artifactId, 'tag_id': tagId},
    ]);
  }
}

// ---------------------------------------------------------------------------
// Детальная карточка артефакта
// ---------------------------------------------------------------------------

class ArtifactDetail {
  const ArtifactDetail({
    required this.artifact,
    required this.steps,
    required this.checklistItems,
    required this.tagIds,
  });

  final Artifact artifact;
  final List<Step> steps;
  final List<ChecklistItem> checklistItems;
  final List<String> tagIds;
}

Future<ArtifactDetail> fetchArtifactDetail(String id) async {
  final artifact = Artifact.fromJson(
    await _db.from('artifacts').select().eq('id', id).single(),
  );
  final tagIds = await artifactTagIds(id);
  if (artifact.type == ArtifactType.testCase) {
    return ArtifactDetail(
      artifact: artifact,
      steps: await fetchSteps(id),
      checklistItems: const [],
      tagIds: tagIds,
    );
  }
  return ArtifactDetail(
    artifact: artifact,
    steps: const [],
    checklistItems: await fetchChecklistItems(id),
    tagIds: tagIds,
  );
}

final artifactDetailProvider =
    FutureProvider.family<ArtifactDetail, String>(
  (ref, id) => fetchArtifactDetail(id),
);
