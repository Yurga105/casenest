-- ============================================================================
-- Seed 1/5: демо-пользователи и профили
-- Пароль всех демо-пользователей: casenest123
-- ============================================================================
insert into auth.users
  (instance_id, id, aud, role, email, encrypted_password,
   email_confirmed_at, created_at, updated_at,
   raw_app_meta_data, raw_user_meta_data,
   confirmation_token, recovery_token,
   email_change_token_new, email_change_token_current,
   phone_change_token, email_change, phone, phone_change)
values
  ('00000000-0000-0000-0000-000000000000',
   'a1000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated',
   'admin@casenest.local', crypt('casenest123', gen_salt('bf')),
   now(), now(), now(), '{"provider":"email","providers":["email"]}', '{}',
   md5(random()::text || 'a1'), md5(random()::text || 'a2'),
   md5(random()::text || 'a3'), md5(random()::text || 'a4'),
   md5(random()::text || 'a5'), '', NULL, ''),
  ('00000000-0000-0000-0000-000000000000',
   'a1000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated',
   'manager@casenest.local', crypt('casenest123', gen_salt('bf')),
   now(), now(), now(), '{"provider":"email","providers":["email"]}', '{}',
   md5(random()::text || 'b1'), md5(random()::text || 'b2'),
   md5(random()::text || 'b3'), md5(random()::text || 'b4'),
   md5(random()::text || 'b5'), '', NULL, ''),
  ('00000000-0000-0000-0000-000000000000',
   'a1000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated',
   'tester@casenest.local', crypt('casenest123', gen_salt('bf')),
   now(), now(), now(), '{"provider":"email","providers":["email"]}', '{}',
   md5(random()::text || 'c1'), md5(random()::text || 'c2'),
   md5(random()::text || 'c3'), md5(random()::text || 'c4'),
   md5(random()::text || 'c5'), '', NULL, ''),
  ('00000000-0000-0000-0000-000000000000',
   'a1000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated',
   'viewer@casenest.local', crypt('casenest123', gen_salt('bf')),
   now(), now(), now(), '{"provider":"email","providers":["email"]}', '{}',
   md5(random()::text || 'd1'), md5(random()::text || 'd2'),
   md5(random()::text || 'd3'), md5(random()::text || 'd4'),
   md5(random()::text || 'd5'), '', NULL, '');

-- Идентичности email-провайдера: в self-hosted GoTrue-миграция backfill_email_identity
-- может прийти после сида и упасть на NOT NULL provider_id, поэтому создаём сами.
-- ВАЖНО: provider_id = id пользователя (как в миграции 20220725064331 самого GoTrue):
-- в auth.identities есть UNIQUE(provider_id, provider), пустая строка у всех четверых
-- молча съедается on conflict — вставится только первая запись.
insert into auth.identities
  (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at, id)
values
  ('a1000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001',
   '{"sub":"a1000000-0000-0000-0000-000000000001","email":"admin@casenest.local"}',
   'email', now(), now(), now(), 'a1000000-0000-0000-0000-000000000001'),
  ('a1000000-0000-0000-0000-000000000002', 'a1000000-0000-0000-0000-000000000002',
   '{"sub":"a1000000-0000-0000-0000-000000000002","email":"manager@casenest.local"}',
   'email', now(), now(), now(), 'a1000000-0000-0000-0000-000000000002'),
  ('a1000000-0000-0000-0000-000000000003', 'a1000000-0000-0000-0000-000000000003',
   '{"sub":"a1000000-0000-0000-0000-000000000003","email":"tester@casenest.local"}',
   'email', now(), now(), now(), 'a1000000-0000-0000-0000-000000000003'),
  ('a1000000-0000-0000-0000-000000000004', 'a1000000-0000-0000-0000-000000000004',
   '{"sub":"a1000000-0000-0000-0000-000000000004","email":"viewer@casenest.local"}',
   'email', now(), now(), now(), 'a1000000-0000-0000-0000-000000000004')
on conflict do nothing;

-- Профили созданы триггером on_auth_user_created — дополняем ФИО
update public.profiles set full_name = 'Анна Админова'
where id = 'a1000000-0000-0000-0000-000000000001';
update public.profiles set full_name = 'Марк Менеджеров'
where id = 'a1000000-0000-0000-0000-000000000002';
update public.profiles set full_name = 'Тима Тестеров'
where id = 'a1000000-0000-0000-0000-000000000003';
update public.profiles set full_name = 'Вера Вьюерова'
where id = 'a1000000-0000-0000-0000-000000000004';
