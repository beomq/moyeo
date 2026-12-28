import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';
import 'package:moyeo/presentation/schedule/widgets/confirm_wishlist_bottom_sheet.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';

class DetailBottomActionBar extends ConsumerWidget {
  final ScheduleItem schedule;
  final TripWorkspace workspace;
  final bool isWishlist;
  final bool isViewer;
  final String? currentUserId;

  const DetailBottomActionBar({
    super.key,
    required this.schedule,
    required this.workspace,
    required this.isWishlist,
    required this.isViewer,
    required this.currentUserId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isViewer) return const SizedBox.shrink();

    final colors = AppColors.of(context);
    final memo =
        ref.watch(currentUserWorkspaceMemoProvider(workspace.trip.id)) ??
        WorkspaceMemo(workspace);
    final userMember = memo.memberOrViewer(currentUserId);
    final bool canConfirm =
        userMember.role == 'owner' || schedule.createdBy == currentUserId;

    if (isWishlist && !canConfirm) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: EdgeInsets.only(
        top: AppSpacing.s12,
        bottom: MediaQuery.of(context).padding.bottom + 12,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border, width: 1)),
      ),
      child: WorkspaceContent(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 50),
              backgroundColor: colors.buttonBackground,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: AppDecorations.borderMedium,
              ),
            ),
            onPressed: () {
              if (isWishlist) {
                ConfirmWishlistBottomSheet.show(
                  context: context,
                  schedule: schedule,
                  workspace: workspace,
                );
              } else {
                AddExpenseBottomSheet.show(
                  context: context,
                  schedule: schedule,
                  workspace: workspace,
                );
              }
            },
            child: Text(
              isWishlist ? '일정으로 확정하기 📅' : '연동 경비 추가 💰',
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
