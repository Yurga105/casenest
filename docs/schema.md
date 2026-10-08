# Схема БД

Postgres (Supabase). Миграции: `supabase/migrations/`, демо-данные: `supabase/seed/`.

## Иерархия

```
clients ──< projects ──< modules (дерево, parent_module_id)
 │                          └──< artifacts ──< steps            (type = test_case)
 │                                      │      └──< checklist_items (type = checklist)
 │                                      └──< artifact_tags >── tags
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

Во все таблицы дерева ниже `projects` (`modules`, `artifacts`, `steps`, `checklist_items`, `artifact_tags`) денормализован `client_id` — для аудита каскадных удалений (бэклог 010, миграция `20260101000021`): заполняется триггером `fill_client_id`, FK на `clients` намеренно нет. `audit_row_change` берёт `client_id` из самой строки, поэтому каскады любого уровня аудитируются корректно.

## Поиск

- GIN-индексы pg_trgm по `artifacts.title` и `coalesce(description, '')` — быстрый `ILIKE '%…%'` поиск.
- Поиск артефактов через PostgREST: `or=(title.ilike.*q*,description.ilike.*q*)`.

## RLS-модель

- Все таблицы с данными клиентов — `enable row level security`, клиентские роли (`anon`/`authenticated`) не имеют прямых обходов.
- Чтение — любой участник клиента; запись — по матрице из `docs/roles.md`.
- Политики вызывают security-definer хелперы `user_client_role*` обёрнуто: `(select fn(col))` — один вызов на запрос.
- `audit_log`: select — участникам клиента; вставка/правка отозваны у `anon`/`authenticated`, пишет только триггер от лица владельца функции.

## Аудит

Триггер `audit_row_change` (security definer) на таблицах: clients, projects, modules, artifacts, steps, checklist_items, tags, artifact_tags, client_members.

- `insert`/`delete` — полный снимок строки в `changed_data`.
- `update` — diff `{"old": {...}, "new": {...}}` только по изменившимся колонкам (`updated_at` исключён).
- `client_id` определяется по внешним ключам строки (не по самой строке), `record_id` — для составных PK берётся «старшая» часть (`artifact_id`, `user_id`).
- `client_id` в `audit_log` — без FK: журнал сохраняется и после удаления клиента.

## Расширения

- `pgcrypto` (генерация uuid, bcrypt для seed-пользователей)
- `pg_trgm` (поиск)

## Локальная проверка без Docker

`supabase/tests/auth_stub.sql` эмулирует auth-слой Supabase (роли `anon`/`authenticated`/`service_role`, `auth.users`, `auth.uid()`) на «чистом» Postgres — для прогонки миграций и RLS-смоук-тестов (`supabase/tests/rls_smoke_test_*.sql`) без полного стека. В проде не используется.
