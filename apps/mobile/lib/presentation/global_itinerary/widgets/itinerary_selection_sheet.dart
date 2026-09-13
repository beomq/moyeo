import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

final class ItinerarySelectionOption<T> {
  const ItinerarySelectionOption({required this.value, required this.label});

  final T value;
  final String label;
}

Future<T?> showItinerarySelectionSheet<T>({
  required BuildContext context,
  required String title,
  required T? selectedValue,
  required List<ItinerarySelectionOption<T>> options,
}) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  builder:
      (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.s12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s24,
                  0,
                  AppSpacing.s24,
                  AppSpacing.s8,
                ),
                child: Text(
                  title,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: sheetContext.colors.textPrimary,
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final option in options)
                      ListTile(
                        key: ValueKey('itinerary-option-${option.value}'),
                        title: Text(option.label),
                        trailing:
                            option.value == selectedValue
                                ? Icon(
                                  Icons.check_rounded,
                                  color: sheetContext.colors.primary,
                                )
                                : null,
                        onTap: () => Navigator.pop(sheetContext, option.value),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
);

class ItinerarySelectionField extends StatelessWidget {
  const ItinerarySelectionField({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.onTap,
  });

  final String label;
  final String? valueLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: AppDecorations.borderMedium,
    child: InputDecorator(
      isEmpty: valueLabel == null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: const Icon(Icons.keyboard_arrow_down_rounded),
      ),
      child: Text(valueLabel ?? '선택해 주세요'),
    ),
  );
}
