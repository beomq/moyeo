import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';

class AddTripDialog extends ConsumerStatefulWidget {
  const AddTripDialog({super.key});

  @override
  ConsumerState<AddTripDialog> createState() => _AddTripDialogState();
}

class _AddTripDialogState extends ConsumerState<AddTripDialog> {
  final _titleController = TextEditingController();
  late String _startDateStr;
  late String _endDateStr;
  String _selectedCountry = "일본";
  String _selectedCity = "도쿄";
  String _selectedCurrency = "JPY";
  bool _isLoading = false;

  final Map<String, List<String>> _countryCities = {
    '한국': ['서울', '제주', '부산'],
    '일본': ['도쿄', '오사카', '후쿠오카', '삿포로', '오키나와', '가고시마'],
    '미국': ['하와이', '뉴욕', '로스앤젤레스', '샌프란시스코'],
    '베트남': ['다낭', '하노이', '호치민', '나트랑'],
    '대만': ['타이베이', '가오슝'],
    '태국': ['방콕', '치앙마이', '푸켓'],
  };

  final Map<String, String> _countryCurrency = {
    '한국': 'KRW',
    '일본': 'JPY',
    '미국': 'USD',
    '베트남': 'USD',
    '대만': 'TWD',
    '태국': 'USD',
  };

  @override
  void initState() {
    super.initState();
    _startDateStr = DateTime.now().toString().substring(0, 10);
    _endDateStr = DateTime.now()
        .add(const Duration(days: 3))
        .toString()
        .substring(0, 10);
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  InputDecoration _inputDeco(bool isDark, String label, String hint) {
    return InputDecoration(
      filled: true,
      fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      hintStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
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
      contentPadding: AppSpacing.all16,
    );
  }

  Widget _buildDateSelector(
    bool isDark,
    String label,
    String dateStr,
    VoidCallback onTap,
  ) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: AppDecorations.borderLarge,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s16,
            vertical: AppSpacing.s14,
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
            borderRadius: AppDecorations.borderLarge,
            border: Border.all(
              color: isDark ? const Color(0xFF2A2A38) : Colors.grey.shade100,
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 16,
                color: AppColors.textSecondary,
              ),
              Gaps.w8,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Gaps.h2,
                    Text(
                      dateStr,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _selectDateRange(BuildContext context) async {
    final initialRange = DateTimeRange(
      start: DateTime.tryParse(_startDateStr) ?? DateTime.now(),
      end:
          DateTime.tryParse(_endDateStr) ??
          DateTime.now().add(const Duration(days: 3)),
    );

    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: initialRange,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      locale: const Locale('ko', 'KR'),
      builder: (context, child) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Theme(
          data: Theme.of(context).copyWith(
            appBarTheme: AppBarTheme(
              backgroundColor:
                  isDark ? const Color(0xFF1E1E24) : AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            colorScheme:
                isDark
                    ? const ColorScheme.dark(
                      primary: AppColors.primary,
                      onPrimary: Colors.white,
                      surface: Color(0xFF1E1E24),
                      onSurface: Colors.white,
                      secondary: AppColors.primary,
                    )
                    : const ColorScheme.light(
                      primary: AppColors.primary,
                      onPrimary: Colors.white,
                      surface: Colors.white,
                      onSurface: AppColors.textPrimary,
                      secondary: AppColors.primary,
                    ),
            textTheme: Theme.of(context).textTheme.apply(fontFamily: 'SUIT'),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _startDateStr =
            "${picked.start.year}-${picked.start.month.toString().padLeft(2, '0')}-${picked.start.day.toString().padLeft(2, '0')}";
        _endDateStr =
            "${picked.end.year}-${picked.end.month.toString().padLeft(2, '0')}-${picked.end.day.toString().padLeft(2, '0')}";
      });
    }
  }

  Future<void> _createTrip() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final tripListNotifier = ref.read(tripListViewModelProvider.notifier);

      final result = await tripListNotifier.createTrip(
        title: title,
        startDate: _startDateStr,
        endDate: _endDateStr,
        country: _selectedCountry.trim(),
        city: _selectedCity.trim(),
        currency: _selectedCurrency,
      );

      if (!mounted) return;

      result.when(
        success: (tripId) {
          tripListNotifier.loadTrips();

          final scaffoldMessenger = ScaffoldMessenger.of(context);
          final router = GoRouter.of(context);

          Navigator.of(context).pop();

          scaffoldMessenger.showSnackBar(
            const SnackBar(content: Text('새 여행이 성공적으로 생성되었습니다!')),
          );
          router.go('/trips/$tripId');
        },
        failure: (error) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '여행 생성 실패: ${error.toString().replaceAll('Exception: ', '')}',
              ),
            ),
          );
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s20,
        vertical: AppSpacing.s24,
      ),
      child: Padding(
        padding: AppSpacing.all24,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('새 여행 만들기', style: AppTextStyles.titleMedium),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.s6),
                      decoration: BoxDecoration(
                        color:
                            isDark
                                ? const Color(0xFF1E1E24)
                                : const Color(0xFFF1F5F9),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              Gaps.h20,
              TextField(
                controller: _titleController,
                style: const TextStyle(fontSize: 14),
                decoration: _inputDeco(isDark, '여행 제목 *', '예: 도쿄 맛집 탐방'),
              ),
              Gaps.h12,
              Row(
                children: [
                  _buildDateSelector(
                    isDark,
                    '시작일',
                    _startDateStr,
                    () => _selectDateRange(context),
                  ),
                  Gaps.w12,
                  _buildDateSelector(
                    isDark,
                    '종료일',
                    _endDateStr,
                    () => _selectDateRange(context),
                  ),
                ],
              ),
              Gaps.h12,
              Row(
                children: [
                  Expanded(
                    child: CustomDropdownFormField<String>(
                      value: _selectedCountry,
                      decoration: _inputDeco(isDark, '여행 국가', ''),
                      items:
                          _countryCities.keys
                              .map(
                                (c) =>
                                    DropdownMenuItem(value: c, child: Text(c)),
                              )
                              .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _selectedCountry = val;
                            _selectedCity = _countryCities[val]!.first;
                            if (_countryCurrency.containsKey(val)) {
                              _selectedCurrency = _countryCurrency[val]!;
                            }
                          });
                        }
                      },
                    ),
                  ),
                  Gaps.w12,
                  Expanded(
                    child: CustomDropdownFormField<String>(
                      value: _selectedCity,
                      decoration: _inputDeco(isDark, '여행 도시', ''),
                      items:
                          _countryCities[_selectedCountry]!
                              .map(
                                (c) =>
                                    DropdownMenuItem(value: c, child: Text(c)),
                              )
                              .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _selectedCity = val;
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
              Gaps.h24,
              CustomButton(
                text: '여행 생성하기',
                isLoading: _isLoading,
                onPressed: () async {
                  if (_titleController.text.trim().isEmpty) return;
                  await _createTrip();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
