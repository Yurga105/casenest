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

-- Профили созданы триггером on_auth_user_created — дополняем ФИО
update public.profiles set full_name = 'Анна Админова'
where id = 'a1000000-0000-0000-0000-000000000001';
update public.profiles set full_name = 'Марк Менеджеров'
where id = 'a1000000-0000-0000-0000-000000000002';
update public.profiles set full_name = 'Тима Тестеров'
where id = 'a1000000-0000-0000-0000-000000000003';
update public.profiles set full_name = 'Вера Вьюерова'
where id = 'a1000000-0000-0000-0000-000000000004';
