# Схема БД

Postgres (Supabase). Миграции: `supabase/migrations/`, демо-данные: `supabase/seed/`.

## Иерархия

```
clients ──< projects ──< modules (дерево, parent_module_id)
 │             │             └──< artifacts ──< steps            (type = test_case)
 │             │                         │      └──< checklist_items (type = checklist)
 │             │                         └──< artifact_tags >── tags
 │             ├──< milestones (W1) ←── run_plans.milestone_id
 │             ├──< run_plans (W1) ──< run_plan_includes / run_plan_filters
 │             └──< test_runs (W1) ──< run_items ──< run_results
 │                   (test_runs ← run_plans (set null), ← configurations (restrict))
 ├──< configurations (W1: словарь «ОС × браузер», unique(client_id, name))
 ├──< client_members >── auth.users (роли: admin/manager/tester/viewer)
 ├──< tags
 └── profiles (копия email из auth.users)
audit_log (денормализованный client_id, без FK — переживает удаление клиента)
```

## Таблицы

| Таблица | Ключевое |
|---|---|
| `clients` | тенант; `archived_at` — мягкое архивирование |
| `projects` | `unique(client_id, name)` |
| `modules` | дерево (adjacency list), `position` для порядка; удаление родителя каскадно удаляет поддерево |
| `artifacts` | `type in (test_case, checklist)`, `priority in (critical, high, medium, low)`, `status in (draft, active, deprecated)`; `updated_at` поддерживается триггером `set_updated_at` |
| `steps` | шаги кейса: `action` + `expected_result`, порядок `position` |
| `checklist_items` | пункты чек-листа: `content`, порядок `position` |
| `tags` / `artifact_tags` | теги уникальны в клиенте; связь многие-ко-многим |
| `client_members` | PK `(client_id, user_id)`, `role` |
| `profiles` | id + email + ФИО; наполняется триггером `on_auth_user_created` |
| `audit_log` | кто/когда/что; см. ниже |
| `run_plans` | W1: план прогонов; статичная выборка (`run_plan_includes`) ∪ динамические фильтры (`run_plan_filters`); `milestone_id?`, `status in (draft/active/archived)` |
| `run_plan_includes` | W1: выбор плана — модуль (с поддеревом)/артефакт/тег; полиморфная ссылка `include_type`+`include_id` (без FK), цельность проверяет RPC (W1-3) |
| `run_plan_filters` | W1: одна строка = один JSONB-фильтр (теги/приоритет/модуль/«обновлён за N дней»); результаты объединяются при старте прогона |
| `configurations` | W1: словарь клиента («Chrome 120 / Win 11»); `unique(client_id, name)`; нельзя удалить, пока на неё есть прогоны |
| `test_runs` | W1: прогон; `project_id` обязателен и для ад-хока, `plan_id?` (`on delete set null` — история живёт на снапшотах), `config_id?` (`on delete restrict`), `status in (draft/running/done)`, создаётся сразу `running` |
| `run_items` | W1: снапшот строки прогона (`title_snapshot`, `steps_snapshot` jsonb — шаги кейса или пункты чек-листа); `artifact_id` → `set null` при удалении кейса; `assignee_id?`, `estimated_min?` |
| `run_results` | W1: результат `pass/fail/blocked/skip`, `executed_by/executed_at`; без UNIQUE — перезапись до `done` новой строкой (ADR-0006 D1), актуальный = последний по `executed_at` |
| `milestones` | W1: веха проекта (`title`, `due_date`); привязка планов — `run_plans.milestone_id` |

Во все таблицы дерева ниже `projects` (`modules`, `artifacts`, `steps`, `checklist_items`, `artifact_tags`) денормализован `client_id` — для аудита каскадных удалений (бэклог 010, миграция `20260101000021`): заполняется триггером `fill_client_id`, FK на `clients` намеренно нет. `audit_row_change` берёт `client_id` из самой строки, поэтому каскады любого уровня аудитируются корректно.

Таблицы W1 (миграция `20260101000030`) следуют тому же приёму: `client_id` заполняет триггер `fill_client_id_runs` (по цепочке `projects → run_plans → test_runs → run_items → run_results`), FK на `clients` нет. Исключение — `configurations`: там `client_id` естественный владелец (FK на `clients`, задаётся приложением, как в `projects`).

## Поиск

- GIN-индексы pg_trgm по `artifacts.title` и `coalesce(description, '')` — быстрый `ILIKE '%…%'` поиск.
- Поиск артефактов через PostgREST: `or=(title.ilike.*q*,description.ilike.*q*)`.

## RLS-модель

