// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';
import '../../../../data/repositories/shopping_purchase_repository.dart';

class ShoppingItemCard extends StatelessWidget {
  final ShoppingItem item;
  final ShoppingPrices? prices;
  final VoidCallback onTap;
  final VoidCallback onPurchasedToggle;

  ShoppingItemCard({
    super.key,
    required this.item,
    this.prices,
    required this.onTap,
    required this.onPurchasedToggle,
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

  Widget _buildCategoryIcon(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: colors.primary.withAlpha(20),
        borderRadius: AppDecorations.borderMedium,
      ),
      child: Icon(
        _getCategoryIcon(item.category),
        size: 24,
        color: colors.primary,
      ),
    );
  }

  Widget _buildPurchaseButton(BuildContext context) {
    final colors = AppColors.of(context);
    final isPurchased = item.isPurchased;
    return PressInk(
      onTap: onPurchasedToggle,
      decoration: BoxDecoration(
        color: isPurchased ? colors.catBackground : colors.buttonBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s10,
          vertical: AppSpacing.s6,
        ),
        child: Text(
          isPurchased ? '구매 표시 해제' : '구매하기',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isPurchased ? colors.textSecondary : Colors.white,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final rawImageUrl = item.imageUrl;
    final imageUrl =
        rawImageUrl != null && rawImageUrl.isNotEmpty
            ? pictureRef(rawImageUrl)
            : null;

    return RepaintBoundary(
      child: Card(
        elevation: 0,
        color: colors.surface,
        margin: const EdgeInsets.only(bottom: AppSpacing.s10),
        shape: RoundedRectangleBorder(
          borderRadius: AppDecorations.borderMedium,
          side: BorderSide(color: colors.border),
        ),
        child: TouchArea(
          padding: AppSpacing.all12,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: PressInk(
                  onTap: onTap,
                  decoration: BoxDecoration(
                    borderRadius: AppDecorations.borderMedium,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 이미지 또는 카테고리 아이콘
                      ClipRRect(
                        borderRadius: AppDecorations.borderMedium,
                        child:
                            imageUrl != null && imageUrl.isNotEmpty
                                ? AppNetworkImage(
                                  imageUrl: imageUrl,
                                  width: 64,
                                  height: 64,
                                  fit: BoxFit.cover,
                                  placeholder: Container(
                                    width: 64,
                                    height: 64,
                                    color: colors.catBackground,
                                    child: Icon(
                                      Icons.image,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  errorWidget: _buildCategoryIcon(context),
                                )
                                : _buildCategoryIcon(context),
                      ),
                      Gaps.w12,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontWeight: FontWeight.bold,
                                color:
                                    item.isPurchased
                                        ? colors.textLight
                                        : colors.textPrimary,
                                decoration:
                                    item.isPurchased
                                        ? TextDecoration.lineThrough
                                        : null,
                              ),
                            ),
                            if (item.memo != null && item.memo!.isNotEmpty) ...[
                              Gaps.h4,
                              Text(
                                item.memo!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                  height: 1.3,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            Gaps.h6,
                            if (item.hasTarget)
                              Text(
                                '예상가: ${prices?.target ?? '—'} ${item.currency}',
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            if (item.isPurchased && item.hasActual)
                              Text(
                                '구매가: ${prices?.actual ?? '—'} ${item.currency}',
                                style: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colors.primary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Gaps.w12,
              TouchTarget(child: _buildPurchaseButton(context)),
            ],
          ),
        ),
      ),
    );
  }
}
