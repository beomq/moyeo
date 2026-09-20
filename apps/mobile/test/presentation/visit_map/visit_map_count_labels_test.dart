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
import 'package:moyeo/presentation/visit_map/personal_visit_map_screen.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';

void main() {
  testWidgets(
    'legacy-only country is visited without an invented journey count',
    (tester) async {
      await tester.pumpWidget(_scope(summary: _summary(0, true)));
      await tester.pumpAndSettle();

      expect(find.text('방문함 · 이전 기록 정리 필요'), findsOneWidget);
      expect(find.text('1회 방문'), findsNothing);
    },
  );

  testWidgets('country list shows distinct journeys and the legacy note', (
    tester,
  ) async {
    await tester.pumpWidget(_scope(summary: _summary(2, true)));
    await tester.pumpAndSettle();

    expect(find.text('2번의 여행 · 이전 기록 정리 필요'), findsOneWidget);
  });

  testWidgets('country detail keeps a legacy-only visit count-free', (
    tester,
  ) async {
    await tester.pumpWidget(
      _scope(
        summary: _summary(0, true),
        child: const CountryVisitDetailScreen(countryIso2: 'JP'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('방문함 · 이전 기록 정리 필요 · 1개 도시'), findsOneWidget);
    expect(find.text('1회 방문 · 1개 도시'), findsNothing);
  });

  testWidgets('country detail uses the same truthful journey label', (
    tester,
  ) async {
    await tester.pumpWidget(
      _scope(
        summary: _summary(2, true),
        child: const CountryVisitDetailScreen(countryIso2: 'JP'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2번의 여행 · 이전 기록 정리 필요 · 1개 도시'), findsOneWidget);
    expect(find.text('1회 방문 · 1개 도시'), findsNothing);
  });
}

Widget _scope({
  required PersonalVisitSummary summary,
  Widget child = const PersonalVisitMapScreen(),
}) => ProviderScope(
  overrides: [
    visitMapGatewayProvider.overrideWithValue(
      VisitMapGateway(
        getSummary: () async => Result.success(summary),
        listAllDestinations: () async => const Result.success([]),
        listCountries:
            () async => const Result.success([
              CountryOption(
                iso2: 'JP',
                nameEn: 'Japan',
                defaultCurrency: 'JPY',
              ),
            ]),
      ),
    ),
    visitMapAccountKeyProvider.overrideWithValue('test-account'),
    worldGeometryRepositoryProvider.overrideWithValue(
      WorldGeometryRepository(bundle: _GeometryBundle()),
    ),
  ],
  child: MaterialApp(theme: lightTheme, home: child),
);

PersonalVisitSummary _summary(int detailedJourneyCount, bool hasLegacy) =>
    PersonalVisitSummary(
      journeyCount: detailedJourneyCount,
      countries: [
        PersonalVisitCountrySummary(
          countryIso2: 'JP',
          visitCount: detailedJourneyCount == 0 ? 1 : detailedJourneyCount,
          detailedJourneyCount: detailedJourneyCount,
          hasLegacyQuickVisits: hasLegacy,
        ),
      ],
      cities: const [
        PersonalVisitCitySummary(
          cityId: 'tokyo',
          countryIso2: 'JP',
          cityName: '도쿄',
          latitude: 35.6762,
          longitude: 139.6503,
          visitCount: 1,
        ),
      ],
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
