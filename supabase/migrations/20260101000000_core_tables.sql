-- ============================================================================
-- Casenest: базовые таблицы
-- Клиенты → Проекты → Модули (дерево) → Артефакты (test_case | checklist)
-- Шаги тест-кейсов и пункты чек-листов.
-- Запускается и в self-hosted Supabase, и в локальном Postgres со стабом auth.
-- ============================================================================

create extension if not exists pgcrypto;
create extension if not exists pg_trgm;

-- ----------------------------------------------------------------------------
-- clients: тенанты. Создать клиента может любой аутентифицированный —
-- триггер (см. 20260101000002_rbac_helpers.sql) назначает создателя админом.
-- ----------------------------------------------------------------------------
create table public.clients (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(btrim(name)) between 1 and 200),
  created_at  timestamptz not null default now(),
  archived_at timestamptz
);

comment on table public.clients is 'Клиенты (тенанты). Верхний уровень изоляции данных.';

create table public.projects (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients(id) on delete cascade,
  name        text not null check (length(btrim(name)) between 1 and 200),
  description text,
  created_at  timestamptz not null default now(),
  archived_at timestamptz,
  unique (client_id, name)
);

create index projects_client_idx on public.projects(client_id);

-- Модули: дерево через parent_module_id (adjacency list).
-- Удаление родителя каскадно удаляет поддерево.
create table public.modules (
  id               uuid primary key default gen_random_uuid(),
  project_id       uuid not null references public.projects(id) on delete cascade,
  parent_module_id uuid references public.modules(id) on delete cascade,
  name             text not null check (length(btrim(name)) between 1 and 200),
  position         integer not null default 0,
  created_at       timestamptz not null default now(),
  archived_at      timestamptz
);

create index modules_project_idx on public.modules(project_id);
create index modules_parent_idx on public.modules(parent_module_id);

-- Артефакт: единая сущность тест-кейса и чек-листа, различается полем type
create table public.artifacts (
  id          uuid primary key default gen_random_uuid(),
  module_id   uuid not null references public.modules(id) on delete cascade,
  type        text not null check (type in ('test_case', 'checklist')),
  title       text not null check (length(btrim(title)) between 1 and 500),
  description text,
  priority    text not null default 'medium'
              check (priority in ('critical', 'high', 'medium', 'low')),
  status      text not null default 'active'
              check (status in ('draft', 'active', 'deprecated')),
  created_by  uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index artifacts_module_idx on public.artifacts(module_id);
create index artifacts_type_priority_idx on public.artifacts(type, priority);
create index artifacts_title_trgm_idx
  on public.artifacts using gin (title gin_trgm_ops);
create index artifacts_description_trgm_idx
  on public.artifacts using gin (coalesce(description, '') gin_trgm_ops);

create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger artifacts_set_updated_at
  before update on public.artifacts
  for each row execute function public.set_updated_at();

create table public.steps (
  id              uuid primary key default gen_random_uuid(),
  artifact_id     uuid not null references public.artifacts(id) on delete cascade,
  position        integer not null default 0,
  action          text not null check (length(btrim(action)) between 1 and 5000),
  expected_result text check (length(expected_result) <= 5000),
  created_at      timestamptz not null default now()
);

create index steps_artifact_position_idx on public.steps(artifact_id, position);

create table public.checklist_items (
  id          uuid primary key default gen_random_uuid(),
  artifact_id uuid not null references public.artifacts(id) on delete cascade,
  position    integer not null default 0,
  content     text not null check (length(btrim(content)) between 1 and 2000),
  created_at  timestamptz not null default now()
);

create index checklist_items_artifact_position_idx
  on public.checklist_items(artifact_id, position);
