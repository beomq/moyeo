import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/avatar_helper.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';

class ProfileCompanionsCard extends StatelessWidget {
  final MyPageStats stats;

  const ProfileCompanionsCard({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: AppSpacing.all20,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '함께한 동행자 목록',
            style: AppTextStyles.bodySmall.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          Gaps.h16,
          stats.isLoading
              ? const Center(
                child: Padding(
                  padding: AppSpacing.all12,
                  child: LoadingIndicator(),
                ),
              )
              : (stats.companions.isEmpty
                  ? Center(
                    child: Padding(
                      padding: AppSpacing.v12,
                      child: Text(
                        '아직 등록된 다른 멤버가 없습니다.',
                        style: AppTextStyles.bodySmall,
                      ),
                    ),
                  )
                  : _buildCompanionsList(context, stats.companions)),
        ],
      ),
    );
  }

  Widget _buildCompanionsList(
    BuildContext context,
    List<CompanionInfo> companions,
  ) {
    final colors = AppColors.of(context);
    return Column(
      children:
          companions.map((comp) {
            return Container(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s10),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: AppColors.border,
                    width: 0.5,
                    style: BorderStyle.solid,
                  ),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.background,
                    backgroundImage:
                        comp.avatarUrl != null &&
                                getAvatarUrl(comp.avatarUrl!).isNotEmpty
                            ? NetworkImage(getAvatarUrl(comp.avatarUrl!))
                                as ImageProvider
                            : null,
                    child:
                        comp.avatarUrl == null ||
                                getAvatarUrl(comp.avatarUrl!).isEmpty
                            ? Text(
                              comp.name.isNotEmpty
                                  ? comp.name.substring(0, 1).toUpperCase()
                                  : 'U',
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            )
                            : null,
                  ),
                  Gaps.w12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          comp.name,
                          style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Gaps.h2,
                        Text(
                          '함께한 여행: ${comp.trips.join(", ")}',
                          style: AppTextStyles.caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Gaps.w8,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s10,
                      vertical: AppSpacing.s4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.infoLight,
                      borderRadius: AppDecorations.borderSmall,
                    ),
                    child: Text(
                      '${comp.count}회',
                      style: AppTextStyles.caption.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.info,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
    );
  }
}
