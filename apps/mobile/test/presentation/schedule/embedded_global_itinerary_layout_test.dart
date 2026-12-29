import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/global_itinerary/screens/global_itinerary_screen.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_tab.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../support/golden_fonts.dart';

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('선택한 날짜별 보기의 라이트 모드 글자색을 유지한다', (tester) async {
    await _pumpDaySchedule(tester, const Size(320, 568), ThemeMode.light);

    final label = tester.widget<RichText>(
      find.descendant(of: find.text('날짜별'), matching: find.byType(RichText)),
    );
    expect(label.text.style?.color, const Color(0xFF1A1A2C));
  });

  testWidgets(
    'embedded itinerary uses one header, one compact filter bar, and scrolls',
    (tester) async {
      await _pumpOpenedItinerary(tester, const Size(320, 568), ThemeMode.light);

      expect(find.text('여행 전체 흐름'), findsOneWidget);
      expect(find.text('날짜별'), findsOneWidget);
      expect(find.text('도시별'), findsOneWidget);
      expect(find.byTooltip('일별 일정으로 돌아가기'), findsNothing);
      expect(find.byTooltip('일정 설정'), findsNothing);
      expect(find.byTooltip('장소 검색'), findsOneWidget);
      expect(find.byTooltip('일정 추가'), findsOneWidget);
      expect(find.byKey(const Key('global-itinerary-filters')), findsOneWidget);
      expect(
        tester
            .getSize(find.byKey(const Key('global-itinerary-filters')))
            .height,
        AppChip.minInteractiveSize,
      );
      expect(
        tester.getSize(find.widgetWithText(AppChip, '전체 일정')).height,
        greaterThanOrEqualTo(AppChip.minInteractiveSize),
      );

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('date view leaves setup prompts to the dashboard', (
    tester,
  ) async {
    await _pumpDaySchedule(
      tester,
      const Size(390, 844),
      ThemeMode.light,
      setupIncomplete: true,
    );
    expect(
      find.byKey(const Key('schedule-trip-management-prompt')),
      findsNothing,
    );
    expect(find.byKey(const Key('schedule-route-editor')), findsNothing);
    expect(find.byKey(const Key('schedule-personal-itinerary')), findsNothing);
    expect(find.text('일별 일정'), findsNothing);
    expect(find.text('날짜별'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(TripScheduleTab),
      matchesGoldenFile('goldens/day_schedule_onboarding_390x844_light.png'),
    );

    await _pumpDaySchedule(tester, const Size(320, 568), ThemeMode.light);
    expect(
      find.byKey(const Key('schedule-trip-management-prompt')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('schedule date and city views never request weather', (
    tester,
  ) async {
    final requestedStops = <WeatherStopOption>[];
    await _pumpDaySchedule(
      tester,
      const Size(390, 844),
      ThemeMode.light,
      weatherLoader: (stop, _) async {
        requestedStops.add(stop);
        return StopWeatherForecast.unavailable('unexpected schedule request');
      },
    );
    await tester.pumpAndSettle();
    expect(requestedStops, isEmpty);

    await tester.tap(find.text('도시별'));
    await tester.pumpAndSettle();
    expect(requestedStops, isEmpty);
    expect(find.byKey(const Key('schedule-day-weather')), findsNothing);
    expect(find.byKey(const Key('schedule-city-weather')), findsNothing);
  });

  testWidgets(
    'accepted viewer keeps self-date entry without shared management',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_viewer),
            currentUserTripWorkspaceProvider.overrideWith(_ViewerWorkspace.new),
            globalItineraryControllerProvider.overrideWith(
              _LoadedItinerary.new,
            ),
            scheduleSetupControllerProvider.overrideWith(_CompleteSetup.new),
            stopWeatherForecastLoaderProvider.overrideWithValue(
              (_, __) async => StopWeatherForecast.unavailable('test'),
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const Scaffold(
              body: TripScheduleTab(workspace: _viewerWorkspace),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('schedule-personal-dates')), findsOneWidget);
      expect(find.text('내 참여 날짜'), findsOneWidget);
      expect(find.byKey(const Key('schedule-trip-management')), findsNothing);

      tester.view.physicalSize = const Size(768, 1024);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('schedule-personal-dates')),
          matching: find.text('내 참여 날짜'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('schedule-trip-management')), findsNothing);
    },
  );

  testWidgets('embedded itinerary keeps viewer editing actions gated', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_viewer),
          currentUserTripWorkspaceProvider.overrideWith(_ViewerWorkspace.new),
          globalItineraryControllerProvider.overrideWith(_LoadedItinerary.new),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: GlobalItineraryScreen(
              tripId: 'trip',
              embedded: true,
              onBackRequested: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('장소 검색'), findsOneWidget);
    expect(find.byTooltip('일정 편집'), findsNothing);
    expect(find.byTooltip('일정으로 확정'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final fixture in const [
    (Size(320, 568), ThemeMode.light, '320x568_light'),
    (Size(320, 568), ThemeMode.dark, '320x568_dark'),
    (Size(768, 1024), ThemeMode.light, '768x1024_light'),
    (Size(768, 1024), ThemeMode.dark, '768x1024_dark'),
  ]) {
    testWidgets(
      'renders the day schedule header on phone and tablet ${fixture.$3}',
      (tester) async {
        await _pumpDaySchedule(tester, fixture.$1, fixture.$2);
        final title = fixture.$1.width == 768 ? '시간별 타임라인' : '일별 일정';
        expect(find.text(title), findsNothing);
        expect(find.text('날짜별'), findsOneWidget);
        expect(find.text('도시별'), findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        expect(tester.takeException(), isNull, reason: fixture.$3);
        await expectLater(
          find.byType(TripScheduleTab),
          matchesGoldenFile('goldens/day_schedule_header_${fixture.$3}.png'),
        );
      },
    );
  }

  for (final fixture in const [
    (Size(320, 568), ThemeMode.light, '320x568_light'),
    (Size(320, 568), ThemeMode.dark, '320x568_dark'),
    (Size(390, 844), ThemeMode.light, '390x844_light'),
    (Size(390, 844), ThemeMode.dark, '390x844_dark'),
    (Size(768, 1024), ThemeMode.light, '768x1024_light'),
    (Size(768, 1024), ThemeMode.dark, '768x1024_dark'),
  ]) {
    testWidgets(
      'renders the opened itinerary on phones and tablet in both themes ${fixture.$3}',
      (tester) async {
        await _pumpOpenedItinerary(tester, fixture.$1, fixture.$2);
        expect(find.text('밀라노 대성당'), findsOneWidget);
        expect(find.byIcon(Icons.search), findsOneWidget);
        expect(tester.takeException(), isNull, reason: fixture.$3);
        await expectLater(
          find.byType(TripScheduleTab),
          matchesGoldenFile('goldens/embedded_itinerary_${fixture.$3}.png'),
        );
      },
    );
  }
}

Future<void> _pumpOpenedItinerary(
  WidgetTester tester,
  Size size,
  ThemeMode themeMode,
) async {
  await _pumpDaySchedule(tester, size, themeMode);
  await tester.tap(find.text('도시별'));
  await tester.pump();
}

void _setViewport(WidgetTester tester, Size size) {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
}

Future<void> _pumpDaySchedule(
  WidgetTester tester,
  Size size,
  ThemeMode themeMode, {
  bool setupIncomplete = false,
  StopWeatherForecastLoader? weatherLoader,
}) async {
  _setViewport(tester, size);
  final schedule = GlobalKey<TripScheduleTabState>();
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(_owner),
        currentUserTripWorkspaceProvider.overrideWith(_Workspace.new),
        globalItineraryControllerProvider.overrideWith(_LoadedItinerary.new),
        scheduleSetupControllerProvider.overrideWith(
          setupIncomplete ? _IncompleteSetup.new : _CompleteSetup.new,
        ),
        scheduleClockProvider.overrideWithValue(() => DateTime(2026, 6, 1)),
        stopWeatherForecastLoaderProvider.overrideWithValue(
          weatherLoader ??
              (_, __) async => StopWeatherForecast.unavailable('test'),
        ),
      ],
      child: MaterialApp(
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: themeMode,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: const EdgeInsets.only(top: 24),
          ),
          child: Scaffold(
            bottomNavigationBar: ScheduleAddRow.forWorkspace(
              _workspace,
              _owner.id,
              schedule,
            ),
            body: TripScheduleTab(key: schedule, workspace: _workspace),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

class _IncompleteSetup extends ScheduleSetupController {
  @override
  ScheduleSetupState build(String tripId) => const ScheduleSetupState(
    cityPeriodComplete: false,
    personalComplete: false,
  );
}

class _CompleteSetup extends ScheduleSetupController {
  @override
  ScheduleSetupState build(String tripId) => const ScheduleSetupState(
    cityPeriodComplete: true,
    personalComplete: true,
  );
}

class _LoadedItinerary extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) => const GlobalItineraryState(
    stops: [_milan, _zurich],
    schedules: _globalSchedules,
  );
}

class _Workspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);
}

class _ViewerWorkspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_viewerWorkspace);
}

