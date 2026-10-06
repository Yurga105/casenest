/// Доменные модели Casenest. Рукописные immutable-классы вместо freezed
/// (см. knowledge/adr/0002-handwritten-models.md): значения enum совпадают
/// со значениями в БД (snake_case).
library;

export 'models_core.dart' show AuditEntry, Client, Membership, ModuleNode, Profile, Project;

enum ArtifactType {
  testCase,
  checklist;

  String get db => this == ArtifactType.testCase ? 'test_case' : 'checklist';

  String get label => this == ArtifactType.testCase ? 'Тест-кейс' : 'Чек-лист';

  static ArtifactType fromDb(String v) =>
      v == 'test_case' ? ArtifactType.testCase : ArtifactType.checklist;
}

enum Priority {
  critical,
  high,
  medium,
  low;

  String get label => switch (this) {
        Priority.critical => 'Критический',
        Priority.high => 'Высокий',
        Priority.medium => 'Средний',
        Priority.low => 'Низкий',
      };

  static Priority fromDb(String v) => Priority.values.byName(v);
}

enum ArtifactStatus {
  draft,
  active,
  deprecated;

  String get label => switch (this) {
        ArtifactStatus.draft => 'Черновик',
        ArtifactStatus.active => 'Активный',
        ArtifactStatus.deprecated => 'Устарел',
      };

  static ArtifactStatus fromDb(String v) => ArtifactStatus.values.byName(v);
}

enum MemberRole {
  admin,
  manager,
  tester,
  viewer;

  String get label => switch (this) {
        MemberRole.admin => 'Админ',
        MemberRole.manager => 'Менеджер',
        MemberRole.tester => 'Тестировщик',
        MemberRole.viewer => 'Наблюдатель',
      };

  static MemberRole fromDb(String v) => MemberRole.values.byName(v);
}

DateTime? _date(Object? v) =>
    v == null ? null : DateTime.tryParse(v as String);

class Step {
  const Step({
    required this.id,
    required this.artifactId,
    required this.position,
    required this.action,
    this.expectedResult,
  });

  final String id;
  final String artifactId;
  final int position;
  final String action;
  final String? expectedResult;

  factory Step.fromJson(Map<String, dynamic> j) => Step(
        id: j['id'] as String,
        artifactId: j['artifact_id'] as String,
        position: (j['position'] as int?) ?? 0,
        action: j['action'] as String,
        expectedResult: j['expected_result'] as String?,
      );

  Step copyWith({int? position, String? action}) => Step(
        id: id,
        artifactId: artifactId,
        position: position ?? this.position,
        action: action ?? this.action,
        expectedResult: expectedResult,
      );
}

class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.artifactId,
    required this.position,
    required this.content,
  });

  final String id;
  final String artifactId;
  final int position;
  final String content;

  factory ChecklistItem.fromJson(Map<String, dynamic> j) => ChecklistItem(
        id: j['id'] as String,
        artifactId: j['artifact_id'] as String,
        position: (j['position'] as int?) ?? 0,
        content: j['content'] as String,
      );

  ChecklistItem copyWith({int? position, String? content}) => ChecklistItem(
        id: id,
        artifactId: artifactId,
        position: position ?? this.position,
        content: content ?? this.content,
      );
}

class Tag {
  const Tag({
    required this.id,
    required this.clientId,
    required this.name,
    this.color = '#64748B',
  });

  final String id;
  final String clientId;
  final String name;
  final String color;

  factory Tag.fromJson(Map<String, dynamic> j) => Tag(
        id: j['id'] as String,
        clientId: j['client_id'] as String,
        name: j['name'] as String,
        color: (j['color'] as String?) ?? '#64748B',
      );
}

/// Элемент embed'а `artifact_tags(tag_id)` из PostgREST.
class ArtifactTagLink {
  const ArtifactTagLink({required this.tagId});

  final String tagId;

  factory ArtifactTagLink.fromJson(Map<String, dynamic> j) =>
      ArtifactTagLink(tagId: j['tag_id'] as String);
}

class Artifact {
  const Artifact({
    required this.id,
    required this.moduleId,
    required this.type,
    required this.title,
    this.description,
    this.priority = Priority.medium,
    this.status = ArtifactStatus.active,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.artifactTags = const [],
  });

  final String id;
  final String moduleId;
  final ArtifactType type;
  final String title;
  final String? description;
  final Priority priority;
  final ArtifactStatus status;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<ArtifactTagLink> artifactTags;

  factory Artifact.fromJson(Map<String, dynamic> j) => Artifact(
        id: j['id'] as String,
        moduleId: j['module_id'] as String,
        type: ArtifactType.fromDb(j['type'] as String),
        title: j['title'] as String,
        description: j['description'] as String?,
        priority: Priority.fromDb((j['priority'] as String?) ?? 'medium'),
        status: ArtifactStatus.fromDb((j['status'] as String?) ?? 'active'),
        createdBy: j['created_by'] as String?,
        createdAt: _date(j['created_at']),
        updatedAt: _date(j['updated_at']),
        artifactTags: [
          if (j['artifact_tags'] is List)
            for (final link in j['artifact_tags'] as List)
              ArtifactTagLink.fromJson(link as Map<String, dynamic>),
        ],
      );
}
