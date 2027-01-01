import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_period_picker.dart';
import 'package:moyeo/presentation/personal_history/personal_visit_precision_selector.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class ManualVisitScreen extends ConsumerStatefulWidget {
  const ManualVisitScreen({
    super.key,
    this.journey,
    this.journeyId,
    this.quickVisit,
    this.onPickDestinations,
    this.onSaved,
    this.onDeleted,
  });

  final PersonalVisitJourney? journey;
  final String? journeyId;
  final PersonalQuickCityVisit? quickVisit;
  final PersonalHistoryDestinationPicker? onPickDestinations;
  final VoidCallback? onSaved;
  final VoidCallback? onDeleted;

  @override
  ConsumerState<ManualVisitScreen> createState() => _ManualVisitScreenState();
}

class _ManualVisitScreenState extends ConsumerState<ManualVisitScreen> {
  PersonalVisitJourney? get _resolvedJourney =>
      widget.journey ??
      ref.read(manualVisitControllerProvider.notifier).journey;

  bool get _readOnly => _resolvedJourney?.isImported == true;
  bool get _isConversion => widget.quickVisit != null;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final controller = ref.read(manualVisitControllerProvider.notifier);
      if (widget.quickVisit != null) {
        controller.initializeQuick(widget.quickVisit!);
      } else {
        controller.initialize(widget.journey, journeyId: widget.journeyId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(manualVisitControllerProvider);
    final colors = AppColors.of(context);
    ref.listen<ManualVisitState>(manualVisitControllerProvider, (
      previous,
      next,
    ) {
      if (previous?.status != ManualVisitSaveStatus.success &&
          next.status == ManualVisitSaveStatus.success) {
        widget.onSaved?.call();
      }
    });

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text(
          _readOnly
              ? '가져온 방문 기록'
              : _isConversion
              ? '날짜 정보 추가'
              : _resolvedJourney == null
              ? '자세히 기록'
              : '상세 여행 수정',
        ),
        actions: [
          if (_resolvedJourney != null)
            IconButton(
              tooltip: '방문 기록 삭제',
              style: const ButtonStyle().withPressMark(context),
              onPressed: state.isSubmitting ? null : _delete,
              icon: Icon(Icons.delete_outline, color: colors.danger),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child:
            state.status == ManualVisitSaveStatus.loading
                ? const Center(
                  child: LoadingIndicator(message: '방문 기록을 준비하는 중...'),
                )
                : state.status == ManualVisitSaveStatus.error &&
                    state.destinations.isEmpty &&
                    (widget.journey != null || widget.journeyId != null)
                ? AppErrorState(
                  message: state.errorMessage ?? '방문 기록을 불러오지 못했어요.',
                  onRetry:
                      () => ref
                          .read(manualVisitControllerProvider.notifier)
                          .initialize(
                            widget.journey,
                            journeyId: widget.journeyId,
                          ),
                )
                : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.s24,
                          AppSpacing.s16,
                          AppSpacing.s24,
                          AppSpacing.s24,
                        ),
                        children: [
                          _PrivacyBanner(readOnly: _readOnly),
                          Gaps.h24,
                          _sectionTitle(context, '방문 목적지'),
                          Gaps.h12,
                          if (state.destinations.isEmpty)
                            AppCard(
                              padding: AppSpacing.all16,
                              child: Text(
                                '국가를 먼저 선택해 주세요. 도시는 선택 사항이에요.',
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            )
                          else
                            ...state.destinations.map(
                              (destination) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpacing.s8,
                                ),
                                child: AppCard(
                                  padding: AppSpacing.all16,
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.place_outlined,
                                        color: colors.primary,
                                      ),
                                      Gaps.w12,
                                      Expanded(
                                        child: Text(
                                          destination.label,
                                          style: AppTextStyles.bodyMedium
                                              .copyWith(
                                                fontWeight: FontWeight.bold,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (!_readOnly && !_isConversion) ...[
                            Gaps.h4,
                            CustomButton.outlined(
                              text:
                                  state.destinations.isEmpty
                                      ? '목적지 선택'
                                      : '목적지 수정 · ${state.destinations.length}개',
                              icon: Icons.add_location_alt_outlined,
                              enabled: widget.onPickDestinations != null,
                              onPressed: _pickDestinations,
                            ),
                            if (widget.onPickDestinations == null) ...[
                              Gaps.h8,
                              Text(
                                '국가·도시 선택 화면을 연결해 주세요.',
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ],
                          Gaps.h24,
                          _sectionTitle(context, '전체 여행 기간'),
                          Gaps.h12,
                          if (_readOnly)
                            AppCard(
                              padding: AppSpacing.all16,
                              child: Text(
                                _displayPeriod(_resolvedJourney!.period),
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            )
                          else ...[
                            PersonalVisitPrecisionSelector(
                              value: state.precision,
                              keyPrefix: 'visit-precision',
                              enabled: !state.isSubmitting,
                              onChanged:
                                  ref
                                      .read(
                                        manualVisitControllerProvider.notifier,
                                      )
                                      .setPrecision,
                            ),
                            if (state.precision ==
                                PersonalVisitDatePrecision.unknown) ...[
                              Gaps.h8,
                              Text(
                                '기존 기록에 날짜 정보가 없어요. 단위를 선택해 날짜를 추가할 수 있어요.',
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                            if (state.precision !=
                                PersonalVisitDatePrecision.unknown) ...[
                              Gaps.h12,
                              Row(
                                children: [
                                  Expanded(
                                    child: _PeriodPickerButton(
                                      key: const ValueKey('visit-start'),
                                      label: '시작',
                                      value: state.startInput,
                                      enabled: !state.isSubmitting,
                                      onPressed: () => _pickDate(start: true),
                                    ),
                                  ),
                                  Gaps.w12,
                                  Expanded(
                                    child: _PeriodPickerButton(
                                      key: const ValueKey('visit-end'),
                                      label: '종료',
                                      value: state.endInput,
                                      enabled: !state.isSubmitting,
                                      onPressed: () => _pickDate(start: false),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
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
                          if (state.status ==
                              ManualVisitSaveStatus.duplicate) ...[
                            Gaps.h16,
                            _DuplicateWarning(
                              onCancel:
                                  ref
                                      .read(
                                        manualVisitControllerProvider.notifier,
                                      )
                                      .dismissDuplicate,
                              onAddAnyway: () => _save(addAnyway: true),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!_readOnly)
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
                                    : _isConversion
                                    ? '상세 여행으로 전환'
                                    : '방문 기록 저장',
                            isLoading: state.isSubmitting,
                            enabled:
                                state.status != ManualVisitSaveStatus.duplicate,
                            onPressed: _save,
                          ),
                        ),
                      ),
                  ],
                ),
      ),
    );
  }

  Future<void> _pickDate({required bool start}) async {
    final state = ref.read(manualVisitControllerProvider);
    final raw = start ? state.startInput : state.endInput;
    final parsed = DateTime.tryParse(
      raw.length == 4
          ? '$raw-01-01'
          : raw.length == 7
          ? '$raw-01'
          : raw,
    );
    final chosen = await pickPersonalVisitPeriodPart(
      context,
      precision: state.precision,
      initial: parsed,
      today: DateTime.now(),
      label: start ? '시작 기간' : '종료 기간',
    );
    if (chosen == null || !mounted) return;
    final value = switch (state.precision) {
      PersonalVisitDatePrecision.day => _formatPickerDay(chosen),
      PersonalVisitDatePrecision.month =>
        '${chosen.year.toString().padLeft(4, '0')}-${chosen.month.toString().padLeft(2, '0')}',
      PersonalVisitDatePrecision.year => chosen.year.toString(),
      PersonalVisitDatePrecision.unknown => '',
    };
    final controller = ref.read(manualVisitControllerProvider.notifier);
    if (start) {
      controller.setStartInput(value);
    } else {
      controller.setEndInput(value);
    }
  }

  Future<void> _pickDestinations() async {
    final current = ref
        .read(manualVisitControllerProvider)
        .destinations
        .map((item) => item.toPickerSelection())
        .toList(growable: false);
    final picker = widget.onPickDestinations;
    if (picker == null) return;
    final selected = await picker(context, current);
    if (selected != null && mounted) {
      ref
          .read(manualVisitControllerProvider.notifier)
          .setDestinations(
            selected
                .map(PersonalHistoryDestinationSelection.fromPicker)
                .toList(growable: false),
          );
    }
  }

  Future<void> _save({bool addAnyway = false}) async {
    await ref
        .read(manualVisitControllerProvider.notifier)
        .save(addAnyway: addAnyway);
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('방문 기록 삭제'),
            content: Text(
              _readOnly
                  ? '가져온 기록을 삭제할까요? 원본 여행에는 영향을 주지 않아요.'
                  : '이 방문 기록을 삭제할까요?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('취소'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(
                  '삭제',
                  style: TextStyle(color: AppColors.of(dialogContext).danger),
                ),
              ),
            ],
          ),
    );
    if (confirmed != true) return;
    final deleted =
        await ref.read(manualVisitControllerProvider.notifier).deleteCurrent();
    if (deleted && mounted) widget.onDeleted?.call();
  }
}

class _PeriodPickerButton extends StatelessWidget {
  const _PeriodPickerButton({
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
        Text(value.isEmpty ? '선택' : value, style: AppTextStyles.bodyMedium),
      ],
    ),
  );
}

class _PrivacyBanner extends StatelessWidget {
  const _PrivacyBanner({required this.readOnly});
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppCard(
      color: colors.infoLight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            readOnly ? Icons.lock_outline : Icons.history,
            color: colors.primary,
          ),
          Gaps.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  readOnly ? '가져온 기록은 읽기 전용이에요' : '모여 없이 다녀온 여행도 기록해요',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Gaps.h4,
                Text(
                  readOnly
                      ? '원본 여행이 삭제되어도 이 기록은 그대로 남아요.'
                      : '개인 방문 기록으로만 저장되며 공유 여행을 만들지 않아요.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DuplicateWarning extends StatelessWidget {
  const _DuplicateWarning({required this.onCancel, required this.onAddAnyway});
  final VoidCallback onCancel;
  final VoidCallback onAddAnyway;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppCard(
      color: colors.warningLight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '같은 기간과 목적지의 기록이 있어요',
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          Gaps.h4,
          Text(
            '별개의 여행이 맞을 때만 추가해 주세요.',
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
          Gaps.h12,
          Row(
            children: [
              Expanded(
                child: CustomButton.outlined(
                  text: '취소',
                  size: ButtonSize.medium,
                  onPressed: onCancel,
                ),
              ),
              Gaps.w8,
              Expanded(
                child: CustomButton(
                  text: '그래도 추가',
                  size: ButtonSize.medium,
                  onPressed: onAddAnyway,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _sectionTitle(BuildContext context, String label) => Text(
  label,
  style: AppTextStyles.titleMedium.copyWith(
    color: AppColors.of(context).textPrimary,
  ),
);

String _formatPickerDay(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

String _inputDate(PersonalVisitPeriod? period, bool start) {
  if (period == null ||
      period.precision == PersonalVisitDatePrecision.unknown) {
    return '';
  }
  final value = start ? period.startDate! : period.endDate!;
  return switch (period.precision) {
    PersonalVisitDatePrecision.day =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}',
    PersonalVisitDatePrecision.month =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}',
    PersonalVisitDatePrecision.year => value.year.toString(),
    PersonalVisitDatePrecision.unknown => '',
  };
}

String _displayPeriod(PersonalVisitPeriod period) {
  if (period.precision == PersonalVisitDatePrecision.unknown) {
    return '기간 기억 안 남';
  }
  final start = _inputDate(period, true);
  final end = _inputDate(period, false);
  return '$start - $end';
}
