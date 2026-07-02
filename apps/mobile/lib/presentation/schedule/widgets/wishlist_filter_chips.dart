import 'package:flutter/material.dart';
import '../../../../core/constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';

class WishlistFilterChips extends StatelessWidget {
  final PlaceCategory? selectedCategory;
  final ValueChanged<PlaceCategory?> onSelected;

  const WishlistFilterChips({
    super.key,
    required this.selectedCategory,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final categories = [null, ...PlaceCategory.values];
    final colors = AppColors.of(context);

    return Container(
      height: 54,
      color: colors.surface,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: AppSpacing.listTile,
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final cat = categories[index];
          final isSelected = cat == selectedCategory;
          final label = cat == null ? '전체' : cat.label;

          return Padding(
            padding: const EdgeInsets.only(right: AppSpacing.s8),
            child: AppChip(
              label: label,
              selected: isSelected,
              compact: true,
              onTap: () => onSelected(cat),
            ),
          );
        },
      ),
    );
  }
}
