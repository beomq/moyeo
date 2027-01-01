import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// 받은 줄과 파일을 간직하는 서버. [cut]에 적은 표는 첫 줄을 저장한 뒤 답을 끊는다.
class LostAnswerServer {
  LostAnswerServer({Iterable<String> cut = const []}) : _cut = {...cut};

  final Set<String> _cut;
  final _tables = <String, List<Map<String, dynamic>>>{};
  final files = <String>[];

  List<Map<String, dynamic>> rows(String table) => _tables[table] ??= [];

  Future<SupabaseClient> signedIn(String userId) async {
    final client = SupabaseClient(
      'https://fixture.invalid',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(_answer),
    );
    await client.auth.recoverSession(
      jsonEncode({
        'access_token': 'fixture',
        'token_type': 'bearer',
        'user':
            User(
              id: userId,
              appMetadata: const {},
              userMetadata: const {},
              aud: 'authenticated',
              createdAt: '2026-01-01T00:00:00Z',
            ).toJson(),
      }),
    );
    return client;
  }

  Future<http.Response> _answer(http.Request request) async {
    http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    if (request.url.path.contains('/storage/')) {
      final path = request.url.path.split('/trip-assets/').last;
      if (files.contains(path)) {
        return json({
          'statusCode': '409',
          'error': 'Duplicate',
          'message': 'The resource already exists',
        }, 400);
      }
      files.add(path);
      return json({'Key': 'trip-assets/$path', 'Id': '1'});
    }
    final table = request.url.pathSegments.last;
    if (request.method == 'GET') {
      final filters = {...request.url.queryParameters}..remove('select');
      final found = rows(table).where(
        (row) => filters.entries.every((e) => e.value == 'eq.${row[e.key]}'),
      );
      return found.length == 1
          ? json(found.single)
          : json({'code': 'PGRST116', 'message': 'not one row'}, 406);
    }
    final row =
        jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>;
    row['id'] ??= const Uuid().v4();
    row['created_at'] = row['updated_at'] = '2026-06-04T00:00:00Z';
    if (rows(table).any((other) => other['id'] == row['id'])) {
      return json({'code': '23505', 'message': 'duplicate'}, 409);
    }
    rows(table).add(row);
    if (_cut.remove(table)) throw http.ClientException('lost answer');
    return json(row, 201);
  }
}
