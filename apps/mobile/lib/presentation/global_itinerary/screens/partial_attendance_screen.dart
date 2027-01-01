import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/trip_range_calendar.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_itinerary/partial_attendance_controller.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

class PartialAttendanceScreen extends ConsumerStatefulWidget {
  const PartialAttendanceScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<PartialAttendanceScreen> createState() =>
      _PartialAttendanceScreenState();
}

class _PartialAttendanceScreenState
    extends ConsumerState<PartialAttendanceScreen> {
  bool _canEdit(TripWorkspaceState workspaceState, String? userId) {
    if (userId == null) return false;
    final workspace = workspaceState.whenOrNull(success: (value) => value);
    return workspace?.members.any(
          (member) => member.id == userId && member.status == 'accepted',
        ) ==
        true;
  }

  Future<void> _pickDates(Trip trip, PartialAttendanceState state) async {
    final first = DateTime.tryParse(trip.startDate);
    final last = DateTime.tryParse(trip.endDate);
    if (first == null || last == null || last.isBefore(first)) return;
    final selectedStart = DateTime.tryParse(state.startDate ?? '');
    final selectedEnd = DateTime.tryParse(state.endDate ?? '');
    final initialStart =
        selectedStart != null &&
                !selectedStart.isBefore(first) &&
                !selectedStart.isAfter(last)
            ? selectedStart
            : first;
    final initialEnd =
        selectedEnd != null &&
                !selectedEnd.isBefore(initialStart) &&
                !selectedEnd.isAfter(last)
            ? selectedEnd
            : last;
    final range = await showDateRangePicker(
      context: context,
      calendarDelegate: const TripRangeCalendar(),
      initialDateRange: DateTimeRange(start: initialStart, end: initialEnd),
      firstDate: first,
      lastDate: last,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (range != null && mounted) {
      ref
          .read(partialAttendanceControllerProvider(widget.tripId).notifier)
          .setDateRange(
            startDate: formatPersonalItineraryDate(range.start),
            endDate: formatPersonalItineraryDate(range.end),
          );
    }
  }

  Future<void> _save(Trip trip) async {
    final result = await ref
        .read(partialAttendanceControllerProvider(widget.tripId).notifier)
        .saveCurrent(tripStartDate: trip.startDate, tripEndDate: trip.endDate);
    if (!mounted) return;
    if (result case Success<void, Exception>()) {
      await ref
          .read(scheduleSetupControllerProvider(widget.tripId).notifier)
          .markPersonalScheduleChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('내 여행 날짜를 저장했어요.')));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('내 여행 날짜를 저장하지 못했어요. 날짜를 확인하고 다시 시도해 주세요.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserProvider)?.id;
    final workspaceState = ref.watch(
      currentUserTripWorkspaceProvider(widget.tripId),
    );
    final provider = partialAttendanceControllerProvider(widget.tripId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final workspace = workspaceState.whenOrNull(success: (value) => value);

    if ((state.loading && state.stops.isEmpty) || workspace == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('내 여행 날짜')),
        body: workspaceState.maybeWhen(
          error: (error) => AppErrorState(message: error),
          orElse: () => const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (state.error != null && state.stops.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('내 여행 날짜')),
        body: AppErrorState(message: state.error!, onRetry: controller.load),
      );
    }

    final canEdit = _canEdit(workspaceState, userId);
    final inferred = state.inferredStops;
    final unknownCount =
        state.stops
            .where(
              (stop) =>
                  stop.localStartDate == null || stop.localEndDate == null,
            )
            .length;
    final rangeLabel =
        state.startDate == null || state.endDate == null
            ? '날짜를 선택해 주세요'
            : '${state.startDate} - ${state.endDate}';

    return Scaffold(
      appBar: AppBar(title: const Text('내 여행 날짜')),
      body: SafeArea(
        top: false,
        bottom: false,
        child: ListView(
          padding: AppSpacing.all24,
          children: [
            AppCard(
              color: context.colors.infoLight,
              padding: AppSpacing.all16,
              child: Text(
                '참여할 날짜만 선택하면 겹치는 방문 도시를 자동으로 보여드려요. 이 설정은 실제 방문 기록과 경비 분담 인원을 바꾸지 않아요.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            if (!canEdit) ...[
              Gaps.h12,
              AppCard(
                color: context.colors.warningLight,
                padding: AppSpacing.all12,
                child: const Text('여행에 참여 중인 본인만 내 날짜를 변경할 수 있어요.'),
              ),
            ],
            if (state.error case final error?) ...[
              Gaps.h12,
              Text(
                error,
                key: const Key('attendance-server-error'),
                style: TextStyle(color: context.colors.danger),
              ),
            ],
            Gaps.h24,
            Text('내 일정', style: AppTextStyles.titleMedium),
            Gaps.h8,
            Wrap(
              spacing: AppSpacing.s8,
              children: [
                AppChip(
                  label: '여행 일정과 같아요',
                  selected: state.followsTrip,
                  enabled: canEdit,
                  onTap: controller.followTrip,
                ),
                AppChip(
                  label: '날짜 직접 선택',
                  selected: !state.followsTrip,
                  enabled: canEdit,
                  onTap: () => _pickDates(workspace.trip, state),
                ),
              ],
            ),
            if (!state.followsTrip) ...[
              Gaps.h12,
              OutlinedButton.icon(
                key: const Key('personal-itinerary-date-range'),
                onPressed:
                    canEdit ? () => _pickDates(workspace.trip, state) : null,
                icon: const Icon(Icons.date_range_outlined),
                label: Text(rangeLabel),
              ),
              Text(
                '${workspace.trip.startDate}부터 ${workspace.trip.endDate} 안에서 선택해 주세요.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ],
            Gaps.h24,
            Text('참여 도시', style: AppTextStyles.titleMedium),
            Gaps.h8,
            AppCard(
              key: const Key('personal-itinerary-inferred-cities'),
              padding: AppSpacing.all16,
              child:
                  inferred.isEmpty
                      ? const Text('선택한 날짜와 겹치는 날짜 확정 도시가 없어요.')
                      : Wrap(
                        spacing: AppSpacing.s8,
                        runSpacing: AppSpacing.s8,
                        children: [
                          for (final stop in inferred)
                            Chip(label: Text(_stopLabel(stop))),
                        ],
                      ),
            ),
            if (unknownCount > 0) ...[
              Gaps.h8,
              Text(
                '날짜 미정 도시 $unknownCount곳은 참여 도시로 추정하지 않았어요.',
                key: const Key('personal-itinerary-unknown-stops'),
                style: AppTextStyles.bodySmall.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ],
            Gaps.h24,
            CustomButton(
              key: const Key('save-my-attendance'),
              text: '내 여행 날짜 저장',
              enabled: canEdit && !state.saving && state.changed,
              isLoading: state.saving,
              onPressed: () => _save(workspace.trip),
            ),
          ],
        ),
      ),
    );
  }

  String _stopLabel(TripStop stop) =>
      stop.destination?.cityName ??
      stop.destination?.rawLabel ??
      stop.destination?.countryIso2 ??
      '구간 ${stop.position + 1}';
}
