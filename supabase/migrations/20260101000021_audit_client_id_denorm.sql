-- ============================================================================
-- Casenest: закрытие бэклога 010 — аудит каскадных удалений.
--
-- Проблема (backlog/items/010-audit-cascade-delete.md): audit_row_change
-- резолвил client_id дочерних строк JOIN'ом к родителю, но при FK ON DELETE
-- CASCADE родитель уже удалён к моменту срабатывания триггера дочерней
-- строки → v_client = NULL → NOT NULL violation в audit_log.client_id →
-- весь DELETE откатывается. Падали: «Удалить артефакт» при наличии шагов/
-- пунктов/тегов, удаление модуля с артефактами, проекта с модулями,
-- клиента с контентом.
--
-- Решение (вариант 2 из бэклога): client_id денормализован во все таблицы
-- иерархии ниже проектов (modules, artifacts, steps, checklist_items,
-- artifact_tags); заполняется BEFORE INSERT-триггером fill_client_id —
-- приложение не меняется. Колонка без FK на clients (по образцу audit_log):
-- не дублируем каскадные пути, история строки не зависит от жизни клиента.
-- audit_row_change берёт client_id из самой строки — работает при каскадах
-- любого уровня.
-- ============================================================================

alter table public.modules         add column client_id uuid;
alter table public.artifacts       add column client_id uuid;
alter table public.steps           add column client_id uuid;
alter table public.checklist_items add column client_id uuid;
alter table public.artifact_tags   add column client_id uuid;

-- Backfill по живым цепочкам. Аудит-триггеры временно глушим: служебное
-- заполнение не должно оставлять записей в журнале.
alter table public.modules         disable trigger audit_modules;
alter table public.artifacts       disable trigger audit_artifacts;
alter table public.steps           disable trigger audit_steps;
alter table public.checklist_items disable trigger audit_checklist_items;
alter table public.artifact_tags   disable trigger audit_artifact_tags;

update public.modules m
   set client_id = p.client_id
  from public.projects p
 where p.id = m.project_id;

update public.artifacts a
   set client_id = m.client_id
  from public.modules m
 where m.id = a.module_id;

update public.steps s
   set client_id = a.client_id
  from public.artifacts a
 where a.id = s.artifact_id;

update public.checklist_items i
   set client_id = a.client_id
  from public.artifacts a
 where a.id = i.artifact_id;

update public.artifact_tags t
   set client_id = a.client_id
  from public.artifacts a
 where a.id = t.artifact_id;

alter table public.modules         enable trigger audit_modules;
alter table public.artifacts       enable trigger audit_artifacts;
alter table public.steps           enable trigger audit_steps;
alter table public.checklist_items enable trigger audit_checklist_items;
alter table public.artifact_tags   enable trigger audit_artifact_tags;

alter table public.modules         alter column client_id set not null;
alter table public.artifacts       alter column client_id set not null;
alter table public.steps           alter column client_id set not null;
alter table public.checklist_items alter column client_id set not null;
alter table public.artifact_tags   alter column client_id set not null;

comment on column public.modules.client_id is
  'Денормализованный клиент строки: аудит каскадных удалений (20260101000021), FK намеренно нет.';
comment on column public.artifacts.client_id is
  'Денормализованный клиент строки: аудит каскадных удалений (20260101000021), FK намеренно нет.';
comment on column public.steps.client_id is
  'Денормализованный клиент строки: аудит каскадных удалений (20260101000021), FK намеренно нет.';
comment on column public.checklist_items.client_id is
  'Денормализованный клиент строки: аудит каскадных удалений (20260101000021), FK намеренно нет.';
comment on column public.artifact_tags.client_id is
  'Денормализованный клиент строки: аудит каскадных удалений (20260101000021), FK намеренно нет.';

-- ----------------------------------------------------------------------------
-- Автозаполнение client_id при вставке (приложение колонку не передаёт).
-- Резолвим по родителю: parent → client_id (родители к этому моменту тоже
-- несут денормализованный client_id). Security definer — как и аудит.
-- ----------------------------------------------------------------------------
create or replace function public.fill_client_id()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_client uuid;
begin
  case tg_table_name
    when 'modules' then
      select p.client_id into v_client
      from public.projects p
      where p.id = new.project_id;
    when 'artifacts' then
      select m.client_id into v_client
      from public.modules m
      where m.id = new.module_id;
    else -- steps / checklist_items / artifact_tags
      select a.client_id into v_client
      from public.artifacts a
      where a.id = new.artifact_id;
  end case;

  if v_client is null then
    raise exception 'fill_client_id(%): родитель не найден', tg_table_name
      using errcode = '23503'; -- foreign_key_violation
  end if;

  new.client_id := v_client;
  return new;
end;
$$;

create trigger modules_fill_client_id
  before insert on public.modules
  for each row execute function public.fill_client_id();

create trigger artifacts_fill_client_id
  before insert on public.artifacts
  for each row execute function public.fill_client_id();

create trigger steps_fill_client_id
  before insert on public.steps
  for each row execute function public.fill_client_id();

create trigger checklist_items_fill_client_id
  before insert on public.checklist_items
  for each row execute function public.fill_client_id();

create trigger artifact_tags_fill_client_id
  before insert on public.artifact_tags
  for each row execute function public.fill_client_id();


-- ----------------------------------------------------------------------------
-- Аудит: client_id теперь всегда в самой строке — JOIN к (возможно, уже
-- удалённому) родителю больше не нужен.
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

  -- client_id берём из самой строки: после денормализации
  -- (20260101000021) каждая строка дерева несёт свой клиент, поэтому
  -- каскадные удаления любого уровня аудитируются корректно — родитель
  -- мог быть уже удалён, строка всё равно знает клиента.
  if tg_table_name = 'clients' then
    v_client := (v_row ->> 'id')::uuid;
  else
    v_client := (v_row ->> 'client_id')::uuid;
  end if;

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
