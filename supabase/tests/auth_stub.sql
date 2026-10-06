-- ============================================================================
-- Стаб схемы auth для проверки миграций Casenest на «чистом» Postgres
-- (локальная валидация без Docker/Supabase). В проде НЕ используется —
-- там схему auth предоставляет Supabase.
-- Эмулирует: роли anon/authenticated/service_role, auth.users, auth.uid().
-- ============================================================================
create extension if not exists pgcrypto;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit bypassrls;
  end if;
end
$$;

create schema if not exists auth;

create table if not exists auth.users (
  instance_id               uuid default '00000000-0000-0000-0000-000000000000',
  id                        uuid primary key,
  aud                       text default 'authenticated',
  role                      text default 'authenticated',
  email                     text,
  encrypted_password        text,
  email_confirmed_at        timestamptz,
  raw_app_meta_data         jsonb default '{}'::jsonb,
  raw_user_meta_data        jsonb default '{}'::jsonb,
  confirmation_token        text default '',
  recovery_token            text default '',
  email_change              text default '',
  email_change_token_new    text default '',
  email_change_token_current text default '',
  phone                     text default '',
  phone_change              text default '',
  phone_change_token        text default '',
  created_at                timestamptz default now(),
  updated_at                timestamptz default now()
);

-- Для таблицы, созданной предыдущей версией стаба (повторные запуски):
alter table auth.users
  add column if not exists instance_id uuid default '00000000-0000-0000-0000-000000000000';
alter table auth.users
  add column if not exists aud text default 'authenticated';
alter table auth.users
  add column if not exists role text default 'authenticated';

-- auth.uid(): берём sub из JWT-клеймов; в тестах задаётся через
-- set_config('request.jwt.claim.sub', '<uuid>', false)
create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

-- Привилегии как в Supabase: клиентские роли получают доступ к public,
-- запись ограничивается RLS-политиками миграций.
grant usage on schema public to anon, authenticated, service_role;
grant all on all tables in schema public to anon, authenticated, service_role;
grant all on all sequences in schema public to anon, authenticated, service_role;
alter default privileges in schema public
  grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public
  grant all on sequences to anon, authenticated, service_role;
