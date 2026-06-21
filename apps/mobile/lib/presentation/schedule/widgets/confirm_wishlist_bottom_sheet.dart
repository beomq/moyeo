import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';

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
      builder: (context) => ConfirmWishlistBottomSheet(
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
    try {
      final start = DateTime.parse(startStr.substring(0, 10));
      final end = DateTime.parse(endStr.substring(0, 10));
      final dates = <String>[];
      var current = start;
      while (!current.isAfter(end)) {
        dates.add(current.toIso8601String().substring(0, 10));
        current = current.add(const Duration(days: 1));
      }
      return dates;
    } catch (_) {
      return [startStr.substring(0, 10)];
    }
  }

  Future<void> _confirmWishlistToSchedule(
    String scheduleId,
    String dateStr,
    String timeStr,
  ) async {
    final startAt = "$dateStr ${timeStr.isEmpty ? '00:00' : timeStr}:00+09:00";

    final confirmedSchedules = widget.workspace.schedules
        .where((s) => s.status == 'confirmed' && s.startAt.startsWith(dateStr))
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
              .read(tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier)
              .loadWorkspace(widget.workspace.trip.id);

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('일정이 성공적으로 확정되었습니다.')),
            );
          }
        },
        failure: (error) {
          throw error;
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('일정 확정 실패: $e')),
        );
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
          top: Radius.circular(24),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF3E3E4A)
                    : const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '일정으로 확정하기 📅',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 20),
          CustomDropdownFormField<String>(
            value: _selectedDate,
            decoration: InputDecoration(
              labelText: '확정할 날짜 선택',
              labelStyle: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
              ),
              filled: true,
              fillColor: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(
                  color: isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200,
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            items: _dates
                .map(
                  (d) => DropdownMenuItem(
                    value: d,
                    child: Text(
                      d,
                      style: TextStyle(color: colors.textPrimary),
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
          const SizedBox(height: 14),
          InkWell(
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
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 16,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
                border: Border.all(
                  color: isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200,
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _timeDisplay,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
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
          const SizedBox(height: 24),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 50),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () async {
              Navigator.pop(context);
              final timeStr = _pickedTime != null
                  ? "${_pickedTime!.hour.toString().padLeft(2, '0')}:${_pickedTime!.minute.toString().padLeft(2, '0')}"
                  : "";
              await _confirmWishlistToSchedule(
                widget.schedule.id,
                _selectedDate,
                timeStr,
              );
            },
            child: const Text(
              '확정 완료',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
