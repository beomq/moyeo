import 'package:flutter/material.dart';
import '../../../../core/config.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';
import '../../../../data/models/trip_models.dart';
import '../../common_widgets/app_network_image.dart';

class DashboardTodaySchedulesCard extends StatelessWidget {
  final TripWorkspace workspace;
  final VoidCallback? onViewAllSchedules;

  const DashboardTodaySchedulesCard({
    super.key,
    required this.workspace,
    this.onViewAllSchedules,
  });

  Place? _placeFor(ScheduleItem item) {
    if (item.placeId == null) return null;
    for (final place in workspace.places) {
      if (place.id == item.placeId) return place;
    }
    return null;
  }

  String _categoryLabelKo(String category) {
    switch (category.toLowerCase()) {
      case 'airport':
        return '공항';
      case 'accommodation':
      case 'hotel':
        return '숙소';
      case 'restaurant':
      case 'food':
        return '음식점';
      case 'cafe':
        return '카페';
      case 'landmark':
      case 'sightseeing':
        return '관광지';
      case 'shopping':
        return '쇼핑';
      case 'transport':
        return '교통';
      default:
        return '기타';
    }
  }

  Widget _buildPlaceIconPlaceholder(BuildContext context, String? category) {
    IconData iconData = Icons.place_outlined;
    if (category != null) {
      switch (category.toLowerCase()) {
        case 'food':
        case 'restaurant':
          iconData = Icons.restaurant_outlined;
          break;
        case 'cafe':
          iconData = Icons.local_cafe_outlined;
          break;
        case 'sightseeing':
        case 'landmark':
          iconData = Icons.camera_alt_outlined;
          break;
        case 'hotel':
        case 'accommodation':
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
        color: AppColors.of(context).textSecondary.withValues(alpha: 0.5),
        size: 20,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final todayStr =
        "${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}";
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    final todaySchedules =
        workspace.schedules
            .where(
              (item) =>
                  item.status == 'confirmed' &&
                  item.startAt.startsWith(todayStr),
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final bool isBeforeTrip = todayStr.compareTo(workspace.trip.startDate) < 0;

    return Container(
      padding: AppSpacing.all20,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 16,
                      color: colors.textPrimary,
                    ),
                    Gaps.w6,
                    Expanded(
                      child: Text(
                        '오늘의 일정 리스트',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Gaps.w8,
              GestureDetector(
                onTap: onViewAllSchedules,
                child: Row(
                  children: [
                    Text(
                      '전체보기',
                      style: AppTextStyles.caption.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 14, color: colors.primary),
                  ],
                ),
              ),
            ],
          ),
          Gaps.h16,
          if (todaySchedules.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                borderRadius: AppDecorations.borderLarge,
                border: Border.all(
                  color:
                      isDark
                          ? const Color(0xFF2A2A38)
                          : const Color(0xFFF3F4F6),
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    isBeforeTrip
                        ? Icons.flight_takeoff
                        : Icons.calendar_today_outlined,
                    size: 32,
                    color: Colors.grey.shade400,
                  ),
                  Gaps.h8,
                  Text(
                    isBeforeTrip ? '여행 시작 전입니다.' : '오늘 등록된 일정이 없습니다.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.caption.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                  Gaps.h4,
                  Text(
                    isBeforeTrip
                        ? '설레는 첫 일정을 기대해 주세요!'
                        : '일정 탭에서 새로운 경로를 추가해 보세요!',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: todaySchedules.length > 5 ? 5 : todaySchedules.length,
              itemBuilder: (context, index) {
                final item = todaySchedules[index];
                String timeStr = "시간 미정";
                try {
                  if (item.startAt.length >= 16) {
                    final parsed = DateTime.parse(item.startAt);
                    timeStr =
                        "${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}";
                    if (timeStr == "00:00") timeStr = "시간 미정";
                  }
                } catch (_) {}

                final place = _placeFor(item);
                String? placeImageUrl;
                if (place != null) {
                  final memo = place.memo;
                  String rawCover = '';
                  if (memo.startsWith('[coverImage:')) {
                    final match = RegExp(
                      r'^\[coverImage:\s*([^\]]+)\]',
                    ).firstMatch(memo);
                    if (match != null && match.groupCount >= 1) {
                      rawCover = match.group(1) ?? '';
                    }
                  }

                  if (rawCover.isNotEmpty) {
                    if (rawCover.startsWith('/')) {
                      final pathOnly = rawCover.replaceFirst(
                        '/api/places/photo?name=',
                        '',
                      );
                      placeImageUrl =
                          Config.googlePlacesPhotoUrlFromEncodedName(pathOnly);
                    } else {
                      placeImageUrl = toPublicStorageUrl(rawCover);
                    }
                  } else {
                    placeImageUrl = Config.googlePlacesPhotoUrl(place.name);
                  }
                }

                int dayNum = 1;
                try {
                  final start = DateTime.parse(workspace.trip.startDate);
                  final current = DateTime.parse(item.startAt.substring(0, 10));
                  dayNum = current.difference(start).inDays + 1;
                } catch (_) {}

                final categorySuffix =
                    place != null
                        ? ' (${_categoryLabelKo(place.category)})'
                        : '';

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: AppSpacing.all12,
                  decoration: BoxDecoration(
                    color:
                        isDark
                            ? const Color(0xFF1E1E24)
                            : const Color(0xFFF9FAFB),
                    borderRadius: AppDecorations.borderLarge,
                    border: Border.all(
                      color:
                          isDark
                              ? const Color(0xFF2A2A38)
                              : const Color(0xFFF3F4F6),
                    ),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: AppDecorations.borderMedium,
                        child: Container(
                          width: 60,
                          height: 60,
                          color: colors.surface,
                          child:
                              placeImageUrl != null
                                  ? AppNetworkImage(
                                    imageUrl: placeImageUrl,
                                    width: 60,
                                    height: 60,
                                    fit: BoxFit.cover,
                                    errorWidget: _buildPlaceIconPlaceholder(
                                      context,
                                      place?.category,
                                    ),
                                  )
                                  : _buildPlaceIconPlaceholder(
                                    context,
                                    place?.category,
                                  ),
                        ),
                      ),
                      Gaps.w14,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'DAY $dayNum • $timeStr',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colors.primary,
                              ),
                            ),
                            Gaps.h4,
                            Text(
                              '${item.title}$categorySuffix',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodySmall.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
