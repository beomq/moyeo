// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';
import '../../../../core/config.dart';
import '../../../../core/constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_borders.dart';
import '../../../../core/util/storage_url.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

class WishlistItemCard extends StatelessWidget {
  final ScheduleItem schedule;
  final WorkspaceMemo memo;
  final String? currentUserId;
  final bool isViewer;
  final Future<void> Function(String scheduleId, bool vote) onVote;
  final Future<void> Function(String scheduleId) onDelete;
  final VoidCallback onTap;

  WishlistItemCard({
    super.key,
    required this.schedule,
    required this.memo,
    required this.currentUserId,
    required this.isViewer,
    required this.onVote,
    required this.onDelete,
    required this.onTap,
  });

  Widget _buildPlaceIconPlaceholder(
    String? category,
    AppColorsExtension colors,
  ) {
    IconData iconData = Icons.place_outlined;
    if (category != null) {
      switch (category) {
        case 'restaurant':
          iconData = Icons.restaurant_outlined;
          break;
        case 'cafe':
          iconData = Icons.local_cafe_outlined;
          break;
        case 'accommodation':
          iconData = Icons.hotel_outlined;
          break;
        case 'landmark':
          iconData = Icons.landscape_outlined;
          break;
        case 'shopping':
          iconData = Icons.shopping_bag_outlined;
          break;
        case 'airport':
          iconData = Icons.local_airport_outlined;
          break;
        case 'transport':
          iconData = Icons.directions_bus_outlined;
          break;
        case 'etc':
        default:
          iconData = Icons.place_outlined;
          break;
      }
    }
    return Center(child: Icon(iconData, color: colors.textLight, size: 24));
  }

