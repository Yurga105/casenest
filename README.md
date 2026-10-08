# Casenest

Внутренняя веб-система управления тестовыми артефактами (тест-кейсы и чек-листы) для небольшой коммерческой IT-компании. Self-hosted замена TestRail / Zephyr / Xray: данные компании на своих серверах, свой процесс.

## Стек

- **Frontend:** Flutter Web — `flutter_riverpod`, `go_router`, `freezed`, `supabase_flutter`
- **Backend:** self-hosted Supabase (Postgres + Auth + PostgREST + RLS по `client_id`)
- **Инфраструктура:** Docker Compose на своём сервере, nginx, бэкапы Postgres

## Структура репозитория

```
frontend/     Flutter Web-приложение
supabase/     SQL-миграции, seed-данные, конфиг локального окружения
deploy/       self-hosted стек: docker-compose, nginx, бэкапы, runbook (deploy/README.md, ADR-0005)
archive/      релиз-манифесты по версиям (текстовые; бинари — в GitHub Releases)
docs/         техдокументация: схема БД, матрица ролей, деплой
knowledge/    база знаний: бриф, ADR, гайды, глоссарий
backlog/      бэклог и хотелки заказчика
scripts/      вспомогательные скрипты (установка окружения и т.п.)
```

## Быстрый старт (dev)

См. `knowledge/guides/setup-dev.md`.

Коротко: Flutter SDK + Docker Desktop + Supabase CLI → `supabase start` → миграции и seed применяются автоматически → `flutter run -d chrome`.

## Релизы и версионирование

- Версии — git-теги SemVer `vX.Y.Z`, история изменений — `CHANGELOG.md`
- Сборка релизного бандла: `pwsh -File scripts\make-release.ps1 -Version v0.4.0 -SupabaseUrl <url стенда>`
- Развёртывание self-hosted стенда (docker compose + бэкапы + обновление): `deploy/README.md`
- Политика дистрибуции on-prem и двухслойного релиз-архива — `knowledge/adr/0005-onprem-distribution-versioning.md` и `archive/README.md`

## Принципы

- MVP проверяет гипотезу, а не закрывает все хотелки
- Мультитенантность и роли — с первого дня
- Open-source зависимости с permissive-лицензиями
- Сначала функциональность, потом красота
