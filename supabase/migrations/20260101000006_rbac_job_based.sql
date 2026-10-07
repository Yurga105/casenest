-- ============================================================================
-- Casenest: роли по должностным обязанностям (ADR-0004, docs/roles.md).
--
-- Пересоздаются политики контента из 20260101000004_rls_content.sql:
--   artifacts / steps / checklist_items — авторинг и удаление: только tester
--     (удаление устаревших кейсов — прерогатива команды тестирования);
--   tags — словарь клиента: создание/правка/удаление: только admin;
--   artifact_tags — тегирование кейса: только tester.
-- Структура (projects/modules → admin/manager) и участники
-- (client_members → admin) не меняются — уже соответствуют модели.
-- ============================================================================

-- artifacts ------------------------------------------------------------------
drop policy if exists artifacts_insert_tester on public.artifacts;
drop policy if exists artifacts_update_tester on public.artifacts;
drop policy if exists artifacts_delete_manager on public.artifacts;

create policy artifacts_insert_tester on public.artifacts
  for insert to authenticated
  with check ((select public.user_client_role_by_module(module_id)) = 'tester');

create policy artifacts_update_tester on public.artifacts
  for update to authenticated
  using ((select public.user_client_role_by_module(module_id)) = 'tester')
  with check ((select public.user_client_role_by_module(module_id)) = 'tester');

create policy artifacts_delete_tester on public.artifacts
  for delete to authenticated
  using ((select public.user_client_role_by_module(module_id)) = 'tester');

-- steps ----------------------------------------------------------------------
drop policy if exists steps_insert_tester on public.steps;
drop policy if exists steps_update_tester on public.steps;
drop policy if exists steps_delete_tester on public.steps;

create policy steps_insert_tester on public.steps
  for insert to authenticated
  with check (
    (select public.user_client_role_by_artifact(artifact_id)) = 'tester'
  );

create policy steps_update_tester on public.steps
  for update to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) = 'tester')
  with check (
    (select public.user_client_role_by_artifact(artifact_id)) = 'tester'
  );

create policy steps_delete_tester on public.steps
  for delete to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) = 'tester');

-- checklist_items ------------------------------------------------------------
drop policy if exists checklist_items_insert_tester on public.checklist_items;
drop policy if exists checklist_items_update_tester on public.checklist_items;
drop policy if exists checklist_items_delete_tester on public.checklist_items;

create policy checklist_items_insert_tester on public.checklist_items
  for insert to authenticated
  with check (
    (select public.user_client_role_by_artifact(artifact_id)) = 'tester'
  );

create policy checklist_items_update_tester on public.checklist_items
  for update to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) = 'tester')
  with check (
    (select public.user_client_role_by_artifact(artifact_id)) = 'tester'
  );

create policy checklist_items_delete_tester on public.checklist_items
  for delete to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) = 'tester');

-- tags: словарь клиента ведёт admin -------------------------------------------
drop policy if exists tags_insert_tester on public.tags;
drop policy if exists tags_update_tester on public.tags;
drop policy if exists tags_delete_manager on public.tags;

create policy tags_insert_admin on public.tags
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) = 'admin');

create policy tags_update_admin on public.tags
  for update to authenticated
  using ((select public.user_client_role(client_id)) = 'admin')
  with check ((select public.user_client_role(client_id)) = 'admin');

create policy tags_delete_admin on public.tags
  for delete to authenticated
  using ((select public.user_client_role(client_id)) = 'admin');

-- artifact_tags: тегирование кейса — tester ------------------------------------
drop policy if exists artifact_tags_insert_tester on public.artifact_tags;
drop policy if exists artifact_tags_update_tester on public.artifact_tags;
drop policy if exists artifact_tags_delete_tester on public.artifact_tags;

create policy artifact_tags_insert_tester on public.artifact_tags
  for insert to authenticated
  with check (
    (select public.user_client_role_by_artifact(artifact_id)) = 'tester'
    and (select public.user_client_role_by_tag(tag_id)) = 'tester'
  );

create policy artifact_tags_update_tester on public.artifact_tags
  for update to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) = 'tester')
  with check (
    (select public.user_client_role_by_artifact(artifact_id)) = 'tester'
  );

create policy artifact_tags_delete_tester on public.artifact_tags
  for delete to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) = 'tester');