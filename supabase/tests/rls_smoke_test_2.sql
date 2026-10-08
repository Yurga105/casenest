-- ============================================================================
-- RLS-смоук-тесты Casenest, часть 2: tester, viewer, посторонний, аудит.
-- Запускать после rls_smoke_test_1.sql (в той же сессии psql не обязательно:
-- результаты считаются по своей temp-таблице).
-- ============================================================================

-- Таблица результатов: drop на случай запуска 1 и 2 в одной сессии.
drop table if exists _test_results;
-- Идемпотентность: чистим объекты прошлых прогонов (postgres вне RLS).
delete from public.artifacts where title like 'Artefakt testera%';
delete from public.modules where name like 'Modul testera%';
delete from public.clients where name = 'Klient postoronnego';
-- Посторонний для bootstrap-теста: audit-триггер создания клиента пишет
-- user_id с FK на profiles, а profiles_id_fkey требует auth.users
-- (профиль создастся триггером on_auth_user_created, как в seed).
insert into auth.users
  (instance_id, id, aud, role, email, encrypted_password,
   email_confirmed_at, created_at, updated_at,
   raw_app_meta_data, raw_user_meta_data,
   confirmation_token, recovery_token,
   email_change_token_new, email_change_token_current,
   phone_change_token, email_change, phone, phone_change)
values
  ('00000000-0000-0000-0000-000000000000',
   'a1000000-0000-0000-0000-000000000009', 'authenticated', 'authenticated',
   'stranger@casenest.local', crypt('casenest123', gen_salt('bf')),
   now(), now(), now(), '{"provider":"email","providers":["email"]}', '{}',
   md5(random()::text || 'p1'), md5(random()::text || 'p2'),
   md5(random()::text || 'p3'), md5(random()::text || 'p4'),
   md5(random()::text || 'p5'), '', NULL, '')
on conflict (id) do nothing;
insert into public.profiles (id, email, full_name)
values ('a1000000-0000-0000-0000-000000000009',
        'stranger@casenest.local', 'Посторонний Постороннев')
on conflict (id) do update set full_name = excluded.full_name;
delete from public.tags where name = 'Teg testera';
delete from public.audit_log
 where table_name = 'artifacts' and action = 'update'
   and changed_data -> 'new' ->> 'title' = 'Artefakt testera v2';

create temp table _test_results(name text, ok bool);
-- assert_expect вставляет из-под роли authenticated (set_config('role')),
-- поэтому temp-таблице нужны явные права.
grant select, insert on _test_results to authenticated;

create or replace function pg_temp.assert_expect(cond boolean, test_name text)
returns void language plpgsql as $fn$
begin
  insert into _test_results values (test_name, cond);
  if not cond then raise warning 'FAIL: %', test_name; end if;
end $fn$;

-- ------------------------------------------------------------------
-- tester: артефакты (создание/удаление), структура (ревизия ADR-0004),
-- НЕ может тег-словарь
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  perform set_config('role', 'authenticated', false);

  insert into public.artifacts (module_id, type, title)
  values ('d0000000-0000-0000-0000-000000000001', 'test_case', 'Artefakt testera');
  select count(*) into n from public.artifacts where title = 'Artefakt testera';
  perform pg_temp.assert_expect(n = 1, 'tester mozhet sozdat artefakt');

  -- Ревизия ADR-0004 (2026-10-07): tester ведёт структуру наравне
  -- с manager/admin. Каскадный баг аудита (бэклог 010) закрыт миграцией
  -- 20260101000021: модуль удаляем С артефактом и шагом внутри.
  insert into public.modules (project_id, name)
  values ('c0000000-0000-0000-0000-000000000001', 'Modul testera');
  select count(*) into n from public.modules where name = 'Modul testera';
  perform pg_temp.assert_expect(n = 1, 'tester mozhet sozdat modul');

  update public.modules set name = 'Modul testera v2'
   where name = 'Modul testera';
  select count(*) into n from public.modules where name = 'Modul testera v2';
  perform pg_temp.assert_expect(n = 1, 'tester mozhet pereimenovat modul');

  insert into public.artifacts (module_id, type, title)
  select id, 'test_case', 'Artefakt v module'
    from public.modules where name = 'Modul testera v2';
  insert into public.steps (artifact_id, position, action)
  select id, 1, 'Shag v module'
    from public.artifacts where title = 'Artefakt v module';

  delete from public.modules where name = 'Modul testera v2';
  select count(*) into n from public.modules where name like 'Modul testera%';
  perform pg_temp.assert_expect(n = 0, 'tester udalyaet modul s kontentom (kaskad 010)');

  -- Новая модель (ADR-0004): удаление кейсов — прерогатива тестировщика.
  -- Бэклог 010 (закрыт 20260101000021): артефакт СО ШАГОМ И ПУНКТОМ —
  -- каскадное удаление больше не ломает аудит (client_id в самой строке).
  insert into public.artifacts (module_id, type, title)
  values ('d0000000-0000-0000-0000-000000000001', 'test_case',
          'Artefakt na udalenie');
  insert into public.steps (artifact_id, position, action)
  select id, 1, 'Udalit kaskadom'
    from public.artifacts where title = 'Artefakt na udalenie';
  insert into public.checklist_items (artifact_id, position, content)
  select id, 1, 'Punkt na udalenie'
    from public.artifacts where title = 'Artefakt na udalenie';
  delete from public.artifacts where title = 'Artefakt na udalenie';
  select count(*) into n from public.artifacts where title = 'Artefakt na udalenie';
  perform pg_temp.assert_expect(n = 0, 'tester udalyaet artefakt so shagami (kaskad 010)');

  -- Словарь тегов ведёт только admin.
  begin
    insert into public.tags (client_id, name)
    values ('b0000000-0000-0000-0000-000000000001', 'Teg testera');
    perform pg_temp.assert_expect(false, 'tester NE mozhet sozdat teg');
  exception when insufficient_privilege or check_violation then
    perform pg_temp.assert_expect(true, 'tester NE mozhet sozdat teg');
  end;

  -- Клиентский цикл — только admin (ревизия ADR-0004).
  begin
    insert into public.clients (name) values ('Klient testera');
    perform pg_temp.assert_expect(false, 'tester NE mozhet sozdat klienta');
  exception when insufficient_privilege or check_violation then
    perform pg_temp.assert_expect(true, 'tester NE mozhet sozdat klienta');
  end;
