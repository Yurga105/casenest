-- ============================================================================
-- Гранты минимального self-hosted стека Casenest (идемпотентно, после миграций).
-- Модель как в Supabase: anon/authenticated/service_role имеют права на таблицы,
-- а защищает всё RLS (политики — в миграциях).
-- ============================================================================

grant usage on schema public to anon, authenticated, service_role;

-- RLS-политики зовут auth.uid()/auth.role() — нужен доступ к схеме auth
grant usage on schema auth to anon, authenticated, service_role;

grant select, insert, update, delete on all tables in schema public
  to anon, authenticated, service_role;
grant usage, select on all sequences in schema public
  to anon, authenticated, service_role;

-- будущие таблицы (созданные миграциями от роли postgres)
alter default privileges for role postgres in schema public
  grant select, insert, update, delete on tables to anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant usage, select on sequences to anon, authenticated, service_role;

-- служебная таблица раннера миграций — только для владельца/суперюзера
alter table public._deploy_migrations enable row level security;
revoke all on public._deploy_migrations from anon, authenticated, service_role;

-- расширения могут лежать в отдельной схеме (зависит от стека);
-- у SQLSTATE 3F000 нет условного имени, поэтому ловим OTHERS + код
do $$ begin
  grant usage on schema extensions to anon, authenticated;
exception when others then
  if sqlstate <> '3F000' then raise; end if;
end $$;
