-- ============================================================================
-- RLS-смоук-тесты Casenest, часть 4: RPC прогонов (миграция 00032, W1-3).
-- Сценарии: материализация ад-хок/плана (includes ∪ фильтры, US-01/02/03),
-- снапшоты (US-04), bulk-атомарность и аудит одной записью (US-06, D6),
-- worst-of по прогонам плана (US-02, D2), блок удаления кейса (US-04),
-- изоляция клиентов, роли (viewer/admin не создают прогоны).
-- ============================================================================

-- Идемпотентность: чистим объекты прошлых прогонов (postgres вне RLS).
delete from public.projects     where name = 'RLS4 Проект Л';
delete from public.test_runs    where title like 'RLS4%' or title like 'Прогон: RLS4%';
delete from public.run_plans    where title like 'RLS4%';
delete from public.configurations where name like 'RLS4%';
delete from public.artifacts    where title like 'RLS4%';
delete from public.tags         where name like 'RLS4%';
delete from public.modules      where name = 'RLS4 Модуль';

drop table if exists _test_results;
create temp table _test_results(name text, ok bool);
grant select, insert on _test_results to authenticated;

-- id сущностей между do-блоками (одна транзакция батча node-pg)
drop table if exists _rls4;
create temp table _rls4(k text primary key, id uuid);
grant select, insert, update on _rls4 to authenticated;

create or replace function pg_temp.assert_expect(cond boolean, test_name text)
returns void language plpgsql as $fn$
begin
  insert into _test_results values (test_name, cond);
  if not cond then raise warning 'FAIL: %', test_name; end if;
end $fn$;

-- ------------------------------------------------------------------
-- manager (Ромашка): готовит кейсы/план/конфигурации, прогон из плана,
-- проверяет preview и валидацию JSONB-фильтров
-- ------------------------------------------------------------------
do $$
declare
  n        int;
  v_module uuid;
  v_t1     uuid;
  v_t2     uuid;
  v_a1     uuid;
  v_a2     uuid;
  v_a3     uuid;
  v_plan   uuid;
  v_cfg1   uuid;
  v_cfg2   uuid;
  v_run    uuid;
  v_plan_bad uuid;
