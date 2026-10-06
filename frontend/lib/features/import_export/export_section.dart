import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets.dart';
import '../tree/tree_controller.dart';
import 'export_service.dart';

/// Блок кнопок экспорта проекта и модуля в JSON/Excel.
class ExportSection extends ConsumerWidget {
  const ExportSection({super.key, required this.project, required this.module});

  final Project? project;
  final ModuleNode? module;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton(
          onPressed: project == null
              ? null
              : () => _guard(context, () => exportJson(
                    fileName: 'casenest-${project!.name}',
                    projectId: project!.id,
                    scopeInfo: {'project': project!.name},
                  )),
          child: const Text('Проект → JSON'),
        ),
        OutlinedButton(
          onPressed: project == null
              ? null
              : () => _guard(
                  context, () => exportExcel(fileName: 'casenest-${project!.name}', projectId: project!.id)),
          child: const Text('Проект → Excel'),
        ),
        OutlinedButton(
          onPressed: module == null
              ? null
              : () => _guard(context, () => exportJson(
                    fileName: 'casenest-module',
                    moduleId: module!.id,
                    scopeInfo: {'module': module!.name},
                  )),
          child: const Text('Модуль → JSON'),
        ),
        OutlinedButton(
          onPressed: module == null
              ? null
              : () => _guard(context,
                  () => exportExcel(fileName: 'casenest-module', moduleId: module!.id)),
          child: const Text('Модуль → Excel'),
        ),
      ],
    );
  }

  Future<void> _guard(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
      if (context.mounted) {
        showSnack(context, 'Файл сформирован, проверьте загрузки браузера');
      }
    } catch (e) {
      if (context.mounted) {
        showSnack(context, 'Ошибка экспорта: $e', error: true);
      }
    }
  }
}
