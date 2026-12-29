import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/profile/viewmodels/account_deletion_controller.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class AccountDeletionSection extends StatelessWidget {
  const AccountDeletionSection({
    super.key,
    required this.state,
    required this.onRequestDeletion,
    required this.onRetry,
    required this.onReauthenticate,
  });

  final AccountDeletionState state;
  final Future<void> Function() onRequestDeletion;
  final Future<void> Function() onRetry;
  final Future<void> Function() onReauthenticate;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerAccent =
        isDark
            ? colors.danger
            : Color.alphaBlend(
              colors.textPrimary.withValues(alpha: 0.25),
              colors.danger,
            );
    return Semantics(
      container: true,
      label: '개인정보 및 계정',
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: AppDecorations.borderXLarge,
          border: Border.all(color: colors.border.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: AppDecorations.borderXLarge,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  // 일상 사용자가 실수로 탈퇴로 향하지 않도록 기본은 접어 둔다.
                  initiallyExpanded: state.status != AccountDeletionStatus.idle,
                  tilePadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s20,
                    vertical: AppSpacing.s4,
                  ),
                  childrenPadding: EdgeInsets.zero,
                  title: Text(
                    '개인정보 및 계정',
                    style: AppTextStyles.titleMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '계정 관리와 탈퇴를 볼 수 있어요.',
                    style: AppTextStyles.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  children: [
                    ListTile(
                      minTileHeight: 56,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s20,
                        vertical: AppSpacing.s4,
                      ),
                      leading: Icon(
                        Icons.person_remove_outlined,
                        color: dangerAccent,
                      ),
                      title: Text(
                        '회원 탈퇴',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: dangerAccent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        '계정과 연결된 개인정보를 삭제합니다.',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      trailing:
                          state.isBusy
                              ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.danger,
                                ),
                              )
                              : Icon(
                                Icons.arrow_forward_rounded,
                                color: colors.textSecondary,
                                size: 16,
                              ),
                      onTap:
                          state.isBusy ? null : () => _confirmDeletion(context),
                    ),
                    if (state.status != AccountDeletionStatus.idle)
                      _StatusPanel(
                        state: state,
                        onRetry: onRetry,
                        onReauthenticate: onReauthenticate,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeletion(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = AppColors.of(dialogContext);
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: AppDecorations.borderXLarge,
          ),
          icon: Icon(
            Icons.warning_amber_rounded,
            color: colors.danger,
            size: 32,
          ),
          title: const Text('계정을 삭제할까요?'),
          content: Text(
            '계정과 개인정보 삭제는 되돌릴 수 없습니다. 여행장인 여행이 있다면 먼저 삭제하거나 여행장을 변경해야 합니다.',
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.textSecondary,
              height: 1.5,
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                  color: colors.border,
                  width: AppBorders.widthRegular,
                ),
              ),
              child: const Text('취소'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.danger,
                foregroundColor: colors.surface,
                elevation: 0,
              ).withPressMark(context),
              child: const Text('계정 삭제'),
            ),
          ],
        );
      },
    );
    if (confirmed == true && context.mounted) await onRequestDeletion();
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.state,
    required this.onRetry,
    required this.onReauthenticate,
  });

  final AccountDeletionState state;
  final Future<void> Function() onRetry;
  final Future<void> Function() onReauthenticate;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final warningAccent =
        isDark
            ? colors.warning
            : Color.alphaBlend(
              colors.textPrimary.withValues(alpha: 0.35),
              colors.warning,
            );
    final (message, icon, color) = switch (state.status) {
      AccountDeletionStatus.checkingOwnerTrips => (
        '여행장 여부를 확인하고 있어요.',
        Icons.manage_search_rounded,
        colors.info,
      ),
      AccountDeletionStatus.ownerTripBlocked => (
        '여행장인 여행이 있습니다.\n여행을 삭제하거나\n여행장을 변경해 주세요.',
        Icons.group_outlined,
        warningAccent,
      ),
      AccountDeletionStatus.reauthenticationRequired => (
        state.message ?? '계정 보호를 위해 본인 확인이 필요합니다.',
        Icons.lock_outline_rounded,
        warningAccent,
      ),
      AccountDeletionStatus.reauthenticating => (
        '본인 확인을 진행하고 있어요.',
        Icons.lock_clock_outlined,
        colors.info,
      ),
      AccountDeletionStatus.submitting => (
        '계정 삭제를 안전하게 요청하고 있어요.',
        Icons.hourglass_top_rounded,
        colors.info,
      ),
      AccountDeletionStatus.pending => (
        '삭제 처리 상태를 확인하고 있어요.',
        Icons.hourglass_top_rounded,
        colors.info,
      ),
      AccountDeletionStatus.completed => (
        '계정 삭제가 완료되었습니다.',
        Icons.check_circle_outline_rounded,
        colors.success,
      ),
      AccountDeletionStatus.error => (
        state.message ?? '계정 삭제를 완료하지 못했습니다.',
        Icons.error_outline_rounded,
        colors.danger,
      ),
      AccountDeletionStatus.idle => ('', Icons.info_outline, colors.info),
    };

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(
          AppSpacing.s20,
          0,
          AppSpacing.s20,
          AppSpacing.s20,
        ),
        padding: AppSpacing.all12,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: AppDecorations.borderLarge,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: color),
                Gaps.w8,
                Expanded(
                  child: Text(
                    message,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: colors.textPrimary,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
            if (state.status == AccountDeletionStatus.pending) ...[
              Gaps.h8,
              TextButton(onPressed: onRetry, child: const Text('상태 다시 확인')),
            ] else if (state.status == AccountDeletionStatus.error) ...[
              Gaps.h8,
              TextButton(onPressed: onRetry, child: const Text('다시 시도')),
            ] else if (state.status ==
                    AccountDeletionStatus.reauthenticationRequired &&
                state.canReauthenticate) ...[
              Gaps.h8,
              TextButton(
                onPressed: onReauthenticate,
                child: const Text('본인 확인'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
