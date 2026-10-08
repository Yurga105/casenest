# Changelog

Заметные изменения Casenest. Формат — Keep a Changelog, версии — SemVer `vX.Y.Z` (MVP-этап = `0.x`).
Политика релизов и архивов: ADR-0005, `archive/README.md`, сборка — `scripts/make-release.ps1`.

## [Unreleased] — кандидат в v0.4.0 (MVP)

### Добавлено

- Auth: вход и регистрация (email + пароль, Supabase Auth), bootstrap — первый пользователь создаёт своего клиента
- Дерево тестирования: клиенты → проекты → модули → артефакты, счётчики содержания, быстрый поиск
- Артефакты: тест-кейсы и чек-листы, шаги с переупорядочиванием, статусы, приоритеты
- Теги (включая глобальные), фильтры по статусу / приоритету / тегам
- Роли и доступ (ADR-0004): admin / manager / tester / viewer, RLS по `client_id`, job-based права tester'а
- Аудит изменений сущностей (кто / когда / diff)
- Импорт / экспорт кейсов xlsx / csv
- Демо-сид: клиент «Ромашка» (2 проекта, 6 модулей, 10 артефактов, 5 тегов), пустой «Лютик», 4 демо-аккаунта

### Инфраструктура

- Self-hosted стек (ADR-0005, Track 1): `deploy/docker-compose.yml` — db (postgres:17-alpine) + auth (GoTrue) + rest (PostgREST) + nginx (статика фронта + прокси `/auth`, `/rest`); миграции применяются идемпотентным одноразовым контейнером `migrate` (таблица учёта `public._deploy_migrations`, ожидание `auth.uid`, затем гранты и демо-сид)
- Инициализация БД с нуля: `db-init.sh` (роли + схема `auth` для GoTrue при первом initdb), `gen-keys.js` (HS256-пара anon/service из JWT-секрета)
- Бэкапы и восстановление: `backup.sh` (pg_dump custom + ротация) / `restore.sh` — round-trip проверен на живом стенде
- Runbook развёртывания: `deploy/README.md` (включая найденные грабли: `GOTRUE_JWT_AUD`, `search_path=auth` в DSN, сид `auth.identities`, `PGRST_DB_EXTRA_SEARCH_PATH`, занятые порты supabase CLI)
- Релизный бандл включает `deploy/` и `supabase/seed/`; `.env` и бэкапы в бандл не попадают
- Режим `auto` для `SUPABASE_URL` (env.dart, make-release.ps1): адрес API не вшивается в бандл, а выводится в рантайме из адреса страницы — same-origin прокси nginx позволяет одному бандлу работать на любом IP/порту без пересборки
- Windows-демо-стенд (runbook-раздел в deploy/README.md): `deploy/backup.ps1` + Планировщик задач 02:00, правило файрвола для NGINX_PORT (Profile Any), отключение сна; проверен LAN-доступом и e2e на живом стенде

### Исправлено

- Сид: `auth.identities.provider_id` теперь id пользователя — `UNIQUE(provider_id, provider)` молча съедал дубли с пустым `provider_id`, и identities создавались только у первого демо-аккаунта
- Каскадные удаления с аудит-триггером: `client_id` денормализован в modules / artifacts / steps / checklist_items / artifact_tags (миграция 00021) — удаление артефактов и модулей с контентом больше не откатывается нарушением NOT NULL (бэклог 010)

### Тесты

- RLS smoke: 25/25 (`scripts/run_rls_tests.js`), включая каскадные удаления с проверкой аудита
- UI e2e (tester-флоу): 10/10 (`scripts/ui_e2e_tester.js`); оверрайды окружения BASE_URL / E2E_EMAIL / E2E_PASSWORD / E2E_BROWSER (браузер; дефолт Edge, Chrome — обход бага отдельных сборок Edge в headless)
