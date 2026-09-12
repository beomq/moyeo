import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_itinerary/partial_attendance_controller.dart';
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
  final _joinDate = TextEditingController();
  final _joinTime = TextEditingController();
  final _leaveDate = TextEditingController();
  final _leaveTime = TextEditingController();

  @override
  void dispose() {
    _joinDate.dispose();
    _joinTime.dispose();
    _leaveDate.dispose();
    _leaveTime.dispose();
    super.dispose();
  }

  String? get _userId => ref.read(currentUserProvider)?.id;

  bool get _canEdit {
    final userId = _userId;
    if (userId == null) return false;
    final workspace = ref
        .read(currentUserTripWorkspaceProvider(widget.tripId))
        .whenOrNull(success: (value) => value);
    if (workspace == null) return false;
    for (final member in workspace.members) {
      if (member.id == userId) {
        return member.status == 'active' && member.role != 'viewer';
      }
    }
    return false;
  }

  void _syncFields(PartialAttendanceState state) {
    if (_joinDate.text != state.joinLocalDate) {
      _joinDate.text = state.joinLocalDate;
    }
    if (_joinTime.text != state.joinLocalTime) {
      _joinTime.text = state.joinLocalTime;
    }
    if (_leaveDate.text != state.leaveLocalDate) {
      _leaveDate.text = state.leaveLocalDate;
    }
    if (_leaveTime.text != state.leaveLocalTime) {
      _leaveTime.text = state.leaveLocalTime;
    }
  }

  Future<void> _save() async {
    final userId = _userId;
    if (!_canEdit || userId == null) return;
    final result = await ref
        .read(partialAttendanceControllerProvider(widget.tripId).notifier)
        .saveCurrent(userId: userId);
    if (!mounted) return;
    result.when(
      success:
          (_) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('내 참석 범위를 저장했습니다.'))),
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('참석 범위 저장 실패: $error'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(currentUserProvider);
    ref.watch(currentUserTripWorkspaceProvider(widget.tripId));
    final provider = partialAttendanceControllerProvider(widget.tripId);
    ref.listen(provider, (_, next) => _syncFields(next));
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    if (state.loading && state.stops.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('내 참석 범위')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (state.stops.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('내 참석 범위')),
        body: AppErrorState(
          message: state.error ?? '참석 범위를 설정할 구간이 없습니다.',
          onRetry:
              () =>
                  ref
                      .read(
                        partialAttendanceControllerProvider(
                          widget.tripId,
                        ).notifier,
                      )
                      .load(),
        ),
      );
    }

    final stop = state.stops.firstWhere(
      (item) => item.id == state.selectedStopId,
      orElse: () => state.stops.first,
    );
    final events =
        state.schedules
            .where((item) => item.status == 'confirmed')
            .where(
              (item) =>
                  item.stopId == stop.id ||
                  item.departureStopId == stop.id ||
                  item.arrivalStopId == stop.id,
            )
            .toList()
          ..sort(
            (a, b) =>
                (a.localStartDate ?? '').compareTo(b.localStartDate ?? ''),
          );
    final canEdit = _canEdit;

    return Scaffold(
      appBar: AppBar(title: const Text('내 참석 범위')),
      body: ListView(
        padding: AppSpacing.all24,
        children: [
          if (!canEdit)
            AppCard(
              color: context.colors.warningLight,
              padding: AppSpacing.all12,
              child: Text(
                '보기 전용 사용자 또는 여행 멤버가 아닌 사용자는 참석 정보를 변경할 수 없습니다.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
            ),
          if (state.error != null) ...[
            AppCard(
              color: context.colors.dangerLight,
              padding: AppSpacing.all12,
              child: Text(
                '서버 오류: ${state.error}',
                key: const Key('attendance-server-error'),
                style: AppTextStyles.bodySmall.copyWith(
                  color: context.colors.danger,
                ),
              ),
            ),
            Gaps.h12,
          ],
          Text(
            '구간',
            style: AppTextStyles.titleMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          Gaps.h8,
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final item in state.stops) ...[
                  AppChip(
                    label: _stopLabel(item),
                    selected: state.selectedStopId == item.id,
                    onTap: () => controller.selectStop(item.id),
                  ),
                  Gaps.w4,
                ],
              ],
            ),
          ),
          Gaps.h16,
          AppCard(
            padding: AppSpacing.all16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '구간 참석 상태',
                  style: AppTextStyles.titleMedium.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
                Gaps.h8,
                Wrap(
                  spacing: AppSpacing.s4,
                  children: [
                    for (final item in const [
                      ('planned', '미정'),
                      ('attending', '참석'),
                      ('declined', '불참'),
                    ])
                      AppChip(
                        label: item.$2,
                        selected: state.status == item.$1,
                        enabled: canEdit,
                        onTap: () => controller.setStatus(item.$1),
                      ),
                  ],
                ),
                Gaps.h12,
                Text(
                  '현지 도착/출발 경계 · ${stop.timezone ?? '시간대 미확인'}',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
                Gaps.h8,
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _joinDate,
                        '도착 날짜',
                        'YYYY-MM-DD',
                        canEdit,
                        controller.setJoinLocalDate,
                      ),
                    ),
                    Gaps.w8,
                    Expanded(
                      child: _field(
                        _joinTime,
                        '도착 시각',
                        'HH:mm',
                        canEdit,
                        controller.setJoinLocalTime,
                      ),
                    ),
                  ],
                ),
                Gaps.h8,
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _leaveDate,
                        '출발 날짜',
                        'YYYY-MM-DD',
                        canEdit,
                        controller.setLeaveLocalDate,
                      ),
                    ),
                    Gaps.w8,
                    Expanded(
                      child: _field(
                        _leaveTime,
                        '출발 시각',
                        'HH:mm',
                        canEdit,
                        controller.setLeaveLocalTime,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Gaps.h20,
          Text(
            '일정별 참석',
            style: AppTextStyles.titleMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          Gaps.h4,
          Text(
            '각 일정은 별도로 선택합니다. 경비 참여자에는 영향을 주지 않습니다.',
            style: AppTextStyles.bodySmall.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          Gaps.h8,
          for (final event in events) ...[
            _eventTile(state, event, canEdit),
            Gaps.h8,
          ],
          Gaps.h16,
          CustomButton(
            key: const Key('save-my-attendance'),
            text: '내 참석 범위 저장',
            enabled: canEdit && !state.saving,
            isLoading: state.saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }

  Widget _eventTile(
    PartialAttendanceState state,
    GlobalSchedule event,
    bool canEdit,
  ) {
    final provider = partialAttendanceControllerProvider(widget.tripId);
    final controller = ref.read(provider.notifier);
    final current = controller.eventStatus(event.id, _userId);
    final attending = current == 'attending';
    final time =
        event.isUndated
            ? '날짜 미정'
            : event.isAllDay
            ? '${event.localStartDate} · 종일'
            : '${event.localStartDate} ${event.localStartTime ?? '시간 미정'}';
    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s8,
      ),
      child: SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(event.title),
        subtitle: Text(time),
        value: attending,
        onChanged:
            canEdit
                ? (value) => controller.setEventStatus(
                  event.id,
                  value ? 'attending' : 'declined',
                )
                : null,
      ),
    );
  }

  Widget _field(
    TextEditingController textController,
    String label,
    String hint,
    bool enabled,
    ValueChanged<String> onChanged,
  ) => TextField(
    controller: textController,
    enabled: enabled,
    onChanged: onChanged,
    decoration: InputDecoration(labelText: label, hintText: hint),
  );

  String _stopLabel(TripStop stop) =>
      stop.destination?.cityName ??
      stop.destination?.rawLabel ??
      stop.destination?.countryIso2 ??
      '구간 ${stop.position + 1}';
}
