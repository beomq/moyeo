import 'dart:convert';

import 'package:moyeo/core/util/trip_pictures.dart';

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

/// What a widget is given for a stored picture: the path for one of ours, an
/// outside address (Google, a local file) unchanged, '' for none.
String pictureRef(String? raw) =>
    raw == null ? '' : tripPicturePath(raw) ?? raw;