const _owner = User(
  id: 'owner',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-06-01T00:00:00Z',
);

const _viewer = User(
  id: 'viewer',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-06-01T00:00:00Z',
);

const _viewerWorkspace = TripWorkspace(
  trip: Trip(
    id: 'trip',
    title: '이탈리아와 스위스',
    startDate: '2026-06-04',
    endDate: '2026-06-08',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'viewer', name: '게스트', role: 'viewer', status: 'active'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [
    Photo(
      id: 'viewer-loaded',
      tripId: 'trip',
      storagePath: 'viewer-loaded',
      uploadedBy: 'viewer',
      uploadedAt: 'now',
      lat: null,
      lng: null,
      takenAt: null,
      displayUrl: '',
      thumbnailUrl: '',
    ),
  ],
  scheduleVotes: [],
  shoppingItems: [],
);

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip',
    title: '이탈리아와 스위스',
    startDate: '2026-06-04',
    endDate: '2026-06-08',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'owner', name: '여행장', role: 'owner', status: 'active'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [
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
  scheduleVotes: [],
  shoppingItems: [],
);

const _milan = TripStop(
  id: 'milan',
  tripId: 'trip',
  destinationId: 'destination-milan',
  position: 0,
  localStartDate: '2026-06-04',
  localEndDate: '2026-06-06',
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

const _zurich = TripStop(
  id: 'zurich',
  tripId: 'trip',
  destinationId: 'destination-zurich',
  position: 1,
  localStartDate: '2026-06-07',
  localEndDate: '2026-06-08',
  timezone: 'Europe/Zurich',
  visitKind: 'planned',
  createdBy: 'owner',
  createdAt: 'now',
  updatedAt: 'now',
  destination: DestinationIdentity(
    id: 'destination-zurich',
    scope: 'city',
    cityId: 'city-zurich',
    countryIso2: 'CH',
    admin1Code: null,
    admin1Name: null,
    cityName: '취리히',
    latitude: null,
    longitude: null,
    timezone: 'Europe/Zurich',
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'owner',
    confirmedAt: 'now',
  ),
);

const _globalSchedules = [
  GlobalSchedule(
    id: 'duomo',
    tripId: 'trip',
    placeId: null,
    title: '밀라노 대성당',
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
    localStartDate: '2026-06-04',
    localStartTime: '10:00',
    timezone: 'Europe/Rome',
    localEndDate: null,
    localEndTime: null,
    endTimezone: null,
    votes: [],
  ),
  GlobalSchedule(
    id: 'train',
    tripId: 'trip',
    placeId: null,
    title: '취리히행 열차',
    description: '{"category":"이동"}',
    startAt: null,
    endAt: null,
    sortOrder: 2,
    createdBy: 'owner',
    createdAt: 'now',
    updatedAt: 'now',
    status: 'confirmed',
    stopId: null,
    departureStopId: 'milan',
    arrivalStopId: 'zurich',
    localStartDate: '2026-06-07',
    localStartTime: '08:10',
    timezone: 'Europe/Rome',
    localEndDate: null,
    localEndTime: null,
    endTimezone: 'Europe/Zurich',
    votes: [],
  ),
  GlobalSchedule(
    id: 'lake',
    tripId: 'trip',
    placeId: null,
    title: '취리히 호수 산책',
    description: '{"category":"산책"}',
    startAt: null,
    endAt: null,
    sortOrder: 3,
    createdBy: 'owner',
    createdAt: 'now',
    updatedAt: 'now',
    status: 'wishlist',
    stopId: 'zurich',
    departureStopId: null,
    arrivalStopId: null,
    localStartDate: null,
    localStartTime: null,
    timezone: null,
    localEndDate: null,
    localEndTime: null,
    endTimezone: null,
    votes: [],
  ),
];
