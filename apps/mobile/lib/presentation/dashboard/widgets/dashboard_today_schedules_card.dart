import 'package:flutter/material.dart';
import '../../../../core/config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';
import '../../../../data/models/trip_models.dart';

class DashboardTodaySchedulesCard extends StatelessWidget {
  final TripWorkspace workspace;

  const DashboardTodaySchedulesCard({super.key, required this.workspace});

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
        return '식당';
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
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFE5E7EB),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 16,
                    color: AppColors.of(context).textPrimary,
                  ),
                  SizedBox(width: 6),
                  Text(
                    '오늘의 일정 리스트',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.of(context).textPrimary,
                    ),
                  ),
                ],
              ),
              GestureDetector(
                onTap: () {
                  DefaultTabController.of(context).animateTo(1);
                },
                child: Row(
                  children: [
                    Text(
                      '전체보기',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.of(context).primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 14,
                      color: AppColors.of(context).primary,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (todaySchedules.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(16),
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
                  const SizedBox(height: 8),
                  Text(
                    isBeforeTrip ? '여행 시작 전입니다.' : '오늘 등록된 일정이 없습니다.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppColors.of(context).textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isBeforeTrip
                        ? '설레는 첫 일정을 기대해 주세요!'
                        : '일정 탭에서 새로운 경로를 추가해 보세요!',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.of(context).textSecondary,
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
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        isDark
                            ? const Color(0xFF1E1E24)
                            : const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(16),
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
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 60,
                          height: 60,
                          color:
                              isDark ? const Color(0xFF161619) : Colors.white,
                          child:
                              placeImageUrl != null
                                  ? Image.network(
                                    placeImageUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) {
                                      return _buildPlaceIconPlaceholder(
                                        context,
                                        place?.category,
                                      );
                                    },
                                  )
                                  : _buildPlaceIconPlaceholder(
                                    context,
                                    place?.category,
                                  ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'DAY $dayNum • $timeStr',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${item.title}$categorySuffix',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).textPrimary,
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
