import 'package:supabase_flutter/supabase_flutter.dart';

/// 다양한 형태의 이미지 입력을 `trip-assets` 버킷의 **만료 없는 public URL** 로 통일한다.
///
/// 입력 종류별 처리:
/// - 만료 signed URL / public URL (`/object/(sign|public)/trip-assets/{path}`)
///   → path 를 추출해 [getPublicUrl] 로 재생성 (만료 토큰 제거)
/// - 외부 http(s) URL (구글 places 등) → 그대로 통과
/// - `file://` 로컬 경로 → 그대로 통과
/// - 순수 스토리지 경로(`avatars/...`, `covers/...`) → [getPublicUrl]
///
/// 경로에 한글/공백이 포함될 수 있으므로 추출한 path 는 디코딩 후 전달한다.
/// 입력이 null/빈 문자열이면 빈 문자열을 반환한다(글자 아바타 등 폴백 용).
String toPublicStorageUrl(String? raw) {
  if (raw == null || raw.isEmpty) return '';

  final storage = Supabase.instance.client.storage.from('trip-assets');

  // /object/(sign|public)/trip-assets/{path}?token=... 에서 path 추출
  final match = RegExp(
    r'/object/(?:sign|public)/trip-assets/([^?]+)',
  ).firstMatch(raw);
  if (match != null) {
    return storage.getPublicUrl(Uri.decodeComponent(match.group(1)!));
  }

  // 외부 http URL(구글 places 등) 또는 로컬 파일은 그대로 사용
  if (raw.startsWith('http://') ||
      raw.startsWith('https://') ||
      raw.startsWith('file://')) {
    return raw;
  }

  // 순수 스토리지 경로
  return storage.getPublicUrl(raw);
}
