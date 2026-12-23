import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('DestinationRepository HTTP contract', () {
    test('selects a valid default and scopes only explicit countries', () {
      const countries = [
        CountryOption(iso2: 'JP', nameEn: 'Japan', defaultCurrency: 'JPY'),
        CountryOption(
          iso2: 'KR',
          nameEn: 'South Korea',
          defaultCurrency: 'KRW',
        ),
      ];
      expect(countries.initialCountryIso2('JP'), 'JP');
      expect(countries.initialCountryIso2('ZZ'), 'KR');
      expect(countries.take(1).toList().initialCountryIso2(null), 'JP');
      expect(countries.destinationSearch('일본 도쿄'), (
        countryIso2: 'JP',
        query: '도쿄',
      ));
      expect(countries.destinationSearch('South Korea 서울'), (
        countryIso2: 'KR',
        query: '서울',
      ));
      expect(countries.destinationSearch('Tokyo'), (
        countryIso2: null,
        query: 'Tokyo',
      ));
      expect(countries.destinationSearch('jp'), (
        countryIso2: 'JP',
        query: null,
      ));
    });

    test(
      'discovery forwards the opaque cursor and rejects a malformed page',
      () async {
        final row = _catalogCityJson();
        final token = [null, 'seo', 1, 1, '서울', 'city-1'];
        final fixture = _fixture([
          _jsonResponse({
            'rows': [row],
            'next': token,
          }),
          _jsonResponse({'rows': [], 'next': null}),
          _jsonResponse({'rows': []}),
        ]);
        addTearDown(fixture.dispose);
        final first = _success(
          await fixture.repository.discoverDestinations(
            countryIso2: null,
            query: 'seo',
            limit: 1,
          ),
        );
        expect(first.rows.single.defaultCurrency, 'KRW');
        final last = _success(
          await fixture.repository.discoverDestinations(
            countryIso2: null,
            query: 'seo',
            cursor: first.next,
            limit: 1,
          ),
        );
        expect(last.next, isNull);
        final request = fixture.transport.requests.last;
        expect(request.url.path, '/rest/v1/rpc/discover_destinations');
        expect(jsonDecode(request.body), {
          'p_country_iso2': null,
          'p_query': 'seo',
          'p_cursor': token,
          'p_limit': 1,
        });
        _expectFailure(
          await fixture.repository.discoverDestinations(countryIso2: 'KR'),
        );
      },
    );

    test('lists countries with exact catalog fields and ordering', () async {
      final fixture = _fixture([
        _jsonResponse([
          {'iso2': 'JP', 'name_en': 'Japan', 'default_currency': 'JPY'},
          {'iso2': 'KR', 'name_en': 'South Korea', 'default_currency': null},
        ]),
      ]);
      addTearDown(fixture.dispose);

      final countries = _success(await fixture.repository.listCountries());

      expect(countries, [
        const CountryOption(
          iso2: 'JP',
          nameEn: 'Japan',
          defaultCurrency: 'JPY',
        ),
        const CountryOption(
          iso2: 'KR',
          nameEn: 'South Korea',
          defaultCurrency: null,
        ),
      ]);
      expect(countries.map((country) => country.displayName), ['일본', '대한민국']);
      expect(countries.map((country) => country.nameEn), [
        'Japan',
        'South Korea',
      ]);

      final request = fixture.transport.requests.single;
      expect(request.method, 'POST');
      expect(
        request.url.path,
        '/rest/v1/rpc/list_curated_destination_countries',
      );
    });

    test(
      'serializes browse cursor/search and preserves catalog UUID/counts',
      () async {
        final fixture = _fixture([
          _jsonResponse([
            {
              'city_id': '11111111-1111-1111-1111-111111111111',
              'country_iso2': 'KR',
              'admin1_code': null,
              'admin1_name': null,
              'name': 'Seoul',
              'name_ascii': 'Seoul',
              'latitude': 37.5665,
              'longitude': 126.978,
              'timezone': 'Asia/Seoul',
              'population': 10000000,
              'personal_visit_count': 3,
              'next_after_population': 10000000,
              'next_after_city_id': '11111111-1111-1111-1111-111111111111',
            },
          ]),
        ]);
        addTearDown(fixture.dispose);

        final cities = _success(
          await fixture.repository.browseCities(
            countryIso2: 'KR',
            query: ' seo ',
            afterPopulation: 12000000,
            afterCityId: '00000000-0000-0000-0000-000000000001',
            limit: 20,
          ),
        );

        expect(cities.single.cityId, '11111111-1111-1111-1111-111111111111');
        expect(cities.single.personalVisitCount, 3);
        expect(cities.single.admin1Code, isNull);
        expect(cities.single.admin1Name, isNull);
        expect(cities.single.nextAfterPopulation, 10000000);
        expect(
          cities.single.nextAfterCityId,
          '11111111-1111-1111-1111-111111111111',
        );

        final request = fixture.transport.requests.single;
        expect(request.url.path, '/rest/v1/rpc/browse_curated_destinations');
        expect(jsonDecode(request.body), {
          'p_country_iso2': 'KR',
          'p_query': ' seo ',
          'p_after_population': 12000000,
          'p_after_city_id': '00000000-0000-0000-0000-000000000001',
          'p_limit': 20,
        });
      },
    );

    test(
      'sends null cursor/search fields rather than inventing values',
      () async {
        final fixture = _fixture([_jsonResponse([])]);
        addTearDown(fixture.dispose);

        _success(await fixture.repository.browseCities(countryIso2: 'JP'));

        expect(jsonDecode(fixture.transport.requests.single.body), {
          'p_country_iso2': 'JP',
          'p_query': null,
          'p_after_population': null,
          'p_after_city_id': null,
          'p_limit': 30,
        });
      },
    );

    test('sends a null country for a nonblank global search', () async {
      final fixture = _fixture([_jsonResponse([])]);
      addTearDown(fixture.dispose);

      _success(
        await fixture.repository.browseCities(
          countryIso2: null,
          query: 'Milan',
        ),
      );

      expect(jsonDecode(fixture.transport.requests.single.body), {
        'p_country_iso2': null,
        'p_query': 'Milan',
        'p_after_population': null,
        'p_after_city_id': null,
        'p_limit': 30,
      });
    });

    test(
      'returns the catalog destination UUID without an RLS-hidden metadata read',
      () async {
        const destinationId = '22222222-2222-4222-8222-222222222222';
        final fixture = _fixture([
          _jsonResponse(destinationId),
          _jsonResponse({'message': 'forbidden'}, statusCode: 403),
        ]);
        addTearDown(fixture.dispose);

        final confirmedId = _success(
          await fixture.repository.confirmCatalogDestination(
            tripId: 'trip-1',
            cityId: 'city-1',
            countryIso2: 'KR',
          ),
        );

        expect(confirmedId, destinationId);
        expect(fixture.transport.requests, hasLength(1));
        expect(
          fixture.transport.requests.single.url.path,
          '/rest/v1/rpc/confirm_destination_identity',
        );
        expect(jsonDecode(fixture.transport.requests.single.body), {
          'p_trip_id': 'trip-1',
          'p_city_id': 'city-1',
          'p_country_iso2': 'KR',
          'p_provider_place_id': null,
          'p_raw_label': null,
          'p_manual_timezone': null,
          'p_resolution_source': 'catalog',
        });
      },
    );

    test(
      'confirms country without fabricating city, label, or timezone',
      () async {
        const destinationId = '33333333-3333-4333-8333-333333333333';
        final fixture = _fixture([_jsonResponse(destinationId)]);
        addTearDown(fixture.dispose);

        final confirmedId = _success(
          await fixture.repository.confirmCountryDestination(
            tripId: 'trip-1',
            countryIso2: 'JP',
          ),
        );

        expect(confirmedId, destinationId);
        expect(fixture.transport.requests, hasLength(1));
        expect(jsonDecode(fixture.transport.requests.single.body), {
          'p_trip_id': 'trip-1',
          'p_city_id': null,
          'p_country_iso2': 'JP',
          'p_provider_place_id': null,
          'p_raw_label': null,
          'p_manual_timezone': null,
          'p_resolution_source': 'manual',
        });
      },
    );

    test(
      'confirms unresolved provider snapshot without catalog city identity',
      () async {
        const destinationId = '44444444-4444-4444-8444-444444444444';
        final fixture = _fixture([_jsonResponse(destinationId)]);
        addTearDown(fixture.dispose);

        final confirmedId = _success(
          await fixture.repository.confirmUnresolvedDestination(
            tripId: 'trip-1',
            countryIso2: 'JP',
            rawLabel: 'Unknown cafe, Tokyo',
            providerPlaceId: 'google-1',
            timezone: null,
            resolutionSource: 'google_place',
          ),
        );

        expect(confirmedId, destinationId);
        expect(fixture.transport.requests, hasLength(1));
        expect(jsonDecode(fixture.transport.requests.single.body), {
          'p_trip_id': 'trip-1',
          'p_city_id': null,
          'p_country_iso2': 'JP',
          'p_provider_place_id': 'google-1',
          'p_raw_label': 'Unknown cafe, Tokyo',
          'p_manual_timezone': null,
          'p_resolution_source': 'google_place',
        });
      },
    );

    test(
      'lists ordered stops with nested destination and date-only strings',
      () async {
        final fixture = _fixture([
          _jsonResponse([_stopJson(destination: _destinationJson())]),
          _jsonResponse([_catalogCityJson(name: '서울')]),
        ]);
        addTearDown(fixture.dispose);

        final stops = _success(await fixture.repository.listStops('trip-1'));

        expect(stops.single.localStartDate, '2026-10-03');
        expect(stops.single.localEndDate, '2026-10-05');
        expect(stops.single.destination?.cityId, 'city-1');
        expect(stops.single.destination?.cityName, '서울');

        final request = fixture.transport.requests.first;
        expect(request.url.path, '/rest/v1/trip_stops');
        expect(request.url.queryParameters['trip_id'], 'eq.trip-1');
        expect(
          request.url.queryParameters['order'],
          'position.asc.nullslast,id.asc.nullslast',
        );
        expect(
          request.url.queryParameters['select'],
          '*,destination:destination_identities(*)',
        );
        final lookup = fixture.transport.requests.last;
        expect(lookup.url.path, '/rest/v1/rpc/resolve_destination_ids');
        expect(jsonDecode(lookup.body), {
          'p_city_ids': ['city-1'],
        });
      },
    );

    test(
      'resolves distinct stop IDs in batches despite a failed batch',
      () async {
        final ids = List.generate(101, (index) => 'city-$index');
        final fixture = _fixture([
          _jsonResponse([
            for (final id in [...ids, ids.last])
              _stopJson(
                destination: _destinationJson(cityId: id, cityName: id),
              ),
          ]),
          _jsonResponse({'message': 'forbidden'}, statusCode: 403),
          _jsonResponse([_catalogCityJson(cityId: ids.last, name: '고성군')]),
        ]);
        addTearDown(fixture.dispose);

        final stops = _success(await fixture.repository.listStops('trip-1'));

        expect(stops.map((stop) => stop.destination?.cityName), [
          ...ids.take(100),
          '고성군',
          '고성군',
        ]);
        expect(
          fixture.transport.requests.skip(1).map((r) => jsonDecode(r.body)),
          [
            {'p_city_ids': ids.take(100).toList()},
            {
              'p_city_ids': [ids.last],
            },
          ],
        );
      },
    );

    test(
      'retains a historical city name when curated IDs do not match',
      () async {
        final fixture = _fixture([
          _jsonResponse([
            _stopJson(
              destination: _destinationJson(
                cityId: 'city-shanghai-history',
                countryIso2: 'CN',
                cityName: '상하이',
              ),
            ),
          ]),
          _jsonResponse([
            _catalogCityJson(cityId: 'another-city', name: '상하이'),
          ]),
        ]);
        addTearDown(fixture.dispose);

        final stops = _success(await fixture.repository.listStops('trip-1'));

        expect(stops.single.destination?.cityName, '상하이');
        expect(
          stops.single.destination?.cityName,
          isNot('city-shanghai-history'),
        );
      },
    );

    test(
      'upserts every backend stop field including explicit null dates',
      () async {
        final fixture = _fixture([
          _jsonResponse(
            _stopJson(
              localStartDate: null,
              localEndDate: null,
              timezone: null,
              destination: null,
            ),
          ),
        ]);
        addTearDown(fixture.dispose);

        final stop = _success(
          await fixture.repository.upsertStop(
            stopId: null,
            tripId: 'trip-1',
            destinationId: 'destination-1',
            position: 0,
            localStartDate: null,
            localEndDate: null,
            timezone: null,
            visitKind: 'visit',
          ),
        );

        expect(stop.localStartDate, isNull);
        expect(stop.timezone, isNull);
        expect(jsonDecode(fixture.transport.requests.single.body), {
          'p_stop_id': null,
          'p_trip_id': 'trip-1',
          'p_destination_id': 'destination-1',
          'p_position': 0,
          'p_local_start_date': null,
          'p_local_end_date': null,
          'p_timezone': null,
          'p_visit_kind': 'visit',
        });
      },
    );

    test('reorders stops atomically through the exact backend RPC', () async {
      final secondStop =
          _stopJson(destination: null)
            ..['id'] = 'stop-2'
            ..['position'] = 1;
      final fixture = _fixture([
        _jsonResponse([_stopJson(destination: null), secondStop]),
      ]);
      addTearDown(fixture.dispose);

      final stops = _success(
        await fixture.repository.reorderStops(
          tripId: 'trip-1',
          orderedStopIds: const ['stop-1', 'stop-2'],
        ),
      );

      expect(stops.map((stop) => stop.id), ['stop-1', 'stop-2']);

      final request = fixture.transport.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/reorder_trip_stops');
      expect(jsonDecode(request.body), {
        'p_trip_id': 'trip-1',
        'p_ordered_stop_ids': ['stop-1', 'stop-2'],
      });
    });

    test('deletes and verifies exactly the requested stop id', () async {
      final fixture = _fixture([
        _jsonResponse({'id': 'stop-1'}),
      ]);
      addTearDown(fixture.dispose);

      _success(await fixture.repository.deleteStop('stop-1'));

      final request = fixture.transport.requests.single;
      expect(request.method, 'DELETE');
      expect(request.url.path, '/rest/v1/trip_stops');
      expect(request.url.queryParameters['id'], 'eq.stop-1');
      expect(request.url.queryParameters['select'], 'id');
    });

    test('reports an RLS-hidden delete no-op as a failure', () async {
      final fixture = _fixture([_jsonResponse([])]);
      addTearDown(fixture.dispose);

      _expectFailure(await fixture.repository.deleteStop('hidden-stop'));
    });

    test(
      'rejects a malformed confirmation UUID without another request',
      () async {
        final fixture = _fixture([_jsonResponse('not-a-uuid')]);
        addTearDown(fixture.dispose);

        final error = _expectFailure(
          await fixture.repository.confirmCountryDestination(
            tripId: 'trip-1',
            countryIso2: 'KR',
          ),
        );

        expect(error, isA<FormatException>());
        expect(fixture.transport.requests, hasLength(1));
      },
    );

    test(
      'preserves confirmation RPC failures without another request',
      () async {
        final fixture = _fixture([
          _jsonResponse({'message': 'trip_write_forbidden'}, statusCode: 403),
        ]);
        addTearDown(fixture.dispose);

        final error = _expectFailure(
          await fixture.repository.confirmCountryDestination(
            tripId: 'trip-1',
            countryIso2: 'KR',
          ),
        );

        expect(error.toString(), contains('trip_write_forbidden'));
        expect(fixture.transport.requests, hasLength(1));
      },
    );

    test('returns malformed backend payload as failure', () async {
      final fixture = _fixture([
        _jsonResponse([
          {'iso2': 'KR', 'name_en': null, 'default_currency': 'KRW'},
        ]),
      ]);
      addTearDown(fixture.dispose);

      _expectFailure(await fixture.repository.listCountries());
    });

    test('returns HTTP failures through Result failure', () async {
      final fixture = _fixture([
        _jsonResponse({'message': 'forbidden'}, statusCode: 403),
      ]);
      addTearDown(fixture.dispose);

      _expectFailure(await fixture.repository.listStops('trip-1'));
    });
  });
}

