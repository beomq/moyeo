import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_phase_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/whole_word_text.dart';

/// 여행 후: 정산과 사진, 다녀온 일정으로 가는 길. 홈은 정산이 남았는지, 사진이
/// 있는지 모르므로 있다고 말하지 않는다.
class DashboardFinishedCard extends StatelessWidget {
  const DashboardFinishedCard({
    super.key,
    required this.workspace,
    this.onViewExpenses,
    this.onViewPhotos,
    this.onViewAllSchedules,
  });

  final TripWorkspace workspace;
  final VoidCallback? onViewExpenses;
  final VoidCallback? onViewPhotos;
  final VoidCallback? onViewAllSchedules;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final count =
        workspace.schedules
            .where((schedule) => schedule.status == 'confirmed')
            .length;
    return DashboardPhaseCard(
      title: '여행을 마쳤어요',
      children: [
        DashboardPhaseHighlight(
          leading: Icon(
            Icons.account_balance_wallet_outlined,
            size: 28,
            color: colors.primary,
          ),
          onTap: onViewExpenses,
          children: [
            Text('정산', style: DashboardPhaseHighlight.captionStyle(context)),
            Gaps.h2,
            WholeWordText(
              '남은 정산 확인하기',
              style: AppTextStyles.titleMedium.copyWith(color: colors.primary),
            ),
            Gaps.h2,
            WholeWordText(
              '받을 돈과 보낼 돈이 나와요',
              style: DashboardPhaseHighlight.detailStyle(context),
            ),
          ],
        ),
        DashboardPhaseAction(label: '사진 보기', onTap: onViewPhotos),
        Divider(height: 1, thickness: 1, color: colors.border),
        DashboardPhaseAction(
          label: count == 0 ? '일정 보기' : '다녀온 일정 $count곳 보기',
          onTap: onViewAllSchedules,
        ),
      ],
    );
  }
}
