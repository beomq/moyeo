import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';

import 'fake_global_trip_gateway.dart';

void main() {
  testWidgets(
    'route editor keeps searched cities selected and appends all in order',
    (tester) async {
      final gateway = _RouteAddGateway()..stops.add(_stop('existing', 0));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const TripRouteEditorScreen(tripId: 'trip-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1  Existing'), findsOneWidget);

      await tester.tap(find.byKey(const Key('add-trip-stop')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Tokyo');
      await tester.tap(find.byTooltip('검색'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tokyo').last);
      await tester.pump();
      expect(find.textContaining('Tokyo · JP ×'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'Kyoto');
      await tester.tap(find.byTooltip('검색'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kyoto').last);
      await tester.pump();

      expect(find.textContaining('Tokyo · JP ×'), findsOneWidget);
      expect(find.textContaining('Kyoto · JP ×'), findsOneWidget);
      expect(find.text('선택한 도시 2곳 추가'), findsOneWidget);

      await tester.tap(find.byKey(const Key('city-picker-submit')));
      await tester.pumpAndSettle();

      expect(find.text('1  Existing'), findsOneWidget);
      expect(find.text('2  Tokyo'), findsOneWidget);
      expect(find.text('3  Kyoto'), findsOneWidget);
      expect(gateway.upsertedDestinationIds, ['tokyo', 'kyoto']);
      expect(gateway.stops.map((stop) => stop.destinationId), [
        'existing',
        'tokyo',
        'kyoto',
      ]);
      expect(gateway.stops.map((stop) => stop.position), [0, 1, 2]);
    },
  );

  test(
    'batch add exposes partial success and stops at the first failure',
    () async {
      final gateway = _RouteAddGateway(failDestinationId: 'kyoto')
        ..stops.add(_stop('existing', 0));
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final loaded = Completer<void>();
      final subscription = container.listen(
        tripRouteEditorControllerProvider('trip-1'),
        (_, next) {
          if (!next.loading && !loaded.isCompleted) loaded.complete();
        },
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await loaded.future.timeout(const Duration(seconds: 2));

      await container
          .read(tripRouteEditorControllerProvider('trip-1').notifier)
          .addAll([
            GlobalDestinationSelection.catalog(_city('tokyo', 'Tokyo')),
            GlobalDestinationSelection.catalog(_city('kyoto', 'Kyoto')),
            GlobalDestinationSelection.catalog(_city('osaka', 'Osaka')),
          ]);

      final state = container.read(tripRouteEditorControllerProvider('trip-1'));
      expect(gateway.confirmedDestinationIds, ['tokyo', 'kyoto']);
      expect(gateway.upsertedDestinationIds, ['tokyo', 'kyoto']);
      expect(state.stops.map((stop) => stop.destinationId), [
        'existing',
        'tokyo',
      ]);
      expect(state.error, '3곳 중 1곳을 추가한 뒤 중단했어요. 구간 저장 실패');
      expect(state.mutating, isFalse);
    },
  );
}

class _RouteAddGateway extends FakeGlobalTripGateway {
  _RouteAddGateway({this.failDestinationId});

  final String? failDestinationId;
  final confirmedDestinationIds = <String>[];
  final upsertedDestinationIds = <String>[];

  @override
  Future<Result<List<CountryOption>, Exception>> listCountries() async =>
      const Result.success([
        CountryOption(iso2: 'JP', nameEn: 'Japan', defaultCurrency: 'JPY'),
      ]);

  @override
  Future<Result<List<CatalogCity>, Exception>> browseCities({
    required String? countryIso2,
    String? query,
    int? afterPopulation,
    String? afterCityId,
    int limit = 30,
  }) async {
    final cities = [
      _city('tokyo', 'Tokyo'),
      _city('kyoto', 'Kyoto'),
      _city('osaka', 'Osaka'),
    ];
    return Result.success(
      cities
          .where(
            (city) =>
                query == null ||
                city.name.toLowerCase().contains(query.toLowerCase()),
          )
          .toList(),
    );
  }

  @override
  Future<Result<String, Exception>> confirmDestination({
    required String tripId,
    required GlobalDestinationSelection selection,
  }) async {
    confirmedDestinationIds.add(selection.key);
    return Result.success(selection.key);
  }

  @override
  Future<Result<TripStop, Exception>> upsertStop({
    required String? stopId,
    required String tripId,
    required String destinationId,
    required int position,
    required String? localStartDate,
    required String? localEndDate,
    required String? timezone,
  }) async {
    upsertedDestinationIds.add(destinationId);
    if (destinationId == failDestinationId) {
      return Result.failure(Exception('구간 저장 실패'));
    }
    final stop = _stop(destinationId, position);
    stops.add(stop);
    return Result.success(stop);
  }
}

CatalogCity _city(String id, String name) => CatalogCity(
  cityId: id,
  countryIso2: 'JP',
  admin1Code: null,
  admin1Name: null,
  name: name,
  nameAscii: name,
  latitude: 0,
  longitude: 0,
  timezone: 'Asia/Tokyo',
  population: 100,
  personalVisitCount: 0,
  nextAfterPopulation: 100,
  nextAfterCityId: id,
  defaultCurrency: 'JPY',
);

TripStop _stop(String destinationId, int position) => TripStop(
  id: 'stop-$destinationId',
  tripId: 'trip-1',
  destinationId: destinationId,
  position: position,
  localStartDate: null,
  localEndDate: null,
  timezone: 'Asia/Tokyo',
  visitKind: 'visit',
  createdBy: 'user-1',
  createdAt: '2026-09-13T00:00:00Z',
  updatedAt: '2026-09-13T00:00:00Z',
  destination: DestinationIdentity(
    id: destinationId,
    scope: 'city',
    cityId: destinationId,
    countryIso2: 'JP',
    admin1Code: null,
    admin1Name: null,
    cityName:
        destinationId == 'existing'
            ? 'Existing'
            : destinationId[0].toUpperCase() + destinationId.substring(1),
    latitude: null,
    longitude: null,
    timezone: 'Asia/Tokyo',
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: null,
    confirmedAt: '2026-09-13T00:00:00Z',
  ),
);
