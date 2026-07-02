// ignore_for_file: prefer_const_constructors_in_immutables
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/util/storage_url.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

class ScheduleTimelineItemCard extends StatelessWidget {
  final WorkspaceMemo memo;
  final ScheduleItem item;
  final int index;
  final int total;
  final String day;
  final bool compact;
  final bool isViewer;
  final List<ScheduleItem> allDaySchedules;
  final String? currentUserId;
  final VoidCallback onDelete;

  ScheduleTimelineItemCard({
    super.key,
    required this.memo,
    required this.item,
    required this.index,
    required this.total,
    required this.day,
    required this.compact,
    required this.isViewer,
    required this.allDaySchedules,
    this.currentUserId,
    required this.onDelete,
  });

  String _formatExpenseTotals(Map<String, double> totals, String baseCurrency) {
    if (totals.isEmpty) {
      return switch (baseCurrency) {
        'JPY' => '0엔',
        'USD' => r'$0',
        _ => '0원',
      };
    }
    return totals.entries
        .map(
          (entry) =>
              '${currencySymbol(entry.key)} ${entry.value.toStringAsFixed(0)}',
        )
        .join(' + ');
  }

  String? _formatTravelText(double? distanceKm) {
    if (distanceKm == null) return null;
    var minutes = (distanceKm * 1.33).round();
    if (minutes < 1) minutes = 1;
    return '차로 $minutes분 이동 (${distanceKm.toStringAsFixed(1)}km)';
  }

