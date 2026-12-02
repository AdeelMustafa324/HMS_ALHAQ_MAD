// Reads public Supabase configuration only from compile-time Dart defines.
abstract final class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const isConfigured = url != '' && key != '';

  static void validate() {
    if (!isConfigured) {
      throw StateError(
        'Supabase configuration is missing. Provide SUPABASE_URL and '
        'SUPABASE_PUBLISHABLE_KEY using --dart-define.',
      );
    }
  }
}
