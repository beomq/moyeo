import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_trip_map_locations.dart';
import 'package:moyeo/presentation/profile/widgets/profile_travel_map_canvas.dart';

class ProfileTravelMapScreen extends ConsumerWidget {
  const ProfileTravelMapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(myPageStatsProvider);
    return ProfileTravelMapView(
      regions: stats.tripMapRegions,
      isLoading: stats.isLoading,
      onOpenTrip: (tripId) => context.push('/trips/$tripId'),
    );
  }
}

class ProfileTravelMapView extends StatelessWidget {
  final List<TripMapRegion> regions;
  final ValueChanged<String> onOpenTrip;
  final bool isLoading;
  final TileProvider? tileProvider;

  const ProfileTravelMapView({
    super.key,
    required this.regions,
    required this.onOpenTrip,
    this.isLoading = false,
    this.tileProvider,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(title: const Text('여행 지도')),
        body:
            isLoading && regions.isEmpty
                ? const Center(
                  child: LoadingIndicator(message: '여행 지도를 준비하는 중...'),
                )
                : regions.isEmpty
                ? AppEmptyState(
                  icon: Icons.map_outlined,
                  title: '아직 지도에 표시할 도시가 없어요',
                  subtitle: '여행을 만들 때 도시를 선택하면 여기에 기록돼요.',
                )
                : Stack(
                  children: [
                    Positioned.fill(
                      child: ProfileTravelMapCanvas(
                        regions: regions,
                        interactive: true,
                        onMarkerTap:
                            (region) => _showCityTrips(context, region),
                        tileProvider: tileProvider,
                      ),
                    ),
                    Positioned(
                      left: AppSpacing.s16,
                      top: AppSpacing.s12,
                      child: _MapSummary(regions: regions),
                    ),
                    Positioned(
                      left: AppSpacing.s12,
                      bottom: AppSpacing.s12,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surface.withValues(alpha: 0.94),
                          borderRadius: AppDecorations.borderSmall,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s8,
                            vertical: AppSpacing.s4,
                          ),
                          child: Text(
                            '© OpenStreetMap contributors',
                            style: AppTextStyles.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
      ),
    );
  }

  void _showCityTrips(BuildContext context, TripMapRegion region) {
    final colors = AppColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder:
          (sheetContext) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
              ),
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.s12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.s20,
                        AppSpacing.s4,
                        AppSpacing.s20,
                        AppSpacing.s8,
                      ),
                      child: Text(
                        '${region.cityName} 여행 기록',
                        style: AppTextStyles.titleMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final trip in region.trips)
                            ListTile(
                              minTileHeight: 52,
                              leading: Icon(
                                Icons.luggage_rounded,
                                color: colors.primary,
                              ),
                              title: Text(trip.title),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.pop(sheetContext);
                                onOpenTrip(trip.tripId);
                              },
                            ),
                        ],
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

class _MapSummary extends StatelessWidget {
  final List<TripMapRegion> regions;

  const _MapSummary({required this.regions});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final tripCount = regions.fold<int>(
      0,
      (total, region) => total + region.visitCount,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.94),
        borderRadius: AppDecorations.borderMedium,
        border: Border.all(color: colors.border.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s12,
          vertical: AppSpacing.s10,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${regions.length}개 도시 · $tripCount번의 여행',
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '마커를 눌러 여행 기록 보기',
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