  Widget _buildTravelTimeRow(String travelText, AppColorsExtension colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(
          width: 36,
          child: Center(
            child: SizedBox(
              width: 2,
              height: 40,
              child: DecoratedBox(
                decoration: BoxDecoration(color: AppColors.border),
              ),
            ),
          ),
        ),
        Gaps.w10,
        Expanded(
          child: Row(
            children: [
              Icon(
                Icons.directions_car_outlined,
                size: 14,
                color: colors.textSecondary,
              ),
              Gaps.w6,
              Expanded(
                child: Text(
                  travelText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPlaceIconPlaceholder(
    String? category,
    AppColorsExtension colors,
  ) {
    IconData iconData = Icons.place_outlined;
    if (category != null) {
      switch (category) {
        case 'food':
          iconData = Icons.restaurant_outlined;
          break;
        case 'cafe':
          iconData = Icons.local_cafe_outlined;
          break;
        case 'sightseeing':
          iconData = Icons.camera_alt_outlined;
          break;
        case 'hotel':
          iconData = Icons.hotel_outlined;
          break;
        case 'transport':
          iconData = Icons.directions_bus_filled_outlined;
          break;
        default:
          iconData = Icons.place_outlined;
      }
    }
    return Center(
      child: Icon(
        iconData,
        color: colors.textSecondary.withValues(alpha: 0.5),
        size: 24,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final time = scheduleTimeLabel(item);
    final meta = parseScheduleMeta(item.description);
    final place = memo.placeFor(item.placeId);
    final category =
        place == null
            ? placeCategoryLabel(meta.category)
            : placeCategoryLabel(place.category);
    final expenseTotals = memo.expenseTotals(item.id);
    final expenseText = _formatExpenseTotals(
      expenseTotals,
      memo.workspace.trip.baseCurrency,
    );

    // 업로드된 사진 중 이 일정에 연결된 첫 번째 사진 사용
    final firstPhoto = memo.firstPhotoForSchedule(item.id);

    // 커버 이미지 파싱 및 구글 플레스 사진 프록시 URL fallback 적용
    String? placeImageUrl;
    if (firstPhoto != null) {
      placeImageUrl =
          firstPhoto.thumbnailUrl.isNotEmpty
              ? firstPhoto.thumbnailUrl
              : firstPhoto.displayUrl;
    } else {
      String rawCover = '';

      final scheduleDesc = item.description;
      if (scheduleDesc.startsWith('{') && scheduleDesc.endsWith('}')) {
        try {
          final parsed = jsonDecode(scheduleDesc);
          final memoStr = parsed['memo'] as String? ?? '';
          final match = RegExp(
            r'^\[coverImage:\s*([^\]]+)\]',
          ).firstMatch(memoStr);
          if (match != null) {
            rawCover = match.group(1) ?? '';
          }
        } catch (_) {}
      } else {
        final match = RegExp(
          r'^\[coverImage:\s*([^\]]+)\]',
        ).firstMatch(scheduleDesc);
        if (match != null) {
          rawCover = match.group(1) ?? '';
        }
      }

      if (rawCover.isEmpty && place != null) {
        final memo = place.memo;
        if (memo.startsWith('[coverImage:')) {
          final match = RegExp(r'^\[coverImage:\s*([^\]]+)\]').firstMatch(memo);
          if (match != null) {
            rawCover = match.group(1) ?? '';
          }
        }
      }

      if (rawCover.isNotEmpty) {
        if (rawCover.startsWith('http') || rawCover.startsWith('file://')) {
          placeImageUrl = rawCover;
        } else if (rawCover.startsWith('/')) {
          final pathOnly = rawCover.replaceFirst('/api/places/photo?name=', '');
          placeImageUrl =
              'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=$pathOnly';
        } else {
          placeImageUrl = toPublicStorageUrl(rawCover);
        }
      } else if (place != null) {
        placeImageUrl =
            'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=${Uri.encodeComponent(place.name)}';
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final nextItem = (index < total - 1) ? allDaySchedules[index + 1] : null;
    final p1 = memo.placeFor(item.placeId);
    final p2 = nextItem == null ? null : memo.placeFor(nextItem.placeId);
    final travelText = _formatTravelText(memo.travelDistanceKm(p1, p2));
    final isNarrow = MediaQuery.sizeOf(context).width < 360;
    final thumbnailExtent = isNarrow ? 64.0 : 80.0;

    return RepaintBoundary(
      child: Column(
        key: ValueKey(item.id),
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 36,
                  child: Column(
                    children: [
                      Container(
                        width: 2,
                        height: 16,
                        color:
                            index == 0 ? Colors.transparent : (colors.border),
                      ),
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.primary, width: 2),
                          color: colors.surface,
                        ),
                      ),
                      Expanded(
                        child: Container(
                          width: 2,
                          color:
                              index == total - 1 && travelText == null
                                  ? Colors.transparent
                                  : colors.border,
                        ),
                      ),
                    ],
                  ),
                ),
                Gaps.w10,
                Expanded(
                  child: InkWell(
                    borderRadius: AppDecorations.borderLarge,
                    onTap:
                        compact
                            ? null
                            : () => context.pushScheduleDetail(
                              memo.workspace.trip.id,
                              item.id,
                            ),
                    child: Container(
                      margin: EdgeInsets.only(bottom: AppSpacing.s12),
                      padding: isNarrow ? AppSpacing.all12 : AppSpacing.all16,
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: AppDecorations.borderLarge,
                        border: Border.all(color: colors.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: AppDecorations.borderMedium,
                            child: Container(
                              width: thumbnailExtent,
                              height: thumbnailExtent,
                              color: colors.background,
                              child:
                                  placeImageUrl != null
                                      ? AppNetworkImage(
                                        imageUrl: placeImageUrl,
                                        width: thumbnailExtent,
                                        height: thumbnailExtent,
                                        fit: BoxFit.cover,
                                        placeholder: Container(
                                          color: colors.background,
                                        ),
                                        errorWidget: _buildPlaceIconPlaceholder(
                                          place?.category,
                                          colors,
                                        ),
                                      )
                                      : _buildPlaceIconPlaceholder(
                                        place?.category,
                                        colors,
                                      ),
                            ),
                          ),
                          SizedBox(width: isNarrow ? AppSpacing.s10 : 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: AppSpacing.s8,
                                  runSpacing: AppSpacing.s6,
                                  children: [
                                    if (time.isNotEmpty)
                                      Text(
                                        time,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.bodySmall.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: colors.primary,
                                        ),
                                      ),
                                    if (category.isNotEmpty)
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 128,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors.catBackground,
                                            borderRadius:
                                                AppDecorations.borderSmall,
                                          ),
                                          child: Text(
                                            category,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.caption
                                                .copyWith(
                                                  color:
                                                      isDark
                                                          ? colors.textSecondary
                                                          : AppColors
                                                              .textSecondary,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                Gaps.h6,
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.bodyMedium
                                            .copyWith(
                                              height: 1.3,
                                              fontWeight: FontWeight.bold,
                                            ),
                                      ),
                                    ),
                                    if (!compact &&
                                        memo.canDeleteTimelineItem(
                                          isViewer: isViewer,
                                          currentUserId: currentUserId,
                                          createdBy: item.createdBy,
                                        ))
                                      AppIconButton(
                                        icon: Icons.delete_outline_rounded,
                                        tooltip: '삭제',
                                        variant:
                                            AppIconButtonVariant.destructive,
                                        iconSize: 18,
                                        onPressed: onDelete,
                                      ),
                                  ],
                                ),
                                if (meta.memo.isNotEmpty) ...[
                                  Gaps.h4,
                                  Text(
                                    meta.memo,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.caption.copyWith(
                                      color: colors.textSecondary,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                                if (!compact && expenseTotals.isNotEmpty) ...[
                                  Gaps.h6,
                                  Text(
                                    expenseText,
                                    style: AppTextStyles.caption.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (travelText != null) ...[
            _buildTravelTimeRow(travelText, colors),
            Gaps.h12,
          ],
        ],
      ),
    );
  }
}

class ScheduleWishlistItemCard extends StatelessWidget {
  final WorkspaceMemo memo;
  final ScheduleItem item;
  final int index;
  final String? currentUserId;
  final Future<void> Function(String scheduleId, bool vote) onVote;

  ScheduleWishlistItemCard({
    super.key,
    required this.memo,
    required this.item,
    required this.index,
    required this.currentUserId,
    required this.onVote,
  });

  Widget _buildPlaceIconPlaceholder(
    String? category,
    AppColorsExtension colors,
  ) {
    IconData iconData = Icons.place_outlined;
    if (category != null) {
      switch (category) {
        case 'food':
          iconData = Icons.restaurant_outlined;
          break;
        case 'cafe':
          iconData = Icons.local_cafe_outlined;
          break;
        case 'sightseeing':
          iconData = Icons.camera_alt_outlined;
          break;
        case 'hotel':
          iconData = Icons.hotel_outlined;
          break;
        case 'transport':
          iconData = Icons.directions_bus_filled_outlined;
          break;
        default:
          iconData = Icons.place_outlined;
      }
    }
    return Center(
      child: Icon(
        iconData,
        color: colors.textSecondary.withValues(alpha: 0.5),
        size: 24,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = parseScheduleMeta(item.description);
    final place = memo.placeFor(item.placeId);
    final category =
        place == null
            ? placeCategoryLabel(meta.category)
            : placeCategoryLabel(place.category);

    final firstPhoto = memo.firstPhotoForSchedule(item.id);

    String? placeImageUrl;
    if (firstPhoto != null) {
      placeImageUrl =
          firstPhoto.thumbnailUrl.isNotEmpty
              ? firstPhoto.thumbnailUrl
              : firstPhoto.displayUrl;
    } else {
      String rawCover = '';
      final scheduleDesc = item.description;
      if (scheduleDesc.startsWith('{') && scheduleDesc.endsWith('}')) {
        try {
          final parsed = jsonDecode(scheduleDesc);
          final memoStr = parsed['memo'] as String? ?? '';
          final match = RegExp(
            r'^\[coverImage:\s*([^\]]+)\]',
          ).firstMatch(memoStr);
          if (match != null) {
            rawCover = match.group(1) ?? '';
          }
        } catch (_) {}
      } else {
        final match = RegExp(
          r'^\[coverImage:\s*([^\]]+)\]',
        ).firstMatch(scheduleDesc);
        if (match != null) {
          rawCover = match.group(1) ?? '';
        }
      }

      if (rawCover.isEmpty && place != null) {
        final memo = place.memo;
        if (memo.startsWith('[coverImage:')) {
          final match = RegExp(r'^\[coverImage:\s*([^\]]+)\]').firstMatch(memo);
          if (match != null) {
            rawCover = match.group(1) ?? '';
          }
        }
      }

      if (rawCover.isNotEmpty) {
        if (rawCover.startsWith('http') || rawCover.startsWith('file://')) {
          placeImageUrl = rawCover;
        } else if (rawCover.startsWith('/')) {
          final pathOnly = rawCover.replaceFirst('/api/places/photo?name=', '');
          placeImageUrl =
              'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=$pathOnly';
        } else {
          placeImageUrl = toPublicStorageUrl(rawCover);
        }
      } else if (place != null) {
        placeImageUrl =
            'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=${Uri.encodeComponent(place.name)}';
      }
    }

    final voteInfo = memo.wishlistVotes(item.id);
    final yesVotes = voteInfo.yesCount;
    final noVotes = voteInfo.noCount;

    bool? myVote;
    for (final v in voteInfo.votes) {
      if (v.userId == currentUserId) {
        myVote = v.vote;
        break;
      }
    }

    final colors = AppColors.of(context);
    return RepaintBoundary(
      child: InkWell(
        borderRadius: AppDecorations.borderLarge,
        onTap:
            () => context.pushScheduleDetail(memo.workspace.trip.id, item.id),
        child: Container(
          margin: EdgeInsets.only(bottom: AppSpacing.s12),
          padding: AppSpacing.all16,
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: AppDecorations.borderLarge,
            border: Border.all(color: colors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: AppDecorations.borderMedium,
                child: Container(
                  width: 80,
                  height: 80,
                  color: colors.background,
                  child:
                      placeImageUrl != null
                          ? AppNetworkImage(
                            imageUrl: placeImageUrl,
                            width: 80,
                            height: 80,
                            fit: BoxFit.cover,
                            placeholder: Container(color: colors.background),
                            errorWidget: _buildPlaceIconPlaceholder(
                              place?.category,
                              colors,
                            ),
                          )
                          : _buildPlaceIconPlaceholder(place?.category, colors),
                ),
              ),
              Gaps.w14,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (category.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colors.catBackground,
                              borderRadius: AppDecorations.borderSmall,
                            ),
                            child: Text(
                              category,
                              style: AppTextStyles.caption.copyWith(
                                color: colors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        const Spacer(),
                        Row(
                          children: [
                            _WishlistVoteChip(
                              count: yesVotes,
                              icon: Icons.thumb_up_alt_outlined,
                              isSelected: myVote == true,
                              selectedColor: AppColors.info,
                              onTap: () => onVote(item.id, true),
                            ),
                            Gaps.w6,
                            _WishlistVoteChip(
                              count: noVotes,
                              icon: Icons.thumb_down_alt_outlined,
                              isSelected: myVote == false,
                              selectedColor: AppColors.danger,
                              onTap: () => onVote(item.id, false),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Gaps.h6,
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (place != null) ...[
                      Gaps.h4,
                      Text(
                        place.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                    if (meta.memo.isNotEmpty) ...[
                      Gaps.h6,
                      Text(
                        meta.memo,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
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
  final VoidCallback onTap;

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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = isSelected ? selectedColor : colors.textSecondary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 32),
        padding: AppSpacing.chip,
        decoration: BoxDecoration(
          color:
              isSelected
                  ? selectedColor.withAlpha(22)
                  : (isDark ? colors.border : colors.background),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color:
                isSelected
                    ? selectedColor
                    : (isDark ? colors.borderDark : colors.border),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: foreground),
            Gaps.w4,
            Text(
              '$count',
              style: AppTextStyles.caption.copyWith(
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
