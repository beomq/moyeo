import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';

class PersonalHistoryScreen extends ConsumerWidget {
  const PersonalHistoryScreen({
    super.key,
    this.onAddManual,
    this.onOpenJourney,
    this.onOpenQuickVisit,
    this.onOrganizeLegacyQuickVisits,
  });

  final VoidCallback? onAddManual;
  final ValueChanged<PersonalVisitJourney>? onOpenJourney;
  final ValueChanged<PersonalQuickCityVisit>? onOpenQuickVisit;
  final VoidCallback? onOrganizeLegacyQuickVisits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(personalHistoryControllerProvider);
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: const Text('나의 방문 기록'),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: switch (state.status) {
          PersonalHistoryLoadStatus.loading => const Center(
            child: LoadingIndicator(message: '방문 기록을 불러오는 중...'),
          ),
          PersonalHistoryLoadStatus.error => AppErrorState(
            message: state.errorMessage ?? '방문 기록을 불러오지 못했어요.',
            onRetry: ref.read(personalHistoryControllerProvider.notifier).load,
          ),
          PersonalHistoryLoadStatus.data =>
            state.items.isEmpty && state.quickVisits.isEmpty
                ? AppEmptyState(
                  icon: Icons.public_rounded,
                  title: '아직 방문 기록이 없어요',
                  subtitle: '국가만 기억나도 과거 여행을 기록할 수 있어요.',
                  actionLabel: onAddManual == null ? null : '과거 여행 추가',
                  onAction: onAddManual,
                )
                : RefreshIndicator(
                  onRefresh:
                      ref.read(personalHistoryControllerProvider.notifier).load,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.s24,
                      AppSpacing.s16,
                      AppSpacing.s24,
                      AppSpacing.s32,
                    ),
                    itemCount:
                        state.items.length + state.quickVisits.length + 1,
                    separatorBuilder: (_, _) => Gaps.h12,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _HistoryHeader(
                          detailedCount: state.items.length,
                          quickCount: state.quickVisits.fold(
                            0,
                            (sum, visit) => sum + visit.undatedVisitCount,
                          ),
                          onAddManual: onAddManual,
                          onOrganizeLegacyQuickVisits:
                              state.quickVisits.isEmpty
                                  ? null
                                  : onOrganizeLegacyQuickVisits,
                        );
                      }
                      final quickIndex = index - 1;
                      if (quickIndex < state.quickVisits.length) {
                        final visit = state.quickVisits[quickIndex];
                        return _QuickHistoryCard(
                          visit: visit,
                          deleting: state.deletingJourneyId == visit.cityId,
                          onTap:
                              onOpenQuickVisit == null
                                  ? null
                                  : () => onOpenQuickVisit!(visit),
                          onDelete:
                              () => _confirmQuickDelete(context, ref, visit),
                        );
                      }
                      final item =
                          state.items[quickIndex - state.quickVisits.length];
                      return _HistoryCard(
                        item: item,
                        deleting: state.deletingJourneyId == item.journey.id,
                        onTap:
                            onOpenJourney == null
                                ? null
                                : () => onOpenJourney!(item.journey),
                        onDelete: () => _confirmDelete(context, ref, item),
                      );
                    },
                  ),
                ),
        },
      ),
    );
  }

  Future<void> _confirmQuickDelete(
    BuildContext context,
    WidgetRef ref,
    PersonalQuickCityVisit visit,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('빠른 기록 삭제'),
            content: Text(
              '${visit.cityName} 방문 ${visit.undatedVisitCount}회를 삭제할까요?',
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
    if (confirmed == true && context.mounted) {
      await ref
          .read(personalHistoryControllerProvider.notifier)
          .deleteQuick(visit.cityId);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    PersonalHistoryItem item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('방문 기록 삭제'),
            content: Text(
              item.journey.isImported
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
    if (confirmed != true || !context.mounted) return;
    final deleted = await ref
        .read(personalHistoryControllerProvider.notifier)
        .delete(item.journey.id);
    if (!context.mounted || deleted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('방문 기록을 삭제하지 못했어요.')));
  }
}

class _HistoryHeader extends StatelessWidget {
  const _HistoryHeader({
    required this.detailedCount,
    required this.quickCount,
    this.onAddManual,
    this.onOrganizeLegacyQuickVisits,
  });
  final int detailedCount;
  final int quickCount;
  final VoidCallback? onAddManual;
  final VoidCallback? onOrganizeLegacyQuickVisits;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '상세 여행 기록 $detailedCount개',
          style: AppTextStyles.titleLarge.copyWith(color: colors.textPrimary),
        ),
        Gaps.h4,
        Text(
          quickCount == 0
              ? '개인 방문 기록은 나에게만 보여요.'
              : '날짜 없는 빠른 기록 $quickCount회 · 나에게만 보여요.',
          style: AppTextStyles.bodySmall.copyWith(color: colors.textSecondary),
        ),
        if (onAddManual != null || onOrganizeLegacyQuickVisits != null)
          Gaps.h16,
        if (onAddManual != null)
          CustomButton.outlined(
            text: '과거 여행 기록 추가',
            icon: Icons.history_rounded,
            onPressed: onAddManual!,
          ),
        if (onOrganizeLegacyQuickVisits != null) ...[
          if (onAddManual != null) Gaps.h8,
          CustomButton.outlined(
            text: '이전 빠른 기록을 여행으로 정리',
            icon: Icons.auto_awesome_outlined,
            onPressed: onOrganizeLegacyQuickVisits!,
          ),
        ],
        Gaps.h8,
      ],
    );
  }
}

