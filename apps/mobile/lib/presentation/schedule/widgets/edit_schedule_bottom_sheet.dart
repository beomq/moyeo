import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/korean_schedule_time.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/schedule_context_editor.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class EditScheduleBottomSheet extends ConsumerStatefulWidget {
  final String tripId;
  final ScheduleItem schedule;
  final List<Place> places;

  const EditScheduleBottomSheet({
    super.key,
    required this.tripId,
    required this.schedule,
    required this.places,
  });

  static Future<void> show({
    required BuildContext context,
    required String tripId,
    required ScheduleItem schedule,
    required List<Place> places,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder:
          (context) => EditScheduleBottomSheet(
            tripId: tripId,
            schedule: schedule,
            places: places,
          ),
    );
  }

  @override
  ConsumerState<EditScheduleBottomSheet> createState() =>
      _EditScheduleBottomSheetState();
}

class _EditScheduleBottomSheetState
    extends ConsumerState<EditScheduleBottomSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _descController;
  String? _selectedPlaceId;
  TimeOfDay? _pickedTime;
  String? _dayStr;
  String? _originalTime;
  late String _timeDisplay;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final memo =
        editableScheduleDescription(widget.schedule.description)['memo'];
    _titleController = TextEditingController(text: widget.schedule.title);
    _descController = TextEditingController(text: memo is String ? memo : '');
    _selectedPlaceId = widget.schedule.placeId;
    final dateKey = scheduleDateKey(widget.schedule);
    _dayStr = dateKey == undatedScheduleDateKey ? null : dateKey;
    final label = scheduleTimeLabel(widget.schedule);
    _originalTime =
        label == '날짜 미정' || label == '종일' || label == '시간 미정' ? null : label;
    _timeDisplay = label;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _editLocalTime() async {
    final tripId = widget.tripId;
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null) return;
    final provider = globalItineraryControllerProvider(tripId);
    if (ref.read(provider).isSaving) return;
    // 도시별 목록은 여행 홈과 별도로 유지된다. 편집을 시작할 때 다시 읽는다.
    final opening = ref.read(provider.notifier).load();
    final saved = await showModalBottomSheet<GlobalSchedule>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Consumer(
          builder: (context, sheet, _) {
            final workspace = sheet
                .watch(currentUserTripWorkspaceProvider(tripId))
                .whenOrNull(success: (value) => value);
            final member = workspace == null
                ? null
                : resolveTripMemberAccess(workspace, viewer.userId).member;
            final status = sheet.watch(workspaceReadStatusProvider(tripId));
            if (sheet.watch(currentWorkspaceViewerProvider) != viewer ||
                workspace?.trip.id != tripId ||
                !status.canWrite(WorkspaceSection.schedules) ||
                member == null ||
                (member.status != 'accepted' && member.status != 'active') ||
                (member.role != 'owner' && member.role != 'editor')) {
              return const Padding(
                padding: AppSpacing.all24,
                child: Text('지금은 이 일정을 수정할 수 없어요.'),
              );
            }
            return _LocalClockEditor(
              tripId: tripId,
              scheduleId: widget.schedule.id,
              viewer: viewer,
              opening: opening,
            );
          },
        ),
      ),
    );
    if (!mounted ||
        saved == null ||
        ref.read(currentWorkspaceViewerProvider) != viewer) {
      return;
    }
    setState(() {
      _timeDisplay = saved.isUndated
          ? '날짜 미정'
          : ZonedScheduleTime.minutes(saved.localStartTime) ?? '종일';
    });
    await ref.read(currentUserTripWorkspaceProvider(tripId).notifier)
        .refreshSections({WorkspaceSection.schedules}, afterWrite: true);
  }

  Future<void> _updateSchedule({
    required String id,
    required String title,
    required String? timeStr,
    required String description,
    required String? dayStr,
    required String? placeId,
  }) async {
    setState(() => _isSubmitting = true);
    final legacyStartAt = inKoreanTime(widget.schedule.startAt);
    final startAt =
        widget.schedule.localStartDate == null &&
                legacyStartAt != null &&
                legacyStartAt.length >= 16 &&
                dayStr != null &&
                timeStr != null
            ? '$dayStr${legacyStartAt[10]}$timeStr${legacyStartAt.substring(16)}'
            : null;
    final tripRepo = sl<TripRepository>();

    final result = await tripRepo.updateSchedule(
      id: id,
      title: title,
      description: description,
      startAt: startAt,
      endAt: startAt,
      placeId: placeId == widget.schedule.placeId ? null : placeId,
      clearPlace: widget.schedule.placeId != null && placeId == null,
    );

    result.when(
      success: (_) async {
        await ref
            .read(currentUserTripWorkspaceProvider(widget.tripId).notifier)
            .loadWorkspace(widget.tripId);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('일정이 성공적으로 수정되었습니다.')));
          Navigator.pop(context);
        }
      },
      failure: (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('일정 수정 실패: $error')));
        }
      },
    );
    if (mounted) setState(() => _isSubmitting = false);
  }

  InputDecoration _fieldDeco({String? label, Widget? suffixIcon}) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      labelText: label,
      labelStyle: AppTextStyles.caption.copyWith(color: colors.textSecondary),
      filled: true,
      fillColor: isDark ? colors.border : colors.background,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s16,
      ),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(
          color: isDark ? colors.borderDark : colors.border,
          width: AppBorders.widthRegular,
        ),
        borderRadius: AppDecorations.borderLarge,
      ),
      focusedBorder: OutlineInputBorder(
        borderSide: const BorderSide(
          color: AppColors.primary,
          width: AppBorders.widthRegular,
        ),
        borderRadius: AppDecorations.borderLarge,
      ),
      suffixIcon: suffixIcon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppDecorations.radiusXLarge),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s20,
        AppSpacing.s12,
        AppSpacing.s20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: WorkspaceContent(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.borderDark,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Gaps.h16,
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '일정 정보 수정',
                    style: AppTextStyles.titleMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: colors.textLight),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              Gaps.h20,
              TextField(
                controller: _titleController,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                ),
                decoration: _fieldDeco(label: '일정 제목 *'),
              ),
              Gaps.h14,
              TextField(
                controller: _descController,
                style: AppTextStyles.caption.copyWith(
                  color: colors.textPrimary,
                ),
                decoration: _fieldDeco(label: '설명'),
              ),
              Gaps.h14,
              CustomDropdownFormField<String?>(
                value: _selectedPlaceId,
                decoration: _fieldDeco(label: '연동할 장소 선택'),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      '선택 안 함',
                      style: TextStyle(fontWeight: FontWeight.normal),
                    ),
                  ),
                  ...widget.places.map(
                    (p) => DropdownMenuItem<String?>(
                      value: p.id,
                      child: Text(
                        p.name,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
                onChanged: (val) {
                  setState(() {
                    _selectedPlaceId = val;
                    if (val != null && _titleController.text.trim().isEmpty) {
                      final matched = widget.places.firstWhere(
                        (p) => p.id == val,
                      );
                      _titleController.text = matched.name;
                    }
                  });
                },
              ),
              Gaps.h14,
              PressInk(
                onTap:
                    widget.schedule.localStartDate != null
                        ? _editLocalTime
                        : _dayStr == null
                        ? null
                        : () async {
                          final parts = _originalTime?.split(':');
                          final initialHour =
                              parts == null ? null : int.tryParse(parts.first);
                          final initialMinute =
                              parts == null ? null : int.tryParse(parts.last);
                          final time = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(
                              hour: initialHour ?? 12,
                              minute: initialMinute ?? 0,
                            ),
                            builder: (context, child) {
                              return Theme(
                                data: Theme.of(context).copyWith(
                                  colorScheme: ColorScheme.light(
                                    primary: AppColors.primary,
                                    onPrimary: Colors.white,
                                    onSurface: colors.textPrimary,
                                    surface: colors.surface,
                                  ),
                                ),
                                child: child!,
                              );
                            },
                          );
                          if (time != null) {
                            setState(() {
                              _pickedTime = time;
                              _timeDisplay =
                                  "${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}";
                            });
                          }
                        },
                decoration: BoxDecoration(
                  color: isDark ? colors.border : colors.background,
                  border: Border.all(
                    color: isDark ? colors.borderDark : colors.border,
                    width: AppBorders.widthRegular,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
                canRequestFocus: true,
                enableFeedback: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                    vertical: AppSpacing.s16,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _timeDisplay,
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                      const Icon(
                        Icons.access_time_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
              Gaps.h24,
              _isSubmitting
                  ? const Center(child: CircularProgressIndicator())
                  : FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: colors.buttonBackground,
                      shape: RoundedRectangleBorder(
                        borderRadius: AppDecorations.borderMedium,
                      ),
                    ),
                    onPressed: () async {
                      if (_titleController.text.trim().isEmpty) return;
                      String? formattedTime = _originalTime;
                      if (_pickedTime != null) {
                        formattedTime =
                            "${_pickedTime!.hour.toString().padLeft(2, '0')}:${_pickedTime!.minute.toString().padLeft(2, '0')}";
                      }

                      final newPackedDesc = jsonEncode({
                        ...editableScheduleDescription(
                          widget.schedule.description,
                        ),
                        'memo': _descController.text.trim(),
                      });

                      await _updateSchedule(
                        id: widget.schedule.id,
                        title: _titleController.text.trim(),
                        timeStr: formattedTime,
                        description: newPackedDesc,
                        dayStr: _dayStr,
                        placeId: _selectedPlaceId,
                      );
                    },
                    child: Text(
                      '저장하기',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
              Gaps.h12,
            ],
          ),
        ),
      ),
    );
  }
}