  Widget _buildVotersAvatars(
    List<TripMember> votedMembers,
    AppColorsExtension colors,
    bool isDark,
  ) {
    if (votedMembers.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 20,
      width: (votedMembers.length > 3 ? 4 : votedMembers.length) * 12.0 + 8.0,
      child: Stack(
        children: [
          ...List.generate(votedMembers.length > 3 ? 3 : votedMembers.length, (
            index,
          ) {
            final member = votedMembers[index];
            final avatarUrl = member.avatarUrl;
            return Positioned(
              left: index * 12.0,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: colors.background,
                    width: AppBorders.widthRegular,
                  ),
                ),
                child: CircleAvatar(
                  radius: 9,
                  backgroundColor: colors.border,
                  backgroundImage:
                      avatarUrl != null && avatarUrl.isNotEmpty
                          ? AppNetworkImage.circleAvatarProvider(
                            imageUrl: toPublicStorageUrl(avatarUrl),
                            radius: 9,
                          )
                          : null,
                  child:
                      avatarUrl == null || avatarUrl.isEmpty
                          ? Text(
                            member.name.isNotEmpty ? member.name[0] : '?',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                          : null,
                ),
              ),
            );
          }),
          if (votedMembers.length > 3)
            Positioned(
              left: 3 * 12.0,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s4,
                  vertical: AppSpacing.s2,
                ),
                decoration: BoxDecoration(
                  color: isDark ? colors.borderDark : colors.border,
                  borderRadius: AppDecorations.borderSmall,
                ),
                child: Text(
                  '+${votedMembers.length - 3}',
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final linkedPlace = memo.placeFor(schedule.placeId);

    final displayMemo = parseScheduleMeta(schedule.description).memo;

    final voteInfo = memo.wishlistVotes(schedule.id);
    final yesVotes = voteInfo.yesCount;
    final noVotes = voteInfo.noCount;
    final myVote =
        voteInfo.votes
            .where((v) => v.userId == currentUserId)
            .firstOrNull
            ?.vote;

    final firstPhoto = memo.firstPhotoForSchedule(schedule.id);

    String? placeImageUrl;
    if (firstPhoto != null) {
      placeImageUrl =
          firstPhoto.thumbnailUrl.isNotEmpty
              ? firstPhoto.thumbnailUrl
              : firstPhoto.displayUrl;
    } else if (linkedPlace != null) {
      final placeMemo = linkedPlace.memo;
      String rawCover = '';
      if (placeMemo.startsWith('[coverImage:')) {
        final match = RegExp(
          r'^\[coverImage:\s*([^\]]+)\]',
        ).firstMatch(placeMemo);
        if (match != null) {
          rawCover = match.group(1) ?? '';
        }
      }

      if (rawCover.isNotEmpty) {
        if (rawCover.startsWith('/')) {
          final pathOnly = rawCover.replaceFirst('/api/places/photo?name=', '');
          placeImageUrl = Config.googlePlacesPhotoUrlFromEncodedName(pathOnly);
        } else {
          placeImageUrl = toPublicStorageUrl(rawCover);
        }
      } else {
        placeImageUrl = Config.googlePlacesPhotoUrl(linkedPlace.name);
      }
    }

    final currentMember = memo.memberOrViewer(currentUserId);
    final canDelete = memo.canDeleteTimelineItem(
      isViewer: isViewer,
      currentUserId: currentUserId,
      createdBy: schedule.createdBy,
    );

    return RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        child: Card(
          elevation: 0,
          color: colors.surface,
          margin: EdgeInsets.only(bottom: AppSpacing.s10),
          shape: RoundedRectangleBorder(
            borderRadius: AppDecorations.borderLarge,
            side: BorderSide(color: colors.border),
          ),
          child: Padding(
            padding: AppSpacing.all12,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. 좌측 썸네일 이미지 영역
                ClipRRect(
                  borderRadius: AppDecorations.borderMedium,
                  child: Container(
                    width: 70,
                    height: 70,
                    color: colors.background,
                    child:
                        placeImageUrl != null
                            ? AppNetworkImage(
                              imageUrl: placeImageUrl,
                              width: 70,
                              height: 70,
                              fit: BoxFit.cover,
                              placeholder: Container(color: colors.background),
                              errorWidget: _buildPlaceIconPlaceholder(
                                linkedPlace?.category,
                                colors,
                              ),
                            )
                            : _buildPlaceIconPlaceholder(
                              linkedPlace?.category,
                              colors,
                            ),
                  ),
                ),
                Gaps.w12,

                // 2. 우측 텍스트 및 상세 영역
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (linkedPlace != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colors.catBackground,
                                borderRadius: AppDecorations.borderSmall,
                              ),
                              child: Text(
                                PlaceCategory.values
                                    .firstWhere(
                                      (c) => c.name == linkedPlace.category,
                                      orElse: () => PlaceCategory.etc,
                                    )
                                    .label,
                                style: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          Gaps.w8,
                          Text(
                            '추가: ${memo.memberName(schedule.createdBy)}',
                            style: AppTextStyles.caption.copyWith(
                              color: colors.textLight,
                            ),
                          ),
                        ],
                      ),
                      Gaps.h6,
                      Text(
                        schedule.title,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                      ),
                      if (displayMemo.isNotEmpty) ...[
                        Gaps.h4,
                        Text(
                          displayMemo,
                          style: AppTextStyles.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                Gaps.w12,

                // 3. 투표 영역 및 삭제
                Column(
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _WishlistVoteChip(
                          count: yesVotes,
                          icon: Icons.thumb_up_alt_rounded,
                          isSelected: myVote == true,
                          selectedColor: AppColors.primary,
                          onTap:
                              currentMember.role == 'viewer'
                                  ? null
                                  : () => onVote(schedule.id, true),
                        ),
                        Gaps.w6,
                        _WishlistVoteChip(
                          count: noVotes,
                          icon: Icons.thumb_down_alt_rounded,
                          isSelected: myVote == false,
                          selectedColor: AppColors.danger,
                          onTap:
                              currentMember.role == 'viewer'
                                  ? null
                                  : () => onVote(schedule.id, false),
                        ),
                      ],
                    ),
                    Gaps.h4,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildVotersAvatars(
                          voteInfo.votedMembers,
                          colors,
                          isDark,
                        ),
                        Gaps.w4,
                        Text(
                          '참여 ${voteInfo.votes.length}명',
                          style: AppTextStyles.caption.copyWith(
                            color: colors.textLight,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (canDelete) ...[
                      Gaps.h8,
                      GestureDetector(
                        onTap: () => onDelete(schedule.id),
                        child: Icon(
                          Icons.delete_outline,
                          color: colors.textLight,
                          size: 18,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WishlistVoteChip extends StatelessWidget {
  final int count;
  final IconData icon;
  final bool isSelected;
  final Color selectedColor;
  final VoidCallback? onTap;

  _WishlistVoteChip({
    required this.count,
    required this.icon,
    required this.isSelected,
    required this.selectedColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final foreground = isSelected ? selectedColor : colors.textSecondary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s8,
          vertical: AppSpacing.s6,
        ),
        decoration: BoxDecoration(
          color: isSelected ? selectedColor.withAlpha(22) : colors.background,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: isSelected ? selectedColor : colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
            Gaps.w4,
            Text(
              '$count',
              style: AppTextStyles.caption.copyWith(
                fontWeight: FontWeight.w800,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
