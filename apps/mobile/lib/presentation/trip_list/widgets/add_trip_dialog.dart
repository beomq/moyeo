import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';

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
  String _selectedCurrency = "KRW";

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
    _endDateStr = DateTime.now().add(const Duration(days: 3)).toString().substring(0, 10);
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
      labelStyle: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 13,
      ),
      hintStyle: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 13,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(
          color: AppColors.primary,
          width: 1.5,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 16,
      ),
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
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
            borderRadius: BorderRadius.circular(16),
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
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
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

  Future<void> _createTrip() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;

    final result = await ref.read(tripListViewModelProvider.notifier).createTrip(
          title: title,
          startDate: _startDateStr,
          endDate: _endDateStr,
          country: _selectedCountry.trim(),
          city: _selectedCity.trim(),
          currency: _selectedCurrency,
        );

    result.when(
      success: (tripId) {
        ref.read(tripListViewModelProvider.notifier).loadTrips();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('새 여행이 성공적으로 생성되었습니다!')),
          );
          context.go('/trips/$tripId');
        }
      },
      failure: (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '여행 생성 실패: ${error.toString().replaceAll('Exception: ', '')}',
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final profileState = ref.watch(profileViewModelProvider);
    String userBaseCurrency = 'KRW';
    profileState.whenOrNull(
      success: (profile) {
        userBaseCurrency = profile.baseCurrency;
      },
    );

    final countryCurrency = _countryCurrency[_selectedCountry] ?? 'KRW';
    final Set<String> availableCurrencies = {
      countryCurrency,
      'USD',
      userBaseCurrency,
    };
    final currencyList = availableCurrencies.toList();

    if (!currencyList.contains(_selectedCurrency)) {
      _selectedCurrency = countryCurrency;
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 20,
        vertical: 24,
      ),
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '새 여행 만들기',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F5F9),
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
              const SizedBox(height: 20),
              TextField(
                controller: _titleController,
                style: const TextStyle(fontSize: 14),
                decoration: _inputDeco(isDark, '여행 제목 *', '예: 도쿄 맛집 탐방'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _buildDateSelector(isDark, '시작일', _startDateStr, () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(_startDateStr) ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) {
                      setState(() {
                        _startDateStr =
                            "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                      });
                    }
                  }),
                  const SizedBox(width: 12),
                  _buildDateSelector(isDark, '종료일', _endDateStr, () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(_endDateStr) ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) {
                      setState(() {
                        _endDateStr =
                            "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                      });
                    }
                  }),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: CustomDropdownFormField<String>(
                      value: _selectedCountry,
                      decoration: _inputDeco(isDark, '여행 국가', ''),
                      items: _countryCities.keys
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: CustomDropdownFormField<String>(
                      value: _selectedCity,
                      decoration: _inputDeco(isDark, '여행 도시', ''),
                      items: _countryCities[_selectedCountry]!
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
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
              const SizedBox(height: 12),
              CustomDropdownFormField<String>(
                value: _selectedCurrency,
                decoration: _inputDeco(isDark, '기준 통화', ''),
                items: currencyList
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text(c),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      _selectedCurrency = val;
                    });
                  }
                },
              ),
              const SizedBox(height: 24),
              CustomButton(
                text: '여행 생성하기',
                onPressed: () async {
                  if (_titleController.text.trim().isEmpty) return;
                  Navigator.pop(context);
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