- Все таблицы с данными клиентов — `enable row level security`, клиентские роли (`anon`/`authenticated`) не имеют прямых обходов.
- Чтение — любой участник клиента; запись — по матрице из `docs/roles.md`.
- Политики вызывают security-definer хелперы `user_client_role*` обёрнуто: `(select fn(col))` — один вызов на запрос.
- `audit_log`: select — участникам клиента; вставка/правка отозваны у `anon`/`authenticated`, пишет только триггер от лица владельца функции.
- Таблицы W1 (прогоны): RLS включён с миграции `20260101000030` (deny-all); политики по матрице ADR-0006 (D6) — миграция `20260101000031` (W1-2): чтение — участникам клиента; создание планов/прогонов/конфигураций — tester/manager; вехи, закрытие прогона, назначение исполнителей — manager (создатель ад-хока может закрыть свой прогон); фиксация результатов — tester (`executed_by = auth.uid()`); после `status = done` история неизменяема (D1 — хелперы `run_is_open`/`run_item_is_open`); поколоночно — грантами: `test_runs` update только `status`, `run_items` — только `assignee_id`/`estimated_min`. Правка планов (title/статус/веха) и удаление строк выборки `run_plan_includes`/`run_plan_filters` — tester/manager (миграция `20260101000033`, W1-5); удаление самих планов осталось запрещено (default-deny), поколоночно `run_plans` — только `title`/`status`/`milestone_id`.

## RPC прогонов (W1-3, миграция `20260101000032`)

Пишущие RPC — `security definer` + `set search_path = public`; execute отозван у `public`/`anon`, выдан `authenticated` (проверки роли и клиента — внутри функций):

- `create_test_run(p_project_id, p_plan_id?, p_artifact_ids?, p_config_id?, p_title?) → run_id` — создаёт прогон (`running`) и в одной транзакции материализует `run_items`: ад-хок-выборка (в порядке отметки) ∪ план — выборка плана посчитана общим ядром `plan_selection` (миграция `20260101000033`). Проверяет роль (tester/manager) и принадлежность плана/конфигурации/артефактов проекту; пустая выборка → exception «Фильтр не вернул кейсов» (US-03). `steps_snapshot` — единый формат (микрорешение 4): `[{kind:'step', position, action, expected_result}]` / `[{kind:'check', position, content}]`.
- `bulk_set_results(p_run_id, p_item_ids[], p_status, p_comment?, p_actual_min?) → affected` — tester (D6); атомарно: чужой/несуществующий элемент откатывает всю пачку (US-06); `executed_at = clock_timestamp()` (now() в одной транзакции дал бы равные метки истории); аудит — **одна** запись с `affected_rows` (микрорешение 2).
- `bulk_reassign(p_run_id, p_item_ids[], p_assignee_id?) → affected` — manager (D6); исполнитель — только tester/manager клиента, `null` снимает назначение; уже назначенные не трогаются (честный `affected`); аудит — штатным триггером `run_items`.
- `resolve_run_filters(project, jsonb)` — переиспользуемое ядро JSONB-фильтров (D5, переиспользуется в W3 — импорт CI): ключи `tag_ids`/`tag_names`/`priority`/`status`/`module_ids` (включая поддерево)/`updated_within_days`; AND внутри одного фильтра, UNION между строками `run_plan_filters` и с `run_plan_includes`; неизвестный ключ и мусорные значения → exception; теги/модули ограничены клиентом проекта.
- `preview_run_selection(project, filter?, artifact_ids?, plan?)` — dry-run выборки для предпросмотра планов (W1-5); `plan` — выборка целого плана через `plan_selection` (миграция `20260101000033`): предпросмотр совпадает с материализацией прогона; security invoker — под RLS вызывающего, чужие сущности не видны.
- `plan_selection(plan)` — выборка плана: includes (модуль-поддерево ∪ артефакт ∪ тег) ∪ все строки `run_plan_filters`; общее ядро `create_test_run` и `preview_run_selection` (миграция `20260101000033`); security invoker.
- `plan_artifact_status(plan, artifact)` — сводный worst-of актуальных результатов всех прогонов плана: fail > blocked > skip > pass, `null` — результатов нет (US-02, D2); security invoker.

Триггер `artifacts_block_delete_in_active_run` (before delete on `artifacts`): удаление кейса в прогоне со статусом ≠ done → exception «Кейс участвует в активном прогоне» (US-04); после done — удаление разрешено, `run_items.artifact_id → null` (set null), снапшоты и история сохраняются.


## Аудит

Триггер `audit_row_change` (security definer) на таблицах: clients, projects, modules, artifacts, steps, checklist_items, tags, artifact_tags, client_members; W1 (миграция `20260101000030`): configurations, milestones, run_plans, run_plan_includes, run_plan_filters, test_runs, run_items. **`run_results` — намеренно без аудит-триггера:** фиксации высокочастотны, их пишет RPC одной записью на операцию с `affected_rows` (W1-3, микрорешение 2 из `docs/w1-plan.md`).

- `insert`/`delete` — полный снимок строки в `changed_data`.
- `update` — diff `{"old": {...}, "new": {...}}` только по изменившимся колонкам (`updated_at` исключён).
- `client_id` берётся из самой строки (денормализация `fill_client_id*`, миграции `20260101000021`/`20260101000030`); `record_id` — для составных PK «старшая» часть (`artifact_id`, `user_id`), иначе `id`.
- `client_id` в `audit_log` — без FK: журнал сохраняется и после удаления клиента.

## Расширения

- `pgcrypto` (генерация uuid, bcrypt для seed-пользователей)
- `pg_trgm` (поиск)
