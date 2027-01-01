import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('ItineraryRepository HTTP contract', () {
    test('queries schedule context with memo and votes', () async {
      final fixture = _fixture([
        _jsonResponse([
          _scheduleJson(
            votes: [
              {
                'id': 'vote-1',
                'trip_id': 'trip-1',
                'schedule_id': 'schedule-1',
                'user_id': 'user-2',
                'vote': true,
                'created_at': '2026-09-12T01:00:00Z',
              },
            ],
          ),
        ]),
      ]);
      addTearDown(fixture.dispose);

      final schedules = _success(
        await fixture.repository.listSchedules('trip-1'),
      );

      expect(schedules.single.id, 'schedule-1');
      expect(schedules.single.memo, 'Keep this memo');
      expect(schedules.single.votes.single.userId, 'user-2');
      expect(schedules.single.localStartDate, '2026-11-01');
      final request = fixture.transport.requests.single;
      expect(request.url.path, '/rest/v1/schedules');
      expect(request.url.queryParameters['trip_id'], 'eq.trip-1');
      expect(
        request.url.queryParameters['select'],
        '*,votes:schedule_votes(id,trip_id,schedule_id,user_id,vote,created_at)',
      );
    });

    test(
      'updates an existing schedule UUID with a date-specific instant',
      () async {
        final fixture = _fixture([_jsonResponse(_scheduleJson())]);
        addTearDown(fixture.dispose);

        final schedule = _success(
          await fixture.repository.saveScheduleContext(
            scheduleId: 'schedule-1',
            tripId: 'trip-1',
            stopId: 'stop-1',
            localStartDate: '2026-07-15',
            localStartTime: '09:30:00',
            timezone: 'America/New_York',
            localEndDate: '2026-07-15',
            localEndTime: '10:30:00',
            endTimezone: 'America/New_York',
            status: 'confirmed',
          ),
        );

        expect(schedule.id, 'schedule-1');
        expect(schedule.memo, 'Keep this memo');
        final request = fixture.transport.requests.single;
        expect(request.url.path, '/rest/v1/rpc/upsert_schedule_context');
        expect(jsonDecode(request.body), {
          'p_schedule_id': 'schedule-1',
          'p_trip_id': 'trip-1',
          'p_stop_id': 'stop-1',
          'p_departure_stop_id': null,
          'p_arrival_stop_id': null,
          'p_local_start_date': '2026-07-15',
          'p_local_start_time': '09:30:00',
          'p_timezone': 'America/New_York',
          'p_start_at': '2026-07-15T13:30:00.000Z',
          'p_local_end_date': '2026-07-15',
          'p_local_end_time': '10:30:00',
          'p_end_timezone': 'America/New_York',
          'p_end_at': '2026-07-15T14:30:00.000Z',
          'p_status': 'confirmed',
        });
      },
    );

    test('sends an all-day date without manufacturing midnight', () async {
      final fixture = _fixture([_jsonResponse(_scheduleJson())]);
      addTearDown(fixture.dispose);

      _success(
        await fixture.repository.saveScheduleContext(
          scheduleId: 'schedule-1',
          tripId: 'trip-1',
          stopId: 'stop-1',
          localStartDate: '2026-10-03',
          localStartTime: null,
          timezone: 'Asia/Seoul',
          localEndDate: null,
          localEndTime: null,
          endTimezone: null,
          status: 'confirmed',
        ),
      );

      final body = jsonDecode(fixture.transport.requests.single.body) as Map;
      expect(body['p_local_start_date'], '2026-10-03');
      expect(body['p_local_start_time'], isNull);
      expect(body['p_start_at'], isNull);
    });

    test('rejects a nonexistent wall time before transport', () async {
      final fixture = _fixture([]);
      addTearDown(fixture.dispose);

      _expectFailure(
        await fixture.repository.saveScheduleContext(
          scheduleId: 'schedule-1',
          tripId: 'trip-1',
          stopId: 'stop-1',
          localStartDate: '2026-03-08',
          localStartTime: '02:30:00',
          timezone: 'America/New_York',
          localEndDate: null,
          localEndTime: null,
          endTimezone: null,
          status: 'confirmed',
        ),
      );

      expect(fixture.transport.requests, isEmpty);
    });

    test('saves one cross-stop movement without creating a schedule', () async {
      final fixture = _fixture([
        _jsonResponse(
          _scheduleJson(
            stopId: null,
            departureStopId: 'stop-1',
            arrivalStopId: 'stop-2',
          ),
        ),
      ]);
      addTearDown(fixture.dispose);

      _success(
        await fixture.repository.saveScheduleContext(
          scheduleId: 'schedule-1',
          tripId: 'trip-1',
          departureStopId: 'stop-1',
          arrivalStopId: 'stop-2',
          localStartDate: null,
          localStartTime: null,
          timezone: null,
          localEndDate: null,
          localEndTime: null,
          endTimezone: null,
          status: 'wishlist',
        ),
      );

      final body = jsonDecode(fixture.transport.requests.single.body) as Map;
      expect(body['p_schedule_id'], 'schedule-1');
      expect(body['p_stop_id'], isNull);
      expect(body['p_departure_stop_id'], 'stop-1');
      expect(body['p_arrival_stop_id'], 'stop-2');
      expect(body['p_start_at'], isNull);
      expect(body['p_end_at'], isNull);
      expect(fixture.transport.requests, hasLength(1));
    });

    test('rejects partial or same-stop movement before transport', () async {
      final fixture = _fixture([]);
      addTearDown(fixture.dispose);

      _expectFailure(
        await fixture.repository.saveScheduleContext(
          scheduleId: 'schedule-1',
          tripId: 'trip-1',
          departureStopId: 'stop-1',
          localStartDate: null,
          localStartTime: null,
          timezone: null,
          localEndDate: null,
          localEndTime: null,
          endTimezone: null,
          status: 'confirmed',
        ),
      );
      _expectFailure(
        await fixture.repository.saveScheduleContext(
          scheduleId: 'schedule-1',
          tripId: 'trip-1',
          departureStopId: 'stop-1',
          arrivalStopId: 'stop-1',
          localStartDate: null,
          localStartTime: null,
          timezone: null,
          localEndDate: null,
          localEndTime: null,
          endTimezone: null,
          status: 'confirmed',
        ),
      );
      expect(fixture.transport.requests, isEmpty);
    });

    test('creates an undated schedule in one complete atomic insert', () async {
      final fixture = _fixture([_jsonResponse(_scheduleJson())]);
      addTearDown(fixture.dispose);
      await _authenticate(fixture.client);

      final schedule = _success(
        await fixture.repository.createSchedule(
          scheduleId: 'schedule-1',
          tripId: 'trip-1',
          title: 'Museum',
          description: 'Keep this memo',
          sortOrder: 2,
          status: 'wishlist',
          placeId: 'place-1',
          stopId: 'stop-1',
          localStartDate: null,
          localStartTime: null,
          timezone: null,
          localEndDate: null,
          localEndTime: null,
          endTimezone: null,
        ),
      );

      expect(schedule.id, 'schedule-1');
      final request = fixture.transport.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/schedules');
      expect(jsonDecode(request.body), {
        'id': 'schedule-1',
        'trip_id': 'trip-1',
        'place_id': 'place-1',
        'title': 'Museum',
        'description': 'Keep this memo',
        'start_at': null,
        'end_at': null,
        'sort_order': 2,
        'created_by': 'user-1',
        'status': 'wishlist',
        'stop_id': 'stop-1',
        'departure_stop_id': null,
        'arrival_stop_id': null,
        'local_start_date': null,
        'local_start_time': null,
        'timezone': null,
        'local_end_date': null,
        'local_end_time': null,
        'end_timezone': null,
      });
    });

    test(
      'creates one timed movement without a second transfer write',
      () async {
        final fixture = _fixture([
          _jsonResponse(
            _scheduleJson(
              stopId: null,
              departureStopId: 'stop-1',
              arrivalStopId: 'stop-2',
            ),
          ),
        ]);
        addTearDown(fixture.dispose);
        await _authenticate(fixture.client);

        _success(
          await fixture.repository.createSchedule(
            scheduleId: 'schedule-1',
            tripId: 'trip-1',
            title: 'Museum',
            description: 'Keep this memo',
            sortOrder: 2,
            status: 'wishlist',
            placeId: 'place-1',
            departureStopId: 'stop-1',
            arrivalStopId: 'stop-2',
            localStartDate: '2026-11-01',
            localStartTime: '01:30:00',
            timezone: 'America/New_York',
            localEndDate: '2026-11-01',
            localEndTime: '01:30:00',
            endTimezone: 'America/Chicago',
          ),
        );

        expect(fixture.transport.requests, hasLength(1));
        final body = jsonDecode(fixture.transport.requests.single.body) as Map;
        expect(body['stop_id'], isNull);
        expect(body['departure_stop_id'], 'stop-1');
        expect(body['arrival_stop_id'], 'stop-2');
        expect(body['start_at'], '2026-11-01T05:30:00.000Z');
        expect(body['end_at'], '2026-11-01T06:30:00.000Z');
      },
    );

    test(
      'duplicate schedule retry accepts only an exact owned payload',
      () async {
        final fixture = _fixture([
          _duplicateResponse(),
          _jsonResponse(_scheduleJson()),
        ]);
        addTearDown(fixture.dispose);
        await _authenticate(fixture.client);

        final schedule = _success(
          await fixture.repository.createSchedule(
            scheduleId: 'schedule-1',
            tripId: 'trip-1',
            title: 'Museum',
            description: 'Keep this memo',
            sortOrder: 2,
            status: 'wishlist',
            placeId: 'place-1',
            stopId: 'stop-1',
            localStartDate: '2026-11-01',
            localStartTime: '01:30:00',
            timezone: 'America/New_York',
            localEndDate: '2026-11-01',
            localEndTime: '01:30:00',
            endTimezone: 'America/Chicago',
          ),
        );

        expect(schedule.id, 'schedule-1');
        expect(fixture.transport.requests, hasLength(2));
        expect(fixture.transport.requests.last.method, 'GET');
        expect(
          fixture.transport.requests.last.url.queryParameters['id'],
          'eq.schedule-1',
        );
      },
    );

    test('duplicate retry never overwrites a mismatched schedule', () async {
      final existing = _scheduleJson()..['created_by'] = 'another-user';
      final fixture = _fixture([_duplicateResponse(), _jsonResponse(existing)]);
      addTearDown(fixture.dispose);
      await _authenticate(fixture.client);

      _expectFailure(
        await fixture.repository.createSchedule(
          scheduleId: 'schedule-1',
          tripId: 'trip-1',
          title: 'Museum',
          description: 'Keep this memo',
          sortOrder: 2,
          status: 'wishlist',
          placeId: 'place-1',
          stopId: 'stop-1',
          localStartDate: '2026-11-01',
          localStartTime: '01:30:00',
          timezone: 'America/New_York',
          localEndDate: '2026-11-01',
          localEndTime: '01:30:00',
          endTimezone: 'America/Chicago',
        ),
      );

      expect(fixture.transport.requests, hasLength(2));
      expect(
        fixture.transport.requests.where(
          (request) => request.method == 'PATCH',
        ),
        isEmpty,
      );
    });

    test('creates a scoped provider place with real coordinates', () async {
      final fixture = _fixture([
        _jsonResponse({
          'id': 'place-1',
          'trip_id': 'trip-1',
          'name': 'Gyeongbokgung',
          'address': 'Seoul',
          'lat': 37.5796,
          'lng': 126.977,
          'category': 'landmark',
          'memo': '',
          'review': null,
          'created_by': 'user-1',
          'created_at': '2026-09-12T00:00:00Z',
          'updated_at': '2026-09-12T00:00:00Z',
          'destination_id': 'destination-1',
          'provider': 'google_places',
          'provider_place_id': 'google-place-1',
        }),
      ]);
      addTearDown(fixture.dispose);
      await _authenticate(fixture.client);

      final place = _success(
        await fixture.repository.createPlace(
          placeId: 'place-1',
          tripId: 'trip-1',
          name: 'Gyeongbokgung',
          address: 'Seoul',
          latitude: 37.5796,
          longitude: 126.977,
          category: 'landmark',
          memo: '',
          destinationId: 'destination-1',
          provider: 'google_places',
          providerPlaceId: 'google-place-1',
        ),
      );

      expect(place.destinationId, 'destination-1');
      expect(place.providerPlaceId, 'google-place-1');
      expect(jsonDecode(fixture.transport.requests.single.body), {
        'id': 'place-1',
        'trip_id': 'trip-1',
        'name': 'Gyeongbokgung',
        'address': 'Seoul',
        'lat': 37.5796,
        'lng': 126.977,
        'category': 'landmark',
        'memo': '',
        'created_by': 'user-1',
        'destination_id': 'destination-1',
        'provider': 'google_places',
        'provider_place_id': 'google-place-1',
      });
    });

    for (final sample in [
      (
        name: 'unassigned',
        destinationId: null,
        latitude: 37.5,
        longitude: 127.0,
      ),
      (
        name: 'explicit zero',
        destinationId: 'destination-1',
        latitude: 0.0,
        longitude: 0.0,
      ),
    ]) {
      test('preserves ${sample.name} provider place coordinates', () async {
        final fixture = _fixture([
          _jsonResponse({
            'id': 'place-1',
            'trip_id': 'trip-1',
            'name': 'Provided location',
            'address': '',
            'lat': sample.latitude,
            'lng': sample.longitude,
            'category': 'etc',
            'memo': '',
            'review': null,
            'created_by': 'user-1',
            'created_at': '2026-09-12T00:00:00Z',
            'updated_at': '2026-09-12T00:00:00Z',
            'destination_id': sample.destinationId,
            'provider': 'google_places',
            'provider_place_id': 'google-place-1',
          }),
        ]);
        addTearDown(fixture.dispose);
        await _authenticate(fixture.client);

        final place = _success(
          await fixture.repository.createPlace(
            placeId: 'place-1',
            tripId: 'trip-1',
            name: 'Provided location',
            address: '',
            latitude: sample.latitude,
            longitude: sample.longitude,
            category: 'etc',
            memo: '',
            destinationId: sample.destinationId,
            provider: 'google_places',
            providerPlaceId: 'google-place-1',
          ),
        );

        expect(place.destinationId, sample.destinationId);
        final request = jsonDecode(fixture.transport.requests.single.body);
        expect(request['destination_id'], sample.destinationId);
        expect(request['lat'], sample.latitude);
        expect(request['lng'], sample.longitude);
      });
    }

    test('duplicate place retry reads only the own place', () async {
      final fixture = _fixture([
        _duplicateResponse(),
        _jsonResponse({
          'code': 'PGRST116',
          'message': 'no rows',
          'details': null,
          'hint': null,
        }, statusCode: 406),
      ]);
      addTearDown(fixture.dispose);
      await _authenticate(fixture.client);

      _expectFailure(
        await fixture.repository.createPlace(
          placeId: 'place-1',
          tripId: 'trip-1',
          name: 'Gyeongbokgung',
          address: 'Seoul',
          latitude: 37.5796,
          longitude: 126.977,
          category: 'landmark',
          memo: '',
          destinationId: null,
          provider: 'google_places',
          providerPlaceId: 'google-place-1',
        ),
      );

      final read = fixture.transport.requests.last;
      expect(read.method, 'GET');
      expect(read.url.queryParameters, {
        'select': '*',
        'id': 'eq.place-1',
        'trip_id': 'eq.trip-1',
        'created_by': 'eq.user-1',
      });
    });

    test('rejects non-finite coordinates before place transport', () async {
      final fixture = _fixture([]);
      addTearDown(fixture.dispose);
      await _authenticate(fixture.client);

      _expectFailure(
        await fixture.repository.createPlace(
          placeId: 'place-1',
          tripId: 'trip-1',
          name: 'Unknown',
          address: '',
          latitude: double.nan,
          longitude: 0,
          category: 'etc',
          memo: '',
          destinationId: 'destination-1',
          provider: 'google_places',
          providerPlaceId: 'google-place-1',
        ),
      );
      expect(fixture.transport.requests, isEmpty);
    });

    test(
      'loads and saves the authenticated personal itinerary preference',
      () async {
        final fixture = _fixture([
          _jsonResponse(null),
          _jsonResponse({
            'trip_id': 'trip-1',
            'user_id': 'user-1',
            'start_date': '2026-10-03',
            'end_date': '2026-10-05',
            'updated_at': 'now',
          }),
        ]);
        addTearDown(fixture.dispose);

        final initial = _success(
          await fixture.repository.getMyPersonalItinerary('trip-1'),
        );
        final saved = _success(
          await fixture.repository.setMyPersonalItinerary(
            tripId: 'trip-1',
            startDate: '2026-10-03',
            endDate: '2026-10-05',
          ),
        );

        expect(initial, isNull);
        expect(saved.userId, 'user-1');
        expect(
          fixture.transport.requests.first.url.path,
          '/rest/v1/personal_itinerary_preferences',
        );
        expect(jsonDecode(fixture.transport.requests.last.body), {
          'p_trip_id': 'trip-1',
          'p_start_date': '2026-10-03',
          'p_end_date': '2026-10-05',
        });
      },
    );

    test(
      'lists and sets stop attendance without accepting a user id',
      () async {
        final fixture = _fixture([
          _jsonResponse([_stopAttendanceJson()]),
          _jsonResponse(_stopAttendanceJson(status: 'attending')),
        ]);
        addTearDown(fixture.dispose);

        final rows = _success(
          await fixture.repository.listStopAttendance('stop-1'),
        );
        final own = _success(
          await fixture.repository.setMyStopAttendance(
            stopId: 'stop-1',
            status: 'attending',
            joinLocalDate: '2026-10-03',
            joinLocalTime: null,
            leaveLocalDate: '2026-10-05',
            leaveLocalTime: null,
            timezone: 'Asia/Seoul',
          ),
        );

        expect(rows.single.userId, 'user-2');
        expect(own.status, 'attending');
        expect(
          fixture.transport.requests.first.url.path,
          '/rest/v1/stop_attendance',
        );
        expect(jsonDecode(fixture.transport.requests.last.body), {
          'p_stop_id': 'stop-1',
          'p_status': 'attending',
          'p_join_local_date': '2026-10-03',
          'p_join_local_time': null,
          'p_leave_local_date': '2026-10-05',
          'p_leave_local_time': null,
          'p_timezone': 'Asia/Seoul',
        });
      },
    );

    test('lists and sets event attendance through exact RPC', () async {
      final fixture = _fixture([
        _jsonResponse([_scheduleAttendanceJson()]),
        _jsonResponse(_scheduleAttendanceJson(status: 'declined')),
      ]);
      addTearDown(fixture.dispose);

      final rows = _success(
        await fixture.repository.listScheduleAttendance('schedule-1'),
      );
      final own = _success(
        await fixture.repository.setMyScheduleAttendance(
          scheduleId: 'schedule-1',
          status: 'declined',
        ),
      );

      expect(rows.single.userId, 'user-2');
      expect(own.status, 'declined');
      expect(jsonDecode(fixture.transport.requests.last.body), {
        'p_schedule_id': 'schedule-1',
        'p_status': 'declined',
      });
    });

    test(
      'sends scoped Google search and parses additive identifiers',
      () async {
        final fixture = _fixture([
          _jsonResponse({
            'results': [
              {
                'name': 'Gyeongbokgung',
                'address': 'Seoul',
                'lat': 37.5796,
                'lng': 126.977,
                'category': 'landmark',
                'coverImage': '',
                'photoName': null,
                'photoUrl': null,
                'provider': 'google_places',
                'providerPlaceId': 'google-place-1',
                'countryIso2': 'KR',
                'admin1Name': 'Seoul',
                'cityName': 'Seoul',
                'searchContext': {
                  'tripId': '11111111-1111-4111-8111-111111111111',
                  'stopId': '22222222-2222-4222-8222-222222222222',
                  'cityId': '33333333-3333-4333-8333-333333333333',
                },
              },
            ],
          }),
        ]);
        addTearDown(fixture.dispose);

        final results = _success(
          await fixture.repository.searchGooglePlaces(
            query: ' palace ',
            maxResultCount: 7,
            searchKind: 'place',
            context: const GoogleSearchContext(
              tripId: '11111111-1111-4111-8111-111111111111',
              stopId: '22222222-2222-4222-8222-222222222222',
              cityId: '33333333-3333-4333-8333-333333333333',
            ),
          ),
        );

        expect(results.single.provider, 'google_places');
        expect(results.single.providerPlaceId, 'google-place-1');
        expect(results.single.countryIso2, 'KR');
        expect(results.single.searchContext?.stopId, isNotNull);
        final request = fixture.transport.requests.single;
        expect(request.url.path, '/functions/v1/google-places');
        expect(request.url.queryParameters['action'], 'search');
        expect(jsonDecode(request.body), {
          'query': ' palace ',
          'maxResultCount': 7,
          'searchKind': 'place',
          'context': {
            'tripId': '11111111-1111-4111-8111-111111111111',
            'stopId': '22222222-2222-4222-8222-222222222222',
            'cityId': '33333333-3333-4333-8333-333333333333',
          },
        });
      },
    );

    test('returns malformed JSON and HTTP errors as Result failures', () async {
      final malformed = _fixture([
        _jsonResponse({
          'results': [{}],
        }),
      ]);
      addTearDown(malformed.dispose);
      _expectFailure(
        await malformed.repository.searchGooglePlaces(
          query: 'x',
          context: const GoogleSearchContext(tripId: 'trip-1'),
        ),
      );

      final forbidden = _fixture([
        _jsonResponse({'message': 'forbidden'}, statusCode: 403),
      ]);
      addTearDown(forbidden.dispose);
      _expectFailure(await forbidden.repository.listSchedules('trip-1'));
    });
  });
}

