-- ============================================================================
-- Casenest W1-3: RPC прогонов — материализация, bulk-операции, worst-of,
-- блок удаления кейса. docs/w1-plan.md (воркер W1-3), ADR-0006 D2/D5/D6,
-- US-W1-01/02/03/04/06.
--
-- resolve_run_filters — переиспользуемое ядро JSONB-фильтров (D5: W3 импорт
--   CI + предпросмотр планов W1-5): теги (id или имена), приоритет, статус,
--   модуль (включая поддерево), «обновлён за N дней». Ключи внутри одного
--   фильтра — AND; строки run_plan_filters между собой и с includes — UNION
--   (документировано в 00030).
-- preview_run_selection — dry-run итоговой выборки для UI (security invoker,
--   работает под RLS вызывающего).
-- create_test_run — security definer (D5): проверки роли и клиента всех
--   входов, атомарная материализация run_items (title + steps_snapshot);
--   пустая выборка → exception (US-03). Возвращает run_id.
-- bulk_set_results — tester (D6); атомарно: чужой/несуществующий элемент
--   отклоняет всю пачку (US-06 «гонка»); executed_at = clock_timestamp()
--   (now() внутри одной транзакции дал бы одинаковые метки истории);
--   аудит — ОДНА запись с affected_rows (микрорешение 2: row-триггера на
--   run_results нет).
-- bulk_reassign — manager (D6); аудит — штатным триггером run_items.
-- plan_artifact_status — сводный worst-of статусов кейса в плане по
--   актуальным результатам всех прогонов плана (fail > blocked > skip > pass;
--   D2/US-02), null — результатов нет.
-- Триггер artifacts_block_delete: удаление кейса, пока он в прогоне ≠ done,
--   отклоняется (US-04); после done — можно: run_items.artifact_id
--   on delete set null, снапшоты сохраняются.
--
-- Все функции с set search_path = public; execute отозван у public/anon,
-- выдан authenticated. Идемпотентность: create or replace + drop trigger
-- if exists.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Ядро фильтров: артефакты проекта по одному JSONB-фильтру.
-- Формат (все ключи опциональны, внутри фильтра — AND):
--   {"tag_ids": [uuid...], "tag_names": ["smoke"...],
--    "priority": "critical" | ["critical","high"],
--    "status": "active" | ["active","draft"],
--    "module_ids": [uuid...]        -- включая всё поддерево модулей
--    "updated_within_days": 30}
-- Теги и модули ограничиваются клиентом проекта (definer-контекст вызова
-- не расширит выборку чужими сущностями).
-- ----------------------------------------------------------------------------
create or replace function public.resolve_run_filters(p_project uuid, p_filter jsonb)
returns setof uuid
language plpgsql
stable
set search_path = public
as $fn$
declare
  v_client       uuid;
  v_priority     text[];
  v_status       text[];
  v_tag_ids      uuid[];
  v_tags_by_name uuid[];
  v_module_ids   uuid[];
  v_days         int;
