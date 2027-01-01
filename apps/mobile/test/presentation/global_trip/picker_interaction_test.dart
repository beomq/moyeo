import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

import 'picker_catalog.dart';

class _Offline extends PickerCatalog {
  bool offline = true;
  @override
  Future<Result<List<CountryOption>, Exception>> listCountries() async =>
      offline
          ? Result.failure(Exception('PostgrestException(secret)'))
          : Result.success(countries);
}

Future<void> _open(
  WidgetTester tester,
  PickerCatalog catalog, {
  StateProvider<WorkspaceViewerIdentity>? viewer,
  GlobalCityPickerScreen screen = const GlobalCityPickerScreen(),
  ValueChanged<List<GlobalDestinationSelection>?>? onClose,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentWorkspaceViewerProvider.overrideWith(
          (ref) => viewer == null ? null : ref.watch(viewer),
        ),
        globalTripGatewayProvider.overrideWithValue(catalog),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: Builder(
          builder:
              (context) => TextButton(
                onPressed: () async {
                  final result =
                      await Navigator.push<List<GlobalDestinationSelection>>(
                        context,
                        MaterialPageRoute(builder: (_) => screen),
                      );
                  onClose?.call(result);
                },
                child: const Text('열기'),
              ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('열기'));
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String input) async {
  await tester.enterText(find.byType(TextField), input);
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('직접 입력한 도시의 시간대는 선택 결과에도 남는다', (tester) async {
    final closed = <List<GlobalDestinationSelection>?>[];
    await _open(tester, PickerCatalog(), onClose: closed.add);
    await tester.tap(find.text('일본'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('다른 방식으로 목적지 추가'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('도시 직접 입력'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('manual-city-label')), '옛 마을');
    await tester.enterText(find.byKey(const Key('manual-city-timezone')), 'Asia/Tokyo');
    await tester.pump();
    await tester.tap(find.text('추가'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('city-picker-submit')));
    await tester.pumpAndSettle();
    expect(closed.single!.single.timezone, 'Asia/Tokyo');
  });

  testWidgets('account switch cancels the open picker and its draft timer', (
    tester,
  ) async {
    final viewer = StateProvider(
      (_) => const WorkspaceViewerIdentity(userId: 'a', generation: 1),
    );
    final catalog = PickerCatalog();
    final closed = <List<GlobalDestinationSelection>?>[];
    await _open(tester, catalog, viewer: viewer, onClose: closed.add);
    await tester.tap(find.text('서울'));
    await tester.enterText(find.byType(TextField), '도쿄');
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(GlobalCityPickerScreen)),
    );
    scope.read(viewer.notifier).state = const WorkspaceViewerIdentity(
      userId: 'b',
      generation: 2,
    );
    await tester.pumpAndSettle();
    expect(closed, [null]);
    expect(catalog.discoveryCalls, hasLength(1));
    expect(find.text('열기'), findsOneWidget);
  });

  testWidgets(
    'overlong input and literal wildcards never list the entire catalog',
    (tester) async {
      final catalog = PickerCatalog();
      await _open(tester, catalog);
      await _type(tester, '가' * 101);
      expect(find.textContaining('100자'), findsOneWidget);
      expect(catalog.discoveryCalls, hasLength(1));
      for (final term in ['%', '_']) {
        await _type(tester, term);
        expect(find.textContaining('검색 결과가 없어요'), findsOneWidget);
        expect(find.byType(Checkbox), findsNothing);
      }
    },
  );
  testWidgets(
    'query-race: IME commit waits 250ms, submit merges and cancellation returns null',
    (tester) async {
      final catalog = PickerCatalog();
      final closed = <List<GlobalDestinationSelection>?>[];
      await _open(tester, catalog, onClose: closed.add);
      await tester.showKeyboard(find.byType(TextField));
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '도쿄',
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(catalog.discoveryCalls, hasLength(1));
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(text: '도쿄'),
      );
      await tester.pump(const Duration(milliseconds: 249));
      expect(catalog.discoveryCalls, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Tokyo'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(catalog.discoveryCalls, hasLength(2));
      await tester.enterText(find.byType(TextField), '유후인');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(catalog.discoveryCalls.last.query, '유후인');
      await tester.pump(const Duration(milliseconds: 300));
      expect(catalog.discoveryCalls, hasLength(3));
      await tester.tap(find.text('Yufuin Onsen'));
      await tester.pump();
      await tester.tap(find.byTooltip('취소'));
      await tester.pumpAndSettle();
      expect(closed, [null]);
    },
  );

  testWidgets(
    'country candidates, explicit scope, manual target and distinct homonyms',
    (tester) async {
      final catalog = PickerCatalog();
      await _open(tester, catalog);
      for (final input in ['일', 'Jap']) {
        await _type(tester, input);
        expect(find.text('국가·지역'), findsOneWidget);
        expect(find.text('일본 · JP').first, findsOneWidget);
      }
      await tester.tap(find.text('일본 · JP').first);
      await tester.pumpAndSettle();
      expect(find.text('일본 주요 여행지'), findsOneWidget);
      await _type(tester, '일본 도쿄');
      expect(catalog.discoveryCalls.last.countryIso2, 'JP');
      expect(find.text('Tokyo'), findsOneWidget);
      await tester.tap(find.text('일본 ×'));
      await tester.pumpAndSettle();
      expect(catalog.discoveryCalls.last.countryIso2, isNull);
      expect(catalog.discoveryCalls.last.query, '도쿄');
      await _type(tester, '고성군');
      expect(find.text('Goseong-gun, Gangwon'), findsOneWidget);
      expect(find.text('Goseong-gun, Gyeongnam'), findsOneWidget);
      await tester.tap(find.byTooltip('다른 방식으로 목적지 추가'));
      await tester.pumpAndSettle();
      expect(find.text('검색할 국가 선택'), findsOneWidget);
      expect(find.text('도시 직접 입력'), findsNothing);
      await tester.tap(find.text('일본'));
      await tester.pumpAndSettle();
      expect(find.text('Goseong-gun, Gangwon'), findsNothing);
      await tester.tap(find.byTooltip('다른 방식으로 목적지 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('도시 직접 입력'));
      await tester.pumpAndSettle();
      expect(find.text('일본 · 도시 직접 입력'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('manual-city-label')),
        '옛 마을',
      );
      await tester.pump();
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();
      expect(find.text('옛 마을 · JP ×'), findsOneWidget);
    },
  );

  testWidgets(
    'error retry restores hidden historical selection; single selection replaces it',
    (tester) async {
      final catalog = _Offline();
      final closed = <List<GlobalDestinationSelection>?>[];
      await _open(
        tester,
        catalog,
        onClose: closed.add,
        screen: const GlobalCityPickerScreen(
          allowMultiple: false,
          initialSelections: [
            GlobalDestinationSelection.snapshot(
              countryIso2: 'JP',
              countryName: '일본',
              cityId: 'retired',
              cityName: '옛 도시',
              timezone: 'Asia/Tokyo',
            ),
          ],
        ),
      );
      expect(find.textContaining('secret'), findsNothing);
      expect(find.text('국가 목록을 불러오지 못했어요.'), findsOneWidget);
      catalog.offline = false;
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('옛 도시 · JP ×'), findsOneWidget);
      await tester.tap(find.text('도쿄'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('city-picker-submit')));
      await tester.pumpAndSettle();
      expect(closed.single!.single.key, catalog.byName('JP', '도쿄').cityId);
    },
  );

  testWidgets(
    'clear restores country rail offset; ordered summary and removal agree',
    (tester) async {
      final catalog = PickerCatalog();
      await _open(tester, catalog);
      await tester.tap(find.text('서울'));
      await tester.pump();
      await tester.tap(find.text('부산'));
      await tester.pump();
      final rail = find.byKey(const PageStorageKey('picker-countries'));
      await tester.drag(rail, const Offset(0, -280));
      await tester.pumpAndSettle();
      final position = tester.getTopLeft(find.text('괌'));
      await _type(tester, '도쿄');
      await tester.tap(find.byTooltip('검색어 지우기'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('괌')), position);
      await tester.tap(find.text('2곳'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('서울').last).dy,
        lessThan(tester.getTopLeft(find.text('부산').last).dy),
      );
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('서울 · KR ×'));
      await tester.pump();
      expect(find.text('선택한 도시 1곳 추가'), findsOneWidget);
      expect(find.text('부산 · KR ×'), findsOneWidget);
    },
  );
}
