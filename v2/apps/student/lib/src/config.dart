/// Build-time settings. Pass real values with --dart-define (see v2/README.md).
/// The defaults point at a local `supabase start`.
class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'http://127.0.0.1:54321');
  static const supabaseKey = String.fromEnvironment(
    'SUPABASE_KEY',
    defaultValue: 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH', // the public key every local Supabase uses
  );

  /// Where Google sign-in returns to. Must be listed under Auth > URL Configuration in Supabase.
  static const authRedirect = 'com.mathspartner.mathspartner://login-callback';

  /// Push needs a Firebase project (google-services.json). Off until that exists.
  static const pushEnabled = bool.fromEnvironment('PUSH_ENABLED');
}
