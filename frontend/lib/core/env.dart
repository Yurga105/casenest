/// Конфигурация окружения. Значения передаются при сборке через --dart-define:
/// flutter build web --dart-define=SUPABASE_URL=https://... --dart-define=SUPABASE_ANON_KEY=...
/// По умолчанию — локальный стек Supabase (supabase start).
class Env {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'http://127.0.0.1:54321',
  );

  /// Стандартный dev anon-ключ локального стека Supabase.
  /// Для прод-окружения ОБЯЗАТЕЛЬНО переопределять через --dart-define.
  static const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0',
  );
}
