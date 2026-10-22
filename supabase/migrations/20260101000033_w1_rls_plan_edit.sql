-- ============================================================================
-- W1-5. Редактор планов (UI) — бэкенд-дополнения к 00031/00032:
--
-- 1) RLS: правка планов — UPDATE run_plans (title/status/milestone_id) и
--    DELETE строк выборки run_plan_includes/run_plan_filters, tester/manager
--    (ADR-0006 D6; авторинг планов — командный, как у артефактов).
--    DELETE самих run_plans остаётся запрещён (default-deny, решение W1-2).
-- 2) RPC: выборка плана (includes ∪ фильтры) выделена в plan_selection(p_plan)
--    и используется и create_test_run, и preview_run_selection(p_plan) —
--    предпросмотр в UI совпадает с материализацией прогона «по построению».
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Выборка плана: include module (модуль + поддерево) ∪ include artifact ∪
-- include tag ∪ результаты всех строк run_plan_filters. Артефакты ограничены
-- проектом плана (внешний фильтр); под RLS вызывающего.
-- ----------------------------------------------------------------------------
create or replace function public.plan_selection(p_plan uuid)
returns setof uuid
language sql
stable
set search_path = public
as $fn$
  select a.id
  from public.artifacts a
  join public.modules m on m.id = a.module_id
  where m.project_id = (select p.project_id from public.run_plans p where p.id = p_plan)
    and (
      a.module_id in (
        with recursive inc_mod as (
          select i.include_id as id
          from public.run_plan_includes i
          where i.plan_id = p_plan and i.include_type = 'module'
          union
          select c.id from public.modules c join inc_mod p on c.parent_module_id = p.id
        )
        select id from inc_mod
      )
      or a.id in (
        select i.include_id
        from public.run_plan_includes i
        where i.plan_id = p_plan and i.include_type = 'artifact'
      )
      or a.id in (
        select at.artifact_id
        from public.run_plan_includes i
        join public.tags t on t.id = i.include_id
        join public.artifact_tags at on at.tag_id = t.id
        where i.plan_id = p_plan and i.include_type = 'tag'
      )
      or a.id in (
        select r.artifact_id
        from public.run_plan_filters pf
        cross join lateral public.resolve_run_filters(
          (select p2.project_id from public.run_plans p2 where p2.id = p_plan), pf.filter)
          as r(artifact_id)
        where pf.plan_id = p_plan
      )
    );
$fn$;

comment on function public.plan_selection(uuid) is
  'Выборка плана (includes ∪ фильтры) — общее ядро create_test_run и preview_run_selection (W1-5); под RLS вызывающего.';

-- ----------------------------------------------------------------------------
-- preview_run_selection: + параметр p_plan — dry-run целого плана (W1-5).
-- Сигнатура меняется (3 → 4 параметра), поэтому drop + create.
-- ----------------------------------------------------------------------------
drop function public.preview_run_selection(uuid, jsonb, uuid[]);

create function public.preview_run_selection(
  p_project uuid,
  p_filter jsonb default null,
  p_artifact_ids uuid[] default null,
  p_plan uuid default null)
returns table (artifact_id uuid, title text, type text)
language sql
stable
set search_path = public
as $fn$
  select a.id, a.title, a.type
  from public.artifacts a
  join public.modules m on m.id = a.module_id
  where m.project_id = p_project
    and (
      (p_artifact_ids is not null and a.id = any(p_artifact_ids))
      or (p_filter is not null
          and a.id in (select public.resolve_run_filters(p_project, p_filter)))
      or (p_plan is not null
          and a.id in (select public.plan_selection(p_plan)))
    )
  order by a.title, a.id;
$fn$;

comment on function public.preview_run_selection(uuid, jsonb, uuid[], uuid) is
  'Предпросмотр выборки прогона (ад-хок-список и/или фильтр и/или план) для UI планов; под RLS вызывающего.';

