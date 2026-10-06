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
deploy/       прод-стек: docker-compose, nginx, бэкапы
docs/         техдокументация: схема БД, матрица ролей, деплой
knowledge/    база знаний: бриф, ADR, гайды, глоссарий
backlog/      бэклог и хотелки заказчика
scripts/      вспомогательные скрипты (установка окружения и т.п.)
```

## Быстрый старт (dev)

См. `knowledge/guides/setup-dev.md`.

Коротко: Flutter SDK + Docker Desktop + Supabase CLI → `supabase start` → миграции и seed применяются автоматически → `flutter run -d chrome`.

## Принципы

- MVP проверяет гипотезу, а не закрывает все хотелки
- Мультитенантность и роли — с первого дня
- Open-source зависимости с permissive-лицензиями
- Сначала функциональность, потом красота
