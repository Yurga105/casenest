-- ============================================================================
-- RLS-смоук-тесты Casenest, часть 3: таблицы прогонов W1 (миграция 00031).
-- Матрица ADR-0006 (D6) × docs/roles.md: роли × действия × таблицы,
-- неизменяемость после done (D1), поколоночные гранты, изоляция клиентов
-- («Ромашка» не видит и не может привязать сущности «Лютика»).
-- ============================================================================

-- Идемпотентность: чистим объекты прошлых прогонов (postgres вне RLS).
delete from public.test_runs    where title like 'RLS3%';
delete from public.run_plans    where title like 'RLS3%'
                                 or id = 'e1000000-0000-0000-0000-000000000001';
delete from public.milestones   where title like 'RLS3%';
delete from public.configurations where name like 'RLS3%'
                                 or id = 'e1000000-0000-0000-0000-000000000002';
delete from public.projects     where name = 'RLS3 Проект Л';

drop table if exists _test_results;
create temp table _test_results(name text, ok bool);
grant select, insert on _test_results to authenticated;

create or replace function pg_temp.assert_expect(cond boolean, test_name text)
returns void language plpgsql as $fn$
begin
  insert into _test_results values (test_name, cond);
  if not cond then raise warning 'FAIL: %', test_name; end if;
end $fn$;

