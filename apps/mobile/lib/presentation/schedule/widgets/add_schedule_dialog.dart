import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'google_place_search_section.dart';

class AddScheduleDialog extends ConsumerStatefulWidget {
  final String tripId;
  final String initialDay;

  const AddScheduleDialog({
    super.key,
    required this.tripId,
    required this.initialDay,
  });

  @override
  ConsumerState<AddScheduleDialog> createState() => _AddScheduleDialogState();
}

class _AddScheduleDialogState extends ConsumerState<AddScheduleDialog> {
  final _titleController = TextEditingController();
  final _memoController = TextEditingController();

  String _selectedCategory = 'etc';
  String? _pickedAmpm = '오전';
  String? _pickedHour;
  String? _pickedMinute;
  GooglePlaceInfo? _linkedGooglePlace;

  final List<String> _ampmList = ['오전', '오후'];
  final List<String> _hourList = List.generate(
    12,
    (i) => (i + 1).toString().padLeft(2, '0'),
  );
  final List<String> _minuteList = List.generate(
    12,
    (i) => (i * 5).toString().padLeft(2, '0'),
  );

  final Map<String, String> _categoryLabels = {
    'restaurant': '식당',
    'cafe': '카페',
    'accommodation': '숙소',
    'landmark': '관광지',
    'shopping': '쇼핑',
    'airport': '공항',
    'transport': '교통',
    'etc': '기타 (자유 일정)',
  };

