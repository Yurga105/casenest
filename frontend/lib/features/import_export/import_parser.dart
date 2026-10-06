import '../artifacts/models.dart';

/// Черновик артефакта, собранный из строк таблицы импорта.
class ImportDraft {
  ImportDraft({
    required this.title,
    required this.type,
    required this.priority,
    this.description,
  });

  final String title;
  ArtifactType type;
  Priority priority;
  String? description;
  final List<(String, String)> steps = [];
  final List<String> items = [];
}

/// Преобразует таблицу (первая строка может быть заголовком) в черновики.
/// Строки с одинаковым названием подряд объединяются в один артефакт:
/// колонка «Действие» наполняет шаги, «Пункт» — пункты чек-листа.
List<ImportDraft> parseImportTable(List<List<String>> table) {
  if (table.isEmpty) return [];
  final header =
      table.first.map((c) => c.toLowerCase().trim()).toList(growable: false);

  int idx(List<String> names) {
    for (final name in names) {
      final i = header.indexOf(name);
      if (i >= 0) return i;
    }
    return -1;
  }

  final iTitle = idx(['название', 'title']);
  final iType = idx(['тип', 'type']);
  final iPriority = idx(['приоритет', 'priority']);
  final iDesc = idx(['описание', 'description']);
  final iAction = idx(['действие', 'шаг', 'action']);
  final iExpected = idx(['ожидаемый', 'expected']);
  final iItem = idx(['пункт', 'чек', 'item']);
  final hasHeader = iTitle >= 0;
  final t = iTitle < 0 ? 0 : iTitle;
  final dataRows = hasHeader ? table.sublist(1) : table;

  ArtifactType parseType(String raw) {
    final r = raw.toLowerCase();
    return r.contains('чек') || r.contains('check')
        ? ArtifactType.checklist
        : ArtifactType.testCase;
  }

  Priority parsePriority(String raw) {
    final r = raw.toLowerCase();
    if (r.contains('крит') || r.contains('critical')) return Priority.critical;
    if (r.contains('выс') || r.contains('high')) return Priority.high;
    if (r.contains('низ') || r.contains('low')) return Priority.low;
    return Priority.medium;
  }

  final drafts = <ImportDraft>[];
  for (final row in dataRows) {
    String cell(int i) => i >= 0 && i < row.length ? row[i].trim() : '';
    final title = cell(t);
    if (title.isEmpty) continue;
    final isContinuation = drafts.isNotEmpty && drafts.last.title == title;
    final draft = isContinuation
        ? drafts.last
        : () {
            final d = ImportDraft(
              title: title,
              type:
                  iType >= 0 ? parseType(cell(iType)) : ArtifactType.testCase,
              priority: iPriority >= 0
                  ? parsePriority(cell(iPriority))
                  : Priority.medium,
              description:
                  iDesc >= 0 && cell(iDesc).isNotEmpty ? cell(iDesc) : null,
            );
            drafts.add(d);
            return d;
          }();

    final action = cell(iAction);
    final expected = cell(iExpected);
    final item = cell(iItem);
    if (action.isNotEmpty) draft.steps.add((action, expected));
    if (item.isNotEmpty) draft.items.add(item);
  }

  // Тип не указан явно — выводим по содержимому.
  if (iType < 0) {
    for (final d in drafts) {
      d.type = d.steps.isNotEmpty
          ? ArtifactType.testCase
          : d.items.isNotEmpty
              ? ArtifactType.checklist
              : ArtifactType.testCase;
    }
  }
  return drafts;
}
