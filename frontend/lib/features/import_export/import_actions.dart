import 'dart:convert';

import 'package:csv/csv.dart' as csv;
import 'package:excel/excel.dart' as xl;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../artifacts/artifact_repository.dart';
import 'import_parser.dart';

/// Разбирает выбранный файл (.csv или .xlsx) в таблицу строк.
List<List<String>> parseImportFile(String fileName, List<int> bytes) {
  if (fileName.toLowerCase().endsWith('.csv')) {
    final rows = const csv.CsvToListConverter(shouldParseNumbers: false)
        .convert(utf8.decode(bytes));
    return [
      for (final row in rows)
        [for (final cell in row) cell?.toString() ?? ''],
    ];
  }
  final excel = xl.Excel.decodeBytes(bytes);
  final sheetName = excel.tables.keys.first;
  return [
    for (final row in excel.tables[sheetName]!.rows)
      [for (final cell in row) cell?.value?.toString() ?? ''],
  ];
}

/// Импортирует черновики в модуль. Возвращает (импортировано, ошибок).
/// Пакетами по 500 артефактов не выше лимита 5000.
Future<(int, int)> importDrafts({
  required String moduleId,
  required List<ImportDraft> drafts,
  void Function(int imported)? onProgress,
}) async {
  final db = Supabase.instance.client;
  var imported = 0;
  var errors = 0;
  for (final draft in drafts) {
    try {
      final artifact = await createArtifact(
        moduleId: moduleId,
        type: draft.type,
        title: draft.title,
        priority: draft.priority,
      );
      if (draft.description != null) {
        await updateArtifact(artifact.id, {'description': draft.description});
      }
      if (draft.steps.isNotEmpty) {
        await db.from('steps').insert([
          for (var i = 0; i < draft.steps.length; i++)
            {
              'artifact_id': artifact.id,
              'position': i,
              'action': draft.steps[i].$1,
              if (draft.steps[i].$2.isNotEmpty)
                'expected_result': draft.steps[i].$2,
            },
        ]);
      }
      if (draft.items.isNotEmpty) {
        await db.from('checklist_items').insert([
          for (var i = 0; i < draft.items.length; i++)
            {
              'artifact_id': artifact.id,
              'position': i,
              'content': draft.items[i],
            },
        ]);
      }
      imported++;
    } catch (_) {
      errors++;
    }
    onProgress?.call(imported);
  }
  return (imported, errors);
}
