// Baseline probe for the travel-destination picker and the personal visit map.
//
// It wires the real widgets, controllers and repositories to a local
// recording HTTP stub (`http://test.invalid`) and prints `PROBE ...` lines with
// the observed request counts, labels and paint counts. It never connects to a
// real account or host. Wall times are observations, not device benchmarks.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/personal_visit_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_controller.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/country_visit_detail_screen.dart';
import 'package:moyeo/presentation/visit_map/personal_visit_map_screen.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _testTimeout = Timeout(Duration(seconds: 90));

void _probe(String key, Object? value) =>
    debugPrint('PROBE $key ${jsonEncode(value)}', wrapWidth: null);

void main() {
  group('visit map baseline', () {
    for (final count in const [0, 1, 1001]) {
      _mapTest('cold map screen with $count visited destinations', (
        tester,
      ) async {
        _phoneSurface(tester);
        final harness = await _harness(tester, _mapHandler(count));
        addTearDown(harness.dispose);
        await tester.pumpWidget(_mapApp(harness));

        final stopwatch = Stopwatch()..start();
        var pumps = 0;
        int? loadingFrame;
        int? contentFrame;
        int? canvasFrame;
        for (; pumps < 120; pumps++) {
          await _frame(tester);
          if (loadingFrame == null &&
              find.text('방문 지도를 불러오는 중...').evaluate().isNotEmpty) {
            loadingFrame = pumps;
          }
          if (contentFrame == null &&
              (find.text('내가 걸어온 세계').evaluate().isNotEmpty ||
                  find.text('아직 색칠한 나라가 없어요').evaluate().isNotEmpty)) {
            contentFrame = pumps;
          }
          if (canvasFrame == null &&
              find
                  .byKey(const ValueKey('country-visit-map-canvas'))
                  .evaluate()
                  .isNotEmpty) {
            canvasFrame = pumps;
          }
          if (contentFrame != null &&
              (count == 0 || canvasFrame != null) &&
              !tester.binding.hasScheduledFrame) {
            break;
          }
        }
        stopwatch.stop();
        await _frame(tester);
        await _frame(tester);

        _probe('map.cold.$count', {
          'requests': harness.tally(),
          'pumpsToLoading': loadingFrame,
          'pumpsToContent': contentFrame,
          'pumpsToMapCanvas': canvasFrame,
          'mapPaints': _mapPaints,
          'wallMsToContent': stopwatch.elapsedMilliseconds,
          'summaryLine': _texts(find.textContaining('개국 ·')),
          'tripCountTexts': _texts(find.textContaining('번의 여행')),
          'emptyState': find.text('아직 색칠한 나라가 없어요').evaluate().isNotEmpty,
          'mapCanvasPresent':
              find
                  .byKey(const ValueKey('country-visit-map-canvas'))
                  .evaluate()
                  .isNotEmpty,
        });
        expect(harness.tally(), _overviewRequests);
        expect(
          find.text('아직 색칠한 나라가 없어요'),
          count == 0 ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('country-visit-map-canvas')),
          count == 0 ? findsNothing : findsOneWidget,
        );
        expect(_mapPaints, count == 0 ? isZero : greaterThan(0));
        final country = find.byKey(const ValueKey('visit-country-JP'));
        expect(country, count == 0 ? findsNothing : findsOneWidget);
        if (count > 0) {
          expect(
            find.text('1개국 · 1개 도시 · ${(count + 1) ~/ 2}번의 여행'),
            findsOneWidget,
          );
          await tester.tap(country);
          final journey = find.byKey(const ValueKey('visit-journey-journey-0'));
          await _pumpUntil(
            tester,
            () => journey.evaluate().isNotEmpty,
            'first Japanese journey',
          );
          expect(harness.tally(), {
            ..._overviewRequests,
            'my_visit_country_page': 1,
          });
          expect(harness.requests.last.body, {
            'p_iso2': 'JP',
            'p_after_journey_id': null,
            'p_limit': 30,
          });
        }
        harness.expectLocalOnly();
      });
    }

    _mapTest('failed first load then retry', (tester) async {
      _phoneSurface(tester);
      var summaryCalls = 0;
      final inner = _mapHandler(1);
      final harness = await _harness(tester, (rpc) {
        if (rpc.endpoint == 'get_my_visit_summary' && ++summaryCalls == 1) {
          return const _Failure();
        }
        return inner(rpc);
      });
      addTearDown(harness.dispose);
      await tester.pumpWidget(_mapApp(harness));
      await _pumpUntil(
        tester,
        () => find.byType(AppErrorState).evaluate().isNotEmpty,
        'error state',
      );
      final afterFailure = {
        'requests': harness.tally(),
        'errorShown': find.byType(AppErrorState).evaluate().isNotEmpty,
        'message': _texts(
          find.descendant(
            of: find.byType(AppErrorState),
            matching: find.byType(Text),
          ),
        ),
      };
      expect(harness.tally(), _overviewRequests);
      expect(find.text('방문 지도를 불러오지 못했어요.'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AppErrorState),
          matching: find.byWidgetPredicate(
            (widget) => widget is ButtonStyleButton,
          ),
        ),
      );
      await _pumpUntil(tester, () => _mapReady(), 'map content after retry');
      expect(harness.tally(), {
        for (final key in _overviewRequests.keys) key: 2,
      });
      expect(find.text('1개국 · 1개 도시 · 1번의 여행'), findsOneWidget);
      expect(find.byType(AppErrorState), findsNothing);
      _probe('map.retry', {
        'afterFailure': afterFailure,
        'afterRetry': harness.tally(),
        'contentShown': find.text('내가 걸어온 세계').evaluate().isNotEmpty,
        'mapPaints': _mapPaints,
      });
      harness.expectLocalOnly();
    });

    _mapTest('screen closed while the summary request is in flight', (
      tester,
    ) async {
      _phoneSurface(tester);
      final gate = Completer<void>();
      final inner = _mapHandler(1);
      final harness = await _harness(tester, (rpc) async {
        if (rpc.endpoint == 'get_my_visit_summary') await gate.future;
        return inner(rpc);
      });
      addTearDown(harness.dispose);
      await tester.pumpWidget(_mapApp(harness));
      await _pumpUntil(
        tester,
        () => harness.count('get_my_visit_summary') > 0,
        'summary request issued',
      );
      final inFlight = harness.tally();
      expect(inFlight, _overviewRequests);
      await tester.pumpWidget(const SizedBox());
      gate.complete();
      // Absence of further work can only be observed over a bounded window.
      for (var frame = 0; frame < 50; frame++) {
        await _frame(tester);
      }
      final exception = tester.takeException();
      expect(exception, isNull);
      expect(harness.tally(), inFlight);
      expect(find.byType(PersonalVisitMapScreen), findsNothing);
      _probe('map.closedWhileLoading', {
        'inFlight': inFlight,
        'afterRelease': harness.tally(),
        'uncaughtException': exception?.toString(),
      });
      harness.expectLocalOnly();
    });
  });

  group('city picker baseline', () {
    testWidgets(
      'cold open, country switch, selection and reopen roundtrip',
      timeout: _testTimeout,
      (tester) async {
        _phoneSurface(tester);
        final harness = await _harness(tester, _catalogHandler());
        addTearDown(harness.dispose);
        List<GlobalDestinationSelection>? result;
        await tester.pumpWidget(
          ProviderScope(
            overrides: _pickerOverrides(harness),
            child: MaterialApp(
              theme: lightTheme,
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: ElevatedButton(
                        key: const Key('open-picker'),
                        onPressed: () async {
                          result = await Navigator.of(
                            context,
                          ).push<List<GlobalDestinationSelection>>(
                            MaterialPageRoute(
                              builder:
                                  (_) => GlobalCityPickerScreen(
                                    initialSelections: result ?? const [],
                                  ),
                            ),
                          );
                        },
                        child: const Text('open'),
                      ),
                    ),
              ),
            ),
          ),
        );

        var mark = 0;
        Map<String, int> delta() {
          final counts = harness.tally(since: mark);
          mark = harness.requests.length;
          return counts;
        }

        await tester.tap(find.byKey(const Key('open-picker')));
        await _pumpUntil(
          tester,
          () => find.text('JP City 0000').evaluate().isNotEmpty,
          'first Japanese city',
        );
        _probe('picker.cold', {
          'requests': delta(),
          'header': _texts(find.textContaining('주요 여행지')),
          'cityRowsBuilt': find.byType(Checkbox).evaluate().length,
        });
        expect(find.text('일본 주요 여행지'), findsOneWidget);
        expect(find.byType(Checkbox), findsNWidgets(3));
        await tester.tap(find.text('스위스'));
        await _pumpUntil(
          tester,
          () => find.text('CH City 0000').evaluate().isNotEmpty,
          'first Swiss city',
        );
        expect(find.text('스위스 주요 여행지'), findsOneWidget);
        expect(delta(), {'discover_destinations': 1});

        await tester.tap(find.text('CH City 0000'));
        await _pumpUntil(
          tester,
          () => find.text('1곳').evaluate().isNotEmpty,
          'selection summary',
        );
        _probe('picker.selectedFirstCity', {
          'requests': delta(),
          'summary': _texts(find.textContaining('선택한 도시')),
          'chip': _texts(find.textContaining('· CH')),
        });

        await tester.tap(find.text('이탈리아'));
        await _pumpUntil(
          tester,
          () => find.text('IT City 0000').evaluate().isNotEmpty,
          'first Italian city',
        );
        _probe('picker.switchToItaly', {
          'requests': delta(),
          'header': _texts(find.textContaining('주요 여행지')),
        });
        expect(find.text('이탈리아 주요 여행지'), findsOneWidget);
        expect(find.byType(Checkbox), findsNWidgets(3));

        await tester.tap(find.text('스위스'));
        await _pumpUntil(
          tester,
          () => find.text('CH City 0000').evaluate().isNotEmpty,
          'Swiss cities again',
        );
        final firstBox = tester.widget<Checkbox>(find.byType(Checkbox).first);
        expect(firstBox.value, isTrue);
        _probe('picker.backToSwitzerland', {
          'requests': delta(),
          'firstCityStillChecked': firstBox.value,
          'summary': _texts(find.textContaining('선택한 도시')),
        });

        await tester.tap(find.byKey(const Key('city-picker-submit')));
        await _pumpUntil(
          tester,
          () =>
              find
                  .byType(GlobalCityPickerScreen, skipOffstage: false)
                  .evaluate()
                  .isEmpty,
          'picker route popped',
        );
        _probe('picker.submitted', {
          'requests': delta(),
          'selections': [
            for (final item in result ?? const <GlobalDestinationSelection>[])
              {
                'key': item.key,
                'countryIso2': item.countryIso2,
                'countryName': item.countryName,
                'displayName': item.displayName,
                'currency': item.defaultCurrency,
                'timezone': item.timezone,
              },
          ],
        });

        await tester.tap(find.byKey(const Key('open-picker')));
        await _pumpUntil(
          tester,
          () =>
              find.byType(GlobalCityPickerScreen).evaluate().isNotEmpty &&
              find.text('CH City 0000').evaluate().isNotEmpty &&
              find.text('1곳').evaluate().isNotEmpty,
          'reopened picker with prior selection',
        );
        _probe('picker.reopenedWithResult', {
          'requests': delta(),
          'summary': _texts(find.textContaining('선택한 도시')),
          'chip': _texts(find.textContaining('· CH')),
          'firstCityChecked':
              tester.widget<Checkbox>(find.byType(Checkbox).first).value,
        });
        harness.expectLocalOnly();
        expect(result, isNotNull);
        expect(result, hasLength(1));
        final item = result!.single;
        expect(
          [
            item.key,
            item.countryIso2,
            item.countryName,
            item.displayName,
            item.defaultCurrency,
            item.timezone,
          ],
          ['ch-0000', 'CH', '스위스', 'CH City 0000', 'CHF', 'UTC'],
        );
        expect(find.text('CH City 0000 · CH ×'), findsOneWidget);
        expect(
          tester.widget<Checkbox>(find.byType(Checkbox).first).value,
          isTrue,
        );
      },
    );

    test(
      '1,023 catalog destinations paged through the controller',
      timeout: _testTimeout,
      () async {
        final harness = _Harness(_catalogHandler());
        addTearDown(harness.dispose);
        final container = ProviderContainer(
          overrides: _pickerOverrides(harness),
        );
        addTearDown(container.dispose);
        final subscription = container.listen(
          globalCityPickerControllerProvider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final controller = container.read(
          globalCityPickerControllerProvider.notifier,
        );

        final stopwatch = Stopwatch()..start();
        await controller.initialize(const []);
        final coldRequests = harness.tally();
        controller.setQuery('City 0399');
        await controller.search();
        expect(
          container
              .read(globalCityPickerControllerProvider)
              .cities
              .map((c) => c.cityId),
          ['ch-0399', 'it-0399'],
        );
        final searchStart = harness.requests.length;
        controller.setQuery('City');
        await controller.search();
        var loaded = container.read(globalCityPickerControllerProvider).cities;
        var pages = 1;
        while (container.read(globalCityPickerControllerProvider).hasMore) {
          expect(pages, lessThan(35));
          expect(loaded, hasLength(30 * pages));
          await controller.loadMore();
          pages++;
          loaded = container.read(globalCityPickerControllerProvider).cities;
        }
        stopwatch.stop();
        _probe('picker.catalogPaging', {
          'coldRequests': coldRequests,
          'allRequests': harness.tally(),
          'globalSearchPages': pages,
          'citiesLoaded': loaded.length,
          'distinctCityIds': loaded.map((city) => city.cityId).toSet().length,
          'wallMs': stopwatch.elapsedMilliseconds,
        });
        harness.expectLocalOnly();
        expect(loaded.length, 1023);
        expect(pages, 35);
        expect(harness.tally(since: searchStart), {
          'discover_destinations': 35,
        });
        expect(
          loaded.map((city) => city.cityId).toSet(),
          _catalog.map((row) => row['city_id']).toSet(),
        );
        expect(
          container.read(globalCityPickerControllerProvider).error,
          isNull,
        );
      },
    );

    test(
      'rapid country switch with out-of-order responses',
      timeout: _testTimeout,
      () async {
        final gate = Completer<void>();
        final italyStarted = Completer<void>();
        final inner = _catalogHandler();
        final harness = _Harness((rpc) async {
          if (rpc.endpoint == 'discover_destinations' &&
              rpc.body['p_country_iso2'] == 'IT') {
            italyStarted.complete();
            await gate.future;
          }
          return inner(rpc);
        });
        addTearDown(harness.dispose);
        final container = ProviderContainer(
          overrides: _pickerOverrides(harness),
        );
        addTearDown(container.dispose);
        final subscription = container.listen(
          globalCityPickerControllerProvider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final controller = container.read(
          globalCityPickerControllerProvider.notifier,
        );
        await controller.initialize(const []);

        final italy = controller.selectCountry('IT');
        await italyStarted.future.timeout(const Duration(seconds: 3));
        final pending = container.read(globalCityPickerControllerProvider);
        expect(pending.activeCountryIso2, 'IT');
        expect(pending.loadingCities, isTrue);
        expect(pending.cities, isEmpty);
        final switzerland = controller.selectCountry('CH');
        await switzerland;
        _expectFeatured(
          container.read(globalCityPickerControllerProvider),
          'CH',
        );
        gate.complete();
        await italy;
        final state = container.read(globalCityPickerControllerProvider);
        _probe('picker.rapidSwitch', {
          'requests': harness.tally(),
          'activeCountry': state.activeCountryIso2,
          'firstCity': state.cities.firstOrNull?.name,
          'cityCountries':
              state.cities.map((c) => c.countryIso2).toSet().toList(),
          'loadingCities': state.loadingCities,
        });
        harness.expectLocalOnly();
        expect(state.activeCountryIso2, 'CH');
        _expectFeatured(state, 'CH');
        expect(harness.count('discover_destinations'), 3);
      },
    );

    test(
      'malformed featured response shows retry, not an empty success',
      timeout: _testTimeout,
      () async {
        var calls = 0;
        final inner = _catalogHandler();
        final harness = _Harness((rpc) {
          if (rpc.endpoint == 'discover_destinations' && ++calls == 1) {
            return {'rows': []}; // Missing the mandatory next field.
          }
          return inner(rpc);
        });
        addTearDown(harness.dispose);
        final container = ProviderContainer(
          overrides: _pickerOverrides(harness),
        );
        addTearDown(container.dispose);
        final provider = globalCityPickerControllerProvider;
        final sub = container.listen(provider, (_, __) {});
        addTearDown(sub.close);
        final controller = container.read(provider.notifier);
        await controller.initialize(const []);
        expect(container.read(provider).error, '여행지를 불러오지 못했어요.');
        expect(container.read(provider).cities, isEmpty);
        await controller.loadCities();
        _expectFeatured(container.read(provider), 'JP');
        expect(calls, 2);
        harness.expectLocalOnly();
      },
    );

    test(
      'country list failure surfaces a message and retry recovers',
      timeout: _testTimeout,
      () async {
        var countryCalls = 0;
        final inner = _catalogHandler();
        final harness = _Harness((rpc) {
          if (rpc.endpoint == 'list_curated_destination_countries' &&
              ++countryCalls == 1) {
            return const _Failure();
          }
          return inner(rpc);
        });
        addTearDown(harness.dispose);
        final container = ProviderContainer(
          overrides: _pickerOverrides(harness),
        );
        addTearDown(container.dispose);
        final subscription = container.listen(
          globalCityPickerControllerProvider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final controller = container.read(
          globalCityPickerControllerProvider.notifier,
        );
        await controller.initialize(const []);
        final failed = container.read(globalCityPickerControllerProvider);
        await controller.initialize(const []);
        final recovered = container.read(globalCityPickerControllerProvider);
        _probe('picker.countryFailure', {
          'errorMessage': failed.error,
          'countriesAfterFailure': failed.countries.length,
          'requestsAfterRetry': harness.tally(),
          'countriesAfterRetry': recovered.countries.length,
          'citiesAfterRetry': recovered.cities.length,
        });
        harness.expectLocalOnly();
        expect(recovered.countries, isNotEmpty);
        expect(failed.error, '국가 목록을 불러오지 못했어요.');
        expect(failed.countries, isEmpty);
        expect(failed.cities, isEmpty);
        expect(countryCalls, 2);
        expect(recovered.countries, hasLength(3));
        _expectFeatured(recovered, 'JP');
      },
    );
  });
}

