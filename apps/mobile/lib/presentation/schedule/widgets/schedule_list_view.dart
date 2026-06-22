import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';

class ScheduleListView extends StatelessWidget {
  final TripWorkspace workspace;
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
    required this.workspace,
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
  Widget build(BuildContext context) {
    if (selectedSchedules.isEmpty) {
      return _EmptyScheduleState(
        canAdd: false, // 모든 추가는 FAB로 처리하므로 인라인 버튼 제거
        onAdd: onAddSchedule,
        isWishlist: isWishlistSelected,
      );
    }

    if (isWishlistSelected) {
      return ListView.builder(
        key: PageStorageKey('wishlist_list_${workspace.trip.id}'),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.s16,
          AppSpacing.s16,
          AppSpacing.s16,
          96,
        ),
        itemCount: selectedSchedules.length,
        itemBuilder:
            (context, index) => ScheduleWishlistItemCard(
              workspace: workspace,
              item: selectedSchedules[index],
              index: index,
              currentUserId: currentUserId,
              onVote: onVoteOnWishlistPlace,
            ),
      );
    }

    return ListView.builder(
      key: PageStorageKey('schedule_list_${workspace.trip.id}_$selectedDate'),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s16,
        AppSpacing.s16,
        AppSpacing.s16,
        96,
      ),
      itemCount: selectedSchedules.length,
      itemBuilder:
          (context, index) => ScheduleTimelineItemCard(
            workspace: workspace,
            item: selectedSchedules[index],
            index: index,
            total: selectedSchedules.length,
            day: selectedDate,
            compact: false,
            isViewer: isViewer,
            allDaySchedules: selectedSchedules,
            currentUserId: currentUserId,
            onDelete: () => onDeleteSchedule(selectedSchedules[index]),
          ),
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
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: AppSpacing.s24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color:
                    isDark ? colors.border : const Color(0xFFF1F4FD),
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
              isWishlist ? '등록된 가고싶은 곳이 없습니다' : '등록된 일정이 없습니다',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: colors.textPrimary,
              ),
            ),
            Gaps.h6,
            Text(
              isWishlist ? '가고싶은 장소를 추가하고 투표를 시작해보세요.' : '첫 번째 일정을 추가해보세요.',
              style: TextStyle(
                fontSize: 12,
                color: colors.textSecondary,
              ),
            ),
            if (canAdd) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded),
                label: Text(isWishlist ? '가고싶은 곳 추가' : '일정 추가'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(140, 48),
                  backgroundColor: AppColors.primary,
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
