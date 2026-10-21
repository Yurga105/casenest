# Сборка релизного бандла Casenest (двухслойный архив — см. archive/README.md и ADR-0005).
# Скрипт:
#   1) собирает frontend (flutter build web --release с --dart-define SUPABASE_URL / SUPABASE_ANON_KEY);
#   2) формирует archive/_staging/<версия>/: frontend + снапшот supabase/migrations + deploy/ + RESTORE.md;
#   3) пакует archive/dist/casenest-<версия>.tar.gz и считает SHA256;
#   4) готовит текстовый манифест archive/<версия>/ (RELEASE_NOTES, SHA256SUMS, provenance) — его коммитим.
# Запуск: pwsh -File scripts\make-release.ps1 -Version v0.4.0 [-SupabaseUrl auto] [-SupabaseAnonKey <ключ>]
#   по умолчанию: SUPABASE_URL=auto + SUPABASE_ANON_KEY из deploy/.env
# Дальше руками: ревью манифеста → коммит → git tag → бандл в GitHub Release тега.

param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^v\d+\.\d+\.\d+$')]
    [string]$Version,                                   # семвер-тег, например v0.4.0

    # URL Supabase целевого стенда, вшивается в сборку (у каждого стенда свой).
    # 'auto' — адрес не вшивается: фронт выводит его из адреса страницы
    # (self-hosted nginx-стенд: тот же хост раздаёт фронт и /auth/v1, /rest/v1).
    [string]$SupabaseUrl = 'auto',

    # Anon-ключ целевого стенда (публичен по дизайну, данные защищает RLS).
    # По умолчанию — SUPABASE_ANON_KEY из deploy/.env. Бандл без ключа молча
    # получил бы demo-ключ env.dart и работал бы только на dev-стеке (инцидент 2026-10-21).
    [string]$SupabaseAnonKey = ''
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$env:Path += ";$env:USERPROFILE\dev\flutter\bin"

function Step([string]$msg) { Write-Output "`n=== $msg ===" }

# --- 0. Пре-чеки ---------------------------------------------------------------
Step 'Пре-чеки'
if (-not (Test-Path "$repo\CHANGELOG.md")) { throw 'CHANGELOG.md не найден — сначала заполни секцию релиза.' }
$existingTag = git -C $repo tag -l $Version
if ($existingTag) { throw "Тег $Version уже существует; пересборка выпущенной версии запрещена (ADR-0005)." }
if (Test-Path "$repo\archive\$Version") { throw "Манифест archive\$Version уже существует — удали вручную, если это незавершённая сборка." }
$dirty = git -C $repo status --porcelain
if ($dirty) {
    Write-Output "ВНИМАНИЕ: рабочее дерево не чистое (файлов: $(($dirty | Measure-Object).Count)) — это попадёт в provenance."
}
$commit = (git -C $repo rev-parse HEAD).Trim()

# --- 1. Сборка frontend --------------------------------------------------------
if (-not $SupabaseAnonKey) {
    $envFile = Join-Path $repo 'deploy\.env'
    if (Test-Path $envFile) {
        foreach ($line in Get-Content $envFile) {
            if ($line -match '^\s*SUPABASE_ANON_KEY=(?<v>\S+)\s*$') { $SupabaseAnonKey = $Matches['v']; break }
        }
    }
    if (-not $SupabaseAnonKey) {
        throw "SUPABASE_ANON_KEY не задан и не найден в deploy\.env — задай -SupabaseAnonKey (бандл без ключа получит demo-ключ env.dart)."
    }
}

Step 'flutter build web --release'
Push-Location "$repo\frontend"
try {
    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get завершился с ошибкой' }
    $defines = @("--dart-define=SUPABASE_URL=$SupabaseUrl")
    if ($SupabaseAnonKey) { $defines += "--dart-define=SUPABASE_ANON_KEY=$SupabaseAnonKey" }
    flutter build web --release @defines
    if ($LASTEXITCODE -ne 0) { throw 'flutter build web завершился с ошибкой' }
} finally { Pop-Location }
if (-not (Test-Path "$repo\frontend\build\web\index.html")) { throw 'Не найден frontend\build\web\index.html' }

