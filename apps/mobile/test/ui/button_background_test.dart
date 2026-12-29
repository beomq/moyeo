import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_member_card.dart';
import 'package:moyeo/presentation/schedule/widgets/add_link_bottom_sheet.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_form_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_item_card.dart';

const _schedule = ScheduleItem(
  id: 'schedule',
  tripId: 'trip',
  title: '저녁 식사',
  description: '',
  startAt: null,
  endAt: null,
  sortOrder: 0,
  createdBy: 'me',
  status: 'confirmed',
);

const _expense = Expense(
  id: 'expense',
  tripId: 'trip',
  title: '저녁 식사',
  totalAmount: 20000,
  currency: 'KRW',
  fxRate: 1,
  amountBase: 20000,
  paidBy: 'me',
  createdBy: 'me',
  visibility: ExpenseVisibility.trip,
  splitType: 'equal',
  expenseDate: '2026-12-28',
  note: '',
  payerType: 'member',
  payMethod: 'card',
  isDeposit: false,
  splitMembers: ['me', 'friend'],
);

void _press() {}

Widget _receipt({bool settled = false}) => ExpenseSplitMemberCard(
  member: const TripMember(
    id: 'friend',
    name: '하늘',
    role: 'editor',
    status: 'accepted',
  ),
  expense: _expense,
  share: 10000,
  settled: settled,
  isExcluded: false,
  isMemberPayer: false,
  isLoading: false,
  canToggle: true,
  onToggle: _press,
);

Widget _shopping({bool purchased = false}) => ShoppingItemCard(
  item: ShoppingItem(
    id: 'item',
    tripId: 'trip',
    name: '녹차 과자',
    isPurchased: purchased,
    createdBy: 'me',
    createdAt: '2026-12-28T00:00:00Z',
    updatedAt: '2026-12-28T00:00:00Z',
  ),
  onTap: _press,
  onPurchasedToggle: _press,
);

final _actions = <String, Widget Function()>{
  '저장': () => const FilledButton(onPressed: _press, child: Text('저장')),
  '확인': () => const ElevatedButton(onPressed: _press, child: Text('확인')),
  '여행 만들기': () => CustomButton(text: '여행 만들기', onPressed: _press),
  '다시 시도': () => AppErrorState(message: '연결이 끊겼어요.', onRetry: _press),
  '등록하기':
      () => ShoppingFormDialog(
        tripBaseCurrency: 'KRW',
        catalog: const {'KRW': 0},
        categories: const ['음식', '기타'],
        onSave: (_, _, _, _, _, _) {},
      ),
  '추가 완료': () => const AddLinkBottomSheet(schedule: _schedule, tripId: 'trip'),
  '직접 수납 확인': _receipt,
  '구매하기': _shopping,
};

Future<void> _pump(WidgetTester tester, ThemeData theme, Widget child) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(466, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(theme: theme, home: Scaffold(body: child)),
    ),
  );
}

Color? _background(WidgetTester tester, Finder content) {
  final button = find.ancestor(
    of: content,
    matching: find.byWidgetPredicate(
      (widget) => widget is ButtonStyleButton || widget is FloatingActionButton,
    ),
  );
  if (button.evaluate().isEmpty) {
    final box = find.ancestor(of: content, matching: find.byType(DecoratedBox));
    final decoration = tester.widget<DecoratedBox>(box.first).decoration;
    return (decoration as BoxDecoration).color;
  }
  final material = find.descendant(of: button, matching: find.byType(Material));
  return tester.widget<Material>(material.first).color;
}

void main() {
  for (final (name, theme, background) in [
    ('어두운', darkTheme, const Color(0xFF6051D5)),
    ('밝은', lightTheme, const Color(0xFF4F46E5)),
  ]) {
    for (final MapEntry(key: label, value: build) in _actions.entries) {
      testWidgets('$name 화면의 $label 버튼은 같은 보라색 바탕에 흰 글자가 또렷하다', (tester) async {
        await _pump(tester, theme, build());

        final text = find.text(label);
        final foreground =
            tester.renderObject<RenderParagraph>(text).text.style!.color!;
        expect(_background(tester, text), background);
        expect(foreground, Colors.white);
        final contrast =
            (foreground.computeLuminance() + 0.05) /
            (background.computeLuminance() + 0.05);
        expect(contrast, greaterThanOrEqualTo(4.5));
      });
    }
  }

  testWidgets('어두운 화면의 다른 보라색과 비활성·위험·완료 버튼은 그대로다', (tester) async {
    const scheme = Color(0xFF7B6EF6);
    await _pump(
      tester,
      darkTheme,
      ListView(
        children: [
          const FilledButton(onPressed: null, child: Text('비활성')),
          CustomButton(text: '저장 중', enabled: false, onPressed: _press),
          CustomButton.destructive(text: '삭제', onPressed: _press),
          TextButton(onPressed: _press, child: const Text('돌아가기')),
          IconButton.filled(
            onPressed: _press,
            icon: const Icon(Icons.swap_horiz),
          ),
          const FloatingActionButton(onPressed: _press, child: Icon(Icons.add)),
          _receipt(settled: true),
          _shopping(purchased: true),
        ],
      ),
    );

    final context = tester.element(find.byType(ListView));
    expect(Theme.of(context).colorScheme.primary, scheme);
    expect(context.colors.primary, const Color(0xFF6B66CC));
    expect(AppColors.primary, const Color(0xFF4F46E5));
    for (final (content, color) in [
      (find.text('비활성'), const Color(0xFF1E1E24)),
      (find.text('저장 중'), const Color(0xFF1E1E24)),
      (find.text('삭제'), context.colors.danger),
      (find.byIcon(Icons.swap_horiz), scheme),
      (find.byIcon(Icons.add), scheme),
      (find.text('수납 취소'), context.colors.successLight),
      (find.text('구매 표시 해제'), context.colors.catBackground),
    ]) {
      expect(_background(tester, content), color, reason: '$content');
    }
    final back = tester.renderObject<RenderParagraph>(find.text('돌아가기'));
    expect(back.text.style!.color, scheme);
  });
}
