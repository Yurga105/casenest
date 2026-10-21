# Deploy Casenest — self-hosted стек и runbook

Минимальный стек (ADR-0005): **db** (postgres 17) + **auth** (GoTrue) + **rest** (PostgREST) + **nginx** (статика фронта + прокси `/auth/v1`, `/rest/v1`) + одноразовый **migrate** (миграции, гранты, опционально сид). Studio/Realtime/Storage не входят — MVP их не использует.

Фронт — это каталог собранной статики (`frontend/build/web` в репо или `frontend/` в релизном бандле), nginx раздаёт его как есть.

Адрес API вшивается в бандл при сборке (`--dart-define=SUPABASE_URL=...`). Исключение — режим `auto` (`--dart-define=SUPABASE_URL=auto`): адрес не вшивается, а выводится в рантайме из адреса страницы (`Uri.base`). Так как nginx отдаёт и фронт, и прокси `/auth/v1` + `/rest/v1` одним хостом, бандл не привязан к IP/порту/сети и не требует пересборки при переезде стенда (см. «Демо-стенд на Windows»).

## Установка с нуля

Требования: docker + docker compose; 2 vCPU / 2+ ГБ RAM.

```sh
cd deploy

# 1. Секреты и .env (генерит случайные пароли, JWT_SECRET и оба JWT-ключа)
node gen-keys.js > .env
#   Без node на сервере:
#   docker run --rm -v "${PWD}:/w" -w /w node:22-alpine node gen-keys.js > .env

# 2. Подправь .env под стенд: SITE_URL, API_EXTERNAL_URL, NGINX_PORT
#    (например https://casenest.company.local; TLS обычно терминирует корпоративный прокси)

# 3. Поднять стек (миграции применятся автоматически; при APPLY_SEED=true — и демо-данные)
docker compose up -d

# 4. Проверка
docker compose logs migrate          # ждём "DONE"
curl -s http://localhost:8088/ | head    # index.html Casenest

# 5. Бэкапы сразу включить (см. ниже) — cron в примере внутри backup.sh
```

Демо-аккаунты (только при `APPLY_SEED=true`, пароль `casenest123`):
`admin@ / manager@ / tester@ / viewer@casenest.local`.

## Обновление до новой версии

```sh
cd deploy
./backup.sh                                   # 1. ВСЕГДА бэкап
# 2. Развернуть новый релизный бандл рядом (или git fetch + checkout vX.Y.Z):
#    в нём свежие frontend/, supabase/migrations/, deploy/
docker compose up -d                          # 3. migrate дозакатает недостающие миграции
docker compose logs migrate                   # 4. убедиться: APPLY только новых файлов, DONE
curl -s http://localhost:<порт>/ | head       # 5. smoke: фронт отвечает
```

Откат версии: свежий бэкап + бандл предыдущей версии + `./restore.sh backups/<дамп>`.

## Бэкапы

- `./backup.sh` — pg_dump (custom) в `backups/`, ротация 14 штук (`BACKUP_KEEP=30` — хранить 30);
- восстановление: `./restore.sh backups/casenest-ГГГГММДД-ЧЧММСС.dump` (затирает текущие данные — сначала `backup.sh`);
- cron: `0 2 * * * /opt/casenest/deploy/backup.sh >> /var/log/casenest-backup.log 2>&1`;
- Windows-стенд: `deploy/backup.ps1` (та же логика без bash) + Планировщик задач — команды в разделе ниже;
- периодически проверяй восстановимость на тестовой машине.

## Демо-стенд на Windows (доступ из LAN)

Стенд для показа/тестирования на обычном ПК: тот же docker-compose, фронт собран в режиме `auto` — смена сети/IP не требует пересборки. Настраивалось один раз:

1. **Сборка фронта** — `pwsh -File scripts\build-frontend.ps1`: сам вшивает `SUPABASE_URL=auto` и `SUPABASE_ANON_KEY` из `deploy/.env`. Равносильная ручная команда:

   ```powershell
   cd frontend
   flutter build web --release --dart-define=SUPABASE_URL=auto "--dart-define=SUPABASE_ANON_KEY=<anon>"
   ```

   ВАЖНО: сборка «просто» `flutter build web --release` без defines вшивает дефолты `frontend/lib/core/env.dart` — dev-стек `127.0.0.1:54321` + demo-ключ. Бандл на стенде начнёт ходить за авторизацией в дев-стек, и логин сломается, как только тот не отвечает (`ERR_EMPTY_RESPONSE`, инцидент 2026-10-21).

2. **Файрвол** — входящий TCP `NGINX_PORT` для устройств из LAN, при любом профиле сети (иначе Public-профиль Wi-Fi молча режет доступ тестировщикам):

   ```powershell
   New-NetFirewallRule -DisplayName 'CaseNest stand nginx 8088' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8088 -Profile Any
   ```

3. **Бэкап по расписанию** (тестовый прогон: `pwsh -File deploy\backup.ps1`):

   ```powershell
   $action  = New-ScheduledTaskAction -Execute (Get-Command pwsh).Source -Argument '-NoProfile -File "<repo>\deploy\backup.ps1"'
   $trigger = New-ScheduledTaskTrigger -Daily -At 02:00
   Register-ScheduledTask -TaskName 'CaseNest backup' -Action $action -Trigger $trigger -Settings (New-ScheduledTaskSettingsSet -StartWhenAvailable) -Force
   ```

