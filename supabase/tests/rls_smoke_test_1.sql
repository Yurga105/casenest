-- ============================================================================
-- RLS-смоук-тесты Casenest, часть 1: admin и manager.
-- Запускать после миграций и seed:
--   psql -f supabase/tests/rls_smoke_test_1.sql
--   psql -f supabase/tests/rls_smoke_test_2.sql
-- ============================================================================

create temp table _test_results(name text, ok bool);
-- assert_expect вставляет из-под роли authenticated (set_config('role')),
-- поэтому temp-таблице нужны явные права.
grant select, insert on _test_results to authenticated;

-- Идемпотентность: чистим объекты прошлых прогонов (postgres вне RLS,
-- сначала листья, затем родители — чтобы не упереться в FK).
delete from public.artifacts where title like 'Artefakt testera%';
delete from public.tags where name in ('Teg admina', 'Teg testera');
delete from public.projects where name = 'Test project manager';
delete from public.clients where name = 'Vasilek (test)';

create or replace function pg_temp.assert_expect(cond boolean, test_name text)
returns void language plpgsql as $fn$
begin
  insert into _test_results values (test_name, cond);
  if not cond then raise warning 'FAIL: %', test_name; end if;
end $fn$;

-- ------------------------------------------------------------------
-- admin Ромашки: видит 2 клиента, создаёт клиента и становится его админом
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000001', false);
  perform set_config('role', 'authenticated', false);

  select count(*) into n from public.clients;
  perform pg_temp.assert_expect(n = 2, 'admin vidit 2 klienta');

  select count(*) into n from public.projects;
  perform pg_temp.assert_expect(n = 2, 'admin vidit 2 proekta');

  insert into public.clients (name) values ('Vasilek (test)');
  perform set_config('role', 'postgres', false);
  select count(*) into n from public.client_members m
    join public.clients c on c.id = m.client_id
   where c.name = 'Vasilek (test)' and m.role = 'admin'
     and m.user_id = 'a1000000-0000-0000-0000-000000000001';
  perform pg_temp.assert_expect(n = 1, 'sozdatel klienta stal admin');

  -- Новая модель (ADR-0004): admin не авторит кейсы, но ведёт словарь тегов.
  perform set_config('role', 'authenticated', false);
  begin
    insert into public.artifacts (module_id, type, title)
    values ('d0000000-0000-0000-0000-000000000001', 'test_case',
            'Artefakt admina');
    perform pg_temp.assert_expect(false, 'admin NE mozhet sozdat artefakt');
  exception when insufficient_privilege or check_violation then
    perform pg_temp.assert_expect(true, 'admin NE mozhet sozdat artefakt');
  end;

  insert into public.tags (client_id, name)
  values ('b0000000-0000-0000-0000-000000000001', 'Teg admina');
  select count(*) into n from public.tags where name = 'Teg admina';
  perform pg_temp.assert_expect(n = 1, 'admin mozhet sozdat teg');
end $$;

-- ------------------------------------------------------------------
-- manager: видит только Ромашку, может проект, НЕ может участника
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000002', false);
  perform set_config('role', 'authenticated', false);

  select count(*) into n from public.clients;
  perform pg_temp.assert_expect(n = 1, 'manager vidit tolko svoi klient');

  insert into public.projects (client_id, name)
  values ('b0000000-0000-0000-0000-000000000001', 'Test project manager');
  select count(*) into n from public.projects where name = 'Test project manager';
  perform pg_temp.assert_expect(n = 1, 'manager mozhet sozdat proekt');

  -- Клиентский цикл — только admin (ревизия ADR-0004).
  begin
    insert into public.clients (name) values ('Klient managera');
    perform pg_temp.assert_expect(false, 'manager NE mozhet sozdat klienta');
  exception when insufficient_privilege or check_violation then
    perform pg_temp.assert_expect(true, 'manager NE mozhet sozdat klienta');
  end;

  begin
    insert into public.client_members (client_id, user_id, role)
    values ('b0000000-0000-0000-0000-000000000001',
            'a1000000-0000-0000-0000-000000000003', 'tester');
    perform pg_temp.assert_expect(false, 'manager NE mozhet dobavlyat uchastnikov');
  exception when insufficient_privilege or check_violation then
    perform pg_temp.assert_expect(true, 'manager NE mozhet dobavlyat uchastnikov');
  end;

  -- Новая модель (ADR-0004): manager — только структура, не авторит кейсы.
  begin
    insert into public.artifacts (module_id, type, title)
    values ('d0000000-0000-0000-0000-000000000001', 'test_case',
            'Artefakt managera');
    perform pg_temp.assert_expect(false, 'manager NE mozhet sozdat artefakt');
  exception when insufficient_privilege or check_violation then
    perform pg_temp.assert_expect(true, 'manager NE mozhet sozdat artefakt');
  end;
end $$;

select count(*) filter (where ok) as passed,
       count(*) as total,
       (count(*) = count(*) filter (where ok)) as all_green
from _test_results;

-- Итог дублируем через NOTICE/WARNING: node-pg для multi-statement запросов
-- не возвращает rows/fields итогового SELECT.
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