// ---------------------------------------------------------------------------
// Local fixtures
// ---------------------------------------------------------------------------

void _expectFeatured(GlobalCityPickerState state, String iso) {
  expect(state.error, isNull);
  expect(state.activeCountryIso2, iso);
  expect(state.loadingCities, isFalse);
  expect(state.hasMore, isFalse);
  expect(state.cities.map((c) => (c.cityId, c.name, c.countryIso2)), [
    for (final suffix in ['0000', '0007', '0003'])
      ('${iso.toLowerCase()}-$suffix', '$iso City $suffix', iso),
  ]);
}

const _overviewRequests = {
  'get_my_visit_summary': 1,
  'list_curated_destination_countries': 1,
};

/// One frame preceded by a short real-time yield: the repositories talk to a
/// real `SupabaseClient`, whose stubbed HTTP stream only advances in real time.
Future<void> _frame(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 2)),
  );
  await tester.pump(const Duration(milliseconds: 16));
}

/// Pumps frames until [done] holds; fails (never hangs) after 600 frames.
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() done,
  String what,
) async {
  for (var frame = 0; frame < 600 && !done(); frame++) {
    await _frame(tester);
  }
  expect(done(), isTrue, reason: 'never reached: $what');
}

bool _mapReady() =>
    find.text('내가 걸어온 세계').evaluate().isNotEmpty &&
    find
        .byKey(const ValueKey('country-visit-map-canvas'))
        .evaluate()
        .isNotEmpty;

