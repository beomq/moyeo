import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_controller.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_state.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:moyeo/presentation/personal_history/personal_period_picker.dart';
import 'package:moyeo/presentation/personal_history/personal_visit_precision_selector.dart';

class DetailedVisitBulkScreen extends ConsumerWidget {
  const DetailedVisitBulkScreen({
    super.key,
    this.onPickDestinations,
    this.onSaved,
  });

  final PersonalHistoryDestinationPicker? onPickDestinations;
  final VoidCallback? onSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(detailedVisitBulkControllerProvider);
    final colors = AppColors.of(context);
    ref.listen<DetailedVisitBulkState>(detailedVisitBulkControllerProvider, (
      previous,
      next,
    ) {
      if (previous?.status != DetailedVisitBulkStatus.success &&
          next.status == DetailedVisitBulkStatus.success) {
        onSaved?.call();
      }
    });
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: const Text('날짜와 함께 자세히 기록'),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.s24),
                children: [
                  AppCard(
                    color: colors.infoLight,
                    child: Text(
                      '여행마다 목적지와 기간을 입력하고 한 번에 저장해요.',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  Gaps.h20,
                  if (state.rows.isEmpty)
                    AppCard(
                      child: Text(
                        '상세 여행 행을 추가해 주세요.',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    )
                  else
                    ...state.rows.indexed.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.s12),
                        child: _DetailedJourneyCard(
                          index: entry.$1,
                          row: entry.$2,
                          enabled: !state.isSubmitting,
                          onEditDestinations:
                              () => _editDestinations(context, ref, entry.$2),
                          onRemove:
                              () => ref
                                  .read(
                                    detailedVisitBulkControllerProvider
                                        .notifier,
                                  )
                                  .remove(entry.$2.id),
                          onPrecision:
                              (precision) => ref
                                  .read(
                                    detailedVisitBulkControllerProvider
                                        .notifier,
                                  )
                                  .setPrecision(entry.$2.id, precision),
                          onPickStart:
                              () => _pickPeriod(
                                context,
                                ref,
                                entry.$2,
                                start: true,
                              ),
                          onPickEnd:
                              () => _pickPeriod(
                                context,
                                ref,
                                entry.$2,
                                start: false,
                              ),
                        ),
                      ),
                    ),
                  CustomButton.outlined(
                    text: '상세 여행 행 추가',
                    icon: Icons.add_rounded,
                    enabled: onPickDestinations != null && !state.isSubmitting,
                    onPressed: () => _addJourney(context, ref),
                  ),
                  if (state.validationMessage != null ||
                      state.errorMessage != null) ...[
                    Gaps.h12,
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        state.validationMessage ?? state.errorMessage!,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.danger,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s24,
                  AppSpacing.s12,
                  AppSpacing.s24,
                  AppSpacing.s12,
                ),
                child: CustomButton(
                  text:
                      state.isSubmitting
                          ? '저장 중'
                          : '상세 여행 ${state.rows.length}개 저장',
                  isLoading: state.isSubmitting,
                  enabled: state.rows.isNotEmpty,
                  onPressed:
                      ref
                          .read(detailedVisitBulkControllerProvider.notifier)
                          .save,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addJourney(BuildContext context, WidgetRef ref) async {
    final selected = await onPickDestinations?.call(context, const []);
    if (selected == null || selected.isEmpty || !context.mounted) return;
    ref
        .read(detailedVisitBulkControllerProvider.notifier)
        .addJourney(
          selected.map(PersonalHistoryDestinationSelection.fromPicker).toList(),
        );
  }

  Future<void> _editDestinations(
    BuildContext context,
    WidgetRef ref,
    DetailedVisitDraftRow row,
  ) async {
    final selected = await onPickDestinations?.call(
      context,
      row.destinations.map((item) => item.toPickerSelection()).toList(),
    );
    if (selected == null || selected.isEmpty || !context.mounted) return;
    ref
        .read(detailedVisitBulkControllerProvider.notifier)
        .setDestinations(
          row.id,
          selected.map(PersonalHistoryDestinationSelection.fromPicker).toList(),
        );
  }

  Future<void> _pickPeriod(
    BuildContext context,
    WidgetRef ref,
    DetailedVisitDraftRow row, {
    required bool start,
  }) async {
    final raw = start ? row.startInput : row.endInput;
    final initial = DateTime.tryParse(
      raw.length == 4
          ? '$raw-01-01'
          : raw.length == 7
          ? '$raw-01'
          : raw,
    );
    final selected = await pickPersonalVisitPeriodPart(
      context,
      precision: row.precision,
      initial: initial,
      today: DateTime.now(),
      label: start ? '시작 기간' : '종료 기간',
    );
    if (selected == null || !context.mounted) return;
    ref
        .read(detailedVisitBulkControllerProvider.notifier)
        .setPeriodPart(row.id, start: start, value: selected);
  }
}

class _DetailedJourneyCard extends StatelessWidget {
  const _DetailedJourneyCard({
    required this.index,
    required this.row,
    required this.enabled,
    required this.onEditDestinations,
    required this.onRemove,
    required this.onPrecision,
    required this.onPickStart,
    required this.onPickEnd,
  });

  final int index;
  final DetailedVisitDraftRow row;
  final bool enabled;
  final VoidCallback onEditDestinations;
  final VoidCallback onRemove;
  final ValueChanged<PersonalVisitDatePrecision> onPrecision;
  final VoidCallback onPickStart;
  final VoidCallback onPickEnd;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppCard(
      padding: AppSpacing.all16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '상세 여행 ${index + 1}',
                  style: AppTextStyles.titleMedium,
                ),
              ),
              IconButton(
                tooltip: '상세 여행 행 삭제',
                onPressed: enabled ? onRemove : null,
                icon: Icon(Icons.close_rounded, color: colors.textSecondary),
              ),
            ],
          ),
          TouchArea(
            padding: const EdgeInsets.only(bottom: AppSpacing.s12),
            child: TouchTarget(
              child: InkWell(
                onTap: enabled ? onEditDestinations : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
                  child: Row(
                    children: [
                      Icon(Icons.place_outlined, color: colors.primary),
                      Gaps.w8,
                      Expanded(child: Text(row.destinationLabel)),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ),
            ),
          ),
          PersonalVisitPrecisionSelector(
            value: row.precision,
            keyPrefix: 'detailed-precision-$index',
            enabled: enabled,
            onChanged: onPrecision,
          ),
          Gaps.h12,
          Row(
            children: [
              Expanded(
                child: _PeriodButton(
                  key: ValueKey('detailed-start-${row.id}'),
                  label: '시작',
                  value: row.startInput,
                  enabled: enabled,
                  onPressed: onPickStart,
                ),
              ),
              Gaps.w8,
              Expanded(
                child: _PeriodButton(
                  key: ValueKey('detailed-end-${row.id}'),
                  label: '종료',
                  value: row.endInput,
                  enabled: enabled,
                  onPressed: onPickEnd,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PeriodButton extends StatelessWidget {
  const _PeriodButton({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.onPressed,
  });
  final String label;
  final String value;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: enabled ? onPressed : null,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      alignment: Alignment.centerLeft,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: AppTextStyles.caption),
        Text(value.isEmpty ? '선택' : value, style: AppTextStyles.bodySmall),
      ],
    ),
  );
}
