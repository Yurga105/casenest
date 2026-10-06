# Инициализация локального Postgres (zonky-бинарники, без прав администратора),
# применение стаба auth, миграций и seed через node-клиент (run-sql.js).
# Порт 5433, суперпользователь postgres (trust — только локальная разработка!).
#
# Запуск: pwsh -File scripts\setup-db-local.ps1 [-Reset]
#   -Reset — пересоздать базу с нуля (drop + create + миграции + seed)
#   Повторный запуск без -Reset: пропускает применённые миграции, только seed.

param([switch]$Reset)

$ErrorActionPreference = 'Stop'

$pg = "$env:USERPROFILE\dev\pgsql"
$data = "$env:USERPROFILE\dev\pgdata"
$repo = "$env:USERPROFILE\casenest"
$initdb = Get-ChildItem $pg -Recurse -Filter initdb.exe | Select-Object -First 1
if (-not $initdb) { throw 'initdb.exe не найден в ~/dev/pgsql' }
$bin = $initdb.DirectoryName

if (-not (Test-Path "$data\PG_VERSION")) {
    Write-Output '== initdb'
    & "$bin\initdb.exe" -D $data -U postgres -A trust -E UTF8 --no-locale
    if ($LASTEXITCODE -ne 0) { throw 'initdb failed' }
}

$serverUp = Test-NetConnection -ComputerName localhost -Port 5433 `
    -InformationLevel Quiet -WarningAction SilentlyContinue
if (-not $serverUp) {
    Write-Output '== pg_ctl start'
    & "$bin\pg_ctl.exe" -D $data -o '-p 5433' -l "$env:TEMP\pg.log" start
    Start-Sleep -Seconds 2
}

Write-Output '== npm deps (pg)'
Push-Location "$repo\scripts"
npm install --no-fund --no-audit 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Pop-Location; throw 'npm install failed' }
Pop-Location

if ($Reset) {
    Write-Output '== drop database casenest'
    node "$repo\scripts\drop-db.js"
    if ($LASTEXITCODE -ne 0) { throw 'drop failed' }
}

$sqlFiles = @("$repo\supabase\tests\auth_stub.sql")
node "$repo\scripts\check-schema.js"
if ($LASTEXITCODE -eq 0) { $schemaApplied = $true }

if (-not $schemaApplied) {
    $sqlFiles += Get-ChildItem "$repo\supabase\migrations\*.sql" |
        Sort-Object Name | Select-Object -ExpandProperty FullName
} else {
    Write-Output '== схема уже применена, миграции пропущены'
}

$sqlFiles += Get-ChildItem "$repo\supabase\seed\*.sql" |
    Sort-Object Name | Select-Object -ExpandProperty FullName

Write-Output '== apply'
node "$repo\scripts\run-sql.js" @sqlFiles
if ($LASTEXITCODE -ne 0) { throw 'sql apply failed' }

Write-Output '=== DB READY ==='