-- ------------------------------------------------------------------
-- manager (Ромашка): создаёт словарь/веху/план/прогоны, назначает,
-- закрывает; D1 — после done ничего не меняется
-- ------------------------------------------------------------------
do $$
declare
  n int;
  v_plan uuid;
  v_ms uuid;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);
  perform set_config('role', 'authenticated', false);

  insert into public.configurations (client_id, name)
  values ('b0000000-0000-0000-0000-000000000001', 'RLS3 Конфиг Р');
  select count(*) into n from public.configurations where name = 'RLS3 Конфиг Р';
  perform pg_temp.assert_expect(n = 1, 'manager mozhet sozdat konfiguraciyu');

  insert into public.milestones (project_id, title, due_date)
  values ('c0000000-0000-0000-0000-000000000001', 'RLS3 Веха Р', current_date + 7)
  returning id into v_ms;
  perform pg_temp.assert_expect(v_ms is not null, 'manager mozhet sozdat vezhu');

  insert into public.run_plans (project_id, title, milestone_id, created_by)
  values ('c0000000-0000-0000-0000-000000000001', 'RLS3 План Р', v_ms,
          'a1000000-0000-0000-0000-000000000002')
  returning id into v_plan;
  perform pg_temp.assert_expect(v_plan is not null, 'manager mozhet sozdat plan s vezhoi');

  insert into public.run_plan_includes (plan_id, include_type, include_id)
  values (v_plan, 'artifact', 'f0000000-0000-0000-0000-000000000001');
  select count(*) into n from public.run_plan_includes where plan_id = v_plan;
  perform pg_temp.assert_expect(n = 1, 'manager mozhet dobavit vklyuchenie v plan');

  insert into public.run_plan_filters (plan_id, filter)
  values (v_plan, '{"priority":"critical"}');
  select count(*) into n from public.run_plan_filters where plan_id = v_plan;
  perform pg_temp.assert_expect(n = 1, 'manager mozhet dobavit filtr v plan');

  -- W1-5 (миграция 00033): редактор планов — title/статус/веха
  update public.run_plans
     set title = 'RLS3 План Р2', status = 'draft', milestone_id = null
   where id = v_plan;
  select count(*) into n from public.run_plans
   where id = v_plan and title = 'RLS3 План Р2'
     and status = 'draft' and milestone_id is null;
  perform pg_temp.assert_expect(n = 1, 'manager pravit plan (title, status, vezha)');

  update public.run_plans
     set title = 'RLS3 План Р', status = 'active', milestone_id = v_ms
   where id = v_plan;
  select count(*) into n from public.run_plans
   where id = v_plan and title = 'RLS3 План Р'
     and status = 'active' and milestone_id = v_ms;
  perform pg_temp.assert_expect(n = 1, 'plan vozvrashchen k iskhodnym znacheniyam');

  begin
    update public.run_plans set client_id = null where id = v_plan;
    perform pg_temp.assert_expect(false, 'client_id plana zashchischen grantom');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'client_id plana zashchischen grantom');
  end;

  -- редактор выборки: замена целиком (delete + insert, W1-5)
  delete from public.run_plan_includes where plan_id = v_plan;
  delete from public.run_plan_filters where plan_id = v_plan;
  select count(*) into n from public.run_plan_includes where plan_id = v_plan;
  perform pg_temp.assert_expect(n = 0, 'manager ochischaet vyborku i filtry plana');

  insert into public.run_plan_includes (plan_id, include_type, include_id)
  values (v_plan, 'artifact', 'f0000000-0000-0000-0000-000000000001');
  insert into public.run_plan_filters (plan_id, filter)
  values (v_plan, '{"priority":"critical"}');
  select count(*) into n from public.run_plan_filters where plan_id = v_plan;
  perform pg_temp.assert_expect(n = 1, 'vyborka plana vosstanovlena');

  insert into public.test_runs (project_id, plan_id, title, created_by)
  values ('c0000000-0000-0000-0000-000000000001', v_plan,
          'RLS3 Прогон Р (из плана)', 'a1000000-0000-0000-0000-000000000002');
  insert into public.test_runs (project_id, title, created_by)
  values ('c0000000-0000-0000-0000-000000000001', 'RLS3 Прогон Р (открытый)',
          'a1000000-0000-0000-0000-000000000002');
  select count(*) into n from public.test_runs where title like 'RLS3 Прогон Р%';
  perform pg_temp.assert_expect(n = 2, 'manager mozhet sozdat progony (iz plana i ad-hok)');

  -- run_items материализует только RPC W1-3; элементы для тестов — от владельца
  perform set_config('role', 'postgres', false);
  insert into public.run_items (run_id, artifact_id, title_snapshot, position)
  select r.id, 'f0000000-0000-0000-0000-000000000001', 'RLS3 item A1', 1
    from public.test_runs r where r.title = 'RLS3 Прогон Р (из плана)';
  insert into public.run_items (run_id, artifact_id, title_snapshot, position)
  select r.id, 'f0000000-0000-0000-0000-000000000002', 'RLS3 item A2', 2
    from public.test_runs r where r.title = 'RLS3 Прогон Р (из плана)';
  insert into public.run_items (run_id, artifact_id, title_snapshot, position)
  select r.id, 'f0000000-0000-0000-0000-000000000001', 'RLS3 item B1', 1
    from public.test_runs r where r.title = 'RLS3 Прогон Р (открытый)';
  perform set_config('role', 'authenticated', false);

  begin
    insert into public.run_items (run_id, title_snapshot)
    select id, 'RLS3 item hak' from public.test_runs
     where title = 'RLS3 Прогон Р (открытый)';
    perform pg_temp.assert_expect(false, 'pryamoi insert run_items zapreschen (RPC-only)');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'pryamoi insert run_items zapreschen (RPC-only)');
  end;

  begin
    insert into public.run_results (run_item_id, status, executed_by)
    select id, 'pass', 'a1000000-0000-0000-0000-000000000002'
      from public.run_items where title_snapshot = 'RLS3 item B1';
    perform pg_temp.assert_expect(false, 'manager NE fiksiruet rezultaty (tester-only)');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'manager NE fiksiruet rezultaty (tester-only)');
  end;

  update public.run_items
     set assignee_id = 'a1000000-0000-0000-0000-000000000003', estimated_min = 15
   where title_snapshot = 'RLS3 item B1';
  select count(*) into n from public.run_items
   where title_snapshot = 'RLS3 item B1'
     and assignee_id = 'a1000000-0000-0000-0000-000000000003'
     and estimated_min = 15;
  perform pg_temp.assert_expect(n = 1, 'manager naznachaet ispolnitelya i vremya');

  begin
    update public.run_items set title_snapshot = 'RLS3 hak'
     where title_snapshot = 'RLS3 item B1';
    perform pg_temp.assert_expect(false, 'title_snapshot zashchischen grantom');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'title_snapshot zashchischen grantom');
  end;

  begin
    update public.test_runs set config_id = null
     where title = 'RLS3 Прогон Р (из плана)';
    perform pg_temp.assert_expect(false, 'update test_runs razreshen tolko dlya status');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'update test_runs razreshen tolko dlya status');
  end;

  update public.test_runs set status = 'done'
   where title = 'RLS3 Прогон Р (из плана)';
  select count(*) into n from public.test_runs
   where title = 'RLS3 Прогон Р (из плана)' and status = 'done';
  perform pg_temp.assert_expect(n = 1, 'manager zakryvaet progon (status=done)');

  -- D1: закрытый прогон неизменяем — назначение отклоняется (0 строк)
  update public.run_items set assignee_id = 'a1000000-0000-0000-0000-000000000003'
   where title_snapshot = 'RLS3 item A1';
  select count(*) into n from public.run_items
   where title_snapshot = 'RLS3 item A1' and assignee_id is not null;
  perform pg_temp.assert_expect(n = 0, 'posle done naznachenie zaprescheno (D1)');

  -- удаление планов политиками не разрешено: default-deny, строка остаётся
  delete from public.run_plans where title = 'RLS3 План Р';
  select count(*) into n from public.run_plans where title = 'RLS3 План Р';
  perform pg_temp.assert_expect(n = 1, 'udalenie planov zaprescheno (deny)');
