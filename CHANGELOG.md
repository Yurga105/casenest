# Changelog

Заметные изменения Casenest. Формат — Keep a Changelog, версии — SemVer `vX.Y.Z` (MVP-этап = `0.x`).
Политика релизов и архивов: ADR-0005, `archive/README.md`, сборка — `scripts/make-release.ps1`.

## [Unreleased]

### Документация

- План волны W1 «Прогоны» (`docs/w1-plan.md`): 13 воркеров / 5 вех — миграции 8 таблиц + RLS по ADR-0006 + RPC (create_test_run, bulk, worst-of), Test Player, история, назначение, экспорт (csv/xlsx/pdf), milestones-lite, сид/e2e/релиз v0.5.0; P0.3 (деплой заказчику) заморожен до конца W1
- ADR-0006: решения открытых вопросов PRD W1 «Прогоны» — роли прогонов (гибрид: планы/прогоны создают tester и manager, результаты фиксирует tester, назначение/закрытие/экспорт — manager), вложения вынесены в W1.5 (в self-hosted стеке нет Storage-сервиса), материализация динамических фильтров — SQL-функция (RPC), перезапись результата только до `done`; PRD, матрица ролей и roadmap синхронизированы

## [v0.4.0] — 2026-10-21 (MVP)

### Добавлено

- Auth: вход (email + пароль, Supabase Auth); саморегистрации нет — аккаунты заводит администратор (GoTrue admin API / `scripts/provision_user.ps1`); bootstrap — первый пользователь создаёт своего клиента
- Дерево тестирования: клиенты → проекты → модули → артефакты, счётчики содержания, быстрый поиск
- Артефакты: тест-кейсы и чек-листы, шаги с переупорядочиванием, статусы, приоритеты
- Теги (включая глобальные), фильтры по статусу / приоритету / тегам
- Роли и доступ (ADR-0004): admin / manager / tester / viewer, RLS по `client_id`, job-based права tester'а
- Аудит изменений сущностей (кто / когда / diff)
- Импорт / экспорт кейсов xlsx / csv
- Демо-сид: клиент «Ромашка» (2 проекта, 6 модулей, 10 артефактов, 5 тегов), пустой «Лютик», 4 демо-аккаунта

### Изменено (UI v2)

- Дизайн-токены `core/design_tokens.dart` (встречная спецификация к брифу заказчика об интерактивном дереве): Inter 16/14/13 (line-height 1.45, ассеты OFL), slate-палитра, акцент — индиго `#4F46E5` (красный зарезервирован за Fail/удалением), границы 1px, радиусы 4/8, без теней, motion 120/160 мс `cubic-bezier(0.2,0,0,1)`; тема пересобрана из токенов. JSON-формат спецификации заказчика поддержан `DesignSpec.fromMap` (недостающие ключи наследуют дефолты v2) — крючок для клиентской темы (бэклог 012)
- Дерево клиент→проект→модуль: изолированный компонент `CaseTree` + общая строка `TreeRow` (высота 30): hover-подсветка 120 мс, подсветка выбранного модуля (indigo-50 + полоска 2px, реактивно по маршруту), шеврон с поворотом 90°, раскрытие 160 мс, быстрая кнопка «+» при наведении (в semantics всегда; тач-фолбэк — прежние «Модуль»/«Подмодуль» и контекстное меню)

### Инфраструктура

