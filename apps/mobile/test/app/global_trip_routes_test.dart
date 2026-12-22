import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/app/global_trip_routes.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_controller.dart';
import 'package:moyeo/presentation/personal_history/legacy_quick_visit_organizer_controller.dart';
import 'package:moyeo/presentation/personal_history/legacy_quick_visit_organizer_screen.dart';
import 'package:moyeo/presentation/personal_history/manual_visit_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:moyeo/presentation/personal_history/quick_visit_controller.dart';
import 'package:moyeo/presentation/personal_history/quick_visit_screen.dart';
import '../presentation/global_trip/fake_global_trip_gateway.dart';

void main() {
  testWidgets('quick route only offers catalog cities and rejects excess IDs', (
    tester,
  ) async {
    await _pumpNavigation(tester, launchPath: '/visits/new/quick');
    await tester.tap(find.byKey(const ValueKey('launch-visit-flow')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('도시 선택'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('다른 방식으로 목적지 추가'), findsNothing);
    await tester.tap(find.text('Zurich'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('city-picker-submit')));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(QuickVisitScreen)),
    );
    final controller = scope.read(quickVisitControllerProvider.notifier);
    expect(
      scope.read(quickVisitControllerProvider).rows.single.destination.cityId,
      'zurich',
    );
    final hundred = [
      for (var i = 0; i < 100; i++)
        PersonalHistoryDestinationSelection(
          countryIso2: 'IT',
          countryName: '이탈리아',
          cityId: 'city-$i',
        ),
    ];
    controller.setDestinations([...hundred, hundred.first]);
    expect(scope.read(quickVisitControllerProvider).rows, hasLength(100));
    controller.setDestinations([_destination, ...hundred]);
    final draft = scope.read(quickVisitControllerProvider);
    expect(
      draft.rows.map((row) => row.destination.cityId),
      hundred.map((d) => d.cityId),
    );
    expect(draft.validationMessage, contains('100'));
  });
  test('global feature routes match their intended screens and identities', () {
    // Given the same root and workspace composition used by the application.
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
        ...globalTripRoutes(),
        GoRoute(
          path: '/trips/:tripId',
          builder: (_, _) => const SizedBox.shrink(),
          routes: tripGlobalFeatureRoutes(),
        ),
      ],
    );
    addTearDown(router.dispose);
    final expected = {
      '/global-trips/new': 'global-trip-create',
      '/visits': 'personal-history',
      '/visits/new': 'past-travel-mode',
      '/visits/new/quick': 'quick-visit-create',
      '/visits/new/detailed': 'detailed-visit-bulk-create',
      '/visits/quick/organize': 'legacy-quick-visit-organize',
      '/visits/quick/city-1': 'quick-visit-edit',
      '/visits/quick/city-1/date': 'quick-visit-convert',
      '/visits/edit/journey-1': 'manual-visit-edit',
      '/visits/map': 'personal-visit-map',
      '/visits/country/CH': 'personal-visit-country',
      '/visits/share': 'personal-visit-share',
      '/trips/trip-1/route': 'trip-route-editor',
      '/trips/trip-1/itinerary': 'global-itinerary',
      '/trips/trip-1/attendance': 'partial-attendance',
      '/trips/trip-1/visits/import': 'confirmed-visit-import',
    };

    // When each actual feature location is resolved.
    for (final entry in expected.entries) {
      final match = router.configuration.findMatch(Uri.parse(entry.key));

      // Then it reaches the intended named route, preserving path identity.
      expect(match.isError, isFalse, reason: entry.key);
      expect(
        match.matches.last.route,
        isA<GoRoute>().having((route) => route.name, 'name', entry.value),
      );
      if (entry.key.contains('/trip-1/')) {
        expect(match.pathParameters['tripId'], 'trip-1');
      }
      if (entry.key.contains('/journey-1')) {
        expect(match.pathParameters['journeyId'], 'journey-1');
      }
      if (entry.key.contains('/city-1')) {
        expect(match.pathParameters['cityId'], 'city-1');
      }
    }
  });

  testWidgets('successful quick add returns through mode to its caller', (
    tester,
  ) async {
    final router = await _pumpNavigation(tester, launchPath: '/visits/new');

    await tester.tap(find.byKey(const ValueKey('launch-visit-flow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('past-mode-quick')));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(QuickVisitScreen)),
    );
    container.read(quickVisitControllerProvider.notifier).setDestinations(
      const [_destination],
    );
    await container.read(quickVisitControllerProvider.notifier).save();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('navigation-caller')), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('successful detailed add returns through mode to its caller', (
    tester,
  ) async {
    final router = await _pumpNavigation(tester, launchPath: '/visits/new');

    await tester.tap(find.byKey(const ValueKey('launch-visit-flow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('past-mode-detailed')));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    final controller = container.read(
      detailedVisitBulkControllerProvider.notifier,
    );
    controller.addJourney(const [_destination]);
    controller
      ..setPeriodPart(0, start: true, value: DateTime(2020, 1, 1))
      ..setPeriodPart(0, start: false, value: DateTime(2020, 1, 2));
    await controller.save();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('navigation-caller')), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('successful legacy organization returns to its caller', (
    tester,
  ) async {
    final router = await _pumpNavigation(
      tester,
      launchPath: '/visits/quick/organize',
      gateway: _gateway(quickVisits: () async => Result.success([_quickVisit])),
    );

    await tester.tap(find.byKey(const ValueKey('launch-visit-flow')));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LegacyQuickVisitOrganizerScreen)),
    );
    container
        .read(legacyQuickVisitOrganizerControllerProvider.notifier)
        .toggle('milan');
    await container
        .read(legacyQuickVisitOrganizerControllerProvider.notifier)
        .save();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('navigation-caller')), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('successful quick conversion unwinds editor to its caller', (
    tester,
  ) async {
    final router = await _pumpNavigation(
      tester,
      launchPath: '/visits/quick/milan',
      extra: _quickVisit,
    );

    await tester.tap(find.byKey(const ValueKey('launch-visit-flow')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('날짜 정보 추가'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ManualVisitScreen)),
    );
    final controller = container.read(manualVisitControllerProvider.notifier);
    controller
      ..setStartInput('2020-01-01')
      ..setEndInput('2020-01-02');
    await controller.save();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('navigation-caller')), findsOneWidget);
    expect(router.canPop(), isFalse);
  });
}

Future<GoRouter> _pumpNavigation(
  WidgetTester tester, {
  required String launchPath,
  Object? extra,
  PersonalHistoryGateway? gateway,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder:
            (context, _) => Scaffold(
              key: const ValueKey('navigation-caller'),
              body: Center(
                child: ElevatedButton(
                  key: const ValueKey('launch-visit-flow'),
                  onPressed: () => context.push(launchPath, extra: extra),
                  child: const Text('launch'),
                ),
              ),
            ),
      ),
      ...globalTripRoutes(),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(null),
        globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
        personalHistoryAccountKeyProvider.overrideWithValue('test-account'),
        personalHistoryGatewayProvider.overrideWithValue(gateway ?? _gateway()),
      ],
      child: MaterialApp.router(theme: lightTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

PersonalHistoryGateway _gateway({
  Future<Result<List<PersonalQuickCityVisit>, Exception>> Function()?
  quickVisits,
}) => PersonalHistoryGateway(
  listJourneys: () async => const Result.success([]),
  listQuickCityVisits: quickVisits ?? () async => const Result.success([]),
  listDestinations: (_) async => const Result.success([]),
  createQuickVisitJourney:
      ({required cityIds, required idempotencyKey}) async =>
          const Result.success('quick'),
  convertLegacyQuickVisitsToJourney:
      ({required cityIds, required idempotencyKey}) async =>
          const Result.success('organized'),
  addQuickCityVisits:
      ({required rows, required idempotencyKey}) async =>
          const Result.success([]),
  setQuickCityVisitCount:
      ({required cityId, required count, required idempotencyKey}) async =>
          const Result.success(true),
  convertQuickCityVisit:
      ({
        required cityId,
        required title,
        required period,
        required idempotencyKey,
      }) async => const Result.success('converted'),
  createDetailedVisitsBulk:
      ({required rows, required idempotencyKey}) async =>
          const Result.success(['created']),
  createManualVisit:
      ({
        required title,
        required period,
        required destinations,
        required idempotencyKey,
      }) async => const Result.success('created'),
  updateManualVisit:
      ({
        required journeyId,
        required title,
        required period,
        required destinations,
        required idempotencyKey,
      }) async => const Result.success('updated'),
  importConfirmedTripVisit:
      ({required tripId, required stopIds, required idempotencyKey}) async =>
          const Result.success('imported'),
  deleteVisit: (_) async => const Result.success(true),
  listStops: (_) async => const Result.success([]),
  listStopAttendance: (_) async => const Result.success([]),
);

const _destination = PersonalHistoryDestinationSelection(
  countryIso2: 'IT',
  countryName: 'Italy',
  cityId: 'milan',
  cityName: 'Milan',
  timezone: 'Europe/Rome',
);

final _quickVisit = PersonalQuickCityVisit(
  cityId: 'milan',
  countryIso2: 'IT',
  cityName: 'Milan',
  timezone: 'Europe/Rome',
  undatedVisitCount: 1,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);
