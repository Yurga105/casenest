import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets.dart';
import '../artifacts/artifacts_controller.dart';
import '../tree/tree_controller.dart';
import 'export_section.dart';
import 'export_service.dart';
import 'import_actions.dart';
import 'import_parser.dart';

class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key});

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  Project? _project;
  ModuleNode? _module;
  List<ImportDraft>? _drafts;
  String? _fileName;
  bool _busy = false;
  int _done = 0;

  @override
  Widget build(BuildContext context) {
    final membership = ref.watch(currentMembershipProvider)!;
    final projects = ref.watch(projectsProvider(membership.clientId));
    final canWrite = membership.role.canWriteArtifacts;

    return Scaffold(
      appBar: AppBar(title: const Text('Импорт / Экспорт')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Импорт из Excel/CSV',
              style: Theme.of(context).textTheme.titleMedium),
          const Text(
            'Колонки: Название*, Тип, Приоритет, Описание, Действие, '
            'Ожидаемый результат, Пункт. Одинаковые названия подряд '
            'объединяются в один артефакт.',
          ),
          const SizedBox(height: 8),
          projects.when(
            loading: () => const CircularProgressIndicator(),
            error: (e, _) => Text('Ошибка: $e'),
            data: (items) {
              // Смена клиента перечитывает проекты: выбранный проект может
              // исчезнуть из списка — тогда DropdownButton с устаревшим
              // value падает с assert. Гасим выбор в UI и чистим состояние
              // посткадровым колбэком.
              if (_project != null &&
                  !items.any((p) => p.id == _project!.id) &&
                  mounted) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    setState(() {
                      _project = null;
                      _module = null;
                    });
                  }
                });
              }
              final valid =
                  _project != null && items.any((p) => p.id == _project!.id);
              return DropdownButton<Project>(
                value: valid ? _project : null,
                hint: const Text('Проект'),
                items: [
                  for (final p in items)
                    DropdownMenuItem(value: p, child: Text(p.name)),
                ],
                onChanged: (value) =>
                    setState(() { _project = value; _module = null; }),
              );
            },
          ),
          if (_project != null) _moduleDropdown(),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.upload_file),
              label: const Text('Выбрать файл (.xlsx / .csv)'),
              onPressed: canWrite && _module != null && !_busy ? _pickFile : null,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Шаблон CSV'),
              onPressed: downloadImportTemplate,
            ),
          ]),
          if (_fileName != null) ...[
            const SizedBox(height: 12),
            Text('Файл: $_fileName (${_drafts?.length ?? 0})'),
            ...?_drafts?.take(30).map((d) => ListTile(
                  dense: true,
                  leading: Icon(d.type == ArtifactType.testCase
                      ? Icons.fact_check_outlined
                      : Icons.checklist_outlined),
                  title: Text(d.title),
                  subtitle: Text(
                      '${d.priority.label}; шагов: ${d.steps.length}, пунктов: ${d.items.length}'),
                )),
            const SizedBox(height: 8),
            if (_busy)
              LinearProgressIndicator(
                  value: _drafts == null || _drafts!.isEmpty
                      ? null
                      : _done / _drafts!.length)
            else
              FilledButton.icon(
                icon: const Icon(Icons.cloud_upload),
                label: const Text('Импортировать'),
                onPressed: canWrite && _module != null ? _import : null,
              ),
          ],
          const Divider(height: 32),
          Text('Экспорт', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ExportSection(project: _project, module: _module),
        ],
      ),
    );
  }

  Widget _moduleDropdown() {
    final modules = ref.watch(modulesProvider(_project!.id));
    return modules.when(
      loading: () => const CircularProgressIndicator(),
      error: (e, _) => Text('Ошибка: $e'),
      data: (items) => DropdownButton<ModuleNode>(
        value: _module,
        hint: const Text('Модуль для импорта'),
        items: [
          for (final m in items)
            DropdownMenuItem(value: m, child: Text(m.name)),
        ],
        onChanged: (value) => setState(() => _module = value),
      ),
    );
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      withData: true,
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
    );
    final file = result?.files.single;
    if (file == null || file.bytes == null) return;
    try {
      final drafts = parseImportTable(parseImportFile(file.name, file.bytes!));
      setState(() {
        _fileName = file.name;
        _drafts = drafts;
        _done = 0;
      });
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось разобрать файл: $e', error: true);
      }
    }
  }

  Future<void> _import() async {
    final drafts = _drafts;
    final moduleId = _module?.id;
    if (drafts == null || moduleId == null) return;
    if (drafts.length > 5000) {
      showSnack(context, 'Слишком большой файл: лимит 5000 артефактов',
          error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final (imported, errors) = await importDrafts(
        moduleId: moduleId,
        drafts: drafts,
        onProgress: (value) {
          if (mounted) setState(() => _done = value);
        },
      );
      ref.invalidate(artifactsProvider(moduleId));
      if (mounted) {
        showSnack(context,
            'Готово: $imported из ${drafts.length}${errors == 0 ? '' : ', ошибок: $errors'}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