end $$;

-- ------------------------------------------------------------------
-- tester (Ромашка+Лютик): прогоны и результаты — да; вехи/назначение — нет;
-- создаёт структуру и данные в Лютике; закрывает свой ад-хок (D6)
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  perform set_config('role', 'authenticated', false);

  begin
    insert into public.milestones (project_id, title, due_date)
    values ('c0000000-0000-0000-0000-000000000001', 'RLS3 Веха хак', current_date + 7);
    perform pg_temp.assert_expect(false, 'tester NE mozhet sozdat vezhu (manager-only)');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'tester NE mozhet sozdat vezhu (manager-only)');
  end;

  insert into public.test_runs (project_id, title, created_by)
  values ('c0000000-0000-0000-0000-000000000001', 'RLS3 Прогон Р (тестера)',
          'a1000000-0000-0000-0000-000000000003');
  select count(*) into n from public.test_runs where title = 'RLS3 Прогон Р (тестера)';
  perform pg_temp.assert_expect(n = 1, 'tester mozhet sozdat ad-hok progon');

  perform set_config('role', 'postgres', false);
  insert into public.run_items (run_id, artifact_id, title_snapshot, position)
  select r.id, 'f0000000-0000-0000-0000-000000000003', 'RLS3 item C1', 1
    from public.test_runs r where r.title = 'RLS3 Прогон Р (тестера)';
  perform set_config('role', 'authenticated', false);

  insert into public.run_results (run_item_id, status, executed_by)
  select id, 'pass', 'a1000000-0000-0000-0000-000000000003'
    from public.run_items where title_snapshot = 'RLS3 item B1';
  select count(*) into n from public.run_results
   where status = 'pass'
     and executed_by = 'a1000000-0000-0000-0000-000000000003';
  perform pg_temp.assert_expect(n = 1, 'tester fiksiruet rezultat v otkrytom progone');

  begin
    insert into public.run_results (run_item_id, status, executed_by)
    select id, 'pass', 'a1000000-0000-0000-0000-000000000002'
      from public.run_items where title_snapshot = 'RLS3 item B1';
    perform pg_temp.assert_expect(false, 'tester NE fiksiruet ot chuzhogo imeni');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'tester NE fiksiruet ot chuzhogo imeni');
  end;

  begin
    insert into public.run_results (run_item_id, status, executed_by)
    select id, 'fail', 'a1000000-0000-0000-0000-000000000003'
      from public.run_items where title_snapshot = 'RLS3 item A1';
    perform pg_temp.assert_expect(false, 'posle done rezultat zapreschen (D1)');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'posle done rezultat zapreschen (D1)');
  end;

  -- USING-политика отсекает строку: UPDATE завершается 0 строк, без ошибки
  update public.run_items set estimated_min = 5
   where title_snapshot = 'RLS3 item B1';
  select count(*) into n from public.run_items
   where title_snapshot = 'RLS3 item B1' and estimated_min = 5;
  perform pg_temp.assert_expect(n = 0, 'tester NE naznachaet ispolnitelya (manager-only)');
  update public.test_runs set status = 'done'
   where title = 'RLS3 Прогон Р (открытый)';
  select count(*) into n from public.test_runs
   where title = 'RLS3 Прогон Р (открытый)' and status = 'done';
  perform pg_temp.assert_expect(n = 0, 'tester NE mozhet zakryt chuzhoi progon');

  -- Лютик: tester создаёт структуру (ревизия ADR-0004) и данные прогона
  insert into public.projects (client_id, name)
  values ('b0000000-0000-0000-0000-000000000002', 'RLS3 Проект Л');
  select count(*) into n from public.projects where name = 'RLS3 Проект Л';
  perform pg_temp.assert_expect(n = 1, 'tester sozdaet proekt v svoyem kliente');

  insert into public.run_plans (id, project_id, title, created_by)
  values ('e1000000-0000-0000-0000-000000000001',
          (select id from public.projects where name = 'RLS3 Проект Л'),
          'RLS3 План Л', 'a1000000-0000-0000-0000-000000000003');
  select count(*) into n from public.run_plans
   where id = 'e1000000-0000-0000-0000-000000000001';
  perform pg_temp.assert_expect(n = 1, 'tester mozhet sozdat plan v svoyem kliente');

  -- W1-5: tester — соавтор планов (D6), правит в своём клиенте
  update public.run_plans
     set title = 'RLS3 План Л2', status = 'draft'
   where id = 'e1000000-0000-0000-0000-000000000001';
  select count(*) into n from public.run_plans
   where id = 'e1000000-0000-0000-0000-000000000001'
     and title = 'RLS3 План Л2' and status = 'draft';
  perform pg_temp.assert_expect(n = 1, 'tester pravit plan v svoyem kliente');

  insert into public.configurations (id, client_id, name)
  values ('e1000000-0000-0000-0000-000000000002',
          'b0000000-0000-0000-0000-000000000002', 'RLS3 Конфиг Л');
  select count(*) into n from public.configurations
   where id = 'e1000000-0000-0000-0000-000000000002';
  perform pg_temp.assert_expect(n = 1, 'tester mozhet sozdat konfiguraciyu v svoyem kliente');

  insert into public.test_runs (project_id, title, created_by)
  select id, 'RLS3 Прогон Л', 'a1000000-0000-0000-0000-000000000003'
    from public.projects where name = 'RLS3 Проект Л';
  select count(*) into n from public.test_runs where title = 'RLS3 Прогон Л';
  perform pg_temp.assert_expect(n = 1, 'tester mozhet sozdat progon v svoyem kliente');

  -- D6: создатель ад-хока закрывает свой прогон
  update public.test_runs set status = 'done'
   where title = 'RLS3 Прогон Р (тестера)';
  select count(*) into n from public.test_runs
   where title = 'RLS3 Прогон Р (тестера)' and status = 'done';
  perform pg_temp.assert_expect(n = 1, 'sozdatel ad-hoka zakryvaet svoi progon (D6)');