Map<String, Object?> _scheduleJson({
  String? stopId = 'stop-1',
  String? departureStopId,
  String? arrivalStopId,
  List<Map<String, Object?>> votes = const [],
}) => {
  'id': 'schedule-1',
  'trip_id': 'trip-1',
  'place_id': 'place-1',
  'title': 'Museum',
  'description': 'Keep this memo',
  'start_at': '2026-11-01T05:30:00Z',
  'end_at': '2026-11-01T06:30:00Z',
  'sort_order': 2,
  'created_by': 'user-1',
  'created_at': '2026-09-12T00:00:00Z',
  'updated_at': '2026-09-12T00:00:00Z',
  'status': 'wishlist',
  'stop_id': stopId,
  'departure_stop_id': departureStopId,
  'arrival_stop_id': arrivalStopId,
  'local_start_date': '2026-11-01',
  'local_start_time': '01:30:00',
  'timezone': 'America/New_York',
  'local_end_date': '2026-11-01',
  'local_end_time': '01:30:00',
  'end_timezone': 'America/Chicago',
  'votes': votes,
};

Map<String, Object?> _stopAttendanceJson({String status = 'planned'}) => {
  'stop_id': 'stop-1',
  'user_id': 'user-2',
  'status': status,
  'join_local_date': '2026-10-03',
  'join_local_time': null,
  'leave_local_date': '2026-10-05',
  'leave_local_time': null,
  'timezone': 'Asia/Seoul',
  'updated_at': '2026-09-12T00:00:00Z',
};

