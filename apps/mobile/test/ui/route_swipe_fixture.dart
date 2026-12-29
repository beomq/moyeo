import 'dart:async';
import 'dart:convert';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/app/app_router.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/notification_repository.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthState, Session, User;
import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../presentation/global_trip/fake_global_trip_gateway.dart';
import 'package:moyeo/core/util/push_installation.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'touch_size_fixture.dart';

class _RouteServer extends TouchServer {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final name = request.url.pathSegments.last;
    if (name == 'personal_visit_journeys' || name == 'place_ratings') {
      return http.StreamedResponse(
        Stream.value('[ ]'.codeUnits),
        200,
        request: request,
        headers: const {'content-type': 'application/json'},
      );
    }
    final response = await super.send(request);
    if (name == 'move_trip_schedule') {
      final days = (lastWrite as Map)['p_ordered_days'] as Map;
      final rows = [
        for (final day in days.keys)
          for (final (i, id) in (days[day] as List).indexed)
            {
              'id': id,
              'trip_id': profileTrip,
              'sort_order': i + 1,
              'local_start_date': day,
              'local_end_date': null,
              'start_at': null,
              'end_at': null,
            },
      ];
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(rows))),
        200,
        request: request,
        headers: response.headers,
      );
    }
    if (name != 'trip_expense_page' && name != 'expenses') return response;
    final body = (await response.stream.bytesToString()).replaceAll(
      '2026-07-16',
      '2026-12-28',
    );
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}

class _Pending implements PendingInviteStore {
  @override
  String? get token => null;
  @override
  Future<Result<bool, Exception>> clear() async => const Result.success(true);
  @override
  Future<Result<bool, Exception>> clearIfMatches(String token) async =>
      const Result.success(false);
  @override
  Future<Result<bool, Exception>> remember(String token) async =>
      const Result.success(true);
}

class _SignedIn extends Fake implements AuthRepository {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  Session? get currentSession => Session(
    accessToken: 'x',
    tokenType: 'bearer',
    user: const User(
      id: profileViewer,
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: stamp,
    ),
  );
}

class _NoPush extends Fake implements PushSubscriptions {
  @override
  String? get current => profileViewer;
}

class _Inbox extends Fake implements NotificationRepository {
  @override
  Future<int> unread(String user) async => 0;
  @override
  Future<List<NotificationItem>> page(
    String user,
    NotificationItem? after,
  ) async => const [];
}

GoRouter swipeRouter() {
  final router = buildAppRouter(
    _SignedIn(),
    pendingInviteStore: _Pending(),
    tripsBuilder: (_) => const Scaffold(body: Text('여행 목록')),
  );
  addTearDown(router.dispose);
  return router;
}

Future<void> onRoute(
  WidgetTester t, {
  required bool android,
  required String path,
  required Future<void> Function(GoRouter, TouchServer) body,
}) async {
  final server = (await t.runAsync(() async => _RouteServer()))!;
  addTearDown(server.dispose);
  if (path.contains('/schedule/add')) server.start = '2026-12-20';
  sl.registerSingleton<NotificationRepository>(_Inbox());
  addTearDown(() => sl.unregister<NotificationRepository>());
  final push = PushNotificationHelper(_NoPush(), null);
  sl.registerSingleton<PushNotificationHelper>(push);
  addTearDown(() async {
    await sl.unregister<PushNotificationHelper>();
    unawaited(push.dispose());
  });
  final router = swipeRouter();
  await http.runWithClient(() async {
    await openHome(
      t,
      server,
      size: const Size(390, 844),
      settle: false,
      home: Builder(
        builder:
            (context) => Theme(
              data: Theme.of(context).copyWith(
                platform: android ? TargetPlatform.android : TargetPlatform.iOS,
              ),
              child: Router.withConfig(config: router),
            ),
      ),
      overrides: [
        globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
        if (path == '/visits/map') ...[
          worldGeometryRepositoryProvider.overrideWithValue(_Geometry()),
          visitMapGatewayProvider.overrideWithValue(
            VisitMapGateway(
              getSummary:
                  () async => const Result.success(
                    PersonalVisitSummary(
                      journeyCount: 1,
                      countries: [
                        PersonalVisitCountrySummary(
                          countryIso2: 'JP',
                          visitCount: 1,
                        ),
                      ],
                      cities: [],
                    ),
                  ),
              listCountries: () async => const Result.success([]),
              listAllDestinations: () async => const Result.success([]),
            ),
          ),
        ],
      ],
    );
    await body(router, server);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  }, () => server);
}

class _Geometry extends WorldGeometryRepository {
  @override
  Future<Result<List<WorldCountryGeometry>, Exception>> loadCountries() async =>
      const Result.success([
        WorldCountryGeometry(
          iso2: 'JP',
          name: 'Japan',
          polygons: [
            [
              [
                WorldCoordinate(130, 30),
                WorldCoordinate(140, 30),
                WorldCoordinate(140, 40),
                WorldCoordinate(130, 40),
                WorldCoordinate(130, 30),
              ],
            ],
          ],
        ),
      ]);
}
