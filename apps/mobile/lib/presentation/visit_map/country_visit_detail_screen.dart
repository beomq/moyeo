import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';
import 'package:moyeo/presentation/visit_map/world_geometry_controller.dart';

class CountryVisitDetailScreen extends ConsumerWidget {
  const CountryVisitDetailScreen({
    super.key,
    required this.countryIso2,
    this.onOpenJourney,
    this.onOpenHistory,
    this.onReturnToMap,
  });

  final String countryIso2;
  final ValueChanged<String>? onOpenJourney;
  final VoidCallback? onOpenHistory;
  final VoidCallback? onReturnToMap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(visitMapControllerProvider);
    final iso2 = countryIso2.toUpperCase();
    final colors = AppColors.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          title: Text(
            state.countryVisitCounts.containsKey(iso2)
                ? state.countryName(iso2)
                : '국가 방문 기록',
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: switch (state.status) {
            VisitMapLoadStatus.loading => const Center(
              child: LoadingIndicator(message: '국가 방문 기록을 불러오는 중...'),
            ),
            VisitMapLoadStatus.error => AppErrorState(
              message: state.errorMessage ?? '국가 방문 기록을 불러오지 못했어요.',
              onRetry: ref.read(visitMapControllerProvider.notifier).load,
            ),
            VisitMapLoadStatus.data
                when !state.countryVisitCounts.containsKey(iso2) =>
              AppEmptyState(
                icon: Icons.public_rounded,
                title: '방문 기록 없음',
                actionLabel: '돌아가기',
                onAction: () {
                  if (Navigator.canPop(context)) {
                    Navigator.pop(context);
                  } else {
                    (onReturnToMap ?? onOpenHistory)?.call();
                  }
                },
              ),
            VisitMapLoadStatus.data => _CountryDetailContent(
              key: ValueKey((ref.watch(visitMapAccountKeyProvider), iso2)),
              state: state,
              iso2: iso2,
              onOpenJourney: onOpenJourney,
              onOpenHistory: onOpenHistory,
            ),
          },
        ),
      ),
    );
  }
}

