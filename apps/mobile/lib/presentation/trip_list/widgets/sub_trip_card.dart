import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';

class SubTripCard extends StatelessWidget {
  final Trip trip;
  final DateTime todayMidnight;
  final bool isPast;

  const SubTripCard({
    super.key,
    required this.trip,
    required this.todayMidnight,
    required this.isPast,
  });

  Widget _buildThumbnailImage(String? imageUrl) {
    return Container(
      width: 60,
      height: 60,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.primary, AppColors.primary.withValues(alpha: 0.7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child:
          imageUrl != null && imageUrl.isNotEmpty
              ? Image.network(
                imageUrl,
                width: 60,
                height: 60,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) {
                  return const Center(
                    child: Icon(
                      Icons.flight_takeoff,
                      size: 20,
                      color: Colors.white,
                    ),
                  );
                },
              )
              : const Center(
                child: Icon(
                  Icons.flight_takeoff,
                  size: 20,
                  color: Colors.white,
                ),
              ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String? imageUrl;
    try {
      if (trip.description.startsWith('{')) {
        final parsed = jsonDecode(trip.description);
        if (parsed is Map && parsed.containsKey('coverImageUrl')) {
          imageUrl = toPublicStorageUrl(parsed['coverImageUrl'] as String?);
        }
      }
    } catch (_) {}

    final start = DateTime.tryParse(trip.startDate) ?? todayMidnight;

    String dDayText = '';
    final diff = start.difference(todayMidnight).inDays;
    if (diff == 0) {
      dDayText = 'D-Day';
    } else {
      dDayText = 'D-$diff';
    }

    final formattedStart = trip.startDate.replaceAll('-', '.');
    final formattedEnd = trip.endDate.replaceAll('-', '.');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return AppCard(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s24,
        vertical: AppSpacing.s6,
      ),
      padding: AppSpacing.all14,
      onTap: () => context.go('/trips/${trip.id}'),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: AppDecorations.borderMedium,
            child:
                isPast
                    ? ColorFiltered(
                      colorFilter: const ColorFilter.mode(
                        Colors.grey,
                        BlendMode.saturation,
                      ),
                      child: _buildThumbnailImage(imageUrl),
                    )
                    : _buildThumbnailImage(imageUrl),
          ),
          Gaps.w14,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trip.title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.bold,
                    color: isPast ? colors.textSecondary : colors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Gaps.h4,
                Text(
                  '$formattedStart — $formattedEnd',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Gaps.w8,
          if (isDark) const SizedBox.shrink(),
          if (isPast)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '완료됨',
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.textLight,
                  ),
                ),
                Gaps.w2,
                Icon(Icons.check, size: 14, color: colors.textLight),
              ],
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s10,
                vertical: AppSpacing.s6,
              ),
              decoration: BoxDecoration(
                color: colors.catBackground,
                borderRadius: AppDecorations.borderSmall,
              ),
              child: Text(
                dDayText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color:
                      isDark ? colors.textSecondary : const Color(0xFF4B5563),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
