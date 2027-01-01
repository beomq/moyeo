import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('TripRepository image path boundary', () {
    test('keeps an empty trip cover out of the storage bucket root', () async {
      final fixture = _fixture(
        responses: {
          'trip_members': const _StubResponse([
            {'trip_id': 'trip-1'},
          ]),
          'trips': const _StubResponse([
            {
              'id': 'trip-1',
              'title': 'trip',
              'start_date': '2026-07-16',
              'end_date': '2026-07-17',
              'description': '{"coverImageUrl":""}',
              'base_currency': 'KRW',
            },
          ]),
        },
      );
      addTearDown(fixture.dispose);

      final trips = _successValue(await fixture.repository.listTrips());
      final description = jsonDecode(trips.single.description);

      expect(description['coverImageUrl'], '');
      expect(
        trips.single.description,
        isNot(contains('/storage/v1/object/public/trip-assets/')),
      );
    });
  });

  group('TripRepository member display boundary', () {
    test(
      'loads accepted members from the display RPC without an email fallback',
      () async {
        // Given
        final fixture = _fixture();
        addTearDown(fixture.dispose);

        // When
        final members = _successValue(
          await fixture.repository.listAcceptedTripMembers('trip-1'),
        );

        // Then
        expect(members.map((member) => member.name), ['안전한 멤버', '여행 멤버']);
        expect(
          _selectFor(fixture.transport, 'trip_members'),
          'user_id,role,status',
        );
        expect(
          _selectFor(fixture.transport, 'trip_members'),
          isNot(contains('profiles')),
        );
        expect(
          _selectFor(fixture.transport, 'trip_members'),
          isNot(contains('email')),
        );
        expect(
          jsonDecode(
            _requestFor(fixture.transport, 'list_trip_member_displays').body,
          ),
          {'p_trip_id': 'trip-1'},
        );
      },
    );

    test(
      'hydrates workspace members from the display RPC instead of a profile join',
      () async {
        // Given
        final fixture = _fixture();
        addTearDown(fixture.dispose);

        // When
        final workspace = _successValue(
          await fixture.repository.getTripWorkspace(
            'trip-1',
            includePhotos: false,
          ),
        );

        // Then
        expect(workspace.members.map((member) => member.name), [
          '안전한 멤버',
          '여행 멤버',
        ]);
        expect(
          _selectFor(fixture.transport, 'trip_members'),
          'user_id,role,status',
        );
        expect(
          fixture.transport.requests.where(
            (request) => request.table == 'list_trip_member_displays',
          ),
          hasLength(1),
        );
      },
    );

    test('resolves place ratings through the place trip display RPC', () async {
      // Given
      final fixture = _fixture(
        responses: {
          'places': const _StubResponse({'id': 'place-1', 'trip_id': 'trip-1'}),
          'place_ratings': const _StubResponse([
            {'user_id': 'member-1', 'rating': 4},
            {'user_id': 'foreign-member', 'rating': 1},
          ]),
          'list_trip_member_displays': const _StubResponse([
            {
              'id': 'member-1',
              'name': '평점 동행자',
              'avatar_url': 'avatars/member-1.webp',
            },
          ]),
        },
      );
      addTearDown(fixture.dispose);

      // When
      final ratings = _successValue(
        await fixture.repository.getPlaceRatings('place-1'),
      );

      // Then
      expect(ratings, [
        isA<PlaceRating>()
            .having((rating) => rating.userId, 'user id', 'member-1')
            .having((rating) => rating.name, 'name', '평점 동행자')
            .having(
              (rating) => rating.avatarUrl,
              'avatar',
              'avatars/member-1.webp',
            ),
        isA<PlaceRating>()
            .having((rating) => rating.userId, 'user id', 'foreign-member')
            .having((rating) => rating.name, 'missing display name', '')
            .having((rating) => rating.avatarUrl, 'missing display avatar', ''),
      ]);
      expect(fixture.transport.requests.map((request) => request.table), [
        'places',
        'place_ratings',
        'list_trip_member_displays',
      ]);
      expect(_selectFor(fixture.transport, 'places'), 'trip_id');
      expect(_selectFor(fixture.transport, 'place_ratings'), 'user_id,rating');
      expect(
        jsonDecode(
          _requestFor(fixture.transport, 'list_trip_member_displays').body,
        ),
        {'p_trip_id': 'trip-1'},
      );
      expect(
        fixture.transport.requests
            .map((request) => request.url.queryParameters['select'] ?? '')
            .join(','),
        isNot(contains('profiles')),
      );
      expect(
        fixture.transport.requests
            .map((request) => request.url.queryParameters['select'] ?? '')
            .join(','),
        isNot(contains('email')),
      );
    });

    test('changes a rating that was already given to the place', () async {
      final fixture = _fixture();
      addTearDown(fixture.dispose);

      _successValue(await fixture.repository.upsertPlaceRating('place-1', 5));

      // 한 사람은 한 장소에 평점 하나만 가진다. 이 열을 대지 않으면 서버가 두 번째 평점을 거절한다.
      final request = _requestFor(fixture.transport, 'place_ratings');
      expect(request.method, 'POST');
      expect(request.url.queryParameters['on_conflict'], 'place_id,user_id');
      expect(jsonDecode(request.body), {
        'place_id': 'place-1',
        'user_id': 'member-1',
        'rating': 5,
      });
    });

    test('fails when the RLS-protected place lookup has no row', () async {
      // Given
      final fixture = _fixture(responses: {'places': const _StubResponse([])});
      addTearDown(fixture.dispose);

      // When
      final result = await fixture.repository.getPlaceRatings('place-1');

      // Then
      _expectFailure(result);
      expect(fixture.transport.requests.map((request) => request.table), [
        'places',
      ]);
    });

    test('fails when the place lookup has no usable trip id', () async {
      // Given
      final fixture = _fixture(
        responses: {
          'places': const _StubResponse({'id': 'place-1', 'trip_id': null}),
        },
      );
      addTearDown(fixture.dispose);

      // When
      final result = await fixture.repository.getPlaceRatings('place-1');

      // Then
      _expectFailure(result);
      expect(fixture.transport.requests.map((request) => request.table), [
        'places',
      ]);
    });

    test('fails when the display RPC returns an error', () async {
      // Given
      final fixture = _fixture(
        responses: {
          'places': const _StubResponse({'id': 'place-1', 'trip_id': 'trip-1'}),
          'place_ratings': const _StubResponse([]),
          'list_trip_member_displays': const _StubResponse({
            'code': 'XX000',
            'details': null,
            'hint': null,
            'message': 'display RPC unavailable',
          }, statusCode: 500),
        },
      );
      addTearDown(fixture.dispose);

      // When
      final result = await fixture.repository.getPlaceRatings('place-1');

      // Then
      _expectFailure(result);
    });

    test('fails closed when the display RPC payload is malformed', () async {
      // Given
      final fixture = _fixture(
        responses: {
          'places': const _StubResponse({'id': 'place-1', 'trip_id': 'trip-1'}),
          'place_ratings': const _StubResponse([]),
          'list_trip_member_displays': const _StubResponse([
            {'id': 42, 'name': 'wrong type', 'avatar_url': null},
          ]),
        },
      );
      addTearDown(fixture.dispose);

      // When
      final result = await fixture.repository.getPlaceRatings('place-1');

      // Then
      _expectFailure(result);
    });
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

_Fixture _fixture({Map<String, _StubResponse> responses = const {}}) {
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
    TripRepository(client: client, currentUserIdReader: () => 'member-1'),
  );
}

_RecordedRequest _requestFor(_RecordingHttpClient transport, String table) =>
    transport.requests.singleWhere((request) => request.table == table);

String _selectFor(_RecordingHttpClient transport, String table) =>
    _requestFor(transport, table).url.queryParameters['select'] ?? '';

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

  String get table => url.pathSegments.last;
}