- Self-hosted стек (ADR-0005, Track 1): `deploy/docker-compose.yml` — db (postgres:17-alpine) + auth (GoTrue) + rest (PostgREST) + nginx (статика фронта + прокси `/auth`, `/rest`); миграции применяются идемпотентным одноразовым контейнером `migrate` (таблица учёта `public._deploy_migrations`, ожидание `auth.uid`, затем гранты и демо-сид)
- Инициализация БД с нуля: `db-init.sh` (роли + схема `auth` для GoTrue при первом initdb), `gen-keys.js` (HS256-пара anon/service из JWT-секрета)
- Бэкапы и восстановление: `backup.sh` (pg_dump custom + ротация) / `restore.sh` — round-trip проверен на живом стенде
- Runbook развёртывания: `deploy/README.md` (включая найденные грабли: `GOTRUE_JWT_AUD`, `search_path=auth` в DSN, сид `auth.identities`, `PGRST_DB_EXTRA_SEARCH_PATH`, занятые порты supabase CLI)
- Релизный бандл включает `deploy/` и `supabase/seed/`; `.env` и бэкапы в бандл не попадают
- Режим `auto` для `SUPABASE_URL` (env.dart, make-release.ps1): адрес API не вшивается в бандл, а выводится в рантайме из адреса страницы — same-origin прокси nginx позволяет одному бандлу работать на любом IP/порту без пересборки
- Windows-демо-стенд (runbook-раздел в deploy/README.md): `deploy/backup.ps1` + Планировщик задач 02:00, правило файрвола для NGINX_PORT (Profile Any), отключение сна; проверен LAN-доступом и e2e на живом стенде
- `scripts/cn_sync/` — идемпотентный импорт тестовых артефактов в CaseNest через PostgREST (service_role): парсеры Gherkin `.feature` (RU/EN, Предыстория, Структура сценария, «Ожидаемый результат») и Markdown-чеклистов; модули из пути папок/`@module:`/front-matter; отпечатки sha256 без state-файлов (повторный прогон — ноль мутаций); автор — бот `sync-bot` (`scripts/provision_sync_bot.sql`), сверка стенда — `scripts/cn_sync/verify_sync.sql`; runbook — `scripts/cn_sync/README.md`. Корпус источников: `qa/artifacts/` (12 файлов: 42 тест-кейса + 3 чек-листа, дерево 13 модулей) — первый прогон на стенде: 45/45 артефактов, повторный — все skipped

- Заведение пользователей: `scripts/provision_user.ps1` (GoTrue admin API, service-ключ и адрес из `deploy/.env`) + curl-рецепт в `deploy/README.md`; саморегистрация закрыта по умолчанию (`DISABLE_SIGNUP=true` в compose/gen-keys/config.toml), ссылка регистрации убрана с экрана входа

### Удалено

- Zonky-связка «локальный Postgres на :5433» — путь выведен из употребления после переезда смоуков на реальный docker-стек `:54322`: удалены `scripts/setup-db-local.ps1`, `scripts/drop-db.js`, `scripts/check-schema.js`, `scripts/_auditcheck.js`, `scripts/_pgstat.js`, `scripts/_rbaccheck.js`, `supabase/tests/auth_stub.sql`; `run-sql.js` остался, дефолт подключения — `:54322`
- Python-кэш не попадает в git: `__pycache__/`, `*.pyc`, `.pytest_cache/` добавлены в `.gitignore`

### Исправлено

- Релизная сборка: `make-release.ps1` — дефолт `-SupabaseUrl auto` + автоподхват `SUPABASE_ANON_KEY` из `deploy/.env` (прежде дефолт вшивал dev-стек `127.0.0.1:54321` — тот же класс ошибки, что у build-frontend в инциденте 2026-10-21)
- Стенд-сборка фронта: `scripts/build-frontend.ps1` теперь по умолчанию вшивает `SUPABASE_URL=auto` + `SUPABASE_ANON_KEY` из `deploy/.env` (прежде собирал без defines → бандл на :8088 ходил за авторизацией в dev-стек `127.0.0.1:54321` и логин падал `ERR_EMPTY_RESPONSE`, как только дев-стек не отвечал — инцидент 2026-10-21); dev-сборка осталась флагом `-Dev`
- Сид: `auth.identities.provider_id` теперь id пользователя — `UNIQUE(provider_id, provider)` молча съедал дубли с пустым `provider_id`, и identities создавались только у первого демо-аккаунта
- Каскадные удаления с аудит-триггером: `client_id` денормализован в modules / artifacts / steps / checklist_items / artifact_tags (миграция 00021) — удаление артефактов и модулей с контентом больше не откатывается нарушением NOT NULL (бэклог 010)

### Тесты

- RLS smoke: 25/25 (`scripts/run_rls_tests.js`), включая каскадные удаления с проверкой аудита
- UI e2e (tester-флоу): 10/10 (`scripts/ui_e2e_tester.js`); оверрайды окружения BASE_URL / E2E_EMAIL / E2E_PASSWORD / E2E_BROWSER (браузер; дефолт Edge, Chrome — обход бага отдельных сборок Edge в headless)
- Дизайн-токены: 5/5 (`flutter test`, `test/design_tokens_test.dart`) — парсинг JSON-спецификации заказчика, наследование дефолтов v2, резервирование красного за семантикой, контраст WCAG (onSurface ≥ 7:1, onSurfaceMuted ≥ 4.5:1 в обеих темах)