class _LocalClockEditor extends ConsumerStatefulWidget {
  const _LocalClockEditor({
    required this.tripId,
    required this.scheduleId,
    required this.viewer,
    required this.opening,
  });

  final String tripId;
  final String scheduleId;
  final WorkspaceViewerIdentity viewer;
  final Future<void> opening;

  @override
  ConsumerState<_LocalClockEditor> createState() => _LocalClockEditorState();
}

class _LocalClockEditorState extends ConsumerState<_LocalClockEditor> {
  late Future<void> _opening = widget.opening;
  GlobalItineraryState? _snapshot;
  bool _checking = false;
  bool _saveFailed = false;
  bool _changed = false;

  GlobalSchedule? _item(List<GlobalSchedule> rows) => rows.where(
    (row) => row.tripId == widget.tripId && row.id == widget.scheduleId,
  ).firstOrNull;

  // 저장 요청이 양쪽 시각과 구간을 모두 쓰므로 수정하지 않은 쪽도 비교한다.
  static Record _contextOf(GlobalSchedule item) => (
    item.updatedAt, item.status, item.stopId, item.departureStopId, item.arrivalStopId,
    item.localStartDate, item.localStartTime, item.timezone, item.startAt,
    item.localEndDate, item.localEndTime, item.endTimezone, item.endAt,
  );

