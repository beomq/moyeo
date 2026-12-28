import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/schedule/widgets/confirm_wishlist_bottom_sheet.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

class DetailScheduleInfoCard extends ConsumerWidget {
  final ScheduleItem schedule;
  final TripWorkspace workspace;
  final String dateStr;
  final String timeStr;
  final ScheduleMeta meta;
  final bool isWishlist;
  final bool canEditOrDelete;
  final bool isViewer;
  final String? currentUserId;

  const DetailScheduleInfoCard({
    super.key,
    required this.schedule,
    required this.workspace,
    required this.dateStr,
    required this.timeStr,
    required this.meta,
    required this.isWishlist,
    required this.canEditOrDelete,
    required this.isViewer,
    required this.currentUserId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Resolve current user membership via lifecycle-bound memo.
    final memo =
        ref.watch(currentUserWorkspaceMemoProvider(workspace.trip.id)) ??
        WorkspaceMemo(workspace);
    final userMember = memo.memberOrViewer(currentUserId);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s12,
                  vertical: AppSpacing.s4,
                ),
                decoration: BoxDecoration(
                  color:
                      isWishlist
                          ? (isDark
                              ? colors.warning.withValues(alpha: 0.2)
                              : colors.warningLight)
                          : colors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isWishlist ? '후보' : '확정 일정',
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    color:
                        isWishlist
                            ? (isDark ? colors.warningLight : colors.warning)
                            : colors.primary,
                  ),
                ),
              ),
              Text(
                dateStr,
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          Gaps.h14,
          Text(
            schedule.title,
            style: AppTextStyles.titleLarge.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              height: 1.3,
            ),
          ),
          Gaps.h8,
          Row(
            children: [
              Icon(
                Icons.access_time_rounded,
                size: 15,
                color: colors.textLight,
              ),
              Gaps.w4,
              Text(
                timeStr.isEmpty ? '시간 미정' : timeStr,
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          if (meta.memo.isNotEmpty) ...[
            Divider(height: 28, thickness: 1, color: colors.border),
            Text(
              meta.memo,
              style: AppTextStyles.bodyMedium.copyWith(
                color: colors.textSecondary,
                height: 1.6,
              ),
            ),
          ],
          Divider(height: 28, thickness: 1, color: colors.border),
          Text(
            '포털 및 추천 정보',
            style: AppTextStyles.bodySmall.copyWith(
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
          Gaps.h10,
          Row(
            children: [
              Expanded(
                child: TouchTarget(
                  child: InkWell(
                    onTap: () async {
                      final query = Uri.encodeComponent(schedule.title);
                      final url = Uri.parse(
                        'https://www.youtube.com/results?search_query=$query',
                      );
                      if (await canLaunchUrl(url)) {
                        await launchUrl(
                          url,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                    borderRadius: AppDecorations.borderMedium,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? colors.dangerLight : colors.dangerLight,
                        border: Border.all(
                          color:
                              isDark ? colors.dangerLight : colors.dangerLight,
                        ),
                        borderRadius: AppDecorations.borderMedium,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.play_circle_fill_rounded,
                            color: AppColors.danger,
                            size: 16,
                          ),
                          Gaps.w6,
                          Text(
                            '유튜브 검색',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Gaps.w10,
              Expanded(
                child: TouchTarget(
                  child: InkWell(
                    onTap: () async {
                      final query = Uri.encodeComponent(schedule.title);
                      final url = Uri.parse(
                        'https://search.naver.com/search.naver?query=$query',
                      );
                      if (await canLaunchUrl(url)) {
                        await launchUrl(
                          url,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                    borderRadius: AppDecorations.borderMedium,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color:
                            isDark ? colors.successLight : colors.successLight,
                        border: Border.all(
                          color:
                              isDark
                                  ? colors.successLight
                                  : colors.successLight,
                        ),
                        borderRadius: AppDecorations.borderMedium,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            color: AppColors.success,
                            size: 16,
                          ),
                          Gaps.w6,
                          Text(
                            '네이버 검색',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppColors.success,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (isWishlist &&
              (schedule.createdBy == currentUserId ||
                  userMember.role == 'owner')) ...[
            Divider(height: 28, thickness: 1, color: colors.border),
            CustomButton(
              text: '일정으로 확정',
              icon: Icons.calendar_month_rounded,
              size: ButtonSize.medium,
              onPressed:
                  () => ConfirmWishlistBottomSheet.show(
                    context: context,
                    schedule: schedule,
                    workspace: workspace,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}