-- ----------------------------------------------------------------------------
-- create_test_run: блок вычисления выборки плана заменён на общее ядро
-- plan_selection (поведение материализации не меняется — смоук 4).
-- ----------------------------------------------------------------------------
create or replace function public.create_test_run(
  p_project_id uuid,
  p_plan_id uuid default null,
  p_artifact_ids uuid[] default null,
  p_config_id uuid default null,
  p_title text default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_user     uuid := auth.uid();
  v_client   uuid;
  v_plan     public.run_plans%rowtype;
  v_run      uuid;
  v_title    text;
  v_adhoc    uuid[] := '{}';
  v_plan_arts uuid[] := '{}';
  v_all      uuid[];
  v_expected int;
begin
  if v_user is null then
    raise exception 'create_test_run: требуется авторизация' using errcode = '42501';
  end if;

  select client_id into v_client from public.projects where id = p_project_id;
  if v_client is null then
    raise exception 'Проект не найден' using errcode = '22023';
  end if;

  if public.user_client_role_by_project(p_project_id) not in ('tester', 'manager') then
    raise exception 'Недостаточно прав: создать прогон могут tester и manager'
      using errcode = '42501';
  end if;

  if p_plan_id is not null then
    select * into v_plan from public.run_plans where id = p_plan_id;
    if v_plan.id is null or v_plan.project_id <> p_project_id then
      raise exception 'План не найден в проекте' using errcode = '22023';
    end if;
  end if;

  if p_config_id is not null and not exists (
    select 1 from public.configurations c
    where c.id = p_config_id and c.client_id = v_client) then
    raise exception 'Конфигурация не найдена' using errcode = '22023';
  end if;

  -- ад-хок-выборка: все артефакты обязаны принадлежать проекту;
  -- порядок отметки сохраняем (array_agg(distinct) бы переупорядочил uuid'ы)
  if p_artifact_ids is not null and coalesce(array_length(p_artifact_ids, 1), 0) > 0 then
    select count(*) - count(distinct x) into v_expected
    from unnest(p_artifact_ids) x;
    if v_expected > 0 then
      raise exception 'Дубликат в списке артефактов' using errcode = '22023';
    end if;

    select array_agg(a.id order by o.ord) into v_adhoc
    from unnest(p_artifact_ids) with ordinality as o(x, ord)
    join public.artifacts a on a.id = o.x
    join public.modules m on m.id = a.module_id
    where m.project_id = p_project_id;

    select count(distinct x) into v_expected from unnest(p_artifact_ids) x;
    if coalesce(array_length(v_adhoc, 1), 0) <> v_expected then
      raise exception 'Артефакт не найден в проекте' using errcode = '22023';
    end if;
  end if;

  -- выборка плана: includes ∪ фильтры (общее ядро с preview_run_selection)
  if v_plan.id is not null then
    select coalesce(array_agg(distinct s), '{}'::uuid[]) into v_plan_arts
    from public.plan_selection(v_plan.id) as s;
  end if;

  select coalesce(array_agg(distinct x), '{}'::uuid[]) into v_all
  from unnest(v_adhoc || v_plan_arts) x;

  if coalesce(array_length(v_all, 1), 0) = 0 then
    raise exception 'Фильтр не вернул кейсов' using errcode = 'P0002';
  end if;

  v_title := left(nullif(btrim(p_title), ''), 500);
  if v_title is null then
    v_title := coalesce(
      'Прогон: ' || v_plan.title,
      'Ад-хок прогон от ' || to_char(current_timestamp, 'DD.MM.YYYY HH24:MI'));
  end if;

  insert into public.test_runs (project_id, plan_id, config_id, title, status, created_by)
  values (p_project_id, p_plan_id, p_config_id, v_title, 'running', v_user)
  returning id into v_run;

  -- материализация снапшотов: ад-хок в порядке отметки, затем план по алфавиту
  with picked as (
    select o.id as artifact_id, o.ord::int as ord
    from unnest(v_adhoc) with ordinality as o(id, ord)
    union all
    select a.id, 1000000 + row_number() over (order by a.title, a.id)::int
    from public.artifacts a
    where a.id = any(v_all) and not (a.id = any(v_adhoc))
  )
  insert into public.run_items (run_id, artifact_id, title_snapshot, steps_snapshot, position)
  select v_run,
         a.id,
         a.title,
         case a.type
           when 'test_case' then coalesce((
             select jsonb_agg(jsonb_build_object(
                     'kind', 'step', 'position', s.position,
                     'action', s.action, 'expected_result', s.expected_result)
                   order by s.position)
             from public.steps s where s.artifact_id = a.id), '[]'::jsonb)
           else coalesce((
             select jsonb_agg(jsonb_build_object(
                     'kind', 'check', 'position', ci.position,
                     'content', ci.content)
                   order by ci.position)
             from public.checklist_items ci where ci.artifact_id = a.id), '[]'::jsonb)
         end,
         p.ord
  from picked p
  join public.artifacts a on a.id = p.artifact_id
  order by p.ord;

  return v_run;
end;
$fn$;

-- ----------------------------------------------------------------------------
-- RLS: правка планов — tester/manager (D6). Политика по роли клиента
-- (авторинг планов — командный, как у артефактов), проект/клиент сменить
-- нельзя — поколоночный грант ниже.
-- ----------------------------------------------------------------------------
create policy run_plans_update_author on public.run_plans
  for update to authenticated
  using ((select public.user_client_role(client_id)) in ('tester', 'manager'))
  with check ((select public.user_client_role(client_id)) in ('tester', 'manager'));

-- Редактор выборки плана заменяет её целиком: delete + insert (W1-5),
-- поэтому строкам includes/filters нужна DELETE-политика.
create policy run_plan_includes_delete_author on public.run_plan_includes
  for delete to authenticated
  using ((select public.user_client_role(client_id)) in ('tester', 'manager'));

create policy run_plan_filters_delete_author on public.run_plan_filters
  for delete to authenticated
  using ((select public.user_client_role(client_id)) in ('tester', 'manager'));

-- Поколоночная защита (по образцу test_runs/run_items в 00031): правка плана
-- — только title/status/milestone_id; client_id/project_id/created_by/время
-- — нет. Удаление планов остаётся запрещённым (default-deny, решение W1-2:
-- история прогонов важнее очистки справочника).
revoke update on public.run_plans from authenticated;
grant update (title, status, milestone_id) on public.run_plans to authenticated;

grant execute on function public.plan_selection(uuid) to authenticated;
grant execute on function public.preview_run_selection(uuid, jsonb, uuid[], uuid) to authenticated;

