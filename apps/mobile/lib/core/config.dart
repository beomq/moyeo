import 'package:flutter_dotenv/flutter_dotenv.dart';

class Config {
  // flutter_dotenv 패키지를 사용해 .env 파일의 값을 런타임에 로드합니다.
  
  static String get supabaseUrl => dotenv.env['NEXT_PUBLIC_SUPABASE_URL'] ?? '';
  
  static String get supabaseAnonKey => dotenv.env['NEXT_PUBLIC_SUPABASE_ANON_KEY'] ?? '';
  
  static String get kakaoNativeAppKey => dotenv.env['KAKAO_NATIVE_APP_KEY'] ?? '';

  // 환경 변수 검증 함수
  static void validate() {
    if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) {
      throw Exception(
        '환경 변수(NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY)가 로드되지 않았습니다.\n'
        'pubspec.yaml에 .env 에셋 등록 여부 및 루트 디렉토리의 .env 파일 내용을 확인해 주세요.'
      );
    }
  }
}
