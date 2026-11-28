// Reads public Supabase configuration only from compile-time Dart defines.
abstract final class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const key = String.fromEnvironment('SUPABASE_KEY');

  static void validate() {
    if (url.isEmpty || key.isEmpty) {
      throw StateError(
        'Supabase configuration is missing. Provide SUPABASE_URL and '
        'SUPABASE_KEY using --dart-define.',
      );
    }
  }
}
