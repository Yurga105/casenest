import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../tree/tree_controller.dart';
import 'artifacts_controller.dart';

/// Панель поиска и фильтров над списком артефактов.
class ArtifactFiltersBar extends ConsumerStatefulWidget {
  const ArtifactFiltersBar({super.key, required this.moduleId});

  final String moduleId;

  @override
  ConsumerState<ArtifactFiltersBar> createState() =>
      _ArtifactFiltersBarState();
}

class _ArtifactFiltersBarState extends ConsumerState<ArtifactFiltersBar> {
  final TextEditingController _search = TextEditingController();
  String? _syncedModuleId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_syncedModuleId != widget.moduleId) {
      _syncedModuleId = widget.moduleId;
      _search.text = ref
          .read(artifactsProvider(widget.moduleId).notifier)
          .filters
          .query;
    }
    final controller = ref.read(artifactsProvider(widget.moduleId).notifier);
    final filters = controller.filters;
    final membership = ref.watch(currentMembershipProvider)!;
    final tags = ref.watch(tagsProvider(membership.clientId));
    final tagList = tags.valueOrNull ?? const <Tag>[];
    // Тег прошлого клиента может остаться в фильтре после смены клиента:
    // если его нет в текущем словаре — не показываем его в dropdown
    // (иначе assert «value must be in items») и гасим фильтр посткадрово,
    // но только когда словарь тегов реально загружен (пустой список при
    // загрузке — не повод сбрасывать фильтр).
    final staleTag = tags.hasValue &&
        filters.tagId != null &&
        !tagList.any((t) => t.id == filters.tagId);
    if (staleTag && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          controller.setFilters(filters.copyWith(tagId: null));
        }
      });
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 260,
            child: TextField(
              controller: _search,
              onChanged: (value) =>
                  controller.setFilters(filters.copyWith(query: value)),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Поиск по названию и описанию',
              ),
            ),
          ),
          DropdownButton<ArtifactType?>(
            value: filters.type,
            hint: const Text('Тип'),
            items: const [
              DropdownMenuItem(value: null, child: Text('Все типы')),
              DropdownMenuItem(
                  value: ArtifactType.testCase, child: Text('Тест-кейсы')),
              DropdownMenuItem(
                  value: ArtifactType.checklist, child: Text('Чек-листы')),
            ],
            onChanged: (value) =>
                controller.setFilters(filters.copyWith(type: value)),
          ),
          DropdownButton<Priority?>(
            value: filters.priority,
            hint: const Text('Приоритет'),
            items: [
              const DropdownMenuItem(
                  value: null, child: Text('Все приоритеты')),
              for (final p in Priority.values)
                DropdownMenuItem(value: p, child: Text(p.label)),
            ],
            onChanged: (value) =>
                controller.setFilters(filters.copyWith(priority: value)),
          ),
          DropdownButton<String?>(
            value:
                tagList.any((t) => t.id == filters.tagId) ? filters.tagId : null,
            hint: const Text('Тег'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Все теги')),
              for (final t in tagList)
                DropdownMenuItem(value: t.id, child: Text(t.name)),
            ],
            onChanged: (value) =>
                controller.setFilters(filters.copyWith(tagId: value)),
          ),
          if (filters.isNotEmpty)
            IconButton(
              tooltip: 'Сбросить фильтры',
              icon: const Icon(Icons.filter_alt_off_outlined),
              onPressed: () {
                _search.clear();
                controller.setFilters(ArtifactFilters());
              },
            ),
        ],
      ),
    );
  }
}
