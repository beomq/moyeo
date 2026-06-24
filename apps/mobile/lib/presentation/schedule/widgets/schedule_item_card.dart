// ignore_for_file: prefer_const_constructors_in_immutables
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/util/storage_url.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';

class ScheduleTimelineItemCard extends StatelessWidget {
  final TripWorkspace workspace;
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
    required this.workspace,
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

  Place? _placeFor(ScheduleItem item) {
    if (item.placeId == null) return null;
    for (final place in workspace.places) {
      if (place.id == item.placeId) return place;
    }
    return null;
  }

  String _expenseSummary(ScheduleItem item) {
    final expenses =
        workspace.expenses
            .where(
              (expense) => expense.scheduleId == item.id && !expense.isDeposit,
            )
            .toList();
    if (expenses.isEmpty) {
      return workspace.trip.baseCurrency == 'JPY'
          ? '0엔'
          : workspace.trip.baseCurrency == 'USD'
          ? r'$0'
          : '0원';
    }

    final totals = <String, double>{};
    for (final expense in expenses) {
      totals[expense.currency] =
          (totals[expense.currency] ?? 0) + expense.totalAmount;
    }

    return totals.entries
        .map(
          (entry) =>
              '${currencySymbol(entry.key)} ${entry.value.toStringAsFixed(0)}',
        )
        .join(' + ');
  }

  double _calculateDistance(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const p = 0.017453292519943295; // math.PI / 180
    final a =
        0.5 -
        math.cos((lat2 - lat1) * p) / 2 +
        math.cos(lat1 * p) *
            math.cos(lat2 * p) *
            (1 - math.cos((lng2 - lng1) * p)) /
            2;
    return 12742 * math.asin(math.sqrt(a)); // km 반환
  }

  String? _getTravelText(Place? p1, Place? p2) {
    if (p1 == null || p2 == null) return null;
    if (p1.lat == 0 && p1.lng == 0) return null;
    if (p2.lat == 0 && p2.lng == 0) return null;

    final dist = _calculateDistance(p1.lat, p1.lng, p2.lat, p2.lng);
    if (dist < 0.05) return null; // 50m 미만은 표시하지 않음

    // 평균 시속 45km/h 가정: 분 = 거리 * 1.33
    int minutes = (dist * 1.33).round();
    if (minutes < 1) minutes = 1;

    return '차로 $minutes분 이동 (${dist.toStringAsFixed(1)}km)';
  }

  bool get _canDelete {
    if (isViewer) return false;
    final myMember = workspace.members.firstWhere(
      (m) => m.id == currentUserId,
      orElse:
          () => const TripMember(
            id: '',
            name: '',
            role: 'viewer',
            status: 'accepted',
          ),
    );
    final isOwner = myMember.role == 'owner';
    final isEditor = myMember.role == 'editor';
    return isOwner || (isEditor && item.createdBy == currentUserId);
  }

