import 'dart:io';

/// Confines default native Dart HTTP clients created in the preview's zone.
final class NativePreviewHttp extends HttpOverrides {
  NativePreviewHttp({this.port = 56321});

  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..findProxy = (uri) {
        // Dart checks this on each resolved redirect, before connection reuse
        // or DNS. Never consult a system proxy, even for the allowed backend.
        if (uri.scheme != 'http' || uri.authority != '127.0.0.1:$port') {
          throw const HttpException('Local preview blocked non-backend HTTP');
        }
        return 'DIRECT';
      };
  }
}
