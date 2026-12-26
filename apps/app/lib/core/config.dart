/// Compile-time application and Firebase configuration for Saldo.
library;

/// Reads compile-time `--dart-define` / `--dart-define-from-file` values.
abstract final class AppConfig {
  /// Application semantic version matching `pubspec.yaml`.
  static const String appVersion = '1.0.1';

  /// Application build number matching `pubspec.yaml`.
  static const int appBuildNumber = 2;

  /// Default Firebase project identifier for Saldo v3.
  static const String firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'saldo-32bad',
  );

  /// Firebase Web API key (supplied via `--dart-define-from-file=.env.json`).
  static const String firebaseWebApiKey =
      String.fromEnvironment('FIREBASE_WEB_API_KEY');

  /// Firebase App ID for the current target platform.
  static const String firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');

  /// Firebase Messaging Sender ID (project number).
  static const String firebaseMessagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '585555447997',
  );

  /// Google OAuth Web client ID used for Google Sign-In.
  static const String googleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Returns `true` when project ID, Web API key, and App ID are all provided.
  static bool get isFirebaseConfigured =>
      firebaseProjectId.isNotEmpty &&
      firebaseWebApiKey.isNotEmpty &&
      firebaseAppId.isNotEmpty;

  /// Canonical OAuth redirect URI for web and mobile platforms.
  static String authRedirectUri({required bool isWeb}) => isWeb
      ? 'https://saldo-finance-iota.vercel.app/app/'
      : 'saldo://auth-callback';
}