/// The SupabaseClient arms an auth timer on construction; build it in real
/// async so the widget tester's fake clock does not own (and then flag) it.
Future<_Harness> _harness(WidgetTester tester, _Handler handler) async =>
    (await tester.runAsync(() async => _Harness(handler)))!;

var _mapPaints = 0;

/// testWidgets that counts paints of the visit-map painter. The render debug
/// flags must be restored inside the body: Flutter verifies them before any
/// tearDown runs.
void _mapTest(String name, Future<void> Function(WidgetTester tester) body) {
  testWidgets(name, timeout: _testTimeout, (tester) async {
    _mapPaints = 0;
    final previousEnabled = debugProfilePaintsEnabled;
    final previousCallback = debugOnProfilePaint;
    debugProfilePaintsEnabled = true;
    debugOnProfilePaint = (RenderObject object) {
      if (object is RenderCustomPaint &&
          object.painter is CountryVisitMapPainter) {
        _mapPaints++;
      }
    };
    try {
      await body(tester);
    } finally {
      debugProfilePaintsEnabled = previousEnabled;
      debugOnProfilePaint = previousCallback;
    }
  });
}

void _phoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

List<String> _texts(Finder finder) => [
  for (final element in finder.evaluate())
    if (element.widget is Text) (element.widget as Text).data ?? '',
];