Map<String, Object?> _scheduleAttendanceJson({String status = 'attending'}) => {
  'schedule_id': 'schedule-1',
  'user_id': 'user-2',
  'status': status,
  'updated_at': '2026-09-12T00:00:00Z',
};

Future<void> _authenticate(SupabaseClient client) async {
  await client.auth.recoverSession(
    jsonEncode({
      'access_token': 'fixture-access-token',
      'token_type': 'bearer',
      'user': {
        'id': 'user-1',
        'app_metadata': <String, Object?>{},
        'user_metadata': <String, Object?>{},
        'aud': 'authenticated',
        'created_at': '2026-01-01T00:00:00Z',
      },
    }),
  );
}

T _success<T>(Result<T, Exception> result) {
  late T value;
  result.when(
    success: (data) => value = data,
    failure: (error) => fail('expected success, got $error'),
  );
  return value;
}

void _expectFailure<T>(Result<T, Exception> result) {
  result.when(success: (_) => fail('expected failure'), failure: (_) {});
}

_Fixture _fixture(List<_Response> responses) {
  final transport = _RecordingHttpClient(responses);
  final client = SupabaseClient(
    'http://test.invalid',
    'test-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: transport,
  );
  return _Fixture(client, transport, ItineraryRepository(client: client));
}

final class _Fixture {
  const _Fixture(this.client, this.transport, this.repository);
  final SupabaseClient client;
  final _RecordingHttpClient transport;
  final ItineraryRepository repository;
  void dispose() => client.dispose();
}

final class _RecordedRequest {
  const _RecordedRequest(this.method, this.url, this.body);
  final String method;
  final Uri url;
  final String body;
}

final class _Response {
  const _Response(this.statusCode, this.body, this.headers);
  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

_Response _jsonResponse(Object? body, {int statusCode = 200}) => _Response(
  statusCode,
  jsonEncode(body),
  const {'content-type': 'application/json'},
);

_Response _duplicateResponse() => _jsonResponse({
  'code': '23505',
  'message': 'duplicate key value violates unique constraint',
  'details': null,
  'hint': null,
}, statusCode: 409);

final class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(List<_Response> responses)
    : _responses = List<_Response>.of(responses);
  final List<_Response> _responses;
  final requests = <_RecordedRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await utf8.decoder.bind(request.finalize()).join();
    requests.add(_RecordedRequest(request.method, request.url, body));
    final response = _responses.removeAt(0);
    return http.StreamedResponse(
      Stream.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}
