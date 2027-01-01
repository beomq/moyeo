import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/app/global_trip_routes.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'normal attendance route loads accepted owner workspace as editable',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      final fontLoader = FontLoader('SUIT')
        ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'));
      await fontLoader.load();
      final fixture = _RouteFixture(
        member: const TripMember(
          id: 'owner',
          name: '여행장',
          role: 'owner',
          status: 'accepted',
        ),
      );

      await fixture.pump(tester);

      expect(
        find.text('보기 전용 사용자 또는 여행 멤버가 아닌 사용자는 참석 정보를 변경할 수 없습니다.'),
        findsNothing,
      );
      expect(find.text('여행 일정과 같아요'), findsOneWidget);
      expect(find.text('날짜 직접 선택'), findsOneWidget);
      expect(find.text('상해'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('personal date calendar is bounded to the trip range', (
    tester,
  ) async {
    final fixture = _RouteFixture(
      member: const TripMember(
        id: 'owner',
        name: '여행장',
        role: 'owner',
        status: 'accepted',
      ),
    );
    await fixture.pump(tester);

    await tester.tap(find.text('날짜 직접 선택'));
    await tester.pumpAndSettle();

    final picker = tester.widget<DateRangePickerDialog>(
      find.byType(DateRangePickerDialog),
    );
    expect(picker.firstDate, DateTime(2026, 9, 17));
    expect(picker.lastDate, DateTime(2026, 9, 25));
  });

  testWidgets(
    'accepted viewer edits own dates while nonmember stays read-only',
    (tester) async {
      final viewer = _RouteFixture(
        member: const TripMember(
          id: 'owner',
          name: '보기 멤버',
          role: 'viewer',
          status: 'accepted',
        ),
      );
      await viewer.pump(tester);
      expect(find.text('여행에 참여 중인 본인만 내 날짜를 변경할 수 있어요.'), findsNothing);

      final nonmember = _RouteFixture(member: null);
      await nonmember.pump(tester);
      expect(find.text('여행에 참여 중인 본인만 내 날짜를 변경할 수 있어요.'), findsOneWidget);
    },
  );
}

final class _RouteFixture {
  _RouteFixture({required this.member});

  final TripMember? member;
  final workspaceLoaded = Completer<void>();
  final attendanceLoaded = Completer<void>();

  Future<void> pump(WidgetTester tester) async {
    final repository = _WorkspaceRepository(
      workspace: _workspace(member),
      loaded: workspaceLoaded,
    );
    final router = GoRouter(
      initialLocation: '/trips/trip/attendance',
      routes: [
        GoRoute(
          path: '/trips/:tripId',
          builder: (_, _) => const SizedBox.shrink(),
          routes: tripGlobalFeatureRoutes(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_owner),
          workspaceCacheCleanerProvider.overrideWithValue(
            const _NoopCacheCleaner(),
          ),
          workspaceCacheStoreProvider.overrideWithValue(const _EmptyCache()),
          tripRepositoryProvider.overrideWithValue(repository),
          globalItineraryGatewayProvider.overrideWithValue(
            _gateway(attendanceLoaded),
          ),
        ],
        child: MaterialApp.router(
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: ThemeMode.dark,
          routerConfig: router,
        ),
      ),
    );
    await Future.wait([
      workspaceLoaded.future,
      attendanceLoaded.future,
    ]).timeout(const Duration(seconds: 2));
    await tester.pump();
  }
}

const _owner = User(
  id: 'owner',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-09-12T00:00:00Z',
);

TripWorkspace _workspace(TripMember? member) => TripWorkspace(
  trip: const Trip(
    id: 'trip',
    title: '상해',
    startDate: '2026-09-17',
    endDate: '2026-09-25',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [if (member != null) member],
  places: const [],
  schedules: const [],
  expenses: const [],
  photos: const [],
  scheduleVotes: const [],
  shoppingItems: const [],
);

const _stop = TripStop(
  id: 'shanghai',
  tripId: 'trip',
  destinationId: 'destination-shanghai',
  position: 0,
  localStartDate: '2026-09-17',
  localEndDate: '2026-09-21',
  timezone: 'Asia/Shanghai',
  visitKind: 'planned',
  createdBy: 'owner',
  createdAt: 'now',
  updatedAt: 'now',
  destination: null,
);

final class _WorkspaceRepository implements TripRepository {
  const _WorkspaceRepository({required this.workspace, required this.loaded});

  final TripWorkspace workspace;
  final Completer<void> loaded;

  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) async {
    if (!loaded.isCompleted) loaded.complete();
    return Result.success(workspace);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _EmptyCache implements WorkspaceCacheStore {
  const _EmptyCache();

  @override
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key) async =>
      null;

  @override
  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  }) async {}

  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {}
}

final class _NoopCacheCleaner implements WorkspaceCacheCleaner {
  const _NoopCacheCleaner();

  @override
  Future<void> clearLegacyCaches() async {}

  @override
  Future<void> clearViewerCaches(String userId) async {}
}

GlobalItineraryGateway _gateway(Completer<void> attendanceLoaded) =>
    GlobalItineraryGateway(
      listStops: (_) async => const Result.success([_stop]),
      listSchedules: (_) async => const Result.success(<GlobalSchedule>[]),
      getMyPersonalItinerary: (_) async {
        if (!attendanceLoaded.isCompleted) attendanceLoaded.complete();
        return const Result.success(null);
      },
      listStopAttendance: (_) async => const Result.success([]),
      listScheduleAttendance: (_) async => const Result.success([]),
      createSchedule:
          ({
            required scheduleId,
            required tripId,
            required title,
            required description,
            required sortOrder,
            required status,
            required placeId,
            stopId,
            departureStopId,
            arrivalStopId,
            required localStartDate,
            required localStartTime,
            required timezone,
            required localEndDate,
            required localEndTime,
            required endTimezone,
          }) => throw UnimplementedError(),
      createPlace:
          ({
            required placeId,
            required tripId,
            required name,
            required address,
            required latitude,
            required longitude,
            required category,
            required memo,
            required destinationId,
            required provider,
            required providerPlaceId,
          }) => throw UnimplementedError(),
      saveScheduleContext:
          ({
            required scheduleId,
            required tripId,
            stopId,
            departureStopId,
            arrivalStopId,
            required localStartDate,
            required localStartTime,
            required timezone,
            required localEndDate,
            required localEndTime,
            required endTimezone,
            required status,
          }) => throw UnimplementedError(),
      searchGooglePlaces:
          ({
            required query,
            maxResultCount = 5,
            searchKind = 'place',
            required context,
          }) => throw UnimplementedError(),
      setMyStopAttendance:
          ({
            required stopId,
            required status,
            required joinLocalDate,
            required joinLocalTime,
            required leaveLocalDate,
            required leaveLocalTime,
            required timezone,
          }) => throw UnimplementedError(),
      setMyScheduleAttendance:
          ({required scheduleId, required status}) =>
              throw UnimplementedError(),
    );