List<Override> _pickerOverrides(_Harness harness) => [
  globalTripGatewayProvider.overrideWithValue(
    RepositoryGlobalTripGateway(
      destinations: harness.destinations,
      trips: TripRepository(
        client: harness.client,
        currentUserIdReader: () => null,
      ),
    ),
  ),
  currentWorkspaceViewerProvider.overrideWithValue(null),
];

Widget _mapApp(_Harness harness) => ProviderScope(
  overrides: [
    visitMapGatewayProvider.overrideWithValue(
      VisitMapGateway(
        getSummary: harness.visits.getSummary,
        getCountryPage: harness.visits.getCountryPage,
        listAllDestinations: harness.visits.listAllDestinations,
        listCountries: harness.destinations.listCountries,
      ),
    ),
    visitMapAccountKeyProvider.overrideWithValue('probe-account'),
    worldGeometryRepositoryProvider.overrideWithValue(
      WorldGeometryRepository(bundle: _FileAssetBundle()),
    ),
  ],
  child: MaterialApp(
    theme: lightTheme,
    home: Builder(
      builder:
          (context) => PersonalVisitMapScreen(
            onOpenCountry:
                (iso) => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CountryVisitDetailScreen(countryIso2: iso),
                  ),
                ),
          ),
    ),
  ),
);

