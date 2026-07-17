import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_calculator.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/widgets/profile_budget_card.dart';
import 'package:moyeo/presentation/profile/widgets/profile_category_stats_card.dart';

void main() {
  setUpAll(_loadSuitFonts);

  testWidgets('390x844 라이트 화면에서 개인 부담액 185000원을 증명한다', (tester) async {
    final calculation = calculateMyPageStats(
      workspaces: [_personalCostWorkspace],
      userId: _currentUserId,
      userBaseCurrency: 'KRW',
      rates: const {},
    );
    final stats = MyPageStats(
      totalTrips: 1,
      totalSpending: calculation.totalSpending,
      categorySpending: calculation.categorySpending,
      baseCurrency: 'KRW',
    );

    expect(calculation.totalSpending, 185000);
    expect(calculation.categorySpending['식비'], 40000);
    expect(calculation.categorySpending['숙박'], 120000);
    expect(calculation.categorySpending['쇼핑'], 25000);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            textScaler: TextScaler.linear(1),
          ),
          child: Scaffold(
            backgroundColor: lightTheme.scaffoldBackgroundColor,
            body: _ProfilePersonalCostSurface(stats: stats),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('₩185,000'), findsOneWidget);
    expect(find.text('₩120,000 (65%)'), findsOneWidget);
    expect(find.text('₩40,000 (22%)'), findsOneWidget);
    expect(find.text('₩25,000 (14%)'), findsOneWidget);
    expect(find.textContaining('₩500,000'), findsNothing);
    expect(tester.takeException(), isNull);

    await expectLater(
      find.byKey(const ValueKey('profile-personal-cost-surface')),
      matchesGoldenFile(
        'profile_personal_cost/profile_personal_share_390x844_light.png',
      ),
    );
    expect(tester.takeException(), isNull);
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
}

class _ProfilePersonalCostSurface extends StatelessWidget {
  final MyPageStats stats;

  const _ProfilePersonalCostSurface({required this.stats});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: const ValueKey('profile-personal-cost-surface'),
      child: ColoredBox(
        color: AppColors.of(context).background,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s24,
              vertical: AppSpacing.s16,
            ),
            children: [
              Text(
                'GLOBAL PROFILES',
                style: AppTextStyles.caption.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                ),
              ),
              Gaps.h4,
              Text(
                '마이페이지',
                style: AppTextStyles.titleLarge.copyWith(fontSize: 28),
              ),
              Gaps.h24,
              ProfileBudgetCard(stats: stats),
              Gaps.h16,
              ProfileCategoryStatsCard(stats: stats),
              Gaps.h24,
            ],
          ),
        ),
      ),
    );
  }
}

const _currentUserId = 'current-user';

const _personalCostWorkspace = TripWorkspace(
  trip: Trip(
    id: 'trip',
    title: '정산 검증 여행',
    startDate: '2026-07-01',
    endDate: '2026-07-04',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [],
  places: [],
  schedules: [],
  expenses: [
    Expense(
      id: 'food-equal',
      tripId: 'trip',
      title: '저녁 식비',
      totalAmount: 80000,
      currency: 'KRW',
      fxRate: 1,
      amountBase: 80000,
      paidBy: 'companion',
      createdBy: 'companion',
      visibility: ExpenseVisibility.trip,
      splitType: 'equal',
      expenseDate: '2026-07-01',
      note: '',
      payerType: 'member',
      payMethod: 'card',
      isDeposit: false,
      splitMembers: [_currentUserId, 'companion'],
      paymentType: 'personal',
      splits: {_currentUserId: 40000, 'companion': 40000},
    ),
    Expense(
      id: 'lodging-custom',
      tripId: 'trip',
      title: '호텔 숙소',
      totalAmount: 300000,
      currency: 'KRW',
      fxRate: 1,
      amountBase: 300000,
      paidBy: 'companion',
      createdBy: 'companion',
      visibility: ExpenseVisibility.trip,
      splitType: 'custom',
      expenseDate: '2026-07-02',
      note: '',
      payerType: 'member',
      payMethod: 'card',
      isDeposit: false,
      splitMembers: [_currentUserId, 'companion'],
      paymentType: 'personal',
      splits: {_currentUserId: 120000, 'companion': 180000},
    ),
    Expense(
      id: 'private-shopping',
      tripId: 'trip',
      title: '기념품 쇼핑',
      totalAmount: 25000,
      currency: 'KRW',
      fxRate: 1,
      amountBase: 25000,
      paidBy: _currentUserId,
      createdBy: _currentUserId,
      visibility: ExpenseVisibility.private,
      splitType: 'none',
      expenseDate: '2026-07-03',
      note: '',
      payerType: 'member',
      payMethod: 'cash',
      isDeposit: false,
      splitMembers: [],
      paymentType: 'private',
    ),
    Expense(
      id: 'excluded-common',
      tripId: 'trip',
      title: '공금 숙소',
      totalAmount: 500000,
      currency: 'KRW',
      fxRate: 1,
      amountBase: 500000,
      paidBy: _currentUserId,
      createdBy: _currentUserId,
      visibility: ExpenseVisibility.trip,
      splitType: 'none',
      expenseDate: '2026-07-04',
      note: '',
      payerType: 'common',
      payMethod: 'card',
      isDeposit: false,
      splitMembers: [],
      paymentType: 'common',
    ),
  ],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);
