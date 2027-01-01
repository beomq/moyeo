import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class ConfirmTripVisitScreen extends ConsumerWidget {
  const ConfirmTripVisitScreen({
    super.key,
    required this.tripId,
    this.onImported,
  });

  final String tripId;
  final VoidCallback? onImported;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = confirmTripVisitControllerProvider(tripId);
    final state = ref.watch(provider);
    final colors = AppColors.of(context);
    ref.listen<ConfirmTripVisitState>(provider, (previous, next) {
      if (previous?.status != ConfirmTripVisitStatus.success &&
          next.status == ConfirmTripVisitStatus.success) {
        onImported?.call();
      }
    });
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: const Text('방문 기록 가져오기'),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: switch (state.status) {
          ConfirmTripVisitStatus.loading => const Center(
            child: LoadingIndicator(message: '참석한 방문지를 확인하는 중...'),
          ),
          ConfirmTripVisitStatus.error when state.stops.isEmpty =>
            AppErrorState(
              message: state.errorMessage ?? '여행 방문지를 불러오지 못했어요.',
              onRetry: ref.read(provider.notifier).load,
            ),
          _ =>
            state.stops.isEmpty
                ? AppEmptyState(
                  icon: Icons.how_to_reg_outlined,
                  title: '가져올 수 있는 방문지가 없어요',
                  subtitle: '방문 구간의 참석 여부를 먼저 확인해 주세요.',
                )
                : Column(
                  children: [
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.s24,
                          AppSpacing.s16,
                          AppSpacing.s24,
                          AppSpacing.s24,
                        ),
                        itemCount: state.stops.length + 1,
                        separatorBuilder: (_, _) => Gaps.h12,
                        itemBuilder: (context, index) {
                          if (index == 0) return const _ImportExplanation();
                          final item = state.stops[index - 1];
                          return _StopSelectionCard(
                            item: item,
                            onChanged:
                                (selected) => ref
                                    .read(provider.notifier)
                                    .toggle(item.stop.id, selected),
                          );
                        },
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (state.errorMessage != null) ...[
                              Text(
                                state.errorMessage!,
                                textAlign: TextAlign.center,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: colors.danger,
                                ),
                              ),
                              Gaps.h8,
                            ],
                            CustomButton(
                              text:
                                  state.isSubmitting
                                      ? '가져오는 중'
                                      : '${state.selectedStopIds.length}개 방문지 가져오기',
                              isLoading: state.isSubmitting,
                              enabled: state.selectedStopIds.isNotEmpty,
                              onPressed:
                                  ref.read(provider.notifier).importSelected,
                            ),
                          ],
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

class _ImportExplanation extends StatelessWidget {
  const _ImportExplanation();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppCard(
      color: colors.infoLight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.verified_user_outlined, color: colors.primary),
          Gaps.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '내가 실제로 방문한 구간만 선택해요',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Gaps.h4,
                Text(
                  '참석으로 확인한 체류 구간만 선택할 수 있어요. 예정·경유 구간은 가져오지 않아요.',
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

class _StopSelectionCard extends StatelessWidget {
  const _StopSelectionCard({required this.item, required this.onChanged});
  final ConfirmTripStopItem item;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reason = _ineligibleReason(item);
    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s8,
      ),
      child: CheckboxListTile(
        overlayColor: PressMark.none,
        contentPadding: EdgeInsets.zero,
        value: item.selected,
        onChanged:
            item.isEligible ? (value) => onChanged(value ?? false) : null,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(
          _stopLabel(item.stop),
          style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          reason ?? _dateLabel(item.stop),
          style: AppTextStyles.bodySmall.copyWith(
            color: reason == null ? colors.textSecondary : colors.warning,
          ),
        ),
      ),
    );
  }
}

String _stopLabel(TripStop stop) =>
    stop.destination?.cityName ?? stop.destination?.countryIso2 ?? '방문지';

String _dateLabel(TripStop stop) {
  if (stop.localStartDate == null && stop.localEndDate == null) return '날짜 미정';
  return '${stop.localStartDate ?? '미정'} - ${stop.localEndDate ?? '미정'}';
}

String? _ineligibleReason(ConfirmTripStopItem item) {
  if (item.stop.visitKind != 'visited') return '경유 구간은 가져올 수 없어요';
  if (!item.isAttending) return '내 참석 상태가 확인되지 않았어요';
  return null;
}
