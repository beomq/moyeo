import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_controller.dart';

/// Creates the legacy trip first, then its ordered nullable-date stops.
///
/// With [onCreated], completion is delivered to the callback. Without it, the
/// screen pops the created trip ID. Cancellation always pops null.
class GlobalTripCreateScreen extends ConsumerStatefulWidget {
  const GlobalTripCreateScreen({super.key, this.onCreated});

  final ValueChanged<String>? onCreated;

  @override
  ConsumerState<GlobalTripCreateScreen> createState() =>
      _GlobalTripCreateScreenState();
}

class _GlobalTripCreateScreenState
    extends ConsumerState<GlobalTripCreateScreen> {
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDates() async {
    final state = ref.read(globalTripCreateControllerProvider);
    final now = DateTime.now();
    final initial =
        state.startDate == null
            ? DateTimeRange(start: now, end: now)
            : DateTimeRange(
              start: DateTime.parse(state.startDate!),
              end: DateTime.parse(state.endDate!),
            );
    final range = await showDateRangePicker(
      context: context,
      initialDateRange: initial,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (range != null && mounted) {
      ref
          .read(globalTripCreateControllerProvider.notifier)
          .setDates(DateTimeRangeValue(range.start, range.end));
    }
  }

  Future<void> _pickDestinations() async {
    final current = ref.read(globalTripCreateControllerProvider).destinations;
    final selected = await Navigator.of(
      context,
    ).push<List<GlobalDestinationSelection>>(
      MaterialPageRoute(
        builder: (_) => GlobalCityPickerScreen(initialSelections: current),
      ),
    );
    if (selected != null && mounted) {
      ref
          .read(globalTripCreateControllerProvider.notifier)
          .setDestinations(selected);
    }
  }

  Future<void> _pickDestinationDates(
    GlobalDestinationSelection selection,
  ) async {
    final state = ref.read(globalTripCreateControllerProvider);
    if (state.startDate == null || state.endDate == null) return;

    final firstDate = DateTime.parse(state.startDate!);
    final lastDate = DateTime.parse(state.endDate!);
    final current = state.destinationDates[selection.key];
    final currentIsValid =
        current != null &&
        current.startDate.compareTo(state.startDate!) >= 0 &&
        current.endDate.compareTo(state.endDate!) <= 0;
    final initial =
        currentIsValid
            ? DateTimeRange(
              start: DateTime.parse(current.startDate),
              end: DateTime.parse(current.endDate),
            )
            : DateTimeRange(start: firstDate, end: lastDate);
    final range = await showDateRangePicker(
      context: context,
      initialDateRange: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (range != null && mounted) {
      ref
          .read(globalTripCreateControllerProvider.notifier)
          .setDestinationDates(
            selection.key,
            DateTimeRangeValue(range.start, range.end),
          );
    }
  }

  Future<void> _submit() async {
    final result =
        await ref.read(globalTripCreateControllerProvider.notifier).submit();
    if (!mounted) return;
    result.when(
      success: (tripId) {
        final callback = widget.onCreated;
        if (callback != null) {
          callback(tripId);
        } else {
          Navigator.pop(context, tripId);
        }
      },
      failure: (_) {},
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(globalTripCreateControllerProvider);
    final controller = ref.read(globalTripCreateControllerProvider.notifier);
    final colors = context.colors;
    final metrics = AdaptiveLayout.of(context);
    final creationStarted = state.createdTripId != null;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: const Text('새 여행 만들기'),
        leading: IconButton(
          tooltip: '취소',
          onPressed: state.saving ? null : () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: AppSpacing.all24,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: metrics.contentMaxWidth,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('어떤 여행을 계획하나요?', style: AppTextStyles.titleLarge),
                        Gaps.h4,
                        Text(
                          '도시는 여러 곳을 순서대로 추가할 수 있어요.',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        Gaps.h24,
                        TextField(
                          key: const Key('trip-title'),
                          controller: _title,
                          enabled: !creationStarted,
                          onChanged: controller.setTitle,
                          decoration: const InputDecoration(
                            labelText: '여행 제목 *',
                            hintText: '예: 유럽 여름 여행',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        Gaps.h16,
                        OutlinedButton.icon(
                          key: const Key('overall-date-picker'),
                          onPressed: creationStarted ? null : _pickDates,
                          icon: const Icon(Icons.calendar_month_outlined),
                          label: Text(
                            state.startDate == null
                                ? '전체 여행 시작일과 종료일 선택 *'
                                : '${state.startDate} - ${state.endDate}',
                          ),
                        ),
                        Gaps.h8,
                        Text(
                          '전체 여행 날짜 안에서 도시별 체류 날짜를 정할 수 있어요.',
                          style: AppTextStyles.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        Gaps.h20,
                        OutlinedButton.icon(
                          key: const Key('open-city-picker'),
                          onPressed: creationStarted ? null : _pickDestinations,
                          icon: const Icon(Icons.add_location_alt_outlined),
                          label: Text(
                            state.destinations.isEmpty
                                ? '방문 도시 선택 *'
                                : '선택한 방문 도시 ${state.destinations.length}곳 수정',
                          ),
                        ),
                        if (state.destinations.isNotEmpty) ...[
                          Gaps.h12,
                          for (
                            var index = 0;
                            index < state.destinations.length;
                            index++
                          ) ...[
                            _DestinationDateCard(
                              index: index,
                              selection: state.destinations[index],
                              dates:
                                  state.destinationDates[state
                                      .destinations[index]
                                      .key],
                              overallDatesSelected: state.startDate != null,
                              invalid: state.invalidDestinationDateKeys
                                  .contains(state.destinations[index].key),
                              enabled: !creationStarted,
                              onPick:
                                  () => _pickDestinationDates(
                                    state.destinations[index],
                                  ),
                              onClear:
                                  () => controller.setDestinationDates(
                                    state.destinations[index].key,
                                    null,
                                  ),
                            ),
                            if (index != state.destinations.length - 1) Gaps.h8,
                          ],
                        ],
                        Gaps.h24,
                        Container(
                          padding: AppSpacing.all16,
                          decoration: BoxDecoration(
                            color: colors.infoLight,
                            borderRadius: AppDecorations.borderLarge,
                            border: Border.all(color: colors.info),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.info_outline, color: colors.info),
                              Gaps.w12,
                              Expanded(
                                child: Text(
                                  '도시 날짜를 정하지 않으면 ‘미정’으로 저장해요. 도시 시간대는 선택한 목적지 정보를 그대로 사용합니다.',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (state.error != null) ...[
                          Gaps.h16,
                          Container(
                            key: const Key('trip-create-error'),
                            padding: AppSpacing.all16,
                            decoration: BoxDecoration(
                              color: colors.dangerLight,
                              borderRadius: AppDecorations.borderLarge,
                              border: Border.all(color: colors.danger),
                            ),
                            child: Text(
                              creationStarted
                                  ? '${state.error}\n여행은 이미 만들어졌고 ${state.completedStopCount}/${state.destinations.length}개 구간이 저장됐어요. 다시 시도하면 남은 구간부터 이어서 저장합니다.'
                                  : state.error!,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: colors.danger,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Container(
              padding: AppSpacing.all24,
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: CustomButton(
                key: const Key('create-trip-submit'),
                text: creationStarted ? '남은 방문 도시 저장 다시 시도' : '여행 만들기',
                isLoading: state.saving,
                enabled: state.canSubmit || (creationStarted && !state.saving),
                onPressed: _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DestinationDateCard extends StatelessWidget {
  const _DestinationDateCard({
    required this.index,
    required this.selection,
    required this.dates,
    required this.overallDatesSelected,
    required this.invalid,
    required this.enabled,
    required this.onPick,
    required this.onClear,
  });

  final int index;
  final GlobalDestinationSelection selection;
  final DestinationDateRange? dates;
  final bool overallDatesSelected;
  final bool invalid;
  final bool enabled;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dateLabel =
        dates == null ? '미정' : '${dates!.startDate} - ${dates!.endDate}';
    return Container(
      key: ValueKey('destination-date-card-${selection.key}'),
      padding: AppSpacing.all12,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppDecorations.borderLarge,
        border: Border.all(color: invalid ? colors.danger : colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppChip(label: '${index + 1}', selected: true),
              Gaps.w8,
              Expanded(
                child: Text(
                  selection.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium,
                ),
              ),
            ],
          ),
          Gaps.h8,
          OutlinedButton.icon(
            key: ValueKey('destination-date-${selection.key}'),
            onPressed: enabled && overallDatesSelected ? onPick : null,
            icon: const Icon(Icons.date_range_outlined),
            label: Text(dateLabel, overflow: TextOverflow.ellipsis),
          ),
          if (dates != null && enabled)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: ValueKey('destination-date-clear-${selection.key}'),
                onPressed: onClear,
                child: const Text('미정으로 변경'),
              ),
            ),
          if (!overallDatesSelected)
            Text(
              '전체 여행 날짜를 먼저 선택해 주세요.',
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          if (invalid)
            Text(
              '전체 여행 기간을 벗어났어요. 날짜를 다시 선택하거나 미정으로 변경해 주세요.',
              key: ValueKey('destination-date-error-${selection.key}'),
              style: AppTextStyles.caption.copyWith(color: colors.danger),
            ),
        ],
      ),
    );
  }
}