# --- 2. Сборка staging ---------------------------------------------------------
Step "staging archive/_staging/$Version"
$staging = "$repo\archive\_staging\$Version"
if (Test-Path $staging) { Remove-Item $staging -Recurse -Force }
New-Item "$staging\frontend" -ItemType Directory -Force | Out-Null
New-Item "$staging\supabase\migrations" -ItemType Directory -Force | Out-Null

Copy-Item "$repo\frontend\build\web\*" "$staging\frontend" -Recurse -Force
Copy-Item "$repo\supabase\migrations\*.sql" "$staging\supabase\migrations" -Force
if (Test-Path "$repo\supabase\seed") {
    New-Item "$staging\supabase\seed" -ItemType Directory -Force | Out-Null
    Copy-Item "$repo\supabase\seed\*.sql" "$staging\supabase\seed" -Force
}

if (Test-Path "$repo\deploy") {
    Copy-Item "$repo\deploy" "$staging\deploy" -Recurse -Force
    # секреты и локальные бэкапы не ездят в бандле
    Get-ChildItem "$staging\deploy" -Recurse -Include '*.env' -File | Remove-Item -Force
    if (Test-Path "$staging\deploy\backups") { Remove-Item "$staging\deploy\backups" -Recurse -Force }
} else {
    Write-Output 'ВНИМАНИЕ: deploy/ не существует — бандл собран без прод-стека (см. ADR-0005, Трек 1).'
}

# CanvasKit обязан лежать в бандле локально (air-gapped, ADR-0005).
if (-not (Test-Path "$staging\frontend\canvaskit")) {
    Write-Output 'ВНИМАНИЕ: frontend\canvaskit не найден в сборке — проверь, что Flutter кладёт CanvasKit локально (иначе air-gapped-стенд покажет белый экран).'
}

$lastMigration = Get-ChildItem "$staging\supabase\migrations\*.sql" |
    ForEach-Object { $_.BaseName } | Sort-Object | Select-Object -Last 1
@"
Casenest $Version
Дата сборки: $(Get-Date -Format 'yyyy-MM-dd HH:mm K')
Supabase URL (вшит во фронт): $SupabaseUrl
Схема БД: последняя миграция $lastMigration
"@ | Set-Content "$staging\VERSION" -Encoding utf8

@"
# Развёртывание Casenest $Version с нуля

1. Требования: docker + docker compose; 2 vCPU / 2+ ГБ RAM.
2. Секреты: ``cd deploy && node gen-keys.js > .env`` (без node на сервере — docker-вариант
   в deploy/README.md); впиши в .env свои SITE_URL / API_EXTERNAL_URL / NGINX_PORT.
3. ``docker compose up -d`` — postgres, auth, postgrest, nginx; миграции и гранты
   применятся автоматически (контейнер migrate), при APPLY_SEED=true — и демо-данные.
4. Фронт и API раздаёт nginx из этого бандла — ничего дополнительно собирать не нужно.
5. Обновление до новой версии: backup.sh -> новый бандл -> ``docker compose up -d``
   (migrate дозакатает новые миграции). Бэкапы и откат — runbook в deploy/README.md.

Подробно: deploy/README.md (runbook), archive/README.md, ADR-0005.
"@ | Set-Content "$staging\RESTORE.md" -Encoding utf8

# --- 3. Бандл + SHA256 ---------------------------------------------------------
Step 'tar.gz + SHA256'
$dist = "$repo\archive\dist"
New-Item $dist -ItemType Directory -Force | Out-Null
$bundle = "$dist\casenest-$Version.tar.gz"
tar -czf $bundle -C "$repo\archive\_staging" $Version
if ($LASTEXITCODE -ne 0) { throw 'tar завершился с ошибкой' }
$hash = (Get-FileHash $bundle -Algorithm SHA256).Hash.ToLower()
$sizeMb = [math]::Round((Get-Item $bundle).Length / 1MB, 1)
"$hash  casenest-$Version.tar.gz" | Set-Content "$bundle.sha256" -Encoding ascii
Write-Output "Бандл: $bundle ($sizeMb МБ)"
Write-Output "SHA256: $hash"

