import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:moyeo/presentation/visit_share/visit_share_controller.dart';
import 'package:moyeo/presentation/visit_share/visit_share_screen.dart';
import 'package:moyeo/presentation/visit_share/visit_share_service.dart';

void main() {
  setUpAll(_loadSuitFonts);

  testWidgets('접은 화면에서 공유할 그림과 공유 버튼이 가려지지 않는다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(466, 678);
    tester.view.padding = tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
    tester.platformDispatcher.textScaleFactorTestValue = 1.2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, service: _FakeShareService(), physicalSize: const Size(466,678));
    expect(tester.getTopRight(find.byKey(const ValueKey('visit-share-export'))).dx,lessThanOrEqualTo(382));
    final share = find.widgetWithText(ElevatedButton,'공유 이미지 만들기');
    await tester.scrollUntilVisible(share,300,scrollable:find.byType(Scrollable).first);
    expect(tester.getTopRight(share).dx,lessThanOrEqualTo(382));
  });

  testWidgets('도시까지 고르고 지도를 꺼도 도시 이름이 남는다고 알린다', (tester) async {
    await _pump(tester, service: _FakeShareService());
    await tester.tap(find.text('국가와 도시 공유'));
    await tester.pumpAndSettle();
    final map = find.widgetWithText(SwitchListTile, '지도');
    await tester.scrollUntilVisible(map, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final warning = find.textContaining('지도를 빼도 도시 이름은 남아요.');
    expect(warning, findsNothing);
    await tester.tap(map);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('공유 이미지 만들기'), 250, scrollable: find.byType(Scrollable).first);
    expect(warning, findsOneWidget);
    expect(find.text('도시 이름과 방문 횟수 · 국가 수 · 도시 수 · 여행 수 · 서비스 이름'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('visit-share-export')), matching: warning), findsNothing);
    await tester.scrollUntilVisible(map, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(map);
    await tester.pumpAndSettle();
    expect(warning, findsNothing);
  });

  testWidgets('모든 공유 설정에서 그림 안의 공개 항목과 안내가 같다', (tester) async {
    for (final hasCities in [false, true]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, service: _FakeShareService(), physicalSize: const Size(390,1800), destinations: hasCities ? [_destination] : []);
      final controls = ProviderScope.containerOf(tester.element(find.byType(VisitShareScreen)),listen:false).read(visitShareControllerProvider.notifier);
      final preview = find.byKey(const ValueKey('visit-share-export'));
      for (final scope in VisitShareScope.values) {
        controls.selectScope(scope);
        for (final ratio in VisitShareRatio.values) {
          controls.selectRatio(ratio);
          for (var flags=0;flags<32;flags++) {
            controls.setIncludeMap(flags & 1 != 0);
            controls.setIncludeCountryCount(flags & 2 != 0);
            controls.setIncludeJourneyCount(flags & 4 != 0);
            controls.setIncludeNickname(flags & 8 != 0);
            controls.setIncludeServiceName(flags & 16 != 0);
            await tester.pumpAndSettle();
            final scenario = '$hasCities-$scope-$ratio-$flags';
            final texts = tester.widgetList<Text>(find.descendant(of:preview,matching:find.byType(Text))).map((t)=>t.data).join(' ');
            final shown = [
              if (find.descendant(of:preview,matching:find.byType(CountryVisitMap)).evaluate().isNotEmpty) '지도',
              if (texts.contains('Milan 2회')) '도시 이름과 방문 횟수',
              if (texts.contains('개 국가')) '국가 수',
              if (texts.contains('개 도시')) '도시 수',
              if (texts.contains('번의 여행')) '여행 수',
              if (texts.contains('Ada의')) '닉네임',
              if (texts.contains('Moyeo')) '서비스 이름',
            ];
            final note = find.ancestor(of:find.text('공유할 그림에 들어가는 것'), matching:find.byType(Column)).first;
            expect(find.descendant(of:note,matching:find.text(shown.isEmpty ? '제목' : shown.join(' · '))), findsOneWidget,reason:scenario);
          }
        }
      }
    }
  });

  testWidgets(
    'safe defaults expose controls and whitelist country-only pixels',
    (tester) async {
      await _pump(tester, service: _FakeShareService());

      expect(find.text('국가만 공유 (기본)'), findsOneWidget);
      expect(find.text('국가와 도시 공유'), findsOneWidget);
      expect(find.text('세로형 4:5'), findsOneWidget);
      expect(find.text('정사각형 1:1'), findsOneWidget);
      final map = tester.widget<CountryVisitMap>(
        find.descendant(
          of: find.byKey(const ValueKey('visit-share-export')),
          matching: find.byType(CountryVisitMap),
        ),
      );
      expect(map.showCityMarkers, isFalse);
      expect(map.cityMarkers, isEmpty);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('visit-share-export')),
          matching: find.text('Milan'),
        ),
        findsNothing,
      );
      expect(find.text('Ada의 여행 지도'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('share-nickname-control')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(const ValueKey('share-nickname-control')),
        findsOneWidget,
      );
      for (final forbidden in [
        '비밀 여행',
        '2026-06-01',
        '동행인',
        '120000원',
        '비밀 메모',
      ]) {
        expect(find.textContaining(forbidden), findsNothing);
      }
    },
  );

  testWidgets(
    'city and nickname data enter export only after explicit controls',
    (tester) async {
      await _pump(tester, service: _FakeShareService());

      await tester.tap(find.text('국가와 도시 공유'));
      await tester.pump();
      var map = tester.widget<CountryVisitMap>(
        find.descendant(
          of: find.byKey(const ValueKey('visit-share-export')),
          matching: find.byType(CountryVisitMap),
        ),
      );
      expect(map.showCityMarkers, isTrue);
      expect(map.cityMarkers.single.label, 'Milan');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('visit-share-export')),
          matching: find.textContaining('Milan 2회'),
        ),
        findsOneWidget,
      );

      final nickname = find.byKey(const ValueKey('share-nickname-control'));
      await tester.scrollUntilVisible(
        nickname.hitTestable(),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(nickname.hitTestable());
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('visit-share-export')),
          matching: find.text('Ada의 여행 지도'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('preview switches between exact 4:5 and 1:1 ratios', (
    tester,
  ) async {
    await _pump(tester, service: _FakeShareService());
    final preview = find.byKey(
      const ValueKey('visit-share-export-aspect-ratio'),
    );
    var size = tester.getSize(preview);
    expect(size.width / size.height, closeTo(4 / 5, 0.001));

    await tester.tap(find.byKey(const ValueKey('share-ratio-1-1')));
    await tester.pump();
    size = tester.getSize(preview);
    expect(size.width / size.height, closeTo(1, 0.001));
  });

  testWidgets('production renderer exports the rendered preview as PNG', (
    tester,
  ) async {
    await _pump(tester, service: _FakeShareService());
    RenderObject? renderObject = tester.renderObject(
      find.byKey(const ValueKey('visit-share-export-aspect-ratio')),
    );
    while (renderObject is! RenderRepaintBoundary) {
      renderObject = renderObject?.parent;
    }
    final boundary = renderObject;
    final bytes = await tester.runAsync(
      () => const VisitShareImageRenderer().renderPng(boundary, pixelRatio: 1),
    );
    expect(bytes, isNotNull);
    expect(bytes!.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
  });

  testWidgets('PNG hides confirmed cities by default and never infers quick-only pins', (
    tester,
  ) async {
    final service = _FakeShareService();
    Future<Uint8List> capture() async {
      RenderObject? object = tester.renderObject(
        find.byKey(const ValueKey('visit-share-export-aspect-ratio')),
      );
      while (object is! RenderRepaintBoundary) {
        object = object!.parent;
      }
      final boundary = object;
      return (await tester.runAsync(
        () => const VisitShareImageRenderer().renderPng(boundary, pixelRatio: 1),
      ))!;
    }

    await _pump(tester, service: service, destinations: const []);
    final quickDefault = await capture();
    await tester.tap(find.text('국가와 도시 공유'));
    await tester.pumpAndSettle();
    final quickOptIn = await capture();
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, service: service);
    expect(await capture(), orderedEquals(quickDefault));
    await tester.tap(find.text('국가와 도시 공유'));
    await tester.pumpAndSettle();
    expect(await capture(), isNot(orderedEquals(quickOptIn)));
    expect(service.calls, 0);
  });

  testWidgets(
    'renders PNG and sends bytes plus iPad origin to injected gateway',
    (tester) async {
      final service = _FakeShareService(
        result: VisitNativeShareResult.dismissed,
      );
      final shared = service.called.future;
      await _pump(
        tester,
        service: service,
        imageRenderer: const _FakeImageRenderer(),
      );
      final shareButton = find.text('공유 이미지 만들기');
      await tester.scrollUntilVisible(
        shareButton,
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(shareButton);
      await tester.pump();
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(VisitShareScreen)),
      );
      expect(
        container.read(visitShareControllerProvider).actionStatus,
        isNot(VisitShareActionStatus.error),
      );
      await tester.runAsync(() => shared.timeout(const Duration(seconds: 5)));
      await tester.pump();

      expect(service.calls, 1);
      expect(service.bytes, isNotNull);
      expect(service.bytes!.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(service.origin, isNotNull);
      expect(service.origin!.width, greaterThan(0));
      expect(service.origin!.height, greaterThanOrEqualTo(44));
      expect(find.text('공유가 취소됐어요.'), findsOneWidget);
      expect(find.text('공유를 완료했어요.'), findsNothing);
    },
  );

  testWidgets('country-only export has stable dark render evidence', (
    tester,
  ) async {
    await _pump(
      tester,
      service: _FakeShareService(),
      theme: darkTheme,
      physicalSize: const Size(390, 844),
    );
    await expectLater(
      find.byKey(const ValueKey('visit-share-export')),
      matchesGoldenFile('goldens/visit_share/country_only_dark.png'),
    );
  });
}

