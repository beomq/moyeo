import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';
import 'package:moyeo/presentation/visit_map/world_geometry_controller.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class PersonalVisitMapScreen extends ConsumerWidget {
  const PersonalVisitMapScreen({
    super.key,
    this.onOpenCountry,
    this.onOpenHistory,
    this.onAddVisit,
    this.onShare,
  });

  final ValueChanged<String>? onOpenCountry;
  final VoidCallback? onOpenHistory;
  final VoidCallback? onAddVisit;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(visitMapControllerProvider);
    final colors = AppColors.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          title: const Text('나의 여행 세계지도'),
          actions: [
            if (onShare != null)
              IconButton(
                tooltip: '세계지도 공유',
                style: const ButtonStyle().withPressMark(context),
                onPressed: onShare,
                icon: const Icon(Icons.ios_share_rounded),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: switch (state.status) {
            VisitMapLoadStatus.loading => const Center(
              child: LoadingIndicator(message: '방문 지도를 불러오는 중...'),
            ),
            VisitMapLoadStatus.error => AppErrorState(
              message: state.errorMessage ?? '방문 지도를 불러오지 못했어요.',
              onRetry: ref.read(visitMapControllerProvider.notifier).load,
            ),
            VisitMapLoadStatus.data =>
              state.countryVisitCounts.isEmpty
                  ? AppEmptyState(
                    icon: Icons.public_rounded,
                    title: '아직 색칠한 나라가 없어요',
                    subtitle: '확인한 여행이나 과거 방문을 추가하면 지도가 시작돼요.',
                    actionLabel: onAddVisit == null ? null : '과거 방문 추가',
                    onAction: onAddVisit,
                  )
                  : _VisitMapContent(
                    key: ValueKey(ref.watch(visitMapAccountKeyProvider)),
                    state: state,
                    onOpenCountry: onOpenCountry,
                    onOpenHistory: onOpenHistory,
                    onAddVisit: onAddVisit,
                    onShare: onShare,
                  ),
          },
        ),
      ),
    );
  }
}

class _VisitMapContent extends ConsumerStatefulWidget {
  const _VisitMapContent({
    super.key,
    required this.state,
    this.onOpenCountry,
    this.onOpenHistory,
    this.onAddVisit,
    this.onShare,
  });

  final VisitMapState state;
  final ValueChanged<String>? onOpenCountry;
  final VoidCallback? onOpenHistory;
  final VoidCallback? onAddVisit;
  final VoidCallback? onShare;

  @override
  ConsumerState<_VisitMapContent> createState() => _VisitMapContentState();
}

