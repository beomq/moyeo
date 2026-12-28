import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/presentation/workspace/viewmodels/public_expense_totals.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_route_button.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

class ScheduleListView extends ConsumerWidget {
  final WorkspaceMemo memo;
  final List<ScheduleItem> selectedSchedules;
  final bool isWishlistSelected;
  final String selectedDate;
  final bool isViewer;
  final String? currentUserId;
  final VoidCallback onAddSchedule;
  final Future<void> Function(ScheduleItem) onDeleteSchedule;
  final Future<void> Function(String, bool) onVoteOnWishlistPlace;

  const ScheduleListView({
    super.key,
    required this.memo,
    required this.selectedSchedules,
    required this.isWishlistSelected,
    required this.selectedDate,
    required this.isViewer,
    this.currentUserId,
    required this.onAddSchedule,
    required this.onDeleteSchedule,
    required this.onVoteOnWishlistPlace,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (selectedSchedules.isEmpty) {
      return _EmptyScheduleState(
        canAdd: false, // 모든 추가는 FAB로 처리하므로 인라인 버튼 제거
        onAdd: onAddSchedule,
        isWishlist: isWishlistSelected,
      );
    }

    if (isWishlistSelected) {
      return ListView.builder(
        key: PageStorageKey('wishlist_list_${memo.workspace.trip.id}'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s16,
          AppSpacing.s16,
          AppSpacing.s16,
          96,
        ),
        itemCount: selectedSchedules.length,
        itemBuilder:
            (context, index) => ScheduleWishlistItemCard(
              memo: memo,
              item: selectedSchedules[index],
              index: index,
              currentUserId: currentUserId,
              onVote: onVoteOnWishlistPlace,
            ),
      );
    }

    final totals = ref.watch(
      publicExpenseTotalsProvider(memo.workspace.trip.id),
    );
    final outside = selectedDate == outsideScheduleDateKey;
    return ListView.builder(
      key: PageStorageKey(
        'schedule_list_${memo.workspace.trip.id}_$selectedDate',
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s16,
        AppSpacing.s16,
        AppSpacing.s16,
        96,
      ),
      // 기간 밖 목록은 서로 다른 날의 장소를 한 경로로 잇지 않는다.
      itemCount: selectedSchedules.length + (outside ? 0 : 1),
      itemBuilder: (context, index) {
        if (index == selectedSchedules.length) {
          return ScheduleRouteButton(
            stops: [
              for (final item in selectedSchedules)
                (title: item.title, place: memo.placeFor(item.placeId)),
            ],
          );
        }
        final item = selectedSchedules[index];
        final card = ScheduleTimelineItemCard(
          memo: memo,
          item: item,
          expenseSummary:
              totals == null ? '경비는 상세에서 확인' : totals.principal(item.id),
          index: outside ? 0 : index,
          total: outside ? 1 : selectedSchedules.length,
          day: scheduleDateKey(item),
          compact: false,
          isViewer: isViewer,
          allDaySchedules: outside ? [item] : selectedSchedules,
          currentUserId: currentUserId,
          onDelete: () => onDeleteSchedule(item),
        );
        if (!outside) return card;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(scheduleFullDateLabel(item), style: AppTextStyles.bodySmall),
            Gaps.h8,
            card,
          ],
        );
      },
    );
  }
}

class _EmptyScheduleState extends StatelessWidget {
  final bool canAdd;
  final VoidCallback onAdd;
  final bool isWishlist;

  const _EmptyScheduleState({
    required this.canAdd,
    required this.onAdd,
    this.isWishlist = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isDark ? colors.border : colors.primaryLight,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Icon(
                isWishlist
                    ? Icons.favorite_outline
                    : Icons.calendar_today_outlined,
                color: AppColors.primary,
              ),
            ),
            Gaps.h16,
            Text(
              isWishlist ? '등록된 가고 싶은 곳이 없습니다' : '등록된 일정이 없습니다',
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Gaps.h6,
            Text(
              isWishlist ? '가고 싶은 장소를 추가하고 투표를 시작해보세요.' : '첫 번째 일정을 추가해보세요.',
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
            if (canAdd) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded),
                label: Text(isWishlist ? '가고 싶은 곳 추가' : '일정 추가'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(140, 48),
                  backgroundColor: colors.buttonBackground,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppDecorations.borderMedium,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
