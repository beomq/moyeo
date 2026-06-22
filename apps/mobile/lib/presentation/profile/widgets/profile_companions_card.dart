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
    return Container(
      padding: AppSpacing.all20,
      decoration: BoxDecoration(
        color: AppColors.of(context).surface,
        borderRadius: AppDecorations.borderXLarge,
        border: Border.all(
          color: AppColors.of(context).border.withValues(alpha: 0.5),
        ),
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
          const Text(
            '함께한 동행자 목록',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          Gaps.h16,
          stats.isLoading
              ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(12.0),
                  child: LoadingIndicator(),
                ),
              )
              : (stats.companions.isEmpty
                  ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12.0),
                      child: Text(
                        '아직 등록된 다른 멤버가 없습니다.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children:
          companions.map((comp) {
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 10.0),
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
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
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
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Gaps.h2,
                        Text(
                          '함께한 여행: ${comp.trips.join(", ")}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textLight,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Gaps.w8,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF14202D)
                              : const Color(0xFFEFF6FF),
                      borderRadius: AppDecorations.borderSmall,
                    ),
                    child: Text(
                      '${comp.count}회',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color:
                            isDark
                                ? const Color(0xFF60A5FA)
                                : const Color(0xFF1D4ED8),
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
