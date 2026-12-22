import 'dart:ui' show PictureRecorder;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/visit_pins.dart';
import 'package:moyeo/presentation/visit_map/visit_map.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/visit_share/visit_share_screen.dart';
import 'discovery_fixture.dart';

void main() {
  setUpAll(loadFonts);
  for (final inline in [true, false]) {
    testWidgets(
      'dense-pins cancel then confirmed mutation only refreshes once inline=$inline',
      (tester) async {
        final h = Discovery()..cities = [city('JP', '나하')];
        await h.pump(tester);
        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        if (inline) {
          await tap(find.text('기록 관리'));
        } else {
          await tap(keyed('visit-country-JP'));
          await tap(find.text('개인 방문 기록'));
          await tap(find.text('방문 기록 저장'));
          expect(h.edits.saves, 1);
          expect(h.calls, ['summary', 'names', 'JP', 'summary', 'names', 'JP']);
          await tap(find.text('개인 방문 기록'));
        }
        final before = h.calls.length;
        await tap(find.byTooltip('방문 기록 삭제'));
        await tap(find.text('취소'));
        expect(h.edits.deletes, 0);
        expect(h.calls, hasLength(before));
        await tap(find.byTooltip('방문 기록 삭제'));
        await tap(find.text('삭제'));
        expect(h.edits.deletes, 1);
        h.router.pop();
        await tester.pumpAndSettle();
        expect(h.calls.skip(before), ['summary', 'names']);
        expect(find.text('아직 색칠한 나라가 없어요'), findsOneWidget);
        await capture(tester, 'deleted-$inline');
      },
    );
  }
  testWidgets(
    'dense-pins full catalog search, missing-geometry and account change',
    (tester) async {
      final h =
          Discovery()
            ..cities = [
              for (final list in catalog.citiesByCountry.values)
                for (final c in list)
                  PersonalVisitCitySummary(
                    cityId: c.cityId,
                    countryIso2: c.countryIso2,
                    cityName: c.name,
                    latitude: c.latitude,
                    longitude: c.longitude,
                    visitCount: 1,
                  ),
            ];
      expect(h.cities, hasLength(1023));
      await h.pump(tester, width: 320, scale: 1.35);
      expect(find.text('검색 결과 87곳'), findsOneWidget);
      await capture(tester, 'catalog');
      final field = find.byType(TextField);
      Future<void> search(String text) async {
        await tester.enterText(field, text);
        await tester.pumpAndSettle();
      }

      for (final iso in missing) {
        await search(
          h.cities.firstWhere((c) => c.countryIso2 == iso).cityName!,
        );
        final row = keyed('visit-country-$iso');
        expect(
          find.descendant(of: row, matching: find.text('경계 미지원')),
          findsOneWidget,
        );
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.textContaining('경계 미지원'), findsOneWidget);
        expect(find.byType(VisitPins), findsOneWidget);
        await capture(tester, 'missing-$iso');
        h.router.pop();
        await tester.pumpAndSettle();
      }
      await search('없는 도시');
      expect(find.textContaining('0곳'), findsOneWidget);
      await capture(tester, 'empty-search');
      await tester.tap(find.byTooltip('검색어 지우기'));
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 87곳'), findsOneWidget);
      await search('일본');
      expect(find.text('검색 결과 1곳'), findsOneWidget);
      await search('도쿄');
      expect(find.text('검색 결과 1곳'), findsOneWidget);
      await capture(tester, 'search');
      await tester.tap(keyed('visit-country-JP'));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile).evaluate().length, lessThan(30));
      await capture(tester, 'all-japan');
      final naha = city('JP', '나하').cityId;
      final row = keyed('visit-city-$naha');
      await tester.scrollUntilVisible(
        row,
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(keyed('visit-pin-$naha'), findsOneWidget);
      for (var page = 1; page < 4; page++) {
        await tester.tap(find.text('여행 기록 더보기'));
        await tester.pumpAndSettle();
      }
      expect(find.text('개인 방문 기록'), findsOneWidget);
      await capture(tester, 'naha');
      final scope = ProviderScope.containerOf(
        tester.element(frame),
        listen: false,
      );
      h.cities = [city('KR', '서울')];
      scope.read(h.generation.notifier).state++;
      await tester.pumpAndSettle();
      expect(find.text('방문 기록 없음'), findsOneWidget);
      expect(find.textContaining('나하'), findsNothing);
      expect(find.text('일본'), findsNothing);
      await capture(tester, 'account-detail-B');
      await tester.tap(find.text('돌아가기'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(keyed('visit-country-JP'), findsNothing);
      expect(keyed('visit-country-KR'), findsOneWidget);
      await capture(tester, 'account-B');
      expect(h.calls.where((s) => s == 'summary'), hasLength(2));
    },
  );
  testWidgets('dense-pins 1x 8x group select journey and reset semantics', (
    tester,
  ) async {
    final h = Discovery();
    await h.pump(tester, path: '/visits/country/JP');
    final tokyo = h.cities.first.cityId;
    final pin = keyed('visit-pin-$tokyo');
    final viewer =
        tester
            .widget<InteractiveViewer>(find.byType(InteractiveViewer))
            .transformationController!;
    expect(viewer.value.getMaxScaleOnAxis(), 1);
    expect(tester.getSize(pin), const Size.square(44));
    final labels = tester.semantics
        .simulatedAccessibilityTraversal()
        .map((n) => n.label)
        .join('|');
    expect(
      labels,
      contains(RegExp(r'방문 도시 지도.*2개 도시, 확대.*방문 도시.*도쿄.*여행 기록', dotAll: true)),
    );
    await tester.tap(pin);
    await tester.pumpAndSettle();
    expect(viewer.value.getMaxScaleOnAxis(), 8);
    await capture(tester, 'zoom');
    await tester.tap(pin);
    await tester.pumpAndSettle();
    expect(find.text('선택한 2개 도시'), findsOneWidget);
    expect(find.text('요코하마'), findsWidgets);
    await capture(tester, 'group');
    await tester.tap(keyed('visit-city-$tokyo'));
    await tester.pumpAndSettle();
    expect(find.text('요코하마'), findsNothing);
    expect(find.text('개인 방문 기록'), findsNWidgets(3));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('도쿄 선택')), findsOneWidget);
    await capture(tester, 'selected');
    await tester.tap(keyed('visit-map-reset-world-view'));
    await tester.pumpAndSettle();
    expect(viewer.value, Matrix4.identity());
    await tester.tap(find.text('전체 보기'));
    await tester.pumpAndSettle();
    expect(find.text('요코하마'), findsWidgets);
    await capture(tester, 'reset');
    expect(h.calls, ['summary', 'names', 'JP']);
  });
  testWidgets('dense-pins coincident points use a list and ID ties', (
    tester,
  ) async {
    final h =
        Discovery()
          ..cities = [city('KR', '서울', id: 'z'), city('KR', '서울', id: 'a')];
    await h.pump(tester, path: '/visits/country/KR', dark: true);
    await tester.tap(keyed('visit-pin-a'));
    await tester.pumpAndSettle();
    expect(find.text('선택한 2개 도시'), findsOneWidget);
    expect(
      tester.getTopLeft(keyed('visit-city-a')).dy,
      lessThan(tester.getTopLeft(keyed('visit-city-z')).dy),
    );
    await capture(tester, 'coincident');
  });
  testWidgets(
    'missing-geometry never exports retry controls, city opt-out restores pixels',
    (tester) async {
      final h = Discovery();
      h.bundle.source = 'invalid';
      await h.pump(
        tester,
        width: 320,
        scale: 1.35,
        dark: true,
        home: VisitShareScreen(
          summary: h.summary,
          destinations: [for (final c in h.cities) stop(c)],
        ),
      );
      expect(keyed('visit-share-export'), findsNothing);
      await capture(tester, 'share-geometry-error');
      await tester.scrollUntilVisible(
        find.byType(CustomButton),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester.widget<CustomButton>(find.byType(CustomButton)).enabled,
        isFalse,
      );
      h.bundle.source = geoSource;
      await tester.scrollUntilVisible(
        find.text('다시 시도'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        keyed('share-ratio-1-1'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(keyed('share-ratio-1-1'));
      await tester.pumpAndSettle();
      final safe = await capture(tester, 'share-small-default', export: true);
      await tester.tap(keyed('share-countries-cities'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CountryVisitMap>(find.byType(CountryVisitMap))
            .cityMarkers,
        hasLength(13),
      );
      await capture(tester, 'share-small-opt-in', export: true);
      await tester.tap(keyed('share-countries-only'));
      await tester.pumpAndSettle();
      expect(
        await capture(tester, 'share-small-opt-out', export: true),
        orderedEquals(safe),
      );
    },
  );
  test('dense-pins strictly below 44dp, transitive and deterministic', () {
    VisitMapMarker marker(String id) => VisitMapMarker(
      countryIso2: 'JP',
      cityId: id,
      label: id,
      latitude: 35.6895,
      longitude: 139.69171,
      visitCount: 8,
    );
    final groups = groupPins({
      marker('c'): const Offset(86, 0),
      marker('b'): const Offset(43, 0),
      marker('d'): const Offset(130, 0),
      marker('a'): Offset.zero,
    });
    expect(groups.map((g) => g.map((m) => m.cityId).join()), ['abc', 'd']);
  });
  testWidgets(
    'missing-geometry invalid ring retry + cache painter and hit test',
    (tester) async {
      final h = Discovery();
      h.bundle.source =
          '{"features":[{"properties":{"name":"bad"},"geometry":{"type":"Polygon","coordinates":[[[0,0],[181,1],[0,1],[0,0]]]}}]}';
      await h.pump(tester);
      expect(find.text('다시 시도'), findsOneWidget);
      await capture(tester, 'geometry-error');
      h.bundle.source = geoSource;
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      final canvas = keyed('country-visit-map-canvas');
      final painter =
          tester.widget<CustomPaint>(canvas).painter! as CountryVisitMapPainter;
      expect(painter.countries, hasLength(177));
      expect(
        painter.countries
            .expand((c) => c.polygons)
            .expand((p) => p)
            .expand((r) => r),
        hasLength(10654),
      );
      final size = tester.getSize(canvas);
      final paths = projectedPathBuilds;
      expect(paths, greaterThan(0));
      final recorder = PictureRecorder();
      painter.paint(Canvas(recorder), size);
      recorder.endRecording().dispose();
      final jp =
          size.center(Offset.zero) +
          const Offset(138, -37) * (size.width / 360);
      expect(hitTestWorldCountry(painter.countries, size, jp), 'JP');
      expect(projectedPathBuilds, paths);
      expect(
        hitTestWorldCountry(
          painter.countries,
          size,
          jp,
          selectedCountryIso2: 'JP',
        ),
        isNull,
      );
      expect(projectedPathBuilds, greaterThan(paths));
      await capture(tester, 'geometry-retry');
    },
  );
  test('missing-geometry exact, edge, ambiguous and screen radius', () {
    WorldCountryGeometry land(String iso, double left) => WorldCountryGeometry(
      iso2: iso,
      name: iso,
      polygons: [
        [
          [
            WorldCoordinate(left, 0),
            WorldCoordinate(left + 2, 0),
            WorldCoordinate(left + 2, 2),
            WorldCoordinate(left, 2),
            WorldCoordinate(left, 0),
          ],
        ],
      ],
    );
    final countries = [land('JP', 0), land('KR', 10)];
    String? hit(double x, double scale, {Set<String> visited = const {'JP'}}) =>
        hitTestWorldCountry(
          countries,
          const Size(360, 180),
          Offset(180 + x, 89),
          scale: scale,
          fallbackCountryIso2s: visited,
        );
    expect(hit(11, 1), isNull);
    expect(hit(12, 1), isNull);
    expect(hit(6, 1, visited: {'JP', 'KR'}), isNull);
    expect(hit(5, 1), 'JP');
    expect(hit(5, 8), isNull);
    expect(hit(4.75, 8), 'JP');
    expect(hit(5, 8, visited: {'JP', 'KR'}), isNull);
  });
  for (final dark in [false, true]) {
    for (final width in [320.0, 390.0, 768.0]) {
      testWidgets('dense-pins frames $width $dark', (tester) async {
        final h = Discovery();
        final tag = '${width.toInt()}-${dark ? 'dark' : 'light'}';
        await h.pump(
          tester,
          width: width,
          dark: dark,
          scale: width == 390 ? 1 : 1.35,
        );
        expect(
          tester
              .widget<CountryVisitMap>(find.byType(CountryVisitMap))
              .showCityMarkers,
          isFalse,
        );
        await capture(tester, 'map-$tag');
        for (final label in ['방문', '2번의 여행', '3-4번의 여행', '5번 이상의 여행']) {
          expect(find.text(label), findsWidgets);
        }
        for (final iso in ['JP', 'KR', 'GU', 'ZZ']) {
          h.router.go('/visits/country/$iso');
          await tester.pumpAndSettle();
          await capture(tester, '$iso-$tag');
          if (iso == 'GU') {
            expect(find.text('괌 · 1회'), findsOneWidget);
            expect(
              tester.getCenter(find.byIcon(Icons.my_location_rounded)),
              tester.getCenter(keyed('country-visit-map-canvas')),
            );
          }
          if (iso == 'ZZ') expect(find.text('방문 기록 없음'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets('dense-pins export $dark', (tester) async {
      final h = Discovery();
      final tokyo = h.cities.first;
      await h.pump(
        tester,
        dark: dark,
        home: VisitShareScreen(
          summary: h.summary,
          nickname: '비공개',
          destinations: [
            stop(tokyo, name: '미래', end: '2099-01-01'),
            stop(tokyo, name: '경유', kind: 'transit'),
            stop(tokyo),
            stop(city('KR', '서울', located: false)),
          ],
        ),
      );
      await capture(tester, 'preview-$dark');
      final area = keyed('visit-share-export');
      expect(
        find.descendant(of: area, matching: find.byType(InteractiveViewer)),
        findsNothing,
      );
      expect(find.textContaining('비공개'), findsNothing);
      final safe = await capture(tester, 'portrait-$dark', export: true);
      expect(
        tester
            .widget<CountryVisitMap>(find.byType(CountryVisitMap))
            .cityMarkers,
        isEmpty,
      );
      await tester.tap(keyed('share-countries-cities'));
      await tester.pumpAndSettle();
      await tester.tap(keyed('share-ratio-1-1'));
      await tester.pumpAndSettle();
      final square = await capture(tester, 'square-$dark', export: true);
      expect(square, isNot(orderedEquals(safe)));
      expect(tester.getSize(area).aspectRatio, 1);
      expect(
        tester
            .widget<CountryVisitMap>(find.byType(CountryVisitMap))
            .cityMarkers
            .map((m) => m.label),
        ['도쿄'],
      );
    });
  }
  testWidgets('dense-pins read-only return preserves overview', (tester) async {
    final h = Discovery();
    await h.pump(tester);
    final viewer =
        tester
            .widget<InteractiveViewer>(find.byType(InteractiveViewer))
            .transformationController!;
    final zoom = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-185, -90, 0);
    viewer.value = zoom;
    await tester.drag(find.text('방문 국가·지역'), const Offset(0, -120));
    await tester.pumpAndSettle();
    final y = tester.getTopLeft(keyed('visit-country-JP')).dy;
    await capture(tester, 'scrolled');
    await tester.tap(keyed('visit-country-JP'));
    await tester.pumpAndSettle();
    h.router.pop();
    await tester.pumpAndSettle();
    expect(h.calls, ['summary', 'names', 'JP']);
    expect(
      tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value,
      zoom,
    );
    expect(tester.getTopLeft(keyed('visit-country-JP')).dy, y);
    await capture(tester, 'returned');
    await tester.drag(find.text('방문 국가·지역'), const Offset(0, 180));
    await tester.pumpAndSettle();
    await tester.drag(find.text('내가 걸어온 세계'), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(h.calls, ['summary', 'names', 'JP', 'summary', 'names']);
  });
  testWidgets('missing-geometry list only without coordinates', (tester) async {
    final h = Discovery()..cities = [city('GU', '괌', located: false)];
    await h.pump(tester, path: '/visits/country/GU');
    await capture(tester, 'no-coordinates');
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(find.textContaining('경계 미지원'), findsOneWidget);
  });
  testWidgets('missing-geometry refuses exact unvisited land', (tester) async {
    final h = Discovery()..cities = [city('JP', '도쿄')];
    await h.pump(tester);
    final canvas = keyed('country-visit-map-canvas');
    final size = tester.getSize(canvas);
    await tester.tapAt(
      tester.getCenter(canvas) + Offset(128, -36) * (size.width / 360),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PersonalVisitMapScreen), findsOneWidget);
  });
}