class _QuickHistoryCard extends StatelessWidget {
  const _QuickHistoryCard({
    required this.visit,
    required this.deleting,
    required this.onDelete,
    this.onTap,
  });
  final PersonalQuickCityVisit visit;
  final bool deleting;
  final VoidCallback onDelete;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppCard(
      padding: AppSpacing.all16,
      onTap: onTap,
      child: Row(
        children: [
          Icon(Icons.bolt_outlined, color: colors.primary),
          Gaps.w12,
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
                  '빠른 기록 · ${visit.undatedVisitCount}회 · 날짜 없음',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '빠른 기록 삭제',
            onPressed: deleting ? null : onDelete,
            icon:
                deleting
                    ? const SizedBox.square(
                      dimension: AppSpacing.s20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : Icon(Icons.delete_outline, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.item,
    required this.deleting,
    required this.onDelete,
    this.onTap,
  });
  final PersonalHistoryItem item;
  final bool deleting;
  final VoidCallback onDelete;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final labels = item.destinations.map(_destinationLabel).join(' · ');
    return AppCard(
      padding: AppSpacing.all16,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: context.primaryTint.fill,
              borderRadius: AppDecorations.borderMedium,
            ),
            child: Padding(
              padding: AppSpacing.all12,
              child: Icon(
                Icons.place_outlined,
                color: context.primaryTint.text,
              ),
            ),
          ),
          Gaps.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  labels.isEmpty ? '목적지 정보 없음' : labels,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Gaps.h4,
                Text(
                  _periodLabel(item.journey.period),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                if (item.journey.isImported) ...[
                  Gaps.h8,
                  Row(
                    children: [
                      Icon(Icons.lock_outline, size: 16, color: colors.primary),
                      Gaps.w4,
                      Text(
                        '여행에서 가져옴 · 읽기 전용',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: '방문 기록 삭제',
            onPressed: deleting ? null : onDelete,
            icon:
                deleting
                    ? const SizedBox.square(
                      dimension: AppSpacing.s20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : Icon(Icons.delete_outline, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

String _destinationLabel(PersonalVisitDestination destination) =>
    destination.cityName ?? destination.countryIso2;

String _periodLabel(PersonalVisitPeriod period) {
  if (period.precision == PersonalVisitDatePrecision.unknown) {
    return '기간 기억 안 남';
  }
  String date(DateTime value) => [
    value.year,
    if (period.precision != PersonalVisitDatePrecision.year)
      value.month.toString().padLeft(2, '0'),
    if (period.precision == PersonalVisitDatePrecision.day)
      value.day.toString().padLeft(2, '0'),
  ].join('.');
  final start = date(period.startDate!);
  final end = date(period.endDate!);
  return start == end ? start : '$start - $end';
}
