import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/visit_map/country_visit_detail_screen.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';

void main() {
  test('builds a localized marker for a quick-only summary city', () async {
    final container = ProviderContainer(
      overrides: [
        visitMapGatewayProvider.overrideWithValue(_quickOnlyGateway()),
        visitMapAccountKeyProvider.overrideWithValue('test-account'),
      ],
    );
    addTearDown(container.dispose);
    final loaded = Completer<VisitMapState>();
    container.listen(visitMapControllerProvider, (_, next) {
      if (next.status == VisitMapLoadStatus.data && !loaded.isCompleted) {
        loaded.complete(next);
      }
    }, fireImmediately: true);

    final state = await loaded.future.timeout(const Duration(seconds: 2));

    expect(state.destinations, isEmpty);
    expect(state.cityMarkers, hasLength(1));
    expect(state.cityMarkers.single.label, '도쿄');
    expect(state.cityMarkers.single.latitude, 35.6762);
    expect(state.cityMarkers.single.visitCount, 4);
  });

  testWidgets('country detail never exposes a quick-only city UUID', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          visitMapGatewayProvider.overrideWithValue(_quickOnlyGateway()),
          visitMapAccountKeyProvider.overrideWithValue('test-account'),
          worldGeometryRepositoryProvider.overrideWithValue(
            WorldGeometryRepository(bundle: _GeometryBundle()),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const CountryVisitDetailScreen(countryIso2: 'JP'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('도쿄'), findsOneWidget);
    expect(find.text(_cityId), findsNothing);
    expect(find.text('4회'), findsOneWidget);
  });
}

const _cityId = 'd2c2b8a0-3da0-4bb5-a893-e14522809c50';

VisitMapGateway _quickOnlyGateway() => VisitMapGateway(
  getSummary:
      () async => const Result.success(
        PersonalVisitSummary(
          journeyCount: 0,
          countries: [
            PersonalVisitCountrySummary(
              countryIso2: 'JP',
              visitCount: 1,
              hasLegacyQuickVisits: true,
            ),
          ],
          cities: [
            PersonalVisitCitySummary(
              cityId: _cityId,
              countryIso2: 'JP',
              cityName: '도쿄',
              latitude: 35.6762,
              longitude: 139.6503,
              visitCount: 4,
            ),
          ],
        ),
      ),
  listAllDestinations: () async => const Result.success([]),
  listCountries:
      () async => const Result.success([
        CountryOption(iso2: 'JP', nameEn: 'Japan', defaultCurrency: 'JPY'),
      ]),
);

class _GeometryBundle extends CachingAssetBundle {
  static const _geometry =
      '{"type":"FeatureCollection","features":['
      '{"type":"Feature","properties":{"iso2":"JP","name":"Japan"},'
      '"geometry":{"type":"Polygon","coordinates":['
      '[[130,30],[146,30],[146,46],[130,46],[130,30]]]}}]}';

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(utf8.encode(_geometry)));

  @override
  Future<String> loadString(String key, {bool cache = true}) async => _geometry;
}
