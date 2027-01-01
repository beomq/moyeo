import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/app/text_scale_policy.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../../tool/profile_support/fixture.dart';

const duo = Size(466, 678);
const stamp = '2026-12-01T00:00:00Z';

/// 도쿄의 벽시계 시각에 맞춘 휴대폰의 지금.
DateTime tokyo(int day, int hour, [int minute = 0, int second = 0]) =>
    ZonedScheduleTime.atLocation(
      DateTime.utc(2026, 12, day, hour - 9, minute, second),
      'Asia/Tokyo',
    );

Map<String, Object?> visit(
  int order,
  String? time,
  String title, {
  String day = '2026-12-28',
  String? zone = 'Asia/Tokyo',
  String? place,
  String status = 'confirmed',
}) => {
  'id': 'visit-$order',
  'trip_id': profileTrip,
  'title': title,
  'place_id': place,
  'sort_order': order,
  'status': status,
  'local_start_date': day,
  'local_start_time': time == null ? null : '$time:00',
  'timezone': zone,
  'created_by': profileViewer,
  'created_at': stamp,
  'updated_at': stamp,
};

/// 일정 등록 창이 저장하는 그대로: 적은 숫자에 +09:00을 붙이고 시간대는 없다.
Map<String, Object?> typedVisit(int order, String day, String time, String title) {
  final at = DateTime.parse('${day}T$time:00+09:00').toUtc().toIso8601String();
  return {
    ...visit(order, null, title),
    'start_at': at,
    'end_at': at,
    'local_start_date': null,
    'timezone': null,
  };
}

final fiveVisits = [
  visit(1, '09:30', '아침 식사', place: 'cafe'),
  visit(2, '12:00', '우에노 공원'),
  visit(3, '15:30', '아메요코 시장'),
  visit(4, '18:30', '시부야 스카이 전망대'),
  visit(5, '20:00', '저녁 이자카야'),
];

/// 여행 날짜와 일정, 시계를 정해 여행 화면 전체를 여는 합성 서버.
class HomeServer extends ProfileFixture {
  DateTime now = tokyo(28, 17);
  String start = '2026-12-27';
  String end = '2026-12-29';
  List<Map<String, Object?>> schedules = fiveVisits;
  String role = 'owner';

  /// 머무는 도시: 시간대와 첫날, 마지막 날. 비우면 여행 내내 도쿄다.
  List<(String, String, String)> cities = const [];
  int forecastStatus = 200;
  Completer<void>? holdForecast;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final name = request.url.pathSegments.last;
    final body = _body(name);
    if (body == null) return super.send(request);
    calls.update(name, (count) => count + 1, ifAbsent: () => 1);
    if (name == 'forecast') await holdForecast?.future;
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      name == 'forecast' ? forecastStatus : 200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );
  }

  Object? _body(String name) => switch (name) {
    'trips' => [
      {
        'id': profileTrip,
        'title': '도쿄와 요코하마 겨울 여행',
        'start_date': start,
        'end_date': end,
        'base_currency': 'KRW',
      },
    ],
    'trip_members' => [
      for (final (index, memberRole) in [role, 'editor', 'viewer'].indexed)
        {'user_id': _member(index), 'role': memberRole, 'status': 'accepted'},
    ],
    'list_trip_member_displays' => [
      for (final (index, name) in ['하늘', '바다', '유리'].indexed)
        {'id': _member(index), 'name': name},
    ],
    'schedules' => schedules,
    'places' => [
      {
        'id': 'cafe',
        'trip_id': profileTrip,
        'name': '아침 식사',
        'address': '도쿄 다이토구 우에노 7-1',
        'category': 'cafe',
        'is_wishlist': false,
        'lat': 35.7,
        'lng': 139.7,
      },
    ],
    'trip_stops' => [
      for (final (index, (zone, from, to))
          in (cities.isEmpty ? [('Asia/Tokyo', start, end)] : cities).indexed)
      {
        'id': index == 0 ? 'stop' : 'stop-$index',
        'trip_id': profileTrip,
        'destination_id': 'tokyo',
        'position': index + 1,
        'timezone': zone,
        'visit_kind': 'planned',
        'created_at': stamp,
        'updated_at': stamp,
        'local_start_date': from,
        'local_end_date': to,
        'destination': {
          'id': 'tokyo',
          'scope': 'city',
          'country_iso2': 'JP',
          'city_name': '도쿄',
          'latitude': 35.68,
          'longitude': 139.69,
          'timezone': 'Asia/Tokyo',
          'resolution_source': 'catalog',
          'confirmed_at': stamp,
        },
      },
    ],
    'forecast' => {
      'current_weather': {'temperature': 8, 'weathercode': 0},
      'daily': {
        'time': ['2026-12-27', '2026-12-28', '2026-12-29'],
        'weathercode': [0, 0, 2],
        'temperature_2m_max': [8, 8, 9],
        'temperature_2m_min': [1, 2, 3],
      },
    },
    'KRW' => {
      'rates': {'KRW': 1, 'JPY': 100 / 941.1},
    },
    _ => null,
  };

  static String _member(int index) =>
      '00000000-0000-4000-8000-00000000000${index + 2}';
}

class _UnfinishedSetup implements ScheduleSetupStore {
  @override
  Future<bool> isPersonalSetupComplete({
    required String userId,
    required String tripId,
  }) async => false;

  @override
  Future<void> setPersonalSetupComplete({
    required String userId,
    required String tripId,
  }) => throw StateError('Read-only setup');
}

void homeTest(
  String description,
  Future<void> Function(WidgetTester tester, HomeServer server) body,
) => testWidgets(description, (tester) async {
  final server = (await tester.runAsync(() async => HomeServer()))!;
  addTearDown(server.dispose);
  await http.runWithClient(() => body(tester, server), () => server);
  expect(server.rejected, 0);
});

Future<void> openHome(
  WidgetTester tester,
  HomeServer server, {
  Size size = duo,
  double scale = 1,
  bool dark = false,
  bool settle = true,
  Widget home = const TripWorkspaceScreen(tripId: profileTrip),
  StateProvider<WorkspaceViewerIdentity>? viewer,
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final inset = switch (size.width) {
    466 || 951 => const FakeViewPadding(right: 84, bottom: 34),
    320 => FakeViewPadding.zero,
    _ => const FakeViewPadding(top: 47, bottom: 34),
  };
  tester.view.padding = inset;
  tester.view.viewPadding = inset;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (viewer == null)
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: profileViewer, generation: 1),
          )
        else
          currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
        currentUserProvider.overrideWithValue(
          const User(
            id: profileViewer,
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: stamp,
          ),
        ),
        workspaceCacheStoreProvider.overrideWithValue(server.cache),
        scheduleSetupStoreProvider.overrideWith(
          (_) async => _UnfinishedSetup(),
        ),
        scheduleClockProvider.overrideWithValue(() => server.now),
        weatherNowProvider.overrideWithValue(server.now),
        weatherHttpClientProvider.overrideWithValue(server),
        ...overrides,
      ],
      child: RepaintBoundary(
        key: const Key('home-capture'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: (dark ? darkTheme : lightTheme).copyWith(
            platform: TargetPlatform.iOS,
          ),
          builder: (context, child) => applyAppTextScale(context, child!),
          home: home,
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump();
    }
  }
}