end $$;

-- ------------------------------------------------------------------
-- изоляция клиентов: manager Ромашки не видит и не привязывает
-- сущности Лютика (план/конфиг с фиксированными id e1000000-…)
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);
  perform set_config('role', 'authenticated', false);

  begin
    insert into public.test_runs (project_id, plan_id, title, created_by)
    values ('c0000000-0000-0000-0000-000000000001',
            'e1000000-0000-0000-0000-000000000001',
            'RLS3 Прогон хак план', 'a1000000-0000-0000-0000-000000000002');
    perform pg_temp.assert_expect(false, 'plan chuzhogo klienta otklonyaetsya');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'plan chuzhogo klienta otklonyaetsya');
  end;

  begin
    insert into public.test_runs (project_id, config_id, title, created_by)
    values ('c0000000-0000-0000-0000-000000000001',
            'e1000000-0000-0000-0000-000000000002',
            'RLS3 Прогон хак конфиг', 'a1000000-0000-0000-0000-000000000002');
    perform pg_temp.assert_expect(false, 'konfiguraciya chuzhogo klienta otklonyaetsya');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'konfiguraciya chuzhogo klienta otklonyaetsya');
  end;

  select count(*) into n from public.test_runs where title = 'RLS3 Прогон Л';
  perform pg_temp.assert_expect(n = 0, 'manager Ромашки NE vidit progony Лютика');
  select count(*) into n from public.run_plans
   where id = 'e1000000-0000-0000-0000-000000000001';
  perform pg_temp.assert_expect(n = 0, 'manager Ромашки NE vidit plany Лютика');
  select count(*) into n from public.configurations
   where id = 'e1000000-0000-0000-0000-000000000002';
  perform pg_temp.assert_expect(n = 0, 'manager Ромашки NE vidit konfigi Лютика');