Future<void> _loadSuitFonts() async {
  final loader =
      FontLoader('SUIT')
        ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Medium.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Bold.ttf'));
  await loader.load();
}

Future<void> _pump(
  WidgetTester tester, {
  required VisitShareService service,
  ThemeData? theme,
  VisitShareImageRenderer? imageRenderer,
  List<PersonalVisitDestination>? destinations,
  Size physicalSize = const Size(390, 844),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = physicalSize;
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        worldGeometryRepositoryProvider.overrideWithValue(
          WorldGeometryRepository(bundle: _GeometryBundle()),
        ),
        visitMapAccountKeyProvider.overrideWithValue(
          'visit-share-test-account',
        ),
        visitShareServiceProvider.overrideWithValue(service),
        if (imageRenderer != null)
          visitShareImageRendererProvider.overrideWithValue(imageRenderer),
      ],
      child: MaterialApp(
        theme: theme ?? lightTheme,
        home: VisitShareScreen(
          summary: _summary,
          destinations: destinations ?? [_destination],
          nickname: 'Ada',
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pumpAndSettle();
}

class _GeometryBundle extends CachingAssetBundle {
  static const _geoJson = '''
{"type":"FeatureCollection","features":[
  {"type":"Feature","properties":{"name":"Italy","iso2":"IT"},"geometry":{"type":"Polygon","coordinates":[[[7,47],[13,47],[18,40],[16,37],[12,42],[7,47]]]}},
  {"type":"Feature","properties":{"name":"Switzerland","iso2":"CH"},"geometry":{"type":"Polygon","coordinates":[[[5,48],[11,48],[11,45],[5,45],[5,48]]]}}
]}
''';

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(utf8.encode(_geoJson)));
}

class _FakeImageRenderer extends VisitShareImageRenderer {
  const _FakeImageRenderer();

  @override
  Future<Uint8List> renderPng(
    RenderRepaintBoundary boundary, {
    double pixelRatio = 3,
  }) async => Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
}

class _FakeShareService implements VisitShareService {
  _FakeShareService({this.result = VisitNativeShareResult.success});

  final VisitNativeShareResult result;
  final called = Completer<void>();
  int calls = 0;
  Uint8List? bytes;
  Rect? origin;

  @override
  Future<VisitNativeShareResult> sharePng({
    required Uint8List pngBytes,
    required Rect sharePositionOrigin,
  }) async {
    calls++;
    bytes = pngBytes;
    origin = sharePositionOrigin;
    if (!called.isCompleted) called.complete();
    return result;
  }
}

const _summary = PersonalVisitSummary(
  journeyCount: 3,
  countries: [PersonalVisitCountrySummary(countryIso2: 'IT', visitCount: 2)],
  cities: [
    PersonalVisitCitySummary(cityId: 'milan', countryIso2: 'IT', visitCount: 2),
  ],
);

final _destination = PersonalVisitDestination(
  id: 'destination-id',
  journeyId: 'journey-id',
  sourceStopId: 'legacy-trip-stop-id',
  destinationId: 'milan-destination',
  countryIso2: 'IT',
  admin1Code: '25',
  cityId: 'milan',
  cityName: 'Milan',
  latitude: 45.4642,
  longitude: 9.19,
  timezone: 'Europe/Rome',
  visitKind: PersonalVisitKind.visited,
  localStartDate: DateTime(2026, 6),
  localEndDate: DateTime(2026, 6, 4),
);
