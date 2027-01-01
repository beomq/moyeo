import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/global_itinerary/schedule_context_editor_controller.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/itinerary_selection_sheet.dart';
import 'package:moyeo/core/theme/press_mark.dart';

export 'package:moyeo/presentation/global_itinerary/schedule_context_editor_controller.dart'
    show ScheduleScopeKind;

/// Reusable schedule context editor used by add/edit and wishlist confirmation.
/// Text controllers remain widget-owned; all semantic form state and validation
/// are held by [ScheduleContextEditorController].
class ScheduleContextEditor extends ConsumerStatefulWidget {
  const ScheduleContextEditor({
    super.key,
    required this.schedule,
    required this.stops,
    required this.onSave,
    this.isSaving = false,
    this.saveFailed = false,
    this.confirmingWishlist = false,
  });

  final GlobalSchedule schedule;
  final List<TripStop> stops;
  final ValueChanged<ScheduleContextValue> onSave;
  final bool isSaving;
  final bool saveFailed;
  final bool confirmingWishlist;

  @override
  ConsumerState<ScheduleContextEditor> createState() =>
      _ScheduleContextEditorState();
}

class _ScheduleContextEditorState extends ConsumerState<ScheduleContextEditor> {
  late final ScheduleContextEditorArgs _args;
  late final TextEditingController _startDate;
  late final TextEditingController _startTime;
  late final TextEditingController _endDate;
  late final TextEditingController _endTime;

  @override
  void initState() {
    super.initState();
    _args = ScheduleContextEditorArgs(
      schedule: widget.schedule,
      stops: widget.stops,
      confirmingWishlist: widget.confirmingWishlist,
    );
    _startDate = TextEditingController(
      text: widget.schedule.localStartDate ?? '',
    );
    final initial = ref.read(scheduleContextEditorControllerProvider(_args));
    _startTime = TextEditingController(text: initial.localStartTime);
    _endDate = TextEditingController(text: widget.schedule.localEndDate ?? '');
    _endTime = TextEditingController(text: initial.localEndTime);
  }

  @override
  void dispose() {
    _startDate.dispose();
    _startTime.dispose();
    _endDate.dispose();
    _endTime.dispose();
    super.dispose();
  }

  String _stopLabel(TripStop stop) =>
      stop.destination?.cityName ??
      stop.destination?.rawLabel ??
      stop.destination?.countryIso2 ??
      '구간 ${stop.position + 1}';

