-- ============================================================================
-- Casenest W1-1: прогоны, планы, конфигурации, вехи — таблицы.
-- docs/prd/w1-test-runs.md §3, docs/w1-plan.md (воркер W1-1), ADR-0006.
--
-- 8 таблиц: run_plans, run_plan_includes, run_plan_filters, configurations,
-- test_runs, run_items, run_results, milestones. run_attachments — вне W1
-- (ADR-0006 D4: в self-hosted стеке нет Storage-сервиса).
--
-- client_id денормализован во все таблицы волны по образцу миграции
-- 20260101000021: заполняется BEFORE INSERT-триггером fill_client_id_runs,
-- FK на clients намеренно нет — история прогона не зависит от жизни клиента.
-- configurations — исключение: client_id там естественный владелец (FK).
--
-- Аудит: audit_row_change на всех таблицах, КРОМЕ run_results — фиксации
-- высокочастотны и раздули бы журнал; их пишет RPC одной записью на операцию
-- (W1-3, микрорешение 2 из docs/w1-plan.md).
--
-- RLS: включён сразу без политик (deny-all) — клиентские роли не видят новые
-- таблицы через PostgREST до появления политик в 20260101000031 (W1-2).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Конфигурации: словарь клиента («Chrome 120 / Win 11»), PRD §3.
-- Привязка прогона к конфигурации — test_runs.config_id.
-- ----------------------------------------------------------------------------
create table public.configurations (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients(id) on delete cascade,
  name       text not null check (length(btrim(name)) between 1 and 200),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (client_id, name)
);

create index configurations_client_idx on public.configurations(client_id);

create trigger configurations_set_updated_at
  before update on public.configurations
  for each row execute function public.set_updated_at();

