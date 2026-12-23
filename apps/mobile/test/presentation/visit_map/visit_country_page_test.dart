import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/repositories/personal_visit_repository.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/visit_map/country_visit_detail_screen.dart';
import 'package:moyeo/presentation/visit_map/personal_visit_map_screen.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';

const _jp = PersonalVisitCountrySummary(
  countryIso2: 'JP',
  visitCount: 1001,
  detailedJourneyCount: 1001,
);
const _zero = PersonalVisitCountrySummary(countryIso2: 'KR', visitCount: 0);
const _summary = PersonalVisitSummary(
  journeyCount: 1001,
  countries: [_jp, _zero],
  cities: [],
);

void main() {
  for (final item in [null, _zero]) {
    test('no-phantom: ${item?.countryIso2} is not a visit', () {
      expect(countryVisitLabel(item), '방문 기록 없음');
    });
  }

  testWidgets('visited-only: overview never fetches destinations', (tester) async {
    final probe = _Probe();
    await tester.pumpWidget(probe.app(const PersonalVisitMapScreen()));
    await tester.pumpAndSettle();
    expect(probe.requests, ['summary', 'countries']);
    expect(find.text('일본'), findsOneWidget);
    expect(find.text('1001번의 여행'), findsOneWidget);
    expect(find.text('아직 색칠한 나라가 없어요'), findsNothing);
    expect(find.byKey(const ValueKey('country-visit-map-canvas')), findsOneWidget);
  });

  testWidgets('no-phantom: empty summary has no canvas', (tester) async {
    final probe = _Probe()
      ..summary = const PersonalVisitSummary(journeyCount: 0, countries: [], cities: []);
    await tester.pumpWidget(probe.app(const PersonalVisitMapScreen()));
    await tester.pumpAndSettle();
    expect(find.text('아직 색칠한 나라가 없어요'), findsOneWidget);
    expect(find.byKey(const ValueKey('country-visit-map-canvas')), findsNothing);
    expect(probe.requests, ['summary', 'countries']);
  });

  for (final iso in ['KR', 'ZZ', '???']) {
    testWidgets('no-phantom: direct link $iso', (tester) async {
      final probe = _Probe();
      await tester.pumpWidget(probe.app(CountryVisitDetailScreen(countryIso2: iso)));
      await tester.pumpAndSettle();
      expect(find.text('방문 기록 없음'), findsOneWidget);
      expect(find.byKey(const ValueKey('country-visit-map-canvas')), findsNothing);
      expect(probe.requests, ['summary', 'countries']);
    });
  }

  testWidgets('no-phantom: closing before summary starts no detail request', (tester) async {
    final gate = Completer<void>();
    final probe = _Probe()..wait = gate.future;
    await tester.pumpWidget(probe.app(const CountryVisitDetailScreen(countryIso2: 'JP')));
    await tester.pump();
    expect(probe.requests, ['summary', 'countries']);
    await tester.pumpWidget(const SizedBox());
    gate.complete();
    await tester.pumpAndSettle();
    expect(probe.requests, ['summary', 'countries']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no-phantom: stale summary cannot replace a newer empty result', (tester) async {
    final gate = Completer<void>();
    final probe = _Probe()..wait = gate.future;
    await tester.pumpWidget(probe.app(const PersonalVisitMapScreen()));
    await tester.pump();
    expect(probe.requests, ['summary', 'countries']);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PersonalVisitMapScreen)), listen: false,
    );
    probe
      ..wait = null
      ..summary = const PersonalVisitSummary(journeyCount: 0, countries: [], cities: []);
    await container.read(visitMapControllerProvider.notifier).load();
    await tester.pumpAndSettle();
    expect(find.text('아직 색칠한 나라가 없어요'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('아직 색칠한 나라가 없어요'), findsOneWidget);
    expect(find.byKey(const ValueKey('country-visit-map-canvas')), findsNothing);
    expect(probe.requests, ['summary', 'countries', 'summary', 'countries']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('visited-only: select country, retry same page, open journey 1001', (tester) async {
    final probe = _Probe();
    String? opened;
    var failOnce = true;
    probe.page = (cursor) async {
      if (cursor == '30' && failOnce) {
        failOnce = false;
        return Result.failure(Exception('offline'));
      }
      final start = int.parse(cursor ?? '0');
      final end = (start + 30).clamp(1, 1001);
      return Result.success((
        journeys: {
          for (var n = start + 1; n <= end; n++)
            '$n': [_stop('$n', '장소 $n'), if (n == 1) _stop('1', '직접 입력')],
        },
        next: end == 1001 ? null : '$end',
      ));
    };
    await tester.pumpWidget(probe.app(Builder(
      builder: (context) => PersonalVisitMapScreen(
        onOpenCountry: (iso) => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => CountryVisitDetailScreen(
            countryIso2: iso,
            onOpenJourney: (id) => opened = id,
          ),
        )),
      ),
    )));
    await tester.pumpAndSettle();
    expect(probe.requests, ['summary', 'countries']);
    await tester.tap(find.byKey(const ValueKey('visit-country-JP')));
    await tester.pumpAndSettle();
    expect(probe.requests, ['summary', 'countries', 'JP:null']);
    expect(find.text('장소 1 · 직접 입력'), findsOneWidget);
    final scroll = find.byType(Scrollable).last;
    Future<void> select(Finder target) async {
      await tester.scrollUntilVisible(target, 500, scrollable: scroll, maxScrolls: 15);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    final more = find.text('여행 기록 더보기');
    await select(more);
    expect(find.text('여행 기록을 불러오지 못했어요.'), findsOneWidget);
    expect(find.text('장소 30'), findsOneWidget);
    await select(find.text('다시 시도'));
    expect(probe.requests.skip(3), ['JP:30', 'JP:30']);
    for (var n = 60; n <= 990; n += 30) {
      await select(more);
      expect(probe.requests.last, 'JP:$n');
    }
    await select(find.byKey(const ValueKey('visit-journey-1001')));
    expect(opened, '1001');
    expect(more, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no-phantom: account generation clears cached and pending pages', (tester) async {
    final probe = _Probe();
    final late = Completer<Result<VisitCountryPage, Exception>>();
    probe.page = (cursor) async => cursor == null
        ? Result.success((journeys: {'old': [_stop('old', '이전 계정')]}, next: 'old'))
        : late.future;
    await tester.pumpWidget(probe.app(const CountryVisitDetailScreen(countryIso2: 'JP')));
    await tester.pumpAndSettle();
    expect(find.text('이전 계정'), findsOneWidget);
    final more = find.text('여행 기록 더보기');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pump();
    expect(probe.requests.last, 'JP:old');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CountryVisitDetailScreen)), listen: false,
    );
    probe.page = (_) async => Result.success((
      journeys: {'new': [_stop('new', '새 계정')]}, next: null,
    ));
    container.read(probe.generation.notifier).state++;
    await tester.pumpAndSettle();
    late.complete(Result.success((
      journeys: {'old2': [_stop('old2', '늦은 기록')]}, next: null,
    )));
    await tester.pumpAndSettle();
    expect(find.text('새 계정'), findsOneWidget);
    expect(find.text('이전 계정'), findsNothing);
    expect(find.text('늦은 기록'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no-phantom: disposed detail cannot request again or publish a late error', (tester) async {
    final probe = _Probe();
    final late = Completer<Result<VisitCountryPage, Exception>>();
    probe.page = (_) => late.future;
    await tester.pumpWidget(probe.app(const CountryVisitDetailScreen(countryIso2: 'JP')));
    await tester.pump();
    await tester.pump();
    expect(probe.requests, ['summary', 'countries', 'JP:null']);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CountryVisitDetailScreen)), listen: false,
    );
    final detail = container.read(visitCountryControllerProvider('JP').notifier);
    final overview = container.read(visitMapControllerProvider.notifier);
    await tester.pumpWidget(const SizedBox());
    late.complete(Result.failure(Exception('late')));
    await tester.pumpAndSettle();
    await detail.loadMore();
    await overview.load();
    expect(probe.requests, ['summary', 'countries', 'JP:null']);
    expect(tester.takeException(), isNull);
  });
}

