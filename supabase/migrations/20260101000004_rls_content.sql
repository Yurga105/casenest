-- ============================================================================
-- Casenest: RLS-политики — артефакты, шаги, пункты чек-листов, теги.
-- ============================================================================

-- artifacts: чтение — всем участникам; insert/update — admin/manager/tester;
-- delete — admin/manager
alter table public.artifacts enable row level security;

create policy artifacts_select_member on public.artifacts
  for select to authenticated
  using ((select public.user_client_role_by_module(module_id)) is not null);

create policy artifacts_insert_tester on public.artifacts
  for insert to authenticated
  with check ((select public.user_client_role_by_module(module_id)) in ('admin', 'manager', 'tester'));

create policy artifacts_update_tester on public.artifacts
  for update to authenticated
  using ((select public.user_client_role_by_module(module_id)) in ('admin', 'manager', 'tester'))
  with check ((select public.user_client_role_by_module(module_id)) in ('admin', 'manager', 'tester'));

create policy artifacts_delete_manager on public.artifacts
  for delete to authenticated
  using ((select public.user_client_role_by_module(module_id)) in ('admin', 'manager'));

-- steps: полный CRUD для admin/manager/tester
alter table public.steps enable row level security;

create policy steps_select_member on public.steps
  for select to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) is not null);

create policy steps_insert_tester on public.steps
  for insert to authenticated
  with check ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'));

create policy steps_update_tester on public.steps
  for update to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'))
  with check ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'));

create policy steps_delete_tester on public.steps
  for delete to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'));

-- checklist_items: полный CRUD для admin/manager/tester
alter table public.checklist_items enable row level security;

create policy checklist_items_select_member on public.checklist_items
  for select to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) is not null);

create policy checklist_items_insert_tester on public.checklist_items
  for insert to authenticated
  with check ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'));

create policy checklist_items_update_tester on public.checklist_items
  for update to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'))
  with check ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'));

create policy checklist_items_delete_tester on public.checklist_items
  for delete to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'));

-- tags: insert/update — admin/manager/tester; delete — admin/manager
alter table public.tags enable row level security;

create policy tags_select_member on public.tags
  for select to authenticated
  using ((select public.user_client_role(client_id)) is not null);

create policy tags_insert_tester on public.tags
  for insert to authenticated
  with check ((select public.user_client_role(client_id)) in ('admin', 'manager', 'tester'));

create policy tags_update_tester on public.tags
  for update to authenticated
  using ((select public.user_client_role(client_id)) in ('admin', 'manager', 'tester'))
  with check ((select public.user_client_role(client_id)) in ('admin', 'manager', 'tester'));

create policy tags_delete_manager on public.tags
  for delete to authenticated
  using ((select public.user_client_role(client_id)) in ('admin', 'manager'));

-- artifact_tags: полный CRUD для admin/manager/tester
-- (проверяем доступ и к артефакту, и к тегу)
alter table public.artifact_tags enable row level security;

create policy artifact_tags_select_member on public.artifact_tags
  for select to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) is not null);

create policy artifact_tags_insert_tester on public.artifact_tags
  for insert to authenticated
  with check (
    (select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester')
    and (select public.user_client_role_by_tag(tag_id)) in ('admin', 'manager', 'tester')
  );

create policy artifact_tags_update_tester on public.artifact_tags
  for update to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'))
  with check ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'));

create policy artifact_tags_delete_tester on public.artifact_tags
  for delete to authenticated
  using ((select public.user_client_role_by_artifact(artifact_id)) in ('admin', 'manager', 'tester'));
