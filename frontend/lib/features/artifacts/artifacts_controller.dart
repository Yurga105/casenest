import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';

// ---------------------------------------------------------------------------
// Фильтры и состояние списка артефактов модуля
// ---------------------------------------------------------------------------

class ArtifactFilters {
  ArtifactFilters({this.query = '', this.type, this.priority, this.tagId});

  final String query;
  final ArtifactType? type;
  final Priority? priority;
  final String? tagId;

  bool get isNotEmpty =>
      query.isNotEmpty || type != null || priority != null || tagId != null;

  ArtifactFilters copyWith({
    String? query,
    ArtifactType? type,
    Priority? priority,
    String? tagId,
  }) =>
      ArtifactFilters(
        query: query ?? this.query,
        type: type ?? this.type,
        priority: priority ?? this.priority,
        tagId: tagId ?? this.tagId,
      );
}

class ArtifactListState {
  const ArtifactListState({
    this.loading = true,
    this.items = const [],
    this.error,
  });

  final bool loading;
  final List<Artifact> items;
  final String? error;
}

class ArtifactsController extends StateNotifier<ArtifactListState> {
  ArtifactsController(this.moduleId) : super(const ArtifactListState()) {
    load();
  }

  final String moduleId;
  ArtifactFilters _filters = ArtifactFilters();
  ArtifactFilters get filters => _filters;

  Future<void> setFilters(ArtifactFilters value) async {
    _filters = value;
    await load();
  }

  Future<void> load() async {
    state = ArtifactListState(loading: true, items: state.items);
    try {
      final client = Supabase.instance.client;
      final f = _filters;
      var query = client
          .from('artifacts')
          .select('id, module_id, type, title, description, priority, '
              'status, created_by, created_at, updated_at, artifact_tags(tag_id)')
          .eq('module_id', moduleId);
      if (f.type != null) {
        query = query.eq('type', f.type!.db);
      }
      if (f.priority != null) {
        query = query.eq('priority', f.priority!.name);
      }
      if (f.query.trim().isNotEmpty) {
        final escaped = f.query.replaceAll(RegExp(r'[,()]'), ' ').trim();
        query = query.or('title.ilike.*$escaped*,description.ilike.*$escaped*');
      }
      if (f.tagId != null) {
        final links = await client
            .from('artifact_tags')
            .select('artifact_id')
            .eq('tag_id', f.tagId!);
        final ids =
            links.map<String>((r) => r['artifact_id'] as String).toList();
        if (ids.isEmpty) {
          state = const ArtifactListState(loading: false);
          return;
        }
        query = query.inFilter('id', ids);
      }
      final rows = await query.order('updated_at', ascending: false);
      state = ArtifactListState(
        loading: false,
        items: rows.map<Artifact>((r) => Artifact.fromJson(r)).toList(),
      );
    } catch (e) {
      state = ArtifactListState(loading: false, error: '$e');
    }
  }
}

// autoDispose: список живёт, пока открыта страница модуля — каждый заход
// загружает свежие данные (регресс: после создания/удаления артефакта
// список показывал застывший снимок).
final artifactsProvider = StateNotifierProvider.autoDispose
    .family<ArtifactsController, ArtifactListState, String>(
  (ref, moduleId) => ArtifactsController(moduleId),
);
