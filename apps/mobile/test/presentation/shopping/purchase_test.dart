import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/shopping_purchase_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';
import 'package:moyeo/presentation/shopping/viewmodels/shopping_list_viewmodel.dart';
import 'purchase_fixture.dart';

const item = ShoppingItem(
  id: '22e490ea-55a4-4496-8dd1-56d26274ea01',
  tripId: '524fe291-a603-453f-a733-960d970d9012',
  createdBy: 'owner',
  createdAt: '2026-12-22T00:00:00Z',
  updatedAt: '2026-12-22T00:00:00Z',
  name: '초콜릿',
  currency: 'USD',
  targetPrice: 10.25,
  targetPriceText: '10.25',
);

void main() {
  setUpAll(loadFonts);
  final confirm = find.text('확인');
  final fields = find.byType(TextField);
  Future<void> send(WidgetTester tester) async {
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 768.0]) {
    for (final dark in [false, true]) {
      testWidgets('private-only-once: real tab $width dark=$dark', (tester) async {
        final surface = Surface(item)..hold = Completer();
        await surface.mount(tester, width: width, dark: dark);
        expect(find.text('10.25'), findsOneWidget);
        expect(find.text('예상가: 10.25 USD', skipOffstage: false), findsOneWidget);
        await tester.enterText(fields.last, '1300.5');
        await tester.pumpAndSettle();
        await capture(tester, 'purchase-${width.toInt()}-${dark ? 'dark' : 'light'}');
        await tester.tap(confirm);
        await tester.tap(confirm);
        await tester.pump();
        expect(surface.requests, hasLength(1));
        expect(surface.requests.single, {
          'item_id': item.id, 'expected_updated_at': item.updatedAt,
          'currency': 'USD', 'actual_minor': '1025', 'add_private': true,
          'fx_to_base': '1300.5', 'request_id': isA<String>().having((s) => s.length, 'UUID', 36),
        });
        expect(find.text('저장 중…'), findsOneWidget);
        expect(surface.boundary.writes, isEmpty);
        expect(surface.stats.reads, 1);
        surface.hold!.complete();
        await tester.pumpAndSettle();
        expect(find.byType(ShoppingPurchaseDialog), findsNothing);
        expect(find.text('구매와 개인 지출을 저장했습니다.'), findsOneWidget);
        expect(surface.boundary.writes, [{WorkspaceSection.shopping, WorkspaceSection.expenses}]);
        expect(surface.stats.reads, 2);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('rollback-purchase: missing FX, lost reply, stable retry and read-only recovery', (tester) async {
    final surface = Surface(item)..lose = true;
    await surface.mount(tester);
    surface.boundary.failRead = true;
    await send(tester);
    expect(surface.requests, isEmpty);
    expect(find.textContaining('실제 환율을 입력'), findsOneWidget);
    await tester.enterText(fields.last, '1300.5');
    await send(tester);
    expect(find.textContaining('저장을 확인하지'), findsOneWidget);
    expect(find.text('1300.5'), findsOneWidget);
    expect(surface.boundary.writes, isEmpty);
    expect(surface.stats.reads, 1);
    surface.lose = false;
    await send(tester);
    expect(surface.requests, hasLength(2));
    expect(surface.requests.last, surface.requests.first);
    expect(find.textContaining('목록을 불러오지'), findsOneWidget);
    await tester.tap(find.text('새로고침'));
    await tester.pumpAndSettle();
    expect(surface.boundary.retries, 1);
    expect(surface.requests, hasLength(2));
    expect(surface.stats.reads, 2);
  });

  testWidgets('rollback-purchase: nil request never reaches the transport', (tester) async {
    final surface = Surface(item);
    await surface.mount(tester);
    final repo = surface.container.read(shoppingPurchaseRepositoryProvider);
    await expectLater(repo.purchase(
      item: item, viewer: buyer, base: 'KRW',
      input: (minor: '9007199254740993', register: false, rate: null),
      key: '00000000-0000-0000-0000-000000000000',
    ), throwsA(isA<ShoppingFailure>()));
    expect(surface.requests, isEmpty);
  });

  testWidgets('rollback-purchase: malformed acknowledgements and changed intent', (tester) async {
    final surface = Surface(item);
    await surface.mount(tester);
    await tester.enterText(fields.last, '1300.5');
    for (final patch in [
      {'created': null}, {'expense_id': null}, {'expense_id': 'bogus'}, {'buyer': 'owner'},
      {'expense_id': '00000000-0000-0000-0000-000000000000'},
      {'is_purchased': false}, {'updated_at': item.updatedAt}, {'item_id': 'other'},
      {'trip_id': 'other'}, {'actual_minor': 1025}, {'currency': 'JPY'}, {'request_id': 'other'},
    ]) {
      surface.patch = patch;
      await send(tester);
      expect(find.text('10.25'), findsOneWidget);
      expect(find.textContaining('저장을 확인하지'), findsOneWidget);
    }
    expect(surface.requests, hasLength(12));
    expect(surface.requests.map((e) => e['request_id']).toSet(), hasLength(1));
    expect(surface.boundary.writes, isEmpty);
    expect(surface.stats.reads, 1);
    surface.patch = {};
    surface.linked = true;
    await tester.enterText(fields.first, '10.26');
    await send(tester);
    expect(surface.requests.last['request_id'], isNot(surface.requests.first['request_id']));
    expect(find.textContaining('이미 등록한'), findsOneWidget);
    expect(surface.stats.reads, 1);
    expect(surface.boundary.writes, [{WorkspaceSection.shopping}]);
  });

  testWidgets('private-only-once: viewer cannot create, large price stays exact', (tester) async {
    final surface = Surface(item)..price = '90071992547409.93';
    await surface.mount(tester, role: 'viewer');
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).onChanged, isNull);
    expect(find.text('조회자는 구매만 할 수 있습니다.'), findsOneWidget);
    expect(fields, findsOneWidget);
    await capture(tester, 'viewer');
    await send(tester);
    expect(surface.requests.single['actual_minor'], '9007199254740993');
    expect(surface.requests.single['add_private'], false);
    expect(surface.requests.single['fx_to_base'], isNull);
    expect(surface.boundary.writes, [{WorkspaceSection.shopping}]);
    expect(surface.stats.reads, 1);
    expect(surface.priceReads, 0);
  });

  testWidgets('priced 1001 and warm re-entry need no second shopping read', (tester) async {
    final surface = Surface(item)..count = 1001;
    await surface.mount(tester);
    expect(find.text('10.25'), findsOneWidget);
    final money = await surface.container.read(shoppingMoneyProvider(item.tripId).future);
    expect(money.prices, hasLength(1001));
    expect(money.prices.values.first, (target: '10.25', actual: null));
    expect(money.prices.values.last, (target: '10.25', actual: '90071992547409.93'));
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    surface.visible.value = false;
    await tester.pumpAndSettle();
    surface.visible.value = true;
    await tester.pumpAndSettle();
    await tester.tap(find.text('구매하기').first);
    await tester.pumpAndSettle();
    expect(find.text('10.25'), findsOneWidget);
    expect(surface.catalogReads, 1);
    expect(surface.offsets, [0, 249, 498, 747, 996]);
    expect(surface.priceReads, 0);
    expect(surface.requests, isEmpty);
  });

  for (final raw in [null, 'NaN', '10.259', '1e2', '10.', ' 10.25']) {
    testWidgets('rollback-purchase: missing or malformed exact text $raw', (tester) async {
      final surface = Surface(item)..price = raw;
      await surface.mount(tester);
      expect(find.byType(ShoppingPurchaseDialog), findsNothing);
      expect(find.textContaining('저장된 가격'), findsOneWidget);
      expect(surface.requests, isEmpty);
      expect(surface.priceReads, 0);
    });
  }

  testWidgets('no target and no actual amount stay null on purchase only', (tester) async {
    final surface = Surface(item.copyWith(targetPrice: null))..price = null;
    await surface.mount(tester, role: 'viewer');
    await send(tester);
    expect(surface.requests.single['actual_minor'], isNull);
    expect(surface.priceReads, 0);
    expect(surface.boundary.writes, [{WorkspaceSection.shopping}]);
  });

  for (final switchAccount in [true, false]) {
    testWidgets('linked feedback stays on its originating ${switchAccount ? 'session' : 'route'}', (tester) async {
      final surface = Surface(item)..linked = true;
      await surface.mount(tester);
      await tester.enterText(fields.last, '1300.5');
      await send(tester);
      expect(find.textContaining('이미 등록한'), findsOneWidget);
      if (switchAccount) {
        surface.container.read(viewer.notifier).state =
            const WorkspaceViewerIdentity(userId: 'other', generation: 2);
      } else {
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('이미 등록한'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  testWidgets('rollback-purchase: same user new generation ignores late success', (tester) async {
    final surface = Surface(item)..hold = Completer();
    await surface.mount(tester);
    await tester.enterText(fields.last, '1300.5');
    await tester.tap(confirm);
    await tester.pump();
    expect(surface.requests, hasLength(1));
    final identity = surface.container.read(viewer.notifier);
    identity.state = const WorkspaceViewerIdentity(userId: 'other', generation: 2);
    await tester.pumpAndSettle();
    expect(find.byType(ShoppingPurchaseDialog), findsNothing);
    identity.state = const WorkspaceViewerIdentity(userId: buyer, generation: 3);
    surface.hold!.complete();
    await tester.pumpAndSettle();
    expect(surface.boundary.writes, isEmpty);
    expect(surface.stats.reads, 1);
    expect(find.textContaining('저장했습니다'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rollback-purchase: cache-only cannot submit', (tester) async {
    final surface = Surface(item)..cached = true;
    await surface.mount(tester);
    expect(find.byType(ShoppingPurchaseDialog), findsNothing);
    expect(find.textContaining('최신 목록'), findsOneWidget);
    expect(surface.requests, isEmpty);
  });

  testWidgets('rollback-purchase: stale version reads again without retrying the mutation', (tester) async {
    final surface = Surface(item)..stale = true;
    await surface.mount(tester);
    await tester.enterText(fields.last, '1300.5');
    await send(tester);
    expect(surface.requests, hasLength(1));
    expect(surface.boundary.writes, isEmpty);
    expect(surface.boundary.reads, [
      {WorkspaceSection.shopping, WorkspaceSection.members, WorkspaceSection.metadata},
    ]);
    expect(find.text('1300.5'), findsOneWidget);
    expect(surface.stats.reads, 1);
  });

  testWidgets('rollback-purchase: uncheck only acknowledges one updated row', (tester) async {
    final surface = Surface(item.copyWith(isPurchased: true))..emptyPatch = true;
    await surface.mount(tester);
    expect(surface.patches.single, {'is_purchased': false});
    expect(surface.boundary.writes, isEmpty);
    surface.emptyPatch = false;
    await tester.tap(find.text('구매 표시 해제'));
    await tester.pumpAndSettle();
    expect(surface.boundary.writes, [{WorkspaceSection.shopping}]);
    expect(surface.stats.reads, 1);
    expect(find.textContaining('삭제되지 않습니다'), findsOneWidget);
  });

  testWidgets('rollback-purchase: exact edit fails closed on a zero-row response', (tester) async {
    final surface = Surface(item)..emptyPatch = true;
    await surface.mount(tester, width: 320);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수정'));
    await tester.pumpAndSettle();
    expect(find.text('10.25'), findsOneWidget);
    await tester.enterText(fields.at(1), '10.259');
    await tester.ensureVisible(find.text('수정하기'));
    await tester.tap(find.text('수정하기'));
    await tester.pumpAndSettle();
    expect(surface.patches, isEmpty);
    await tester.enterText(fields.at(1), '10.29');
    await tester.ensureVisible(find.text('수정하기'));
    await tester.tap(find.text('수정하기'));
    await tester.pumpAndSettle();
    expect(surface.patches.single['target_price'], '10.29');
    expect(surface.patches.single.containsKey('is_purchased'), isFalse);
    expect(surface.boundary.writes, isEmpty);
    expect(find.text('10.29'), findsOneWidget);
    await capture(tester, 'form-error');
    surface.emptyPatch = false;
    await tester.ensureVisible(find.text('수정하기'));
    await tester.tap(find.text('수정하기'));
    await tester.pumpAndSettle();
    expect(surface.boundary.writes, [{WorkspaceSection.shopping}]);
    expect(find.text('수정하기'), findsNothing);
  });

  for (final (currency, text, minor) in [
    ('KRW', '12', '12'), ('KWD', '0.002', '2'), ('CLF', '0.0001', '1'),
  ]) {
    testWidgets('private-only-once: catalog $currency editorial precision', (tester) async {
      final surface = Surface(item.copyWith(currency: currency))..price = text;
      await surface.mount(tester);
      expect(find.text(text), findsOneWidget);
      await tester.enterText(fields.first, '${text}1${currency == 'KRW' ? '.1' : ''}');
      await send(tester);
      expect(surface.requests, isEmpty);
      await tester.enterText(fields.first, text);
      if (currency != 'KRW') await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await send(tester);
      expect(surface.requests.single['actual_minor'], minor);
      expect(surface.requests.single['fx_to_base'], currency == 'KRW' ? '1' : null);
    });
  }
  testWidgets('private-only-once: preserve the cents in the input', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: lightTheme,
      home: ShoppingPurchaseDialog(item: item, onConfirm: (_, _) {}),
    ));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '10.25');
  });

  testWidgets('rollback-purchase: invalid decimal stays editable', (tester) async {
    var submitted = 0;
    await tester.pumpWidget(MaterialApp(
      theme: lightTheme,
      home: ShoppingPurchaseDialog(item: item, onConfirm: (_, _) => submitted++),
    ));
    await tester.enterText(find.byType(TextField), '10.259');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(submitted, 0);
    expect(find.text('10.259'), findsOneWidget);
  });
}
