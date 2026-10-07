# Запуск веб-версии Casenest (flutter run). Обычно вызывается в фоне:
#   pwsh -File scripts\run-bg.ps1 -Script "...\scripts\run-frontend.ps1" `
#        -Out "$env:TEMP\casenest-web.out.log"
# API-стек: docker Supabase на 127.0.0.1:54321 (см. frontend/lib/core/env.dart).
$repo = "$env:USERPROFILE\casenest"
Set-Location "$repo\frontend"
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 8080
