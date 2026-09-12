import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/personal_history/confirm_trip_visit_screen.dart';
import 'package:moyeo/presentation/personal_history/manual_visit_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';

void main() {
  testWidgets(
    'manual entry selects multiple destinations and rejects reversed period',
    (tester) async {
      var createCalls = 0;
      await _pump(
        tester,
        gateway: _gateway(
          create: ({
            required title,
            required period,
            required destinations,
            required idempotencyKey,
          }) async {
            createCalls++;
            expect(title, isNull);
            expect(destinations, hasLength(2));
            return const Result.success('created');
          },
        ),
        child: ManualVisitScreen(
          onPickDestinations:
              (_, _) async => [
                GlobalDestinationSelection.catalog(_milan),
                const GlobalDestinationSelection.countryOnly(
                  countryIso2: 'CH',
                  countryName: 'Switzerland',
                ),
              ],
        ),
      );

      await tester.tap(find.text('목적지 선택'));
      await tester.pumpAndSettle();
      expect(find.text('IT · Milan'), findsOneWidget);
      expect(find.text('Switzerland'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('visit-start')),
        '2026-06-07',
      );
      await tester.enterText(
        find.byKey(const ValueKey('visit-end')),
        '2026-06-01',
      );
      await tester.tap(find.text('방문 기록 저장'));
      await tester.pump();
      expect(find.text('종료 기간은 시작 기간보다 빠를 수 없어요.'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ManualVisitScreen)),
      );
      final formState = container.read(manualVisitControllerProvider);
      expect(formState.precision, PersonalVisitDatePrecision.day);
      expect(formState.startInput, '2026-06-07');
      expect(formState.endInput, '2026-06-01');
      expect(formState.validationMessage, '종료 기간은 시작 기간보다 빠를 수 없어요.');
      expect(createCalls, 0);

      await tester.enterText(
        find.byKey(const ValueKey('visit-end')),
        '2026-06-09',
      );
      await tester.tap(find.text('방문 기록 저장'));
      await tester.pumpAndSettle();
      expect(createCalls, 1);
    },
  );

  testWidgets('unknown period needs no invented dates', (tester) async {
    await _pump(
      tester,
      gateway: _gateway(),
      child: ManualVisitScreen(onPickDestinations: (_, _) async => const []),
    );
    await tester.tap(find.byKey(const ValueKey('visit-precision')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기간 기억 안 남').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('visit-start')), findsNothing);
    expect(find.byKey(const ValueKey('visit-end')), findsNothing);
  });

  testWidgets(
    'duplicate warning appears only for a matching candidate and requires add anyway',
    (tester) async {
      var creates = 0;
      final journey = _journey(period: _dayPeriod);
      await _pump(
        tester,
        gateway: _gateway(
          journeys: () async => Result.success([journey]),
          destinations: (_) async => Result.success([_destination]),
          create: ({
            required title,
            required period,
            required destinations,
            required idempotencyKey,
          }) async {
            creates++;
            return const Result.success('new-id');
          },
        ),
        child: ManualVisitScreen(
          onPickDestinations:
              (_, _) async => [GlobalDestinationSelection.catalog(_milan)],
        ),
      );
      await tester.tap(find.text('목적지 선택'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('visit-start')),
        '2026-06-01',
      );
      await tester.enterText(
        find.byKey(const ValueKey('visit-end')),
        '2026-06-07',
      );
      await tester.tap(find.text('방문 기록 저장'));
      await tester.pumpAndSettle();
      expect(find.text('같은 기간과 목적지의 기록이 있어요'), findsOneWidget);
      expect(creates, 0);

      await tester.ensureVisible(find.text('그래도 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('그래도 추가'));
      await tester.pumpAndSettle();
      expect(creates, 1);
    },
  );

  testWidgets('imported history stays read only but can be deleted', (
    tester,
  ) async {
    var deleted = false;
    await _pump(
      tester,
      gateway: _gateway(
        journeys:
            () async =>
                Result.success([_journey(period: _dayPeriod, imported: true)]),
        destinations: (_) async => Result.success([_destination]),
        delete: (_) async {
          deleted = true;
          return const Result.success(true);
        },
      ),
      child: const ManualVisitScreen(journeyId: 'journey'),
    );
    expect(find.text('가져온 기록은 읽기 전용이에요'), findsOneWidget);
    expect(find.text('방문 기록 저장'), findsNothing);
    expect(find.text('목적지 수정 · 1개'), findsNothing);

    await tester.tap(find.byTooltip('방문 기록 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(deleted, isTrue);
  });

  testWidgets(
    'trip import requires explicit attending selection and excludes transit/planned',
    (tester) async {
      List<String>? importedStops;
      await _pump(
        tester,
        gateway: _gateway(
          stops:
              (_) async => Result.success([
                _stop('visited', id: 'milan'),
                _stop('visited', id: 'london'),
                _stop('transit', id: 'airport'),
              ]),
          attendance:
              (stopId) async => Result.success([
                _attendance(
                  stopId,
                  userId: 'me',
                  status: stopId == 'london' ? 'planned' : 'attending',
                ),
              ]),
          importer: ({
            required tripId,
            required stopIds,
            required idempotencyKey,
          }) async {
            importedStops = stopIds;
            return const Result.success('imported');
          },
        ),
        child: const ConfirmTripVisitScreen(tripId: 'trip'),
      );

      expect(find.text('0개 방문지 가져오기'), findsOneWidget);
      final checkboxes =
          tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
      expect(checkboxes.where((box) => box.onChanged != null), hasLength(1));
      expect(find.text('경유 구간은 가져올 수 없어요'), findsOneWidget);
      expect(find.text('내 참석 상태가 확인되지 않았어요'), findsOneWidget);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      await tester.tap(find.text('1개 방문지 가져오기'));
      await tester.pumpAndSettle();
      expect(importedStops, ['milan']);
    },
  );

  testWidgets('import denial preserves the idempotency key for a retry', (
    tester,
  ) async {
    final keys = <String>[];
    await _pump(
      tester,
      gateway: _gateway(
        stops: (_) async => Result.success([_stop('visited', id: 'milan')]),
        attendance:
            (stopId) async => Result.success([
              _attendance(stopId, userId: 'me', status: 'attending'),
            ]),
        importer: ({
          required tripId,
          required stopIds,
          required idempotencyKey,
        }) async {
          keys.add(idempotencyKey);
          return Result.failure(Exception('권한이 없어요'));
        },
      ),
      child: const ConfirmTripVisitScreen(tripId: 'trip'),
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('1개 방문지 가져오기'));
    await tester.pumpAndSettle();
    expect(find.text('권한이 없어요'), findsOneWidget);
    await tester.tap(find.text('1개 방문지 가져오기'));
    await tester.pumpAndSettle();
    expect(keys, hasLength(2));
    expect(keys[0], keys[1]);
  });

  test(
    'pending edit lookup cannot write after account generation changes',
    () async {
      final lookupStarted = Completer<void>();
      final lookupResult =
          Completer<Result<List<PersonalVisitJourney>, Exception>>();
      final accountGeneration = StateProvider<int>((ref) => 1);
      final container = ProviderContainer(
        overrides: [
          personalHistoryGatewayProvider.overrideWithValue(
            _gateway(
              journeys: () {
                lookupStarted.complete();
                return lookupResult.future;
              },
            ),
          ),
          personalHistoryAccountKeyProvider.overrideWith(
            (ref) => ref.watch(accountGeneration),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        manualVisitControllerProvider,
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      final pending = container
          .read(manualVisitControllerProvider.notifier)
          .initialize(null, journeyId: 'journey');
      await lookupStarted.future;
      container.read(accountGeneration.notifier).state = 2;
      expect(container.read(manualVisitControllerProvider).journey, isNull);

      lookupResult.complete(
        Result.success([_journey(period: _dayPeriod, imported: true)]),
      );
      await pending;

      expect(container.read(manualVisitControllerProvider).journey, isNull);
      expect(
        container.read(manualVisitControllerProvider).status,
        ManualVisitSaveStatus.idle,
      );
    },
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required PersonalHistoryGateway gateway,
  required Widget child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        personalHistoryGatewayProvider.overrideWithValue(gateway),
        personalHistoryAccountKeyProvider.overrideWithValue('test-account'),
        personalHistoryViewerIdProvider.overrideWithValue('me'),
      ],
      child: MaterialApp(theme: lightTheme, home: child),
    ),
  );
  await tester.pumpAndSettle();
}

PersonalHistoryGateway _gateway({
  Future<Result<List<PersonalVisitJourney>, Exception>> Function()? journeys,
  Future<Result<List<PersonalVisitDestination>, Exception>> Function(String)?
  destinations,
  JourneyWriter? create,
  JourneyUpdater? update,
  TripVisitImporter? importer,
  Future<Result<bool, Exception>> Function(String)? delete,
  Future<Result<List<TripStop>, Exception>> Function(String)? stops,
  Future<Result<List<StopAttendance>, Exception>> Function(String)? attendance,
}) => PersonalHistoryGateway(
  listJourneys: journeys ?? () async => const Result.success([]),
  listDestinations: destinations ?? (_) async => const Result.success([]),
  createManualVisit:
      create ??
      ({
        required title,
        required period,
        required destinations,
        required idempotencyKey,
      }) async => const Result.success('created'),
  updateManualVisit:
      update ??
      ({
        required journeyId,
        required title,
        required period,
        required destinations,
        required idempotencyKey,
      }) async => Result.success(journeyId),
  importConfirmedTripVisit:
      importer ??
      ({required tripId, required stopIds, required idempotencyKey}) async =>
          const Result.success('imported'),
  deleteVisit: delete ?? (_) async => const Result.success(true),
  listStops: stops ?? (_) async => const Result.success([]),
  listStopAttendance: attendance ?? (_) async => const Result.success([]),
);

final _dayPeriod = PersonalVisitPeriod.day(
  startDate: DateTime(2026, 6, 1),
  endDate: DateTime(2026, 6, 7),
);

PersonalVisitJourney _journey({
  required PersonalVisitPeriod period,
  bool imported = false,
}) => PersonalVisitJourney(
  id: 'journey',
  sourceTripId: imported ? 'deleted-source' : null,
  title: null,
  period: period,
  isImported: imported,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const _milan = CatalogCity(
  cityId: 'milan',
  countryIso2: 'IT',
  admin1Code: '25',
  admin1Name: 'Lombardy',
  name: 'Milan',
  nameAscii: 'Milan',
  latitude: 45.46,
  longitude: 9.19,
  timezone: 'Europe/Rome',
  population: 1370000,
  personalVisitCount: 0,
  nextAfterPopulation: 1370000,
  nextAfterCityId: 'milan',
);

const _destination = PersonalVisitDestination(
  id: 'destination',
  journeyId: 'journey',
  sourceStopId: null,
  destinationId: null,
  countryIso2: 'IT',
  admin1Code: null,
  cityId: 'milan',
  cityName: 'Milan',
  latitude: null,
  longitude: null,
  timezone: 'Europe/Rome',
  visitKind: PersonalVisitKind.visited,
  localStartDate: null,
  localEndDate: null,
);

TripStop _stop(String kind, {required String id}) => TripStop(
  id: id,
  tripId: 'trip',
  destinationId: '$id-destination',
  position: 0,
  localStartDate: '2026-06-01',
  localEndDate: '2026-06-03',
  timezone: 'Europe/Rome',
  visitKind: kind,
  createdBy: 'me',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  destination: DestinationIdentity(
    id: '$id-destination',
    scope: 'trip',
    cityId: id,
    countryIso2: 'IT',
    admin1Code: null,
    admin1Name: null,
    cityName: id,
    latitude: 45,
    longitude: 9,
    timezone: 'Europe/Rome',
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'me',
    confirmedAt: '2026-01-01T00:00:00Z',
  ),
);

StopAttendance _attendance(
  String stopId, {
  required String userId,
  required String status,
}) => StopAttendance(
  stopId: stopId,
  userId: userId,
  status: status,
  joinLocalDate: null,
  joinLocalTime: null,
  leaveLocalDate: null,
  leaveLocalTime: null,
  timezone: null,
  updatedAt: '2026-01-01T00:00:00Z',
);