-- ----------------------------------------------------------------------------
-- Вехи проекта (milestones-lite, US-10). Планы привязываются через
-- run_plans.milestone_id; детальный дашборд — W4.
-- ----------------------------------------------------------------------------
create table public.milestones (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null,
  project_id uuid not null references public.projects(id) on delete cascade,
  title      text not null check (length(btrim(title)) between 1 and 200),
  due_date   date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index milestones_client_due_idx on public.milestones(client_id, due_date);

create trigger milestones_set_updated_at
  before update on public.milestones
  for each row execute function public.set_updated_at();

-- ----------------------------------------------------------------------------
-- План прогонов: статичная выборка (run_plan_includes) и/или динамические
-- фильтры (run_plan_filters); материализуется в run_items при старте прогона
-- (RPC create_test_run, W1-3).
-- ----------------------------------------------------------------------------
create table public.run_plans (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null,
  project_id  uuid not null references public.projects(id) on delete cascade,
  title       text not null check (length(btrim(title)) between 1 and 500),
  milestone_id uuid references public.milestones(id) on delete set null,
  status      text not null default 'active'
              check (status in ('draft', 'active', 'archived')),
  created_by  uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index run_plans_project_idx on public.run_plans(project_id);
create index run_plans_milestone_idx on public.run_plans(milestone_id);

create trigger run_plans_set_updated_at
  before update on public.run_plans
  for each row execute function public.set_updated_at();

-- Статичная выборка плана: модуль (включая поддерево), отдельный артефакт
-- или тег. Ссылка полиморфная (include_type + include_id), FK невозможен —
-- принадлежность цели клиенту проверяет RPC создания прогона (W1-3).
create table public.run_plan_includes (
  id           uuid primary key default gen_random_uuid(),
  client_id    uuid not null,
  plan_id      uuid not null references public.run_plans(id) on delete cascade,
  include_type text not null check (include_type in ('module', 'artifact', 'tag')),
  include_id   uuid not null,
  created_at   timestamptz not null default now(),
  unique (plan_id, include_type, include_id)
);

create index run_plan_includes_plan_idx on public.run_plan_includes(plan_id);

-- Динамическая выборка плана: каждая строка — один JSONB-фильтр
-- (теги / приоритет / модуль / «обновлён за N дней»); при старте прогона
-- результаты строк объединяются (union) с остальными выборками плана.
create table public.run_plan_filters (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null,
  plan_id    uuid not null references public.run_plans(id) on delete cascade,
  filter     jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index run_plan_filters_plan_idx on public.run_plan_filters(plan_id);

-- ----------------------------------------------------------------------------
-- Конкретный прогон. project_id обязателен и для ад-хока (plan_id is null):
-- US-01 стартует прогон из модуля — план не нужен, проект есть всегда.
-- Удаление плана не трогает историю прогона (on delete set null — прогон
-- живёт на снапшотах). Конфигурацию удалить нельзя, пока на неё есть прогоны
-- (restrict) — имя конфигурации фигурирует в экспорте и истории.
-- Статус создаётся сразу 'running' (микрорешение 5); 'draft' зарезервирован
-- на будущее, UI W1 не использует.
-- ----------------------------------------------------------------------------
create table public.test_runs (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null,
  project_id uuid not null references public.projects(id) on delete cascade,
  plan_id    uuid references public.run_plans(id) on delete set null,
  config_id  uuid references public.configurations(id) on delete restrict,
  title      text not null check (length(btrim(title)) between 1 and 500),
  status     text not null default 'running'
             check (status in ('draft', 'running', 'done')),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index test_runs_client_created_idx
  on public.test_runs(client_id, created_at desc);
create index test_runs_project_idx on public.test_runs(project_id);
create index test_runs_plan_idx on public.test_runs(plan_id);

create trigger test_runs_set_updated_at
  before update on public.test_runs
  for each row execute function public.set_updated_at();

-- ----------------------------------------------------------------------------
-- Снапшотная строка прогона (ключевое решение PRD §3): title и шаги/пункты
-- копируются при старте, правка кейса после старта не меняет идущий прогон.
-- steps_snapshot — единый формат: массив шагов кейса или пунктов чек-листа.
-- artifact_id обнуляется при удалении кейса после закрытия прогона (US-04):
-- снапшоты остаются, ссылка на кейс уходит вместе с кейсом.
-- ----------------------------------------------------------------------------
create table public.run_items (
  id             uuid primary key default gen_random_uuid(),
  client_id      uuid not null,
  run_id         uuid not null references public.test_runs(id) on delete cascade,
  artifact_id    uuid references public.artifacts(id) on delete set null,
  title_snapshot text not null check (length(btrim(title_snapshot)) between 1 and 500),
  steps_snapshot jsonb not null default '[]'::jsonb,
  assignee_id    uuid references auth.users(id) on delete set null,
  estimated_min  integer check (estimated_min is null or estimated_min >= 0),
  position       integer not null default 0,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create index run_items_run_position_idx on public.run_items(run_id, position);
-- История выполнения кейса (US-07): лента результатов по artifact_id.
create index run_items_artifact_idx on public.run_items(artifact_id);

create trigger run_items_set_updated_at
  before update on public.run_items
  for each row execute function public.set_updated_at();

-- ----------------------------------------------------------------------------
-- Результат по элементу прогона. Без UNIQUE(run_item_id): перезапись до
-- закрытия прогона создаёт новую строку (ADR-0006 D1), актуальный результат —
-- последний по executed_at, история перепроверок сохраняется (US-07).
-- Аудит-триггер НЕ вешается (микрорешение 2, docs/w1-plan.md): фиксации
-- пишет RPC одной записью на операцию.
-- ----------------------------------------------------------------------------
create table public.run_results (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null,
  run_item_id uuid not null references public.run_items(id) on delete cascade,
  status      text not null check (status in ('pass', 'fail', 'blocked', 'skip')),
  actual_min  integer check (actual_min is null or actual_min >= 0),
  comment     text,
  executed_by uuid references auth.users(id) on delete set null,
  executed_at timestamptz not null default now()
);

create index run_results_item_time_idx
  on public.run_results(run_item_id, executed_at desc);

-- ----------------------------------------------------------------------------
-- Денормализация client_id: отдельная функция для таблиц волны W1 —
-- fill_client_id из 20260101000021 не трогаем. configurations не участвует:
-- его client_id — естественный FK, приложение задаёт само (как в projects).
-- ----------------------------------------------------------------------------
create or replace function public.fill_client_id_runs()
returns trigger
language plpgsql
as $$
declare
  v_client uuid;
begin
  case tg_table_name
    when 'run_plans', 'test_runs', 'milestones' then
      select p.client_id into v_client
      from public.projects p
      where p.id = new.project_id;
    when 'run_plan_includes', 'run_plan_filters' then
      select rp.client_id into v_client
      from public.run_plans rp
      where rp.id = new.plan_id;
    when 'run_items' then
      select tr.client_id into v_client
      from public.test_runs tr
      where tr.id = new.run_id;
    when 'run_results' then
      select ri.client_id into v_client
      from public.run_items ri
      where ri.id = new.run_item_id;
  end case;

  if v_client is null then
    raise exception 'fill_client_id_runs(%): родитель не найден', tg_table_name
      using errcode = '23503'; -- foreign_key_violation
  end if;

  new.client_id := v_client;
  return new;
end;
$$;

create trigger milestones_fill_client_id_runs
  before insert on public.milestones
  for each row execute function public.fill_client_id_runs();

create trigger run_plans_fill_client_id_runs
  before insert on public.run_plans
  for each row execute function public.fill_client_id_runs();

create trigger run_plan_includes_fill_client_id_runs
  before insert on public.run_plan_includes
  for each row execute function public.fill_client_id_runs();

create trigger run_plan_filters_fill_client_id_runs
  before insert on public.run_plan_filters
  for each row execute function public.fill_client_id_runs();

create trigger test_runs_fill_client_id_runs
  before insert on public.test_runs
  for each row execute function public.fill_client_id_runs();

create trigger run_items_fill_client_id_runs
  before insert on public.run_items
  for each row execute function public.fill_client_id_runs();

create trigger run_results_fill_client_id_runs
  before insert on public.run_results
  for each row execute function public.fill_client_id_runs();

comment on column public.milestones.client_id is
  'Денормализованный клиент строки (20260101000030), FK намеренно нет — по образцу 20260101000021.';
comment on column public.run_plans.client_id is
  'Денормализованный клиент строки (20260101000030), FK намеренно нет — по образцу 20260101000021.';
comment on column public.run_plan_includes.client_id is
  'Денормализованный клиент строки (20260101000030), FK намеренно нет — по образцу 20260101000021.';
comment on column public.run_plan_filters.client_id is
  'Денормализованный клиент строки (20260101000030), FK намеренно нет — по образцу 20260101000021.';
comment on column public.test_runs.client_id is
  'Денормализованный клиент строки (20260101000030), FK намеренно нет — по образцу 20260101000021.';
comment on column public.run_items.client_id is
  'Денормализованный клиент строки (20260101000030), FK намеренно нет — по образцу 20260101000021.';
comment on column public.run_results.client_id is
  'Денормализованный клиент строки (20260101000030), FK намеренно нет — по образцу 20260101000021.';

-- ----------------------------------------------------------------------------
-- Аудит (кроме run_results — см. шапку). audit_row_change после 20260101000021
-- берёт client_id из самой строки и record_id из 'id' — новых веток не нужно.
-- ----------------------------------------------------------------------------
create trigger audit_configurations
  after insert or update or delete on public.configurations
  for each row execute function public.audit_row_change();

create trigger audit_milestones
  after insert or update or delete on public.milestones
  for each row execute function public.audit_row_change();

create trigger audit_run_plans
  after insert or update or delete on public.run_plans
  for each row execute function public.audit_row_change();

create trigger audit_run_plan_includes
  after insert or update or delete on public.run_plan_includes
  for each row execute function public.audit_row_change();

create trigger audit_run_plan_filters
  after insert or update or delete on public.run_plan_filters
  for each row execute function public.audit_row_change();

create trigger audit_test_runs
  after insert or update or delete on public.test_runs
  for each row execute function public.audit_row_change();

create trigger audit_run_items
  after insert or update or delete on public.run_items
  for each row execute function public.audit_row_change();

-- ----------------------------------------------------------------------------
-- RLS: включаем без политик (deny-all). Политики по матрице ADR-0006 —
-- миграция 20260101000031 (W1-2).
-- ----------------------------------------------------------------------------
alter table public.run_plans         enable row level security;
alter table public.run_plan_includes enable row level security;
alter table public.run_plan_filters  enable row level security;
alter table public.configurations    enable row level security;
alter table public.test_runs         enable row level security;
alter table public.run_items         enable row level security;
alter table public.run_results       enable row level security;
alter table public.milestones        enable row level security;
