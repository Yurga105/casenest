-- ============================================================================
-- Casenest: RLS-политики — клиенты, участники, профили, проекты, модули.
-- ============================================================================

-- clients: чтение — участникам; создание — любой аутентифицированный
-- (создатель становится admin через handle_new_client); правка — admin;
-- удаление клиентов в MVP не предусмотрено (нет policy delete).
alter table public.clients enable row level security;

create policy clients_select_member on public.clients
  for select to authenticated
  using ((select public.user_client_role(id)) is not null);

create policy clients_insert_authenticated on public.clients
  for insert to authenticated
  with check (true);

create policy clients_update_admin on public.clients
  for update to authenticated
  using ((select public.user_client_role(id)) = 'admin')
  with check ((select public.user_client_role(id)) = 'admin');

-- client_members: чтение — участникам; запись — только admin
alter table public.client_members enable row level security;

create policy client_members_select_member on public.client_members
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy client_members_insert_admin on public.client_members
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) = 'admin');

create policy client_members_update_admin on public.client_members
  for update to authenticated
  using ((select public.user_client_role(client_id)) = 'admin')
  with check ((select public.user_client_role(client_id)) = 'admin');

create policy client_members_delete_admin on public.client_members
  for delete to authenticated
  using ((select public.user_client_role(client_id)) = 'admin');

-- profiles: читать могут все аутентифицированные (нужно для добавления
-- участников по email); править — только свой профиль
alter table public.profiles enable row level security;

create policy profiles_select_authenticated on public.profiles
  for select to authenticated
  using (true);

create policy profiles_update_own on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- projects: чтение — участникам; запись — admin/manager
alter table public.projects enable row level security;

create policy projects_select_member on public.projects
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy projects_insert_manager on public.projects
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) in ('admin', 'manager'));

create policy projects_update_manager on public.projects
  for update to authenticated
  using ((select public.user_client_role(client_id)) in ('admin', 'manager'))
  with check ((select public.user_client_role(client_id)) in ('admin', 'manager'));

create policy projects_delete_manager on public.projects
  for delete to authenticated
  using ((select public.user_client_role(client_id)) in ('admin', 'manager'));

-- modules: чтение — участникам; запись — admin/manager
alter table public.modules enable row level security;

create policy modules_select_member on public.modules
  for select to authenticated
  using ((select public.user_client_role_by_project(project_id)) is not null);

create policy modules_insert_manager on public.modules
  for insert to authenticated
  with check ((select public.user_client_role_by_project(project_id)) in ('admin', 'manager'));

create policy modules_update_manager on public.modules
  for update to authenticated
  using ((select public.user_client_role_by_project(project_id)) in ('admin', 'manager'))
  with check ((select public.user_client_role_by_project(project_id)) in ('admin', 'manager'));

create policy modules_delete_manager on public.modules
  for delete to authenticated
  using ((select public.user_client_role_by_project(project_id)) in ('admin', 'manager'));
