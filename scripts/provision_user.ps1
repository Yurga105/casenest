# ============================================================================
# Casenest: заведение пользователя на стенде через GoTrue admin API.
#
# Саморегистрация закрыта (DISABLE_SIGNUP=true), аккаунты создаёт администратор
# стенда — этим скриптом или curl-рецептом из deploy/README.md («Заведение
# пользователей»).
#
# Использование (из корня репо):
#   powershell -File scripts/provision_user.ps1 -Email user@company.local
#   powershell -File scripts/provision_user.ps1 -Email u@co.local -Password 'Secret1!' -FullName 'Иван Иванов'
#
# Адрес стенда и service-ключ по умолчанию читаются из deploy/.env
# (SUPABASE_SERVICE_KEY + NGINX_PORT); переопределяются параметрами -Url / -ServiceKey.
# Пользователь создаётся сразу подтверждённым (SMTP на стенде выключен);
# профиль в public.profiles создаёт триггер on_auth_user_created.
# Членств у нового пользователя нет: админ добавит его в клиент на странице
# «Участники», либо он сам создаст первый клиент и станет его admin (bootstrap).
# ============================================================================
param(
  [Parameter(Mandatory = $true)][string]$Email,
  [string]$Password,   # не задан — генерируется и печатается в выводе
  [string]$FullName,   # попадёт в user_metadata.full_name (отображаемое имя)
  [string]$Url,        # напр. http://127.0.0.1:8088; по умолчанию из deploy/.env
  [string]$ServiceKey  # по умолчанию SUPABASE_SERVICE_KEY из deploy/.env
)

$ErrorActionPreference = 'Stop'

# --- deploy/.env: service-ключ и порт стенда (если не заданы параметрами) ---
if (-not $ServiceKey -or -not $Url) {
  $envFile = Join-Path $PSScriptRoot '..\deploy\.env'
  if (-not (Test-Path $envFile)) {
    throw "deploy/.env не найден ($envFile) — задай -Url и -ServiceKey явно."
  }
  foreach ($line in Get-Content $envFile) {
    if (-not $ServiceKey -and $line -match '^\s*SUPABASE_SERVICE_KEY=(\S+)') { $ServiceKey = $Matches[1] }
    if (-not $Url -and $line -match '^\s*NGINX_PORT=(\d+)') { $Url = "http://127.0.0.1:$($Matches[1])" }
  }
}
if (-not $ServiceKey) { throw 'SUPABASE_SERVICE_KEY не найден — задай -ServiceKey.' }
if (-not $Url) { $Url = 'http://127.0.0.1:8088' }

# --- пароль: криптослучайный, если не задан ---
if (-not $Password) {
  $bytes = New-Object byte[] 12
  [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  $Password = [Convert]::ToBase64String($bytes)
}

$body = @{ email = $Email; password = $Password; email_confirm = $true }
if ($FullName) { $body['user_metadata'] = @{ full_name = $FullName } }

try {
  $resp = Invoke-RestMethod -Method Post -Uri "$($Url.TrimEnd('/'))/auth/v1/admin/users" `
    -Headers @{ apikey = $ServiceKey; Authorization = "Bearer $ServiceKey" } `
    -ContentType 'application/json' `
    -Body ($body | ConvertTo-Json -Depth 4)
} catch {
  $detail = ''
  try { $detail = (($_.ErrorDetails.Message) | ConvertFrom-Json).msg } catch {}
  throw "Не удалось создать пользователя: $($_.Exception.Message) $detail"
}

Write-Host "Пользователь создан:"
Write-Host "  email:  $Email"
Write-Host "  id:     $($resp.id)"
if (-not $PSBoundParameters.ContainsKey('Password')) {
  Write-Host "  пароль (сгенерирован): $Password"
}
Write-Host "Дальше: добавить в клиент — страница «Участники» (роль admin/manager/tester/viewer);"
Write-Host "без членств пользователь может сам создать первый клиент и стать его admin (bootstrap)."
