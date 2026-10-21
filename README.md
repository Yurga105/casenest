# Casenest

Внутренняя веб-система управления тестовыми артефактами (тест-кейсы и чек-листы) для небольшой коммерческой IT-компании. Self-hosted замена TestRail / Zephyr / Xray: данные компании на своих серверах, свой процесс.

## Стек

- **Frontend:** Flutter Web — `flutter_riverpod`, `go_router`, `supabase_flutter`; доменные модели — рукописные, без codegen (ADR-0002)
- **Backend:** self-hosted Supabase (Postgres + Auth + PostgREST + RLS по `client_id`)
- **Инфраструктура:** Docker Compose на своём сервере, nginx, бэкапы Postgres

## Структура репозитория

```
frontend/     Flutter Web-приложение
supabase/     SQL-миграции, seed-данные, конфиг локального окружения
deploy/       self-hosted стек: docker-compose, nginx, бэкапы, runbook (deploy/README.md, ADR-0005)
archive/      релиз-манифесты по версиям (текстовые; бинари — в GitHub Releases)
docs/         техдокументация: схема БД, матрица ролей, деплой
knowledge/    база знаний: бриф, ADR, глоссарий
backlog/      бэклог и хотелки заказчика
scripts/      вспомогательные скрипты (установка окружения и т.п.)
```

## Быстрый старт (dev)

1. Окружение: Flutter SDK, Docker Desktop, Supabase CLI (`npm i -g supabase`).
2. Из корня репозитория: `npx supabase start` — поднимает локальный стек, миграции и seed применяются автоматически.
3. `pwsh -File scripts\run-frontend.ps1` (или `cd frontend; flutter run -d chrome`).
4. Вход — демо-аккаунтом из `supabase/seed/` (admin@casenest.local, пароль — в seed-файле).

## Релизы и версионирование

- Версии — git-теги SemVer `vX.Y.Z`, история изменений — `CHANGELOG.md`
- Сборка релизного бандла: `pwsh -File scripts\make-release.ps1 -Version v0.4.0` (по умолчанию `SUPABASE_URL=auto` + anon-ключ из `deploy/.env`; для стороннего стенда — `-SupabaseUrl <url> -SupabaseAnonKey <ключ>`)
- Развёртывание self-hosted стенда (docker compose + бэкапы + обновление): `deploy/README.md`
- Политика дистрибуции on-prem и двухслойного релиз-архива — `knowledge/adr/0005-onprem-distribution-versioning.md` и `archive/README.md`

## Принципы

- MVP проверяет гипотезу, а не закрывает все хотелки
- Мультитенантность и роли — с первого дня
- Open-source зависимости с permissive-лицензиями
- Сначала функциональность, потом красота