begin
  perform set_config('role', 'authenticated', false);

  -- теги — словарь администратора (ADR-0004: теги — таксономия админа)
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000001', false);
  insert into public.tags (client_id, name) values
    ('b0000000-0000-0000-0000-000000000001', 'RLS4 тег 1')
  returning id into v_t1;
  insert into public.tags (client_id, name) values
    ('b0000000-0000-0000-0000-000000000001', 'RLS4 тег 2')
  returning id into v_t2;

  -- модуль — структура, создаёт manager
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);
  insert into public.modules (project_id, name) values
    ('c0000000-0000-0000-0000-000000000001', 'RLS4 Модуль')
  returning id into v_module;

  -- контент пишет tester (ADR-0004): A1 кейс с 2 шагами (тег 1),
  -- A2 чек-лист с 2 пунктами (тег 1), A3 кейс (тег 2)
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  insert into public.artifacts (module_id, type, title, priority, status, created_by)
  values (v_module, 'test_case', 'RLS4 Кейс A1', 'critical', 'active',
          'a1000000-0000-0000-0000-000000000003')
  returning id into v_a1;
  insert into public.steps (artifact_id, position, action, expected_result) values
    (v_a1, 0, 'Действие 1', 'Ожидание 1'),
    (v_a1, 1, 'Действие 2', 'Ожидание 2');
  insert into public.artifact_tags values (v_a1, v_t1);

  insert into public.artifacts (module_id, type, title, priority, status, created_by)
  values (v_module, 'checklist', 'RLS4 Чек-лист A2', 'low', 'active',
          'a1000000-0000-0000-0000-000000000003')
  returning id into v_a2;
  insert into public.checklist_items (artifact_id, position, content) values
    (v_a2, 0, 'Пункт 1'),
    (v_a2, 1, 'Пункт 2');
  insert into public.artifact_tags values (v_a2, v_t1);

  insert into public.artifacts (module_id, type, title, priority, status, created_by)
  values (v_module, 'test_case', 'RLS4 Кейс A3', 'high', 'active',
          'a1000000-0000-0000-0000-000000000003')
  returning id into v_a3;
  insert into public.steps (artifact_id, position, action) values
    (v_a3, 0, 'Действие A3');
  insert into public.artifact_tags values (v_a3, v_t2);

  insert into _rls4 values ('t1', v_t1), ('t2', v_t2), ('a1', v_a1),
         ('a2', v_a2), ('a3', v_a3), ('module', v_module);

  -- план и прогоны — менеджерский контур
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);

  -- план: include тег 1 (→ A1, A2) ∪ фильтр «тег 2, обновлён за 30 дней» (→ A3)
  insert into public.run_plans (project_id, title, created_by)
  values ('c0000000-0000-0000-0000-000000000001', 'RLS4 План',
          'a1000000-0000-0000-0000-000000000002')
  returning id into v_plan;
  insert into public.run_plan_includes (plan_id, include_type, include_id)
  values (v_plan, 'tag', v_t1);
  insert into public.run_plan_filters (plan_id, filter)
  values (v_plan, '{"tag_names":["RLS4 тег 2"],"updated_within_days":30}'::jsonb);
  insert into _rls4 values ('plan', v_plan);

  insert into public.configurations (client_id, name) values
    ('b0000000-0000-0000-0000-000000000001', 'RLS4 Конфиг 1')
  returning id into v_cfg1;
  insert into public.configurations (client_id, name) values
    ('b0000000-0000-0000-0000-000000000001', 'RLS4 Конфиг 2')
  returning id into v_cfg2;
  insert into _rls4 values ('cfg1', v_cfg1), ('cfg2', v_cfg2);

  -- прогон из плана с конфигурацией (US-02)
  select public.create_test_run('c0000000-0000-0000-0000-000000000001', v_plan,
                                null, v_cfg1, 'RLS4 Прогон из плана 1')
  into v_run;
  insert into _rls4 values ('run_p1', v_run);
  perform pg_temp.assert_expect(v_run is not null, 'manager sozdaet progon iz plana');

  select count(*) into n from public.run_items where run_id = v_run;
  perform pg_temp.assert_expect(n = 3, 'materializaciya plana: 3 elementa (tag + filtr)');

  select count(*) into n from public.run_items
  where run_id = v_run and artifact_id in (v_a1, v_a2, v_a3);
  perform pg_temp.assert_expect(n = 3, 'v plan voshli imenno A1, A2, A3');

  select count(*) into n from public.test_runs
  where id = v_run and plan_id = v_plan and config_id = v_cfg1 and status = 'running';
  perform pg_temp.assert_expect(n = 1, 'progon svyazan s planom i konfiguraciey, running');

  -- прогон из плана без названия → автозаголовок из плана
  select public.create_test_run('c0000000-0000-0000-0000-000000000001', v_plan)
  into v_run;
  insert into _rls4 values ('run_p2', v_run);
  select count(*) into n from public.test_runs
  where id = v_run and title = 'Прогон: RLS4 План';
  perform pg_temp.assert_expect(n = 1, 'avtozagolovok progona iz nazvaniya plana');

  -- предпросмотр (W1-5): тот же SQL, под RLS вызывающего
  select count(*) into n from public.preview_run_selection(
    'c0000000-0000-0000-0000-000000000001',
    '{"tag_names":["RLS4 тег 2"],"updated_within_days":30}'::jsonb);
  perform pg_temp.assert_expect(n = 1, 'preview filtra: tolko A3');

  select count(*) into n from public.preview_run_selection(
    'c0000000-0000-0000-0000-000000000001', null, array[v_a1, v_a2]);
  perform pg_temp.assert_expect(n = 2, 'preview ad-hok spiska: A1 i A2');

  -- предпросмотр целого плана (p_plan, миграция 00033): то же ядро
  -- plan_selection, что материализует create_test_run
  select count(*) into n from public.preview_run_selection(
    'c0000000-0000-0000-0000-000000000001', null, null, v_plan);
  perform pg_temp.assert_expect(n = 3, 'preview plana: tot zhe nabor (A1, A2, A3)');

  select count(*) into n from public.preview_run_selection(
    'c0000000-0000-0000-0000-000000000001',
    '{"tag_names":["RLS4 тег 2"],"priority":"high"}'::jsonb, array[v_a1],
    v_plan);
  perform pg_temp.assert_expect(n = 3, 'preview: plan ob edinyaetsya s filtrom i ad-hok');

  -- валидация фильтров (US-03 + защита от опечаток UI)
  insert into public.run_plans (project_id, title, created_by)
  values ('c0000000-0000-0000-0000-000000000001', 'RLS4 План пустой',
          'a1000000-0000-0000-0000-000000000002')
  returning id into v_plan_bad;
  insert into public.run_plan_filters (plan_id, filter)
  values (v_plan_bad, '{"tag_names":["RLS4 тег 2"],"priority":"critical"}'::jsonb);

  -- предпросмотр пустого плана — 0 элементов (создание прогона отклонит)
  select count(*) into n from public.preview_run_selection(
    'c0000000-0000-0000-0000-000000000001', null, null, v_plan_bad);
  perform pg_temp.assert_expect(n = 0, 'preview pustogo plana: 0 elementov');

  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001',
                                   v_plan_bad, null, null, 'RLS4 Пустой прогон');
    perform pg_temp.assert_expect(false, 'pustaya vyborka otklonyaetsya (US-03)');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Фильтр не вернул кейсов%',
                                  'pustaya vyborka otklonyaetsya (US-03)');
  end;

  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001', null,
                                   '{}'::uuid[], null, 'RLS4 Пусто ад-хок');
    perform pg_temp.assert_expect(false, 'ad-hok bez keisov otklonyaetsya');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Фильтр не вернул кейсов%',
                                  'ad-hok bez keisov otklonyaetsya');
  end;

  -- каждый негативный кейс — отдельный план (все фильтры плана
  -- материализуются вместе, общий план смешал бы исключения)
  insert into public.run_plans (project_id, title, created_by)
  values ('c0000000-0000-0000-0000-000000000001', 'RLS4 План ключ',
          'a1000000-0000-0000-0000-000000000002')
  returning id into v_plan_bad;
  insert into public.run_plan_filters (plan_id, filter)
  values (v_plan_bad, '{"foo":1}'::jsonb);
  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001',
                                   v_plan_bad, null, null, 'RLS4 Плохой ключ');
    perform pg_temp.assert_expect(false, 'neizvestnyi klyuch filtra otklonyaetsya');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Неизвестный ключ%',
                                  'neizvestnyi klyuch filtra otklonyaetsya');
  end;

  insert into public.run_plans (project_id, title, created_by)
  values ('c0000000-0000-0000-0000-000000000001', 'RLS4 План приоритет',
          'a1000000-0000-0000-0000-000000000002')
  returning id into v_plan_bad;
  insert into public.run_plan_filters (plan_id, filter)
  values (v_plan_bad, '{"priority":"urgent"}'::jsonb);
  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001',
                                   v_plan_bad, null, null, 'RLS4 Плохой priority');
    perform pg_temp.assert_expect(false, 'musorny priority otklonyaetsya');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Недопустимое значение priority%',
                                  'musorny priority otklonyaetsya');
  end;
