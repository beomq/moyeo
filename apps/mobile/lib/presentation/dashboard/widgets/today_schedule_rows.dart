import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/place_photo_image.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/today_schedule_projection.dart';
import 'package:moyeo/presentation/dashboard/widgets/whole_word_text.dart';

/// 오늘 일정의 자세한 줄: 사진, 며칠째와 시각, 이름과 장소 종류, 시간대.
class TodayScheduleRows extends StatelessWidget {
  const TodayScheduleRows({
    super.key,
    required this.workspace,
    required this.entries,
    required this.dayLabel,
  });

  final TripWorkspace workspace;
  final Iterable<TodayScheduleEntry> entries;
  final String Function(int day) dayLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.colors;
    return Column(
      children: [
        for (final entry in entries)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: AppSpacing.all12,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
              borderRadius: AppDecorations.borderLarge,
              border: Border.all(
                color:
                    isDark ? const Color(0xFF2A2A38) : const Color(0xFFF3F4F6),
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
                    child: TodaySchedulePhoto(
                      workspace: workspace,
                      schedule: entry.schedule,
                    ),
                  ),
                ),
                Gaps.w14,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (entry.dayNumber case final day?) dayLabel(day),
                          entry.timeLabel,
                        ].join(' • '),
                        style: AppTextStyles.caption.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.primary,
                        ),
                      ),
                      Gaps.h4,
                      WholeWordText(
                        _titleWithCategory(entry.schedule),
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                      ),
                      if (entry.schedule.timezone case final timezone?) ...[
                        Gaps.h4,
                        Text(
                          timezone,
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
      ],
    );
  }

  String _titleWithCategory(ScheduleItem schedule) {
    final place = placeFor(workspace, schedule);
    return place == null
        ? schedule.title
        : '${schedule.title} (${_categoryLabelKo(place.category)})';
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
}

/// 일정에 이어진 장소의 사진. 없으면 장소 종류의 아이콘이다.
class TodaySchedulePhoto extends StatelessWidget {
  const TodaySchedulePhoto({
    super.key,
    required this.workspace,
    required this.schedule,
  });

  final TripWorkspace workspace;
  final ScheduleItem schedule;

  static final _coverImage = RegExp(r'^\[coverImage:\s*([^\]]+)\]');

  @override
  Widget build(BuildContext context) {
    final place = placeFor(workspace, schedule);
    final icon = Center(
      child: Icon(
        _iconFor(place?.category),
        color: context.colors.textSecondary.withValues(alpha: 0.5),
        size: 20,
      ),
    );
    final cover = _coverImage.firstMatch(place?.memo ?? '')?.group(1);
    if (cover == null) return icon;
    return PlacePhotoImage(
      coverImage: cover,
      width: 60,
      height: 60,
      fit: BoxFit.cover,
      fallback: icon,
    );
  }

  static IconData _iconFor(String? category) => switch (category
      ?.toLowerCase()) {
    'food' || 'restaurant' => Icons.restaurant_outlined,
    'cafe' => Icons.local_cafe_outlined,
    'sightseeing' || 'landmark' => Icons.camera_alt_outlined,
    'hotel' || 'accommodation' => Icons.hotel_outlined,
    'transport' => Icons.directions_bus_filled_outlined,
    _ => Icons.place_outlined,
  };
}

/// 일정에 이어진 장소. 없을 수 있다.
Place? placeFor(TripWorkspace workspace, ScheduleItem schedule) {
  if (schedule.placeId == null) return null;
  for (final place in workspace.places) {
    if (place.id == schedule.placeId) return place;
  }
  return null;
}
