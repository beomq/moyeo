import 'package:moyeo/core/client_key.dart';

/// Compile-time, client-safe configuration for the native app.
///
/// Values are supplied with `--dart-define-from-file`; they are intentionally
/// not read from a packaged `.env` asset. This class contains no server-only
/// credentials, signing material, or provider private keys.
final class ClientConfig {
  const ClientConfig({
    required this.supabaseUrl,
    required this.supabasePublishableKey,
    required this.nativeScheme,
    this.kakaoNativeAppKey = '',
  });

  final String supabaseUrl;
  final String supabasePublishableKey;
  final String nativeScheme;
  final String kakaoNativeAppKey;

  /// Builds a config from compile-time defines. The raw values are safe to
  /// read before validation; bootstrap validates before touching any SDK.
  const ClientConfig.fromEnvironment()
    : supabaseUrl = const String.fromEnvironment('NEXT_PUBLIC_SUPABASE_URL'),
      supabasePublishableKey = const String.fromEnvironment(
        'NEXT_PUBLIC_SUPABASE_ANON_KEY',
      ),
      kakaoNativeAppKey = const String.fromEnvironment(
        'KAKAO_NATIVE_APP_KEY',
        defaultValue: '',
      ),
      nativeScheme = const String.fromEnvironment('MOYEO_NATIVE_SCHEME');

  /// Returns this config after validating all client-safe fields.
  ClientConfig validated() {
    _validateSupabaseUrl(supabaseUrl);
    _validatePublishableKey(supabasePublishableKey);
    if (nativeScheme != Config.nativeScheme) {
      throw const ConfigException(
        code: ConfigErrorCode.invalidNativeScheme,
        field: 'MOYEO_NATIVE_SCHEME',
      );
    }
    if (kakaoNativeAppKey.isNotEmpty) {
      _validateKakaoKey(kakaoNativeAppKey);
    }
    return this;
  }

  /// Validates the one owned local stack used by the simulator preview.
  ///
  /// The caller must pass the compile-time debug state explicitly so a
  /// release build cannot opt into cleartext transport. Production callers
  /// continue to use [validated], which accepts HTTPS only.
  ClientConfig validatedForLocalPreview({required bool isDebugBuild}) {
    if (!isDebugBuild || supabaseUrl != 'http://127.0.0.1:56321') {
      throw const ConfigException(
        code: ConfigErrorCode.invalidSupabaseUrl,
        field: 'NEXT_PUBLIC_SUPABASE_URL',
      );
    }
    _validatePublishableKey(supabasePublishableKey);
    if (nativeScheme != Config.nativeScheme) {
      throw const ConfigException(
        code: ConfigErrorCode.invalidNativeScheme,
        field: 'MOYEO_NATIVE_SCHEME',
      );
    }
    if (kakaoNativeAppKey.isNotEmpty) {
      _validateKakaoKey(kakaoNativeAppKey);
    }
    return this;
  }

