import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/widgets/profile_budget_card.dart';
import 'package:moyeo/presentation/profile/widgets/profile_category_stats_card.dart';

void main() {
  testWidgets('개인 부담액 의미를 설명하는 문구를 표시한다', (tester) async {
    const stats = MyPageStats(
      totalSpending: 185000,
      categorySpending: {'식비': 40000, '숙박': 120000, '쇼핑': 25000},
      baseCurrency: 'KRW',
    );

    await tester.pumpWidget(_ProfileStatsHarness(stats: stats));

    expect(find.text('내가 부담한 누적 여행비'), findsOneWidget);
    expect(find.text('정산 배분액과 내 비공개 경비 합산 · 입금/공금/미배분 제외'), findsOneWidget);
    expect(find.text('내 지출 카테고리'), findsOneWidget);
    expect(find.text('여행 누적 총 지출'), findsNothing);
    expect(find.text('카테고리별 지출 통계'), findsNothing);
  });

  testWidgets('개인 부담액이 없으면 정산 기준 빈 상태를 표시한다', (tester) async {
    await tester.pumpWidget(const _ProfileStatsHarness(stats: MyPageStats()));

    expect(find.text('정산 배분된 개인 경비가 없습니다.'), findsOneWidget);
    expect(find.text('등록된 지출 내역이 없습니다.'), findsNothing);
  });
}

class _ProfileStatsHarness extends StatelessWidget {
  final MyPageStats stats;

  const _ProfileStatsHarness({required this.stats});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ProfileBudgetCard(stats: stats),
            const SizedBox(height: 16),
            ProfileCategoryStatsCard(stats: stats),
          ],
        ),
      ),
    );
  }
}
