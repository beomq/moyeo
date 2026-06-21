import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/schedule/widgets/confirm_wishlist_bottom_sheet.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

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

    // Check if current user has 'owner' role in the trip workspace
    final userMember = workspace.members.firstWhere(
      (m) => m.id == currentUserId,
      orElse: () => TripMember(
        id: currentUserId ?? '',
        name: '동행자',
        role: 'viewer',
        status: 'accepted',
      ),
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: isWishlist
                      ? (isDark
                          ? const Color(0xFF332211)
                          : Colors.orange.shade50)
                      : colors.primary.withValues(
                          alpha: 0.1,
                        ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isWishlist ? '위시리스트' : '확정 일정',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isWishlist
                        ? (isDark
                            ? Colors.orange.shade300
                            : Colors.orange.shade800)
                        : colors.primary,
                  ),
                ),
              ),
              Text(
                dateStr,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            schedule.title,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.access_time_rounded,
                size: 15,
                color: colors.textLight,
              ),
              const SizedBox(width: 4),
              Text(
                timeStr.isEmpty ? '시간 미정' : timeStr,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          if (meta.memo.isNotEmpty) ...[
            Divider(
              height: 28,
              thickness: 1,
              color: colors.border,
            ),
            Text(
              meta.memo,
              style: TextStyle(
                fontSize: 14,
                color: colors.textSecondary,
                height: 1.6,
              ),
            ),
          ],
          Divider(
            height: 28,
            thickness: 1,
            color: colors.border,
          ),
          Text(
            '포털 및 추천 정보',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final query = Uri.encodeComponent(
                      schedule.title,
                    );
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
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2D1A1A)
                          : const Color(0xFFFFECEC),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF4D1A1A)
                            : Colors.red.shade100,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.play_circle_fill_rounded,
                          color: Colors.red,
                          size: 16,
                        ),
                        SizedBox(width: 6),
                        Text(
                          '유튜브 검색',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.red,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final query = Uri.encodeComponent(
                      schedule.title,
                    );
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
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1A2D22)
                          : const Color(0xFFE8F9ED),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF1D4D2F)
                            : Colors.green.shade100,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.search_rounded,
                          color: Colors.green,
                          size: 16,
                        ),
                        SizedBox(width: 6),
                        Text(
                          '네이버 검색',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.green,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (isWishlist &&
              (schedule.createdBy == currentUserId ||
                  userMember.role == 'owner')) ...[
            Divider(
              height: 28,
              thickness: 1,
              color: colors.border,
            ),
            CustomButton(
              text: '일정으로 확정',
              icon: Icons.calendar_month_rounded,
              size: ButtonSize.medium,
              onPressed: () => ConfirmWishlistBottomSheet.show(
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
