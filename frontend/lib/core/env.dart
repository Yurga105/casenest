import 'package:flutter/foundation.dart' show kIsWeb;

/// Конфигурация окружения. Значения передаются при сборке через --dart-define:
///   flutter build web --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
///
/// Режимы SUPABASE_URL:
///  - не задан            → локальный dev-стек Supabase (supabase start, порт 54321);
///  - 'auto' (или пусто)  → адрес API НЕ вшивается, а выводится в рантайме из
///                          адреса страницы (Uri.base). Для self-hosted стенда,
///                          где nginx раздаёт и фронт, и прокси /auth/v1, /rest/v1
///                          одним хостом: сборка работает на любом IP/порту/сети
///                          без пересборки при переезде.
class Env {
  static const _configuredUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'http://127.0.0.1:54321',
  );

  /// Адрес Supabase API (scheme://host[:port]).
  static final String supabaseUrl = _resolveUrl();

  static String _resolveUrl() {
    if (_configuredUrl.isNotEmpty && _configuredUrl != 'auto') {
      return _configuredUrl;
    }
    if (!kIsWeb) return 'http://127.0.0.1:54321';
    final base = Uri.base; // адрес страницы: http://<хост>[:порт]/...
    final port = (base.port == 80 || base.port == 443) ? '' : ':${base.port}';
    return '${base.scheme}://${base.host}$port';
  }

  /// Стандартный dev anon-ключ локального стека Supabase.
  /// Для прод-окружения ОБЯЗАТЕЛЬНО переопределять через --dart-define.
  static const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0',
  );
}
