final class NativeInviteLink {
  const NativeInviteLink({required this.token});

  final String token;
}

final _nativeInviteTokenPattern = RegExp(r'^[A-Za-z0-9_-]{22}$');

NativeInviteLink? parseNativeInviteLink(Uri uri) {
  if (uri.scheme != 'com.beomseok.moyeo' ||
      uri.host != 'trips' ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.length != 2 ||
      uri.pathSegments.first != 'invite') {
    return null;
  }
  final token = uri.pathSegments.last;
  return _nativeInviteTokenPattern.hasMatch(token)
      ? NativeInviteLink(token: token)
      : null;
}
