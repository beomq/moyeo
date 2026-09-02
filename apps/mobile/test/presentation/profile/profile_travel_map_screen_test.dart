import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/profile/screens/profile_travel_map_screen.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_trip_map_locations.dart';

void main() {
  testWidgets('상세 지도는 도시 폴리곤과 여행 마커를 함께 표시한다', (tester) async {
    String? openedTripId;

    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: ProfileTravelMapView(
          regions: const [_tokyoRegion],
          onOpenTrip: (tripId) => openedTripId = tripId,
          tileProvider: _TransparentTileProvider(),
        ),
      ),
    );

    expect(find.text('여행 지도'), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) => widget is PolygonLayer<TripMapRegion>),
      findsOneWidget,
    );
    expect(find.byType(MarkerLayer), findsOneWidget);
    expect(find.byType(CircleLayer), findsNothing);
    expect(
      find.byKey(const ValueKey('travel-map-marker-semantics-도쿄')),
      findsOneWidget,
    );
    expect(find.text('2'), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('travel-map-marker-도쿄')));
    await tester.pumpAndSettle();

    expect(find.text('도쿄 여행 기록'), findsOneWidget);
    expect(find.text('도쿄 봄 여행'), findsOneWidget);
    expect(find.text('도쿄 겨울 여행'), findsOneWidget);

    await tester.tap(find.text('도쿄 봄 여행'));
    expect(openedTripId, 'tokyo-spring');
  });

  testWidgets('도시 기록이 없으면 상세 지도의 빈 상태를 표시한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: ProfileTravelMapView(
          regions: const [],
          onOpenTrip: _ignoreTrip,
          tileProvider: _TransparentTileProvider(),
        ),
      ),
    );

    expect(find.text('아직 지도에 표시할 도시가 없어요'), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) => widget is PolygonLayer<TripMapRegion>),
      findsNothing,
    );
  });

  testWidgets('가까운 도시 마커는 서로 다른 정렬로 충돌을 피한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: ProfileTravelMapView(
          regions: const [_tokyoRegion, _nearTokyoRegion],
          onOpenTrip: _ignoreTrip,
          tileProvider: _TransparentTileProvider(),
        ),
      ),
    );

    final layer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    final alignments = layer.markers.map((marker) => marker.alignment).toSet();

    expect(layer.markers, hasLength(2));
    expect(alignments, hasLength(2));
    expect(alignments, isNot(contains(Alignment.center)));
  });
}

void _ignoreTrip(String tripId) {}

const _tokyoRegion = TripMapRegion(
  cityName: '도쿄',
  center: CityBoundaryPoint(latitude: 35.6762, longitude: 139.6503),
  boundaryPoints: [
    CityBoundaryPoint(latitude: 35.55, longitude: 139.50),
    CityBoundaryPoint(latitude: 35.82, longitude: 139.50),
    CityBoundaryPoint(latitude: 35.82, longitude: 139.85),
    CityBoundaryPoint(latitude: 35.55, longitude: 139.85),
  ],
  trips: [
    TripMapRecord(tripId: 'tokyo-spring', title: '도쿄 봄 여행'),
    TripMapRecord(tripId: 'tokyo-winter', title: '도쿄 겨울 여행'),
  ],
);

const _nearTokyoRegion = TripMapRegion(
  cityName: '요코하마',
  center: CityBoundaryPoint(latitude: 35.4437, longitude: 139.6380),
  boundaryPoints: [
    CityBoundaryPoint(latitude: 35.40, longitude: 139.58),
    CityBoundaryPoint(latitude: 35.49, longitude: 139.58),
    CityBoundaryPoint(latitude: 35.49, longitude: 139.70),
    CityBoundaryPoint(latitude: 35.40, longitude: 139.70),
  ],
  trips: [TripMapRecord(tripId: 'yokohama', title: '요코하마 여행')],
);

class _TransparentTileProvider extends TileProvider {
  static final _tile = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(_tile);
}
