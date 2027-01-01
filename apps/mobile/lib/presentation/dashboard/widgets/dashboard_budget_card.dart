import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/workspace/viewmodels/public_expense_totals.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

Future<void> _readBudget(
  WidgetRef ref,
  String id, {
  bool refresh = false,
}) async {
  final viewer = ref.read(currentWorkspaceViewerProvider);
  if (viewer == null || viewer.userId != ref.read(currentUserProvider)?.id) {
    return;
  }
  final vm = ref.read(currentUserTripWorkspaceProvider(id).notifier);
  final failed = ref.read(workspaceReadStatusProvider(id)).blocking;
  if (failed.isNotEmpty && !failed.contains(WorkspaceSection.expenses)) {
    await vm.retryFailedReads();
    return;
  }
  // Bridge to the first render only for the session that pressed the button.
  final lease = ref.listenManual(settlementProvider(id).notifier, (_, _) {});
  final session = ref.listenManual(currentWorkspaceViewerProvider, (_, next) {
    if (next != viewer) lease.close();
  });
  try {
    if (failed.isNotEmpty) {
      await vm.retryFailedReads();
    } else if (refresh) {
      await vm.refreshSections(expenseSection);
    } else {
      await vm.ensureSections(expenseSection);
    }
    await WidgetsBinding.instance.endOfFrame;
  } finally {
    lease.close();
    session.close();
  }
}

class DashboardBudgetCard extends ConsumerWidget {
  final TripWorkspace workspace;

  const DashboardBudgetCard({super.key, required this.workspace});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUserId = ref.watch(currentUserProvider)?.id;
    if (currentUserId == null ||
        ref.watch(currentWorkspaceViewerProvider)?.userId != currentUserId) {
      return const SizedBox.shrink();
    }
    final member = ref
        .watch(currentUserWorkspaceMemoProvider(workspace.trip.id))
        ?.memberFor(currentUserId);
    if (member == null ||
        member.status != 'accepted' ||
        !const {'owner', 'editor'}.contains(member.role)) {
      return const SizedBox.shrink();
    }
    final isOwner = member.role == 'owner';

    final status = ref.watch(workspaceReadStatusProvider(workspace.trip.id));
    if (!status.canWrite(WorkspaceSection.expenses)) {
      return OutlinedButton(
        onPressed: () => _readBudget(ref, workspace.trip.id),
        child: Text(status.blocking.isNotEmpty ? '여행 정보 다시 불러오기' : '공금 예산 현황 보기'),
      );
    }
    final totals = ref.watch(publicExpenseTotalsProvider(workspace.trip.id));
    final colors = AppColors.of(context);

    final double percent =
        totals == null || totals.deposits == BigInt.zero
            ? 0
            : (totals.spent / totals.deposits).clamp(0.0, 1.0);
    final int usagePercentage = (percent * 100).round();

    final isUnpaid = totals?.deposits == BigInt.zero;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: TouchArea(
        padding: AppSpacing.all20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: AppSpacing.s8,
                    runSpacing: AppSpacing.s6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 18,
                        color: colors.textPrimary,
                      ),
                      Text(
                        '공금 예산 현황',
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (isOwner)
                        TouchTarget(
                          child: PressInk(
                            onTap:
                                () => showTreasurerSelectDialog(
                                  context,
                                  workspace,
                                  ref,
                                ),
                            decoration: BoxDecoration(
                              color: colors.primary.withAlpha(20),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Text(
                                '총무 설정',
                                style: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Gaps.w8,
                if (totals != null)
                  Container(
                    padding: AppSpacing.chip,
                    decoration: BoxDecoration(
                      color:
                          isUnpaid
                              ? (Theme.of(context).brightness == Brightness.dark
                                  ? const Color(0xFF7F1D1D)
                                  : const Color(0xFFFEE2E2))
                              : (Theme.of(context).brightness == Brightness.dark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFEFF6FF)),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      isUnpaid ? '회비 미입금' : '$usagePercentage% 사용됨',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color:
                            isUnpaid
                                ? (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xFFFCA5A5)
                                    : const Color(0xFFEF4444))
                                : colors.primary,
                      ),
                    ),
                  ),
              ],
            ),
            Gaps.h16,
            if (totals == null)
              TextButton(
                onPressed:
                    () => _readBudget(ref, workspace.trip.id, refresh: true),
                child: const Text('공금 합계 미확정 · 다시 불러오기'),
              )
            else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: percent,
                  minHeight: 8,
                  backgroundColor: colors.catBackground,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    usagePercentage > 85
                        ? (Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFFEF4444))
                        : colors.primary,
                  ),
                ),
              ),
              Gaps.h14,
              Text.rich(
                TextSpan(
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textLight,
                  ),
                  children: [
                    TextSpan(
                      text: '${totals.base(totals.spent)} ',
                      style: AppTextStyles.titleMedium.copyWith(
                        fontSize: 20,
                        color: colors.textPrimary,
                      ),
                    ),
                    TextSpan(
                      text: '/ 걷은 공금: ${totals.base(totals.deposits)}',
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w500,
                        color: colors.textLight,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