Map<String, Object?> _catalogCityJson({
  String cityId = 'city-1',
  String name = '서울',
}) => {
  'city_id': cityId,
  'country_iso2': 'KR',
  'admin1_code': null,
  'admin1_name': null,
  'name': name,
  'name_ascii': 'Seoul',
  'latitude': 37.5665,
  'longitude': 126.978,
  'timezone': 'Asia/Seoul',
  'population': 10000000,
  'personal_visit_count': 0,
  'next_after_population': 10000000,
  'next_after_city_id': cityId,
  'default_currency': 'KRW',
  'entity_type': 'city',
  'timezone_scope': 'locality',
};

Map<String, Object?> _destinationJson({
  String id = 'destination-1',
  String scope = 'city',
  String? cityId = 'city-1',
  String countryIso2 = 'KR',
  String? cityName = 'Seoul',
  double? latitude = 37.5665,
  double? longitude = 126.978,
  String? timezone = 'Asia/Seoul',
  String resolutionSource = 'catalog',
  String? providerPlaceId,
  String? rawLabel,
}) => {
  'id': id,
  'scope': scope,
  'city_id': cityId,
  'country_iso2': countryIso2,
  'admin1_code': null,
  'admin1_name': null,
  'city_name': cityName,
  'latitude': latitude,
  'longitude': longitude,
  'timezone': timezone,
  'resolution_source': resolutionSource,
  'provider_place_id': providerPlaceId,
  'raw_label': rawLabel,
  'confirmed_by': 'user-1',
  'confirmed_at': '2026-09-12T12:34:56Z',
};

