-- ============================================================================
-- Casenest W1: RLS-политики таблиц прогонов (созданы миграцией 00030,
-- до сих пор deny-all) по матрице ADR-0006 (D6) и docs/roles.md.
--
-- Чтение — любой участник клиента. Во всех таблицах волны client_id
-- денормализован в самой строке (fill_client_id_runs), поэтому политики
-- идут напрямую через user_client_role(client_id) — без хелперов-цепочек.
--
-- Запись:
--   tester + manager — run_plans, run_plan_includes, run_plan_filters,
--                      configurations, test_runs (создание планов/прогонов/
--                      конфигураций; ADR-0006 D6);
--   manager          — milestones (D6: вехи — менеджерский контур, W1-12;
--                      сведение списка из плана воркера W1-2 к ADR — приоритет
--                      за ADR), закрытие прогона, назначение исполнителей;
--   tester           — run_results (фиксация результатов, D6);
--   admin, viewer    — только чтение (прогоны — не таксономия и не контент
--                      админа, ADR-0006 «минусы/риски»).
--
-- D1 (неизменяемость после закрытия): update run_items и insert run_results
--   разрешены только в открытый прогон (хелперы run_is_open/run_item_is_open);
--   закрытие test_runs — однократный переход running → done
--   (using status <> 'done' → with check status = 'done').
--
-- Изоляция ссылок: plan_id/config_id (test_runs) и milestone_id (run_plans)
--   проверяются exists-подзапросом под RLS вызывающего — цель чужого клиента
--   невидима, вставка отклоняется.
--
-- Поколоночная защита (RLS-политики не умеют ограничивать колонки — гранты):
--   test_runs — update только status; run_items — update только assignee_id,
--   estimated_min. RPC W1-3 выполняются security definer от владельца —
--   гранты роли authenticated их не касаются.
--
-- Удаления планов/прогонов/элементов/результатов политиками не разрешены
--   (deny): жизненный цикл — статусы (archived/done), история снапшотов
--   неизменяема (D1). Исключение — словари: configurations (tester+manager,
--   использованные прогонами защищает FK on delete restrict) и milestones
--   (manager; run_plans.milestone_id — on delete set null).
-- ============================================================================

-- Хелперы открытости прогона (D1). Security definer, как user_client_role*
-- (миграция 00002): читают test_runs в обход RLS без рекурсии политик.
create or replace function public.run_is_open(p_run uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.test_runs
                 where id = p_run and status <> 'done')
$$;

create or replace function public.run_item_is_open(p_run_item uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from public.run_items ri
    join public.test_runs r on r.id = ri.run_id
    where ri.id = p_run_item and r.status <> 'done')
$$;

-- ------------------------------------------------------------------------------
-- Чтение: участник клиента (8 таблиц)
-- ------------------------------------------------------------------------------
create policy configurations_select_member on public.configurations
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy milestones_select_member on public.milestones
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy run_plans_select_member on public.run_plans
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy run_plan_includes_select_member on public.run_plan_includes
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy run_plan_filters_select_member on public.run_plan_filters
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy test_runs_select_member on public.test_runs
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy run_items_select_member on public.run_items
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy run_results_select_member on public.run_results
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

-- ------------------------------------------------------------------------------
-- Планы: создание — tester/manager; вехи — manager; конфигурации — словарь
-- ------------------------------------------------------------------------------
create policy run_plans_insert_author on public.run_plans
  for insert to authenticated
  with check (
    (select public.user_client_role(client_id)) in ('tester', 'manager')
    and created_by = auth.uid()
    -- веха чужого клиента невидима под RLS — привязка отклоняется
    and (milestone_id is null
         or exists (select 1 from public.milestones m
                    where m.id = milestone_id))
  );

create policy run_plan_includes_insert_author on public.run_plan_includes
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) in ('tester', 'manager'));

create policy run_plan_filters_insert_author on public.run_plan_filters
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) in ('tester', 'manager'));

-- Конфигурации — словарь клиента (CRUD для UI W1-5); используемые прогонами
-- защищает FK configurations ← test_runs (on delete restrict).
create policy configurations_insert_author on public.configurations
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) in ('tester', 'manager'));

create policy configurations_update_author on public.configurations
  for update to authenticated
  using ((select public.user_client_role(client_id)) in ('tester', 'manager'))
  with check ((select public.user_client_role(client_id)) in ('tester', 'manager'));

create policy configurations_delete_author on public.configurations
  for delete to authenticated
  using ((select public.user_client_role(client_id)) in ('tester', 'manager'));

-- Вехи — менеджерский контур (ADR-0006 D6, W1-12).
create policy milestones_insert_manager on public.milestones
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) = 'manager');

create policy milestones_update_manager on public.milestones
  for update to authenticated
  using ((select public.user_client_role(client_id)) = 'manager')
  with check ((select public.user_client_role(client_id)) = 'manager');

create policy milestones_delete_manager on public.milestones
  for delete to authenticated
  using ((select public.user_client_role(client_id)) = 'manager');

-- ------------------------------------------------------------------------------
-- Прогоны: создание — tester/manager; закрытие — manager либо создатель
-- ад-хока (D6: иначе «прогон для себя» вечно висит running)
-- ------------------------------------------------------------------------------
create policy test_runs_insert_author on public.test_runs
  for insert to authenticated
  with check (
    (select public.user_client_role(client_id)) in ('tester', 'manager')
    and created_by = auth.uid()
    -- план и конфигурация чужого клиента невидимы под RLS — отклоняется
    and (plan_id is null
         or exists (select 1 from public.run_plans p
                    where p.id = plan_id))
    and (config_id is null
         or exists (select 1 from public.configurations c
                    where c.id = config_id))
  );

create policy test_runs_update_close on public.test_runs
  for update to authenticated
  using (
    status <> 'done'  -- закрытый прогон неизменяем (D1)
    and (
      (select public.user_client_role(client_id)) = 'manager'
      or (created_by = auth.uid() and plan_id is null)
    )
  )
  with check (status = 'done');  -- единственный разрешённый переход

-- ------------------------------------------------------------------------------
-- Элементы прогона: прямые insert/delete — только RPC W1-3 (security definer);
-- ручной update — назначение исполнителя и оценка времени, manager, прогон открыт
-- ------------------------------------------------------------------------------
create policy run_items_update_manager on public.run_items
  for update to authenticated
  using (
    (select public.user_client_role(client_id)) = 'manager'
    and (select public.run_is_open(run_id))
  )
  with check (
    (select public.user_client_role(client_id)) = 'manager'
    and (select public.run_is_open(run_id))
  );

-- ------------------------------------------------------------------------------
-- Результаты: фиксирует tester, от своего имени, в открытый прогон.
-- Перезапись до done — новой строкой (D1); после done — запрещена.
-- ------------------------------------------------------------------------------
create policy run_results_insert_tester on public.run_results
  for insert to authenticated
  with check (
    (select public.user_client_role(client_id)) = 'tester'
    and (select public.run_item_is_open(run_item_id))
    and executed_by = auth.uid()
  );

-- ------------------------------------------------------------------------------
-- Поколоночная защита: у authenticated отзывается широкий update, выдаётся
-- только на разрешённые политиками колонки (RLS здесь бессилен).
-- ------------------------------------------------------------------------------
revoke update on public.test_runs from authenticated;
grant update (status) on public.test_runs to authenticated;

revoke update on public.run_items from authenticated;
grant update (assignee_id, estimated_min) on public.run_items to authenticated;
