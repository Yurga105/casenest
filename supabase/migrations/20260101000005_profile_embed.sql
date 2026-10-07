-- ============================================================================
-- Casenest: embed профиля участника (computed relationship).
--
-- client_members.user_id ссылается на auth.users(id), а не на profiles(id),
-- поэтому PostgREST не может разрешить embed `profile:profiles(email)`
-- (PGRST200 «Could not find a relationship between 'client_members' and
-- 'profiles'») — экран «Участники» и диалог добавления падали
-- (находка e2e №2).
--
-- Computed relationship: функция принимает строку client_members и возвращает
-- строку profiles. Выполняется от лица вызывающего — RLS profiles
-- (select для authenticated) применяется как обычно.
-- Имя функции = имя связи в PostgREST, embed-цель задаётся именем функции:
--   .from('client_members').select('..., profile(email)')
-- (синтаксис `profile:profiles(email)` НЕ работает — FK между таблицами нет,
-- цель разрешается по имени функции, а не по имени таблицы).
-- ============================================================================

create or replace function public.profile(m public.client_members)
returns public.profiles
language sql
stable
strict
set search_path = public
as $$
  select p
  from public.profiles p
  where p.id = m.user_id
$$;