  bool get _current => mounted &&
      ref.read(currentWorkspaceViewerProvider) == widget.viewer;

  Future<void> _save(GlobalSchedule original, ScheduleContextValue value) async {
    final provider = globalItineraryControllerProvider(widget.tripId);
    if (_checking || !_current || ref.read(provider).isSaving) return;
    setState(() => _checking = true);
    final result = await ref.read(globalItineraryGatewayProvider)
        .listSchedules(widget.tripId);
    if (!_current) return;
    final latest = result.when(
      success: _item,
      failure: (_) => null,
    );
    if (latest == null || _contextOf(original) != _contextOf(latest)) {
      setState(() {
        _checking = false;
        _changed = latest != null;
        _snapshot = const GlobalItineraryState();
      });
      return;
    }
    final saved = await ref.read(provider.notifier).saveContext(value);
    if (!mounted || !_current) return;
    if (saved case Success(:final value)) {
      Navigator.pop(context, value);
    } else {
      setState(() {
        _checking = false;
        _saveFailed = true;
      });
    }
  }

  void _reload() {
    setState(() {
      _snapshot = null;
      _saveFailed = false;
      _changed = false;
      _opening = ref.read(globalItineraryControllerProvider(widget.tripId).notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: FutureBuilder<void>(
      future: _opening,
      builder: (context, ready) {
        if (ready.connectionState != ConnectionState.done) {
          return const Padding(
            padding: AppSpacing.all24,
            child: Text('일정을 불러오고 있어요.'),
          );
        }
        final state = _snapshot ?? ref.read<GlobalItineraryState>(
          globalItineraryControllerProvider(widget.tripId),
        );
        _snapshot = state;
        final item = _item(state.schedules);
        if (state.error != null || item == null) {
          return Padding(
            padding: AppSpacing.all24,
            child: TextButton(
              onPressed: _reload,
              child: Text(_changed
                  ? '편집 중 일정이 바뀌었어요. 다시 불러오기'
                  : '일정을 불러오지 못했어요. 다시 시도'),
            ),
          );
        }
        return PopScope(
          canPop: !_checking,
          child: ScheduleContextEditor(
            schedule: item,
            stops: state.stops,
            confirmingWishlist: item.status == 'wishlist',
            isSaving: _checking,
            saveFailed: _saveFailed,
            onSave: (value) => _save(item, value),
          ),
        );
      },
    ),
  );
}
