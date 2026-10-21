-- ============================================================================
-- Casenest: учётная запись синхронизационного бота для scripts/cn_sync.
--
-- Запуск от postgres против стенда (из корня репо; порт БД см. deploy/.env):
--   docker cp scripts/provision_sync_bot.sql casenest-db-1:/tmp/bot.sql
--   docker exec casenest-db-1 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /tmp/bot.sql
--
-- Бот — машинный принципал: НЕ участник клиентов (роли — людям), в UI не
-- логинится. cn_sync находит его по email в profiles и проставляет created_by,
-- поэтому у выгруженных артефактов виден автор «Casenest Sync Bot».
-- Идемпотентен: повторный запуск ничего не меняет.
-- ============================================================================

do $$
begin
  if not exists (select 1 from auth.users where email = 'sync-bot@casenest.local') then
    insert into auth.users
      (instance_id, id, aud, role, email, encrypted_password,
       email_confirmed_at, created_at, updated_at,
       raw_app_meta_data, raw_user_meta_data,
       confirmation_token, recovery_token,
       email_change_token_new, email_change_token_current,
       phone_change_token, email_change, phone, phone_change)
    values
      ('00000000-0000-0000-0000-000000000000',
       'a1000000-0000-0000-0000-000000000005', 'authenticated', 'authenticated',
       'sync-bot@casenest.local', crypt(gen_salt('bf') || 'not-for-login', gen_salt('bf')),
       now(), now(), now(),
       '{"provider":"email","providers":["email"]}', '{"full_name":"Casenest Sync Bot"}',
       md5(random()::text || 's1'), md5(random()::text || 's2'),
       md5(random()::text || 's3'), md5(random()::text || 's4'),
       md5(random()::text || 's5'), '', null, '');
  end if;
end $$;

-- Идентичность email-провайдера (provider_id = id пользователя, как в сиде
-- 10_users.sql — иначе backfill GoTrue может упасть на NOT NULL provider_id)
insert into auth.identities
  (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at, id)
values
  ('a1000000-0000-0000-0000-000000000005', 'a1000000-0000-0000-0000-000000000005',
   '{"sub":"a1000000-0000-0000-0000-000000000005","email":"sync-bot@casenest.local"}',
   'email', now(), now(), now(), 'a1000000-0000-0000-0000-000000000005')
on conflict do nothing;

-- Профиль: мог создать триггер on_auth_user_created — доводим имя до каноничного
insert into public.profiles (id, email, full_name)
values ('a1000000-0000-0000-0000-000000000005', 'sync-bot@casenest.local', 'Casenest Sync Bot')
on conflict (id) do update set full_name = excluded.full_name;

do $$
begin
  raise notice 'sync-bot готов: a1000000-0000-0000-0000-000000000005 (sync-bot@casenest.local)';
end $$;
