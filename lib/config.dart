/// Server settings are passed at build time:
/// flutter build apk --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const webAppUrl = 'https://pras2407ai.github.io/family-planner/';
  static const androidDownloadUrl =
      'https://github.com/pras2407ai/family-planner/releases/latest';
  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;
}