4. **Сон** — чтобы ПК не уснул посреди тестов: `powercfg /change standby-timeout-ac 0`.

Стенд доступен как `http://<IP-ПК>:8088` с любого устройства той же сети (IP: `ipconfig`; смена IP ничего не ломает — режим `auto`). Наружу торчит только nginx; БД слушает только `127.0.0.1`.

Осторожно: правило файрвола с `-Profile Any` открывает порт и в чужих сетях (кафе/коворкинг) — при переносе ПК с работающим стендом останавливай стек (`docker compose stop`). Порт без слушателя закрыт физически.

## Переменные

Полный справочник — `.env.example`. Главное: `APPLY_SEED=false` на проде заказчика; `DISABLE_SIGNUP=true` (саморегистрация закрыта, пользователей заводит админ — см. «Заведение пользователей»); `DB_BIND=127.0.0.1` не светить БД наружу.

## Заведение пользователей

Саморегистрация закрыта: `DISABLE_SIGNUP=true` по умолчанию, эндпоинт `/auth/v1/signup` отклоняет запросы. Аккаунты заводит администратор стенда.

Скрипт (из корня репо; service-ключ и порт стенда читаются из `deploy/.env`, пользователь создаётся сразу подтверждённым):

```powershell
powershell -File scripts/provision_user.ps1 -Email user@company.local -FullName 'Иван Иванов'
# -Password не задан — пароль генерируется и печатается в выводе
```

Без PowerShell — curl (service-ключ из `deploy/.env`):

```sh
curl -s -X POST "http://<host>:<порт>/auth/v1/admin/users" \
  -H "apikey: $SUPABASE_SERVICE_KEY" -H "Authorization: Bearer $SUPABASE_SERVICE_KEY" \
  -H "Content-Type: application/json" \
  -d '{"email":"user@company.local","password":"<пароль>","email_confirm":true}'
```

Дальше: админ добавляет пользователя в клиент на странице «Участники» (роль admin / manager / tester / viewer). Пользователь без единого членства при первом входе может сам создать клиента и станет его admin (bootstrap — так на чистом стенде с `APPLY_SEED=false` заводят первого администратора).

Смена/сброс пароля — admin API `PUT /auth/v1/admin/users/<id>` (поле `password`); self-service сброс не работает (SMTP выключен).

## Безопасность / харднинг

- **HTTPS**: терминируй TLS корпоративным reverse-proxy перед nginx (или замени образ на nginx с certbot). Отдай в `SITE_URL`/`API_EXTERNAL_URL` https-адрес.
- **anon-ключ** публичен по дизайну (данные защищает RLS) и вшивается во фронт при сборке. **service_role — секретен.**
- **Ротация JWT_SECRET** инвалидирует все сессии и оба ключа — перегенерируй `.env` (gen-keys.js) и пересобери фронт.
- **Упрощение v1**: GoTrue и migrate ходят в БД суперпользователем postgres. Для демо/малого стенда приемлемо; харднинг отдельными ролями — в бэклоге.
- SMTP выключен: письма не отправляются (подтверждения email и сброс пароля не работают — авто-подтверждение включено). Заводить пользователей через admin API (см. «Заведение пользователей») или сид.

## Диагностика

```sh
docker compose ps                    # все Up, migrate — exited(0)
docker compose logs -f auth          # login-ошибки, миграции auth-схемы
docker compose logs migrate          # применение миграций
docker compose logs -f rest          # SQL/RLS-ошибки по запросам
curl -s http://localhost:<порт>/rest/v1/ -H "apikey: <anon>"   # живой PostgREST
```

Типовые проблемы: `migrate` ждёт `auth.uid` → смотри `logs auth` (обычно неверный `POSTGRES_PASSWORD` после пересоздания volume); 401 на `/rest/v1` → в запросе нет `apikey`/`Authorization`; пустые данные → RLS: пользователь не участник клиента; `port is already allocated` для `DB_PORT` — на dev-машине с локальным supabase CLI порты 54321–54325 заняты, поставь в `.env` другой (например `DB_PORT=54330`).

Грабли, найденные при валидации стека (уже учтены в compose/сидe — не удаляй молча):

- **GoTrue не создаёт схему `auth`** — её создаёт `db-init.sh` при первом initdb (только на чистом volume).
- **`search_path=auth` в DSN GoTrue обязателен**: его рабочие запросы (`users`, `refresh_tokens`...) не квалифицируют схему. Без него — `relation "users" does not exist` при живых таблицах.
- **`GOTRUE_JWT_AUD=authenticated` обязателен**: password-grant ищет юзера по `aud`. Без него сид-аккаунты (`aud='authenticated'`) получают 400 `invalid_credentials`, при том что созданные через API — работают.
- **Сид создаёт `auth.identities`**: иначе GoTrue-миграция `backfill_email_identity` (может прийти после сида) падает на `NOT NULL provider_id`. Важно: `provider_id` = id пользователя — в таблице есть `UNIQUE(provider_id, provider)`, и одинаковый пустой `provider_id` у всех сид-аккаунтов молча съедается `on conflict` (вставится только первый, у остальных identity не будет; на логин не влияет, но данные кривые).
- **`PGRST_DB_EXTRA_SEARCH_PATH=public`**: схемы `extensions` в чистом postgres нет; с дефолтным `public,extensions` PostgREST не строит schema cache (503/PGRST002).
- **`PGRST_LOG_LEVEL`**: допустимы `crit/error/warn/info` (не `log`).