const _countryRows = [
  ('CH', 'Switzerland', 'CHF', 400),
  ('IT', 'Italy', 'EUR', 400),
  ('JP', 'Japan', 'JPY', 223),
];

final List<Map<String, Object?>> _catalog = () {
  final rows = <Map<String, Object?>>[];
  for (final (offset, country) in _countryRows.indexed) {
    for (var index = 0; index < country.$4; index++) {
      final id =
          '${country.$1.toLowerCase()}-${index.toString().padLeft(4, '0')}';
      final population = 5000000 - index * 3 - offset;
      rows.add({
        'city_id': id,
        'country_iso2': country.$1,
        'admin1_code': null,
        'admin1_name': null,
        'name': '${country.$1} City ${index.toString().padLeft(4, '0')}',
        'name_ascii': '${country.$1} City ${index.toString().padLeft(4, '0')}',
        'latitude': 10.0 + offset,
        'longitude': 20.0 + index / 100,
        'timezone': 'UTC',
        'population': population,
        'personal_visit_count': 0,
        'next_after_population': population,
        'next_after_city_id': id,
        'default_currency': country.$3,
        'entity_type': 'city',
        'timezone_scope': 'city',
      });
    }
  }
  rows.sort((a, b) {
    final byPopulation = (b['population'] as int).compareTo(
      a['population'] as int,
    );
    return byPopulation != 0
        ? byPopulation
        : (a['city_id'] as String).compareTo(b['city_id'] as String);
  });
  return List<Map<String, Object?>>.unmodifiable(rows);
}();

