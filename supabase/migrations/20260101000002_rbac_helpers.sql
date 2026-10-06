-- ============================================================================
-- Casenest: RBAC — хелпер-функции определения роли и self-serve создание
-- клиентов.
--
-- Модель доступа:
--   чтение  — любой участник клиента (любая роль)
--   admin   — всё, включая участников клиента и самого клиента
--   manager — структура (проекты/модули) + CRUD артефактов и тегов
--   tester  — CRUD артефактов/шагов/пунктов/тегов, без удаления артефактов
--             и без управления структурой
--   viewer  — только чтение
--
-- Все хелперы security definer: читают client_members в обход его RLS.
-- В политиках вызываются как (select fn(...)) — initplan-оптимизация:
-- функция выполняется один раз на запрос, а не на каждую строку.
-- ============================================================================

create or replace function public.user_client_role(p_client uuid)
returns text
language sql stable security definer set search_path = public as $$
  select m.role
  from public.client_members m
  where m.user_id = auth.uid() and m.client_id = p_client
$$;

create or replace function public.user_client_role_by_project(p_project uuid)
returns text
language sql stable security definer set search_path = public as $$
  select m.role
  from public.client_members m
  join public.projects p on p.client_id = m.client_id
  where m.user_id = auth.uid() and p.id = p_project
$$;

create or replace function public.user_client_role_by_module(p_module uuid)
returns text
language sql stable security definer set search_path = public as $$
  select m.role
  from public.client_members m
  join public.projects p on p.client_id = m.client_id
  join public.modules mo on mo.project_id = p.id
  where m.user_id = auth.uid() and mo.id = p_module
$$;

create or replace function public.user_client_role_by_artifact(p_artifact uuid)
returns text
language sql stable security definer set search_path = public as $$
  select m.role
  from public.client_members m
  join public.projects p on p.client_id = m.client_id
  join public.modules mo on mo.project_id = p.id
  join public.artifacts a on a.module_id = mo.id
  where m.user_id = auth.uid() and a.id = p_artifact
$$;

create or replace function public.user_client_role_by_tag(p_tag uuid)
returns text
language sql stable security definer set search_path = public as $$
  select m.role
  from public.client_members m
  join public.tags t on t.client_id = m.client_id
  where m.user_id = auth.uid() and t.id = p_tag
$$;

-- Self-serve создание клиента: создатель становится admin.
-- security definer — вставка в client_members в обход RLS.
-- При insert из seed (auth.uid() is null) участник не создаётся.
create or replace function public.handle_new_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null then
    insert into public.client_members (client_id, user_id, role)
    values (new.id, auth.uid(), 'admin');
  end if;
  return new;
end;
$$;

create trigger on_client_created
  after insert on public.clients
  for each row execute function public.handle_new_client();
