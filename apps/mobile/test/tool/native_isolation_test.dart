import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../tool/native_isolation.dart';

void main() {
  test('native HTTP reaches a loopback capture proxy without isolation', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final captured = <Uri>[];
    server.listen((request) async {
      captured.add(request.uri);
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
    });

    // The proxy is an owned listener, not a forwarder. No hostname is resolved.
    final target = Uri.http('foreign.invalid', '/probe');
    await HttpOverrides.runZoned(() async {
      final response = await http.get(target);
      expect(response.statusCode, HttpStatus.forbidden);
      expect(captured, [target]);
    }, findProxyFromEnvironment: (_, _) => 'PROXY 127.0.0.1:${server.port}');
  });

  test('only the owned origin receives direct and redirected requests', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final local = Uri.http('127.0.0.1:${server.port}', '/');
    final foreign = Uri.http('foreign.invalid', '/never');
    final received = <String>[];
    server.listen((request) async {
      final path = request.uri.path;
      received.add(path);
      if (path == '/away' || path == '/relative') {
        await request.response.redirect(path == '/away' ? foreign : Uri(path: '/ok'));
      } else {
        request.response.write('from owned listener');
        await request.response.close();
      }
    });

    // Independent fail-safe: even if the policy regresses, the native client
    // can only dial this listener. A fail-safe trip is NOT a policy success.
    final unexpectedDials = <String>[];
    final sockets = _RealSockets();
    await IOOverrides.runZoned(() async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = http.Client();
        addTearDown(client.close);
        final blocked = throwsA(isA<http.ClientException>().having(
          (error) => error.message, 'message', 'Local preview blocked non-backend HTTP',
        ));
        await Future.wait([
          expectLater(http.get(foreign), blocked),
          expectLater(client.get(local.resolve('/away')), blocked),
          expectLater(client.get(local.replace(userInfo: 'stale')), blocked),
          expectLater(client.get(local.replace(port: 1)), blocked),
          expectLater(client.get(local.replace(scheme: 'https')), blocked),
        ]);
        final response = await client.get(local.resolve('/relative'));
        expect(response.statusCode, HttpStatus.ok);
        expect(response.body, 'from owned listener');
      }, NativePreviewHttp(port: server.port));
    }, socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) {
      if (host != '127.0.0.1' || port != server.port) {
        unexpectedDials.add('$host:$port');
        throw StateError('Unexpected dial');
      }
      return sockets.socketStartConnect(
        InternetAddress.loopbackIPv4, port,
        sourceAddress: sourceAddress, sourcePort: sourcePort,
      );
    });
    expect(unexpectedDials, isEmpty);
    expect(received, ['/away', '/relative', '/ok']);
  });
}

final class _RealSockets extends IOOverrides {}
