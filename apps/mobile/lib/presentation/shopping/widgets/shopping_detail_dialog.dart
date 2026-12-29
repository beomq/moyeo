import 'package:flutter/material.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/core/theme/press_mark.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';

class ShoppingDetailDialog extends StatelessWidget {
  final ShoppingItem item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const ShoppingDetailDialog({
    super.key,
    required this.item,
    required this.onEdit,
    required this.onDelete,
  });

  IconData _getCategoryIcon(String cat) {
    switch (cat) {
      case 'food':
        return Icons.restaurant_outlined;
      case 'gift':
        return Icons.card_giftcard_outlined;
      case 'cosmetics':
        return Icons.face_retouching_natural_outlined;
      case 'souvenir':
        return Icons.shopping_bag_outlined;
      case 'etc':
      default:
        return Icons.more_horiz_outlined;
    }
  }

  Widget _buildImagePlaceholder(BuildContext context, {double height = 160}) {
    final colors = AppColors.of(context);
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.catBackground,
        borderRadius: AppDecorations.borderLarge,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image_outlined, size: 40, color: colors.textLight),
          Gaps.h8,
          Text('등록된 이미지가 없습니다.', style: AppTextStyles.caption),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final media = MediaQuery.of(context);
    final metrics = AdaptiveLayout.of(context);
    final dialogInset = metrics.isCompact ? AppSpacing.s12 : AppSpacing.s24;
    final imageUrl =
        item.imageUrl != null && item.imageUrl!.isNotEmpty
            ? pictureRef(item.imageUrl)
            : null;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: dialogInset,
        vertical: AppSpacing.s24,
      ),
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: AppDecorations.borderXLarge),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: metrics.isCompact ? double.infinity : 520,
          maxHeight:
              media.size.height - media.padding.vertical - (AppSpacing.s24 * 2),
        ),
        child: SingleChildScrollView(
          child: TouchArea(
            padding: EdgeInsets.all(
              metrics.isCompact ? AppSpacing.s16 : AppSpacing.s20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '쇼핑 아이템 상세',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    TouchTarget(
                      child: PressInk(
                        onTap: () => Navigator.pop(context),
                        decoration: BoxDecoration(
                          color: colors.catBackground,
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
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child:
                      imageUrl != null && imageUrl.isNotEmpty
                          ? LayoutBuilder(
                            builder:
                                (context, constraints) => AppNetworkImage(
                                  imageUrl: imageUrl,
                                  width: constraints.maxWidth,
                                  height: 220,
                                  fit: BoxFit.cover,
                                  placeholder: Container(
                                    height: 220,
                                    color: colors.catBackground,
                                    child: Icon(
                                      Icons.image,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  errorWidget: _buildImagePlaceholder(
                                    context,
                                    height: 220,
                                  ),
                                ),
                          )
                          : _buildImagePlaceholder(context, height: 220),
                ),
                Gaps.h20,
                Text(
                  item.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                if (item.memo != null && item.memo!.isNotEmpty) ...[
                  Gaps.h10,
                  Text(
                    item.memo!,
                    style: AppTextStyles.bodySmall.copyWith(height: 1.4),
                  ),
                ],
                Gaps.h16,
                Row(
                  children: [
                    Icon(
                      _getCategoryIcon(item.category),
                      size: 18,
                      color: colors.primary,
                    ),
                    Gaps.w8,
                    Text(
                      item.category == 'food'
                          ? '음식'
                          : item.category == 'gift'
                          ? '선물'
                          : item.category == 'cosmetics'
                          ? '화장품'
                          : item.category == 'souvenir'
                          ? '기념품'
                          : '기타',
                      style: AppTextStyles.bodySmall,
                    ),
                  ],
                ),
                Gaps.h24,
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stackActions = constraints.maxWidth < 280;
                    final editButton = OutlinedButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('수정'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.primary,
                        side: BorderSide(color: colors.primary),
                        padding: AppSpacing.v12,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                      ).withPressMark(context),
                    );
                    final deleteButton = ElevatedButton.icon(
                      onPressed: onDelete,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('삭제'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.danger,
                        foregroundColor: Colors.white,
                        padding: AppSpacing.v12,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                        elevation: 0,
                      ).withPressMark(context),
                    );

                    if (stackActions) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [editButton, Gaps.h10, deleteButton],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: editButton),
                        Gaps.w10,
                        Expanded(child: deleteButton),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
