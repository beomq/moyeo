import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_trip_map_locations.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/widgets/profile_budget_card.dart';
import 'package:moyeo/presentation/profile/widgets/profile_category_stats_card.dart';
import 'package:moyeo/presentation/profile/widgets/profile_travel_map_preview.dart';

void main() {
  for (final (amounts, labels) in [
    ([356000, 248600, 117800, 90000], [44, 31, 14, 11]),
    ([1, 1, 1, 0], [34, 33, 33, 0]),
    ([0, 7, 0, 0], [100, 0, 0, 0]),
  ]) {
    testWidgets('카테고리 비율은 합쳐서 100%가 된다 · $amounts', (tester) async {
      final stats = MyPageStats(
        totalSpending: amounts.reduce((a, b) => a + b).toDouble(),
        categorySpending: Map.fromIterables([
          '숙박',
          '식비',
          '교통',
          '쇼핑',
        ], amounts.map((value) => value.toDouble())),
      );
      await tester.pumpWidget(_ProfileStatsHarness(stats: stats));
      final percentages = tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => RegExp(r'\((\d+)%\)').firstMatch(text.data ?? ''))
          .whereType<RegExpMatch>()
          .map((match) => int.parse(match[1]!));
      expect(percentages, labels);
    });
  }

  testWidgets('개인 부담액 의미를 설명하는 문구를 표시한다', (tester) async {
    const stats = MyPageStats(
      totalSpending: 185000,
      categorySpending: {'식비': 40000, '숙박': 120000, '쇼핑': 25000},
      baseCurrency: 'KRW',
    );

    await tester.pumpWidget(_ProfileStatsHarness(stats: stats));

    expect(find.text('내가 부담한 누적 여행비'), findsOneWidget);
    expect(find.text('정산 배분액과 내 비공개 경비 합산 · 입금/공금/미배분 제외'), findsOneWidget);
    expect(find.text('내 지출 카테고리'), findsOneWidget);
    expect(find.text('여행 누적 총 지출'), findsNothing);
    expect(find.text('카테고리별 지출 통계'), findsNothing);
  });

  testWidgets('개인 부담액이 없으면 정산 기준 빈 상태를 표시한다', (tester) async {
    await tester.pumpWidget(const _ProfileStatsHarness(stats: MyPageStats()));

    expect(find.text('정산 배분된 개인 경비가 없습니다.'), findsOneWidget);
    expect(find.text('등록된 지출 내역이 없습니다.'), findsNothing);
  });

  testWidgets('기준 환율 사용 사실을 여행비 카드에 공개한다', (tester) async {
    const stats = MyPageStats(fallbackCurrencies: {'JPY'});

    await tester.pumpWidget(const _ProfileStatsHarness(stats: stats));

    expect(find.text('일부 환율은 기준 환율로 계산됨'), findsOneWidget);
    final disclosure = tester.widget<Text>(find.text('일부 환율은 기준 환율로 계산됨'));
    expect(disclosure.style?.color, const Color(0xFF6B7280));
  });

  testWidgets('다크 테마의 여행비 라벨과 지도 제목이 고대비 토큰을 사용한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: darkTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                const ProfileBudgetCard(stats: MyPageStats()),
                ProfileTravelMapPreview(
                  regions: const [_tokyoRegion],
                  onTap: _doNothing,
                  tileProvider: _TransparentTileProvider(),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(
      tester.widget<Text>(find.text('내가 부담한 누적 여행비')).style?.color,
      const Color(0xFF9090A8),
    );
    expect(
      tester.widget<Text>(find.text('나의 여행 지도')).style?.color,
      const Color(0xFFE8E8F0),
    );
  });

  testWidgets('도시 여행 기록이 없으면 작은 지도 미리보기만 표시한다', (tester) async {
    await tester.pumpWidget(
      const _MapHarness(
        child: ProfileTravelMapPreview(regions: [], onTap: _doNothing),
      ),
    );

    expect(find.text('나의 여행 지도'), findsOneWidget);
    expect(find.text('기록된 도시가 아직 없어요'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  testWidgets('극대 글자 설정에서도 지도 미리보기 글자를 1.35배로 제한한다', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(3.2)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: ProfileTravelMapPreview(regions: [], onTap: _doNothing),
            ),
          ),
        ),
      ),
    );

    final title = tester.renderObject<RenderParagraph>(find.text('나의 여행 지도'));
    expect(title.textScaler.scale(1), 1.35);
    expect(tester.takeException(), isNull);
  });

  testWidgets('지도 미리보기는 폴리곤만 보여주고 탭하면 상세 화면을 연다', (tester) async {
    final semantics = tester.ensureSemantics();
    var opened = false;

    await tester.pumpWidget(
      _MapHarness(
        child: ProfileTravelMapPreview(
          regions: const [_tokyoRegion],
          onTap: () => opened = true,
          tileProvider: _TransparentTileProvider(),
        ),
      ),
    );

    expect(
      find.byWidgetPredicate((widget) => widget is PolygonLayer<TripMapRegion>),
      findsOneWidget,
    );
    expect(find.byType(CircleLayer), findsNothing);
    expect(find.byType(MarkerLayer), findsNothing);
    expect(find.text('도쿄 봄 여행'), findsNothing);
    expect(find.text('2번의 여행'), findsNothing);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(tester.widget<TileLayer>(find.byType(TileLayer)).panBuffer, 0);
    final preview = find.byKey(const ValueKey('profile-travel-map-preview'));
    expect(tester.getSemantics(preview).label, contains('여행 지도 상세 보기'));
    await tester.tap(preview);
    expect(opened, isTrue);
    semantics.dispose();
  });

  test('Android 지도 타일에는 인터넷만 필요하고 위치 권한은 없다', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    expect(
      manifest,
      contains(
        '<uses-permission android:name="android.permission.INTERNET" />',
      ),
    );
    expect(
      manifest,
      isNot(contains('android.permission.ACCESS_FINE_LOCATION')),
    );
    expect(
      manifest,
      isNot(contains('android.permission.ACCESS_COARSE_LOCATION')),
    );
  });
}

class _ProfileStatsHarness extends StatelessWidget {
  final MyPageStats stats;

  const _ProfileStatsHarness({required this.stats});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ProfileBudgetCard(stats: stats),
            const SizedBox(height: 16),
            ProfileCategoryStatsCard(stats: stats),
          ],
        ),
      ),
    );
  }
}

class _MapHarness extends StatelessWidget {
  final Widget child;

  const _MapHarness({required this.child});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    );
  }
}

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

void _doNothing() {}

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
