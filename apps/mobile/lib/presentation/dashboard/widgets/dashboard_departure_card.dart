import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/trip_timing.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_phase_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/whole_word_text.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

/// 여행 전: 남은 날과 아직 빈 일정.
class DashboardDepartureCard extends StatelessWidget {
  const DashboardDepartureCard({
    super.key,
    required this.workspace,
    required this.daysUntilStart,
    this.onViewAllSchedules,
  });

  final TripWorkspace workspace;
  final int daysUntilStart;
  final VoidCallback? onViewAllSchedules;

  String get _departure {
    if (daysUntilStart == 1) return '내일 떠나요';
    final start = calendarDay(workspace.trip.startDate)!;
    return '${start.month}월 ${start.day}일에 떠나요';
  }

  String get _plan {
    final dates = [
      for (final schedule in workspace.schedules)
        if (schedule.status == 'confirmed') scheduleDateKey(schedule),
    ];
    if (dates.isEmpty) return '아직 일정이 없어요';
    final emptyDays =
        getTripDays(
          workspace.trip.startDate,
          workspace.trip.endDate,
          limit: null,
        ).where((day) => !dates.contains(dateKey(day))).length;
    return switch (emptyDays) {
      0 => '일정 ${dates.length}곳 보기',
      1 => '일정 ${dates.length}곳, 하루는 비어 있어요',
      _ => '일정 ${dates.length}곳, ${_days(emptyDays)}은 비어 있어요',
    };
  }

  @override
  Widget build(BuildContext context) => DashboardPhaseCard(
    title: '출발 준비',
    children: [
      DashboardPhaseHighlight(
        leading: Icon(
          Icons.flight_takeoff,
          size: 28,
          color: context.colors.primary,
        ),
        children: [
          Text('출발까지', style: DashboardPhaseHighlight.captionStyle(context)),
          Gaps.h2,
          WholeWordText(
            '${_days(daysUntilStart)} 남았어요',
            style: DashboardPhaseHighlight.valueStyle(context),
          ),
          Gaps.h2,
          WholeWordText(
            _departure,
            style: DashboardPhaseHighlight.detailStyle(context),
          ),
        ],
      ),
      DashboardPhaseAction(label: _plan, onTap: onViewAllSchedules),
    ],
  );
}

/// 하루, 이틀 다음부터는 숫자로 센다.
String _days(int count) => switch (count) {
  1 => '하루',
  2 => '이틀',
  _ => '$count일',
};