  void _submit() {
    final value =
        ref
            .read(scheduleContextEditorControllerProvider(_args).notifier)
            .submit();
    if (value != null) widget.onSave(value);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(scheduleContextEditorControllerProvider(_args));
    final controller = ref.read(
      scheduleContextEditorControllerProvider(_args).notifier,
    );
    final colors = context.colors;
    final fieldStyle = AppTextStyles.bodySmall.copyWith(
      color: colors.textPrimary,
    );
    return SingleChildScrollView(
      padding: AppSpacing.all24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.confirmingWishlist ? '일정으로 확정하기' : '일정 범위와 시간',
            style: AppTextStyles.titleMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
          Gaps.h8,
          Text(
            '구간, 이동, 미배정 범위는 장소 종류와 별개로 관리됩니다.',
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
          Gaps.h16,
          Wrap(
            spacing: AppSpacing.s4,
            children: [
              AppChip(
                label: '구간 일정',
                selected: state.scope == ScheduleScopeKind.stop,
                onTap: () => controller.selectScope(ScheduleScopeKind.stop),
              ),
              AppChip(
                label: '구간 이동',
                selected: state.scope == ScheduleScopeKind.movement,
                onTap: () => controller.selectScope(ScheduleScopeKind.movement),
              ),
              AppChip(
                label: '미배정',
                selected: state.scope == ScheduleScopeKind.unassigned,
                onTap:
                    () => controller.selectScope(ScheduleScopeKind.unassigned),
              ),
            ],
          ),
          Gaps.h12,
          if (state.scope == ScheduleScopeKind.stop)
            _stopDropdown(
              label: '일정 구간',
              value: state.stopId,
              onChanged: controller.selectStop,
            ),
          if (state.scope == ScheduleScopeKind.movement) ...[
            _stopDropdown(
              label: '출발 구간',
              value: state.departureStopId,
              onChanged: controller.selectDepartureStop,
            ),
            Gaps.h8,
            _stopDropdown(
              label: '도착 구간',
              value: state.arrivalStopId,
              onChanged: controller.selectArrivalStop,
            ),
          ],
          Gaps.h12,
          SwitchListTile.adaptive(
            overlayColor: PressMark.none,
            contentPadding: EdgeInsets.zero,
            title: Text('날짜 미정', style: fieldStyle),
            subtitle: Text(
              '날짜와 시간대를 만들지 않습니다.',
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
            value: state.undated,
            onChanged: controller.setUndated,
          ),
          if (!state.undated) ...[
            SwitchListTile.adaptive(
              overlayColor: PressMark.none,
              contentPadding: EdgeInsets.zero,
              title: Text('종일 일정', style: fieldStyle),
              subtitle: Text(
                '날짜만 저장하고 시각은 만들지 않습니다.',
                style: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              value: state.allDay,
              onChanged: controller.setAllDay,
            ),
            _field(
              _startDate,
              '시작 현지 날짜',
              'YYYY-MM-DD',
              controller.setStartDate,
            ),
            if (!state.allDay) ...[
              Gaps.h8,
              _field(_startTime, '시작 현지 시각', 'HH:mm', controller.setStartTime),
            ],
            Gaps.h8,
            _field(
              _endDate,
              '종료 현지 날짜 (선택)',
              'YYYY-MM-DD',
              controller.setEndDate,
            ),
            if (!state.allDay) ...[
              Gaps.h8,
              _field(_endTime, '종료 현지 시각 (선택)', 'HH:mm', controller.setEndTime),
            ],
          ],
          if (state.validation != null || widget.saveFailed) ...[
            Gaps.h12,
            Text(
              state.validation ?? '일정을 저장하지 못했어요. 날짜와 시간을 확인하고 다시 시도해 주세요.',
              key: const Key('schedule-context-validation'),
              style: AppTextStyles.caption.copyWith(color: colors.danger),
            ),
          ],
          Gaps.h24,
          CustomButton(
            text: widget.confirmingWishlist ? '확정 완료' : '변경 저장',
            isLoading: widget.isSaving,
            enabled: !widget.isSaving,
            onPressed: _submit,
          ),
          if (widget.confirmingWishlist) ...[
            Gaps.h8,
            Text(
              '기존 후보 ID, 메모와 투표는 그대로 유지됩니다. 경비 참여자는 변경되지 않습니다.',
              textAlign: TextAlign.center,
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stopDropdown({
    required String label,
    required String? value,
    required ValueChanged<String?> onChanged,
  }) {
    final selectedStop =
        widget.stops.where((stop) => stop.id == value).firstOrNull;
    return ItinerarySelectionField(
      key: ValueKey('schedule-context-$label'),
      label: label,
      valueLabel: selectedStop == null ? null : _stopLabel(selectedStop),
      onTap: () async {
        final selected = await showItinerarySelectionSheet<String>(
          context: context,
          title: '$label 선택',
          selectedValue: selectedStop?.id,
          options: [
            for (final stop in widget.stops)
              ItinerarySelectionOption(value: stop.id, label: _stopLabel(stop)),
          ],
        );
        if (selected != null) onChanged(selected);
      },
    );
  }

  Widget _field(
    TextEditingController textController,
    String label,
    String hint,
    ValueChanged<String> onChanged,
  ) => TextField(
    controller: textController,
    onChanged: onChanged,
    decoration: InputDecoration(labelText: label, hintText: hint),
  );
}
