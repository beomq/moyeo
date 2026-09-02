import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('TripRepository invite issuance boundary', () {
    test(
      'uses the token-only issuance RPC without client-selected creator data',
      () async {
        // Given
        final fixture = _fixture();
        addTearDown(fixture.dispose);

        // When
        final result = await fixture.repository.createTripInvite(
          tripId: 'trip-1',
          role: 'viewer',
        );

        // Then
        final token = _successValue(result);
        expect(token, hasLength(22));
        expect(fixture.transport.requests, hasLength(1));
        final request = fixture.transport.requests.single;
        expect(request.method, 'POST');
        expect(request.endpoint, 'create_trip_invite');
        expect(jsonDecode(request.body), {
          'p_trip_id': 'trip-1',
          'p_role': 'viewer',
        });
        expect(request.body, isNot(contains('created_by')));
        expect(request.body, isNot(contains('token')));
        expect(request.body, isNot(contains('email')));
      },
    );

    test(
      'fails closed when the issuance RPC response is not a token scalar',
      () async {
        // Given
        final fixture = _fixture(
          responses: const {
            'create_trip_invite': _StubResponse({'token': 'unexpected'}),
          },
        );
        addTearDown(fixture.dispose);

        // When
        final result = await fixture.repository.createTripInvite(
          tripId: 'trip-1',
          role: 'editor',
        );

        // Then
        _expectFailure(result);
        expect(fixture.transport.requests.map((request) => request.endpoint), [
          'create_trip_invite',
        ]);
      },
    );

    test(
      'rejects a missing session before issuing any invite request',
      () async {
        // Given
        final fixture = _fixture(currentUserId: null);
        addTearDown(fixture.dispose);

        // When
        final result = await fixture.repository.createTripInvite(
          tripId: 'trip-1',
          role: 'viewer',
        );

        // Then
        _expectFailure(result);
        expect(fixture.transport.requests, isEmpty);
      },
    );
  });
}

T _successValue<T>(Result<T, Exception> result) {
  late final T value;
  result.when(
    success: (data) => value = data,
    failure: (error) => fail('expected success: $error'),
  );
  return value;
}

void _expectFailure<T>(Result<T, Exception> result) {
  result.when(success: (_) => fail('expected failure'), failure: (_) {});
}

_Fixture _fixture({
  String? currentUserId = 'member-1',
  Map<String, _StubResponse> responses = const {},
}) {
  final transport = _RecordingHttpClient(responses: responses);
  final client = SupabaseClient(
    'http://test.invalid',
    'test-key',
    accessToken: () async => 'test-token',
    httpClient: transport,
  );
  return _Fixture(
    client,
    transport,
    TripRepository(client: client, currentUserIdReader: () => currentUserId),
  );
}

class _Fixture {
  const _Fixture(this.client, this.transport, this.repository);

  final SupabaseClient client;
  final _RecordingHttpClient transport;
  final TripRepository repository;

  void dispose() => client.dispose();
}

class _RecordedRequest {
  const _RecordedRequest(this.method, this.url, this.body);

  final String method;
  final Uri url;
  final String body;

  String get endpoint => url.pathSegments.last;
}

class _StubResponse {
  const _StubResponse(this.body);

  final Object body;
}

class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({this.responses = const {}});

  final requests = <_RecordedRequest>[];
  final Map<String, _StubResponse> responses;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await utf8.decoder.bind(request.finalize()).join();
    final recorded = _RecordedRequest(request.method, request.url, body);
    requests.add(recorded);
    final response =
        responses[recorded.endpoint] ??
        _StubResponse(String.fromCharCodes(List<int>.filled(22, 65)));
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(response.body))),
      200,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  }
}
