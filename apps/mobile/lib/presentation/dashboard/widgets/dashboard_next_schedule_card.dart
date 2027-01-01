import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/today_schedule_projection.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_phase_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/today_schedule_rows.dart';
import 'package:moyeo/presentation/dashboard/widgets/whole_word_text.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_route_button.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_text_extent.dart';

/// 여행 중: 다음에 갈 곳을 크게, 그 뒤에 갈 곳을 한 줄씩. 오늘 일정을 모두 보는
/// 목록은 그 자리에서 펼친다.
class DashboardNextScheduleCard extends StatefulWidget {
  const DashboardNextScheduleCard({
    super.key,
    required this.workspace,
    required this.today,
    required this.now,
    this.onViewAllSchedules,
  });

  final TripWorkspace workspace;

  /// 비어 있지 않은 오늘 일정. 앱의 일정 순서를 따른다.
  final List<TodayScheduleEntry> today;
  final DateTime now;
  final VoidCallback? onViewAllSchedules;

  @override
  State<DashboardNextScheduleCard> createState() =>
      _DashboardNextScheduleCardState();
}

class _DashboardNextScheduleCardState extends State<DashboardNextScheduleCard> {
  /// 접었을 때 다음 일정까지 합쳐 보여 주는 곳 수.
  static const _foldedLimit = 5;

  bool _expanded = false;
  bool _leaving = false;

  /// 상세나 지도가 열리는 동안 한 번 더 눌러도 두 번 열지 않는다.
  Future<void> _leave(Future<void> Function() open) async {
    if (_leaving) return;
    _leaving = true;
    try {
      await open();
    } finally {
      _leaving = false;
    }
  }

  Future<void> _route(Place place) =>
      _leave(() => ScheduleRouteButton.open(context, [place]));

  @override
  Widget build(BuildContext context) {
    final today = widget.today;
    // 앱의 순서는 넣은 순서일 수 있어서 접은 카드는 시작하는 순서로 놓는다.
    final inOrder = inStartOrder(today);
    final ahead = [
      for (final entry in inOrder)
        if (entry.isAhead(widget.now)) entry,
    ];
    final next = ahead.firstOrNull;
    final place =
        next == null ? null : placeFor(widget.workspace, next.schedule);
    final rows = (next == null ? inOrder : ahead)
        .take(_foldedLimit)
        .skip(next == null ? 0 : 1);

    return DashboardPhaseCard(
      title:
          _expanded
              ? '오늘 일정'
              : next == null
              ? '오늘 다녀온 곳'
              : '다음 일정',
      onViewAllSchedules: widget.onViewAllSchedules,
      children: [
        if (_expanded)
          TodayScheduleRows(
            workspace: widget.workspace,
            entries: today,
            dayLabel: _dayLabel,
          )
        else ...[
          if (next != null) ...[
            DashboardPhaseHighlight(
              onTap:
                  () => _leave(
                    () => context.push<void>(
                      '/trips/${widget.workspace.trip.id}/schedule/${next.schedule.id}',
                    ),
                  ),
              leading: TodaySchedulePhoto(
                workspace: widget.workspace,
                schedule: next.schedule,
              ),
              children: [_NextSchedule(entry: next, place: place)],
            ),
            if (place != null && ScheduleRouteButton.onMap(place)) ...[
              Gaps.h8,
              Semantics(
                container: true,
                button: true,
                label: '${place.name} 길찾기',
                onTap: () => _route(place),
                child: ExcludeSemantics(
                  child: CustomButton(
                    text: '길찾기',
                    icon: Icons.directions_outlined,
                    size: ButtonSize.medium,
                    onPressed: () => _route(place),
                  ),
                ),
              ),
              Gaps.h4,
            ],
          ],
          for (final entry in rows) _LaterSchedule(entry: entry),
          if (rows.isNotEmpty)
            Divider(height: 1, thickness: 1, color: context.colors.border),
        ],
        DashboardPhaseAction(
          label:
              _expanded
                  ? '오늘 일정 접기'
                  : today.length == 1
                  ? '오늘 일정 자세히 보기'
                  : '오늘 일정 ${today.length}개 자세히 보기',
          expanded: _expanded,
          onTap: () => setState(() => _expanded = !_expanded),
        ),
      ],
    );
  }
}

String _dayLabel(int day) => '$day일 차';

class _NextSchedule extends StatelessWidget {
  const _NextSchedule({required this.entry, this.place});

  final TodayScheduleEntry entry;
  final Place? place;

  @override
  Widget build(BuildContext context) {
    final dayStyle = DashboardPhaseHighlight.captionStyle(context);
    final timeStyle = DashboardPhaseHighlight.valueStyle(context);
    final titleStyle = AppTextStyles.bodyMedium.copyWith(
      fontWeight: FontWeight.bold,
      color: context.colors.textPrimary,
    );
    final name = entry.schedule.title;
    final time = Text(entry.timeLabel, style: timeStyle);
    final dayNumber = entry.dayNumber;
    final day =
        dayNumber == null ? null : Text(_dayLabel(dayNumber), style: dayStyle);
    final timezone = entry.schedule.timezone;

    return LayoutBuilder(
      builder: (context, constraints) {
        final oneLine =
            textExtent(context, entry.timeLabel, timeStyle).width +
                AppSpacing.s10 +
                textExtent(context, name, titleStyle).width <=
            constraints.maxWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (oneLine) ...[
              if (day != null) ...[day, Gaps.h2],
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  time,
                  Gaps.w10,
                  Flexible(child: Text(name, style: titleStyle)),
                ],
              ),
            ] else ...[
              Wrap(
                spacing: AppSpacing.s10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [time, if (day != null) day],
              ),
              Gaps.h2,
              WholeWordText(name, style: titleStyle),
            ],
            if (place case final place?) ...[
              Gaps.h4,
              for (final line in [
                if (place.name != name) place.name,
                if (place.address.trim().isNotEmpty) place.address,
              ])
                Text(line, style: DashboardPhaseHighlight.detailStyle(context)),
            ] else if (timezone != null) ...[
              Gaps.h2,
              Text(
                timezone,
                style: DashboardPhaseHighlight.detailStyle(context),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _LaterSchedule extends StatelessWidget {
  const _LaterSchedule({required this.entry});

  final TodayScheduleEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s12,
          vertical: AppSpacing.s4,
        ),
        child: Row(
          children: [
            // 큰 칸의 글자가 시작하는 자리에 이름을 맞춘다.
            Container(
              constraints: const BoxConstraints(minWidth: 74),
              padding: const EdgeInsets.only(right: AppSpacing.s8),
              child: Text(
                entry.timeLabel,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ),
            Expanded(
              child: WholeWordText(
                entry.schedule.title,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