end $$;

-- ------------------------------------------------------------------
-- tester (Ромашка): ад-хок прогон, снапшоты, bulk-фиксации, аудит
-- ------------------------------------------------------------------
do $$
declare
  n          int;
  v_a1       uuid := (select id from _rls4 where k = 'a1');
  v_a2       uuid := (select id from _rls4 where k = 'a2');
  v_run      uuid;
  v_item1    uuid;
  v_item2    uuid;
  v_snap     jsonb;
  v_latest   text;
  v_affected int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  perform set_config('role', 'authenticated', false);

  -- ад-хок в порядке отметки [A2, A1] (US-01)
  select public.create_test_run('c0000000-0000-0000-0000-000000000001', null,
                                array[v_a2, v_a1], null, 'RLS4 Ад-хок')
  into v_run;
  insert into _rls4 values ('run_adhoc', v_run);
  perform pg_temp.assert_expect(v_run is not null, 'tester sozdaet ad-hok progon');

  select count(*) into n from public.run_items where run_id = v_run;
  perform pg_temp.assert_expect(n = 2, 'ad-hok materializuet 2 elementa');

  select id into v_item1 from public.run_items
  where run_id = v_run and artifact_id = v_a2;
  select id into v_item2 from public.run_items
  where run_id = v_run and artifact_id = v_a1;
  insert into _rls4 values ('item_a2', v_item1), ('item_a1', v_item2);

  -- порядок отметки сохранён: A2 (первый отмечен) раньше A1
  select count(*) into n from public.run_items
  where run_id = v_run
    and ((artifact_id = v_a2 and position = 1) or (artifact_id = v_a1 and position = 2));
  perform pg_temp.assert_expect(n = 2, 'poryadok otmetki sohranen (A2 -> A1)');

  -- снапшот чек-листа: единый формат kind=check (микрорешение 4)
  select steps_snapshot into v_snap from public.run_items where id = v_item1;
  perform pg_temp.assert_expect(
    jsonb_array_length(v_snap) = 2
    and v_snap -> 0 ->> 'kind' = 'check'
    and v_snap -> 0 ->> 'content' = 'Пункт 1'
    and v_snap -> 1 ->> 'content' = 'Пункт 2',
    'checklist snapshot v edinom formate kind=check');

  -- снапшот кейса: kind=step, action + expected_result
  select steps_snapshot into v_snap from public.run_items where id = v_item2;
  perform pg_temp.assert_expect(
    jsonb_array_length(v_snap) = 2
    and v_snap -> 0 ->> 'kind' = 'step'
    and v_snap -> 0 ->> 'action' = 'Действие 1'
    and v_snap -> 0 ->> 'expected_result' = 'Ожидание 1',
    'steps snapshot s action i expected_result');

  select count(*) into n from public.test_runs
  where id = v_run and status = 'running' and plan_id is null
    and config_id is null
    and created_by = 'a1000000-0000-0000-0000-000000000003';
  perform pg_temp.assert_expect(n = 1, 'ad-hok: running, bez plana, sozdan testerom');

  -- US-04: правка кейса после старта НЕ меняет снапшоты идущего прогона
  update public.artifacts set title = 'RLS4 Кейс A1 (правка)' where id = v_a1;
  insert into public.steps (artifact_id, position, action) values (v_a1, 2, 'Шаг 3');
  select count(*) into n from public.run_items
  where id = v_item2 and title_snapshot = 'RLS4 Кейс A1'
    and jsonb_array_length(steps_snapshot) = 2;
  perform pg_temp.assert_expect(n = 1, 'pravka keisa ne menyayet snapshot idushego progona');

  -- bulk-фиксация (US-06): две записи, один аудит
  select public.bulk_set_results(v_run, array[v_item1, v_item2], 'pass',
                                 'RLS4 bulk pass', 25)
  into v_affected;
  perform pg_temp.assert_expect(v_affected = 2, 'bulk_set_results vozvrashaet 2');

  select count(*) into n from public.run_results
  where run_item_id in (v_item1, v_item2) and status = 'pass'
    and actual_min = 25 and comment = 'RLS4 bulk pass'
    and executed_by = 'a1000000-0000-0000-0000-000000000003';
  perform pg_temp.assert_expect(n = 2, 'sozdany 2 run_results s ispolnitelem-testerom');

  select count(*) into n from public.audit_log
  where table_name = 'run_results' and record_id = v_run
    and changed_data ->> 'op' = 'bulk_set_results'
    and (changed_data ->> 'affected_rows')::int = 2;
  perform pg_temp.assert_expect(n = 1, 'audit: ODNA zapis bulk s affected_rows=2');

  -- перезапись до done (D1): позднейший результат актуален
  perform pg_sleep(0.02);
  select public.bulk_set_results(v_run, array[v_item2], 'fail') into v_affected;
  perform pg_temp.assert_expect(v_affected = 1, 'perezapis fail ot delicatno');

  select distinct on (rr.run_item_id) rr.status into v_latest
  from public.run_results rr
  where rr.run_item_id = v_item2
  order by rr.run_item_id, rr.executed_at desc;
  perform pg_temp.assert_expect(v_latest = 'fail',
    'aktualen poslednii rezultat po executed_at (D1)');

  -- атомарность: чужой элемент отклоняет пачку целиком
  declare
    v_foreign uuid := (select ri.id from public.run_items ri
                       join _rls4 x on x.k = 'run_p1' and ri.run_id = x.id
                       limit 1);
  begin
    select public.bulk_set_results(v_run, array[v_foreign, v_item1], 'skip')
    into v_affected;
    perform pg_temp.assert_expect(false, 'chuzhoi element otklonyaet pachku');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Часть элементов не найдена%',
                                  'chuzhoi element otklonyaet pachku');
  end;

  select count(*) into n from public.run_results
  where run_item_id = v_item1 and status = 'skip';
  perform pg_temp.assert_expect(n = 0, 'atomarnost: chastichnyh vstavok net (US-06)');

  -- валидация аргументов
  begin
    perform public.bulk_set_results(v_run, '{}'::uuid[], 'pass');
    perform pg_temp.assert_expect(false, 'pustoi spisok otklonyaetsya');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Список элементов пуст%',
                                  'pustoi spisok otklonyaetsya');
  end;

  begin
    perform public.bulk_set_results(v_run, array[v_item1], 'urgent');
    perform pg_temp.assert_expect(false, 'musorny status rezultata otklonyaetsya');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Недопустимый статус%',
                                  'musorny status rezultata otklonyaetsya');
  end;

  -- D6: назначение — менеджерское
  begin
    perform public.bulk_reassign(v_run, array[v_item1],
                                 'a1000000-0000-0000-0000-000000000003');
    perform pg_temp.assert_expect(false, 'tester NE mozet massovo naznachat (D6)');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Недостаточно прав%',
                                  'tester NE mozet massovo naznachat (D6)');
  end;

  -- bulk для worst-of: прогон из плана №1 — pass по A1/A2
  declare
    v_p1  uuid := (select id from _rls4 where k = 'run_p1');
    v_p2  uuid := (select id from _rls4 where k = 'run_p2');
    v_i1  uuid; v_i2  uuid; v_i3  uuid; v_i4 uuid;
  begin
    select id into v_i1 from public.run_items where run_id = v_p1 and artifact_id = v_a1;
    select id into v_i2 from public.run_items where run_id = v_p1 and artifact_id = v_a2;
    select id into v_i3 from public.run_items where run_id = v_p2 and artifact_id = v_a1;
    select id into v_i4 from public.run_items where run_id = v_p2 and artifact_id = v_a2;
    perform public.bulk_set_results(v_p1, array[v_i1, v_i2], 'pass');
    perform pg_sleep(0.02);
    perform public.bulk_set_results(v_p2, array[v_i3], 'fail');
    perform public.bulk_set_results(v_p2, array[v_i4], 'blocked');
  end;
