import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_type_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';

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
      await _pumpGolden(
        tester,
        width: 430,
        height: 844,
        child: const AddExpenseBottomSheet(
          schedule: _schedule,
          workspace: _workspace,
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(AddExpenseBottomSheet)),
      );
      const key = ExpenseFormKey(
        tripId: 'trip-a',
        scheduleId: 'schedule-a',
        surface: 'schedule',
      );
      await tester.ensureVisible(find.text('나만 보기'));
      await tester.tap(find.text('나만 보기'));
      await tester.pumpAndSettle();
      var state = container.read(expenseFormViewModelProvider(key));
      expect(state.visibility, ExpenseVisibility.private);
      expect(state.usage, ExpenseUsage.shared);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      state = container.read(expenseFormViewModelProvider(key));
      expect(state.visibility, ExpenseVisibility.private);
      expect(state.usage, ExpenseUsage.private);

      expect(find.text('개인 지출 (정산 제외)'), findsOneWidget);
      await tester.ensureVisible(find.text('나만 보기'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byKey(const ValueKey('expense-privacy-review')),
        matchesGoldenFile('expense_privacy/schedule_private_430x844.png'),
      );
    },
  );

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

const _schedule = ScheduleItem(
  id: 'schedule-a',
  tripId: 'trip-a',
  title: 'redacted schedule',
  description: '',
  startAt: '2026-07-01T10:00:00+09:00',
  endAt: '2026-07-01T11:00:00+09:00',
  sortOrder: 0,
  createdBy: 'viewer-a',
  status: 'confirmed',
);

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