class _CountryDetailContent extends ConsumerStatefulWidget {
  const _CountryDetailContent({
    super.key,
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
  ConsumerState<_CountryDetailContent> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_CountryDetailContent> {
  final scroll = ScrollController();
  String? selected;
  Set<String>? group;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void choose(List<String> ids) {
    setState(() {
      selected = ids.length == 1 ? ids.single : null;
      group = ids.length > 1 ? ids.toSet() : null;
    });
    scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final iso2 = widget.iso2;
    final onOpenHistory = widget.onOpenHistory;
    final onOpenJourney = widget.onOpenJourney;
    final colors = AppColors.of(context);
    final visitLabel = countryVisitLabel(state.countrySummary(iso2));
    final cities =
        state.citiesForCountry(iso2).toList()..sort((a, b) {
          final byCount = b.visitCount.compareTo(a.visitCount);
          return byCount != 0 ? byCount : a.cityId.compareTo(b.cityId);
        });
    final markers = state.markersForCountry(iso2);
    final provider = visitCountryControllerProvider(iso2);
    final detail = ref.watch(provider);
    final names = {for (final city in cities) city.cityId: city.cityName};
    final geometry = ref.watch(worldGeometryControllerProvider);
    final unsupported =
        geometry.status == WorldGeometryLoadStatus.data &&
        !geometry.countries.any(
          (country) => country.iso2 == iso2 && country.polygons.isNotEmpty,
        );
    final visible =
        cities
            .where(
              (c) =>
                  group?.contains(c.cityId) ??
                  (selected == null || selected == c.cityId),
            )
            .toList();
    final journeys =
        detail.journeys.entries
            .where(
              (entry) =>
                  selected == null ||
                  entry.value.any((stop) => stop.cityId == selected),
            )
            .toList();
    return RefreshIndicator(
      onRefresh: ref.read(visitMapControllerProvider.notifier).load,
      child: ListView.builder(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        itemCount: visible.length + journeys.length + 3,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final title = '$visitLabel · ${cities.length}개 도시';
                    final large = AppTextStyles.titleLarge.copyWith(
                      color: colors.textPrimary,
                    );
                    // Keep the original page-title size only where it fits
                    // on one line; narrow large-text layouts fall back.
                    final painter = TextPainter(
                      text: TextSpan(
                        text: title,
                        style: DefaultTextStyle.of(context).style.merge(large),
                      ),
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                      maxLines: 1,
                    )..layout(maxWidth: constraints.maxWidth);
                    final fits = !painter.didExceedMaxLines;
                    painter.dispose();
                    return Text(
                      title,
                      style:
                          fits
                              ? large
                              : AppTextStyles.titleMedium.copyWith(
                                color: colors.textPrimary,
                              ),
                    );
                  },
                ),
                Gaps.h4,
                Text(
                  '확인한 개인 방문 기록만 표시해요.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                Gaps.h16,
                if (unsupported)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      markers.isEmpty
                          ? '경계 미지원 · 목록만 표시'
                          : '경계 미지원 · 방문 위치만 표시',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                if (!unsupported || markers.isNotEmpty) ...[
                  Container(
                    height: unsupported && markers.length == 1 ? 168 : 230,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: AppDecorations.borderMedium,
                      border: Border.all(color: colors.border),
                    ),
                    child: CountryVisitMap(
                      countryVisitCounts: {
                        iso2: state.countryVisitCounts[iso2]!,
                      },
                      cityMarkers: markers,
                      selectedCountryIso2: iso2,
                      showCityMarkers: true,
                      onCitiesTap: choose,
                      selectedCityId: selected,
                    ),
                  ),
                  Gaps.h4,
                  if (!unsupported)
                    Text(
                      '경계 데이터: Natural Earth (Public Domain)',
                      style: AppTextStyles.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                ],
                Gaps.h12,
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        container: true,
                        header: true,
                        child: Text(
                          group != null
                              ? '선택한 ${group!.length}개 도시'
                              : selected == null
                              ? '방문 도시'
                              : '선택한 도시',
                          style: AppTextStyles.titleMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    if (group != null || selected != null)
                      TextButton(
                        onPressed: () => choose([]),
                        child: const Text('전체 보기'),
                      ),
                  ],
                ),
                Gaps.h8,
                if (cities.isEmpty)
                  Text(
                    '도시를 지정하지 않은 국가 방문 기록이에요.',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
              ],
            );
          }
          if (index <= visible.length) {
            final city = visible[index - 1];
            final active = selected == city.cityId;
            return ListTile(
              key: ValueKey('visit-city-${city.cityId}'),
              contentPadding: EdgeInsets.zero,
              minTileHeight: 52,
              selected: active,
              onTap: () => choose(active ? [] : [city.cityId]),
              leading: Icon(
                active ? Icons.check_circle : Icons.location_on_outlined,
                color: colors.primary,
              ),
              title: Text(_cityLabel(city)),
              subtitle:
                  markers.any((m) => m.cityId == city.cityId)
                      ? null
                      : const Text('좌표 없음'),
              trailing: Text('${city.visitCount}회'),
            );
          }
          final journeyIndex = index - visible.length - 2;
          if (journeyIndex < 0) {
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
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
                    TextButton(
                      onPressed: onOpenHistory,
                      child: const Text('전체 관리'),
                    ),
                ],
              ),
            );
          }
          if (journeyIndex < journeys.length) {
            final journey = journeys[journeyIndex];
            return ListTile(
              key: ValueKey('visit-journey-${journey.key}'),
              contentPadding: EdgeInsets.zero,
              minTileHeight: 52,
              leading: Icon(Icons.luggage_outlined, color: colors.primary),
              title: Text(
                journey.value
                    .map(
                      (destination) =>
                          names[destination.cityId] ??
                          destination.cityName ??
                          state.countryName(iso2),
                    )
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
                      : () => onOpenJourney(journey.key),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (journeys.isEmpty && detail.status == VisitMapLoadStatus.data)
                Text(
                  detail.next == null
                      ? '표시할 방문 기록이 없어요.'
                      : '불러온 기록 중 해당 도시 방문이 없어요. 더보기를 눌러 주세요.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              if (detail.status == VisitMapLoadStatus.loading)
                const LinearProgressIndicator()
              else if (detail.status == VisitMapLoadStatus.error) ...[
                const Text('여행 기록을 불러오지 못했어요.'),
                TextButton(
                  onPressed: ref.read(provider.notifier).loadMore,
                  child: const Text('다시 시도'),
                ),
              ] else if (detail.next != null)
                TextButton(
                  onPressed: ref.read(provider.notifier).loadMore,
                  child: const Text('여행 기록 더보기'),
                ),
            ],
          );
        },
      ),
    );
  }
}

String _cityLabel(PersonalVisitCitySummary city) {
  final name = city.cityName?.trim();
  return name == null || name.isEmpty ? '도시 이름 없음' : name;
}