# --- 4. Манифест archive/<версия>/ (слой 1, коммитится) -------------------------
Step "манифест archive/$Version"
$manifest = "$repo\archive\$Version"
New-Item $manifest -ItemType Directory -Force | Out-Null
"$hash  casenest-$Version.tar.gz ($sizeMb МБ; слой 2 — GitHub Release / локальная копия)" |
    Set-Content "$manifest\SHA256SUMS.txt" -Encoding utf8

# RELEASE_NOTES: тянем секцию [vX.Y.Z] из CHANGELOG.md, иначе — шаблон.
$notes = @()
$inSection = $false
foreach ($line in (Get-Content "$repo\CHANGELOG.md")) {
    if ($line -match '^## \[') {
        if ($inSection) { break }
        if ($line -match "^## \[$([regex]::Escape($Version))\]") { $inSection = $true }
    } elseif ($inSection) {
        $notes += $line
    }
}
if ($notes) {
    ("# Casenest $Version — заметки релиза`n" + ($notes -join "`n")) |
        Set-Content "$manifest\RELEASE_NOTES.md" -Encoding utf8
    Write-Output 'RELEASE_NOTES.md: секция взята из CHANGELOG.md'
} else {
    @"
# Casenest $Version — заметки релиза

- TODO: что нового
- TODO: известные проблемы
- TODO: минимальная версия схемы БД: миграция NNNNN
"@ | Set-Content "$manifest\RELEASE_NOTES.md" -Encoding utf8
    Write-Output "ВНИМАНИЕ: в CHANGELOG.md нет секции [$Version] — RELEASE_NOTES создан по шаблону, заполни вручную."
}

# provenance: точное происхождение бандла.
$prevEnc = [Console]::OutputEncoding
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8   # flutter --version пишет в UTF-8
$flutterVer = ((& flutter --version) | Select-Object -First 3) -join "`n"
[Console]::OutputEncoding = $prevEnc
$imageLines = @()
$compose = "$staging\deploy\docker-compose.yml"
if (Test-Path $compose) {
    $imageLines = Select-String -Path $compose -Pattern '^\s*image:\s*(\S+)' |
        ForEach-Object { $_.Matches[0].Groups[1].Value }
    $unpinned = $imageLines | Where-Object { $_ -notmatch ':' -or $_ -match ':latest$' }
    if ($unpinned) { Write-Output "ВНИМАНИЕ: непиннованные образы в compose: $($unpinned -join ', ')" }
}
@"
# Provenance — Casenest $Version

- Дата сборки: $(Get-Date -Format 'yyyy-MM-dd HH:mm K')
- Git commit: $commit $(if ($dirty) { '(дерево было НЕ чистым на момент сборки)' } else { '(чистое дерево)' })
- Flutter / Dart:
$flutterVer
- Supabase URL, вшитый во фронт: $SupabaseUrl$(if ($SupabaseUrl -eq 'auto') { ' (авто: адрес API = адрес страницы)' })
- Схема БД: последняя миграция $lastMigration
- Docker-образы (из deploy/docker-compose.yml):
$($imageLines -join "`n")
- Собрал: <впиши при коммите>
"@ | Set-Content "$manifest\provenance.md" -Encoding utf8

# --- Готово ---------------------------------------------------------------------
Step 'Готово. Дальнейшие шаги руками'
@"
1. Проверь манифест archive\$Version\ (впиши «Собрал» в provenance.md).
2. Закоммить archive\$Version\ и секцию CHANGELOG.md.
3. git tag $Version
4. git push origin main --tags
5. Приложи к GitHub Release тега ${Version}: archive\dist\casenest-${Version}.tar.gz (+ .sha256).
6. Заказчику передаётся бандл tar.gz, не репозиторий (ADR-0005, модель A).
"@ | Write-Output