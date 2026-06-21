import 'package:flutter_dotenv/flutter_dotenv.dart';

class Config {
  // flutter_dotenv 패키지를 사용해 .env 파일의 값을 런타임에 로드합니다.

  static String get supabaseUrl => dotenv.env['NEXT_PUBLIC_SUPABASE_URL'] ?? '';

  static String get supabaseAnonKey =>
      dotenv.env['NEXT_PUBLIC_SUPABASE_ANON_KEY'] ?? '';

  static String get kakaoNativeAppKey =>
      dotenv.env['KAKAO_NATIVE_APP_KEY'] ?? '';

  static String get webBaseUrl =>
      dotenv.env['MOYEO_WEB_BASE_URL'] ??
      'https://trip-compass-moyeo.vercel.app';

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

  static String tripInviteDeepLink(String token) {
    return 'io.moyeo://trips/invite/$token';
  }

  static String tripInviteWebUrl(String token) {
    return '$webBaseUrl/trips/invite/$token';
  }

  // 환경 변수 검증 함수
  static void validate() {
    if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) {
      throw Exception(
        '환경 변수(NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY)가 로드되지 않았습니다.\n'
        'pubspec.yaml에 .env 에셋 등록 여부 및 루트 디렉토리의 .env 파일 내용을 확인해 주세요.',
      );
    }
  }
}
