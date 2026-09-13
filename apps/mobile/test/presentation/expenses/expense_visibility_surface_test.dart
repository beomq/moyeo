import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_type_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('expense visibility surface', () {
    testWidgets(
      'Given a trip-visible individual expense, when its card renders, then usage and visibility remain separate without a lock',
      (tester) async {
        await _pumpSurface(
          tester,
          ExpenseItemCard(
            expense: _expense(
              visibility: ExpenseVisibility.trip,
              paymentType: 'private',
            ),
            workspace: _workspace,
            userBaseCurrency: 'KRW',
            rates: const {},
          ),
        );

        expect(find.text('개인 지출 (정산 제외)'), findsOneWidget);
        expect(find.text('여행 멤버와 공유'), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsNothing);
      },
    );

    testWidgets(
      'Given a creator private expense, when its card renders, then it shows the independent lock and privacy copy',
      (tester) async {
        await _pumpSurface(
          tester,
          ExpenseItemCard(
            expense: _expense(
              visibility: ExpenseVisibility.private,
              paymentType: 'private',
            ),
            workspace: _workspace,
            userBaseCurrency: 'KRW',
            rates: const {},
          ),
        );

        expect(find.text('개인 지출 (정산 제외)'), findsOneWidget);
        expect(find.text('나만 보기'), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      },
    );

    testWidgets(
      'Given the former private usage option, when the selector renders, then it names settlement exclusion instead of privacy',
      (tester) async {
        await _pumpSurface(
          tester,
          ExpenseTypeSelector(selectedType: 'private', onTypeChanged: (_) {}),
        );

        expect(find.text('개인 지출 (정산 제외)'), findsOneWidget);
        expect(find.text('나만 보기'), findsNothing);
      },
    );

    testWidgets(
      'Given the selected individual usage option, when rendered, then it exposes selected button semantics',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await _pumpSurface(
          tester,
          ExpenseTypeSelector(selectedType: 'private', onTypeChanged: (_) {}),
        );

        final option = find.byKey(const ValueKey('expense-type-private'));
        expect(option, findsOneWidget);
        expect(
          tester.getSemantics(option),
          matchesSemantics(
            hasSelectedState: true,
            isSelected: true,
            isButton: true,
            isFocusable: true,
            hasTapAction: true,
            hasFocusAction: true,
          ),
        );
        semantics.dispose();
      },
    );

    testWidgets(
      'Given a 398dp schedule-sheet content width, when visibility options render, then they stack before Korean copy can orphan',
      (tester) async {
        await _pumpSurface(
          tester,
          SizedBox(
            width: 398,
            child: ExpenseVisibilitySelector(
              visibility: ExpenseVisibility.private,
              onChanged: (_) {},
            ),
          ),
          width: 430,
        );

        final layout = find.byKey(const ValueKey('expense-visibility-options'));
        expect(layout, findsOneWidget);
        expect(tester.widget(layout), isA<Column>());
      },
    );

    testWidgets(
      'Given schedule-linked creation, when its sheet renders, then it offers the independent visibility selector at compact width',
      (tester) async {
        await _pumpSurface(
          tester,
          ProviderScope(
            child: AddExpenseBottomSheet(
              schedule: _schedule,
              workspace: _workspace,
            ),
          ),
          width: 320,
        );

        expect(find.text('공개 범위'), findsOneWidget);
        expect(find.text('여행 멤버와 공유'), findsOneWidget);
        expect(find.text('나만 보기'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'schedule-linked expense uses the explicit local date without requiring an instant',
      (tester) async {
        final schedule = _schedule.copyWith(
          startAt: null,
          endAt: null,
          localStartDate: '2026-07-02',
        );
        await _pumpSurface(
          tester,
          ProviderScope(
            child: AddExpenseBottomSheet(
              schedule: schedule,
              workspace: _workspace,
            ),
          ),
        );
        await tester.pump();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(AddExpenseBottomSheet)),
        );
        const key = ExpenseFormKey(
          tripId: 'trip-a',
          scheduleId: 'schedule-a',
          surface: 'schedule',
        );
        expect(
          container.read(expenseFormViewModelProvider(key)).expenseDate,
          '2026-07-02',
        );
      },
    );

    testWidgets(
      'schedule-linked expense defaults to its stop payment currency',
      (tester) async {
        final schedule = _schedule.copyWith(stopId: 'paris-stop');
        await _pumpSurface(
          tester,
          ProviderScope(
            overrides: [
              expenseCurrencyDefaultsProvider.overrideWith(
                (_, __) async => const Result.success(
                  ExpenseCurrencyDefaults(
                    currencyByStopId: {'paris-stop': 'EUR'},
                    orderedCurrencies: ['JPY', 'EUR'],
                  ),
                ),
              ),
            ],
            child: AddExpenseBottomSheet(
              schedule: schedule,
              workspace: _workspace,
            ),
          ),
        );
        await tester.pump();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(AddExpenseBottomSheet)),
        );
        const key = ExpenseFormKey(
          tripId: 'trip-a',
          scheduleId: 'schedule-a',
          surface: 'schedule',
        );
        expect(
          container.read(expenseFormViewModelProvider(key)).currency,
          'EUR',
        );
      },
    );

    testWidgets(
      'Given standard creation, when the real screen initializes, then it defaults to trip visibility and keeps both selectors independent',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetDevicePixelRatio();
          tester.view.resetPhysicalSize();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWith((ref) => _creator),
              currentUserTripWorkspaceProvider.overrideWith(
                _StaticWorkspaceViewModel.new,
              ),
            ],
            child: MaterialApp(
              theme: lightTheme,
              home: const AddExpenseScreen(tripId: 'trip-a'),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(AddExpenseScreen)),
        );
        const key = ExpenseFormKey(tripId: 'trip-a', surface: 'standard');
        var state = container.read(expenseFormViewModelProvider(key));
        expect(state.isInitialized, isTrue);
        expect(state.visibility, ExpenseVisibility.trip);
        expect(
          find.byKey(const ValueKey('expense-type-private')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('expense-type-private')),
        );
        await tester.tap(find.byKey(const ValueKey('expense-type-private')));
        await tester.pump();
        state = container.read(expenseFormViewModelProvider(key));
        expect(state.usage, ExpenseUsage.private);
        expect(state.visibility, ExpenseVisibility.trip);

        await tester.ensureVisible(find.text('나만 보기'));
        await tester.tap(find.text('나만 보기'));
        await tester.pump();
        state = container.read(expenseFormViewModelProvider(key));
        expect(state.usage, ExpenseUsage.private);
        expect(state.visibility, ExpenseVisibility.private);
      },
    );

    testWidgets(
      'Given shopping conversion, when the purchase dialog renders, then it states the creator-owned private expense contract',
      (tester) async {
        await _pumpSurface(
          tester,
          ShoppingPurchaseDialog(item: _shoppingItem, onConfirm: (_, _) {}),
          width: 320,
        );

        expect(find.text('개인 지출 (정산 제외)로 등록'), findsOneWidget);
        expect(find.text('작성자 소유의 나만 보기 경비로 생성됩니다.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Given shopping conversion, when the creator clears the expense option and confirms, then the dialog forwards the entered price and explicit flag',
      (tester) async {
        double? deliveredPrice;
        bool? deliveredAddToExpense;
        await _pumpSurface(
          tester,
          ShoppingPurchaseDialog(
            item: _shoppingItem,
            onConfirm: (price, addToExpense) {
              deliveredPrice = price;
              deliveredAddToExpense = addToExpense;
            },
          ),
          width: 390,
        );

        final checkboxFinder = find.byKey(
          const ValueKey('shopping-add-to-expense'),
        );
        final checkbox = tester.widget<Checkbox>(checkboxFinder);
        expect(checkbox.value, isTrue);
        await tester.tap(checkboxFinder);
        await tester.pump();
        await tester.enterText(find.byType(TextField), '12345');
        await tester.tap(find.text('확인'));
        await tester.pump();

        expect(deliveredPrice, 12345);
        expect(deliveredAddToExpense, isFalse);
      },
    );
  });
}

