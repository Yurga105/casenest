import 'package:flutter/material.dart';

import 'models_runs.dart';

/// Результат диалога запуска прогона (W1-6): выбранная конфигурация
/// (null = без конфигурации) и название (пустое — RPC подставит дефолт:
/// «Прогон: <план>» / ад-хок по дате).
typedef RunLaunchChoice = ({String? configId, String title});

/// Диалог «Запуск прогона» (US-01/02): общий для ад-хока (`artifactTitles` —
/// отмеченные кейсы) и прогона из плана (`planTitle`). Сам RPC не вызывает —
/// источник данных (артефакты или план) знает вызывающий код.
Future<RunLaunchChoice?> showRunLaunchDialog(
  BuildContext context, {
  required List<Configuration> configs,
  String? planTitle,
  List<String> artifactTitles = const [],
}) {
  return showDialog<RunLaunchChoice>(
    context: context,
    builder: (context) => _RunLaunchDialog(
      configs: configs,
      planTitle: planTitle,
      artifactTitles: artifactTitles,
    ),
  );
}

class _RunLaunchDialog extends StatefulWidget {
  const _RunLaunchDialog({
    required this.configs,
    this.planTitle,
    this.artifactTitles = const [],
  });

  final List<Configuration> configs;
  final String? planTitle;
  final List<String> artifactTitles;

  @override
  State<_RunLaunchDialog> createState() => _RunLaunchDialogState();
}

class _RunLaunchDialogState extends State<_RunLaunchDialog> {
  /// Контроллер живёт в State и освобождается в dispose — доигрывающая
  /// анимация закрытия диалога не цепляется к dispose'нутому контроллеру
  /// (регресс из _PromptDialog).
  late final TextEditingController _title = TextEditingController();
  String? _configId;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final adHoc = widget.planTitle == null;
    final preview = widget.artifactTitles.take(3).toList();
    final rest = widget.artifactTitles.length - preview.length;
    return AlertDialog(
      title: const Text('Запуск прогона'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  adHoc ? Icons.bolt_outlined : Icons.playlist_play_outlined,
                ),
                title: Text(adHoc
                    ? 'Ад-хок: ${widget.artifactTitles.length} кейс(ов)'
                    : 'План: ${widget.planTitle}'),
                subtitle: adHoc && preview.isNotEmpty
                    ? Text(
                        [...preview, if (rest > 0) '… ещё $rest']
                            .join(', '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _configId,
                decoration: const InputDecoration(
                  labelText: 'Конфигурация',
                  helperText: 'Окружение прогона — разделяет результаты '
                      '(US-02); можно оставить пустым',
                ),
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('— Без конфигурации —'),
                  ),
                  for (final c in widget.configs)
                    DropdownMenuItem<String>(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() => _configId = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _title,
                decoration: InputDecoration(
                  labelText: 'Название (необязательно)',
                  hintText: adHoc
                      ? 'например, Смоук перед релизом'
                      : 'Прогон: ${widget.planTitle}',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.play_arrow),
          label: const Text('Запустить'),
          onPressed: () => Navigator.of(context).pop(
                (configId: _configId, title: _title.text.trim()),
              ),
        ),
      ],
    );
  }
}