Map<String, Object?> _stopJson({
  String? localStartDate = '2026-10-03',
  String? localEndDate = '2026-10-05',
  String? timezone = 'Asia/Seoul',
  Map<String, Object?>? destination,
}) => {
  'id': 'stop-1',
  'trip_id': 'trip-1',
  'destination_id': 'destination-1',
  'position': 0,
  'local_start_date': localStartDate,
  'local_end_date': localEndDate,
  'timezone': timezone,
  'visit_kind': 'visit',
  'created_by': 'user-1',
  'created_at': '2026-09-12T12:34:56Z',
  'updated_at': '2026-09-12T12:34:56Z',
  if (destination != null) 'destination': destination,
};

T _success<T>(Result<T, Exception> result) {
  late T value;
  result.when(
    success: (data) => value = data,
    failure: (error) => fail('expected success, got $error'),
  );
  return value;
}

Exception _expectFailure<T>(Result<T, Exception> result) {
  late Exception exception;
  result.when(
    success: (_) => fail('expected failure'),
    failure: (error) => exception = error,
  );
  return exception;
}

_Fixture _fixture(List<_Response> responses) {
  final transport = _RecordingHttpClient(responses);
  final client = SupabaseClient(
    'http://test.invalid',
    'test-key',
    accessToken: () async => 'test-token',
    httpClient: transport,
  );
  return _Fixture(client, transport, DestinationRepository(client: client));
}

class _Fixture {
  const _Fixture(this.client, this.transport, this.repository);

  final SupabaseClient client;
  final _RecordingHttpClient transport;
  final DestinationRepository repository;

  void dispose() => client.dispose();
}

class _RecordedRequest {
  const _RecordedRequest(this.method, this.url, this.body);

  final String method;
  final Uri url;
  final String body;
}

class _Response {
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

class _RecordingHttpClient extends http.BaseClient {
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