  @override
  void dispose() {
    _titleController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  InputDecoration _inputDeco(String hintText) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      filled: true,
      fillColor: isDark ? colors.border : colors.background,
      hintText: hintText,
      hintStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: AppDecorations.borderLarge,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: AppDecorations.borderLarge,
        borderSide: const BorderSide(
          color: AppColors.primary,
          width: AppBorders.widthRegular,
        ),
      ),
      contentPadding: EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s14,
      ),
    );
  }

  InputDecoration _timeInputDeco() {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      filled: true,
      fillColor: isDark ? colors.border : colors.background,
      border: OutlineInputBorder(
        borderRadius: AppDecorations.borderMedium,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: AppDecorations.borderMedium,
        borderSide: const BorderSide(
          color: AppColors.primary,
          width: AppBorders.widthRegular,
        ),
      ),
      contentPadding: EdgeInsets.symmetric(
        horizontal: AppSpacing.s8,
        vertical: AppSpacing.s10,
      ),
    );
  }

  String _buildScheduleDateTime(
    String day,
    String? ampm,
    String? hour,
    String? min,
  ) {
    if (ampm == null || hour == null || min == null) {
      return "${day}T00:00:00+09:00";
    }
    int hh = int.parse(hour);
    if (ampm == "오후" && hh < 12) {
      hh += 12;
    } else if (ampm == "오전" && hh == 12) {
      hh = 0;
    }
    final timeStr = "${hh.toString().padLeft(2, '0')}:${min.padLeft(2, '0')}";
    return "${day}T$timeStr:00+09:00";
  }

  Future<void> _saveSchedule(TripWorkspace workspace) async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('장소 이름을 입력해주세요.')));
      return;
    }

    final isWishlist = widget.initialDay == 'wishlist';
    final targetDay = isWishlist ? workspace.trip.startDate : widget.initialDay;

    final startAt = _buildScheduleDateTime(
      targetDay,
      _pickedAmpm,
      _pickedHour,
      _pickedMinute,
    );

    final confirmedDaySchedules =
        isWishlist
            ? []
            : workspace.schedules
                .where(
                  (s) =>
                      s.status == 'confirmed' &&
                      s.startAt.startsWith(widget.initialDay),
                )
                .toList();

    try {
      String? placeName;
      String? placeAddress;
      double? placeLat;
      double? placeLng;
      String? placeCategory;
      String? placeMemo;

      if (_linkedGooglePlace != null) {
        placeName = _linkedGooglePlace!.name;
        placeAddress = _linkedGooglePlace!.address;
        placeLat = _linkedGooglePlace!.lat;
        placeLng = _linkedGooglePlace!.lng;
        placeCategory = _linkedGooglePlace!.category;

        String coverUrl = '';
        if (_linkedGooglePlace!.photoName != null) {
          coverUrl = Config.googlePlacesPhotoProxyPath(
            _linkedGooglePlace!.photoName!,
            maxWidthPx: 800,
          );
        } else if (_linkedGooglePlace!.coverImage != null) {
          coverUrl = _linkedGooglePlace!.coverImage!;
        }
        placeMemo = coverUrl.isNotEmpty ? '[coverImage: $coverUrl]' : '';
      }

      final result = await ref
          .read(tripScheduleViewModelProvider(widget.tripId).notifier)
          .addSchedule(
            title: title,
            memo: _memoController.text.trim(),
            startAt: startAt,
            sortOrder: isWishlist ? 1 : confirmedDaySchedules.length + 1,
            status: isWishlist ? 'wishlist' : 'confirmed',
            placeName: placeName,
            placeAddress: placeAddress,
            placeLat: placeLat,
            placeLng: placeLng,
            placeCategory: placeCategory,
            placeMemo: placeMemo,
          );

      result.when(
        success: (_) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('일정이 등록되었습니다.')));
            Navigator.pop(context);
          }
        },
        failure: (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('일정 등록 실패: $error'),
                duration: const Duration(seconds: 5),
              ),
            );
          }
        },
      );
    } catch (e) {
      debugPrint('일정 등록 오류: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('일정 등록 중 오류 발생: $e'),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return workspaceState.when(
      initial:
          () => const Dialog(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      loading:
          () => const Dialog(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      error:
          (msg) => Dialog(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Center(child: Text(msg)),
            ),
          ),
      success: (workspace) {
        final isWishlist = widget.initialDay == 'wishlist';
        return Dialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: AppDecorations.borderXLarge,
          ),
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
              ),
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(
                                Icons.calendar_month,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              Gaps.w8,
                              Expanded(
                                child: Text(
                                  isWishlist
                                      ? '가고 싶은 곳 등록'
                                      : '일정 등록 (${widget.initialDay.substring(5)})',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    color: colors.textPrimary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            padding: EdgeInsets.all(AppSpacing.s4),
                            decoration: BoxDecoration(
                              color:
                                  isDark
                                      ? colors.border
                                      : const Color(0xFFF1F5F9),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.close,
                              size: 16,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Gaps.h20,
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '장소 이름 (필수)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            Gaps.h8,
                            TextField(
                              controller: _titleController,
                              decoration: _inputDeco(
                                '장소명을 직접 입력하거나 아래 검색을 이용하세요.',
                              ),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Gaps.h16,
                            GooglePlaceSearchSection(
                              tripTitle: workspace.trip.title,
                              onPlaceSelected: (place) {
                                if (place != null) {
                                  setState(() {
                                    _titleController.text = place.name;
                                    if (_categoryLabels.containsKey(
                                      place.category,
                                    )) {
                                      _selectedCategory = place.category;
                                    }
                                    _linkedGooglePlace = place;
                                  });
                                }
                              },
                            ),
                            Gaps.h16,
                            Text(
                              '분류 카테고리',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            Gaps.h8,
                            CustomDropdownFormField<String>(
                              value: _selectedCategory,
                              decoration: _inputDeco(''),
                              items:
                                  _categoryLabels.entries.map((e) {
                                    return DropdownMenuItem<String>(
                                      value: e.key,
                                      child: Text(
                                        e.value,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    );
                                  }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() {
                                    _selectedCategory = val;
                                  });
                                }
                              },
                            ),
                            Gaps.h16,
                            if (!isWishlist) ...[
                              Text(
                                '시간 설정 (선택)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                              Gaps.h8,
                              Row(
                                children: [
                                  Expanded(
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedAmpm,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s6,
                                      ),
                                      iconSize: 14,
                                      items:
                                          _ampmList
                                              .map(
                                                (e) =>
                                                    DropdownMenuItem<String?>(
                                                      value: e,
                                                      child: Text(
                                                        e,
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                        ),
                                                      ),
                                                    ),
                                              )
                                              .toList(),
                                      onChanged:
                                          (val) =>
                                              setState(() => _pickedAmpm = val),
                                    ),
                                  ),
                                  Gaps.w6,
                                  Expanded(
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedHour,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s6,
                                      ),
                                      iconSize: 14,
                                      hint: const Text(
                                        '시',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      items: [
                                        const DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text(
                                            '시',
                                            style: TextStyle(fontSize: 11),
                                          ),
                                        ),
                                        ..._hourList.map(
                                          (e) => DropdownMenuItem<String?>(
                                            value: e,
                                            child: Text(
                                              e,
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged:
                                          (val) =>
                                              setState(() => _pickedHour = val),
                                    ),
                                  ),
                                  Gaps.w6,
                                  Expanded(
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedMinute,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s6,
                                      ),
                                      iconSize: 14,
                                      hint: const Text(
                                        '분',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      items: [
                                        const DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text(
                                            '분',
                                            style: TextStyle(fontSize: 11),
                                          ),
                                        ),
                                        ..._minuteList.map(
                                          (e) => DropdownMenuItem<String?>(
                                            value: e,
                                            child: Text(
                                              e,
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged:
                                          (val) => setState(
                                            () => _pickedMinute = val,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              Gaps.h6,
                              Text(
                                '* 세 항목을 모두 지정하면 시간이 설정됩니다. 미지정 시 하루 일정으로 등록됩니다.',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: colors.textSecondary,
                                ),
                              ),
                              Gaps.h16,
                            ],
                            Text(
                              '상세 메모',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            Gaps.h8,
                            TextField(
                              controller: _memoController,
                              maxLines: 3,
                              decoration: _inputDeco('일정에 대한 추가 메모...'),
                              style: const TextStyle(fontSize: 13),
                            ),
                            Gaps.h24,
                          ],
                        ),
                      ),
                    ),
                    Gaps.h12,
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        backgroundColor: AppColors.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                        elevation: 0,
                      ),
                      onPressed: () => _saveSchedule(workspace),
                      icon: const Icon(
                        Icons.check,
                        color: Colors.white,
                        size: 16,
                      ),
                      label: const Text(
                        '등록 완료',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
