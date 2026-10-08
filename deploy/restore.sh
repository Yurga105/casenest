#!/bin/sh
# Восстановление БД Casenest из бэкапа: ./restore.sh backups/casenest-YYYYMMDD-HHMMSS.dump
# ВНИМАНИЕ: затирает текущие данные (pg_restore --clean). Перед этим сделай свежий backup.sh.
set -e
cd "$(dirname "$0")"
if [ $# -ne 1 ]; then
  echo "Использование: ./restore.sh backups/casenest-YYYYMMDD-HHMMSS.dump"
  exit 1
fi
DUMP=$(basename "$1")
[ -f "backups/$DUMP" ] || { echo "Не найден backups/$DUMP"; exit 1; }

docker compose cp "backups/$DUMP" db:/tmp/restore.dump
docker compose exec -T db pg_restore -U postgres -d postgres \
  --clean --if-exists /tmp/restore.dump
docker compose exec -T db rm /tmp/restore.dump
echo "RESTORED: $DUMP"
