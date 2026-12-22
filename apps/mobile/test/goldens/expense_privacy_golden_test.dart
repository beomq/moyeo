import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_type_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';

import '../presentation/expenses/expense_mutation_fixture.dart';
import '../support/flutter_sdk.dart';

void main() {
  setUpAll(_loadSuitFonts);

  testWidgets('320x844 public individual selector and card remain readable', (
    tester,
  ) async {
    await _pumpGolden(
      tester,
      width: 320,
      height: 844,
      child: _ReviewSurface(visibility: ExpenseVisibility.trip),
    );

    expect(find.text('개인 지출 (정산 제외)'), findsWidgets);
    expect(find.text('여행 멤버와 공유'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(ExpenseItemCard),
        matching: find.byIcon(Icons.lock_outline),
      ),
      findsNothing,
    );
    await expectLater(
      find.byKey(const ValueKey('expense-privacy-review')),
      matchesGoldenFile('expense_privacy/public_individual_320x844.png'),
    );
  });

  testWidgets('390x844 creator private selector and card retain lock copy', (
    tester,
  ) async {
    await _pumpGolden(
      tester,
      width: 390,
      height: 844,
      child: _ReviewSurface(visibility: ExpenseVisibility.private),
    );

    expect(find.text('나만 보기'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(ExpenseItemCard),
        matching: find.byIcon(Icons.lock_outline),
      ),
      findsOneWidget,
    );
    await expectLater(
      find.byKey(const ValueKey('expense-privacy-review')),
      matchesGoldenFile('expense_privacy/creator_private_390x844.png'),
    );
  });

  testWidgets(
    '430x844 schedule sheet shows separate private visibility choice',
    (tester) async {
      final fixture = await _openSchedule(tester);
      await _pumpGolden(
        tester,
        width: 430,
        height: 844,
        child: UncontrolledProviderScope(
          container: fixture.box,
          child: AddExpenseBottomSheet(
            schedule: _schedule,
            workspace: fixture.access.workspace,
          ),
        ),
      );

      await _selectPrivateSchedule(tester);
      expect(find.text('A'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        isEmpty,
      );
      expect(fixture.writes, isEmpty);
      await expectLater(
        find.byKey(const ValueKey('expense-privacy-review')),
        matchesGoldenFile('expense_privacy/schedule_private_430x844.png'),
      );
    },
  );

  testWidgets('schedule editor submits a private KRW expense', (tester) async {
    final fixture = await _openSchedule(tester);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: fixture.box,
        child: MaterialApp(theme: lightTheme, home: const Scaffold()),
      ),
    );
    final closed = AddExpenseBottomSheet.show(
      context: tester.element(find.byType(Scaffold)),
      schedule: _schedule,
      workspace: fixture.access.workspace,
    );
    await tester.pumpAndSettle();
    await _selectPrivateSchedule(tester);
    await tester.enterText(find.byType(TextField).at(1), '12000');
    await tester.ensureVisible(find.text('경비 등록'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('경비 등록'));
    await tester.pumpAndSettle();
    final (operation, args) = fixture.writes.single;
    expect(operation, 'save_private_expense');
    expect(args['p_trip_id'], journey);
    expect(args['p_schedule_id'], _schedule.id);
    expect(args['p_original_currency'], 'KRW');
    expect(args['p_original_amount_minor'], '12000');
    expect(args['p_fx_to_base'], '1');
    expect(find.byType(AddExpenseBottomSheet), findsNothing);
    expect(find.text('경비를 확정했습니다.'), findsOneWidget);
    await closed;
  });

  testWidgets('schedule preview remains read-only', (tester) async {
    await _pumpGolden(
      tester,
      width: 430,
      height: 844,
      child: AddExpenseBottomSheet(
        schedule: _schedule.copyWith(
          tripId: _workspace.trip.id,
          createdBy: 'viewer-a',
          localStartDate: _workspace.trip.startDate,
        ),
        workspace: _workspace,
      ),
    );
    expect(find.text('읽기 전용'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).enabled,
      isFalse,
    );
  });

  testWidgets('390x844 shopping conversion states creator-owned privacy', (
    tester,
  ) async {
    await _pumpGolden(
      tester,
      width: 390,
      height: 844,
      child: ShoppingPurchaseDialog(item: _shoppingItem, onConfirm: (_, _) {}),
    );

    expect(find.text('개인 지출 (정산 제외)로 등록'), findsOneWidget);
    expect(find.text('작성자 소유의 나만 보기 경비로 생성됩니다.'), findsOneWidget);
    await expectLater(
      find.byKey(const ValueKey('expense-privacy-review')),
      matchesGoldenFile('expense_privacy/shopping_private_390x844.png'),
    );
  });

  testWidgets('768x1024 tablet preserves separate badges without clipping', (
    tester,
  ) async {
    await _pumpGolden(
      tester,
      width: 768,
      height: 1024,
      child: _ReviewSurface(visibility: ExpenseVisibility.private),
    );

    expect(find.text('개인 지출 (정산 제외)'), findsWidgets);
    expect(find.text('나만 보기'), findsWidgets);
    await expectLater(
      find.byKey(const ValueKey('expense-privacy-review')),
      matchesGoldenFile('expense_privacy/creator_private_768x1024.png'),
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

  final materialLoader = FontLoader('MaterialIcons')
    ..addFont(_loadFontFile(materialIconsFontPath));
  await materialLoader.load();
}

Future<ByteData> _loadFontFile(String path) async {
  final bytes = await File(path).readAsBytes();
  return ByteData.sublistView(bytes);
}

Future<void> _pumpGolden(
  WidgetTester tester, {
  required double width,
  required double height,
  required Widget child,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });

  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: lightTheme,
        home: MediaQuery(
          data: MediaQueryData(size: Size(width, height)),
          child: Scaffold(
            backgroundColor: lightTheme.scaffoldBackgroundColor,
            body: RepaintBoundary(
              key: const ValueKey('expense-privacy-review'),
              child: ColoredBox(
                color: lightTheme.scaffoldBackgroundColor,
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

class _ReviewSurface extends StatelessWidget {
  const _ReviewSurface({required this.visibility});

  final ExpenseVisibility visibility;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.s16),
        children: [
          Text('정산 용도', style: AppTextStyles.bodySmall),
          Gaps.h8,
          ExpenseTypeSelector(selectedType: 'private', onTypeChanged: (_) {}),
          Text('공개 범위', style: AppTextStyles.bodySmall),
          Gaps.h8,
          ExpenseVisibilitySelector(visibility: visibility, onChanged: (_) {}),
          Gaps.h20,
          Text('경비 목록', style: AppTextStyles.bodySmall),
          Gaps.h8,
          ExpenseItemCard(
            expense: _expense(visibility: visibility),
            workspace: _workspace,
            userBaseCurrency: 'KRW',
            rates: const {},
          ),
        ],
      ),
    );
  }
}

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-a',
    title: 'redacted trip',
    startDate: '2026-07-01',
    endDate: '2026-07-03',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'viewer-a', name: 'A', role: 'editor', status: 'accepted'),
    TripMember(id: 'viewer-b', name: 'B', role: 'owner', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

final _schedule = schedule.copyWith(title: 'redacted schedule');

// Keep the original display names without replacing the access or catalog providers.
class _ScheduleFixture extends ExpenseFixture {
  @override
  Future<http.Response> reply(http.Request req) async {
    if (req.url.pathSegments.last != 'list_trip_member_displays') {
      return super.reply(req);
    }
    return http.Response(
      jsonEncode([
        {'id': writer, 'name': 'A'},
        {'id': debtor, 'name': 'B'},
      ]),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

Future<ExpenseFixture> _openSchedule(WidgetTester tester) async {
  final fixture =
      (await tester.runAsync(() async => _ScheduleFixture()))!
        ..writerRole = 'editor'
        ..payerDeparted = true
        ..deleted = true;
  await fixture.open();
  expect(fixture.box.read(expenseBackendProvider), isTrue);
  expect(fixture.access.editor, isTrue);
  expect(fixture.access.viewer.userId, writer);
  expect(fixture.access.read.catalog['KRW']?.active, isTrue);
  expect(fixture.access.read.catalog['KRW']?.exponent, 0);
  return fixture;
}

Future<void> _selectPrivateSchedule(WidgetTester tester) async {
  final sheet = tester.element(find.byType(AddExpenseBottomSheet));
  final container = ProviderScope.containerOf(sheet);
  final key = ExpenseFormKey(
    tripId: _schedule.tripId,
    scheduleId: _schedule.id,
    surface: 'schedule',
  );
  final provider = expenseFormViewModelProvider(key);
  var state = container.read(provider);
  expect(state.isInitialized, isTrue);
  expect(state.visibility, ExpenseVisibility.trip);
  expect(state.usage, ExpenseUsage.shared);
  expect(state.splitMemberIds, unorderedEquals([writer, debtor]));

  // The shared fixture suggests USD. Select the original KRW through the menu.
  await tester.tap(find.text('USD'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('KRW').hitTestable());
  await tester.pumpAndSettle();
  expect(container.read(provider).currency, 'KRW');

  await tester.ensureVisible(find.text('나만 보기'));
  await tester.tap(find.text('나만 보기'));
  await tester.pumpAndSettle();
  state = container.read(provider);
  expect(state.visibility, ExpenseVisibility.private);
  expect(state.usage, ExpenseUsage.shared);

  await tester.tap(find.byType(Switch));
  await tester.pumpAndSettle();
  state = container.read(provider);
  expect(state.visibility, ExpenseVisibility.private);
  expect(state.usage, ExpenseUsage.private);
  expect(state.splitMemberIds, isEmpty);
  expect(state.paidBy, writer);
  expect(find.text('개인 지출 (정산 제외)'), findsOneWidget);
  await tester.ensureVisible(find.text('나만 보기'));
  await tester.pumpAndSettle();
  final button = tester.widget<FilledButton>(find.byType(FilledButton));
  expect(button.enabled, isTrue);
  expect(find.text('경비 등록').hitTestable(), findsOneWidget);
  expect(find.text('읽기 전용'), findsNothing);
}

const _shoppingItem = ShoppingItem(
  id: 'shopping-a',
  tripId: 'trip-a',
  name: 'redacted shopping',
  category: 'souvenir',
  currency: 'KRW',
  createdBy: 'viewer-a',
  createdAt: '2026-07-01T00:00:00Z',
  updatedAt: '2026-07-01T00:00:00Z',
);

Expense _expense({required ExpenseVisibility visibility}) {
  return Expense(
    id: 'expense-a',
    tripId: 'trip-a',
    title: 'redacted individual expense',
    totalAmount: 12000,
    currency: 'KRW',
    fxRate: 1,
    amountBase: 12000,
    paidBy: 'viewer-a',
    createdBy: 'viewer-a',
    visibility: visibility,
    splitType: 'unconfigured',
    expenseDate: '2026-07-01',
    note: '',
    payerType: 'individual',
    payMethod: 'cash',
    isDeposit: false,
    splitMembers: const [],
    paymentType: 'private',
  );
}
