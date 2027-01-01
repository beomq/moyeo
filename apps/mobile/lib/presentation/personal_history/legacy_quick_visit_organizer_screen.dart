import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/personal_history/legacy_quick_visit_organizer_controller.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class LegacyQuickVisitOrganizerScreen extends ConsumerWidget {
  const LegacyQuickVisitOrganizerScreen({super.key, this.onSaved});

  final VoidCallback? onSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(legacyQuickVisitOrganizerControllerProvider);
    final colors = AppColors.of(context);
    ref.listen<LegacyQuickVisitOrganizerState>(
      legacyQuickVisitOrganizerControllerProvider,
      (previous, next) {
        if (previous?.status != LegacyQuickVisitOrganizerStatus.success &&
            next.status == LegacyQuickVisitOrganizerStatus.success) {
          onSaved?.call();
        }
      },
    );

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: const Text('이전 빠른 기록 정리'),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: switch (state.status) {
          LegacyQuickVisitOrganizerStatus.loading => const Center(
            child: LoadingIndicator(message: '빠른 기록을 불러오는 중...'),
          ),
          LegacyQuickVisitOrganizerStatus.error when state.visits.isEmpty =>
            AppErrorState(
              message: state.message ?? '빠른 기록을 불러오지 못했어요.',
              onRetry:
                  ref
                      .read(
                        legacyQuickVisitOrganizerControllerProvider.notifier,
                      )
                      .load,
            ),
          _ when state.visits.isEmpty => AppEmptyState(
            icon: Icons.check_circle_outline,
            title: '정리할 빠른 기록이 없어요',
            subtitle: '모든 빠른 기록이 여행으로 정리되었어요.',
          ),
          _ => Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.s24),
                  children: [
                    AppCard(
                      color: colors.infoLight,
                      child: Text(
                        '같은 여행에서 방문한 도시를 함께 선택해 주세요. 도시마다 1회만 이번 여행으로 옮기며, 남은 횟수는 나중에 다시 정리할 수 있어요. 날짜도 여행 수정에서 나중에 추가할 수 있어요.',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    Gaps.h20,
                    Text('같은 여행의 도시', style: AppTextStyles.titleMedium),
                    Gaps.h12,
                    ...state.visits.map((visit) {
                      final selected = state.selectedCityIds.contains(
                        visit.cityId,
                      );
                      final remaining =
                          visit.undatedVisitCount - (selected ? 1 : 0);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                        child: AppCard(
                          padding: AppSpacing.all12,
                          onTap:
                              state.isSubmitting
                                  ? null
                                  : () => ref
                                      .read(
                                        legacyQuickVisitOrganizerControllerProvider
                                            .notifier,
                                      )
                                      .toggle(visit.cityId),
                          child: Row(
                            children: [
                              Checkbox(
                                overlayColor: PressMark.none,
                                value: selected,
                                onChanged:
                                    state.isSubmitting
                                        ? null
                                        : (_) => ref
                                            .read(
                                              legacyQuickVisitOrganizerControllerProvider
                                                  .notifier,
                                            )
                                            .toggle(visit.cityId),
                              ),
                              Gaps.w8,
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      visit.cityName,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Gaps.h4,
                                    Text(
                                      selected
                                          ? '1회 선택 · 정리 후 $remaining회 남음'
                                          : '${visit.undatedVisitCount}회 남음',
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    if (state.message != null) ...[
                      Gaps.h12,
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          state.message!,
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
                    text: state.isSubmitting ? '정리 중' : '선택한 도시를 1개 여행으로 정리',
                    enabled: state.selectedCityIds.isNotEmpty,
                    isLoading: state.isSubmitting,
                    onPressed:
                        ref
                            .read(
                              legacyQuickVisitOrganizerControllerProvider
                                  .notifier,
                            )
                            .save,
                  ),
                ),
              ),
            ],
          ),
        },
      ),
    );
  }
}
