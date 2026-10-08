#!/bin/sh
# Первичная инициализация ролей БД Casenest (выполняется образом postgres
# при ПЕРВОМ старте, до миграций). Идемпотентно: роли могут уже существовать
# (образ supabase/postgres создаёт их сам) — тогда только обновляем пароль.
set -e
psql -v ON_ERROR_STOP=1 -U postgres -d postgres <<SQL
-- схема auth: GoTrue ожидает её существующим (в официальном self-host её
-- создаёт прединициализированный кластер supabase/postgres, у нас - чистый PG)
create schema if not exists auth;

do \$\$ begin
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then
    create role authenticator nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit;
  end if;
end \$\$;
alter role authenticator login noinherit password '${PGRST_PASSWORD}';
grant anon, authenticated, service_role to authenticator;
SQL
echo "[db-init] роли готовы"