Future<void> _pumpSurface(
  WidgetTester tester,
  Widget child, {
  double width = 390,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });

  await tester.pumpWidget(
    MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(child: child),
        ),
      ),
    ),
  );
  await tester.pump();
}

const _schedule = ScheduleItem(
  id: 'schedule-a',
  tripId: 'trip-a',
  title: 'redacted schedule',
  description: '',
  startAt: '2026-07-01T10:00:00+09:00',
  endAt: '2026-07-01T11:00:00+09:00',
  sortOrder: 0,
  createdBy: 'creator-a',
  status: 'confirmed',
);

const _shoppingItem = ShoppingItem(
  id: 'shopping-a',
  tripId: 'trip-a',
  name: 'redacted shopping',
  category: 'souvenir',
  currency: 'KRW',
  createdBy: 'creator-a',
  createdAt: '2026-07-01T00:00:00Z',
  updatedAt: '2026-07-01T00:00:00Z',
);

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
    TripMember(id: 'creator-a', name: 'A', role: 'editor', status: 'accepted'),
    TripMember(id: 'member-b', name: 'B', role: 'owner', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

Expense _expense({
  required ExpenseVisibility visibility,
  required String paymentType,
}) {
  return Expense(
    id: 'expense-a',
    tripId: 'trip-a',
    title: 'redacted expense',
    totalAmount: 12000,
    currency: 'KRW',
    fxRate: 1,
    amountBase: 12000,
    paidBy: 'creator-a',
    createdBy: 'creator-a',
    visibility: visibility,
    splitType: 'unconfigured',
    expenseDate: '2026-07-01',
    note: '',
    payerType: 'individual',
    payMethod: 'cash',
    isDeposit: false,
    splitMembers: const [],
    paymentType: paymentType,
  );
}

class _StaticWorkspaceViewModel extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);
}

const _creator = User(
  id: 'creator-a',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-01T00:00:00Z',
);
