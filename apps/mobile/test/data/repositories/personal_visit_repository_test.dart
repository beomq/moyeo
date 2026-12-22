import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/providers/personal_visit_provider.dart';
import 'package:moyeo/data/providers/destination_provider.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/personal_visit_repository.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_share/visit_share_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('share consumer: quick Tokyo count cannot authorize a future snapshot', () async {
    final row = {
      ..._destinationRow(1),
      'country_iso2': 'JP', 'city_id_snapshot': 'tokyo',
      'city_name': 'Tokyo', 'latitude': 35.7, 'longitude': 139.7,
    };
    final quickOnly = {
        'journeyCount': 0,
        'countries': [{'countryIso2': 'JP', 'visitCount': 1}],
        'cities': [{'countryIso2': 'JP', 'cityId': 'tokyo', 'visitCount': 7}],
    };
    final fixture = _fixture(responses: {
      'get_my_visit_summary': _HttpPages([quickOnly, quickOnly, {
        ...quickOnly,
        'journeyCount': 2,
        'cities': [
          {'countryIso2': 'JP', 'cityId': 'tokyo', 'visitCount': 8},
          {'countryIso2': 'JP', 'cityId': 'other', 'visitCount': 1},
        ],
      }]),
      // Source-deleted future stop retains snapshot, but no local dates.
      'list_my_visit_destinations': [row],
      'list_my_visit_share_destinations': _HttpPages([
        [],
        _HttpStub({'message': 'missing RPC', 'code': 'PGRST202'}, statusCode: 404),
        List.generate(1000, (i) => {
          ...row, 'id': '00000000-0000-0000-0000-${i.toString().padLeft(12, '0')}',
          'city_id_snapshot': 'other', 'city_name': 'Osaka',
        }),
        [{...row, 'id': '00000000-0000-0000-0000-000000001000'}],
      ]),
    });
    addTearDown(fixture.dispose);
    final container = ProviderContainer(overrides: [
      personalVisitRepositoryProvider.overrideWithValue(fixture.repository),
      destinationProvider.overrideWithValue(DestinationRepository(client: fixture.client)),
      visitMapAccountKeyProvider.overrideWithValue('synthetic'),
    ]);
    addTearDown(container.dispose);
    container.listen(visitShareControllerProvider, (_, _) {});
    final controller = container.read(visitShareControllerProvider.notifier);
    await controller.initialize();
    controller.selectScope(VisitShareScope.countriesAndCities);
    VisitShareState state() => container.read(visitShareControllerProvider);
    expect(state().countryVisitCounts, {'JP': 1});
    expect(state().cityMarkers, isEmpty);
    await controller.load();
    expect(state().loadStatus, VisitShareLoadStatus.error);
    expect(state().canShare, isFalse);
    await controller.load();
    expect(state().cityMarkers.map((m) => m.label), ['Tokyo', 'Osaka']);
    expect(state().cityMarkers.first.latitude, 35.7);
    final calls = fixture.transport.requests.where((r) => r.endpoint != 'get_my_visit_summary');
    expect(calls.map((r) => r.endpoint).toSet(), {'list_my_visit_share_destinations'});
    expect(calls.map((r) => jsonDecode(r.body)), [
      for (final cursor in [null, null, null, '00000000-0000-0000-0000-000000000999'])
        {'p_after_id': cursor, 'p_limit': 1000},
    ]);
  });
  test('share pagination rejects repeated IDs without returning a partial page', () async {
    final page = List.generate(1000, _destinationRow);
    final fixture = _fixture(responses: {
      'list_my_visit_share_destinations': _HttpPages([page, [page.last]]),
    });
    addTearDown(fixture.dispose);
    _expectFailure(await fixture.repository.listShareDestinations());
    expect(fixture.transport.requests, hasLength(2));
  });
  group('PersonalVisitRepository read boundary', () {
    test('visited-only: single edit lookup preserves imported origin and RLS absence', () async {
      final fixture = _fixture(responses: {
        'personal_visit_journeys': const _HttpPages([
          [
            {
              'id': 'tail',
              'date_precision': 'unknown',
              'created_at': '2026-09-11T12:00:00Z',
              'updated_at': '2026-09-11T12:00:00Z',
              'personal_visit_destinations': [{'source_stop_id': 'old'}],
            },
          ],
          [],
        ]),
      });
      addTearDown(fixture.dispose);
      final tail = _success(await fixture.repository.getJourney('tail'));
      expect(tail?.isImported, isTrue);
      expect(fixture.transport.requests.single.url.queryParameters['id'], 'eq.tail');
      expect(_success(await fixture.repository.getJourney('foreign')), isNull);
    });

    test('visited-only: grouped country page preserves raw and country-only stops', () async {
      final fixture = _fixture(responses: {
        'my_visit_country_page': {
          'rows': [
            {
              'journey_id': 'journey-1',
              'destinations': [
                _destinationRow(2),
                {..._destinationRow(3), 'city_name': '직접 입력'},
              ],
            },
          ],
          'next': null,
        },
      });
      addTearDown(fixture.dispose);
      final page = _success(await fixture.repository.getCountryPage(
        'KR', afterJourneyId: 'journey-0',
      ));
      expect(page.journeys.values.single.map((stop) => stop.cityName), [null, '직접 입력']);
      expect(page.journeys.values.single.last.cityId, isNull);
      expect(jsonDecode(fixture.transport.requests.single.body), {
        'p_iso2': 'KR', 'p_after_journey_id': 'journey-0', 'p_limit': 30,
      });
    });

    test('no-phantom: invalid scope, transit, repeated journey and cursor fail closed', () async {
      final row = {
        'journey_id': 'journey-1',
        'destinations': [_destinationRow(2)],
      };
      final cases = [
        {'rows': [row, row], 'next': null},
        {'rows': [row], 'next': 'journey-0'},
        {'rows': [row]},
        for (final patch in [
          {'country_iso2': 'JP'}, {'journey_id': 'other'}, {'visit_kind': 'transit'},
        ])
          {'rows': [{...row, 'destinations': [{..._destinationRow(2), ...patch}]}], 'next': null},
      ];
      final fixture = _fixture(responses: {'my_visit_country_page': _HttpPages(cases)});
      addTearDown(fixture.dispose);
      for (final _ in cases) {
        _expectFailure(await fixture.repository.getCountryPage('KR'));
      }
    });

    test('visited-only: continues tied created_at past journey 1000', () async {
      final rows = List.generate(1001, (index) => {
        'id': '00000000-0000-0000-0000-${index.toString().padLeft(12, '0')}',
        'date_precision': 'unknown',
        'created_at': '2026-09-11T12:00:00.123456+00:00',
        'updated_at': '2026-09-11T12:00:00Z',
        'personal_visit_destinations': <Object>[],
      });
      final fixture = _fixture(responses: {
        'personal_visit_journeys': _HttpPages([rows.take(1000).toList(), [rows.last]]),
      });
      addTearDown(fixture.dispose);
      final journeys = _success(await fixture.repository.listJourneys());
      expect(journeys.map((j) => j.id), rows.map((row) => row['id']));
      expect(fixture.transport.requests.last.url.queryParameters['or'],
          '(created_at.lt.2026-09-11T12:00:00.123456Z,and(created_at.eq.2026-09-11T12:00:00.123456Z,id.gt.${rows[999]['id']}))');
    });

    test('lists owner-scoped journeys and preserves imported origin', () async {
      final fixture = _fixture(
        responses: {
          'personal_visit_journeys': [
            {
              'id': 'journey-imported',
              'source_trip_id': null,
              'title': 'Deleted source trip',
              'date_precision': 'unknown',
              'start_date': null,
              'end_date': null,
              'created_at': '2026-09-11T12:00:00Z',
              'updated_at': '2026-09-11T12:30:00Z',
              'personal_visit_destinations': [
                {'source_stop_id': 'stop-snapshot'},
              ],
            },
            {
              'id': 'journey-manual',
              'source_trip_id': null,
              'title': 'Korea',
              'date_precision': 'year',
              'start_date': '2024-01-01',
              'end_date': '2024-12-31',
              'created_at': '2026-09-10T12:00:00Z',
              'updated_at': '2026-09-10T12:00:00Z',
              'personal_visit_destinations': [
                {'source_stop_id': null},
              ],
            },
          ],
        },
      );
      addTearDown(fixture.dispose);

      final journeys = _success(await fixture.repository.listJourneys());

      expect(journeys, hasLength(2));
      expect(journeys.first.isImported, isTrue);
      expect(journeys.first.sourceTripId, isNull);
      expect(
        journeys.first.period.precision,
        PersonalVisitDatePrecision.unknown,
      );
      expect(journeys.first.period.startDate, isNull);
      expect(journeys.last.isImported, isFalse);
      expect(journeys.last.period.startDate, DateTime(2024));
      final request = fixture.transport.requests.single;
      expect(request.method, 'GET');
      expect(request.endpoint, 'personal_visit_journeys');
      expect(
        request.url.queryParameters['order'],
        'created_at.desc.nullslast,id.asc.nullslast',
      );
      expect(
        request.url.queryParameters['select'],
        'id,source_trip_id,title,date_precision,start_date,end_date,created_at,updated_at,personal_visit_destinations(source_stop_id)',
      );
      expect(request.url.queryParameters, isNot(contains('owner_id')));
    });

    test(
      'lists exact destination snapshots including country-only rows',
      () async {
        final fixture = _fixture(
          responses: {
            'list_my_visit_destinations': [
              {
                'id': _destinationId(1),
                'journey_id': 'journey-1',
                'source_stop_id': null,
                'destination_id': null,
                'country_iso2': 'PE',
                'admin1_code': null,
                'city_id_snapshot': null,
                'city_name': null,
                'latitude': null,
                'longitude': null,
                'timezone': null,
                'visit_kind': 'visited',
                'local_start_date': null,
                'local_end_date': null,
              },
            ],
          },
        );
        addTearDown(fixture.dispose);

        final destinations = _success(
          await fixture.repository.listDestinations('journey-1'),
        );

        expect(destinations.single.countryIso2, 'PE');
        expect(destinations.single.cityId, isNull);
        expect(destinations.single.cityName, isNull);
        expect(destinations.single.latitude, isNull);
        expect(destinations.single.localStartDate, isNull);
        final request = fixture.transport.requests.single;
        expect(request.method, 'POST');
        expect(request.endpoint, 'list_my_visit_destinations');
        expect(jsonDecode(request.body), {
          'p_journey_id': 'journey-1',
          'p_after_id': null,
          'p_limit': 1000,
        });
      },
    );

    group('destination cursors', () {
      const journey = '00000000-0000-4000-8000-000000000099';
      const raw = 'list_my_visit_destinations';
      const share = 'list_my_visit_share_destinations';
      Map<String, Object?> stop(int n) => {
        ..._destinationRow(n),
        'journey_id': journey,
      };

      test('edit reload preserves title and selection across decreasing UUIDs', () async {
        final fixture = _fixture(responses: {
          'personal_visit_journeys': [
            {
              'id': journey,
              'title': '初夏の旅',
              'date_precision': 'unknown',
              'created_at': '2026-09-11T12:00:00Z',
              'updated_at': '2026-09-11T12:00:00Z',
              'personal_visit_destinations': <Object>[],
            },
          ],
          raw: [
            for (final n in [2, 1])
              {
                ...stop(n),
                'country_iso2': 'JP',
                'city_name': n == 2 ? '도쿄' : '유후인',
                'timezone': 'Asia/Tokyo',
              },
          ],
        });
        addTearDown(fixture.dispose);
        final loaded = _success(await fixture.repository.getJourney(journey));
        expect(loaded?.title, '初夏の旅');
        final rows = _success(await fixture.repository.listDestinations(loaded!.id));
        expect(rows.map((d) => (d.cityName, d.timezone)), [
          ('도쿄', 'Asia/Tokyo'), ('유후인', 'Asia/Tokyo'),
        ]);
      });

      test('journey 1001 continues from the last selection, not the largest UUID', () async {
        final rows = List.generate(1001, (i) => stop(1001 - i));
        final fixture = _fixture(responses: {
          raw: _HttpPages([rows.take(1000).toList(), [rows.last]]),
        });
        addTearDown(fixture.dispose);
        final result = _success(await fixture.repository.listDestinations(journey));
        expect(result.map((d) => d.id), rows.map((row) => row['id']));
        expect(jsonDecode(fixture.transport.requests.last.body), {
          'p_journey_id': journey, 'p_after_id': _destinationId(2), 'p_limit': 1000,
        });
      });

      test('journey rejects foreign, duplicate, invalid and oversized rows', () async {
        final cases = [
          [stop(1), _destinationRow(2)],
          [stop(1), stop(2), stop(1)],
          for (final id in [null, '', ' ', 'not-a-uuid', 1])
            [{...stop(1), 'id': id}],
          List.generate(1001, stop),
        ];
        final fixture = _fixture(responses: {raw: _HttpPages(cases)});
        addTearDown(fixture.dispose);
        for (final _ in cases) {
          _expectFailure(await fixture.repository.listDestinations(journey));
        }
      });

      test('journey rejects page loops and stale anchors; retry starts fresh', () async {
        final page = List.generate(1000, stop);
        final fixture = _fixture(responses: {
          raw: _HttpPages([
            page, [stop(1000), page.first],
            page, List.generate(1000, (i) => stop(i + 1000)), page,
            page, _HttpStub({'message': 'cursor_invalid', 'code': 'P0001'}, statusCode: 400),
            [page.first],
          ]),
        });
        addTearDown(fixture.dispose);
        final repo = fixture.repository;
        _expectFailure(await repo.listDestinations(journey));
        _expectFailure(await repo.listDestinations(journey));
        final stale = await repo.listDestinations(journey);
        stale.when(
          success: (_) => fail('returned a partial journey'),
          failure: (error) => expect(error.toString(), contains('cursor_invalid')),
        );
        expect(_success(await repo.listDestinations(journey)).single.id, _destinationId(0));
        expect(jsonDecode(fixture.transport.requests.last.body)['p_after_id'], isNull);
      });

      for (final rpc in [raw, share]) {
        test('$rpc without journey rejects UUID regression within and across pages', () async {
          final fixture = _fixture(responses: {
            rpc: _HttpPages([
              [stop(2), stop(1)],
              List.generate(1000, (i) => stop(i + 1)), [stop(0)],
            ]),
          });
          addTearDown(fixture.dispose);
          final load = rpc == raw
              ? fixture.repository.listAllDestinations
              : fixture.repository.listShareDestinations;
          _expectFailure(await load());
          _expectFailure(await load());
          expect(fixture.transport.requests, hasLength(3));
        });
      }
    });

    test(
      'lists all destinations across deterministic ID keyset pages',
      () async {
        final firstPage = List.generate(1000, _destinationRow);
        final lastRow = _destinationRow(1000);
        final fixture = _fixture(
          responses: {
            'list_my_visit_destinations': _HttpPages([
              firstPage,
              [lastRow],
            ]),
          },
        );
        addTearDown(fixture.dispose);

        final destinations = _success(
          await fixture.repository.listAllDestinations(),
        );

        expect(destinations, hasLength(1001));
        expect(destinations.first.id, '00000000-0000-4000-8000-000000000000');
        expect(destinations.last.id, '00000000-0000-4000-8000-000000001000');
        expect(fixture.transport.requests, hasLength(2));
        final firstRequest = fixture.transport.requests.first;
        final secondRequest = fixture.transport.requests.last;
        expect(firstRequest.endpoint, 'list_my_visit_destinations');
        expect(jsonDecode(firstRequest.body), {
          'p_journey_id': null,
          'p_after_id': null,
          'p_limit': 1000,
        });
        expect(jsonDecode(secondRequest.body), {
          'p_journey_id': null,
          'p_after_id': '00000000-0000-4000-8000-000000000999',
          'p_limit': 1000,
        });
      },
    );

    test('all-destination reads leave owner isolation to server RLS', () async {
      final fixture = _fixture(
        responses: const {
          'list_my_visit_destinations': _HttpPages([<Object>[]]),
        },
      );
      addTearDown(fixture.dispose);

      _success(await fixture.repository.listAllDestinations());

      final body = jsonDecode(fixture.transport.requests.single.body);
      expect(body, isNot(contains('owner_id')));
      expect(body, isNot(contains(contains('user'))));
      expect(body['p_journey_id'], isNull);
    });

    test('returns failure for an unknown remote date precision', () async {
      final fixture = _fixture(
        responses: {
          'personal_visit_journeys': [
            {
              'id': 'journey-1',
              'source_trip_id': null,
              'title': 'Malformed',
              'date_precision': 'quarter',
              'start_date': '2025-01-01',
              'end_date': '2025-03-31',
              'created_at': '2026-09-11T12:00:00Z',
              'updated_at': '2026-09-11T12:00:00Z',
              'personal_visit_destinations': <Object>[],
            },
          ],
        },
      );
      addTearDown(fixture.dispose);

      _expectFailure(await fixture.repository.listJourneys());
    });

    test('returns failure for an unknown remote visit kind', () async {
      final fixture = _fixture(
        responses: {
          'list_my_visit_destinations': [
            {
              'id': _destinationId(1),
              'journey_id': 'journey-1',
              'source_stop_id': null,
              'destination_id': null,
              'country_iso2': 'KR',
              'admin1_code': null,
              'city_id_snapshot': null,
              'city_name': null,
              'latitude': null,
              'longitude': null,
              'timezone': null,
              'visit_kind': 'planned',
              'local_start_date': null,
              'local_end_date': null,
            },
          ],
        },
      );
      addTearDown(fixture.dispose);

      _expectFailure(await fixture.repository.listDestinations('journey-1'));
    });

    test('parses the exact camel-case summary RPC response', () async {
      final fixture = _fixture(
        responses: {
          'get_my_visit_summary': {
            'journeyCount': 3,
            'countries': [
              {'countryIso2': 'KR', 'visitCount': 2},
            ],
            'cities': [
              {
                'cityId': 'city-seoul',
                'countryIso2': 'KR',
                'cityName': '서울',
                'latitude': 37.5665,
                'longitude': 126.978,
                'visitCount': 1,
              },
            ],
          },
        },
      );
      addTearDown(fixture.dispose);

      final summary = _success(await fixture.repository.getSummary());

      expect(summary.journeyCount, 3);
      expect(summary.countries.single.visitCount, 2);
      expect(summary.countries.single.detailedJourneyCount, 2);
      expect(summary.countries.single.hasLegacyQuickVisits, isFalse);
      expect(summary.cities.single.cityId, 'city-seoul');
      expect(summary.cities.single.cityName, '서울');
      expect(summary.cities.single.latitude, 37.5665);
      expect(summary.cities.single.longitude, 126.978);
      expect(
        fixture.transport.requests.single.endpoint,
        'get_my_visit_summary',
      );
      expect(jsonDecode(fixture.transport.requests.single.body), isEmpty);
    });
  });

  test('country summary parses explicit journey and legacy metadata', () {
    final summary = PersonalVisitCountrySummary.fromJson(const {
      'countryIso2': 'JP',
      'visitCount': 5,
      'detailedJourneyCount': 2,
      'hasLegacyQuickVisits': true,
    });

    expect(summary.detailedJourneyCount, 2);
    expect(summary.hasLegacyQuickVisits, isTrue);
  });

  group('PersonalVisitPeriod', () {
    test('serializes day and year precision without inventing timestamps', () {
      final day = PersonalVisitPeriod.day(
        startDate: DateTime(2025, 3, 4, 23, 30),
        endDate: DateTime(2025, 3, 8, 8),
      );
      final year = PersonalVisitPeriod.year(startYear: 2022, endYear: 2024);

      expect(day.precision, PersonalVisitDatePrecision.day);
      expect(day.startDateParameter, '2025-03-04');
      expect(day.endDateParameter, '2025-03-08');
      expect(year.precision, PersonalVisitDatePrecision.year);
      expect(year.startDateParameter, '2022-01-01');
      expect(year.endDateParameter, '2024-12-31');
    });
  });

  group('PersonalVisitRepository quick visit boundary', () {
    test('parses canonical city aggregate rows', () async {
      final fixture = _fixture(
        responses: {
          'list_my_quick_city_visits': [
            {
              'city_id': 'city-seoul',
              'country_iso2': 'KR',
              'city_name': '서울',
              'timezone': 'Asia/Seoul',
              'undated_visit_count': 4,
              'created_at': '2026-09-13T00:00:00Z',
              'updated_at': '2026-09-13T01:00:00Z',
            },
          ],
        },
      );
      addTearDown(fixture.dispose);

      final visits = _success(await fixture.repository.listQuickCityVisits());

      expect(visits.single.cityId, 'city-seoul');
      expect(visits.single.undatedVisitCount, 4);
      expect(visits.single.countryIso2, 'KR');
      expect(visits.single.cityName, '서울');
      expect(
        fixture.transport.requests.single.endpoint,
        'list_my_quick_city_visits',
      );
      expect(jsonDecode(fixture.transport.requests.single.body), isEmpty);
    });

    test('creates one unknown-date journey from selected cities', () async {
      final fixture = _fixture(
        responses: const {'create_my_quick_visit_journey': 'journey-quick'},
      );
      addTearDown(fixture.dispose);

      final id = _success(
        await fixture.repository.createQuickVisitJourney(
          cityIds: const ['tokyo', 'osaka'],
          idempotencyKey: 'quick-fixed',
        ),
      );

      expect(id, 'journey-quick');
      expect(jsonDecode(fixture.transport.requests.single.body), {
        'p_city_ids': ['tokyo', 'osaka'],
        'p_idempotency_key': 'quick-fixed',
      });
    });

    test(
      'converts one legacy occurrence per selected city into one journey',
      () async {
        final fixture = _fixture(
          responses: const {
            'convert_my_legacy_quick_visits_to_journey': 'journey-organized',
          },
        );
        addTearDown(fixture.dispose);

        final id = _success(
          await fixture.repository.convertLegacyQuickVisitsToJourney(
            cityIds: const ['tokyo', 'osaka'],
            idempotencyKey: 'organize-fixed',
          ),
        );

        expect(id, 'journey-organized');
        expect(jsonDecode(fixture.transport.requests.single.body), {
          'p_city_ids': ['tokyo', 'osaka'],
          'p_idempotency_key': 'organize-fixed',
        });
      },
    );

    test('converts exactly one quick city count with a dated period', () async {
      final fixture = _fixture(
        responses: const {'convert_my_quick_city_visit': 'journey-converted'},
      );
      addTearDown(fixture.dispose);

      final id = _success(
        await fixture.repository.convertQuickCityVisit(
          cityId: 'tokyo',
          title: null,
          period: PersonalVisitPeriod.year(startYear: 2024, endYear: 2024),
          idempotencyKey: 'conversion-fixed',
        ),
      );

      expect(id, 'journey-converted');
      expect(jsonDecode(fixture.transport.requests.single.body), {
        'p_city_id': 'tokyo',
        'p_title': null,
        'p_date_precision': 'year',
        'p_start_date': '2024-01-01',
        'p_end_date': '2024-12-31',
        'p_idempotency_key': 'conversion-fixed',
      });
    });
  });

  group('PersonalVisitRepository detailed bulk boundary', () {
    test(
      'sends multiple journey rows in one RPC and parses every ID',
      () async {
        final fixture = _fixture(
          responses: const {
            'create_my_detailed_visits_bulk': ['journey-1', 'journey-2'],
          },
        );
        addTearDown(fixture.dispose);

        final result = await fixture.repository.createDetailedVisitsBulk(
          rows: [
            PersonalDetailedVisitInput(
              title: null,
              period: PersonalVisitPeriod.day(
                startDate: DateTime(2024, 2, 29),
                endDate: DateTime(2024, 3, 2),
              ),
              destinations: const [
                PersonalVisitDestinationInput(
                  countryIso2: 'JP',
                  cityId: 'tokyo',
                ),
              ],
            ),
            PersonalDetailedVisitInput(
              title: null,
              period: PersonalVisitPeriod.month(
                startMonth: DateTime(2023, 6),
                endMonth: DateTime(2023, 7),
              ),
              destinations: const [
                PersonalVisitDestinationInput(
                  countryIso2: 'IT',
                  cityId: 'milan',
                ),
              ],
            ),
          ],
          idempotencyKey: 'detailed-bulk-fixed',
        );

        expect(_success(result), ['journey-1', 'journey-2']);
        expect(jsonDecode(fixture.transport.requests.single.body), {
          'p_rows': [
            {
              'title': null,
              'date_precision': 'day',
              'start_date': '2024-02-29',
              'end_date': '2024-03-02',
              'destinations': [
                {'country_iso2': 'JP', 'city_id': 'tokyo'},
              ],
            },
            {
              'title': null,
              'date_precision': 'month',
              'start_date': '2023-06-01',
              'end_date': '2023-07-31',
              'destinations': [
                {'country_iso2': 'IT', 'city_id': 'milan'},
              ],
            },
          ],
          'p_idempotency_key': 'detailed-bulk-fixed',
        });
      },
    );
  });

  group('PersonalVisitRepository mutation boundary', () {
    test(
      'creates a manual multi-country visit with canonical month dates',
      () async {
        final fixture = _fixture(
          responses: const {'create_manual_visit': 'journey-created'},
        );
        addTearDown(fixture.dispose);

        final result = await fixture.repository.createManualVisit(
          title: 'Andes',
          period: PersonalVisitPeriod.month(
            startMonth: DateTime(2025, 1, 18),
            endMonth: DateTime(2025, 2, 2),
          ),
          destinations: const [
            PersonalVisitDestinationInput(countryIso2: 'PE'),
            PersonalVisitDestinationInput(
              countryIso2: 'BO',
              rawLabel: 'La Paz',
              timezone: 'America/La_Paz',
            ),
            PersonalVisitDestinationInput(
              countryIso2: 'CL',
              cityId: 'city-santiago',
            ),
          ],
          idempotencyKey: 'manual-1',
        );

        expect(_success(result), 'journey-created');
        final request = fixture.transport.requests.single;
        expect(request.endpoint, 'create_manual_visit');
        expect(jsonDecode(request.body), {
          'p_title': 'Andes',
          'p_date_precision': 'month',
          'p_start_date': '2025-01-01',
          'p_end_date': '2025-02-28',
          'p_destinations': [
            {'country_iso2': 'PE'},
            {
              'country_iso2': 'BO',
              'raw_label': 'La Paz',
              'timezone': 'America/La_Paz',
            },
            {'country_iso2': 'CL', 'city_id': 'city-santiago'},
          ],
          'p_idempotency_key': 'manual-1',
        });
      },
    );

    test('updates a manual visit while preserving an unknown period', () async {
      final fixture = _fixture(
        responses: const {'update_my_visit': 'journey-1'},
      );
      addTearDown(fixture.dispose);

      final result = await fixture.repository.updateManualVisit(
        journeyId: 'journey-1',
        title: null,
        period: const PersonalVisitPeriod.unknown(),
        destinations: const [
          PersonalVisitDestinationInput(countryIso2: 'JP'),
          PersonalVisitDestinationInput(countryIso2: 'KR'),
        ],
        idempotencyKey: 'manual-update-1',
      );

      expect(_success(result), 'journey-1');
      expect(jsonDecode(fixture.transport.requests.single.body), {
        'p_journey_id': 'journey-1',
        'p_title': null,
        'p_date_precision': 'unknown',
        'p_start_date': null,
        'p_end_date': null,
        'p_destinations': [
          {'country_iso2': 'JP'},
          {'country_iso2': 'KR'},
        ],
        'p_idempotency_key': 'manual-update-1',
      });
    });

    test('imports only explicitly selected attending visit stop IDs', () async {
      final fixture = _fixture(
        responses: const {'import_confirmed_trip_visit': 'journey-imported'},
      );
      addTearDown(fixture.dispose);

      final result = await fixture.repository.importConfirmedTripVisit(
        tripId: 'trip-1',
        stopIds: const ['stop-2', 'stop-4'],
        idempotencyKey: 'import-1',
      );

      expect(_success(result), 'journey-imported');
      expect(jsonDecode(fixture.transport.requests.single.body), {
        'p_trip_id': 'trip-1',
        'p_stop_ids': ['stop-2', 'stop-4'],
        'p_idempotency_key': 'import-1',
      });
      expect(fixture.transport.requests, hasLength(1));
    });

    test(
      'deletes through delete_my_visit and requires a boolean response',
      () async {
        final fixture = _fixture(responses: const {'delete_my_visit': true});
        addTearDown(fixture.dispose);

        expect(
          _success(await fixture.repository.deleteVisit('journey-1')),
          isTrue,
        );
        expect(jsonDecode(fixture.transport.requests.single.body), {
          'p_journey_id': 'journey-1',
        });
      },
    );

    test(
      'converts malformed HTTP responses and PostgREST errors to failures',
      () async {
        final malformed = _fixture(
          responses: const {
            'create_manual_visit': {'id': 'not-a-scalar'},
          },
        );
        addTearDown(malformed.dispose);
        _expectFailure(
          await malformed.repository.createManualVisit(
            title: 'bad',
            period: const PersonalVisitPeriod.unknown(),
            destinations: const [
              PersonalVisitDestinationInput(countryIso2: 'KR'),
            ],
            idempotencyKey: 'bad-response',
          ),
        );

        final denied = _fixture(
          responses: const {
            'personal_visit_journeys': _HttpStub({
              'message': 'permission denied',
              'code': '42501',
            }, statusCode: 403),
          },
        );
        addTearDown(denied.dispose);
        _expectFailure(await denied.repository.listJourneys());
      },
    );
  });

  test(
    'personalVisitRepositoryProvider resolves the registered boundary via sl',
    () {
      final fixture = _fixture();
      addTearDown(fixture.dispose);
      sl.registerSingleton<PersonalVisitRepository>(fixture.repository);
      addTearDown(() async {
        if (sl.isRegistered<PersonalVisitRepository>()) {
          await sl.unregister<PersonalVisitRepository>();
        }
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        container.read(personalVisitRepositoryProvider),
        same(fixture.repository),
      );
    },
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

_Fixture _fixture({Map<String, Object> responses = const {}}) {
  final transport = _RecordingHttpClient(responses);
  final client = SupabaseClient(
    'http://test.invalid',
    'test-key',
    accessToken: () async => 'test-token',
    httpClient: transport,
  );
  return _Fixture(
    client: client,
    transport: transport,
    repository: PersonalVisitRepository(client: client),
  );
}

class _Fixture {
  const _Fixture({
    required this.client,
    required this.transport,
    required this.repository,
  });

  final SupabaseClient client;
  final _RecordingHttpClient transport;
  final PersonalVisitRepository repository;

  void dispose() => client.dispose();
}

class _RecordedRequest {
  const _RecordedRequest(this.method, this.url, this.body);

  final String method;
  final Uri url;
  final String body;

  String get endpoint => url.pathSegments.last;
}

class _HttpStub {
  const _HttpStub(this.body, {this.statusCode = 200});

  final Object body;
  final int statusCode;
}

class _HttpPages {
  const _HttpPages(this.pages);

  final List<Object> pages;
}

String _destinationId(int index) =>
    '00000000-0000-4000-8000-${index.toString().padLeft(12, '0')}';

Map<String, Object?> _destinationRow(int index) => {
  'id': _destinationId(index),
  'journey_id': 'journey-${index ~/ 2}',
  'source_stop_id': null,
  'destination_id': null,
  'country_iso2': 'KR',
  'admin1_code': null,
  'city_id_snapshot': null,
  'city_name': null,
  'latitude': null,
  'longitude': null,
  'timezone': null,
  'visit_kind': 'visited',
  'local_start_date': null,
  'local_end_date': null,
};

class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(this.responses);

  final Map<String, Object> responses;
  final requests = <_RecordedRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await utf8.decoder.bind(request.finalize()).join();
    final recorded = _RecordedRequest(request.method, request.url, body);
    requests.add(recorded);
    final configured = responses[recorded.endpoint] ?? <Object>[];
    final endpointRequestIndex =
        requests.where((item) => item.endpoint == recorded.endpoint).length - 1;
    final page =
        configured is _HttpPages
            ? configured.pages[endpointRequestIndex]
            : configured;
    final stub = page is _HttpStub ? page : _HttpStub(page);
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(stub.body))),
      stub.statusCode,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  }
}
