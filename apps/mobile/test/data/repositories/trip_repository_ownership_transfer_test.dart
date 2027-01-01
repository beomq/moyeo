import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'ownership handover uses only the authenticated atomic RPC contract',
    () async {
      const targetId = '22222222-2222-4222-8222-222222222222';
      final transport = _RecordingHttpClient(response: targetId);
      final client = SupabaseClient(
        'http://test.invalid',
        'test-key',
        accessToken: () async => 'test-token',
        httpClient: transport,
      );
      addTearDown(client.dispose);
      final repository = TripRepository(
        client: client,
        currentUserIdReader: () => '11111111-1111-4111-8111-111111111111',
      );

      final result = await repository.transferTripOwnership(
        tripId: '33333333-3333-4333-8333-333333333333',
        newOwnerId: targetId,
      );

      expect(_isSuccess(result), isTrue);
      expect(transport.requests, hasLength(1));
      final request = transport.requests.single;
      expect(request.method, 'POST');
      expect(request.url.pathSegments.last, 'transfer_trip_ownership');
      expect(jsonDecode(request.body), {
        'p_trip_id': '33333333-3333-4333-8333-333333333333',
        'p_new_owner_id': targetId,
      });
    },
  );

  test(
    'ownership handover fails closed on a mismatched RPC response',
    () async {
      final transport = _RecordingHttpClient(
        response: '44444444-4444-4444-8444-444444444444',
      );
      final client = SupabaseClient(
        'http://test.invalid',
        'test-key',
        accessToken: () async => 'test-token',
        httpClient: transport,
      );
      addTearDown(client.dispose);
      final repository = TripRepository(
        client: client,
        currentUserIdReader: () => '11111111-1111-4111-8111-111111111111',
      );

      final result = await repository.transferTripOwnership(
        tripId: '33333333-3333-4333-8333-333333333333',
        newOwnerId: '22222222-2222-4222-8222-222222222222',
      );

      expect(_isSuccess(result), isFalse);
    },
  );

  for (final lost in [true, false]) {
    test(
      '멤버 내보내기와 여행장 넘기기는 ${lost ? '답이 끊기면 결과를 모른다고' : '서버가 거절하면 실패라고'} 한다',
      () async {
        final client = SupabaseClient(
          'http://test.invalid',
          'test-key',
          accessToken: () async => 'test-token',
          httpClient: MockClient(
            (request) async =>
                lost
                    ? throw http.ClientException('끊김', request.url)
                    : http.Response(
                      '{"code": "42501", "message": "denied"}',
                      403,
                      request: request,
                    ),
          ),
        );
        addTearDown(client.dispose);
        final repository = TripRepository(
          client: client,
          currentUserIdReader: () => '11111111-1111-4111-8111-111111111111',
        );
        const trip = '33333333-3333-4333-8333-333333333333';
        const member = '22222222-2222-4222-8222-222222222222';
        for (final result in [
          await repository.removeMember(tripId: trip, userId: member),
          await repository.transferTripOwnership(
            tripId: trip,
            newOwnerId: member,
          ),
        ]) {
          final error = result.when<Exception?>(
            success: (_) => null,
            failure: (error) => error,
          );
          expect(error, isNotNull);
          expect(error == TripRemovalFailure.unknown, lost);
        }
      },
    );
  }
}

bool _isSuccess(Result<void, Exception> result) =>
    result.when(success: (_) => true, failure: (_) => false);

class _RecordedRequest {
  const _RecordedRequest(this.method, this.url, this.body);

  final String method;
  final Uri url;
  final String body;
}

class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({required this.response});

  final String response;
  final requests = <_RecordedRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await utf8.decoder.bind(request.finalize()).join();
    requests.add(_RecordedRequest(request.method, request.url, body));
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(response))),
      200,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  }
}
