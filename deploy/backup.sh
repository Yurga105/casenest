#!/bin/sh
# Бэкап БД Casenest: pg_dump (custom-формат) в deploy/backups/, ротация по количеству.
# Запуск:  ./backup.sh            (из каталога deploy/)
# cron:    0 2 * * *  /opt/casenest/deploy/backup.sh >> /var/log/casenest-backup.log 2>&1
# Ротация: BACKUP_KEEP=30 ./backup.sh   (по умолчанию храним 14)
set -e
cd "$(dirname "$0")"
KEEP=${BACKUP_KEEP:-14}
TS=$(date +%Y%m%d-%H%M%S)
mkdir -p backups

docker compose exec -T db pg_dump -U postgres -d postgres \
  --format=custom --file "/tmp/casenest-$TS.dump"
docker compose cp "db:/tmp/casenest-$TS.dump" "backups/casenest-$TS.dump"
docker compose exec -T db rm "/tmp/casenest-$TS.dump"

# ротация: оставляем свежие KEEP штук
ls -1t backups/casenest-*.dump 2>/dev/null | tail -n +"$((KEEP + 1))" | xargs -r rm -f
echo "OK: backups/casenest-$TS.dump (хранится $KEEP)"