end $$;

-- ------------------------------------------------------------------
-- admin (Ромашка+Лютик): только чтение — прогоны не его контур (D6)
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000001', false);
  perform set_config('role', 'authenticated', false);

  select count(*) into n from public.test_runs where title like 'RLS3%';
  perform pg_temp.assert_expect(n = 4, 'admin vidit progony oboih klientov (chtenie)');

  begin
    insert into public.run_plans (project_id, title, created_by)
    values ('c0000000-0000-0000-0000-000000000001', 'RLS3 План хак',
            'a1000000-0000-0000-0000-000000000001');
    perform pg_temp.assert_expect(false, 'admin NE mozhet sozdat plan');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'admin NE mozhet sozdat plan');
  end;

  -- W1-5: admin — только чтение планов (D6: прогоны — не его контур)
  update public.run_plans set status = 'archived' where title like 'RLS3%';
  select count(*) into n from public.run_plans where status = 'archived';
  perform pg_temp.assert_expect(n = 0, 'admin NE pravit plany');

  begin
    insert into public.test_runs (project_id, title, created_by)
    values ('c0000000-0000-0000-0000-000000000001', 'RLS3 Прогон хак админ',
            'a1000000-0000-0000-0000-000000000001');
    perform pg_temp.assert_expect(false, 'admin NE mozhet sozdat progon');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'admin NE mozhet sozdat progon');
  end;

  begin
    insert into public.milestones (project_id, title, due_date)
    values ('c0000000-0000-0000-0000-000000000001', 'RLS3 Веха хак админ',
            current_date + 7);
    perform pg_temp.assert_expect(false, 'admin NE mozhet sozdat vezhu');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'admin NE mozhet sozdat vezhu');
  end;

  begin
    insert into public.run_results (run_item_id, status, executed_by)
    select id, 'pass', 'a1000000-0000-0000-0000-000000000001'
      from public.run_items where title_snapshot = 'RLS3 item B1';
    perform pg_temp.assert_expect(false, 'admin NE fiksiruet rezultaty');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'admin NE fiksiruet rezultaty');
  end;
end $$;

