#!/bin/sh
# Раннер миграций Casenest для self-hosted стека (ADR-0005).
# Идемпотентен: применяет только файлы, которых нет в public._deploy_migrations.
# Порядок: ждём БД -> ждём схему auth (создаёт GoTrue) -> миграции -> гранты -> сид.
set -e

DB="postgresql://postgres:${POSTGRES_PASSWORD}@db:5432/postgres"

echo "[migrate] ждём БД..."
until pg_isready -h db -U postgres -d postgres -q; do sleep 1; done

echo "[migrate] ждём GoTrue (auth.uid + auth.identities)..."
i=0
until psql "$DB" -tAc "select exists(select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where p.proname = 'uid' and n.nspname = 'auth') and exists(select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace where c.relname = 'identities' and n.nspname = 'auth')" \
  | grep -q t; do
  i=$((i + 1))
  if [ "$i" -gt 120 ]; then
    echo "FATAL: auth.uid не появился за 240с — смотри логи контейнера auth"
    exit 1
  fi
  sleep 2
done

psql "$DB" -q -c "create table if not exists public._deploy_migrations (
  name text primary key,
  applied_at timestamptz not null default now()
)"

for f in $(ls /src/migrations/*.sql | sort); do
  name=$(basename "$f")
  if psql "$DB" -tAc "select 1 from public._deploy_migrations where name = '$name'" | grep -q 1; then
    echo "[migrate] SKIP $name"
  else
    echo "[migrate] APPLY $name"
    psql "$DB" -q -v ON_ERROR_STOP=1 -f "$f"
    psql "$DB" -q -c "insert into public._deploy_migrations(name) values ('$name')"
  fi
done

echo "[migrate] grants..."
psql "$DB" -q -v ON_ERROR_STOP=1 -f /grants.sql

if [ "${APPLY_SEED:-false}" = "true" ] && [ -d /src/seed ]; then
  if psql "$DB" -tAc "select 1 from public._deploy_migrations where name = '_seed'" | grep -q 1; then
    echo "[migrate] SKIP seed (уже применён)"
  else
    for f in $(ls /src/seed/*.sql | sort); do
      echo "[migrate] SEED $(basename "$f")"
      psql "$DB" -q -v ON_ERROR_STOP=1 -f "$f"
    done
    psql "$DB" -q -c "insert into public._deploy_migrations(name) values ('_seed')"
  fi
fi

echo "[migrate] DONE"