PersonalVisitDestination _stop(String id, String name) =>
    PersonalVisitDestination.fromJson({
      'id': '$id-$name', 'journey_id': id, 'country_iso2': 'JP',
      'visit_kind': 'visited', 'city_name': name,
    });

class _Probe {
  final requests = <String>[];
  final generation = StateProvider<int>((ref) => 1);
  Future<Result<VisitCountryPage, Exception>> Function(String?)? page;
  PersonalVisitSummary summary = _summary;
  Future<void>? wait;

  Widget app(Widget home) => ProviderScope(
    overrides: [
      visitMapAccountKeyProvider.overrideWith((ref) => ('viewer', ref.watch(generation))),
      worldGeometryRepositoryProvider.overrideWithValue(_Geometry()),
      visitMapGatewayProvider.overrideWithValue(VisitMapGateway(
        getSummary: () async {
          requests.add('summary');
          final snapshot = summary;
          await wait;
          return Result.success(snapshot);
        },
        listAllDestinations: () async {
          requests.add('all');
          return const Result.success([]);
        },
        getCountryPage: (iso, {afterJourneyId}) async {
          requests.add('$iso:$afterJourneyId');
          final load = page;
          if (load == null) fail('Unexpected country load');
          return load(afterJourneyId);
        },
        listCountries: () async {
          requests.add('countries');
          return Result.failure(Exception('offline'));
        },
      )),
    ],
    child: MaterialApp(theme: lightTheme, home: home),
  );
}

class _Geometry extends WorldGeometryRepository {
  @override
  Future<Result<List<WorldCountryGeometry>, Exception>> loadCountries() async =>
      const Result.success([
        WorldCountryGeometry(iso2: 'JP', name: 'Japan', polygons: []),
      ]);
}
