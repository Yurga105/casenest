-- ============================================================================
-- Casenest: аудит изменений.
--
-- audit_log пишется ТОЛЬКО триггерами (security definer), прямые
-- insert/update/delete для anon/authenticated отозваны.
-- client_id денормализован для RLS и не имеет FK: история сохраняется даже
-- после удаления клиента. record_id для составных PK — «старшая» часть
-- (artifact_id / user_id).
-- ============================================================================

create table public.audit_log (
  id           bigint generated always as identity primary key,
  client_id    uuid not null,
  user_id      uuid references auth.users(id) on delete set null,
  table_name   text not null,
  record_id    uuid,
  action       text not null check (action in ('insert', 'update', 'delete')),
  changed_data jsonb not null default '{}'::jsonb,
  created_at   timestamptz not null default now()
);

comment on table public.audit_log is
  'Аудит: insert/delete — полный снимок строки; update — diff {old,new} (без updated_at).';

create index audit_log_client_time_idx on public.audit_log(client_id, created_at desc);
create index audit_log_record_idx on public.audit_log(table_name, record_id);

-- ----------------------------------------------------------------------------
-- Универсальная триггер-функция аудита
-- ----------------------------------------------------------------------------
create or replace function public.audit_row_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row       jsonb;
  v_client    uuid;
  v_record    uuid;
  v_user      uuid;
  v_diff_old  jsonb;
  v_diff_new  jsonb;
begin
  v_row  := to_jsonb(coalesce(new, old));
  v_user := auth.uid();

  -- client_id определяем по внешним ключам строки (они гарантированно
  -- существуют и видимы в текущем стейтменте)
  case tg_table_name
    when 'clients' then
      v_client := (v_row ->> 'id')::uuid;
    when 'projects', 'tags', 'client_members' then
      v_client := (v_row ->> 'client_id')::uuid;
    when 'modules' then
      select p.client_id into v_client
      from public.projects p
      where p.id = (v_row ->> 'project_id')::uuid;
    when 'artifacts' then
      select p.client_id into v_client
      from public.modules m
      join public.projects p on p.id = m.project_id
      where m.id = (v_row ->> 'module_id')::uuid;
    when 'steps', 'checklist_items', 'artifact_tags' then
      select p.client_id into v_client
      from public.artifacts a
      join public.modules m on m.id = a.module_id
      join public.projects p on p.id = m.project_id
      where a.id = (v_row ->> 'artifact_id')::uuid;
  end case;

  v_record := coalesce(case tg_table_name
    when 'artifact_tags'   then (v_row ->> 'artifact_id')::uuid
    when 'client_members'  then (v_row ->> 'user_id')::uuid
    else (v_row ->> 'id')::uuid
  end, null);

  if (tg_op = 'UPDATE') then
    select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) into v_diff_old
    from jsonb_each(to_jsonb(old))
    where key <> 'updated_at' and to_jsonb(new) -> key is distinct from value;

    select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) into v_diff_new
    from jsonb_each(to_jsonb(new))
    where key <> 'updated_at' and to_jsonb(old) -> key is distinct from value;

    insert into public.audit_log
      (client_id, user_id, table_name, record_id, action, changed_data)
    values
      (v_client, v_user, tg_table_name, v_record, 'update',
       jsonb_build_object('old', v_diff_old, 'new', v_diff_new));
  else
    insert into public.audit_log
      (client_id, user_id, table_name, record_id, action, changed_data)
    values
      (v_client, v_user, tg_table_name, v_record, lower(tg_op), v_row);
  end if;

  return coalesce(new, old);
end;
$$;

-- ----------------------------------------------------------------------------
-- Навешиваем аудит на все значимые таблицы
-- ----------------------------------------------------------------------------
create trigger audit_clients
  after insert or update or delete on public.clients
  for each row execute function public.audit_row_change();

create trigger audit_projects
  after insert or update or delete on public.projects
  for each row execute function public.audit_row_change();

create trigger audit_modules
  after insert or update or delete on public.modules
  for each row execute function public.audit_row_change();

create trigger audit_artifacts
  after insert or update or delete on public.artifacts
  for each row execute function public.audit_row_change();

create trigger audit_steps
  after insert or update or delete on public.steps
  for each row execute function public.audit_row_change();

create trigger audit_checklist_items
  after insert or update or delete on public.checklist_items
  for each row execute function public.audit_row_change();

create trigger audit_tags
  after insert or update or delete on public.tags
  for each row execute function public.audit_row_change();

create trigger audit_artifact_tags
  after insert or update or delete on public.artifact_tags
  for each row execute function public.audit_row_change();

create trigger audit_client_members
  after insert or update or delete on public.client_members
  for each row execute function public.audit_row_change();

-- ----------------------------------------------------------------------------
-- Аудит только для чтения клиентскими ролями; пишет исключительно триггер
-- (security definer). Удаление/правка журнала из приложения невозможны.
-- ----------------------------------------------------------------------------
revoke insert, update, delete on public.audit_log from anon, authenticated;

alter table public.audit_log enable row level security;

create policy audit_log_select_member on public.audit_log
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);