class _VisitMapContentState extends ConsumerState<_VisitMapContent> {
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final onOpenHistory = widget.onOpenHistory;
    final onOpenCountry = widget.onOpenCountry;
    final onShare = widget.onShare;
    final onAddVisit = widget.onAddVisit;
    final geometry = ref.watch(worldGeometryControllerProvider);
    final supported = {for (final country in geometry.countries) country.iso2};
    final query = search.text.trim().toLowerCase();
    final matches = {
      if (query.isNotEmpty)
        for (final city in state.cities)
          if (city.cityName?.toLowerCase().contains(query) == true)
            city.countryIso2.toUpperCase(),
      for (final country in state.countries)
        if (country.nameEn.toLowerCase().contains(query))
          country.iso2.toUpperCase(),
    };
    final colors = AppColors.of(context);
    final countryRows =
        state.countryVisitCounts.keys
            .where(
              (iso) =>
                  matches.contains(iso) ||
                  iso.toLowerCase().contains(query) ||
                  state.countryName(iso).toLowerCase().contains(query),
            )
            .toList()
          ..sort((a, b) {
            final aCount = state.countrySummary(a)?.detailedJourneyCount ?? 0;
            final bCount = state.countrySummary(b)?.detailedJourneyCount ?? 0;
            final byCount = bCount.compareTo(aCount);
            return byCount != 0
                ? byCount
                : state.countryName(a).compareTo(state.countryName(b));
          });
    return RefreshIndicator(
      onRefresh:
          () =>
              ProviderScope.containerOf(
                context,
              ).read(visitMapControllerProvider.notifier).load(),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        itemCount: countryRows.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '내가 걸어온 세계',
                  style: AppTextStyles.titleLarge.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                Gaps.h4,
                Text(
                  '${state.countryVisitCounts.length}개국 · ${state.cityCount}개 도시 · ${state.journeyCount}번의 여행',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: colors.textSecondary,
                  ),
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
                    cityMarkers: state.cityMarkers,
                    onCountryTap: onOpenCountry,
                  ),
                ),
                Gaps.h8,
                const _FrequencyLegend(),
                Gaps.h4,
                Text(
                  '경계 데이터: Natural Earth (Public Domain)',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                Gaps.h12,
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '방문 국가·지역',
                        style: AppTextStyles.titleMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (onOpenHistory != null)
                      TextButton(
                        onPressed: onOpenHistory,
                        child: const Text('기록 관리'),
                      ),
                  ],
                ),
                Gaps.h8,
                TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: '국가·도시 검색',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon:
                        search.text.isEmpty
                            ? null
                            : IconButton(
                              tooltip: '검색어 지우기',
                              onPressed: () => setState(search.clear),
                              icon: const Icon(Icons.clear),
                            ),
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                    ),
                  ),
                ),
                Gaps.h8,
                Semantics(
                  liveRegion: true,
                  child: Text(
                    query.isEmpty
                        ? '방문한 곳 ${countryRows.length}곳'
                        : countryRows.isEmpty
                        ? '검색 결과가 없어요 (0곳)'
                        : '검색 결과 ${countryRows.length}곳',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            );
          }
          if (index <= countryRows.length) {
            final iso2 = countryRows[index - 1];
            return _CountryRow(
              iso2: iso2,
              name: state.countryName(iso2),
              unsupported:
                  geometry.status == WorldGeometryLoadStatus.data &&
                  !supported.contains(iso2),
              visitLabel: countryVisitLabel(state.countrySummary(iso2)),
              onTap: onOpenCountry == null ? null : () => onOpenCountry(iso2),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (onAddVisit != null) ...[
                Gaps.h16,
                CustomButton.outlined(
                  text: '과거 방문 추가',
                  icon: Icons.add_location_alt_outlined,
                  onPressed: onAddVisit,
                ),
              ],
              if (onShare != null) ...[
                Gaps.h12,
                CustomButton(
                  text: '내 세계지도 공유하기',
                  icon: Icons.ios_share_rounded,
                  onPressed: onShare,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CountryRow extends StatelessWidget {
  const _CountryRow({
    required this.iso2,
    required this.name,
    required this.visitLabel,
    required this.unsupported,
    this.onTap,
  });

  final String iso2;
  final String name;
  final String visitLabel;
  final bool unsupported;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    // Light keeps the original tinted badge. Dark primaryLight is a bright
    // tint (primary on it is 2.05:1), so dark uses the dark fill instead.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: ListTile(
        key: ValueKey('visit-country-$iso2'),
        contentPadding: EdgeInsets.zero,
        minTileHeight: 52,
        leading: CircleAvatar(
          backgroundColor: isDark ? colors.border : colors.primaryLight,
          child: Text(
            iso2,
            style: TextStyle(
              color: isDark ? colors.primaryLight : colors.primary,
            ),
          ),
        ),
        title: Text(name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(visitLabel),
            if (unsupported)
              Text(
                '경계 미지원',
                style: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                ),
              ),
          ],
        ),
        trailing:
            onTap == null ? null : const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

class _FrequencyLegend extends StatelessWidget {
  const _FrequencyLegend();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    const entries = [
      (1, '방문'),
      (2, '2번의 여행'),
      (3, '3-4번의 여행'),
      (5, '5번 이상의 여행'),
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        for (final entry in entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: visitFrequencyColor(
                    colors.primary,
                    colors.border,
                    entry.$1,
                  ),
                  border: Border.all(color: colors.borderDark, width: .5),
                ),
              ),
              Gaps.w4,
              Text(
                entry.$2,
                style: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