-- ------------------------------------------------------------------
-- viewer (только Ромашка): всё видит, ничего не пишет; изоляция Лютика
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000004', false);
  perform set_config('role', 'authenticated', false);

  select count(*) into n from public.test_runs where title like 'RLS3%';
  perform pg_temp.assert_expect(n = 3, 'viewer vidit progony Ромашки (3 iz 4)');
  select count(*) into n from public.run_plans where title like 'RLS3%';
  perform pg_temp.assert_expect(n = 1, 'viewer vidit plan Ромашки');
  select count(*) into n from public.milestones where title like 'RLS3%';
  perform pg_temp.assert_expect(n = 1, 'viewer vidit vezhi Ромашки');
  select count(*) into n from public.configurations where name like 'RLS3%';
  perform pg_temp.assert_expect(n = 1, 'viewer vidit konfigi Ромашки');
  select count(*) into n from public.run_results;
  perform pg_temp.assert_expect(n = 1, 'viewer vidit rezultaty');

  select count(*) into n from public.test_runs where title = 'RLS3 Прогон Л';
  perform pg_temp.assert_expect(n = 0, 'viewer NE vidit progony Лютика');
  select count(*) into n from public.projects where name = 'RLS3 Проект Л';
  perform pg_temp.assert_expect(n = 0, 'viewer NE vidit proekty Лютика');

  begin
    insert into public.run_plans (project_id, title, created_by)
    values ('c0000000-0000-0000-0000-000000000001', 'RLS3 План хак вьюер',
            'a1000000-0000-0000-0000-000000000004');
    perform pg_temp.assert_expect(false, 'viewer NE mozhet sozdat plan');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'viewer NE mozhet sozdat plan');
  end;

  -- W1-5: viewer — только чтение планов
  update public.run_plans set status = 'archived' where title like 'RLS3%';
  select count(*) into n from public.run_plans where status = 'archived';
  perform pg_temp.assert_expect(n = 0, 'viewer NE pravit plany');

  delete from public.run_plan_filters
   where plan_id in (select id from public.run_plans where title like 'RLS3%');
  select count(*) into n
   from public.run_plan_filters pf
   join public.run_plans p on p.id = pf.plan_id
   where p.title like 'RLS3%';
  perform pg_temp.assert_expect(n = 1, 'viewer NE udalyaet filtry plana');

  update public.run_items set estimated_min = 1
   where title_snapshot = 'RLS3 item B1';
  select count(*) into n from public.run_items
   where title_snapshot = 'RLS3 item B1' and estimated_min = 1;
  perform pg_temp.assert_expect(n = 0, 'viewer NE mozhet menyat naznacheniya');
end $$;

select count(*) filter (where ok) as passed,
       count(*) as total,
       (count(*) = count(*) filter (where ok)) as all_green
from _test_results;

-- Итог через NOTICE/WARNING: node-pg для multi-statement запросов
-- не возвращает rows итогового SELECT.
do $$
declare
  v_total  int;
  v_passed int;
begin
  select count(*)::int, count(*) filter (where ok)::int
    into v_total, v_passed
    from _test_results;
  if v_passed = v_total then
    raise notice 'SUMMARY: % / % passed - ALL GREEN', v_passed, v_total;
  else
    raise warning 'SUMMARY: % / % passed - FAILED', v_passed, v_total;
  end if;
end $$;

-- ------------------------------------------------------------------
-- Финальная уборка: набор не должен оставлять хвосты для повторных
-- прогонов наборов 1/2 (проверялось «admin vidit 2 proekta»).
-- При SQL-ошибке весь батч откатывается одной неявной транзакцией,
-- поэтому хвостов не остаётся и в случае падения.
-- ------------------------------------------------------------------
do $$
begin
  perform set_config('role', 'postgres', false);
  delete from public.test_runs where title like 'RLS3%';
  delete from public.run_plans
   where title like 'RLS3%' or id = 'e1000000-0000-0000-0000-000000000001';
  delete from public.milestones where title like 'RLS3%';
  delete from public.configurations
   where name like 'RLS3%' or id = 'e1000000-0000-0000-0000-000000000002';
  delete from public.projects where name = 'RLS3 Проект Л';
end $$;
