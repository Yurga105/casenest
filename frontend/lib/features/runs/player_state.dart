/// Состояние сессии прохождения прогона в Test Player (W1-7, US-05) —
/// чистая логика без Flutter/Supabase, покрывается юнит-тестами
/// (`player_state_test.dart`).
///
/// - Отметки шагов считаются на клиенте (микрорешение 3 w1-plan):
///   авто-статус кейса = worst-of отметок (D2), ручной override сильнее.
/// - Отметки переживают листание кейсов (хранятся по item id) — «прервал
///   кейс, вернулся позже» не теряет прогресса.
/// - Resume (US-05): сессия открывается на первом элементе без актуального
///   результата — «продолжаю с незавершённого кейса» после закрытия браузера.
library;

import 'models_runs.dart';

class PlayerSession {
  PlayerSession({
    required this.items,
    required Map<String, RunResult?> latestByItem,
    String? startItemId,
  })  : index = _resumeIndex(items, latestByItem, startItemId),
        _latest = latestByItem;

  final List<RunItem> items;

  /// Актуальные результаты на момент открытия (D1: перезапись до done —
  /// новая строка; после фиксации обновляет страница, не сессия).
  final Map<String, RunResult?> _latest;

  /// Индекс текущего кейса (0…items.length-1).
  int index;

  /// Отметки шагов: item id → (позиция шага → статус).
  final Map<String, Map<int, ResultStatus>> _marks = {};

  /// Активный шаг кейса (0…steps.length): длина = «все отмечены, дальше
  /// хоткеи P/F/B/S фиксируют кейс с override» (US-05).
  final Map<String, int> _cursors = {};

  /// Ручной override статуса кейса (D2) — сильнее worst-of шагов.
  final Map<String, ResultStatus> _overrides = {};

  RunItem get current => items[index];
  bool get isLast => index == items.length - 1;

  RunResult? latest(String itemId) => _latest[itemId];

  /// Число перепроверок элемента = всех результатов; бейдж «перепроверено
  /// ×N» при N > 1 (D1). Сессия знает только актуальный — полный счётчик
  /// показывает страница по RunDetail.
  int cursor(String itemId) => _cursors[itemId] ?? 0;

  RunItem _item(String itemId) =>
      items.firstWhere((i) => i.id == itemId, orElse: () => current);

  void setCursor(String itemId, int value) {
    final steps = _item(itemId).steps.length;
    _cursors[itemId] = value.clamp(0, steps);
  }

  /// Есть ли активный (неотмеченный) шаг — можно ли отметить хоткеем/кнопкой.
  bool get canMarkStep => cursor(current.id) < current.steps.length;

  /// Отметить активный шаг и сдвинуть курсор. false — активного шага нет
  /// (все отмечены / кейс без шагов): вызывающий код открывает фиксацию.
  bool markCurrentStep(ResultStatus status) {
    final item = current;
    final pos = cursor(item.id);
    if (pos >= item.steps.length) return false;
    _marks.putIfAbsent(item.id, () => {})[pos] = status;
    _cursors[item.id] = pos + 1;
    return true;
  }

  void clearMarks(String itemId) {
    _marks.remove(itemId);
    _cursors[itemId] = 0;
  }

  Map<int, ResultStatus> marks(String itemId) => _marks[itemId] ?? const {};

  ResultStatus? markOf(String itemId, int step) => _marks[itemId]?[step];

  /// Авто-статус кейса = worst-of отметок шагов (D2); null — шаги не отмечены.
  ResultStatus? autoStatus(String itemId) =>
      ResultStatus.worstOf(marks(itemId).values);

  bool allStepsMarked(String itemId) {
    final item = _item(itemId);
    if (item.steps.isEmpty) return true;
    return marks(itemId).length >= item.steps.length;
  }

  /// Статус, который предлагается в диалоге фиксации: override > worst-of
  /// отметок > pass (минимальный повод открыть диалог и выбрать руками).
  ResultStatus proposedStatus(String itemId) =>
      _overrides[itemId] ?? autoStatus(itemId) ?? ResultStatus.pass;

  void setOverride(String itemId, ResultStatus? status) {
    if (status == null) {
      _overrides.remove(itemId);
    } else {
      _overrides[itemId] = status;
    }
  }

  /// Все ли шаги кейса отмечены pass (подсказка «готов к фиксации»).
  bool isCleanPass(String itemId) {
    final m = marks(itemId);
    return m.isNotEmpty && m.values.every((s) => s == ResultStatus.pass);
  }

  /// Переход: вперёд/назад по кейсам, отметки сохраняются.
  void move(int delta) => index = (index + delta).clamp(0, items.length - 1);

  /// Первый элемент без актуального результата (resume, US-05); null — все
  /// пройдены (кроме [exceptId] — его только что зафиксировали).
  int? nextUnfinishedIndex({String? exceptId}) {
    for (var i = 0; i < items.length; i++) {
      if (items[i].id == exceptId) continue;
      if (_latest[items[i].id] == null) return i;
    }
    return null;
  }

  /// Старт с явно указанного элемента (тап по строке таблицы прогона),
  /// иначе первый без результата; если все пройдены — последний.
  static int _resumeIndex(
    List<RunItem> items,
    Map<String, RunResult?> latest,
    String? startItemId,
  ) {
    if (startItemId != null) {
      final i = items.indexWhere((it) => it.id == startItemId);
      if (i >= 0) return i;
    }
    final unfinished = items.indexWhere((it) => latest[it.id] == null);
    return unfinished >= 0 ? unfinished : items.length - 1;
  }
}
