-- ============================================================================
-- Casenest: ADR-0004 (ревизия 2026-10-07) — tester получает полный CRUD
-- структуры (проекты/модули) наравне с admin/manager (запрос заказчика).
-- Пересоздаём политики из 20260101000003_rls_core.sql с расширенным списком
-- ролей; имена политик сохранены (как в 20260101000006_rbac_job_based.sql).
-- ============================================================================

-- projects: запись — admin/manager/tester
drop policy if exists projects_insert_manager on public.projects;
create policy projects_insert_manager on public.projects
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) in ('admin', 'manager', 'tester'));

drop policy if exists projects_update_manager on public.projects;
create policy projects_update_manager on public.projects
  for update to authenticated
  using ((select public.user_client_role(client_id)) in ('admin', 'manager', 'tester'))
  with check ((select public.user_client_role(client_id)) in ('admin', 'manager', 'tester'));

drop policy if exists projects_delete_manager on public.projects;
create policy projects_delete_manager on public.projects
  for delete to authenticated
  using ((select public.user_client_role(client_id)) in ('admin', 'manager', 'tester'));

-- modules: запись — admin/manager/tester
drop policy if exists modules_insert_manager on public.modules;
create policy modules_insert_manager on public.modules
  for insert to authenticated
  with check ((select public.user_client_role_by_project(project_id)) in ('admin', 'manager', 'tester'));

drop policy if exists modules_update_manager on public.modules;
create policy modules_update_manager on public.modules
  for update to authenticated
  using ((select public.user_client_role_by_project(project_id)) in ('admin', 'manager', 'tester'))
  with check ((select public.user_client_role_by_project(project_id)) in ('admin', 'manager', 'tester'));

drop policy if exists modules_delete_manager on public.modules;
create policy modules_delete_manager on public.modules
  for delete to authenticated
  using ((select public.user_client_role_by_project(project_id)) in ('admin', 'manager', 'tester'));