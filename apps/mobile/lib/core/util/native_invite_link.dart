import 'package:moyeo/core/config.dart';

final class NativeInviteLink {
  const NativeInviteLink({required this.token});

  final String token;
}

final _inviteTokenPattern = RegExp(r'^[A-Za-z0-9_-]{22}$');

/// Parses only invite links owned by this app.
///
/// The HTTPS host is injected so link handling can be tested without widening
/// the production allowlist. Custom-scheme links remain supported for existing
/// shared links and the OAuth callback uses a separate host.
final class InviteLinkParser {
  const InviteLinkParser({required this.httpsHost});

  final String httpsHost;

  NativeInviteLink? parse(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasFragment) return null;

    if (uri.scheme == Config.nativeScheme) {
      return _parseNative(uri);
    }
    if (uri.scheme != 'https' || uri.host != httpsHost || uri.hasPort) {
      return null;
    }
    return _parseHttps(uri);
  }

  NativeInviteLink? parseInput(String input) {
    final trimmed = input.trim();
    if (_inviteTokenPattern.hasMatch(trimmed)) {
      return NativeInviteLink(token: trimmed);
    }
    final uri = Uri.tryParse(trimmed);
    return uri == null ? null : parse(uri);
  }

  NativeInviteLink? _parseNative(Uri uri) {
    if (uri.host != 'trips' ||
        uri.hasQuery ||
        uri.pathSegments.length != 2 ||
        uri.pathSegments.first != 'invite') {
      return null;
    }
    return _token(uri.pathSegments.last);
  }

  NativeInviteLink? _parseHttps(Uri uri) {
    if (uri.path == '/invite/') {
      final values = uri.queryParametersAll;
      if (values.length != 1 ||
          values['token']?.length != 1 ||
          values['token']!.single.isEmpty) {
        return null;
      }
      return _token(values['token']!.single);
    }

    // Retain the previously published web path on the same exact host.
    if (uri.hasQuery ||
        uri.pathSegments.length != 3 ||
        uri.pathSegments[0] != 'trips' ||
        uri.pathSegments[1] != 'invite') {
      return null;
    }
    return _token(uri.pathSegments.last);
  }

  NativeInviteLink? _token(String value) {
    return _inviteTokenPattern.hasMatch(value)
        ? NativeInviteLink(token: value)
        : null;
  }
}

const inviteLinkParser = InviteLinkParser(httpsHost: Config.inviteHttpsHost);

NativeInviteLink? parseInviteLink(Uri uri) => inviteLinkParser.parse(uri);

NativeInviteLink? parseInviteInput(String input) =>
    inviteLinkParser.parseInput(input);

/// Backwards-compatible native-only entry point.
NativeInviteLink? parseNativeInviteLink(Uri uri) {
  if (uri.scheme != Config.nativeScheme) return null;
  return inviteLinkParser.parse(uri);
}
