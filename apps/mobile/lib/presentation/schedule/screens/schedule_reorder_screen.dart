import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class _ReorderListItem {
  final bool isHeader;
  final String dayKey;
  final ScheduleItem? schedule;

  const _ReorderListItem.header({required this.dayKey})
    : isHeader = true,
      schedule = null;

  const _ReorderListItem.schedule({
    required this.schedule,
    required this.dayKey,
  }) : isHeader = false;
}

/// 일정 순서 변경 전용 화면.
///
/// 부모의 NestedScrollView + SliverAppBar(collapsing) 안에서는
/// ReorderableListView 드래그가 외부 스크롤에 먹혀 동작하지 않으므로,
/// collapsing 헤더가 없는 단순 Scaffold 화면으로 분리한다.
class ScheduleReorderScreen extends ConsumerWidget {
  final String tripId;
  final String tripStartDate;
  final String tripEndDate;

  const ScheduleReorderScreen({
    super.key,
    required this.tripId,
    required this.tripStartDate,
    required this.tripEndDate,
  });

  // 여행 전체 날짜를 (날짜키)순으로 생성한다.
  List<String> _allDayKeys() {
    return getTripDays(tripStartDate, tripEndDate).map(dateKey).toList();
  }

  // confirmed 항목을 (날짜키, sortOrder)순으로 정렬하고,
  // 여행 전체 날짜별로 고정 헤더를 삽입한다. 일정이 없는 날짜도 헤더는 표시.
  List<_ReorderListItem> _flatList(List<ScheduleItem> schedules) {
    final confirmed =
        schedules.where((item) => item.status == 'confirmed').toList()
          ..sort(compareSchedules);

    final schedulesByDay = <String, List<ScheduleItem>>{};
    for (final item in confirmed) {
      final dayKey = scheduleDateKey(item, tripStartDate);
      schedulesByDay.putIfAbsent(dayKey, () => []).add(item);
    }

    final tripDays = _allDayKeys();
    final extraDays =
        schedulesByDay.keys
            .where(
              (day) => !tripDays.contains(day) && day != undatedScheduleDateKey,
            )
            .toList()
          ..sort();
    final visibleDays = [
      ...tripDays,
      ...extraDays,
      if (schedulesByDay.containsKey(undatedScheduleDateKey))
        undatedScheduleDateKey,
    ];
    final List<_ReorderListItem> result = [];
    for (final dayKey in visibleDays) {
      result.add(_ReorderListItem.header(dayKey: dayKey));
      for (final item in schedulesByDay[dayKey] ?? const <ScheduleItem>[]) {
        result.add(_ReorderListItem.schedule(schedule: item, dayKey: dayKey));
      }
    }
    return result;
  }

