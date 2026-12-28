import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

/// Presents only [currencies]; it never supplies or appends global defaults.
Future<String?> showCurrencySelectionBottomSheet({
  required BuildContext context,
  required List<String> currencies,
  required String? selectedCurrency,
  required String title,
}) async {
  final searchController = TextEditingController();
  try {
    return await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => _CurrencySelectionSheet(
            currencies: List.unmodifiable(currencies),
            selectedCurrency: selectedCurrency,
            title: title,
            searchController: searchController,
          ),
    );
  } finally {
    searchController.dispose();
  }
}

class _CurrencySelectionSheet extends StatefulWidget {
  const _CurrencySelectionSheet({
    required this.currencies,
    required this.selectedCurrency,
    required this.title,
    required this.searchController,
  });

  final List<String> currencies;
  final String? selectedCurrency;
  final String title;
  final TextEditingController searchController;

  @override
  State<_CurrencySelectionSheet> createState() =>
      _CurrencySelectionSheetState();
}

class _CurrencySelectionSheetState extends State<_CurrencySelectionSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final filtered = widget.currencies
        .where((currency) => currency.toLowerCase().contains(_query))
        .toList(growable: false);

    return FractionallySizedBox(
      heightFactor: 0.72,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s24,
                AppSpacing.s12,
                AppSpacing.s24,
                AppSpacing.s24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Gaps.h16,
                  Text(widget.title, style: AppTextStyles.titleMedium),
                  Gaps.h16,
                  TextField(
                    controller: widget.searchController,
                    autofocus: false,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '통화 코드 검색',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: colors.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: colors.border),
                      ),
                    ),
                    onChanged:
                        (value) => setState(() {
                          _query = value.trim().toLowerCase();
                        }),
                  ),
                  Gaps.h12,
                  Expanded(
                    child:
                        filtered.isEmpty
                            ? Center(
                              child: Text(
                                '일치하는 통화가 없습니다.',
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            )
                            : Material(
                              type: MaterialType.transparency,
                              child: ListView.separated(
                                itemCount: filtered.length,
                                separatorBuilder:
                                    (_, __) => Divider(
                                      height: 1,
                                      color: colors.border,
                                    ),
                                itemBuilder: (context, index) {
                                  final currency = filtered[index];
                                  final selected =
                                      currency == widget.selectedCurrency;
                                  return ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.s4,
                                      vertical: AppSpacing.s4,
                                    ),
                                    title: Text(
                                      currency,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight:
                                            selected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                        color:
                                            selected
                                                ? colors.primary
                                                : colors.textPrimary,
                                      ),
                                    ),
                                    trailing:
                                        selected
                                            ? Icon(
                                              Icons.check_circle_rounded,
                                              color: colors.primary,
                                            )
                                            : const Icon(Icons.circle_outlined),
                                    onTap:
                                        () => Navigator.pop(context, currency),
                                  );
                                },
                              ),
                            ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
