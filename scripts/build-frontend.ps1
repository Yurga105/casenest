# Сборка фронтенда: генерация платформенных файлов, зависимости,
# статический анализ и release-сборка web.
# Запуск: pwsh -File scripts\build-frontend.ps1

$ErrorActionPreference = 'Continue'
$env:Path += ";$env:USERPROFILE\dev\flutter\bin"
Set-Location "$env:USERPROFILE\casenest\frontend"

Write-Output '=== flutter pub get ==='
flutter pub get
Write-Output "pub get exit: $LASTEXITCODE"

Write-Output '=== flutter analyze ==='
flutter analyze
Write-Output "analyze exit: $LASTEXITCODE"

Write-Output '=== flutter build web ==='
flutter build web --release
Write-Output "build web exit: $LASTEXITCODE"

Write-Output '=== BUILD SCRIPT DONE ==='
