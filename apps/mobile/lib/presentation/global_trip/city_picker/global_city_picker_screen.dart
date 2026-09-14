import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_controller.dart';
import 'package:moyeo/presentation/global_trip/global_trip_design.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

/// Full-screen country and city picker.
///
/// Use `Navigator.push<List<GlobalDestinationSelection>>`; back/cancel returns
/// null and the primary action returns the complete ordered selection.
class GlobalCityPickerScreen extends ConsumerStatefulWidget {
  const GlobalCityPickerScreen({
    super.key,
    this.initialSelections = const [],
    this.allowMultiple = true,
    this.allowCountryOnly = true,
    this.allowUnresolved = true,
  });

  final List<GlobalDestinationSelection> initialSelections;
  final bool allowMultiple;
  final bool allowCountryOnly;
  final bool allowUnresolved;

  @override
  ConsumerState<GlobalCityPickerScreen> createState() =>
      _GlobalCityPickerScreenState();
}

class _GlobalCityPickerScreenState
    extends ConsumerState<GlobalCityPickerScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref
          .read(globalCityPickerControllerProvider.notifier)
          .initialize(widget.initialSelections),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _addManual() async {
    final values = await showDialog<_ManualDestinationValues>(
      context: context,
      builder: (_) => const _ManualDestinationDialog(),
    );
    if (values != null && mounted) {
      ref
          .read(globalCityPickerControllerProvider.notifier)
          .addUnresolved(
            values.label,
            values.timezone,
            allowMultiple: widget.allowMultiple,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(globalCityPickerControllerProvider);
    final controller = ref.read(globalCityPickerControllerProvider.notifier);
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: const Text('도시 선택'),
        leading: IconButton(
          tooltip: '취소',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: AppSpacing.all24,
              child: SizedBox(
                height: GlobalTripLayout.primaryActionHeight,
                child: TextField(
                  controller: _searchController,
                  enabled: state.activeCountryIso2 != null,
                  onChanged: controller.setQuery,
                  onSubmitted:
                      state.activeCountryIso2 == null
                          ? null
                          : (_) => controller.search(),
                  decoration: InputDecoration(
                    hintText: '도시 또는 국가 검색',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: '검색',
                      onPressed:
                          state.activeCountryIso2 == null
                              ? null
                              : controller.search,
                      icon: const Icon(Icons.arrow_forward),
                    ),
                    filled: true,
                    fillColor: colors.surface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: AppDecorations.borderLarge,
                      borderSide: BorderSide(color: colors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: AppDecorations.borderLarge,
                      borderSide: BorderSide(color: colors.border),
                    ),
                  ),
                ),
              ),
            ),
            if (state.loadingCountries)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (state.countries.isEmpty)
              Expanded(
                child: AppErrorState(
                  message: state.error ?? '국가를 불러오지 못했어요.',
                  onRetry: () => controller.initialize(state.selections),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s24,
                  vertical: AppSpacing.s8,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: AppSpacing.s24 * 5,
                      child: Text(
                        '국가',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        state.globalResults
                            ? '전체 도시 검색 결과'
                            : '${state.countryDisplayName(state.activeCountryIso2!)} 도시',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    _AlternateDestinationMenu(
                      allowCountryOnly: widget.allowCountryOnly,
                      allowUnresolved: widget.allowUnresolved,
                      onCountryOnly:
                          () => controller.addCountryOnly(
                            allowMultiple: widget.allowMultiple,
                          ),
                      onManual: _addManual,
                    ),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: AppSpacing.s24 * 5,
                      child: ColoredBox(
                        color: colors.catBackground,
                        child: ListView.builder(
                          itemCount: state.countries.length,
                          itemBuilder: (context, index) {
                            final country = state.countries[index];
                            final selected =
                                country.iso2 == state.activeCountryIso2;
                            return Semantics(
                              selected: selected,
                              button: true,
                              label: country.displayName,
                              child: InkWell(
                                onTap: () {
                                  _searchController.clear();
                                  controller.selectCountry(country.iso2);
                                },
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight:
                                        GlobalTripLayout.countryRowHeight,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.s12,
                                      vertical: AppSpacing.s16,
                                    ),
                                    child: Text(
                                      country.displayName,
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color:
                                            selected
                                                ? colors.primary
                                                : colors.textSecondary,
                                        fontWeight:
                                            selected
                                                ? FontWeight.w700
                                                : FontWeight.w400,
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
                      child: _CityResults(
                        state: state,
                        allowMultiple: widget.allowMultiple,
                      ),
                    ),
                  ],
                ),
              ),
              if (state.selections.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s24,
                    AppSpacing.s12,
                    AppSpacing.s24,
                    AppSpacing.s8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border(top: BorderSide(color: colors.border)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '선택한 도시 ${state.selections.length}곳',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Gaps.h4,
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children:
                              state.selections
                                  .map(
                                    (selection) => AppChip(
                                      label:
                                          '${selection.displayName} · ${selection.countryIso2} ×',
                                      compact: true,
                                      onTap:
                                          () =>
                                              controller.remove(selection.key),
                                    ),
                                  )
                                  .toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: AppSpacing.all24,
                child: CustomButton(
                  key: const Key('city-picker-submit'),
                  text:
                      state.selections.isEmpty
                          ? '도시를 선택해 주세요'
                          : '선택한 도시 ${state.selections.length}곳 추가',
                  enabled: state.selections.isNotEmpty,
                  onPressed: () => Navigator.pop(context, state.selections),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ManualDestinationValues {
  const _ManualDestinationValues(this.label, this.timezone);
  final String label;
  final String? timezone;
}

class _ManualDestinationDialog extends StatefulWidget {
  const _ManualDestinationDialog();

  @override
  State<_ManualDestinationDialog> createState() =>
      _ManualDestinationDialogState();
}

class _ManualDestinationDialogState extends State<_ManualDestinationDialog> {
  final _label = TextEditingController();
  final _timezone = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    _timezone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('도시 직접 입력'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('manual-city-label'),
            controller: _label,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '도시 또는 지역 원문',
              hintText: '예: Lake Como',
            ),
          ),
          Gaps.h12,
          TextField(
            key: const Key('manual-city-timezone'),
            controller: _timezone,
            decoration: const InputDecoration(
              labelText: 'IANA 시간대 (선택)',
              hintText: '예: Europe/Rome',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _label,
          builder:
              (context, value, _) => FilledButton(
                onPressed:
                    value.text.trim().isEmpty
                        ? null
                        : () => Navigator.pop(
                          context,
                          _ManualDestinationValues(
                            value.text.trim(),
                            _timezone.text.trim().isEmpty
                                ? null
                                : _timezone.text.trim(),
                          ),
                        ),
                child: const Text('추가'),
              ),
        ),
      ],
    );
  }
}

class _AlternateDestinationMenu extends StatelessWidget {
  const _AlternateDestinationMenu({
    required this.allowCountryOnly,
    required this.allowUnresolved,
    required this.onCountryOnly,
    required this.onManual,
  });

  final bool allowCountryOnly;
  final bool allowUnresolved;
  final VoidCallback onCountryOnly;
  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '다른 방식으로 목적지 추가',
      onSelected: (value) => value == 'country' ? onCountryOnly() : onManual(),
      itemBuilder:
          (context) => [
            if (allowCountryOnly)
              const PopupMenuItem(value: 'country', child: Text('국가만 추가')),
            if (allowUnresolved)
              const PopupMenuItem(value: 'manual', child: Text('도시 직접 입력')),
          ],
      icon: const Icon(Icons.more_horiz),
    );
  }
}

class _CityResults extends ConsumerWidget {
  const _CityResults({required this.state, required this.allowMultiple});
  final GlobalCityPickerState state;
  final bool allowMultiple;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(globalCityPickerControllerProvider.notifier);
    final colors = context.colors;
    if (state.loadingCities) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null) {
      return AppErrorState(
        message: state.error!,
        onRetry: controller.loadCities,
      );
    }
    if (state.cities.isEmpty) {
      return Center(
        child: Padding(
          padding: AppSpacing.all24,
          child: Text(
            '검색 결과가 없어요.\n국가만 선택하거나 직접 입력할 수 있어요.',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: state.cities.length + (state.hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == state.cities.length) {
          return Padding(
            padding: AppSpacing.all12,
            child: OutlinedButton(
              onPressed: state.loadingMore ? null : controller.loadMore,
              child:
                  state.loadingMore
                      ? const CircularProgressIndicator()
                      : const Text('도시 더 보기'),
            ),
          );
        }
        final city = state.cities[index];
        final selected = state.selections.any(
          (item) => item.key == city.cityId,
        );
        final countryLabel = state.countryDisplayName(city.countryIso2);
        return Semantics(
          selected: selected,
          label: '${city.name}, $countryLabel, ${city.countryIso2}',
          child: InkWell(
            onTap:
                () => controller.toggleCity(city, allowMultiple: allowMultiple),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: GlobalTripLayout.cityRowHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s16,
                  vertical: AppSpacing.s12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(city.name, style: AppTextStyles.titleMedium),
                          if (state.globalResults) ...[
                            Gaps.h4,
                            Text(
                              '$countryLabel · ${city.countryIso2}',
                              style: AppTextStyles.caption,
                            ),
                          ],
                          if (city.nameAscii != city.name) ...[
                            Gaps.h4,
                            Text(city.nameAscii, style: AppTextStyles.caption),
                          ],
                          if (city.timezoneScope == 'representative_point') ...[
                            Gaps.h4,
                            Text(
                              '지역·관광지 · 일정 시간대는 별도 확인',
                              style: AppTextStyles.caption,
                            ),
                          ],
                          if (city.personalVisitCount > 0) ...[
                            Gaps.h4,
                            AppChip(
                              label: '다녀옴 ${city.personalVisitCount}회',
                              compact: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Checkbox(
                      value: selected,
                      onChanged:
                          (_) => controller.toggleCity(
                            city,
                            allowMultiple: allowMultiple,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