end $$;

-- ------------------------------------------------------------------
-- viewer: чтение есть, записи нет; посторонний не видит ничего
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000004', false);
  perform set_config('role', 'authenticated', false);
  select count(*) into n from public.artifacts;
  perform pg_temp.assert_expect(n = 11, 'viewer vidit artefakty');

  begin
    insert into public.artifacts (module_id, type, title)
    values ('d0000000-0000-0000-0000-000000000001', 'test_case', 'Artefakt vjuera');
    perform pg_temp.assert_expect(false, 'viewer NE mozhet sozdat artefakt');
  exception when insufficient_privilege or check_violation then
    perform pg_temp.assert_expect(true, 'viewer NE mozhet sozdat artefakt');
  end;

  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000009', false);
  select count(*) into n from public.clients;
  perform pg_temp.assert_expect(n = 0, 'postoronnii ne vidit klientov');

  -- Bootstrap (ревизия ADR-0004): пользователь без клиентов создаёт
  -- первый и становится его admin.
  insert into public.clients (name) values ('Klient postoronnego');
  select count(*) into n from public.clients where name = 'Klient postoronnego';
  perform pg_temp.assert_expect(n = 1, 'novichok mozhet sozdat pervogo klienta');
  perform set_config('role', 'postgres', false);
  select count(*) into n from public.client_members m
    join public.clients c on c.id = m.client_id
   where c.name = 'Klient postoronnego' and m.role = 'admin'
     and m.user_id = 'a1000000-0000-0000-0000-000000000009';
  perform pg_temp.assert_expect(n = 1, 'novichok stal adminom novogo klienta');
  perform set_config('role', 'authenticated', false);
end $$;

-- ------------------------------------------------------------------
-- audit_log: update фиксируется с diff, прямой insert запрещён
-- ------------------------------------------------------------------
do $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000003', false);
  perform set_config('role', 'authenticated', false);
  update public.artifacts set title = 'Artefakt testera v2'
   where title = 'Artefakt testera';

  perform set_config('request.jwt.claim.sub', 'a1000000-0000-0000-0000-000000000001', false);
  select count(*) into n from public.audit_log
   where table_name = 'artifacts' and action = 'update'
     and changed_data -> 'new' ->> 'title' = 'Artefakt testera v2';
  perform pg_temp.assert_expect(n = 1, 'audit_log fiksiruet update s diff');

  -- Бэклог 010: каскадное удаление детей аудитируется с корректным client_id
  select count(*) into n from public.audit_log
   where table_name = 'steps' and action = 'delete'
     and changed_data ->> 'action' = 'Udalit kaskadom';
  perform pg_temp.assert_expect(n >= 1, 'audit fiksiruet kaskadnoe udalenie shaga (010)');

  begin
    insert into public.audit_log (client_id, table_name, action)
    values ('b0000000-0000-0000-0000-000000000001', 'artifacts', 'insert');
    perform pg_temp.assert_expect(false, 'pryamoi insert v audit_log zapreschen');
  exception when insufficient_privilege then
    perform pg_temp.assert_expect(true, 'pryamoi insert v audit_log zapreschen');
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
