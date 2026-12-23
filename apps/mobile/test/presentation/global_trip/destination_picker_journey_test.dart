import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_controller.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';

import 'picker_catalog.dart';
import 'fake_global_trip_gateway.dart';

class _HeldGateway extends FakeGlobalTripGateway {
  final requests =
      <
        ({
          String? term,
          List<Object?>? cursor,
          Completer<Result<DestinationPage, Exception>> reply,
        })
      >[];
  @override
  Future<Result<DestinationPage, Exception>> discoverDestinations({
    required String? countryIso2,
    String? query,
    List<Object?>? cursor,
    int limit = 30,
  }) {
    if (query == null) {
      return super.discoverDestinations(countryIso2: countryIso2, limit: limit);
    }
    final reply = Completer<Result<DestinationPage, Exception>>();
    requests.add((term: query, cursor: cursor, reply: reply));
    return reply.future;
  }
}

void main() {
  test('query-race', () async {
    final gateway = _HeldGateway();
    final viewer = StateProvider(
      (_) => const WorkspaceViewerIdentity(userId: 'a', generation: 1),
    );
    final container = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
        globalTripGatewayProvider.overrideWithValue(gateway),
      ],
    );
    addTearDown(container.dispose);
    final provider = globalCityPickerControllerProvider;
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    final c = container.read(provider.notifier);
    GlobalCityPickerState current() => container.read(provider);
    final zurich = gateway.citiesByCountry['CH']!.single;
    final milan = gateway.citiesByCountry['IT']!.single;
    Result<DestinationPage, Exception> page(CatalogCity row, [int? token]) =>
        Result.success(
          DestinationPage(rows: [row], next: token == null ? null : [token]),
        );
    await c.initialize([]);
    c.toggleCity(zurich, allowMultiple: true);
    c.setQuery('Z');
    final first = c.search();
    c.setQuery('M');
    final second = c.search();
    gateway.requests[1].reply.complete(page(milan, 1));
    await second;
    gateway.requests.first.reply.complete(page(zurich));
    await first;
    expect(current().cities, [milan]);
    c.addUnresolved('manual', null, allowMultiple: true);
    c.addCountryOnly(allowMultiple: true);
    expect(current().selections.single.key, 'zurich');
    final more = c.loadMore();
    await c.selectCountry('CH');
    expect(current().loadingMore, isFalse);
    expect(current().hasMore, isFalse);
    gateway.requests.last.reply.complete(page(milan));
    await more;
    expect(current().cities, [zurich]);
    c.setQuery('Z');
    final late = c.search();
    container.read(viewer.notifier).state = const WorkspaceViewerIdentity(
      userId: 'b',
      generation: 2,
    );
    expect(current().selections, isEmpty);
    await c.initialize([]);
    await c.selectCountry('IT');
    gateway.requests.last.reply.complete(page(zurich));
    await late;
    expect(current().cities, [milan]);
    expect(current().selections, isEmpty);
  });

  test(
    'page failure retries same cursor; duplicate IDs and stuck tokens stop',
    () async {
      final gateway = _HeldGateway();
      final container = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWithValue(null),
          globalTripGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      final provider = globalCityPickerControllerProvider;
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);
      final c = container.read(provider.notifier);
      await c.initialize([]);
      final row = gateway.citiesByCountry['CH']!.single;
      final other = gateway.citiesByCountry['IT']!.single;
      for (final duplicate in [true, false]) {
        c.setQuery(duplicate ? 'one' : 'two');
        final first = c.search();
        gateway.requests.last.reply.complete(
          Result.success(DestinationPage(rows: [row], next: const [1])),
        );
        await first;
        final failure = c.loadMore();
        gateway.requests.last.reply.complete(
          Result.failure(Exception('PostgrestException(private)')),
        );
        await failure;
        expect(container.read(provider).cities, [row]);
        expect(container.read(provider).error, isNot(contains('private')));
        expect(container.read(provider).hasMore, isTrue);
        final retry = c.loadMore();
        expect(gateway.requests.last.cursor, [1]);
        gateway.requests.last.reply.complete(
          Result.success(
            DestinationPage(
              rows: [duplicate ? row : other],
              next: [duplicate ? 2 : 1],
            ),
          ),
        );
        await retry;
        expect(container.read(provider).cities, [row]);
        expect(container.read(provider).hasMore, isFalse);
        expect(container.read(provider).error, contains('다시'));
      }
    },
  );
  test('saved destinations keep IDs without an original catalog object', () {
    for (final name in ['도쿄', '유후인', null]) {
      final original = PersonalHistoryDestinationSelection(
        countryIso2: 'JP',
        countryName: '일본',
        cityId: 'old-id',
        cityName: name,
        timezone: 'Asia/Tokyo',
      );
      final picker = original.toPickerSelection();
      final saved = PersonalHistoryDestinationSelection.fromPicker(picker);
      expect(saved.toInput().toRpcJson(), original.toInput().toRpcJson());
      expect(picker.key, 'old-id');
      expect(saved.cityName, name);
      expect(saved.countryName, '일본');
    }
    const raw = PersonalHistoryDestinationSelection(
      countryIso2: 'JP',
      countryName: '일본',
      rawLabel: '도쿄',
    );
    expect(
      PersonalHistoryDestinationSelection.fromPicker(
        raw.toPickerSelection(),
      ).toInput().toRpcJson(),
      {'country_iso2': 'JP', 'raw_label': '도쿄'},
    );
  });

  testWidgets('major-to-small', (tester) async {
    final catalog = PickerCatalog();
    List<GlobalDestinationSelection>? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentWorkspaceViewerProvider.overrideWithValue(null),
          globalTripGatewayProvider.overrideWithValue(catalog),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () async {
                    result =
                        await Navigator.push<List<GlobalDestinationSelection>>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const GlobalCityPickerScreen(),
                          ),
                        );
                  },
                  child: const Text('열기'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('대한민국 주요 여행지'), findsOneWidget);
    expect(find.text('도시 더 보기'), findsNothing);
    await tester.tap(find.text('일본'));
    await tester.pumpAndSettle();
    expect(find.text('유후인'), findsNothing);
    await tester.tap(find.text('도쿄'));
    await tester.enterText(find.byType(TextField), '유후인');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(ListView), matching: find.text('유후인')),
    );
    await tester.tap(find.byTooltip('검색어 지우기'));
    await tester.pumpAndSettle();
    expect(find.text('일본 주요 여행지'), findsOneWidget);
    await tester.tap(find.text('대한민국'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('서울'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('city-picker-submit')));
    await tester.pumpAndSettle();
    expect(result!.map((s) => s.key), [
      catalog.byName('JP', '도쿄').cityId,
      catalog.byName('JP', '유후인').cityId,
      catalog.byName('KR', '서울').cityId,
    ]);
    expect(result!.map((s) => s.defaultCurrency), ['JPY', 'JPY', 'KRW']);
    expect(catalog.browseCalls, isEmpty);
  });
}
