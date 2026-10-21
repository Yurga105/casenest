# cn_sync — идемпотентный импорт тестовых артефактов в CaseNest

Парсит QA-артефакты из `qa/artifacts/` (Gherkin `.feature`, RU/EN; Markdown-чеклисты) и через PostgREST (service_role) приводит стенд в соответствие репозиторию: создаёт отсутствующее, обновляет изменившееся, совпадающее не трогает. **Повторный прогон на тех же файлах не делает ни одной записи** (проверено тестом `test_rerun_is_read_only` и живым прогоном: `skipped: 45/45`).

CaseNest — источник истины: локальных state-файлов нет, отпечаток артефакта каждый раз вычисляется из БД и сравнивается с отпечатком черновика (sha256 канонического JSON). Идентичность артефакта — кортеж `(модуль, тип, нормализованный заголовок)`.

## Быстрый старт

```pwsh
Set-Location scripts\cn_sync
python -m cn_sync sync --dry-run     # план без записи
python -m cn_sync sync               # применить
python -m cn_sync sync               # контроль идемпотентности: все skipped
```

Требования: Python 3.12+, `pip install requests`; работающий стенд (`deploy/docker-compose.yml`, по умолчанию `http://127.0.0.1:8088`).

## Конфигурация

Приоритет: CLI-флаги > переменные окружения > `deploy/.env` (только `SUPABASE_SERVICE_KEY`) > значения по умолчанию.

| Переменная | По умолчанию | Смысл |
|---|---|---|
| `CASENEST_URL` | `http://127.0.0.1:8088` | базовый URL стенда (nginx → `/rest/v1`) |
| `CASENEST_SERVICE_KEY` | `deploy/.env` → `SUPABASE_SERVICE_KEY` | JWT service_role |
| `CASENEST_CLIENT` / `CASENEST_PROJECT` | `CaseNest` / `TMS` | назначение импорта |
| `CASENEST_CLIENT_ADMIN_EMAIL` | `admin@casenest.local` | админ нового клиента (бот не имеет `auth.uid()` для триггера) |
| `CASENEST_BOT_EMAIL` | `sync-bot@casenest.local` | автор артефактов; заводится `scripts/provision_sync_bot.sql` |
| `CASENEST_TIMEOUT` | `15` | таймаут HTTP, сек |

Новый клиент создаётся скриптом один раз; доступ admin выдаётся человеку из `CASENEST_CLIENT_ADMIN_EMAIL` (существующий клиент не трогается).

## CLI

```
python -m cn_sync sync [--root DIR] [--client NAME] [--project NAME]
                       [--changed-from GIT_REF] [--dry-run]
                       [--report-json PATH] [--verbose]
```

- `--changed-from origin/main` — синхронизировать только файлы, изменившиеся относительно git-REF (для CI на PR).
- `--report-json` — машинный отчёт (статусы по каждому артефакту) для CI-артефактов.
- Коды возврата: `0` — прогон дошёл до конца (ошибки отдельных артефактов смотри в отчёте); `2` — конфигурация или связь со стендом.

## Форматы источников

**`.feature` (Gherkin, `# language: ru` или en)** — каждый сценарий = тест-кейс; шаги `Дано/Допустим/When…`, `Предыстория:` добавляется в начало каждого сценария фичи. Приоритет: тег фичи `@critical/@high/@medium/@low` (алиас `@regression` → `medium`), тег сценария перекрывает. `Структура сценария` + `Примеры:` разворачивается в построчные кейсы. Строка `Ожидаемый результат: …` после шага попадает в `steps.expected_result`. Модуль: тег `@module:Путь/Подмодуль`, иначе front-matter, иначе путь папок от `qa/artifacts/` (`qa/artifacts/Дизайн-система/Токены/x.feature` → `Дизайн-система/Токены`).

**`.md` (чек-лист)** — `# Заголовок` = имя, `- [ ] пункт` = пункт чек-листа; front-matter `priority`, `description`, опционально `module` (переопределяет путь папок).

Заголовки кейсов уникальны в рамках модуля (нормализация: схлопывание пробелов + casefold) — иначе кейсы будут перезатирать друг друга.

## Как добавить формат

1. Новый модуль в `cn_sync/parsers/`: класс с `extensions = (".xxx",)` и `parse(path, text, rel_dir) -> list[ArtifactDraft]` (см. `md_checklist.py` как самый короткий образец).
2. Зарегистрировать в `PARSERS` в `parsers/__init__.py` — коллектор подхватит по суффиксу файла.
3. Тест-парсер в `tests/` на фикстуре-строке (без диска/сети, как `test_gherkin_parser.py`).

## Тесты и верификация

```pwsh
Set-Location scripts\cn_sync; python -m unittest discover -s tests -t .   # 25 тестов, сеть не нужна
```

Сверка содержимого стенда (Windows, psql только через docker exec):

```pwsh
docker cp scripts\cn_sync\verify_sync.sql casenest-db-1:/tmp/
docker exec casenest-db-1 psql -U postgres -d postgres -f /tmp/verify_sync.sql
```

## CI-рецепт (GitHub Actions)

```yaml
- name: Sync QA artifacts
  env:
    CASENEST_URL: ${{ secrets.CASENEST_URL }}
    CASENEST_SERVICE_KEY: ${{ secrets.CASENEST_SERVICE_KEY }}
  run: |
    pip install requests
    cd scripts/cn_sync && python -m cn_sync sync --changed-from origin/main --report-json ../../sync-report.json
```

Ключ service_role даёт полный доступ к данным стенда — хранить только в secrets CI, в git не коммитить.

## Грабли (найдены на живом стенде)

- **PostgREST `PGRST102 «All object keys must match»`** на batch-insert: во всех строках батча должен быть одинаковый набор ключей. Поэтому `engine._child_rows` всегда включает `expected_result` (в т.ч. `null`).
- **Windows: после сна/гибернации хоста Docker-порты «протухают»** (соединение принимается и сразу закрывается, при этом внутри контейнера всё живо). Лечение: `docker restart casenest-nginx-1` (перебиндовка published-порта), в тяжёлом случае `wsl --shutdown`.
- **psql с хоста на 54330 не ходит** — известное ограничение среды; SQL выполняется через `docker cp` + `docker exec psql`.
