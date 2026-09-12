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
  final _currency = TextEditingController(text: 'KRW');

  @override
  void dispose() {
    _title.dispose();
    _currency.dispose();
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
                          '전체 여행 날짜는 여행 생성에 필수예요. 각 도시의 체류 날짜는 비워 두고 나중에 정할 수 있어요.',
                          style: AppTextStyles.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        Gaps.h20,
                        TextField(
                          key: const Key('trip-currency'),
                          controller: _currency,
                          enabled: !creationStarted,
                          onChanged: controller.setCurrency,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: '정산 기준 통화',
                            helperText: '목적지 통화와 별도로 정산에 사용해요.',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        Gaps.h20,
                        OutlinedButton.icon(
                          key: const Key('open-city-picker'),
                          onPressed: creationStarted ? null : _pickDestinations,
                          icon: const Icon(Icons.add_location_alt_outlined),
                          label: Text(
                            state.destinations.isEmpty
                                ? '도시 검색해서 구간 추가 *'
                                : '선택한 목적지 ${state.destinations.length}곳 수정',
                          ),
                        ),
                        if (state.destinations.isNotEmpty) ...[
                          Gaps.h12,
                          Wrap(
                            spacing: AppSpacing.s4,
                            runSpacing: AppSpacing.s4,
                            children: [
                              for (
                                var index = 0;
                                index < state.destinations.length;
                                index++
                              )
                                AppChip(
                                  label:
                                      '${index + 1}  ${state.destinations[index].displayName}',
                                  selected: true,
                                ),
                            ],
                          ),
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
                                  '도시별 날짜와 IANA 시간대는 여행 구간 화면에서 따로 확인합니다. 날짜를 추측해서 채우지 않아요.',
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
                text: creationStarted ? '남은 구간 저장 다시 시도' : '여행 만들고 구간 추가',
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
