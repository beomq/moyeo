import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';

void main() {
  for (final theme in [lightTheme, darkTheme]) {
    testWidgets('작은 방문국의 윤곽은 옆 나라를 덮지 않는다 · ${theme.brightness.name}', (
      tester,
    ) async {
      final countries = [
        for (final (code, left, right) in [
          ('BB', 0.0, 20.0),
          ('AA', -4.0, 0.0),
        ])
          _rectangularCountry(
            iso2: code,
            minLongitude: left,
            maxLongitude: right,
            minLatitude: -5,
            maxLatitude: 5,
          ),
      ];
      Future<List<int>> row(int count) async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..scale(3);
        CountryVisitMapPainter(
          countries: countries,
          countryVisitCounts: {'AA': count},
          cityMarkers: const [],
          selectedCountryIso2: null,
          showCityMarkers: false,
          colors: theme.extension<AppColorsExtension>()!,
        ).paint(canvas, const Size(360, 180));
        final picture = recorder.endRecording();
        final image = await picture.toImage(1080, 540);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        picture.dispose();
        return [
          for (var x = 528; x < 600; x++) data!.getUint32((270 * 1080 + x) * 4),
        ];
      }

      await tester.runAsync(() async {
        final empty = await row(0);
        final once = await row(1);
        expect(once.skip(12), empty.skip(12));
        expect(once.first, isNot(empty.first));
        expect(once.first, isNot(once[6]));
        int purple(int pixel) => ((pixel >> 8) & 255) - ((pixel >> 16) & 255);
        expect(purple(once[1]), greaterThan(purple(once[6]) + 40));
        final fills = {
          once[6],
          for (final n in [2, 3, 5]) (await row(n))[6],
        };
        expect(fills, hasLength(4));
      });
    });
  }

  testWidgets(
    'pinch zoom keeps transformed country taps correct and reset restores world view',
    (tester) async {
      String? selected;
      final countries = [
        _rectangularCountry(
          iso2: 'JP',
          minLongitude: 50,
          maxLongitude: 70,
          minLatitude: -10,
          maxLatitude: 10,
        ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            worldGeometryRepositoryProvider.overrideWithValue(
              _LoadedGeometryRepository(countries),
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  height: 200,
                  child: CountryVisitMap(
                    countryVisitCounts: const {'JP': 1},
                    cityMarkers: const [],
                    onCountryTap: (iso2) => selected = iso2,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final canvas = find.byKey(const ValueKey('country-visit-map-canvas'));
      final mapTopLeft = tester.getTopLeft(canvas);
      final center = mapTopLeft + const Offset(180, 100);
      final first = await tester.startGesture(
        center + const Offset(-40, 0),
        pointer: 1,
      );
      final second = await tester.startGesture(
        center + const Offset(40, 0),
        pointer: 2,
      );
      await first.moveTo(center + const Offset(-80, 0));
      await second.moveTo(center + const Offset(80, 0));
      await tester.pump();
      await first.up();
      await second.up();
      await tester.pump();

      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      final controller = viewer.transformationController!;
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1));

      final transformedCountryCenter = MatrixUtils.transformPoint(
        controller.value,
        const Offset(240, 100),
      );
      await tester.tapAt(mapTopLeft + transformedCountryCenter);
      await tester.pump();
      expect(selected, 'JP');

      await tester.tap(
        find.byKey(const ValueKey('visit-map-reset-world-view')),
      );
      await tester.pump();
      expect(controller.value, Matrix4.identity());
    },
  );

  test('small-country fallback is visited-only and rejects ambiguous taps', () {
    const size = Size(360, 180);
    final isolated = [
      _rectangularCountry(
        iso2: 'AA',
        minLongitude: -1,
        maxLongitude: 1,
        minLatitude: -1,
        maxLatitude: 1,
      ),
      _rectangularCountry(
        iso2: 'BB',
        minLongitude: 30,
        maxLongitude: 32,
        minLatitude: -1,
        maxLatitude: 1,
      ),
    ];

    expect(
      hitTestWorldCountry(
        isolated,
        size,
        const Offset(190, 90),
        fallbackCountryIso2s: const {'AA'},
      ),
      'AA',
    );
    expect(
      hitTestWorldCountry(
        isolated,
        size,
        const Offset(220, 90),
        fallbackCountryIso2s: const {'AA'},
      ),
      isNull,
    );

    final adjacent = [
      _rectangularCountry(
        iso2: 'AA',
        minLongitude: -12,
        maxLongitude: -10,
        minLatitude: -1,
        maxLatitude: 1,
      ),
      _rectangularCountry(
        iso2: 'BB',
        minLongitude: 10,
        maxLongitude: 12,
        minLatitude: -1,
        maxLatitude: 1,
      ),
    ];
    expect(
      hitTestWorldCountry(
        adjacent,
        size,
        const Offset(180, 90),
        fallbackCountryIso2s: const {'AA', 'BB'},
      ),
      isNull,
    );
  });
}

WorldCountryGeometry _rectangularCountry({
  required String iso2,
  required double minLongitude,
  required double maxLongitude,
  required double minLatitude,
  required double maxLatitude,
}) => WorldCountryGeometry(
  iso2: iso2,
  name: iso2,
  polygons: [
    [
      [
        WorldCoordinate(minLongitude, minLatitude),
        WorldCoordinate(maxLongitude, minLatitude),
        WorldCoordinate(maxLongitude, maxLatitude),
        WorldCoordinate(minLongitude, maxLatitude),
        WorldCoordinate(minLongitude, minLatitude),
      ],
    ],
  ],
);

class _LoadedGeometryRepository extends WorldGeometryRepository {
  _LoadedGeometryRepository(this.countries);

  final List<WorldCountryGeometry> countries;

  @override
  Future<Result<List<WorldCountryGeometry>, Exception>> loadCountries() =>
      SynchronousFuture(Result.success(countries));
}
