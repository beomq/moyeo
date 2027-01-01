import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:moyeo/presentation/personal_history/quick_visit_controller.dart';
import 'package:moyeo/presentation/personal_history/quick_visit_state.dart';

class QuickVisitScreen extends ConsumerStatefulWidget {
  const QuickVisitScreen({
    super.key,
    this.visit,
    this.onPickDestinations,
    this.onSaved,
    this.onAddDateInformation,
  });

  final PersonalQuickCityVisit? visit;
  final PersonalHistoryDestinationPicker? onPickDestinations;
  final VoidCallback? onSaved;
  final ValueChanged<PersonalQuickCityVisit>? onAddDateInformation;

  @override
  ConsumerState<QuickVisitScreen> createState() => _QuickVisitScreenState();
}

class _QuickVisitScreenState extends ConsumerState<QuickVisitScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref
          .read(quickVisitControllerProvider.notifier)
          .initialize(widget.visit),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(quickVisitControllerProvider);
    final colors = AppColors.of(context);
    ref.listen<QuickVisitState>(quickVisitControllerProvider, (previous, next) {
      if (previous?.status != QuickVisitSaveStatus.success &&
          next.status == QuickVisitSaveStatus.success) {
        widget.onSaved?.call();
      }
    });
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text(widget.visit == null ? '빠르게 기록' : '빠른 기록 수정'),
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
                      widget.visit == null
                          ? '같은 여행에서 방문한 도시를 함께 선택해 주세요. 날짜는 나중에 추가할 수 있어요.'
                          : '이전 빠른 기록의 방문 횟수를 수정할 수 있어요.',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  Gaps.h20,
                  Text('방문 도시', style: AppTextStyles.titleMedium),
                  Gaps.h12,
                  if (state.rows.isEmpty)
                    AppCard(
                      child: Text(
                        '도시를 선택해 주세요. 국가는 도시에서 자동으로 기록돼요.',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ...state.rows.map(
                    (row) => Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                      child:
                          widget.visit == null
                              ? AppCard(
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
                                        row.destination.label,
                                        style: AppTextStyles.bodyMedium
                                            .copyWith(
                                              fontWeight: FontWeight.bold,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                              : _QuickRow(
                                row: row,
                                enabled: !state.isSubmitting,
                                onDecrease:
                                    () => ref
                                        .read(
                                          quickVisitControllerProvider.notifier,
                                        )
                                        .changeCount(
                                          row.destination.cityId!,
                                          -1,
                                        ),
                                onIncrease:
                                    () => ref
                                        .read(
                                          quickVisitControllerProvider.notifier,
                                        )
                                        .changeCount(
                                          row.destination.cityId!,
                                          1,
                                        ),
                              ),
                    ),
                  ),
                  if (widget.visit == null) ...[
                    Gaps.h4,
                    CustomButton.outlined(
                      text:
                          state.rows.isEmpty
                              ? '도시 선택'
                              : '도시 수정 · ${state.rows.length}개',
                      icon: Icons.add_location_alt_outlined,
                      enabled:
                          widget.onPickDestinations != null &&
                          !state.isSubmitting,
                      onPressed: _pick,
                    ),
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
                  if (widget.visit != null &&
                      widget.onAddDateInformation != null) ...[
                    Gaps.h24,
                    CustomButton.outlined(
                      text: '날짜 정보 추가',
                      icon: Icons.calendar_month_outlined,
                      onPressed:
                          () => widget.onAddDateInformation!(widget.visit!),
                    ),
                    Gaps.h8,
                    Text(
                      '빠른 기록 1회를 상세 여행으로 옮겨요.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        color: colors.textSecondary,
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
                          : widget.visit == null
                          ? '1개 여행으로 저장'
                          : '빠른 기록 저장',
                  enabled: state.rows.isNotEmpty,
                  isLoading: state.isSubmitting,
                  onPressed:
                      ref.read(quickVisitControllerProvider.notifier).save,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pick() async {
    final picker = widget.onPickDestinations;
    if (picker == null) return;
    final current = ref
        .read(quickVisitControllerProvider)
        .rows
        .map((row) => row.destination.toPickerSelection())
        .toList(growable: false);
    final selected = await picker(context, current);
    if (selected == null || !mounted) return;
    ref
        .read(quickVisitControllerProvider.notifier)
        .setDestinations(
          selected.map(PersonalHistoryDestinationSelection.fromPicker).toList(),
        );
  }
}

class _QuickRow extends StatelessWidget {
  const _QuickRow({
    required this.row,
    required this.enabled,
    required this.onDecrease,
    required this.onIncrease,
  });
  final QuickVisitDraftRow row;
  final bool enabled;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: AppSpacing.all16,
    child: Row(
      children: [
        Expanded(
          child: Text(
            row.destination.label,
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        IconButton(
          tooltip: '방문 횟수 줄이기',
          onPressed: enabled && row.visitCount > 1 ? onDecrease : null,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        Semantics(
          label: '방문 ${row.visitCount}회',
          child: Text('${row.visitCount}회', style: AppTextStyles.bodyMedium),
        ),
        IconButton(
          tooltip: '방문 횟수 늘리기',
          onPressed: enabled ? onIncrease : null,
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    ),
  );
}
