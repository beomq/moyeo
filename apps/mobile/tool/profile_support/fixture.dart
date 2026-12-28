import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/personal_visit_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'settlement.dart';

const profileTrip = '00000000-0000-4000-8000-000000000001';
const profileViewer = '00000000-0000-4000-8000-000000000002';
const _members = {
  profileViewer: 'owner',
  '00000000-0000-4000-8000-000000000003': 'editor',
  '00000000-0000-4000-8000-000000000004': 'viewer',
};
const _date = '2026-07-16';
const _stamp = '${_date}T00:00:00Z';

/// Synthetic PostgREST payloads, never a proxy. Count body bytes, not headers,
/// TLS or radio traffic. A rejected request invalidates even a cached render.
class ProfileFixture extends http.BaseClient {
  ProfileFixture() {
    sl.pushNewScope();
    sl.registerSingleton<SupabaseClient>(_client);
    sl.registerSingleton(
      TripRepository(client: _client, currentUserIdReader: () => profileViewer),
    );
    sl.registerSingleton(CurrencyRepository(client: _client));
    sl.registerSingleton(DestinationRepository(client: _client));
    sl.registerSingleton(ItineraryRepository(client: _client));
    sl.registerSingleton(PersonalVisitRepository(client: _client));
    sl.registerSingleton(WorldGeometryRepository());
  }

  late final _client = SupabaseClient(
    'https://profile.invalid',
    'offline-fixture',
    accessToken: () async => 'profile-only',
    httpClient: this,
  );
  final cache = ProfileCache();
  final calls = <String, int>{};
  int attempts = 0;
  int rejected = 0;
  int requestBytes = 0;
  int responseBytes = 0;
  int visits = 0;

  Future<void> dispose() async {
    await sl.popScope();
    await _client.dispose();
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    attempts++;
    try {
      final body = await request.finalize().toBytes();
      requestBytes += body.length;
      final url = request.url;
      final fx = url.toString() == 'https://open.er-api.com/v6/latest/KRW';
      final rpc = url.path.startsWith('/rest/v1/rpc/');
      if ((!fx &&
              (url.origin != 'https://profile.invalid' ||
                  !url.path.startsWith('/rest/v1/'))) ||
          request.method != (rpc ? 'POST' : 'GET')) {
        throw StateError('Non-fixture request');
      }
      final key = fx ? 'fx' : url.path.substring('/rest/v1/'.length);
      calls.update(key, (n) => n + 1, ifAbsent: () => 1);
      final params = body.isEmpty ? null : jsonDecode(utf8.decode(body));
      final bytes = utf8.encode(jsonEncode(_payload(key, params ?? const {})));
      responseBytes += bytes.length;
      return http.StreamedResponse(
        Stream.value(bytes),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
        contentLength: bytes.length,
        request: request,
      );
    } catch (_) {
      rejected++;
      rethrow;
    }
  }

