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
- Таблицы W1 (прогоны): RLS включён с миграции `20260101000030` (deny-all); политики по матрице ADR-0006 (D6) — миграция `20260101000031` (W1-2): чтение — участникам клиента; создание планов/прогонов/конфигураций — tester/manager; вехи, закрытие прогона, назначение исполнителей — manager (создатель ад-хока может закрыть свой прогон); фиксация результатов — tester (`executed_by = auth.uid()`); после `status = done` история неизменяема (D1 — хелперы `run_is_open`/`run_item_is_open`); поколоночно — грантами: `test_runs` update только `status`, `run_items` — только `assignee_id`/`estimated_min`.

## Аудит

Триггер `audit_row_change` (security definer) на таблицах: clients, projects, modules, artifacts, steps, checklist_items, tags, artifact_tags, client_members; W1 (миграция `20260101000030`): configurations, milestones, run_plans, run_plan_includes, run_plan_filters, test_runs, run_items. **`run_results` — намеренно без аудит-триггера:** фиксации высокочастотны, их пишет RPC одной записью на операцию с `affected_rows` (W1-3, микрорешение 2 из `docs/w1-plan.md`).

- `insert`/`delete` — полный снимок строки в `changed_data`.
- `update` — diff `{"old": {...}, "new": {...}}` только по изменившимся колонкам (`updated_at` исключён).
- `client_id` берётся из самой строки (денормализация `fill_client_id*`, миграции `20260101000021`/`20260101000030`); `record_id` — для составных PK «старшая» часть (`artifact_id`, `user_id`), иначе `id`.
- `client_id` в `audit_log` — без FK: журнал сохраняется и после удаления клиента.

## Расширения

- `pgcrypto` (генерация uuid, bcrypt для seed-пользователей)
- `pg_trgm` (поиск)
