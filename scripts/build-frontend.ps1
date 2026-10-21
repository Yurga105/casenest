# Сборка фронтенда: pub get, analyze, release-сборка web.
# По умолчанию собирает бандл ДЛЯ СТЕНДА (deploy/docker-compose.yml):
#   --dart-define=SUPABASE_URL=auto            — адрес API выводится в рантайме из адреса
#                                                 страницы (same-origin nginx, см. frontend/lib/core/env.dart)
#   --dart-define=SUPABASE_ANON_KEY=<из deploy/.env>
# БЕЗ defines бандл молча получил бы дефолт env.dart — 127.0.0.1:54321 (dev-стек supabase CLI)
# и demo-ключ: стенд на :8088 начинает ходить за авторизацией в дев-стек и ломается,
# как только тот не отвечает (regress 2026-10-21: ERR_EMPTY_RESPONSE на логине).
#
# Запуск:
#   pwsh -File scripts\build-frontend.ps1                # бандл стенда (auto + anon из deploy/.env)
#   pwsh -File scripts\build-frontend.ps1 -Dev           # под локальный dev-стек supabase CLI (54321, demo-ключ)
#   pwsh -File scripts\build-frontend.ps1 -SupabaseUrl http://192.168.1.5:8088   # явный адрес

param(
    [string]$SupabaseUrl = 'auto',   # 'auto' | явный URL
    [string]$AnonKey,                # по умолчанию SUPABASE_ANON_KEY из deploy/.env
    [switch]$Dev                     # ярлык: сборка под dev-стек 54321 (defines не вшиваются)
)

if ($Dev) { $SupabaseUrl = 'http://127.0.0.1:54321' }

if (-not $AnonKey -and -not $Dev) {
    $envFile = Join-Path $PSScriptRoot '..\deploy\.env'
    foreach ($line in Get-Content $envFile) {
        if ($line -match '^\s*SUPABASE_ANON_KEY=(?<v>\S+)\s*$') { $AnonKey = $Matches['v']; break }
    }
    if (-not $AnonKey) { throw "SUPABASE_ANON_KEY не найден в $envFile — задай -AnonKey." }
}

$defines = @("--dart-define=SUPABASE_URL=$SupabaseUrl")
if ($AnonKey) { $defines += "--dart-define=SUPABASE_ANON_KEY=$AnonKey" }

$ErrorActionPreference = 'Continue'
$env:Path += ";$env:USERPROFILE\dev\flutter\bin"
Set-Location (Join-Path $PSScriptRoot '..\frontend')

Write-Output '=== flutter pub get ==='
flutter pub get
Write-Output "pub get exit: $LASTEXITCODE"

Write-Output '=== flutter analyze ==='
flutter analyze
Write-Output "analyze exit: $LASTEXITCODE"

Write-Output "=== flutter build web --release @defines ==="
flutter build web --release @defines
Write-Output "build web exit: $LASTEXITCODE"

Write-Output '=== BUILD SCRIPT DONE ==='