end $$;

-- ------------------------------------------------------------------
-- viewer и admin: прогоны создают только tester/manager (D6, US-01)
-- ------------------------------------------------------------------
do $$
declare
  v_a1 uuid := (select id from _rls4 where k = 'a1');
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000004', false);
  perform set_config('role', 'authenticated', false);
  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001', null,
                                   array[v_a1], null, 'RLS4 Хак viewer');
    perform pg_temp.assert_expect(false, 'viewer NE mozhet sozdat progon');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Недостаточно прав%',
                                  'viewer NE mozhet sozdat progon');
  end;

  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000001', false);
  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001', null,
                                   array[v_a1], null, 'RLS4 Хак admin');
    perform pg_temp.assert_expect(false, 'admin NE mozhet sozdat progon');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Недостаточно прав%',
                                  'admin NE mozhet sozdat progon');
  end;
end $$;

-- ------------------------------------------------------------------
-- изоляция клиентов: сущности Лютика нельзя протащить в проект Ромашки
-- (тот же пользователь — tester в обоих клиентах)
-- ------------------------------------------------------------------
do $$
declare
  v_prj  uuid;
  v_mod  uuid;
  v_l1   uuid;
  v_plan uuid;
  v_cfg  uuid;
  v_a1   uuid := (select id from _rls4 where k = 'a1');
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  perform set_config('role', 'authenticated', false);

  -- tester Лютика готовит свой проект/кейс/план/конфигурацию
  insert into public.projects (client_id, name)
  values ('b0000000-0000-0000-0000-000000000002', 'RLS4 Проект Л')
  returning id into v_prj;
  insert into public.modules (project_id, name) values (v_prj, 'RLS4 Модуль Л')
  returning id into v_mod;
  insert into public.artifacts (module_id, type, title, priority, status, created_by)
  values (v_mod, 'test_case', 'RLS4 Кейс L1', 'high', 'active',
          'a1000000-0000-0000-0000-000000000003')
  returning id into v_l1;
  insert into public.run_plans (project_id, title, created_by)
  values (v_prj, 'RLS4 План Л', 'a1000000-0000-0000-0000-000000000003')
  returning id into v_plan;
  insert into public.configurations (client_id, name)
  values ('b0000000-0000-0000-0000-000000000002', 'RLS4 Конфиг Л')
  returning id into v_cfg;

  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001', null,
                                   array[v_l1], null, 'RLS4 Хак кейс Л');
    perform pg_temp.assert_expect(false, 'chuzhoi keis ne popadaet v progon');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Артефакт не найден в проекте%',
                                  'chuzhoi keis ne popadaet v progon');
  end;

  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001', v_plan,
                                   null, null, 'RLS4 Хак план Л');
    perform pg_temp.assert_expect(false, 'chuzhoi plan otklonyaetsya');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%План не найден в проекте%',
                                  'chuzhoi plan otklonyaetsya');
  end;

  begin
    perform public.create_test_run('c0000000-0000-0000-0000-000000000001', null,
                                   array[v_a1], v_cfg, 'RLS4 Хак конфиг Л');
    perform pg_temp.assert_expect(false, 'chuzhaya konfiguraciya otklonyaetsya');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Конфигурация не найдена%',
                                  'chuzhaya konfiguraciya otklonyaetsya');
  end;

  -- preview под RLS: участник видит свой проект (1 кейс high)
  declare
    v_cnt int;
  begin
    select count(*) into v_cnt
    from public.preview_run_selection(v_prj, '{"priority":"high"}'::jsonb);
    perform pg_temp.assert_expect(v_cnt = 1, 'preview vidit svoy proekt (L1)');
  end;

  insert into _rls4 values ('prj_l', v_prj);
