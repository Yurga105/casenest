-- ============================================================================
-- Casenest: ADR-0004 (ревизия 2026-10-07) — клиентский цикл закреплён за
-- admin: создание клиента разрешено, только если пользователь admin хотя
-- бы одного своего клиента ИЛИ не состоит ни в одном (bootstrap первого
-- клиента — создатель становится admin через handle_new_client).
-- tester/manager/viewer клиентов не создают: они получают доступ к
-- заранее определённому набору клиентов.
-- ============================================================================

drop policy if exists clients_insert_authenticated on public.clients;
create policy clients_insert_authenticated on public.clients
  for insert to authenticated
  with check (
    not exists (select 1 from public.client_members m
                 where m.user_id = auth.uid())
    or exists (select 1 from public.client_members m
                where m.user_id = auth.uid() and m.role = 'admin')
  );