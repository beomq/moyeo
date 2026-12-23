import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/app/global_trip_routes.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:moyeo/presentation/visit_share/visit_share_service.dart';
import '../global_trip/picker_catalog.dart';

final catalog = PickerCatalog();
final geoSource =
    File('assets/data/world_countries.geojson').readAsStringSync();
const missing = ['GU', 'MP', 'HK', 'MO', 'SG', 'PW', 'AX'];
final frame = find.byKey(const Key('discovery-frame'));
Finder keyed(String name) => find.byKey(ValueKey(name));

Future<void> loadFonts() async {
  await (FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  await (FontLoader('Ahem')
    ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'))).load();
  final loader = FontLoader('SUIT');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
  }
  await loader.load();
}

class LocalGeometry extends CachingAssetBundle {
  String source = geoSource;
  @override
  Future<String> loadString(String key, {bool cache = true}) async => source;
  @override
  Future<ByteData> load(String key) => throw StateError(key);
}

PersonalVisitCitySummary city(
  String iso,
  String name, {
  int count = 1,
  bool located = true,
  String? id,
}) {
  final c = catalog.byName(iso, name);
  return PersonalVisitCitySummary(
    cityId: id ?? c.cityId,
    countryIso2: iso,
    visitCount: count,
    cityName: name,
    latitude: located ? c.latitude : null,
    longitude: located ? c.longitude : null,
  );
}

PersonalVisitDestination stop(
  PersonalVisitCitySummary c, {
  String? name,
  String kind = 'visited',
  String? end,
}) => PersonalVisitDestination.fromJson({
  'id': 'row-${c.cityId}-$name',
  'journey_id': 'trip-${c.cityId}-$name',
  'city_id_snapshot': c.cityId,
  'country_iso2': c.countryIso2,
  'city_name': name ?? c.cityName,
  'visit_kind': kind,
  'latitude': c.latitude,
  'longitude': c.longitude,
  'local_end_date': end,
});

class Discovery {
  final bundle = LocalGeometry();
  final generation = StateProvider<int>((ref) => 1);
  final calls = <String>[];
  List<PersonalVisitCitySummary> cities = [
    city('JP', '도쿄', count: 3),
    city('JP', '요코하마'),
    city('JP', '오사카'),
    city('JP', '교토'),
    city('KR', '서울'),
    city('KR', '인천'),
    for (final iso in missing)
      city(iso, catalog.citiesByCountry[iso]!.first.name),
  ];
  PersonalVisitSummary get summary => PersonalVisitSummary(
    journeyCount: cities.fold(0, (n, c) => n + c.visitCount),
    countries: [
      for (final iso in cities.map((c) => c.countryIso2).toSet())
        PersonalVisitCountrySummary(
          countryIso2: iso,
          visitCount: count(iso),
          detailedJourneyCount: count(iso),
        ),
    ],
    cities: cities,
  );
  int count(String iso) => cities
      .where((c) => c.countryIso2 == iso)
      .fold(0, (n, c) => n + c.visitCount);
  late final GoRouter router;
  late final edits = LocalEdits(this);
  Future<void> pump(
    WidgetTester tester, {
    String path = '/visits/map',
    double width = 390,
    bool dark = false,
    double scale = 1,
    Widget? home,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    router = GoRouter(initialLocation: path, routes: globalTripRoutes());
    addTearDown(router.dispose);
    final theme = dark ? darkTheme : lightTheme;
    Widget wrap(BuildContext context, Widget? child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          visitMapAccountKeyProvider.overrideWith(
            (ref) => ref.watch(generation),
          ),
          personalHistoryAccountKeyProvider.overrideWith(
            (ref) => ref.watch(generation),
          ),
          personalHistoryGatewayProvider.overrideWithValue(edits),
          worldGeometryRepositoryProvider.overrideWithValue(
            WorldGeometryRepository(bundle: bundle),
          ),
          visitMapGatewayProvider.overrideWithValue(
            VisitMapGateway(
              getSummary: () async {
                calls.add('summary');
                return Result.success(summary);
              },
              listCountries: () async {
                calls.add('names');
                return Result.success(catalog.countries);
              },
              listAllDestinations: () => fail('editing ledger read'),
              getCountryPage: (iso, {afterJourneyId}) async {
                calls.add(iso);
                final rows = [
                  for (final c in cities.where((c) => c.countryIso2 == iso))
                    for (var i = 0; i < c.visitCount; i++)
                      stop(c, name: '${c.cityName} $i'),
                ];
                final start =
                    afterJourneyId == null
                        ? 0
                        : rows.indexWhere(
                              (row) => row.journeyId == afterJourneyId,
                            ) +
                            1;
                final page = rows.skip(start).take(30);
                return Result.success((
                  journeys: {
                    for (final row in page) row.journeyId: [row],
                  },
                  next: start + 30 < rows.length ? page.last.journeyId : null,
                ));
              },
            ),
          ),
        ],
        child: RepaintBoundary(
          key: const Key('discovery-frame'),
          child:
              home == null
                  ? MaterialApp.router(
                    theme: theme,
                    routerConfig: router,
                    builder: wrap,
                    debugShowCheckedModeBanner: false,
                  )
                  : MaterialApp(
                    theme: theme,
                    home: home,
                    builder: wrap,
                    debugShowCheckedModeBanner: false,
                  ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

class LocalEdits extends Fake implements PersonalHistoryGateway {
  LocalEdits(this.h);
  final Discovery h;
  int saves = 0, deletes = 0;
  PersonalVisitJourney journey(String id) => PersonalVisitJourney(
    id: id,
    sourceTripId: null,
    title: null,
    period: const PersonalVisitPeriod.unknown(),
    isImported: false,
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
  );
  @override
  Future<Result<PersonalVisitJourney?, Exception>> Function(String)
  get getJourney => (id) async => Result.success(journey(id));
  @override
  Future<Result<List<PersonalVisitJourney>, Exception>> Function()
  get listJourneys =>
      () async => Result.success([
        for (final c in h.cities) journey(stop(c).journeyId),
      ]);
  @override
  Future<Result<List<PersonalQuickCityVisit>, Exception>> Function()
  get listQuickCityVisits => () async => const Result.success([]);
  @override
  Future<Result<List<PersonalVisitDestination>, Exception>> Function(String)
  get listDestinations => (id) async => Result.success([stop(h.cities.single)]);
  @override
  JourneyUpdater get updateManualVisit => ({
    required journeyId,
    required title,
    required period,
    required destinations,
    required idempotencyKey,
  }) async {
    saves++;
    return Result.success(journeyId);
  };
  @override
  Future<Result<bool, Exception>> Function(String) get deleteVisit => (
    id,
  ) async {
    deletes++;
    h.cities = [];
    return const Result.success(true);
  };
}

Future<Uint8List> capture(
  WidgetTester tester,
  String name, {
  bool export = false,
}) async {
  RenderObject? node = tester.renderObject(
    export ? keyed('visit-share-export-aspect-ratio') : frame,
  );
  while (node is! RenderRepaintBoundary) {
    node = node!.parent;
  }
  final boundary = node;
  final bytes = await tester.runAsync(() async {
    final data = await const VisitShareImageRenderer().renderPng(
      boundary,
      pixelRatio: 2,
    );
    final dir = Platform.environment['MAP_FRAMES'];
    if (dir != null) {
      await Directory(dir).create(recursive: true);
      await File('$dir/$name.png').writeAsBytes(data);
    }
    return data;
  });
  expect(bytes!.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
  final header = ByteData.sublistView(bytes);
  expect(header.getUint32(16), (boundary.size.width * 2).ceil());
  expect(header.getUint32(20), (boundary.size.height * 2).ceil());
  return bytes;
}
