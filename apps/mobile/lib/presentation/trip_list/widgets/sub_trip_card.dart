import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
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
      child: imageUrl != null && imageUrl.isNotEmpty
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
      margin: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 6.0),
      padding: const EdgeInsets.all(14.0),
      onTap: () => context.go('/trips/${trip.id}'),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: isPast
                ? ColorFiltered(
                    colorFilter: const ColorFilter.mode(
                      Colors.grey,
                      BlendMode.saturation,
                    ),
                    child: _buildThumbnailImage(imageUrl),
                  )
                : _buildThumbnailImage(imageUrl),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trip.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isPast ? colors.textSecondary : colors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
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
          const SizedBox(width: 8),
          if (isDark) const SizedBox.shrink(),
          if (isPast)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '완료됨',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFF6B6B80) : const Color(0xFF9CA3AF),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.check,
                  size: 14,
                  color: isDark ? const Color(0xFF6B6B80) : const Color(0xFF9CA3AF),
                ),
              ],
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                dDayText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isDark ? colors.textSecondary : const Color(0xFF4B5563),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
