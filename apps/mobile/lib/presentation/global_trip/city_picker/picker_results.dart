part of 'global_city_picker_screen.dart';

class _Results extends StatelessWidget {
  const _Results({
    required this.state,
    required this.controller,
    required this.onToggle,
    required this.onFilter,
    required this.chooseFilter,
  });
  final GlobalCityPickerState state;
  final GlobalCityPickerController controller;
  final ValueChanged<CatalogCity> onToggle;
  final void Function(String? iso, {bool countryOnly}) onFilter;
  final VoidCallback chooseFilter;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title = Theme.of(context).textTheme.labelLarge;
    final active = state.activeCountryIso2!;
    final country = state.countryDisplayName(active);
    final matches = state.matches;
    if (state.searching) {
      return ListView(
        key: ValueKey((state.committed, state.activeCountryIso2)),
        primary: false,
        children: [
          if (matches.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text('국가·지역', style: title),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  for (final c in matches)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: AppChip(
                        label: '${c.displayName} · ${c.iso2}',
                        onTap: () => onFilter(c.iso2, countryOnly: true),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (state.committed != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      state.submittedQuery.isEmpty ? '$country 주요 여행지' : '여행지',
                      style: title,
                    ),
                  ),
                  if (state.globalResults)
                    TextButton(
                      onPressed: chooseFilter,
                      child: const Text('국가 필터'),
                    )
                  else
                    Flexible(
                      child: TextButton(
                        onPressed: () => onFilter(null),
                        child: Text(
                          state.submittedQuery.isEmpty ? '필터 해제' : '$country ×',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ..._rows(context),
        ],
      );
    }
    final rail = (MediaQuery.sizeOf(context).width * .3).clamp(96.0, 120.0);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 12, right: 12),
          child: Row(
            children: [
              SizedBox(
                width: rail,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Text('국가', style: title),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$country 주요 여행지',
                      style: title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (MediaQuery.viewInsetsOf(context).bottom == 0)
                      Text(
                        '다른 도시는 이름으로 검색',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.border),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: rail,
                child: ColoredBox(
                  color: colors.catBackground,
                  child: ListView.builder(
                    key: const PageStorageKey('picker-countries'),
                    primary: false,
                    itemCount: state.countries.length,
                    itemBuilder: (context, i) {
                      final c = state.countries[i];
                      final selected = c.iso2 == active;
                      return Material(
                        color:
                            selected ? colors.background : colors.catBackground,
                        child: Semantics(
                          selected: selected,
                          button: true,
                          child: InkWell(
                            onTap: () => controller.selectCountry(c.iso2),
                            child: Container(
                              alignment: Alignment.centerLeft,
                              constraints: const BoxConstraints(
                                minHeight: GlobalTripLayout.countryRowHeight,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Text(
                                c.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color:
                                      selected
                                          ? (Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? colors.primaryLight
                                              : colors.primary)
                                          : colors.textSecondary,
                                  fontWeight:
                                      selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Expanded(
                child:
                    state.loadingCities
                        ? const Center(child: CircularProgressIndicator())
                        : ListView(
                          primary: false,
                          key: PageStorageKey('majors-$active'),
                          children: [..._rows(context)],
                        ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _rows(BuildContext context) {
    if (state.loadingCities) {
      return const [Center(child: CircularProgressIndicator())];
    }
    return [
      for (final city in state.cities)
        _CityRow(
          city: city,
          selected: state.selections.any((s) => s.matchesCity(city)),
          country:
              state.globalResults
                  ? state.countryDisplayName(city.countryIso2)
                  : null,
          onTap: () => onToggle(city),
        ),
      if (state.error != null && state.searching && state.committed == null)
        Padding(padding: AppSpacing.all12, child: Text(state.error!))
      else if (state.error != null)
        _Retry(
          state.error!,
          state.hasMore ? controller.loadMore : controller.loadCities,
        )
      else if (state.cities.isEmpty)
        Padding(
          padding: AppSpacing.all24,
          child: Text(
            state.searching
                ? '검색 결과가 없어요. 다른 이름으로 검색해 주세요.'
                : '등록된 주요 여행지가 없어요.',
          ),
        )
      else if (state.hasMore)
        Padding(
          padding: AppSpacing.all12,
          child: OutlinedButton(
            onPressed: state.loadingMore ? null : controller.loadMore,
            child:
                state.loadingMore
                    ? const CircularProgressIndicator()
                    : const Text('도시 더 보기'),
          ),
        ),
    ];
  }
}

class _CityRow extends StatelessWidget {
  const _CityRow({
    required this.city,
    required this.selected,
    required this.country,
    required this.onTap,
  });
  final CatalogCity city;
  final bool selected;
  final String? country;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final detail = AppTextStyles.caption.copyWith(
      fontSize: 13,
      color: colors.textSecondary,
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color:
            selected
                ? colors.primary.withValues(alpha: .09)
                : colors.background,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(
              minHeight: GlobalTripLayout.cityRowHeight,
            ),
            padding: EdgeInsets.only(
              left: country == null ? 16 : 24,
              right: 8,
              top: 8,
              bottom: 8,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        city.name,
                        style: AppTextStyles.titleMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      if (country != null)
                        Text('$country · ${city.countryIso2}', style: detail),
                      if (city.admin1Name != null &&
                          city.admin1Name != city.name)
                        Text(city.admin1Name!, style: detail),
                      if (city.nameAscii != city.name)
                        Text(city.nameAscii, style: detail),
                      if (city.timezoneScope == 'representative_point')
                        Text('지역·관광지 · 일정 시간대는 별도 확인', style: detail),
                      if (city.personalVisitCount > 0)
                        AppChip(
                          label: '다녀옴 ${city.personalVisitCount}회',
                          compact: true,
                        ),
                    ],
                  ),
                ),
                ExcludeSemantics(
                  child: Checkbox(
                    overlayColor: PressMark.none,
                    value: selected,
                    onChanged: (_) => onTap(),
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

class _Retry extends StatelessWidget {
  const _Retry(this.message, this.retry);
  final String message;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpacing.all12,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, textAlign: TextAlign.center),
        TextButton(onPressed: retry, child: const Text('다시 시도')),
      ],
    ),
  );
}