_Handler _catalogHandler() => (rpc) {
  switch (rpc.endpoint) {
    case 'list_curated_destination_countries':
      return [
        for (final country in _countryRows)
          {
            'iso2': country.$1,
            'name_en': country.$2,
            'default_currency': country.$3,
          },
      ];
    case 'discover_destinations':
      final iso = rpc.body['p_country_iso2'] as String?;
      final query =
          (rpc.body['p_query'] as String?)?.trim().toLowerCase() ?? '';
      final cursor = rpc.body['p_cursor'] as List<Object?>?;
      final limit = rpc.body['p_limit'] as int;
      expect(rpc.body.keys.toSet(), {
        'p_country_iso2',
        'p_query',
        'p_cursor',
        'p_limit',
      });
      expect(limit, query.isEmpty ? 8 : 30);
      if (query.isEmpty) {
        expect(iso, isNotNull);
        expect(cursor, isNull);
      }
      // Editorial order is deliberately different from population order.
      const featured = ['0000', '0007', '0003'];
      int rank(Map<String, Object?> row) {
        final i = featured.indexOf((row['city_id'] as String).split('-').last);
        return i < 0 ? 9 : i + 1;
      }
      String label(Map<String, Object?> row) =>
          (row['name'] as String).toLowerCase();
      int score(String name) =>
          query.isEmpty || name == query
              ? 0
              : name.startsWith(query)
              ? 1
              : 2;
      final matches =
          _catalog
              .where(
                (row) =>
                    (iso == null || row['country_iso2'] == iso) &&
                    (query.isEmpty
                        ? rank(row) < 9
                        : label(row).contains(query)),
              )
              .toList()
            ..sort((a, b) {
              final byScore = score(label(a)).compareTo(score(label(b)));
              if (byScore != 0) return byScore;
              final byRank = rank(a).compareTo(rank(b));
              return byRank != 0 ? byRank : label(a).compareTo(label(b));
            });
      // Tokens are opaque to the client; bind this fixture revision, request
      // scope and complete sort anchor so a stale token cannot resume a page.
      List<Object?> token(Map<String, Object?> row) => [
        1,
        iso,
        query,
        score(label(row)),
        rank(row),
        label(row),
        row['city_id'],
      ];
      final anchor =
          cursor == null
              ? -1
              : matches.indexWhere((row) => listEquals(token(row), cursor));
      if (cursor != null && anchor == -1) return const _Failure();
      final rows = matches.skip(anchor + 1).take(limit).toList();
      return {
        'rows': rows,
        'next':
            query.isNotEmpty && anchor + 1 + rows.length < matches.length
                ? token(rows.last)
                : null,
      };
  }
  throw StateError('unexpected endpoint ${rpc.endpoint}');
};