begin
  if p_filter is null then
    p_filter := '{}'::jsonb;
  end if;

  select client_id into v_client from public.projects where id = p_project;
  if v_client is null then
    raise exception 'Проект не найден' using errcode = '22023';
  end if;

  if exists (select 1 from jsonb_object_keys(p_filter) k
             where k not in ('tag_ids', 'tag_names', 'priority', 'status',
                             'module_ids', 'updated_within_days')) then
    raise exception 'Неизвестный ключ фильтра: %',
      (select string_agg(distinct k, ', ') from jsonb_object_keys(p_filter) k
        where k not in ('tag_ids', 'tag_names', 'priority', 'status',
                        'module_ids', 'updated_within_days'))
      using errcode = '22023';
  end if;

  if p_filter ? 'priority' then
    v_priority := case jsonb_typeof(p_filter -> 'priority')
      when 'string' then array[p_filter ->> 'priority']
      when 'array' then
        (select array_agg(x #>> '{}') from jsonb_array_elements(p_filter -> 'priority') x)
    end;
    if v_priority is null or exists (select 1 from unnest(v_priority) p
                                     where p not in ('critical','high','medium','low')) then
      raise exception 'Недопустимое значение priority в фильтре: %',
        p_filter ->> 'priority' using errcode = '22023';
    end if;
  end if;

  if p_filter ? 'status' then
    v_status := case jsonb_typeof(p_filter -> 'status')
      when 'string' then array[p_filter ->> 'status']
      when 'array' then
        (select array_agg(x #>> '{}') from jsonb_array_elements(p_filter -> 'status') x)
    end;
    if v_status is null or exists (select 1 from unnest(v_status) s
                                   where s not in ('draft','active','deprecated')) then
      raise exception 'Недопустимое значение status в фильтре: %',
        p_filter ->> 'status' using errcode = '22023';
    end if;
  end if;

  if p_filter ? 'tag_ids' and jsonb_typeof(p_filter -> 'tag_ids') = 'array' then
    select array_agg(t.id) into v_tag_ids
    from public.tags t
    where t.client_id = v_client
      and t.id::text in (select jsonb_array_elements_text(p_filter -> 'tag_ids'));
  end if;

  if p_filter ? 'tag_names' and jsonb_typeof(p_filter -> 'tag_names') = 'array' then
    select array_agg(t.id) into v_tags_by_name
    from public.tags t
    where t.client_id = v_client
      and t.name in (select jsonb_array_elements_text(p_filter -> 'tag_names'));
  end if;

  v_tag_ids := coalesce(v_tag_ids, '{}'::uuid[]) || coalesce(v_tags_by_name, '{}'::uuid[]);

  if p_filter ? 'module_ids' and jsonb_typeof(p_filter -> 'module_ids') = 'array' then
    select array_agg(m.id) into v_module_ids
    from public.modules m
    where m.project_id = p_project
      and m.id::text in (select jsonb_array_elements_text(p_filter -> 'module_ids'));

    -- модуль включает всё поддерево (как и include_type='module' в планах)
    if coalesce(array_length(v_module_ids, 1), 0) > 0 then
      with recursive tree as (
        select id from public.modules where id = any(v_module_ids)
        union
        select c.id from public.modules c join tree t on c.parent_module_id = t.id
      )
      select array_agg(id) into v_module_ids from tree;
    end if;
  end if;

  if p_filter ? 'updated_within_days' then
    begin
      v_days := (p_filter ->> 'updated_within_days')::int;
    exception when invalid_text_representation then
      raise exception 'updated_within_days должен быть целым числом'
        using errcode = '22023';
    end;
    if v_days <= 0 then
      raise exception 'updated_within_days должен быть положительным'
        using errcode = '22023';
    end if;
  end if;

  return query
  select a.id
  from public.artifacts a
  join public.modules m on m.id = a.module_id
  where m.project_id = p_project
    and (coalesce(array_length(v_tag_ids, 1), 0) = 0 or exists (
           select 1 from public.artifact_tags at
           where at.artifact_id = a.id and at.tag_id = any(v_tag_ids)))
    and (v_priority is null or a.priority = any(v_priority))
    and (v_status is null or a.status = any(v_status))
    and (v_days is null
         or a.updated_at >= current_timestamp - make_interval(days => v_days))
    and (coalesce(array_length(v_module_ids, 1), 0) = 0
         or a.module_id = any(v_module_ids));
end;
$fn$;

comment on function public.resolve_run_filters(uuid, jsonb) is
  'Артефакты проекта по JSONB-фильтру плана (AND внутри, UNION между строками фильтров): tag_ids/tag_names, priority, status, module_ids (с поддеревом), updated_within_days. Ядро переиспользуется create_test_run, preview и импортом CI (W3).';

-- ----------------------------------------------------------------------------
-- Dry-run выборки для предпросмотра плана (W1-5): то же ядро, под RLS
-- вызывающего — чужие сущности не видны и не попадут в предпросмотр.
-- ----------------------------------------------------------------------------
create or replace function public.preview_run_selection(
  p_project uuid,
  p_filter jsonb default null,
  p_artifact_ids uuid[] default null)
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
    )
  order by a.title, a.id;
$fn$;

comment on function public.preview_run_selection(uuid, jsonb, uuid[]) is
  'Предпросмотр выборки прогона (ад-хок-список и/или фильтр) для UI планов; под RLS вызывающего.';

-- ----------------------------------------------------------------------------
-- Создание прогона с атомарной материализацией (D5). Порядок элементов:
-- ад-хок-выборка в порядке отметки, затем артефакты плана по (title, id).
-- steps_snapshot — единый формат: [{kind:'step',position,action,expected_result}]
-- или [{kind:'check',position,content}] (микрорешение 4).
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
  v_mod_arts uuid[] := '{}';
  v_art_arts uuid[] := '{}';
  v_tag_arts uuid[] := '{}';
  v_flt_arts uuid[] := '{}';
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

  if v_plan.id is not null then
    -- include module: модуль и всё его поддерево
    with recursive inc_mod as (
      select i.include_id as id
      from public.run_plan_includes i
      where i.plan_id = v_plan.id and i.include_type = 'module'
      union
      select c.id from public.modules c join inc_mod p on c.parent_module_id = p.id
    )
    select coalesce(array_agg(distinct a.id), '{}'::uuid[]) into v_mod_arts
    from public.artifacts a
    where a.module_id in (select id from inc_mod);

    -- include artifact: только артефакты проекта плана (ссылка полиморфная)
    select coalesce(array_agg(distinct a.id), '{}'::uuid[]) into v_art_arts
    from public.run_plan_includes i
    join public.artifacts a on a.id = i.include_id
    join public.modules m on m.id = a.module_id
    where i.plan_id = v_plan.id and i.include_type = 'artifact'
      and m.project_id = p_project_id;

    -- include tag: артефакты с тегом клиента плана
    select coalesce(array_agg(distinct at.artifact_id), '{}'::uuid[]) into v_tag_arts
    from public.run_plan_includes i
    join public.tags t on t.id = i.include_id and t.client_id = v_client
    join public.artifact_tags at on at.tag_id = t.id
    where i.plan_id = v_plan.id and i.include_type = 'tag';

    -- фильтры плана: UNION результатов всех строк
    select coalesce(array_agg(distinct r.artifact_id), '{}'::uuid[]) into v_flt_arts
    from public.run_plan_filters pf
    cross join lateral public.resolve_run_filters(p_project_id, pf.filter)
      as r(artifact_id)
    where pf.plan_id = v_plan.id;
  end if;

  select coalesce(array_agg(distinct x), '{}'::uuid[]) into v_all
  from unnest(v_adhoc || v_mod_arts || v_art_arts || v_tag_arts || v_flt_arts) x;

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

comment on function public.create_test_run(uuid, uuid, uuid[], uuid, text) is
  'Создание прогона (running) с атомарной материализацией run_items: ад-хок-выборка и/или план (includes ∪ фильтры). Проверяет роль (tester/manager) и принадлежность плана/конфигурации/артефактов проекту; пустая выборка → exception (US-03).';

-- ----------------------------------------------------------------------------
-- Массовая фиксация результатов (US-06, D6: tester). Атомарность: если хотя
-- бы один id вне прогона — exception, вставок нет. Аудит — одна запись.
-- ----------------------------------------------------------------------------
create or replace function public.bulk_set_results(
  p_run_id uuid,
  p_item_ids uuid[],
  p_status text,
  p_comment text default null,
  p_actual_min integer default null)
returns integer
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_user  uuid := auth.uid();
  v_run   public.test_runs%rowtype;
  v_found int;
  v_total int;
  v_n     int;
begin
  if v_user is null then
    raise exception 'bulk_set_results: требуется авторизация' using errcode = '42501';
  end if;
  if p_status not in ('pass', 'fail', 'blocked', 'skip') then
    raise exception 'Недопустимый статус результата: %', p_status
      using errcode = '22023';
  end if;
  if p_actual_min is not null and p_actual_min < 0 then
    raise exception 'actual_min не может быть отрицательным' using errcode = '22023';
  end if;
  if p_item_ids is null or coalesce(array_length(p_item_ids, 1), 0) = 0 then
    raise exception 'Список элементов пуст' using errcode = '22023';
  end if;

  select * into v_run from public.test_runs where id = p_run_id;
  if v_run.id is null then
    raise exception 'Прогон не найден' using errcode = '22023';
  end if;
  if public.user_client_role(v_run.client_id) <> 'tester' then
    raise exception 'Недостаточно прав: фиксировать результаты может tester'
      using errcode = '42501';
  end if;
  if v_run.status = 'done' then
    raise exception 'Прогон закрыт: история неизменяема (ADR-0006 D1)'
      using errcode = '55006';
  end if;

  select count(distinct id) into v_found
  from public.run_items
  where run_id = p_run_id and id = any(p_item_ids);
  select count(distinct x) into v_total from unnest(p_item_ids) x;
  if v_found <> v_total then
    raise exception 'Часть элементов не найдена в прогоне' using errcode = '22023';
  end if;

  with target as (
    select distinct id from public.run_items
    where run_id = p_run_id and id = any(p_item_ids)
  )
  insert into public.run_results (run_item_id, status, actual_min, comment,
                                  executed_by, executed_at)
  select t.id, p_status, p_actual_min, p_comment, v_user, clock_timestamp()
  from target t;
  get diagnostics v_n = row_count;

  -- одна запись аудита на операцию (микрорешение 2: row-триггера на
  -- run_results нет — фиксации высокочастотны)
  insert into public.audit_log
    (client_id, user_id, table_name, record_id, action, changed_data)
  values
    (v_run.client_id, v_user, 'run_results', v_run.id, 'insert',
     jsonb_build_object(
       'op', 'bulk_set_results',
       'status', p_status,
       'comment', p_comment,
       'item_ids', (select coalesce(jsonb_agg(distinct x), '[]'::jsonb)
                    from unnest(p_item_ids) x),
       'affected_rows', v_n));

  return v_n;
end;
$fn$;

comment on function public.bulk_set_results(uuid, uuid[], text, text, integer) is
  'Массовая фиксация результатов (tester): по одному run_results на элемент, атомарно (чужой id откатывает пачку), одна запись аудита с affected_rows.';

-- ----------------------------------------------------------------------------
-- Массовое переназначение исполнителей (D6: manager). Аудит — штатным
-- триггером run_items (как при одиночном update). Уже назначенные не
-- трогаем — affected_rows честный.
-- ----------------------------------------------------------------------------
create or replace function public.bulk_reassign(
  p_run_id uuid,
  p_item_ids uuid[],
  p_assignee_id uuid default null)   -- null = снять назначение
returns integer
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_user  uuid := auth.uid();
  v_run   public.test_runs%rowtype;
  v_found int;
  v_total int;
  v_n     int;
begin
  if v_user is null then
    raise exception 'bulk_reassign: требуется авторизация' using errcode = '42501';
  end if;
  if p_item_ids is null or coalesce(array_length(p_item_ids, 1), 0) = 0 then
    raise exception 'Список элементов пуст' using errcode = '22023';
  end if;

  select * into v_run from public.test_runs where id = p_run_id;
  if v_run.id is null then
    raise exception 'Прогон не найден' using errcode = '22023';
  end if;
  if public.user_client_role(v_run.client_id) <> 'manager' then
    raise exception 'Недостаточно прав: назначать исполнителей может manager'
      using errcode = '42501';
  end if;
  if v_run.status = 'done' then
    raise exception 'Прогон закрыт: история неизменяема (ADR-0006 D1)'
      using errcode = '55006';
  end if;

  if p_assignee_id is not null and not exists (
    select 1 from public.client_members cm
    where cm.client_id = v_run.client_id
      and cm.user_id = p_assignee_id
      and cm.role in ('tester', 'manager')) then
    raise exception 'Исполнителем может быть только tester или manager клиента'
      using errcode = '22023';
  end if;

  select count(distinct id) into v_found
  from public.run_items
  where run_id = p_run_id and id = any(p_item_ids);
  select count(distinct x) into v_total from unnest(p_item_ids) x;
  if v_found <> v_total then
    raise exception 'Часть элементов не найдена в прогоне' using errcode = '22023';
  end if;

  update public.run_items ri
     set assignee_id = p_assignee_id
   where ri.run_id = p_run_id
     and ri.id = any(p_item_ids)
     and ri.assignee_id is distinct from p_assignee_id;
  get diagnostics v_n = row_count;

  return v_n;
end;
$fn$;

comment on function public.bulk_reassign(uuid, uuid[], uuid) is
  'Массовое переназначение исполнителей прогона (manager, прогон открыт); p_assignee_id = null снимает назначение.';

-- ----------------------------------------------------------------------------
-- Сводный worst-of статусов кейса в плане (US-02, D2): актуальный результат
-- каждого элемента (последний по executed_at) по всем прогонам плана,
-- затем fail > blocked > skip > pass. null — результатов нет.
-- Security invoker: под RLS вызывающего (участник видит только свой клиент).
-- ----------------------------------------------------------------------------
create or replace function public.plan_artifact_status(p_plan uuid, p_artifact uuid)
returns text
language sql
stable
set search_path = public
as $fn$
  with latest as (
    select distinct on (ri.id) rr.status
    from public.run_items ri
    join public.test_runs tr on tr.id = ri.run_id and tr.plan_id = p_plan
    join public.run_results rr on rr.run_item_id = ri.id
    where ri.artifact_id = p_artifact
    order by ri.id, rr.executed_at desc, rr.id
  )
  select case
    when bool_or(status = 'fail')    then 'fail'
    when bool_or(status = 'blocked') then 'blocked'
    when bool_or(status = 'skip')    then 'skip'
    when bool_or(status = 'pass')    then 'pass'
  end
  from latest;
$fn$;

comment on function public.plan_artifact_status(uuid, uuid) is
  'Worst-of сводный статус кейса в плане по актуальным результатам всех прогонов плана (fail > blocked > skip > pass); null — результатов нет.';

-- ----------------------------------------------------------------------------
-- US-04: удаление кейса в активном прогоне запрещено; после done — можно
-- (run_items.artifact_id → null, снапшоты остаются).
-- ----------------------------------------------------------------------------
create or replace function public.block_artifact_delete_in_active_run()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
begin
  if exists (
    select 1
    from public.run_items ri
    join public.test_runs tr on tr.id = ri.run_id
    where ri.artifact_id = old.id and tr.status <> 'done') then
    raise exception 'Кейс участвует в активном прогоне'
      using errcode = '23503';
  end if;
  return old;
end;
$fn$;

drop trigger if exists artifacts_block_delete_in_active_run on public.artifacts;
create trigger artifacts_block_delete_in_active_run
  before delete on public.artifacts
  for each row execute function public.block_artifact_delete_in_active_run();

-- ----------------------------------------------------------------------------
-- Execute: пишущие RPC — только authenticated (не anon/public);
-- читающие — authenticated (безопасны, работают под RLS вызывающего).
-- ----------------------------------------------------------------------------
revoke execute on function public.create_test_run(uuid, uuid, uuid[], uuid, text) from public;
grant  execute on function public.create_test_run(uuid, uuid, uuid[], uuid, text) to authenticated;

revoke execute on function public.bulk_set_results(uuid, uuid[], text, text, integer) from public;
grant  execute on function public.bulk_set_results(uuid, uuid[], text, text, integer) to authenticated;

revoke execute on function public.bulk_reassign(uuid, uuid[], uuid) from public;
grant  execute on function public.bulk_reassign(uuid, uuid[], uuid) to authenticated;

grant execute on function public.resolve_run_filters(uuid, jsonb) to authenticated;
grant execute on function public.preview_run_selection(uuid, jsonb, uuid[]) to authenticated;
grant execute on function public.plan_artifact_status(uuid, uuid) to authenticated;