end $$;

-- ------------------------------------------------------------------
-- manager (Ромашка): worst-of плана, «идущий прогон не втягивает»,
-- bulk_reassign, закрытие, блок удаления кейса (US-04)
-- ------------------------------------------------------------------
do $$
declare
  n          int;
  v_p1       uuid := (select id from _rls4 where k = 'run_p1');
  v_p3       uuid;
  v_plan     uuid := (select id from _rls4 where k = 'plan');
  v_module   uuid := (select id from _rls4 where k = 'module');
  v_t2       uuid := (select id from _rls4 where k = 't2');
  v_a1       uuid := (select id from _rls4 where k = 'a1');
  v_a2       uuid := (select id from _rls4 where k = 'a2');
  v_a3       uuid := (select id from _rls4 where k = 'a3');
  v_a4       uuid;
  v_status   text;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);
  perform set_config('role', 'authenticated', false);

  -- worst-of по прогонам плана (US-02): A1 pass+fail → fail; A2 pass+blocked → blocked
  select public.plan_artifact_status(v_plan, v_a1) into v_status;
  perform pg_temp.assert_expect(v_status = 'fail', 'worst-of: pass+fail = fail');
  select public.plan_artifact_status(v_plan, v_a2) into v_status;
  perform pg_temp.assert_expect(v_status = 'blocked', 'worst-of: pass+blocked = blocked');
  select public.plan_artifact_status(v_plan, v_a3) into v_status;
  perform pg_temp.assert_expect(v_status is null, 'bez rezultatov status = null');

  -- preview чужого проекта под RLS: проект невидим → пусто, без утечки
  -- (без exception: внешний join пуст и фильтр не вычисляется)
  declare
    v_cnt int;
  begin
    select count(*) into v_cnt from public.preview_run_selection(
      (select id from _rls4 where k = 'prj_l'), '{"priority":"high"}'::jsonb);
    perform pg_temp.assert_expect(v_cnt = 0, 'preview chuzhogo proekta pust (RLS)');
  end;

  -- «идущий прогон не втягивает новые кейсы» (US-03): A4 подходит под фильтр
  -- (кейс пишет tester — ADR-0004)
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  insert into public.artifacts (module_id, type, title, priority, status, created_by)
  values (v_module, 'test_case', 'RLS4 Кейс A4', 'high', 'active',
          'a1000000-0000-0000-0000-000000000003')
  returning id into v_a4;
  insert into public.artifact_tags values (v_a4, v_t2);
  insert into _rls4 values ('a4', v_a4);
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);

  select count(*) into n from public.run_items where run_id = v_p1;
  perform pg_temp.assert_expect(n = 3, 'idushii progon NE vtyagivaet novyi keis');

  select public.create_test_run('c0000000-0000-0000-0000-000000000001', v_plan,
                                null, null, 'RLS4 Прогон из плана 3')
  into v_p3;
  insert into _rls4 values ('run_p3', v_p3);
  select count(*) into n from public.run_items where run_id = v_p3;
  perform pg_temp.assert_expect(n = 4, 'novyi progon vtyanul i novyi keis (4)');

  -- bulk_reassign (US-08/D6)
  declare
    v_i1       uuid;
    v_i2       uuid;
    v_affected int;
  begin
    select id into v_i1 from public.run_items
    where run_id = v_p3 and artifact_id = v_a1;
    select id into v_i2 from public.run_items
    where run_id = v_p3 and artifact_id = v_a2;
    select public.bulk_reassign(v_p3, array[v_i1, v_i2],
                                'a1000000-0000-0000-0000-000000000003')
    into v_affected;
    perform pg_temp.assert_expect(v_affected = 2, 'bulk_reassign naznachaet 2');

    select count(*) into n from public.run_items
    where id in (v_i1, v_i2)
      and assignee_id = 'a1000000-0000-0000-0000-000000000003';
    perform pg_temp.assert_expect(n = 2, 'assignee ustanovlen u oboih');

    select public.bulk_reassign(v_p3, array[v_i1, v_i2],
                                'a1000000-0000-0000-0000-000000000003')
    into v_affected;
    perform pg_temp.assert_expect(v_affected = 0, 'povtornoe naznachenie = 0 izmeneniy');
  end;

  begin
    perform public.bulk_reassign(v_p3,
                                 array[(select ri.id from public.run_items ri
                                        where ri.run_id = v_p3 and ri.artifact_id = v_a1 limit 1)],
                                 'a1000000-0000-0000-0000-000000000004');
    perform pg_temp.assert_expect(false, 'viewer NE mozhet byt ispolnitelem');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%только tester или manager%',
                                  'viewer NE mozhet byt ispolnitelem');
  end;

  begin
    perform public.bulk_set_results(v_p3,
                                    array[(select ri.id from public.run_items ri
                                           where ri.run_id = v_p3 and ri.artifact_id = v_a1 limit 1)],
                                    'pass');
    perform pg_temp.assert_expect(false, 'manager NE fiksiruet rezultaty (D6)');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Недостаточно прав%',
                                  'manager NE fiksiruet rezultaty (D6)');
  end;

  -- закрытие ад-хока manager'ом (D6)
  update public.test_runs set status = 'done'
  where id = (select id from _rls4 where k = 'run_adhoc');
  select count(*) into n from public.test_runs
  where id = (select id from _rls4 where k = 'run_adhoc') and status = 'done';
  perform pg_temp.assert_expect(n = 1, 'manager zakryvaet progon (status=done)');

  -- US-04: удаление кейса в активном прогоне запрещено (удаляет tester)
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  begin
    delete from public.artifacts where id = v_a4;
    perform pg_temp.assert_expect(false, 'udalenie keisa v aktivnom progone zaprescheno');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%активном прогоне%',
                                  'udalenie keisa v aktivnom progone zaprescheno');
  end;
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);

  -- после done удаление можно, история сохраняется
  update public.test_runs set status = 'done' where id = v_p3;
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  delete from public.artifacts where id = v_a4;
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);
  select count(*) into n from public.run_items
  where run_id = v_p3 and artifact_id is null
    and title_snapshot = 'RLS4 Кейс A4';
  perform pg_temp.assert_expect(n = 1,
    'posle done udalenie vozmozhno, snapshot sohranen (artifact_id null)');