Map<String, Object?> _visitRow(int index) => {
  'id': 'destination-${index.toString().padLeft(4, '0')}',
  'journey_id': 'journey-${index ~/ 2}',
  'source_stop_id': null,
  'destination_id': null,
  'country_iso2': 'JP',
  'admin1_code': null,
  'city_id_snapshot': 'tokyo',
  'city_name': 'Tokyo',
  'latitude': 35.68,
  'longitude': 139.76,
  'timezone': null,
  'visit_kind': 'visited',
  'local_start_date': null,
  'local_end_date': null,
};

_Handler _mapHandler(int destinationCount) => (rpc) {
  switch (rpc.endpoint) {
    case 'get_my_visit_summary':
      return {
        'journeyCount': (destinationCount + 1) ~/ 2,
        'countries':
            destinationCount == 0
                ? <Object>[]
                : [
                  {
                    'countryIso2': 'JP',
                    'visitCount': destinationCount,
                    'detailedJourneyCount': (destinationCount + 1) ~/ 2,
                    'hasLegacyQuickVisits': false,
                  },
                ],
        'cities':
            destinationCount == 0
                ? <Object>[]
                : [
                  {
                    'cityId': 'tokyo',
                    'countryIso2': 'JP',
                    'cityName': '도쿄',
                    'latitude': 35.68,
                    'longitude': 139.76,
                    'visitCount': destinationCount,
                  },
                ],
      };
    case 'list_my_visit_destinations':
      final afterId = rpc.body['p_after_id'] as String?;
      final limit = rpc.body['p_limit'] as int;
      return [
        for (var index = 0; index < destinationCount; index++)
          if (afterId == null ||
              _visitRow(index)['id'].toString().compareTo(afterId) > 0)
            _visitRow(index),
      ].take(limit).toList();
    case 'my_visit_country_page':
      final groups = <String, List<Map<String, Object?>>>{};
      for (var i = 0; i < destinationCount; i++) {
        final row = _visitRow(i);
        if (row['country_iso2'] == rpc.body['p_iso2']) {
          (groups[row['journey_id'] as String] ??= []).add(row);
        }
      }
      final after = rpc.body['p_after_journey_id'] as String?;
      final ids =
          groups.keys
              .where((id) => after == null || id.compareTo(after) > 0)
              .toList()
            ..sort();
      final page = ids.take(rpc.body['p_limit'] as int).toList();
      return {
        'rows': [
          for (final id in page) {'journey_id': id, 'destinations': groups[id]},
        ],
        'next': page.length < ids.length ? page.last : null,
      };
    case 'list_curated_destination_countries':
      return [
        for (final country in _countryRows)
          {
            'iso2': country.$1,
            'name_en': country.$2,
            'default_currency': country.$3,
          },
      ];
  }
  throw StateError('unexpected endpoint ${rpc.endpoint}');
};

