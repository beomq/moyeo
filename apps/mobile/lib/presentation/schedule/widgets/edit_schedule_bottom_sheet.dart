import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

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
  late String _dayStr;
  late String _originalTime;
  late String _timeDisplay;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final meta = _parseDetailDescription(widget.schedule.description);
    _titleController = TextEditingController(text: widget.schedule.title);
    _descController = TextEditingController(text: meta.memo);
    _selectedPlaceId = widget.schedule.placeId;
    _dayStr = widget.schedule.startAt.substring(0, 10);
    _originalTime =
        widget.schedule.startAt.length >= 16
            ? widget.schedule.startAt.substring(11, 16)
            : "00:00";
    _timeDisplay = _originalTime;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  _DetailScheduleMeta _parseDetailDescription(String description) {
    try {
      if (description.startsWith('{') && description.endsWith('}')) {
        final parsed = jsonDecode(description) as Map<String, dynamic>;
        final rawLinks = parsed['links'] as List<dynamic>? ?? [];
        final links =
            rawLinks.map((l) => Map<String, dynamic>.from(l as Map)).toList();
        return _DetailScheduleMeta(
          memo: parsed['memo'] as String? ?? '',
          links: links,
        );
      }
    } catch (_) {}
    return _DetailScheduleMeta(memo: description, links: []);
  }

  Future<void> _updateSchedule({
    required String id,
    required String title,
    required String timeStr,
    required String description,
    required String dayStr,
    required String? placeId,
  }) async {
    setState(() => _isSubmitting = true);
    final startAt = "${dayStr}T$timeStr:00+09:00";
    final tripRepo = sl<TripRepository>();

    final result = await tripRepo.updateSchedule(
      id: id,
      title: title,
      description: description,
      startAt: startAt,
      endAt: startAt,
      placeId: placeId,
    );

    result.when(
      success: (_) async {
        await ref
            .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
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
    setState(() => _isSubmitting = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final meta = _parseDetailDescription(widget.schedule.description);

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
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: colors.textPrimary,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: colors.textLight,
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Gaps.h20,
            TextField(
              controller: _titleController,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
              decoration: InputDecoration(
                labelText: '일정 제목 *',
                labelStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
                filled: true,
                fillColor:
                    isDark ? colors.border : colors.background,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color:
                        isDark ? colors.borderDark : colors.border,
                    width: AppBorders.widthRegular,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.8,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
              ),
            ),
            Gaps.h14,
            TextField(
              controller: _descController,
              style: TextStyle(fontSize: 13, color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: '설명',
                labelStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
                filled: true,
                fillColor:
                    isDark ? colors.border : colors.background,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color:
                        isDark ? colors.borderDark : colors.border,
                    width: AppBorders.widthRegular,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.8,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
              ),
            ),
            Gaps.h14,
            CustomDropdownFormField<String?>(
              value: _selectedPlaceId,
              decoration: InputDecoration(
                labelText: '연동할 장소 선택',
                labelStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
                filled: true,
                fillColor:
                    isDark ? colors.border : colors.background,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color:
                        isDark ? colors.borderDark : colors.border,
                    width: AppBorders.widthRegular,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.8,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
              ),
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
                      style: TextStyle(color: colors.textPrimary),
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
              borderRadius: AppDecorations.borderLarge,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: isDark ? colors.border : colors.background,
                  border: Border.all(
                    color:
                        isDark ? colors.borderDark : colors.border,
                    width: AppBorders.widthRegular,
                  ),
                  borderRadius: AppDecorations.borderLarge,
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
            Gaps.h24,
            _isSubmitting
                ? const Center(child: CircularProgressIndicator())
                : FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppDecorations.borderMedium,
                    ),
                  ),
                  onPressed: () async {
                    if (_titleController.text.trim().isEmpty) return;
                    String formattedTime = _originalTime;
                    if (_pickedTime != null) {
                      formattedTime =
                          "${_pickedTime!.hour.toString().padLeft(2, '0')}:${_pickedTime!.minute.toString().padLeft(2, '0')}";
                    }

                    // Serialize new description (keep original links, update memo)
                    final newPackedDesc = jsonEncode({
                      'memo': _descController.text.trim(),
                      'links': meta.links,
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
                  child: const Text(
                    '저장하기',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                  ),
                ),
            Gaps.h12,
          ],
        ),
      ),
    );
  }
}

class _DetailScheduleMeta {
  final String memo;
  final List<Map<String, dynamic>> links;
  _DetailScheduleMeta({required this.memo, required this.links});
}
