/// Доменные модели Casenest, часть 2: клиенты, проекты, модули, участники,
/// профили, аудит. Импортируется через models.dart (реэкспорт).
library;

import 'models.dart';

DateTime? _date(Object? v) =>
    v == null ? null : DateTime.tryParse(v as String);

class Client {
  const Client({required this.id, required this.name, this.createdAt});

  final String id;
  final String name;
  final DateTime? createdAt;

  factory Client.fromJson(Map<String, dynamic> j) => Client(
        id: j['id'] as String,
        name: j['name'] as String,
        createdAt: _date(j['created_at']),
      );
}

class Project {
  const Project({
    required this.id,
    required this.clientId,
    required this.name,
    this.description,
  });

  final String id;
  final String clientId;
  final String name;
  final String? description;

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'] as String,
        clientId: j['client_id'] as String,
        name: j['name'] as String,
        description: j['description'] as String?,
      );
}

class ModuleNode {
  const ModuleNode({
    required this.id,
    required this.projectId,
    required this.name,
    this.parentModuleId,
    this.position = 0,
  });

  final String id;
  final String projectId;
  final String? parentModuleId;
  final String name;
  final int position;

  factory ModuleNode.fromJson(Map<String, dynamic> j) => ModuleNode(
        id: j['id'] as String,
        projectId: j['project_id'] as String,
        parentModuleId: j['parent_module_id'] as String?,
        name: j['name'] as String,
        position: (j['position'] as int?) ?? 0,
      );
}

/// Членство пользователя в клиенте (embed `client:clients(id, name)`).
class Membership {
  const Membership({
    required this.clientId,
    required this.role,
    required this.client,
  });

  final String clientId;
  final MemberRole role;
  final Client client;

  factory Membership.fromJson(Map<String, dynamic> j) => Membership(
        clientId: j['client_id'] as String,
        role: MemberRole.fromDb(j['role'] as String),
        client: Client.fromJson(j['client'] as Map<String, dynamic>),
      );
}

class Profile {
  const Profile({
    required this.id,
    required this.email,
    this.fullName,
  });

  final String id;
  final String email;
  final String? fullName;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String,
        email: j['email'] as String,
        fullName: j['full_name'] as String?,
      );
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.clientId,
    required this.tableName,
    required this.action,
    this.userId,
    this.recordId,
    this.changedData = const {},
    this.createdAt,
  });

  final int id;
  final String clientId;
  final String? userId;
  final String tableName;
  final String? recordId;
  final String action;
  final Map<String, dynamic> changedData;
  final DateTime? createdAt;

  factory AuditEntry.fromJson(Map<String, dynamic> j) => AuditEntry(
        id: (j['id'] as num).toInt(),
        clientId: j['client_id'] as String,
        userId: j['user_id'] as String?,
        tableName: j['table_name'] as String,
        recordId: j['record_id'] as String?,
        action: j['action'] as String,
        changedData: Map<String, dynamic>.from(
            (j['changed_data'] as Map?) ?? const {}),
        createdAt: _date(j['created_at']),
      );
}
