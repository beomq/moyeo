import 'package:moyeo/core/util/storage_url.dart';

/// 아바타 URL을 처리하는 공용 헬퍼 함수
///
/// [avatarUrl]이 null이거나 비어있으면 빈 문자열을 반환합니다(글자 아바타 폴백).
/// `trip-assets` 버킷이 public 으로 전환되었으므로,
/// 만료 signed URL / public URL / 스토리지 경로 모두 만료 없는 public URL 로 정규화하고,
/// 외부 http URL(구글 등)은 그대로 반환합니다.
String getAvatarUrl(String? avatarUrl) {
  return toPublicStorageUrl(avatarUrl);
}