  static void _validateSupabaseUrl(String value) {
    if (value.trim().isEmpty) {
      throw const ConfigException(
        code: ConfigErrorCode.missingSupabaseUrl,
        field: 'NEXT_PUBLIC_SUPABASE_URL',
      );
    }
    if (value != value.trim()) {
      throw const ConfigException(
        code: ConfigErrorCode.invalidSupabaseUrl,
        field: 'NEXT_PUBLIC_SUPABASE_URL',
      );
    }
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const ConfigException(
        code: ConfigErrorCode.invalidSupabaseUrl,
        field: 'NEXT_PUBLIC_SUPABASE_URL',
      );
    }
  }

  static void _validatePublishableKey(String value) {
    if (value.trim().isEmpty) {
      throw const ConfigException(
        code: ConfigErrorCode.missingSupabasePublishableKey,
        field: 'NEXT_PUBLIC_SUPABASE_ANON_KEY',
      );
    }
    if (value != value.trim() || _containsDeniedMaterial(value)) {
      throw const ConfigException(
        code: ConfigErrorCode.invalidSupabasePublishableKey,
        field: 'NEXT_PUBLIC_SUPABASE_ANON_KEY',
      );
    }

    // Supabase publishable keys are either the modern sb_publishable_ form or
    // the legacy JWT-shaped anon key. Do not accept arbitrary strings here:
    // a typo must stop startup before an SDK is initialized.
    final isModern = value.startsWith('sb_publishable_') && value.length > 15;
    final isLegacyJwt = isClientSafeLegacyPublishableKey(value);
    if (!isModern && !isLegacyJwt) {
      throw const ConfigException(
        code: ConfigErrorCode.invalidSupabasePublishableKey,
        field: 'NEXT_PUBLIC_SUPABASE_ANON_KEY',
      );
    }
  }

  static void _validateKakaoKey(String value) {
    if (value.trim().isEmpty ||
        value != value.trim() ||
        value == 'YOUR_KAKAO_NATIVE_APP_KEY' ||
        _containsDeniedMaterial(value) ||
        value.length < 8) {
      throw const ConfigException(
        code: ConfigErrorCode.invalidKakaoNativeAppKey,
        field: 'KAKAO_NATIVE_APP_KEY',
      );
    }
  }

  static bool _containsDeniedMaterial(String value) {
    final normalized = value.toLowerCase();
    return normalized.contains('service_role') ||
        normalized.contains('service-role') ||
        normalized.contains('private key') ||
        normalized.contains('private_key') ||
        normalized.contains('password') ||
        normalized.contains('secret') ||
        normalized.contains('-----begin');
  }
}

enum ConfigErrorCode {
  missingSupabaseUrl,
  invalidSupabaseUrl,
  missingSupabasePublishableKey,
  invalidSupabasePublishableKey,
  invalidKakaoNativeAppKey,
  invalidNativeScheme,
}

final class ConfigException implements Exception {
  const ConfigException({required this.code, required this.field});

  final ConfigErrorCode code;
  final String field;

  String get stableCode => switch (code) {
    ConfigErrorCode.missingSupabaseUrl => 'missing_supabase_url',
    ConfigErrorCode.invalidSupabaseUrl => 'invalid_supabase_url',
    ConfigErrorCode.missingSupabasePublishableKey =>
      'missing_supabase_publishable_key',
    ConfigErrorCode.invalidSupabasePublishableKey =>
      'invalid_supabase_publishable_key',
    ConfigErrorCode.invalidKakaoNativeAppKey => 'invalid_kakao_native_key',
    ConfigErrorCode.invalidNativeScheme => 'invalid_native_scheme',
  };

  @override
  String toString() => 'ConfigException($stableCode)';
}

/// Backwards-compatible accessors used by repositories/widgets. All values
/// still come from compile-time client-safe defines.
final class Config {
  static const nativeScheme = 'com.beomseok.moyeo';
  static const inviteHttpsHost = 'moyeo-invite.pages.dev';

  static ClientConfig get current => const ClientConfig.fromEnvironment();

  static String get supabaseUrl => current.supabaseUrl;

  static String get supabaseAnonKey => current.supabasePublishableKey;

  static String get kakaoNativeAppKey => current.kakaoNativeAppKey;

  static String get loginCallbackDeepLink => '$nativeScheme://login-callback';

  static String googlePlacesPhotoUrl(String photoName) {
    return googlePlacesPhotoUrlFromEncodedName(Uri.encodeComponent(photoName));
  }

  static String googlePlacesPhotoUrlFromEncodedName(String encodedPhotoName) {
    return '$supabaseUrl/functions/v1/google-places?action=photo&name=$encodedPhotoName';
  }

  static String googlePlacesPhotoProxyPath(
    String photoName, {
    int? maxWidthPx,
  }) {
    final encodedName = Uri.encodeComponent(photoName);
    final widthQuery = maxWidthPx == null ? '' : '&maxWidthPx=$maxWidthPx';
    return '/api/places/photo?name=$encodedName$widthQuery';
  }

  /// Canonical share URL for the deployed and verified invite origin.
  static String tripInviteDeepLink(String token) {
    return tripInviteHttpsLink(token);
  }

  static String tripInviteHttpsLink(String token) {
    return Uri.https(inviteHttpsHost, '/invite/', {'token': token}).toString();
  }

  /// Throws a typed error without exposing a config value in logs or UI.
  static void validate() {
    current.validated();
  }
}