final class _Failure {
  const _Failure();
}

final class _Rpc {
  const _Rpc(this.endpoint, this.body, this.host, this.authorization);

  final String endpoint;
  final Map<String, Object?> body;
  final String host;
  final String? authorization;
}

typedef _Handler = FutureOr<Object> Function(_Rpc rpc);

final class _Transport extends http.BaseClient {
  _Transport(this.handler);

  final _Handler handler;
  final requests = <_Rpc>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final raw = await utf8.decoder.bind(request.finalize()).join();
    final rpc = _Rpc(
      request.url.pathSegments.last,
      switch (raw.isEmpty ? null : jsonDecode(raw)) {
        final Map<dynamic, dynamic> params => params.cast<String, Object?>(),
        _ => const {},
      },
      request.url.host,
      request.headers['Authorization'],
    );
    requests.add(rpc);
    final reply = await handler(rpc);
    final failed = reply is _Failure;
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          jsonEncode(
            failed ? {'message': 'probe failure', 'code': 'XX000'} : reply,
          ),
        ),
      ),
      failed ? 500 : 200,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  }
}

final class _Harness {
  _Harness(_Handler handler) : transport = _Transport(handler) {
    client = SupabaseClient(
      'http://test.invalid',
      'test-key',
      accessToken: () async => 'test-token',
      httpClient: transport,
    );
    destinations = DestinationRepository(client: client);
    visits = PersonalVisitRepository(client: client);
  }

  final _Transport transport;
  late final SupabaseClient client;
  late final DestinationRepository destinations;
  late final PersonalVisitRepository visits;

  List<_Rpc> get requests => transport.requests;

  int count(String endpoint) =>
      requests.where((rpc) => rpc.endpoint == endpoint).length;

  Map<String, int> tally({int since = 0}) {
    final counts = <String, int>{};
    for (final rpc in requests.skip(since)) {
      counts[rpc.endpoint] = (counts[rpc.endpoint] ?? 0) + 1;
    }
    return counts;
  }

  /// Guards the isolation promise: only the local stub host, fake token.
  void expectLocalOnly() {
    expect(requests.map((rpc) => rpc.host).toSet(), {'test.invalid'});
    expect(requests.map((rpc) => rpc.authorization).toSet(), {
      'Bearer test-token',
    });
  }

  void dispose() => client.dispose();
}

final class _FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final bytes = await File(key).readAsBytes();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}
