import 'package:moyeo/core/util/storage_url.dart';

/// 아바타 URL을 처리하는 공용 헬퍼 함수
///
/// [avatarUrl]이 null이거나 비어있으면 빈 문자열을 반환합니다(글자 아바타 폴백).
/// 우리 저장소의 사진은 경로로, 외부 http URL(구글 등)은 그대로 반환합니다.
String getAvatarUrl(String? avatarUrl) {
  return pictureRef(avatarUrl);
}
