import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_tab.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() async {
    await sl.reset();
    sl.registerSingleton<TripRepository>(_NoopTripRepository());
    _freshWorkspace = _workspaceForDate('2026-06-04');
    _workspaceLoadCount = 0;
    _workspaceLoader = () async => Result.success(_freshWorkspace);
  });

  tearDown(() => sl.reset());

  testWidgets(
    'returning from an embedded itinerary mutation reloads legacy day schedules',
    (tester) async {
      final initialWorkspace = _workspaceForDate('2026-06-04');
      final gateway = _itineraryGateway(
        onSave: (date) => _freshWorkspace = _workspaceForDate(date),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_owner),
            currentUserTripWorkspaceProvider.overrideWith(
              _RefreshingWorkspaceViewModel.new,
            ),
            globalItineraryGatewayProvider.overrideWithValue(gateway),
            scheduleSetupControllerProvider.overrideWith(
              _CompleteScheduleSetup.new,
            ),
            stopWeatherForecastLoaderProvider.overrideWithValue(
              (_, __) async => StopWeatherForecast.unavailable('test'),
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: Scaffold(body: TripScheduleTab(workspace: initialWorkspace)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('박물관'), findsOneWidget);
      await tester.tap(find.text('도시별'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('일정 편집'));
      await tester.pumpAndSettle();

      final startDateField = find.widgetWithText(TextField, '2026-06-04');
      expect(startDateField, findsOneWidget);
      await tester.enterText(startDateField, '2026-06-05');
      await tester.ensureVisible(find.text('변경 저장'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('변경 저장'));
      await tester.pumpAndSettle();
      expect(_freshWorkspace.schedules.single.localStartDate, '2026-06-05');

      await tester.tap(find.text('날짜별'));
      await tester.pumpAndSettle();

      expect(_workspaceLoadCount, 1);
      await tester.tap(
        find.descendant(
          of: find.byType(ScheduleDateSelector),
          matching: find.text('5'),
        ),
      );
      await tester.pump();
      expect(find.text('박물관'), findsOneWidget);
    },
  );

  testWidgets(
    'same-page view toggle retains the selected day while refreshing',
    (tester) async {
      final refresh = Completer<Result<TripWorkspace, Exception>>();
      _workspaceLoader = () => refresh.future;
      await _pumpTab(tester);

      await tester.tap(
        find.descendant(
          of: find.byType(ScheduleDateSelector),
          matching: find.text('5'),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('도시별'));
      await tester.pump();

      expect(find.text('여행 전체 흐름'), findsOneWidget);
      expect(find.byTooltip('일별 일정으로 돌아가기'), findsNothing);
      expect(find.text('날짜별'), findsOneWidget);

      await tester.tap(find.text('날짜별'));
      await tester.pump();
      expect(_workspaceLoadCount, 1);
      expect(find.text('5'), findsWidgets);
      expect(find.text('도시별'), findsOneWidget);

      refresh.complete(Result.success(_freshWorkspace));
      await tester.pumpAndSettle();
    },
  );
}

Future<void> _pumpTab(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(_owner),
        currentUserTripWorkspaceProvider.overrideWith(
          _RefreshingWorkspaceViewModel.new,
        ),
        globalItineraryGatewayProvider.overrideWithValue(
          _itineraryGateway(onSave: (_) {}),
        ),
        scheduleSetupControllerProvider.overrideWith(
          _CompleteScheduleSetup.new,
        ),
        stopWeatherForecastLoaderProvider.overrideWithValue(
          (_, __) async => StopWeatherForecast.unavailable('test'),
        ),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: TripScheduleTab(workspace: _workspaceForDate('2026-06-04')),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

var _workspaceLoadCount = 0;
late TripWorkspace _freshWorkspace;
late Future<Result<TripWorkspace, Exception>> Function() _workspaceLoader;

class _CompleteScheduleSetup extends ScheduleSetupController {
  @override
  ScheduleSetupState build(String tripId) => const ScheduleSetupState(
    cityPeriodComplete: true,
    personalComplete: true,
  );
}

class _RefreshingWorkspaceViewModel extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      TripWorkspaceState.success(_workspaceForDate('2026-06-04'));

  @override
  Future<Result<TripWorkspace, Exception>> refreshSections(
    Set<WorkspaceSection> sections, {
    bool afterWrite = false,
  }) async {
    expect(sections, {WorkspaceSection.schedules, WorkspaceSection.votes});
    expect(afterWrite, isFalse);
    _workspaceLoadCount += 1;
    final result = await _workspaceLoader();
    result.when(
      success: (workspace) => state = TripWorkspaceState.success(workspace),
      failure: (_) {},
    );
    return result;
  }
}

class _NoopTripRepository implements TripRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

GlobalItineraryGateway _itineraryGateway({
  required void Function(String date) onSave,
}) {
  final initial = _globalSchedule('2026-06-04');
  return GlobalItineraryGateway(
    listStops: (_) async => Result.success([_stop]),
    listSchedules: (_) async => Result.success([initial]),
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
        }) async => Result.success(initial),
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
    saveScheduleContext: ({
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
    }) async {
      final saved = _globalSchedule(localStartDate!);
      onSave(localStartDate);
      return Result.success(saved);
    },
    searchGooglePlaces:
        ({
          required query,
          maxResultCount = 5,
          searchKind = 'place',
          required context,
        }) async => const Result.success([]),
    listStopAttendance: (_) async => const Result.success([]),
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
    listScheduleAttendance: (_) async => const Result.success([]),
    setMyScheduleAttendance:
        ({required scheduleId, required status}) => throw UnimplementedError(),
  );
}

TripWorkspace _workspaceForDate(String date) => TripWorkspace(
  trip: const Trip(
    id: 'trip',
    title: '유럽 여행',
    startDate: '2026-06-04',
    endDate: '2026-06-05',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: const [
    TripMember(id: 'owner', name: '여행장', role: 'owner', status: 'active'),
  ],
  places: const [],
  schedules: [
    ScheduleItem(
      id: 'museum',
      tripId: 'trip',
      title: '박물관',
      description: '{"category":"관광"}',
      startAt: null,
      endAt: null,
      sortOrder: 1,
      createdBy: 'owner',
      status: 'confirmed',
      stopId: 'milan',
      localStartDate: date,
      timezone: 'Europe/Rome',
    ),
  ],
  expenses: const [],
  photos: const [
    Photo(
      id: 'loaded',
      tripId: 'trip',
      storagePath: 'loaded',
      uploadedBy: 'owner',
      uploadedAt: 'now',
      lat: null,
      lng: null,
      takenAt: null,
      displayUrl: '',
      thumbnailUrl: '',
    ),
  ],
  scheduleVotes: const [],
  shoppingItems: const [],
);

GlobalSchedule _globalSchedule(String date) => GlobalSchedule(
  id: 'museum',
  tripId: 'trip',
  placeId: null,
  title: '박물관',
  description: '{"category":"관광"}',
  startAt: null,
  endAt: null,
  sortOrder: 1,
  createdBy: 'owner',
  createdAt: 'now',
  updatedAt: 'now',
  status: 'confirmed',
  stopId: 'milan',
  departureStopId: null,
  arrivalStopId: null,
  localStartDate: date,
  localStartTime: null,
  timezone: 'Europe/Rome',
  localEndDate: null,
  localEndTime: null,
  endTimezone: null,
  votes: const [],
);

const _stop = TripStop(
  id: 'milan',
  tripId: 'trip',
  destinationId: 'destination-milan',
  position: 0,
  localStartDate: '2026-06-04',
  localEndDate: '2026-06-05',
  timezone: 'Europe/Rome',
  visitKind: 'planned',
  createdBy: 'owner',
  createdAt: 'now',
  updatedAt: 'now',
  destination: DestinationIdentity(
    id: 'destination-milan',
    scope: 'city',
    cityId: 'city-milan',
    countryIso2: 'IT',
    admin1Code: null,
    admin1Name: null,
    cityName: '밀라노',
    latitude: null,
    longitude: null,
    timezone: 'Europe/Rome',
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'owner',
    confirmedAt: 'now',
  ),
);

const _owner = User(
  id: 'owner',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-06-01T00:00:00Z',
);
