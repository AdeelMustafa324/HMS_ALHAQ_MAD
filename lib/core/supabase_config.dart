// Reads public Supabase configuration only from compile-time Dart defines.
abstract final class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const schemaVersion = String.fromEnvironment('HMS_SCHEMA_VERSION');
  static const practice =
      bool.fromEnvironment('HMS_PRACTICE') &&
      (url == 'http://127.0.0.1:5238' || url == 'http://127.0.0.1:5244');
  static const isConfigured =
      url != '' && key != '' && schemaVersion == 'staff_v2';

  static void validate() {
    if (!isConfigured) {
      throw StateError(
        'Supabase configuration is missing. Provide SUPABASE_URL and '
        'SUPABASE_PUBLISHABLE_KEY using --dart-define.',
      );
    }
  }
}
