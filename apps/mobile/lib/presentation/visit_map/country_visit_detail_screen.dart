import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';

class CountryVisitDetailScreen extends ConsumerWidget {
  const CountryVisitDetailScreen({
    super.key,
    required this.countryIso2,
    this.onOpenJourney,
    this.onOpenHistory,
  });

  final String countryIso2;
  final ValueChanged<String>? onOpenJourney;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(visitMapControllerProvider);
    final iso2 = countryIso2.toUpperCase();
    final colors = AppColors.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(title: Text(state.countryName(iso2))),
        body: switch (state.status) {
          VisitMapLoadStatus.loading => const Center(
            child: LoadingIndicator(message: '국가 방문 기록을 불러오는 중...'),
          ),
          VisitMapLoadStatus.error => AppErrorState(
            message: state.errorMessage ?? '국가 방문 기록을 불러오지 못했어요.',
            onRetry: ref.read(visitMapControllerProvider.notifier).load,
          ),
          VisitMapLoadStatus.data => _CountryDetailContent(
            state: state,
            iso2: iso2,
            onOpenJourney: onOpenJourney,
            onOpenHistory: onOpenHistory,
          ),
        },
      ),
    );
  }
}

class _CountryDetailContent extends StatelessWidget {
  const _CountryDetailContent({
    required this.state,
    required this.iso2,
    this.onOpenJourney,
    this.onOpenHistory,
  });

  final VisitMapState state;
  final String iso2;
  final ValueChanged<String>? onOpenJourney;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final count = state.countryVisitCounts[iso2] ?? 0;
    final cities =
        state.citiesForCountry(iso2).toList()
          ..sort((a, b) => b.visitCount.compareTo(a.visitCount));
    final markers = state.markersForCountry(iso2);
    final destinations = state.destinationsForCountry(iso2);
    final journeys = <String, List<PersonalVisitDestination>>{};
    for (final destination in destinations) {
      journeys.putIfAbsent(destination.journeyId, () => []).add(destination);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
      children: [
        Text(
          '$count회 방문 · ${cities.length}개 도시',
          style: AppTextStyles.titleLarge.copyWith(color: colors.textPrimary),
        ),
        Gaps.h4,
        Text(
          '확인한 개인 방문 기록만 표시해요.',
          style: AppTextStyles.bodySmall.copyWith(color: colors.textSecondary),
        ),
        Gaps.h16,
        Container(
          height: 230,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: AppDecorations.borderMedium,
            border: Border.all(color: colors.border),
          ),
          child: CountryVisitMap(
            countryVisitCounts: state.countryVisitCounts,
            cityMarkers: markers,
            selectedCountryIso2: iso2,
            showCityMarkers: true,
          ),
        ),
        Gaps.h4,
        Text(
          '경계 데이터: Natural Earth (Public Domain)',
          style: AppTextStyles.caption.copyWith(color: colors.textSecondary),
        ),
        Gaps.h24,
        Text(
          '방문 도시',
          style: AppTextStyles.titleMedium.copyWith(color: colors.textPrimary),
        ),
        Gaps.h8,
        if (cities.isEmpty)
          Text(
            '도시를 지정하지 않은 국가 방문 기록이에요.',
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          )
        else
          for (final city in cities)
            ListTile(
              key: ValueKey('visit-city-${city.cityId}'),
              contentPadding: EdgeInsets.zero,
              minTileHeight: 52,
              leading: Icon(Icons.location_on_outlined, color: colors.primary),
              title: Text(_cityLabel(city.cityId, destinations)),
              trailing: Text('${city.visitCount}회'),
            ),
        Gaps.h24,
        Row(
          children: [
            Expanded(
              child: Text(
                '여행 기록',
                style: AppTextStyles.titleMedium.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (onOpenHistory != null)
              TextButton(onPressed: onOpenHistory, child: const Text('전체 관리')),
          ],
        ),
        if (journeys.isEmpty)
          Text(
            '표시할 방문 기록이 없어요.',
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          )
        else
          for (final journey in journeys.entries)
            ListTile(
              key: ValueKey('visit-journey-${journey.key}'),
              contentPadding: EdgeInsets.zero,
              minTileHeight: 52,
              leading: Icon(Icons.luggage_outlined, color: colors.primary),
              title: Text(
                journey.value
                    .map((destination) => destination.cityName ?? iso2)
                    .toSet()
                    .join(' · '),
              ),
              subtitle: const Text('개인 방문 기록'),
              trailing:
                  onOpenJourney == null
                      ? null
                      : const Icon(Icons.chevron_right_rounded),
              onTap:
                  onOpenJourney == null
                      ? null
                      : () => onOpenJourney!(journey.key),
            ),
      ],
    );
  }
}

String _cityLabel(String cityId, List<PersonalVisitDestination> destinations) {
  for (final destination in destinations) {
    if (destination.cityId == cityId &&
        destination.cityName?.trim().isNotEmpty == true) {
      return destination.cityName!.trim();
    }
  }
  return cityId;
}
