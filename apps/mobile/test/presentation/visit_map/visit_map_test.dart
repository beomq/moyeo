import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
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
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/personal_visit_map_screen.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';
import 'package:moyeo/presentation/visit_map/world_geometry_controller.dart';

void main() {
  group('VisitMapController', () {
    test('same container account replacement loads the new account', () async {
      final account = StateProvider<String>((ref) => 'account-a');
      var calls = 0;
      final gateway = VisitMapGateway(
        getSummary:
            () async => Result.success(
              PersonalVisitSummary(
                journeyCount: ++calls,
                countries: const [],
                cities: const [],
              ),
            ),
        listAllDestinations: () async => const Result.success([]),
        listCountries: () async => const Result.success([]),
      );
      final container = ProviderContainer(
        overrides: [
          visitMapAccountKeyProvider.overrideWith((ref) => ref.watch(account)),
          visitMapGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      final first = Completer<void>();
      final second = Completer<void>();
      container.listen(visitMapControllerProvider, (_, next) {
        if (next.status != VisitMapLoadStatus.data) return;
        if (next.journeyCount == 1 && !first.isCompleted) first.complete();
        if (next.journeyCount == 2 && !second.isCompleted) second.complete();
      }, fireImmediately: true);
      await first.future.timeout(const Duration(seconds: 2));
      container.read(account.notifier).state = 'account-b';
      await second.future.timeout(const Duration(seconds: 2));
      expect(container.read(visitMapControllerProvider).journeyCount, 2);
    });

    test(
      'uses summary per-journey counts and never invents marker coordinates',
      () async {
        final gateway = VisitMapGateway(
          getSummary:
              () async => const Result.success(
                PersonalVisitSummary(
                  journeyCount: 2,
                  countries: [
                    PersonalVisitCountrySummary(
                      countryIso2: 'JP',
                      visitCount: 2,
                      detailedJourneyCount: 2,
                    ),
                    PersonalVisitCountrySummary(
                      countryIso2: 'FR',
                      visitCount: 1,
                      detailedJourneyCount: 1,
                    ),
                  ],
                  cities: [
                    PersonalVisitCitySummary(
                      cityId: 'tokyo',
                      countryIso2: 'JP',
                      cityName: '도쿄',
                      latitude: 35.68,
                      longitude: 139.76,
                      visitCount: 2,
                    ),
                    PersonalVisitCitySummary(
                      cityId: 'paris',
                      countryIso2: 'FR',
                      cityName: '파리',
                      visitCount: 1,
                    ),
                  ],
                ),
              ),
          listAllDestinations:
              () async => Result.success([
                _destination(
                  id: '1',
                  journeyId: 'journey-1',
                  countryIso2: 'JP',
                  cityId: 'tokyo',
                  cityName: 'Tokyo',
                  latitude: 35.68,
                  longitude: 139.76,
                ),
                _destination(
                  id: '2',
                  journeyId: 'journey-2',
                  countryIso2: 'JP',
                  cityId: 'tokyo',
                  cityName: 'Tokyo',
                  latitude: 35.68,
                  longitude: 139.76,
                ),
                _destination(
                  id: '3',
                  journeyId: 'journey-2',
                  countryIso2: 'FR',
                  cityId: 'paris',
                  cityName: 'Paris',
                ),
                // A destination absent from the confirmed summary is not promoted.
                _destination(
                  id: '4',
                  journeyId: 'journey-x',
                  countryIso2: 'US',
                  cityId: 'planned',
                  cityName: 'Planned',
                  latitude: 40,
                  longitude: -74,
                ),
                // Transit coordinates cannot become a visited-city fallback.
                _destination(
                  id: '5',
                  journeyId: 'journey-2',
                  countryIso2: 'FR',
                  cityId: 'paris',
                  cityName: 'Paris',
                  latitude: 48.85,
                  longitude: 2.35,
                  visitKind: PersonalVisitKind.transit,
                ),
              ]),
          listCountries:
              () async => const Result.success([
                CountryOption(
                  iso2: 'JP',
                  nameEn: 'Japan',
                  defaultCurrency: 'JPY',
                ),
                CountryOption(
                  iso2: 'FR',
                  nameEn: 'France',
                  defaultCurrency: 'EUR',
                ),
              ]),
        );
        final container = ProviderContainer(
          overrides: [
            visitMapGatewayProvider.overrideWithValue(gateway),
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

        expect(state.journeyCount, 2);
        expect(state.countryVisitCounts, {'JP': 2, 'FR': 1});
        expect(state.countryName('JP'), '일본');
        expect(state.countryName('FR'), '프랑스');
        expect(state.cityCount, 2);
        expect(state.cityMarkers, hasLength(1));
        expect(state.cityMarkers.single.cityId, 'tokyo');
        expect(state.cityMarkers.single.visitCount, 2);
        expect(state.countryVisitCounts, isNot(contains('US')));
        expect(
          state.destinations.every(
            (destination) =>
                destination.visitKind == PersonalVisitKind.visited &&
                destination.countryIso2 != 'US',
          ),
          isTrue,
        );
      },
    );

    test('account replacement safely disposes an in-flight load', () async {
      final firstStarted = Completer<void>();
      final firstSummary = Completer<Result<PersonalVisitSummary, Exception>>();
      final staleGateway = VisitMapGateway(
        getSummary: () {
          firstStarted.complete();
          return firstSummary.future;
        },
        listAllDestinations: () async => const Result.success([]),
        listCountries: () async => const Result.success([]),
      );
      final oldAccount = ProviderContainer(
        overrides: [
          visitMapGatewayProvider.overrideWithValue(staleGateway),
          visitMapAccountKeyProvider.overrideWithValue('account-a'),
        ],
      );
      oldAccount.listen(
        visitMapControllerProvider,
        (_, _) {},
        fireImmediately: true,
      );
      await firstStarted.future;
      oldAccount.dispose();

      final freshGateway = VisitMapGateway(
        getSummary:
            () async => const Result.success(
              PersonalVisitSummary(journeyCount: 2, countries: [], cities: []),
            ),
        listAllDestinations: () async => const Result.success([]),
        listCountries: () async => const Result.success([]),
      );
      final newAccount = ProviderContainer(
        overrides: [
          visitMapGatewayProvider.overrideWithValue(freshGateway),
          visitMapAccountKeyProvider.overrideWithValue('account-b'),
        ],
      );
      addTearDown(newAccount.dispose);
      final loaded = Completer<VisitMapState>();
      newAccount.listen(visitMapControllerProvider, (_, next) {
        if (next.status == VisitMapLoadStatus.data && !loaded.isCompleted) {
          loaded.complete(next);
        }
      }, fireImmediately: true);
      final fresh = await loaded.future;

      firstSummary.complete(
        const Result.success(
          PersonalVisitSummary(journeyCount: 99, countries: [], cities: []),
        ),
      );
      await firstSummary.future;
      await Future.microtask(() {});

      expect(fresh.journeyCount, 2);
      expect(newAccount.read(visitMapControllerProvider).journeyCount, 2);
    });
  });

  group('World geometry loading', () {
    test('asset failure is retryable and only success is cached', () async {
      final bundle = _TransientGeometryBundle();
      final repository = WorldGeometryRepository(bundle: bundle);

      final first = await repository.loadCountries();
      expect(first, isA<Failure<List<WorldCountryGeometry>, Exception>>());
      final second = _success(await repository.loadCountries());
      final third = _success(await repository.loadCountries());

      expect(second.single.iso2, 'JP');
      expect(identical(second, third), isTrue);
      expect(bundle.loadCount, 2);
    });

    testWidgets('map retry action delegates loading to the notifier', (
      tester,
    ) async {
      final repository = WorldGeometryRepository(
        bundle: _TransientGeometryBundle(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            worldGeometryRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const SizedBox(
              width: 360,
              height: 200,
              child: CountryVisitMap(
                countryVisitCounts: {'JP': 1},
                cityMarkers: [],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('지도 윤곽을 불러오지 못했어요.'), findsOneWidget);

      await tester.tap(find.text('다시 시도'));
      await tester.pump();
      await tester.pump();

      expect(
        find.byKey(const ValueKey('country-visit-map-canvas')),
        findsOneWidget,
      );
    });

    test('disposed notifier ignores an in-flight completion', () async {
      final repository = _DeferredGeometryRepository();
      final container = ProviderContainer(
        overrides: [
          worldGeometryRepositoryProvider.overrideWithValue(repository),
        ],
      );
      final subscription = container.listen(
        worldGeometryControllerProvider,
        (_, _) {},
        fireImmediately: true,
      );
      final load =
          container.read(worldGeometryControllerProvider.notifier).load();
      await repository.started.future;

      subscription.close();
      container.dispose();
      repository.result.complete(
        const Result.success([
          WorldCountryGeometry(iso2: 'JP', name: 'Japan', polygons: []),
        ]),
      );

      await load;
    });
  });

  group('CountryVisitMap', () {
    late WorldGeometryRepository geometryRepository;

    setUp(() {
      geometryRepository = WorldGeometryRepository(bundle: _FileAssetBundle());
    });

    test(
      'bundled data has real broad country coverage and no fallback ISO',
      () async {
        final countries = _success(await geometryRepository.loadCountries());
        expect(countries.length, greaterThan(170));
        expect(countries.any((country) => country.iso2 == 'JP'), isTrue);
        expect(countries.any((country) => country.iso2 == 'IT'), isTrue);
        expect(countries.any((country) => country.iso2 == null), isTrue);
        expect(
          countries
              .where((country) => country.iso2 == null)
              .every((country) => country.polygons.isNotEmpty),
          isTrue,
        );
      },
    );

    testWidgets('renders real geometry and taps the actual Japan polygon', (
      tester,
    ) async {
      String? selected;
      final realCountries = await tester.runAsync(
        () async => _success(await geometryRepository.loadCountries()),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            worldGeometryRepositoryProvider.overrideWithValue(
              _LoadedGeometryRepository(realCountries!),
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
                    countryVisitCounts: const {'JP': 3},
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
      expect(find.text('지도 윤곽을 불러오지 못했어요.'), findsNothing);
      expect(
        find.byKey(const ValueKey('country-visit-map-canvas')),
        findsOneWidget,
      );

      // Equirectangular projection of 138 E, 37 N inside Japan's real polygon.
      final mapTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey('country-visit-map-canvas')),
      );
      await tester.tapAt(mapTopLeft + const Offset(318, 63));
      await tester.pump();

      expect(selected, 'JP');
    });

    test('selection does not alter frequency fill', () {
      final oneVisit = visitFrequencyColor(Colors.indigo, Colors.grey, 1);
      expect(oneVisit, visitFrequencyColor(Colors.indigo, Colors.grey, 1));
      expect(
        oneVisit,
        isNot(visitFrequencyColor(Colors.indigo, Colors.grey, 2)),
      );
      expect(
        visitFrequencyColor(Colors.indigo, Colors.grey, 3),
        visitFrequencyColor(Colors.indigo, Colors.grey, 4),
      );
      expect(
        visitFrequencyColor(Colors.indigo, Colors.grey, 5),
        visitFrequencyColor(Colors.indigo, Colors.grey, 20),
      );
    });
  });

  testWidgets('country detail shows city counts and opens a journey id', (
    tester,
  ) async {
    String? openedJourney;
    final gateway = VisitMapGateway(
      getSummary:
          () async => const Result.success(
            PersonalVisitSummary(
              journeyCount: 1,
              countries: [
                PersonalVisitCountrySummary(
                  countryIso2: 'JP',
                  visitCount: 1,
                  detailedJourneyCount: 1,
                ),
              ],
              cities: [
                PersonalVisitCitySummary(
                  cityId: 'tokyo',
                  countryIso2: 'JP',
                  cityName: '도쿄',
                  latitude: 35.68,
                  longitude: 139.76,
                  visitCount: 1,
                ),
              ],
            ),
          ),
      listAllDestinations: () => fail('Detail must not read all countries'),
      getCountryPage:
          (iso2, {afterJourneyId}) async => Result.success((
            journeys: {'journey-1': [
            _destination(
              id: 'tokyo-visit',
              journeyId: 'journey-1',
              countryIso2: 'JP',
              cityId: 'tokyo',
              cityName: 'Tokyo',
              latitude: 35.68,
              longitude: 139.76,
            ),
            ]},
            next: null,
          )),
      listCountries:
          () async => const Result.success([
            CountryOption(iso2: 'JP', nameEn: 'Japan', defaultCurrency: 'JPY'),
          ]),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          visitMapGatewayProvider.overrideWithValue(gateway),
          visitMapAccountKeyProvider.overrideWithValue('test-account'),
          worldGeometryRepositoryProvider.overrideWithValue(
            WorldGeometryRepository(bundle: _FileAssetBundle()),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: CountryVisitDetailScreen(
            countryIso2: 'jp',
            onOpenJourney: (id) => openedJourney = id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1번의 여행 · 1개 도시'), findsOneWidget);
    expect(find.byKey(const ValueKey('visit-city-tokyo')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('visit-journey-journey-1')));
    expect(openedJourney, 'journey-1');
  });

  testWidgets(
    'map screen lists confirmed country-only visits without geometry loss',
    (tester) async {
      final gateway = VisitMapGateway(
        getSummary:
            () async => const Result.success(
              PersonalVisitSummary(
                journeyCount: 1,
                countries: [
                  PersonalVisitCountrySummary(
                    countryIso2: 'AQ',
                    visitCount: 1,
                    detailedJourneyCount: 1,
                  ),
                ],
                cities: [],
              ),
            ),
        listAllDestinations:
            () async => Result.success([
              _destination(
                id: 'country-only',
                journeyId: 'journey-1',
                countryIso2: 'AQ',
              ),
            ]),
        listCountries:
            () async => const Result.success([
              CountryOption(
                iso2: 'AQ',
                nameEn: 'Antarctica',
                defaultCurrency: null,
              ),
            ]),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            visitMapGatewayProvider.overrideWithValue(gateway),
            visitMapAccountKeyProvider.overrideWithValue('test-account'),
            worldGeometryRepositoryProvider.overrideWithValue(
              WorldGeometryRepository(bundle: _FileAssetBundle()),
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const PersonalVisitMapScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1개국 · 0개 도시 · 1번의 여행'), findsOneWidget);
      expect(find.text('Antarctica'), findsOneWidget);
      expect(find.text('1번의 여행'), findsOneWidget);
    },
  );
}

PersonalVisitDestination _destination({
  required String id,
  required String journeyId,
  required String countryIso2,
  String? cityId,
  String? cityName,
  double? latitude,
  double? longitude,
  PersonalVisitKind visitKind = PersonalVisitKind.visited,
}) => PersonalVisitDestination(
  id: id,
  journeyId: journeyId,
  sourceStopId: null,
  destinationId: null,
  countryIso2: countryIso2,
  admin1Code: null,
  cityId: cityId,
  cityName: cityName,
  latitude: latitude,
  longitude: longitude,
  timezone: null,
  visitKind: visitKind,
  localStartDate: null,
  localEndDate: null,
);

T _success<T>(Result<T, Exception> result) =>
    result.when(success: (value) => value, failure: (error) => throw error);

class _LoadedGeometryRepository extends WorldGeometryRepository {
  _LoadedGeometryRepository(this.countries);

  final List<WorldCountryGeometry> countries;

  @override
  Future<Result<List<WorldCountryGeometry>, Exception>> loadCountries() =>
      SynchronousFuture(Result.success(countries));
}

class _DeferredGeometryRepository extends WorldGeometryRepository {
  final started = Completer<void>();
  final result = Completer<Result<List<WorldCountryGeometry>, Exception>>();

  @override
  Future<Result<List<WorldCountryGeometry>, Exception>> loadCountries() {
    if (!started.isCompleted) started.complete();
    return result.future;
  }
}

class _TransientGeometryBundle extends AssetBundle {
  var loadCount = 0;

  static const _geometry =
      '{"type":"FeatureCollection","features":['
      '{"type":"Feature","properties":{"iso2":"JP","name":"Japan"},'
      '"geometry":{"type":"Polygon","coordinates":['
      '[[130,30],[146,30],[146,46],[130,46],[130,30]]]}}]}';

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(utf8.encode(_geometry)));

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    loadCount++;
    if (loadCount == 1) throw FlutterError('transient missing asset');
    return _geometry;
  }
}

class _FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final bytes = await File(key).readAsBytes();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}
