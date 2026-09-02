/// Classifies a stored place cover value into how it must be displayed.
///
/// Google Places photos are served by an Edge Function that requires a
/// per-user signature, so a stored `places/.../photos/...` name is not a URL.
/// It must be exchanged for a short-lived signed URL before rendering.
class PlacePhotoReference {
  const PlacePhotoReference({
    this.displayUrl,
    this.photoName,
    this.storagePath,
  });

  static const empty = PlacePhotoReference();

  /// Already displayable (remote http(s) or local file) URL.
  final String? displayUrl;

  /// Google Places photo resource name requiring a signed URL exchange.
  final String? photoName;

  /// Private storage object path requiring storage URL resolution.
  final String? storagePath;

  bool get isEmpty =>
      displayUrl == null && photoName == null && storagePath == null;
}

final _googlePhotoNamePattern = RegExp(
  r'^places/[A-Za-z0-9_-]{1,256}/photos/[A-Za-z0-9_-]{1,512}$',
);

/// Returns the stored Google photo name when [value] is an old unsigned Edge
/// Function URL. Already signed URLs are deliberately ignored.
String? googlePhotoNameFromUnsignedUrl(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.queryParameters['action'] != 'photo' ||
      uri.queryParameters.containsKey('signature')) {
    return null;
  }
  final name = uri.queryParameters['name'];
  return name != null && _googlePhotoNamePattern.hasMatch(name) ? name : null;
}

/// Resolves how [coverImage] should be turned into a visible image.
PlacePhotoReference resolvePlacePhotoReference({required String? coverImage}) {
  final cover = coverImage?.trim() ?? '';
  if (cover.isEmpty) return PlacePhotoReference.empty;

  if (cover.startsWith('http://') ||
      cover.startsWith('https://') ||
      cover.startsWith('file://')) {
    return PlacePhotoReference(displayUrl: cover);
  }

  if (cover.startsWith('/api/places/photo')) {
    final name = Uri.tryParse(cover)?.queryParameters['name'];
    return name != null && _googlePhotoNamePattern.hasMatch(name)
        ? PlacePhotoReference(photoName: name)
        : PlacePhotoReference.empty;
  }

  if (_googlePhotoNamePattern.hasMatch(cover)) {
    return PlacePhotoReference(photoName: cover);
  }

  // Remaining values are storage object paths written by the upload pipeline.
  // An arbitrary label (for example a place title) is not a photo source.
  return cover.contains('/')
      ? PlacePhotoReference(storagePath: cover)
      : PlacePhotoReference.empty;
}
