import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_detail_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_form_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';

void main() {
  group('form and dialog responsive layout', () {
    testWidgets(
      'expense split editor fits compact width with long member names',
      (tester) async {
        await tester.pumpResponsiveWidget(
          width: 320,
          height: 640,
          child: ProviderScope(
            child: SingleChildScrollView(
              child: ExpenseSplitEditor(
                expense: _expense(splitType: 'custom'),
                workspace: _workspace(),
                showHeader: false,
              ),
            ),
          ),
        );

        expect(find.text('각자 메뉴 금액 입력'), findsOneWidget);
        expect(find.textContaining('김아주긴동행자이름'), findsOneWidget);
        expect(find.byType(TextField), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'shopping form dialog remains scrollable above keyboard inset',
      (tester) async {
        await tester.pumpResponsiveWidget(
          width: 320,
          height: 568,
          viewInsets: const EdgeInsets.only(bottom: 260),
          child: ShoppingFormDialog(
            tripBaseCurrency: 'KRW',
            categories: const ['전체', '음식', '선물', '화장품', '기념품', '기타'],
            onSave: (_, _, _, _, _, _) {},
          ),
        );

        expect(find.text('새 쇼핑 아이템 추가'), findsOneWidget);
        expect(find.text('등록하기'), findsOneWidget);
        expect(find.byType(SingleChildScrollView), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shopping purchase dialog handles compact keyboard layout', (
      tester,
    ) async {
      await tester.pumpResponsiveWidget(
        width: 320,
        height: 568,
        viewInsets: const EdgeInsets.only(bottom: 240),
        child: ShoppingPurchaseDialog(
          item: _shoppingItem(),
          onConfirm: (_, _) {},
        ),
      );

      expect(find.textContaining('구매 완료'), findsOneWidget);
      expect(find.text('확인'), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shopping detail dialog caps width on tablet surfaces', (
      tester,
    ) async {
      await tester.pumpResponsiveWidget(
        width: 768,
        height: 1024,
        child: ShoppingDetailDialog(
          item: _shoppingItem(name: '긴 이름의 기념품 쇼핑 아이템 상세 보기'),
          onEdit: () {},
          onDelete: () {},
        ),
      );

      final scrollView = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(SingleChildScrollView),
      );
      final contentWidth = tester.getSize(scrollView).width;
      expect(contentWidth, lessThanOrEqualTo(520));
      expect(find.text('수정'), findsOneWidget);
      expect(find.text('삭제'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

extension on WidgetTester {
  Future<void> pumpResponsiveWidget({
    required double width,
    required double height,
    required Widget child,
    EdgeInsets viewInsets = EdgeInsets.zero,
  }) async {
    view.physicalSize = Size(width, height);
    view.devicePixelRatio = 1;
    addTearDown(() {
      view.resetPhysicalSize();
      view.resetDevicePixelRatio();
    });

    await pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, height),
            viewInsets: viewInsets,
          ),
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    );
    await pumpAndSettle();
  }
}

TripWorkspace _workspace() {
  return TripWorkspace(
    trip: const Trip(
      id: 'trip-1',
      title: '테스트 여행',
      startDate: '2026-07-01',
      endDate: '2026-07-03',
      description: '',
      baseCurrency: 'KRW',
    ),
    members: const [
      TripMember(
        id: 'member-1',
        name: '김아주긴동행자이름열두글자',
        role: 'owner',
        status: 'accepted',
      ),
      TripMember(
        id: 'member-2',
        name: '박정산참여자이름도길게',
        role: 'viewer',
        status: 'accepted',
      ),
      TripMember(
        id: 'member-3',
        name: '최폴더블태블릿테스터',
        role: 'viewer',
        status: 'accepted',
      ),
    ],
    places: const [],
    schedules: const [],
    expenses: const [],
    photos: const [],
    scheduleVotes: const [],
    shoppingItems: const [],
  );
}

Expense _expense({String splitType = 'equal'}) {
  return Expense(
    id: 'expense-1',
    tripId: 'trip-1',
    title: '아주 긴 저녁 식사 경비',
    totalAmount: 123456,
    currency: 'KRW',
    fxRate: 1,
    amountBase: 123456,
    paidBy: 'member-1',
    createdBy: 'member-1',
    visibility: ExpenseVisibility.trip,
    splitType: splitType,
    expenseDate: '2026-07-02',
    note: '',
    payerType: 'shared',
    payMethod: 'cash',
    isDeposit: false,
    splitMembers: const ['member-1', 'member-2', 'member-3'],
    paymentType: 'personal',
    splits: const {'member-1': 41152, 'member-2': 41152, 'member-3': 41152},
  );
}

ShoppingItem _shoppingItem({String name = '접이식 태블릿 테스트 기념품'}) {
  return ShoppingItem(
    id: 'shopping-1',
    tripId: 'trip-1',
    name: name,
    category: 'souvenir',
    targetPrice: 1200,
    currency: 'JPY',
    memo: '작은 화면에서도 다이얼로그가 잘 보여야 합니다.',
    createdBy: 'member-1',
    createdAt: '2026-07-02T00:00:00Z',
    updatedAt: '2026-07-02T00:00:00Z',
  );
}