  Object _payload(String key, Map<String, dynamic> params) => switch (key) {
    'trips' => [
      {
        'id': profileTrip,
        'title': '프로필 여행',
        'start_date': _date,
        'end_date': _date,
        'base_currency': 'KRW',
      },
    ],
    'trip_members' => [
      for (final member in _members.entries)
        {'user_id': member.key, 'role': member.value, 'status': 'accepted'},
    ],
    'rpc/list_trip_member_displays' => [
      for (final (i, id) in _members.keys.indexed) {'id': id, 'name': '동행$i'},
    ],
    'profiles' => {
      'id': profileViewer,
      'email': 'owner@profile.invalid',
      'created_at': _stamp,
      'base_currency': 'KRW',
    },
    'fx' => {'rates': {'KRW': 1, 'JPY': 0.1}},
    'places' || 'photos' || 'schedule_votes' || 'trip_stops' ||
    'personal_itinerary_preferences' ||
    'expense_currency_drafts' => [],
    'schedules' => [
      {
        ..._record,
        'id': 'walk',
        'title': '공원 산책',
        'sort_order': 1,
        'status': 'confirmed',
        'local_start_date': _date,
        'start_at': '${_date}T12:00:00Z',
      },
    ],
    'shopping_items' => [
      {..._record, 'id': 'gift', 'name': '기념 엽서', 'currency': 'KRW'},
    ],
    'rpc/trip_settlement_snapshot' => _snapshot(params),
    'rpc/trip_expense_page' => _page(params),
    'expenses' => [_meal],
    'currency_catalog' => [{'code': 'KRW', 'exponent': 0, 'active': true}],
    'expense_currency_ledger' => [
      {
        ..._ledger,
        'expenses': {'trip_id': profileTrip},
      },
    ],
    'rpc/trip_currency_summary' => [
      {
        'base_currency': 'KRW',
        'confirmed_total_minor': '30000',
        'draft_count': '0',
        'is_complete': true,
      },
    ],
    'rpc/list_curated_destination_countries' => [
      {'iso2': 'JP', 'name_en': 'Japan', 'default_currency': 'JPY'},
    ],
    'rpc/discover_destinations' => _featuredCities(params),
    'rpc/get_my_visit_summary' => {
      'journeyCount': visits,
      'countries': [
        if (visits > 0) {'countryIso2': 'JP', 'visitCount': visits},
      ],
      'cities': [
        for (var i = 0; i < visits; i++)
          {
            'cityId': 'city-$i',
            'countryIso2': 'JP',
            'cityName': _name(i),
            'latitude': _latitude(i),
            'longitude': _longitude(i),
            'visitCount': 1,
          },
      ],
    },
    _ => throw StateError('No profile response for $key'),
  };

  static const _record = {
    'trip_id': profileTrip,
    'created_by': profileViewer,
    'created_at': _stamp,
    'updated_at': _stamp,
  };

  // Synthetic dense catalog, not a copy of the curated production catalog.
  static String _name(int i) => switch (i) {
    0 => '도쿄',
    1 => '요코하마',
    2 => '교토',
    3 => '오사카',
    _ => '도시 $i',
  };
  static double _latitude(int i) => 35.68 + (i % 32) * .001;
  static double _longitude(int i) => 139.69 + (i ~/ 32) * .001;

  Object _featuredCities(Map<String, dynamic> params) {
    if (params.length != 4 ||
        params['p_country_iso2'] != 'JP' ||
        !params.containsKey('p_query') ||
        params['p_query'] != null ||
        !params.containsKey('p_cursor') ||
        params['p_cursor'] != null ||
        params['p_limit'] != 8) {
      throw StateError('Expected initial JP discovery');
    }
    // Keep W1's dense catalog generation; only the named cities are featured.
    final catalog = [
      for (var i = 0; i < 1023; i++)
        {
          'city_id': 'city-$i',
          'country_iso2': 'JP',
          'name': _name(i),
          'name_ascii': 'City $i',
          'latitude': _latitude(i),
          'longitude': _longitude(i),
          'timezone': 'Asia/Tokyo',
          'default_currency': 'JPY',
          'population': 1023 - i,
          'personal_visit_count': 0,
          'next_after_population': 1023 - i,
          'next_after_city_id': 'city-$i',
        },
    ];
    return {
      'rows': [for (final i in const [0, 3, 2, 1]) catalog[i]],
      'next': null,
    };
  }
}

class ProfileCache implements WorkspaceCacheStore, ScheduleSetupStore {
  final _entries = <ViewerWorkspaceKey, TripWorkspace>{};

  @override
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key) async =>
      _entries[key];

  @override
  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  }) async {
    if (isCurrent()) _entries[key] = workspace;
  }

  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {
    _entries.remove(key);
  }

  @override
  Future<bool> isPersonalSetupComplete({
    required String userId,
    required String tripId,
  }) async => userId == profileViewer && tripId == profileTrip;

  @override
  Future<void> setPersonalSetupComplete({
    required String userId,
    required String tripId,
  }) => throw StateError('Read-only profile');
}
