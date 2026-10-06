# Устанавливает последний stable Flutter SDK для Windows без прав администратора.
# Скачивает релиз с официального хранилища, распаковывает в %USERPROFILE%\dev\flutter
# и добавляет bin в PATH пользователя.
#
# Запуск: pwsh -File scripts\install-flutter.ps1

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$log = "$env:TEMP\flutter-install.log"
"Fetching Flutter releases manifest..." | Out-File $log -Encoding utf8

$rel = Invoke-RestMethod "https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json"
$stable = $rel.current_release.stable
$r = $rel.releases | Where-Object { $_.hash -eq $stable } | Select-Object -First 1
$url = "https://storage.googleapis.com/flutter_infra_release/releases/$($r.archive)"

"Downloading $url" | Out-File $log -Append -Encoding utf8
$zip = "$env:TEMP\flutter-sdk.zip"
Invoke-WebRequest -Uri $url -OutFile $zip

"Extracting..." | Out-File $log -Append -Encoding utf8
$dest = "$env:USERPROFILE\dev"
if (Test-Path "$dest\flutter") { Remove-Item -Recurse -Force "$dest\flutter" }
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Expand-Archive $zip -DestinationPath $dest -Force

$flutterBin = "$dest\flutter\bin"
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$flutterBin*") {
    [Environment]::SetEnvironmentVariable("Path", "$userPath;$flutterBin", "User")
}

"DONE. Flutter: $flutterBin" | Out-File $log -Append -Encoding utf8
Write-Host "Готово. Flutter установлен в $flutterBin (PATH пользователя обновлён). Перезапустите терминал."