  // 드롭 위치에서 목표 날짜와 해당 날짜 내 삽입 위치를 계산한다.
  ({String targetDayKey, int targetPosition}) _dropTarget(
    List<_ReorderListItem> items,
    int oldIndex,
    int newIndex,
  ) {
    // 목표 날짜: newIndex 바로 앞 헤더
    String targetDayKey = '';
    for (var i = newIndex - 1; i >= 0; i--) {
      if (items[i].isHeader) {
        targetDayKey = items[i].dayKey;
        break;
      }
    }
    if (targetDayKey.isEmpty) {
      targetDayKey = items.firstWhere((item) => item.isHeader).dayKey;
    }

    // 목표 날짜 내 삽입 위치 계산 (드래그 항목 제거 후 기준)
    var targetPosition = 0;
    var inTargetDay = false;
    final movedItem = items[oldIndex];
    final movedFromTargetDay =
        !movedItem.isHeader && movedItem.dayKey == targetDayKey;

    for (var i = 0; i < newIndex && i < items.length; i++) {
      if (items[i].isHeader) {
        inTargetDay = items[i].dayKey == targetDayKey;
      } else if (inTargetDay) {
        targetPosition++;
      }
    }

    if (movedFromTargetDay && oldIndex < newIndex) {
      targetPosition--;
    }

    return (targetDayKey: targetDayKey, targetPosition: targetPosition);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final schedules = ref.watch(tripScheduleViewModelProvider(tripId));
    final controller = ref.read(tripScheduleViewModelProvider(tripId).notifier);
    final saving = controller.saving;
    final flatList = _flatList(schedules);

    void close() {
      if (!controller.saving) Navigator.of(context).pop();
    }

    return PopScope(
      canPop: !saving,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.surface,
          foregroundColor: colors.textPrimary,
          elevation: 0,
          title: Text(
            '일정 순서 변경',
            style: AppTextStyles.titleMedium.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: saving ? null : close,
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : close,
              child: Text(
                saving ? '저장 중' : '완료',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colors.primary,
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child:
              flatList.isEmpty
                  ? Center(
                    child: Text(
                      '확정된 일정이 없어요.',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: colors.textLight,
                      ),
                    ),
                  )
                  : ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.s16,
                      AppSpacing.s8,
                      AppSpacing.s16,
                      AppSpacing.s24,
                    ),
                    buildDefaultDragHandles: false,
                    itemCount: flatList.length,
                    onReorder: (oldIndex, newIndex) async {
                      if (controller.saving || oldIndex == newIndex) return;
                      final movedItem = flatList[oldIndex];
                      final schedule = movedItem.schedule;
                      if (schedule == null) return;

                      final target = _dropTarget(flatList, oldIndex, newIndex);
                      final message = await controller.reorderToDay(
                        scheduleId: schedule.id,
                        targetDayKey: target.targetDayKey,
                        targetPosition: target.targetPosition,
                        tripStartDate: tripStartDate,
                      );
                      if (context.mounted && message != null) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(message)));
                      }
                    },
                    proxyDecorator: (child, index, animation) {
                      return AnimatedBuilder(
                        animation: animation,
                        builder: (context, child) {
                          return Material(
                            elevation: 0,
                            color: Colors.transparent,
                            shadowColor: Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            clipBehavior: Clip.antiAlias,
                            child: child,
                          );
                        },
                        child: child,
                      );
                    },
                    itemBuilder: (context, index) {
                      final item = flatList[index];
                      if (item.isHeader) {
                        return _DayHeaderRow(
                          key: ValueKey('header_${item.dayKey}'),
                          dayKey: item.dayKey,
                        );
                      }
                      final schedule = item.schedule!;
                      return _ReorderRow(
                        key: ValueKey(schedule.id),
                        index: index,
                        item: schedule,
                        enabled: !saving,
                      );
                    },
                  ),
        ),
      ),
    );
  }
}

/// 날짜 구분 헤더: 드래그 대상이 아니다.
class _DayHeaderRow extends StatelessWidget {
  final String dayKey;

  const _DayHeaderRow({super.key, required this.dayKey});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    String label;
    if (dayKey == undatedScheduleDateKey) {
      label = '날짜 미정';
    } else {
      try {
        final local = DateTime.parse(dayKey);
        label = '${local.month}/${local.day} (${weekdayKo(local)})';
      } catch (_) {
        label = dayKey;
      }
    }

    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, AppSpacing.s10, 0, AppSpacing.s8),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// 순서 변경 리스트의 단일 행: 간결한 항목 카드 + 드래그 핸들.
class _ReorderRow extends StatelessWidget {
  final int index;
  final ScheduleItem item;
  final bool enabled;

  const _ReorderRow({
    super.key,
    required this.index,
    required this.item,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final time = scheduleTimeLabel(item);

    return Container(
      margin: EdgeInsets.only(bottom: AppSpacing.s8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: TouchArea(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s14,
          vertical: AppSpacing.s12,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (time.isNotEmpty) ...[
                    Text(
                      time,
                      style: AppTextStyles.caption.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
                    Gaps.h4,
                  ],
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            // 핸들만 드래그 시작 — 본문 터치는 스크롤로 동작한다.
            TouchTarget(
              child: ReorderableDragStartListener(
                index: index,
                enabled: enabled,
                child: Padding(
                  padding: const EdgeInsets.only(left: AppSpacing.s8),
                  child: Icon(Icons.drag_handle, color: colors.textSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
