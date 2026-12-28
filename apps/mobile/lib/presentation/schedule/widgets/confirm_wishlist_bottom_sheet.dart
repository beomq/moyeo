import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class ConfirmWishlistBottomSheet extends ConsumerStatefulWidget {
  final ScheduleItem schedule;
  final TripWorkspace workspace;

  const ConfirmWishlistBottomSheet({
    super.key,
    required this.schedule,
    required this.workspace,
  });

  static Future<void> show({
    required BuildContext context,
    required ScheduleItem schedule,
    required TripWorkspace workspace,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder:
          (context) => ConfirmWishlistBottomSheet(
            schedule: schedule,
            workspace: workspace,
          ),
    );
  }

  @override
  ConsumerState<ConfirmWishlistBottomSheet> createState() =>
      _ConfirmWishlistBottomSheetState();
}

class _ConfirmWishlistBottomSheetState
    extends ConsumerState<ConfirmWishlistBottomSheet> {
  late List<String> _dates;
  late String _selectedDate;
  TimeOfDay? _pickedTime;
  String _timeDisplay = "시간 미정 (00:00)";

  @override
  void initState() {
    super.initState();
    _dates = _getTripDates(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
    _selectedDate = _dates.first;
  }

  List<String> _getTripDates(String startStr, String endStr) {
    final days = getTripDays(startStr, endStr, limit: null);
    if (days.isEmpty) return [startStr.split('T').first];
    return days.map(dateKey).toList();
  }

  Future<void> _confirmWishlistToSchedule(
    String scheduleId,
    String dateStr,
    String timeStr,
  ) async {
    final startAt = "$dateStr ${timeStr.isEmpty ? '00:00' : timeStr}:00+09:00";

    final confirmedSchedules =
        widget.workspace.schedules
            .where(
              (s) => s.status == 'confirmed' && scheduleDateKey(s) == dateStr,
            )
            .toList();
    final nextOrder =
        confirmedSchedules.isEmpty ? 1 : confirmedSchedules.length + 1;

    try {
      final tripRepo = sl<TripRepository>();
      final result = await tripRepo.updateSchedule(
        id: scheduleId,
        status: 'confirmed',
        startAt: startAt,
        endAt: startAt,
        sortOrder: nextOrder,
      );

      result.when(
        success: (_) async {
          await ref
              .read(
                currentUserTripWorkspaceProvider(
                  widget.workspace.trip.id,
                ).notifier,
              )
              .loadWorkspace(widget.workspace.trip.id);

          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('일정이 성공적으로 확정되었습니다.')));
          }
        },
        failure: (error) {
          throw error;
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('일정 확정 실패: $e')));
      }
    }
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
            Text(
              '일정으로 확정하기 📅',
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Gaps.h20,
            CustomDropdownFormField<String>(
              value: _selectedDate,
              decoration: InputDecoration(
                labelText: '확정할 날짜 선택',
                labelStyle: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                ),
                filled: true,
                fillColor: isDark ? colors.border : colors.background,
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: isDark ? colors.borderDark : colors.border,
                    width: AppBorders.widthRegular,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
              ),
              items:
                  _dates
                      .map(
                        (d) => DropdownMenuItem(
                          value: d,
                          child: Text(
                            d,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      )
                      .toList(),
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedDate = val);
                }
              },
            ),
            Gaps.h14,
            PressInk(
              onTap: () async {
                final time = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.now(),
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
                  horizontal: 16,
                  vertical: 16,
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
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 50),
                backgroundColor: colors.buttonBackground,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: AppDecorations.borderMedium,
                ),
              ),
              onPressed: () async {
                Navigator.pop(context);
                final timeStr =
                    _pickedTime != null
                        ? "${_pickedTime!.hour.toString().padLeft(2, '0')}:${_pickedTime!.minute.toString().padLeft(2, '0')}"
                        : "";
                await _confirmWishlistToSchedule(
                  widget.schedule.id,
                  _selectedDate,
                  timeStr,
                );
              },
              child: Text(
                '확정 완료',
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
    );
  }
}
