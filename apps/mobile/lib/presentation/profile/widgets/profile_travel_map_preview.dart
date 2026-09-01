import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_trip_map_locations.dart';
import 'package:moyeo/presentation/profile/widgets/profile_travel_map_canvas.dart';

class ProfileTravelMapPreview extends StatelessWidget {
  final List<TripMapRegion> regions;
  final VoidCallback onTap;
  final bool isLoading;
  final TileProvider? tileProvider;

  const ProfileTravelMapPreview({
    super.key,
    required this.regions,
    required this.onTap,
    this.isLoading = false,
    this.tileProvider,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final regionCount = regions.length;
    final status =
        isLoading && regions.isEmpty
            ? '여행 지도를 준비하는 중'
            : regionCount == 0
            ? '기록된 도시가 아직 없어요'
            : '$regionCount개 도시 기록';

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Semantics(
        key: const ValueKey('profile-travel-map-preview'),
        button: true,
        label: '여행 지도 상세 보기, $status',
        child: Material(
          color: colors.surface,
          borderRadius: AppDecorations.borderXLarge,
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 190,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ProfileTravelMapCanvas(
                  regions: regions,
                  interactive: false,
                  tileProvider: tileProvider,
                ),
                Positioned(
                  left: AppSpacing.s12,
                  top: AppSpacing.s12,
                  child: _PreviewLabel(status: status),
                ),
                Positioned(
                  left: AppSpacing.s12,
                  right: AppSpacing.s12,
                  bottom: AppSpacing.s8,
                  child: const _PreviewFooter(),
                ),
                Positioned.fill(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: onTap,
                      borderRadius: AppDecorations.borderXLarge,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewFooter extends StatelessWidget {
  const _PreviewFooter();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final stackVertically = MediaQuery.textScalerOf(context).scale(1) > 1.15;
    final attribution = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.94),
        borderRadius: AppDecorations.borderSmall,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s6,
          vertical: AppSpacing.s4,
        ),
        child: Text(
          '© OpenStreetMap contributors',
          style: AppTextStyles.caption.copyWith(color: colors.textSecondary),
        ),
      ),
    );
    final action = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.94),
        borderRadius: AppDecorations.borderMedium,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s10,
          vertical: AppSpacing.s8,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('자세히 보기', style: AppTextStyles.caption),
            Gaps.w4,
            Icon(Icons.arrow_forward_rounded, size: 16, color: colors.primary),
          ],
        ),
      ),
    );

    if (stackVertically) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(alignment: Alignment.centerLeft, child: attribution),
          Gaps.h4,
          Align(alignment: Alignment.centerRight, child: action),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [Flexible(child: attribution), Gaps.w8, action],
    );
  }
}

class _PreviewLabel extends StatelessWidget {
  final String status;

  const _PreviewLabel({required this.status});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.94),
        borderRadius: AppDecorations.borderMedium,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s10,
          vertical: AppSpacing.s8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '나의 여행 지도',
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              status,
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
