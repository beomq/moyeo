import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

final _tripObject = RegExp(
  r'^(?:https?://[^/]+)?(?:/storage/v1)?/object/(?:sign|public|authenticated)/trip-assets/(trips/[^?#]+)',
);

/// Never treat an old capability URL as a public asset or cache its token.
String? tripObjectPath(String raw) {
  final value = raw.trim();
  if (value.startsWith('trips/')) return value.split(RegExp(r'[?#]')).first;
  final match = _tripObject.firstMatch(value);
  if (match == null) return null;
  try {
    final path = Uri.decodeComponent(match[1]!);
    return path.contains(RegExp(r'[?#]')) ? '' : path;
  } on FormatException {
    // A malformed storage path must not fall through to the public image cache.
    return '';
  }
}

bool validTripCover(String tripId, String path) {
  final parts = path.split('/');
  return parts.length >= 3 &&
      parts.first == 'trips' &&
      parts[1] == tripId &&
      !parts.any(
        (s) =>
            s.isEmpty ||
            s == '.' ||
            s == '..' ||
            s.contains(RegExp(r'[\\%?#]')),
      ) &&
      ((parts.length == 3 &&
              RegExp(r'^cover_[0-9]+\.jpg$').hasMatch(parts.last)) ||
          (parts.length >= 4 && parts[2] == 'covers'));
}

String cacheableTripDescription(String description) {
  final text = description.trim();
  if (!text.startsWith('{')) return description;
  try {
    final data = jsonDecode(text);
    if (data is! Map || data['coverImageUrl'] is! String) return description;
    final raw = data['coverImageUrl'] as String;
    final path = tripObjectPath(raw);
    if (path == null || raw == path) return text;
    data['coverImageUrl'] = path;
    return jsonEncode(data);
  } on FormatException {
    return description;
  }
}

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
  if (_tripObject.hasMatch(raw) && raw.contains('/object/sign/')) return raw;

  // /object/(sign|public)/trip-assets/{path}?token=... 에서 path 추출
  final match = RegExp(
    r'/object/(?:sign|public)/trip-assets/([^?]+)',
  ).firstMatch(raw);
  if (match != null) {
    return Supabase.instance.client.storage
        .from('trip-assets')
        .getPublicUrl(Uri.decodeComponent(match.group(1)!));
  }

  // 외부 http URL(구글 places 등) 또는 로컬 파일은 그대로 사용
  if (raw.startsWith('http://') ||
      raw.startsWith('https://') ||
      raw.startsWith('file://')) {
    return raw;
  }

  // 순수 스토리지 경로
  return Supabase.instance.client.storage.from('trip-assets').getPublicUrl(raw);
}
