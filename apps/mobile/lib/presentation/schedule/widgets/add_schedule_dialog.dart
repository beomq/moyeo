import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/schedule/viewmodels/search_cities.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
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
  final _placeSearch = GlobalKey<GooglePlaceSearchSectionState>();

  bool _saving = false;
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
    'restaurant': '음식점',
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
      hintStyle: AppTextStyles.caption.copyWith(color: colors.textSecondary),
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
      contentPadding: const EdgeInsets.symmetric(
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
      contentPadding: const EdgeInsets.symmetric(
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
    if (_saving) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('장소 이름을 입력해 주세요.')));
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
                      scheduleDateKey(s) == widget.initialDay,
                )
                .toList();

    setState(() => _saving = true);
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
            category: _selectedCategory,
          );

      result.when(
        success: (_) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('일정이 등록됐어요.')));
            Navigator.pop(context);
          }
        },
        failure: (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('일정을 등록하지 못했어요. 잠시 후 다시 시도해 주세요.'),
                duration: Duration(seconds: 5),
              ),
            );
          }
        },
      );
    } catch (e) {
      debugPrint('일정 등록 오류: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('일정을 등록하지 못했어요. 잠시 후 다시 시도해 주세요.'),
            duration: Duration(seconds: 5),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      currentUserTripWorkspaceProvider(widget.tripId),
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
              padding: const EdgeInsets.all(24.0),
              child: Center(child: Text(msg)),
            ),
          ),
      success: (workspace) {
        final isWishlist = widget.initialDay == 'wishlist';
        return Dialog(
          backgroundColor: colors.surface,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: AppDecorations.borderXLarge,
          ),
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
              ),
              child: TouchArea(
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
                                  style: AppTextStyles.titleMedium.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TouchTarget(
                          child: PressInk(
                            onTap: () => Navigator.pop(context),
                            decoration: BoxDecoration(
                              color: isDark ? colors.border : colors.background,
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.s4),
                              child: Icon(
                                Icons.close,
                                size: 16,
                                color: colors.textSecondary,
                              ),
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
                              style: AppTextStyles.bodySmall.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Gaps.h8,
                            TextField(
                              controller: _titleController,
                              decoration: _inputDeco(
                                '장소명을 직접 입력하거나 아래 검색을 이용하세요.',
                              ),
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (_linkedGooglePlace == null)
                              _NameOnly(
                                name: _titleController,
                                onSearch: (name) {
                                  FocusScope.of(context).unfocus();
                                  _placeSearch.currentState?.searchFor(name);
                                },
                              ),
                            Gaps.h16,
                            GooglePlaceSearchSection(
                              key: _placeSearch,
                              cities:
                                  ref
                                      .watch(
                                        searchCitiesProvider((
                                          tripId: widget.tripId,
                                          day: widget.initialDay,
                                        )),
                                      )
                                      .valueOrNull ??
                                  const [],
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
                              style: AppTextStyles.bodySmall.copyWith(
                                fontWeight: FontWeight.bold,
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
                                        style: AppTextStyles.caption,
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
                                style: AppTextStyles.bodySmall.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Gaps.h8,
                              Row(
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedAmpm,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s4,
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
                                                        style:
                                                            AppTextStyles
                                                                .caption,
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
                                    flex: 3,
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedHour,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s4,
                                      ),
                                      iconSize: 14,
                                      hint: Text(
                                        '시',
                                        style: AppTextStyles.caption,
                                      ),
                                      items: [
                                        DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text(
                                            '시',
                                            style: AppTextStyles.caption,
                                          ),
                                        ),
                                        ..._hourList.map(
                                          (e) => DropdownMenuItem<String?>(
                                            value: e,
                                            child: Text(
                                              e,
                                              style: AppTextStyles.caption,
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
                                    flex: 3,
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedMinute,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s4,
                                      ),
                                      iconSize: 14,
                                      hint: Text(
                                        '분',
                                        style: AppTextStyles.caption,
                                      ),
                                      items: [
                                        DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text(
                                            '분',
                                            style: AppTextStyles.caption,
                                          ),
                                        ),
                                        ..._minuteList.map(
                                          (e) => DropdownMenuItem<String?>(
                                            value: e,
                                            child: Text(
                                              e,
                                              style: AppTextStyles.caption,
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
                                '* 세 항목을 모두 지정하면 시간이 설정돼요. 미지정 시 하루 일정으로 등록돼요.',
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                              Gaps.h16,
                            ],
                            Text(
                              '상세 메모',
                              style: AppTextStyles.bodySmall.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Gaps.h8,
                            TextField(
                              controller: _memoController,
                              maxLines: 3,
                              decoration: _inputDeco('일정에 대한 추가 메모...'),
                              style: AppTextStyles.caption,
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
                        backgroundColor: colors.buttonBackground,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                        elevation: 0,
                      ),
                      onPressed:
                          _saving ? null : () => _saveSchedule(workspace),
                      icon: const Icon(
                        Icons.check,
                        color: Colors.white,
                        size: 16,
                      ),
                      label: Text(
                        '등록 완료',
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w700,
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

/// 이름만 적은 일정에는 주소도 길찾기도 없다. 그날 알면 늦으므로 적을 때 말하고,
/// 같은 이름으로 바로 찾게 한다.
class _NameOnly extends StatelessWidget {
  const _NameOnly({required this.name, required this.onSearch});

  final TextEditingController name;
  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: name,
    builder: (context, _) {
      final text = name.text.trim();
      if (text.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Gaps.h8,
          Text(
            '이름만 적으면 주소와 길찾기가 없어요.',
            style: AppTextStyles.caption.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              alignment: Alignment.centerLeft,
            ),
            onPressed: () => onSearch(text),
            icon: const Icon(Icons.search, size: 16),
            label: Text(
              "'$text' 찾기",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    },
  );
}