class _StubResponse {
  const _StubResponse(this.body, {this.statusCode = 200});

  final Object body;
  final int statusCode;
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
    final response = _responseFor(recorded);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }

  http.Response _responseFor(_RecordedRequest request) {
    final response = responses[request.table];
    return http.Response(
      jsonEncode(
        response?.body ??
            switch (request.table) {
              'trips' => {
                'id': 'trip-1',
                'title': 'trip',
                'start_date': '2026-07-16',
                'end_date': '2026-07-17',
                'description': '',
                'base_currency': 'KRW',
              },
              'trip_members' => [
                {
                  'user_id': 'member-1',
                  'role': 'owner',
                  'status': 'accepted',
                  'profiles': {
                    'name': '잘못된 직접 조인 이름',
                    'email': 'member-1@example.invalid',
                    'avatar_url': null,
                  },
                },
                {
                  'user_id': 'member-2',
                  'role': 'viewer',
                  'status': 'accepted',
                  'profiles': {
                    'name': null,
                    'email': 'member-2@example.invalid',
                    'avatar_url': null,
                  },
                },
              ],
              'list_trip_member_displays' => [
                {'id': 'member-1', 'name': '안전한 멤버', 'avatar_url': null},
                {'id': 'member-2', 'name': null, 'avatar_url': null},
              ],
              'place_ratings' => [
                {
                  'user_id': 'member-1',
                  'rating': 4,
                  'profiles': {
                    'name': 'member-1@example.invalid',
                    'avatar_url': 'avatars/member-1.webp',
                  },
                },
              ],
              _ => [],
            },
      ),
      response?.statusCode ?? 200,
      headers: const {'content-type': 'application/json'},
    );
  }
}
