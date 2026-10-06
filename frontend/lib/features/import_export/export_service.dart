import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

/// Скачивание файла в браузере через Blob + Anchor.
void downloadBytes(String fileName, Uint8List bytes, String mime) {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: mime),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  anchor.click();
  web.URL.revokeObjectURL(url);
}

Future<Map<String, dynamic>> _collect({
  String? moduleId,
  String? projectId,
}) async {
  final db = Supabase.instance.client;
  var artifacts = db.from('artifacts').select();
  if (moduleId != null) {
    artifacts = artifacts.eq('module_id', moduleId);
  } else {
    final modules = await db
        .from('modules')
        .select('id')
        .eq('project_id', projectId!);
    final ids = modules.map<String>((m) => m['id'] as String).toList();
    artifacts = ids.isEmpty
        ? artifacts.eq('id', '')
        : artifacts.inFilter('module_id', ids);
  }
  final artifactRows = await artifacts;
  final artifactIds =
      artifactRows.map<String>((a) => a['id'] as String).toList();

  final steps = artifactIds.isEmpty
      ? <Map<String, dynamic>>[]
      : await db.from('steps').select().inFilter('artifact_id', artifactIds);
  final items = artifactIds.isEmpty
      ? <Map<String, dynamic>>[]
      : await db
          .from('checklist_items')
          .select()
          .inFilter('artifact_id', artifactIds);
  final links = artifactIds.isEmpty
      ? <Map<String, dynamic>>[]
      : await db
          .from('artifact_tags')
          .select('artifact_id, tag:tags(id, name)')
          .inFilter('artifact_id', artifactIds);

  return {
    'artifacts': artifactRows,
    'steps': steps,
    'checklist_items': items,
    'artifact_tags': links,
  };
}

/// Экспорт в JSON (модуль или проект).
Future<void> exportJson({
  required String fileName,
  String? moduleId,
  String? projectId,
  Map<String, dynamic>? scopeInfo,
}) async {
  final data = await _collect(moduleId: moduleId, projectId: projectId);
  final payload = {...?scopeInfo, ...data};
  final bytes = Uint8List.fromList(
    utf8.encode(const JsonEncoder.withIndent('  ').convert(payload)),
  );
  downloadBytes('$fileName.json', bytes, 'application/json');
}

/// Экспорт в Excel (модуль или проект): листы «Артефакты», «Шаги», «Пункты».
Future<void> exportExcel({
  required String fileName,
  String? moduleId,
  String? projectId,
  Map<String, String> Function()? nameLookup,
}) async {
  final data = await _collect(moduleId: moduleId, projectId: projectId);
  final artifacts =
      (data['artifacts'] as List).cast<Map<String, dynamic>>();
  final steps = (data['steps'] as List).cast<Map<String, dynamic>>();
  final items =
      (data['checklist_items'] as List).cast<Map<String, dynamic>>();

  final excel = xl.Excel.createExcel();
  final titles = {
    for (final a in artifacts) a['id'] as String: a['title'] as String? ?? '',
  };

  final sheet = excel.sheets[excel.getDefaultSheet() as String]!;
  sheet.appendRow([
    xl.TextCellValue('Название'),
    xl.TextCellValue('Тип'),
    xl.TextCellValue('Приоритет'),
    xl.TextCellValue('Статус'),
    xl.TextCellValue('Описание'),
  ]);
  for (final a in artifacts) {
    sheet.appendRow([
      xl.TextCellValue(a['title'] as String? ?? ''),
      xl.TextCellValue(a['type'] as String? ?? ''),
      xl.TextCellValue(a['priority'] as String? ?? ''),
      xl.TextCellValue(a['status'] as String? ?? ''),
      xl.TextCellValue(a['description'] as String? ?? ''),
    ]);
  }

  final stepsSheet = excel['Шаги'];
  stepsSheet.appendRow([
    xl.TextCellValue('Артефакт'),
    xl.TextCellValue('№'),
    xl.TextCellValue('Действие'),
    xl.TextCellValue('Ожидаемый результат'),
  ]);
  for (final s in steps) {
    stepsSheet.appendRow([
      xl.TextCellValue(titles[s['artifact_id'] as String] ?? ''),
      xl.IntCellValue(s['position'] as int? ?? 0),
      xl.TextCellValue(s['action'] as String? ?? ''),
      xl.TextCellValue(s['expected_result'] as String? ?? ''),
    ]);
  }

  final itemsSheet = excel['Пункты'];
  itemsSheet.appendRow([
    xl.TextCellValue('Артефакт'),
    xl.TextCellValue('№'),
    xl.TextCellValue('Пункт'),
  ]);
  for (final i in items) {
    itemsSheet.appendRow([
      xl.TextCellValue(titles[i['artifact_id'] as String] ?? ''),
      xl.IntCellValue(i['position'] as int? ?? 0),
      xl.TextCellValue(i['content'] as String? ?? ''),
    ]);
  }

  final bytes = Uint8List.fromList(excel.save()!);
  downloadBytes('$fileName.xlsx', bytes,
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
}

/// CSV-шаблон для импорта.
void downloadImportTemplate() {
  const header = 'Название,Тип,Приоритет,Описание,Действие,Ожидаемый результат,Пункт';
  const rows = [
    'Вход по паролю,test_case,high,Проверка входа,Открыть страницу входа,Форма отображается,',
    'Вход по паролю,test_case,, ,Ввести верный пароль и нажать Войти,Пользователь вошёл в систему,',
    'Смоук главной,,, ,,,,,Главная открывается без ошибок',
  ];
  final bytes = Uint8List.fromList(utf8.encode('$header\n${rows.join('\n')}'));
  downloadBytes('casenest-import-template.csv', bytes, 'text/csv');
}
