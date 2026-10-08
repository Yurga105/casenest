# Windows-обёртка backup.sh (та же логика: pg_dump custom-формат + ротация).
# Используется Планировщиком задач (задача «CaseNest backup», 02:00 ежедневно).
# Запуск вручную:  pwsh -File deploy\backup.ps1          (хранить 14 копий)
#                  pwsh -File deploy\backup.ps1 -Keep 30
param(
    [int]$Keep = 14
)

$ErrorActionPreference = 'Stop'
$deploy = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $deploy

$ts = Get-Date -Format 'yyyyMMdd-HHmmss'
New-Item backups -ItemType Directory -Force | Out-Null

# Дамп пишем ВНУТРИ контейнера и забираем docker cp: бинарный custom-формат
# нельзя прокидывать через пайп PowerShell (побьётся кодировка).
docker compose exec -T db sh -c "pg_dump -U postgres -d postgres --format=custom --file=/tmp/casenest-$ts.dump"
if ($LASTEXITCODE -ne 0) { throw 'pg_dump завершился с ошибкой' }
docker compose cp "db:/tmp/casenest-$ts.dump" "backups/casenest-$ts.dump"
if ($LASTEXITCODE -ne 0) { throw 'docker compose cp завершился с ошибкой' }
docker compose exec -T db rm "/tmp/casenest-$ts.dump"

# Ротация: оставляем свежие $Keep штук
Get-ChildItem backups/casenest-*.dump |
    Sort-Object LastWriteTime -Descending |
    Select-Object -Skip $Keep |
    Remove-Item -Force

Write-Output "OK: backups/casenest-$ts.dump (хранится $Keep)"