end $$;

-- ------------------------------------------------------------------
-- tester: после done результаты неизменяемы (D1)
-- ------------------------------------------------------------------
do $$
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  perform set_config('role', 'authenticated', false);
  begin
    perform public.bulk_set_results(
      (select id from _rls4 where k = 'run_adhoc'),
      array[(select id from _rls4 where k = 'item_a1')], 'pass');
    perform pg_temp.assert_expect(false, 'posle done rezultaty neizmenyaemy (D1)');
  exception when others then
    perform pg_temp.assert_expect(sqlerrm like '%Прогон закрыт%',
                                  'posle done rezultaty neizmenyaemy (D1)');
  end;
end $$;

select count(*) filter (where ok) as passed,
       count(*) as total,
       (count(*) = count(*) filter (where ok)) as all_green
from _test_results;

-- Итог через NOTICE/WARNING (node-pg multi-statement не возвращает rows).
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
-- Финальная уборка: RLS4-данные не должны оставлять хвостов для наборов
-- 1–3 (порядок: прогоны → планы → артефакты → теги → модули; проект
-- Лютика каскадирует сам). audit_log append-only — записи прошлых
-- прогонов не мешают (фильтрация по record_id текущих сущностей).
-- ------------------------------------------------------------------
do $$
begin
  perform set_config('role', 'postgres', false);
  delete from public.projects
   where name = 'RLS4 Проект Л';
  delete from public.test_runs
   where title like 'RLS4%' or title like 'Прогон: RLS4%';
  delete from public.run_plans
   where title like 'RLS4%';
  delete from public.configurations
   where name like 'RLS4%';
  delete from public.artifacts
   where title like 'RLS4%';
  delete from public.tags
   where name like 'RLS4%';
  delete from public.modules
   where name = 'RLS4 Модуль';
end $$;









