# Deploy Casenest — self-hosted стек и runbook

Минимальный стек (ADR-0005): **db** (postgres 17) + **auth** (GoTrue) + **rest** (PostgREST) + **nginx** (статика фронта + прокси `/auth/v1`, `/rest/v1`) + одноразовый **migrate** (миграции, гранты, опционально сид). Studio/Realtime/Storage не входят — MVP их не использует.

Фронт — это каталог собранной статики (`frontend/build/web` в репо или `frontend/` в релизном бандле), nginx раздаёт его как есть.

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
- периодически проверяй восстановимость на тестовой машине.

## Переменные

Полный справочник — `.env.example`. Главное: `APPLY_SEED=false` на проде заказчика; `DISABLE_SIGNUP=true` после заведения пользователей; `DB_BIND=127.0.0.1` не светить БД наружу.

## Безопасность / харднинг

- **HTTPS**: терминируй TLS корпоративным reverse-proxy перед nginx (или замени образ на nginx с certbot). Отдай в `SITE_URL`/`API_EXTERNAL_URL` https-адрес.
- **anon-ключ** публичен по дизайну (данные защищает RLS) и вшивается во фронт при сборке. **service_role — секретен.**
- **Ротация JWT_SECRET** инвалидирует все сессии и оба ключа — перегенерируй `.env` (gen-keys.js) и пересобери фронт.
- **Упрощение v1**: GoTrue и migrate ходят в БД суперпользователем postgres. Для демо/малого стенда приемлемо; харднинг отдельными ролями — в бэклоге.
- SMTP выключен: письма не отправляются (подтверждения email и сброс пароля не работают — авто-подтверждение включено). Заводить пользователей через signup или сид.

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