  Widget _buildTravelTimeRow(String travelText) {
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
        Row(
          children: [
            const Icon(
              Icons.directions_car_outlined,
              size: 14,
              color: AppColors.textSecondary,
            ),
            Gaps.w6,
            Text(
              travelText,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPlaceIconPlaceholder(String? category) {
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
        color: AppColors.textSecondary.withValues(alpha: 0.5),
        size: 24,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final time = scheduleTimeLabel(item);
    final meta = parseScheduleMeta(item.description);
    final place = _placeFor(item);
    final category = place == null ? '' : placeCategoryLabel(place.category);
    final expense = _expenseSummary(item);

    // 업로드된 사진 중 이 일정에 연결된 첫 번째 사진 사용
    final schedulePhotos =
        workspace.photos.where((p) => p.scheduleId == item.id).toList();
    final firstPhoto = schedulePhotos.isNotEmpty ? schedulePhotos.first : null;

    // 커버 이미지 파싱 및 구글 플레이스 사진 프록시 URL fallback 적용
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
    final place1 = place;
    final place2 = nextItem != null ? _placeFor(nextItem) : null;
    final travelText = _getTravelText(place1, place2);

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
                              workspace.trip.id,
                              item.id,
                            ),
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
                                        placeholder: Container(
                                          color: colors.background,
                                        ),
                                        errorWidget: _buildPlaceIconPlaceholder(
                                          place?.category,
                                        ),
                                      )
                                      : _buildPlaceIconPlaceholder(
                                        place?.category,
                                      ),
                            ),
                          ),
                          Gaps.w14,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        time,
                                        style: AppTextStyles.bodySmall.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color:
                                              time == '시간 미정'
                                                  ? colors.textLight
                                                  : AppColors.primary,
                                        ),
                                      ),
                                    ),
                                    if (category.isNotEmpty)
                                      Container(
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
                                          style: AppTextStyles.caption.copyWith(
                                            color:
                                                isDark
                                                    ? colors.textSecondary
                                                    : AppColors.textSecondary,
                                            fontWeight: FontWeight.w600,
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
                                    if (!compact && _canDelete)
                                      IconButton(
                                        constraints: const BoxConstraints(
                                          minWidth: 36,
                                          minHeight: 36,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: onDelete,
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          color: AppColors.danger,
                                          size: 18,
                                        ),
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
                                if (!compact &&
                                    expense.isNotEmpty &&
                                    expense != '0원' &&
                                    expense != '0엔' &&
                                    expense != r'$0') ...[
                                  Gaps.h6,
                                  Text(
                                    expense,
                                    style: AppTextStyles.caption.copyWith(
                                      fontWeight: FontWeight.w800,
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
            _buildTravelTimeRow(travelText),
            Gaps.h12,
          ],
        ],
      ),
    );
  }
}

class ScheduleWishlistItemCard extends StatelessWidget {
  final TripWorkspace workspace;
  final ScheduleItem item;
  final int index;
  final String? currentUserId;
  final Future<void> Function(String scheduleId, bool vote) onVote;

  ScheduleWishlistItemCard({
    super.key,
    required this.workspace,
    required this.item,
    required this.index,
    required this.currentUserId,
    required this.onVote,
  });

  Place? _placeFor(ScheduleItem item) {
    if (item.placeId == null) return null;
    for (final place in workspace.places) {
      if (place.id == item.placeId) return place;
    }
    return null;
  }

  Widget _buildPlaceIconPlaceholder(String? category) {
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
        color: AppColors.textSecondary.withValues(alpha: 0.5),
        size: 24,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = parseScheduleMeta(item.description);
    final place = _placeFor(item);
    final category = place == null ? '' : placeCategoryLabel(place.category);

    final schedulePhotos =
        workspace.photos.where((p) => p.scheduleId == item.id).toList();
    final firstPhoto = schedulePhotos.isNotEmpty ? schedulePhotos.first : null;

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

    final scheduleVotes =
        workspace.scheduleVotes.where((v) => v.scheduleId == item.id).toList();
    final yesVotes = scheduleVotes.where((v) => v.vote).length;
    final noVotes = scheduleVotes.where((v) => !v.vote).length;

    bool? myVote;
    for (final v in scheduleVotes) {
      if (v.userId == currentUserId) {
        myVote = v.vote;
        break;
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    return RepaintBoundary(
      child: InkWell(
        borderRadius: AppDecorations.borderLarge,
        onTap: () => context.pushScheduleDetail(workspace.trip.id, item.id),
        child: Container(
          margin: EdgeInsets.only(bottom: AppSpacing.s12),
          padding: AppSpacing.all16,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppDecorations.borderLarge,
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: AppDecorations.borderMedium,
                child: Container(
                  width: 80,
                  height: 80,
                  color: AppColors.background,
                  child:
                      placeImageUrl != null
                          ? AppNetworkImage(
                            imageUrl: placeImageUrl,
                            width: 80,
                            height: 80,
                            fit: BoxFit.cover,
                            placeholder: Container(color: AppColors.background),
                            errorWidget: _buildPlaceIconPlaceholder(
                              place?.category,
                            ),
                          )
                          : _buildPlaceIconPlaceholder(place?.category),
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
                                color:
                                    isDark
                                        ? AppColors.textSecondary
                                        : AppColors.textSecondary,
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
                          color: AppColors.textSecondary,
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
                          color: AppColors.textSecondary,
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
