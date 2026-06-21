import 'package:supabase_flutter/supabase_flutter.dart';

/// 아바타 URL을 처리하는 공용 헬퍼 함수
/// 
/// [avatarUrl]이 null이거나 비어있으면 빈 문자열을 반환합니다.
/// http로 시작하는 절대 경로의 경우 그대로 반환하고,
/// 상대 경로(예: `avatars/user_id/...`)의 경우 `trip-assets` 버킷의 Public URL을 반환합니다.
String getAvatarUrl(String? avatarUrl) {
  if (avatarUrl == null || avatarUrl.isEmpty) return "";
  
  // private 버킷인 'trip-assets'의 public URL 주소 형태인 경우,
  // 권한이 없어 HTTP 400 에러가 발생하므로 이를 방지하기 위해 빈 문자열을 반환하여 글자 아바타로 폴백되도록 합니다.
  if (avatarUrl.contains("object/public/trip-assets") || avatarUrl.startsWith("file://")) {
    return "";
  }
  
  if (avatarUrl.startsWith("http://") || avatarUrl.startsWith("https://")) {
    return avatarUrl;
  }
  
  // 상대 경로(http/https로 시작하지 않는 경우)는 private 버킷이므로 getPublicUrl로 직접 접근할 수 없습니다.
  // 무효한 URL을 반환하여 400 에러를 유발하는 대신 빈 문자열을 반환하고 UI 단에서 글자 아바타로 대체하도록 처리합니다.
  return "";
}
