-- ============================================================================
-- Casenest: профили, участники клиентов, теги
-- ============================================================================

-- Публичный профиль пользователя. Email копируется из auth.users триггером:
-- нужен для управления участниками (добавление по email). Перечисление email
-- всех пользователей допустимо для внутренней компании (см. docs/roles.md).
create table public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  email      text not null,
  full_name  text,
  created_at timestamptz not null default now()
);

create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email, full_name)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data ->> 'full_name', split_part(new.email, '@', 1))
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_auth_user();

-- Роль пользователя в рамках клиента (мультитенантность)
create table public.client_members (
  client_id  uuid not null references public.clients(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  role       text not null check (role in ('admin', 'manager', 'tester', 'viewer')),
  created_at timestamptz not null default now(),
  primary key (client_id, user_id)
);

create index client_members_user_idx on public.client_members(user_id);

-- Теги: уникальны в рамках клиента
create table public.tags (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients(id) on delete cascade,
  name       text not null check (length(btrim(name)) between 1 and 50),
  color      text not null default '#64748B' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  created_at timestamptz not null default now(),
  unique (client_id, name)
);

create index tags_client_idx on public.tags(client_id);

-- Связь многие-ко-многим артефакт ↔ тег
create table public.artifact_tags (
  artifact_id uuid not null references public.artifacts(id) on delete cascade,
  tag_id      uuid not null references public.tags(id) on delete cascade,
  primary key (artifact_id, tag_id)
);

create index artifact_tags_tag_idx on public.artifact_tags(tag_id);
